#if STATISTICS_CHECKS
import Foundation

struct ReleaseTag: Codable, Hashable, Comparable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int

    static func < (lhs: ReleaseTag, rhs: ReleaseTag) -> Bool {
        [lhs.major, lhs.minor, lhs.patch].lexicographicallyPrecedes([rhs.major, rhs.minor, rhs.patch])
    }

    var description: String { "\(major).\(minor).\(patch)" }
    var isValid: Bool { (1...99).contains(major) && (0...99).contains(minor) && (0...99).contains(patch) }
}

private func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

private func tag(_ value: String) -> ReleaseTag {
    let pieces = value.split(separator: ".").compactMap { Int($0) }
    return ReleaseTag(major: pieces[0], minor: pieces[1], patch: pieces[2])
}

private func app(
    _ id: String,
    title: String? = nil,
    current: String = "18.2.1",
    build: String? = nil,
    version: String? = nil,
    appBuild: String? = nil,
    original: String? = nil,
    overridden: Bool = false
) -> SDKAppObservation {
    SDKAppObservation(
        id: id,
        title: title ?? id,
        currentSDK: tag(current),
        buildSDK: build.map(tag),
        appVersion: version,
        appBuild: appBuild,
        recordedOriginal: original.map(tag),
        isOverridden: overridden
    )
}

private func snapshot(_ date: TimeInterval, _ apps: [SDKAppObservation], reason: SDKScanReason = .manual) -> SDKSnapshot {
    SDKSnapshot(date: Date(timeIntervalSince1970: date), reason: reason, apps: apps)
}

@main
struct StatisticsChecks {
    static func main() async throws {
        try checkDistributions()
        try checkSupportGroups()
        checkThresholdHistory()
        try checkExports()
        try await checkPersistence()
        try await checkMigrationAndCompaction()
        try await checkAppendFailure()
        print("Statistics checks passed")
    }

    private static func checkDistributions() throws {
        let record = snapshot(1_700_000_000, [
            app("b", current: "18.2.3", build: "17.4.0"),
            app("a", current: "18.2.0", build: nil),
            app("c", current: "17.9.9", build: "18.2.0")
        ])
        let minor = record.distribution(metric: .current, grouping: .minor)
        check(minor.map(\.id) == ["18.2.0", "17.9.0"], "minor grouping merges patch values and sorts descending")
        check(minor.map(\.count) == [2, 1], "minor grouping counts are correct")
        check(minor.allSatisfy { abs($0.percentage - Double($0.count) * 100 / 3) < 0.000_001 }, "bucket percentages use all observed apps")

        let exact = record.distribution(metric: .current, grouping: .exact)
        check(exact.map(\.id) == ["18.2.3", "18.2.0", "17.9.9"], "exact tags sort descending")
        let build = record.distribution(metric: .build, grouping: .minor)
        check(build.map(\.id) == ["18.2.0", "17.4.0", "unknown"], "unknown build tag is explicit and last")
        check(build.last?.count == 1 && build.last?.total == 3 && build.last?.percentage == 100.0 / 3.0, "unknown percentage denominator includes every observed app")
        check(record.apps(in: build[0], metric: .build, grouping: .minor).map(\.id) == ["c"], "bucket filtering follows selected metric and grouping")

        let historical = snapshot(1_600_000_000, [app("persisted", current: "16.1.0")])
        check(historical.apps.count == 1 && historical.apps[0].currentSDK == tag("16.1.0"), "a historical snapshot retains its observation without interpolation")
    }

    private static func checkSupportGroups() throws {
        let record = snapshot(1_700_000_050, [
            app("below", current: "27.0.9", build: nil, original: "28.0.0"),
            app("at", current: "27.1.0", build: "27.1.0", original: "25.0.0"),
            app("patch", current: "27.1.2", build: "27.2.0"),
            app("major", current: "28.0.0", build: "28.0.0"),
            app("unverifiable", current: "28.0.0", build: nil, original: "28.0.0")
        ])

        let current = record.supportDistribution(metric: .current)
        check(current.map(\.group) == [.older, .ready, .unknown], "support distribution always returns all groups in API order")
        check(current.map(\.count) == [1, 4, 0], "27.0 patches are older and 27.1.0, later patches, and 28+ are ready")
        check(current.allSatisfy { $0.total == 5 }, "support denominators include every observed app")
        check(current[2].percentage == 0, "zero-count support groups report zero percent")

        let build = record.supportDistribution(metric: .build)
        check(build.map(\.count) == [0, 3, 2], "missing build SDK stays unknown despite recorded original metadata")
        check(build[2].percentage == 40, "unknown build percentage uses all observed apps as denominator")
        check(record.apps(in: .older, metric: .build).isEmpty, "support app filtering uses the selected SDK metric")
        check(record.apps(in: .unknown, metric: .build).map(\.id) == ["below", "unverifiable"], "unknown filtering ignores recorded originals")
        check(record.apps(in: .ready, metric: .current).map(\.id) == ["at", "major", "patch", "unverifiable"], "ready filtering includes the cutoff and higher SDK tags")

        let empty = snapshot(1_700_000_051, [])
        check(empty.supportDistribution(metric: .build).allSatisfy { $0.count == 0 && $0.total == 0 && $0.percentage == 0 }, "empty inventories retain all zero-valued support groups")
    }

    private static func checkThresholdHistory() {
        let first = snapshot(1_700_000_000, [
            app("updated", current: "27.0.9", build: "27.0.9", version: "1"),
            app("override", current: "26.2.0", build: "26.2.0"),
            app("unknown", current: "26.0.0"),
            app("missing", current: "26.0.0", build: "26.0.0")
        ])
        let second = snapshot(1_700_003_600, [
            app("updated", title: "Updated app", current: "27.1.0", build: "27.1.0", version: "2"),
            app("override", current: "27.2.0", build: "26.2.0", original: "26.2.0", overridden: true),
            app("unknown", current: "27.1.0", build: "27.1.0"),
            app("new", current: "28.0.0", build: "28.0.0")
        ], reason: .applied)
        let third = snapshot(1_700_007_200, [
            app("updated", current: "27.0.0", build: "27.0.0", version: "3"),
            app("override", current: "27.2.0", build: "26.2.0", overridden: true),
            app("missing", current: "28.0.0", build: "28.0.0")
        ])
        let history = [third, first, second]
        let visible = SDKSupportHistory.changes(history, metric: .current)
        check(visible.count == 3 && visible.filter { $0.reason == .applied }.count == 2,
              "only the overridden app is hidden on an apply scan")
        check(visible.first?.reason == .manual && visible.first?.after.id == "updated",
              "a manual scan still records ordinary SDK changes")
        let current = SDKSupportHistory.changes(history, metric: .current, includeOverrides: true)
        check(current.count == 4, "consecutive scans retain three upward crossings and an intermediate regression")
        check(current.first?.direction == .dropped, "changelog is newest first and includes downward crossings")
        check(!current.contains { ["new", "missing"].contains($0.after.id) }, "new and reappearing apps are not inferred crossings")
        check(current.first { $0.after.id == "override" }?.hasOverrideEvidence == true, "current-tag crossing retains override evidence")
        let build = SDKSupportHistory.changes(history, metric: .build)
        check(build.count == 2 && build.allSatisfy { $0.after.id == "updated" }, "build changelog excludes overrides and unknown-to-known evidence")
        check(build.allSatisfy { !$0.hasOverrideEvidence }, "build events are kept distinct from tag overrides")
        check(build.last?.previousSDK == tag("27.0.9") && build.last?.sdk == tag("27.1.0"), "exact SDK transition is preserved")
        check(build.last?.before.appVersion == "1" && build.last?.after.appVersion == "2", "app version metadata accompanies the crossing")
        check(SDKSupportHistory.changes(history, metric: .build, since: second.date).count == 2, "an observation before the chosen range provides its first crossing baseline")
        check(SDKSupportHistory.changes(history, metric: .build, since: third.date).count == 1, "range filtering applies to detection date")
        let marked = app("marked", current: "28.0.0", build: "28.0.0", overridden: true)
        let later = snapshot(1_700_010_000, [marked], reason: .background)
        let restored = snapshot(1_700_011_000, [
            app("marked", current: "26.0.0", build: "28.0.0")
        ], reason: .restored)
        let scans = [
            snapshot(1_700_008_000, [app("marked", current: "26.0.0", build: "26.0.0")]),
            snapshot(1_700_009_000, [app("marked", current: "28.0.0", build: "26.0.0", overridden: true)], reason: .background),
            later, restored
        ]
        let raw = SDKStatisticsExport.observationsCSV(scans)
        let hidden = SDKSupportHistory.changes(scans, metric: .current)
        let shown = SDKSupportHistory.changes(scans, metric: .current, includeOverrides: true)
        check(hidden.isEmpty && shown.map(\.reason) == [.restored, .background],
              "either adjacent marker hides a crossing regardless of scan reason")
        let ranged = SDKSupportHistory.changes(scans, metric: .current, since: restored.date, includeOverrides: true)
        check(ranged.map(\.snapshotID) == [restored.id] && ranged.first?.previousDate == later.date,
              "restoration retains its pre-range background baseline")
        check(SDKSupportHistory.changes(scans, metric: .current, since: restored.date).isEmpty,
              "the baseline marker still filters a restoration")
        check(SDKSupportHistory.changes(scans, metric: .build).map(\.snapshotID) == [later.id],
              "a build crossing survives matching overrides on both scans")
        check(!String(decoding: SDKStatisticsExport.thresholdChangesCSV(hidden), as: UTF8.self).contains("marked")
              && String(decoding: SDKStatisticsExport.thresholdChangesCSV(shown), as: UTF8.self).contains("marked")
              && raw == SDKStatisticsExport.observationsCSV(scans), "only changelog export follows override inclusion")

        let sameTime = snapshot(first.date.timeIntervalSince1970, [app("updated", current: "28.0.0")])
        check(SDKSupportHistory.changes([first, sameTime], metric: .current).isEmpty, "equal timestamps cannot establish crossing order")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        let base = calendar.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: 12))!
        func daily(_ day: Int, hour: Int = 0, apps: [SDKAppObservation]) -> SDKSnapshot {
            let date = calendar.date(byAdding: .hour, value: hour, to: calendar.date(byAdding: .day, value: day, to: base)!)!
            return snapshot(date.timeIntervalSince1970, apps)
        }
        let observations = [
            daily(0, apps: [app("a", build: "26.0.0")]),
            daily(0, hour: 1, apps: [app("a", build: "27.1.0"), app("unknown")]),
            daily(1, apps: [app("a", build: "27.1.0")]),
            daily(3, apps: [app("a", build: "26.0.0")])
        ]
        let trend = SDKSupportHistory.trend(observations.reversed(), metric: .build, calendar: calendar)
        check(trend.count == 1 && trend[0].points.count == 3, "daily observations share one continuous fill across DST and missing scan days")
        check(trend[0].points.map(\.snapshot.id) == [observations[1].id, observations[2].id, observations[3].id], "connecting missing days does not fabricate observations")
        check(trend[0].points[0].snapshot.id == observations[1].id, "daily series uses the last actual scan, not the first scan")
        check(trend[0].points[0].ready == 50 && trend[0].points[0].unknown == 50, "unknown retains a separate share of all observed apps")
        let points = trend[0].points
        check(SDKSupportHistory.nearestPoint(to: .distantPast, in: trend)?.id == points.first?.id, "scrubbing clamps to the first observation")
        check(SDKSupportHistory.nearestPoint(to: .distantFuture, in: trend)?.id == points.last?.id, "scrubbing clamps to the last observation")
        let midpoint = points[1].day.addingTimeInterval(points[2].day.timeIntervalSince(points[1].day) / 2)
        check(SDKSupportHistory.nearestPoint(to: midpoint, in: trend)?.id == points[1].id, "a missing day's midpoint selects the earlier actual scan")
        check(SDKSupportHistory.nearestPoint(to: midpoint.addingTimeInterval(1), in: trend)?.id == points[2].id, "scrubbing snaps across gaps rather than interpolating counts")
        let inspected = SDKSupportHistory.nearestPoint(to: points[0].day, in: trend)!
        check(inspected.snapshot.date == observations[1].date && inspected.snapshot.supportDistribution(metric: .build).map(\.count) == [0, 1, 1], "inspection retains the actual scan time and all group counts including unknown")
        check(SDKSupportHistory.nearestPoint(to: base, in: []) == nil, "empty history has no inspection result")
        check(trend.flatMap(\.points).allSatisfy { abs($0.older + $0.ready + $0.unknown - 100) < 0.000001 }, "filled bands sum to 100 percent")
        check(SDKSupportHistory.trend([daily(0, apps: [])], metric: .current).isEmpty, "an empty inventory is not plotted as 100 percent unknown")
        check(SDKSupportHistory.trend([first], metric: .current).first?.points.count == 1, "one scan remains one point without fabricated history")
        let unsafe = snapshot(1_700_010_800, [app("updated", title: "=CMD(),\"App\"", current: "28.0.0", build: "28.0.0")])
        let csv = String(decoding: SDKStatisticsExport.thresholdChangesCSV(SDKSupportHistory.changes([third, unsafe], metric: .build)), as: UTF8.self)
        check(csv.contains("observed_at_utc,previous_observation_utc") && csv.contains("27.0.0,28.0.0"), "changelog CSV preserves the observation interval and exact SDKs")
        check(csv.contains("\"'=CMD(),\"\"App\"\"\""), "changelog CSV safely quotes app-provided names")
        print("PASS: adjacent threshold crossings, regressions, overrides, missing evidence, period baseline, daily grouping, DST, continuous fill without fabricated scans and changelog CSV")
    }

    private static func checkExports() throws {
        let row = app(
            " =CMD(),\"id\"\nsecond line",
            title: "=HYPERLINK(\"https://example.invalid\",\"app\"),\"quoted\"\nnext",
            current: "18.2.1",
            build: "17.4.0",
            version: " +SUM(1,2)",
            appBuild: "@launch",
            original: "16.0.0",
            overridden: true
        )
        let record = snapshot(1_700_000_000.125, [row], reason: .operationRecovery)

        let summaryData = SDKStatisticsExport.summaryCSV([record], metric: .current, grouping: .minor)
        let summary = String(decoding: summaryData, as: UTF8.self)
        check(summary.contains("timestamp_utc,snapshot_id,reason,coverage_scanner_observed_apps,metric,sdk_bucket,count,total,percentage"), "summary CSV declares requested aggregate columns")
        check(!summary.contains(row.id) && !summary.contains(row.title), "summary CSV does not contain app identity")
        check(summary.contains("operationRecovery") && summary.contains("18.2,1,1,100.000000"), "summary CSV exports deterministic reason, SDK bucket and percentage")

        let supportHistory = snapshot(1_700_000_001.25, [
            app("support-old", current: "27.0.9", build: "27.0.2"),
            app("support-ready", current: "27.1.0", build: nil, original: "28.0.0"),
            app("support-new", current: "28.0.0", build: "27.2.0")
        ], reason: .background)
        let supportCSV = String(decoding: SDKStatisticsExport.supportCSV([supportHistory], metric: .build), as: UTF8.self)
        check(supportCSV.hasPrefix("timestamp_utc,snapshot_id,reason,coverage_scanner_observed_apps,metric,cutoff,group,count,total,percentage"), "support CSV declares only aggregate support columns")
        check(supportCSV.contains("background") && supportCSV.contains("27.1.0,older,1,3,33.333333"), "support CSV includes background reason, fixed cutoff, count, and denominator")
        check(supportCSV.contains("build,27.1.0,ready,1,3,33.333333") && supportCSV.contains("build,27.1.0,unknown,1,3,33.333333"), "support CSV exports all nonzero groups for the selected metric")
        check(!supportCSV.contains("support-old") && !supportCSV.contains("support-ready"), "support CSV contains no app identifiers")

        let observationsData = SDKStatisticsExport.observationsCSV([record])
        let observations = String(decoding: observationsData, as: UTF8.self)
        check(observations.contains("' =CMD()"), "CSV neutralizes a formula after leading whitespace")
        check(observations.contains("'=HYPERLINK("), "CSV neutralizes a formula name")
        check(observations.contains("' +SUM(1,2)"), "CSV neutralizes a formula version")
        check(observations.contains("'@launch"), "CSV neutralizes a formula build")
        check(observations.contains("\"'=HYPERLINK(\"\"https://example.invalid\"\",\"\"app\"\"),\"\"quoted\"\"\nnext\""), "CSV escapes quotes and preserves embedded newline in quoted cell")
        check(observations.contains("recorded recovery metadata; not independently verified"), "detailed CSV labels recorded originals as unverified")
        check(observations.contains("scanner-observed"), "detailed CSV labels scanner provenance")
        check(observations.contains("installed executable iOS build SDK load command"), "build SDK evidence is distinct from current tags")

        let aggregate = try SDKStatisticsExport.json([record], includeAppDetails: false)
        let aggregateText = String(decoding: aggregate, as: UTF8.self)
        check(!aggregateText.contains(row.id) && !aggregateText.contains(row.title), "aggregate JSON does not leak app IDs or names")
        check(aggregateText.contains("scanner-observed user apps") && aggregateText.contains("not independently verified"), "aggregate JSON documents coverage and provenance")
        check(aggregateText.contains("fixed 27.1.0 SDK tag cutoff") && aggregateText.contains("does not prove actual UI compatibility"), "aggregate JSON explains the fixed support threshold limitation")
        check(aggregateText.contains("Support Unknown is separate") && aggregateText.contains("recorded originals are not used"), "aggregate JSON explains unknown support grouping")
        let aggregateRoot = try JSONSerialization.jsonObject(with: aggregate) as! [String: Any]
        check(aggregateRoot["schemaVersion"] as? Int == 1, "aggregate JSON is explicitly versioned")

        let supportRoot = try JSONSerialization.jsonObject(with: SDKStatisticsExport.json([supportHistory], includeAppDetails: false)) as! [String: Any]
        let supportSnapshots = supportRoot["snapshots"] as! [[String: Any]]
        check(supportSnapshots[0]["reason"] as? String == "background", "aggregate JSON exports background scan reasons")
        let distributions = supportSnapshots[0]["distributions"] as! [String: Any]
        let current = distributions["current"] as! [String: Any]
        let build = distributions["build"] as! [String: Any]
        let currentSupport = current["support"] as! [[String: Any]]
        let buildSupport = build["support"] as! [[String: Any]]
        check(currentSupport.map { $0["group"] as! String } == ["older", "ready", "unknown"], "aggregate JSON includes all current support groups including zero groups")
        check((currentSupport[1]["count"] as? Int) == 2 && (currentSupport[1]["total"] as? Int) == 3, "aggregate JSON support totals use observed-app denominator")
        check(buildSupport.map { $0["group"] as! String } == ["older", "ready", "unknown"] && (buildSupport[2]["count"] as? Int) == 1, "aggregate JSON includes build support groups and unknown count")
        let supportText = String(decoding: try SDKStatisticsExport.json([supportHistory], includeAppDetails: false), as: UTF8.self)
        check(!supportText.contains("support-old") && !supportText.contains("support-ready"), "aggregate support JSON does not disclose app identity")

        let detailed = try SDKStatisticsExport.json([record], includeAppDetails: true)
        let detailedRoot = try JSONSerialization.jsonObject(with: detailed) as! [String: Any]
        let snapshots = detailedRoot["snapshots"] as! [[String: Any]]
        let detailedObservations = snapshots[0]["observations"] as! [[String: Any]]
        check(detailedObservations[0]["id"] as? String == row.id && detailedObservations[0]["title"] as? String == row.title, "opt-in detailed JSON includes observations")
    }

    private static func checkPersistence() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sdk-statistics-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("history.json")
        let store = SDKStatisticsStore(url: url)

        let empty = try await store.load()
        check(empty.schemaVersion == 2 && empty.snapshots.isEmpty, "missing archive loads as an empty versioned archive")
        let later = snapshot(1_700_000_200, [app("later", current: "18.2.0")])
        let earlier = snapshot(1_700_000_100, [app("earlier", current: "18.1.0")])
        _ = try await store.append(later)
        let saved = try await store.append(earlier)
        check(saved.snapshots.map(\.id) == [earlier.id, later.id], "append sorts snapshots by date")
        let reloaded = try await SDKStatisticsStore(url: url).load()
        check(reloaded.snapshots.map(\.id) == [earlier.id, later.id], "archive reload retains history")

        let validBytes = try Data(contentsOf: url)
        do {
            _ = try await store.append(snapshot(1_700_000_250, [app("cancelled")]), cancelled: { true })
            check(false, "cancelled persistence must throw")
        } catch is CancellationError {
            let afterCancellation = try Data(contentsOf: url)
            check(afterCancellation == validBytes, "cancelled persistence preserves the existing history bytes")
        }
        let validRoot = try JSONSerialization.jsonObject(with: validBytes) as! [String: Any]
        check(validRoot["schemaVersion"] as? Int == 2 && validRoot["states"] != nil, "on-disk archive uses compact version 2 state references")
        var invalidTagRoot = validRoot
        var invalidTagStates = invalidTagRoot["states"] as! [[String: Any]]
        var invalidTagState = invalidTagStates[0]
        var invalidTagApps = invalidTagState["apps"] as! [[String: Any]]
        var invalidTagObservation = invalidTagApps[0]
        var invalidTag = invalidTagObservation["currentSDK"] as! [String: Any]
        invalidTag["major"] = 0
        invalidTagObservation["currentSDK"] = invalidTag
        invalidTagApps[0] = invalidTagObservation
        invalidTagState["apps"] = invalidTagApps
        invalidTagStates[0] = invalidTagState
        invalidTagRoot["states"] = invalidTagStates
        let invalidTagBytes = try JSONSerialization.data(withJSONObject: invalidTagRoot, options: [.sortedKeys])
        try await checkArchiveRejected(store, url: url, bytes: invalidTagBytes, message: "invalid SDK tags are rejected and preserved")

        var invalidDateRoot = validRoot
        var invalidDateSnapshots = invalidDateRoot["snapshots"] as! [[String: Any]]
        var invalidDateSnapshot = invalidDateSnapshots[0]
        invalidDateSnapshot["date"] = 253_402_300_800_000.0
        invalidDateSnapshots[0] = invalidDateSnapshot
        invalidDateRoot["snapshots"] = invalidDateSnapshots
        let invalidDateBytes = try JSONSerialization.data(withJSONObject: invalidDateRoot, options: [.sortedKeys])
        try await checkArchiveRejected(store, url: url, bytes: invalidDateBytes, message: "out-of-range dates are rejected and preserved")

        var duplicateRoot = validRoot
        var duplicateStates = duplicateRoot["states"] as! [[String: Any]]
        var duplicateState = duplicateStates[0]
        var duplicateApps = duplicateState["apps"] as! [[String: Any]]
        duplicateApps.append(duplicateApps[0])
        duplicateState["apps"] = duplicateApps
        duplicateStates[0] = duplicateState
        duplicateRoot["states"] = duplicateStates
        let duplicateBytes = try JSONSerialization.data(withJSONObject: duplicateRoot, options: [.sortedKeys])
        try await checkArchiveRejected(store, url: url, bytes: duplicateBytes, message: "duplicate app IDs are rejected and preserved")

        var missingReferenceRoot = validRoot
        var missingReferenceSnapshots = missingReferenceRoot["snapshots"] as! [[String: Any]]
        missingReferenceSnapshots[0]["stateID"] = 999_999
        missingReferenceRoot["snapshots"] = missingReferenceSnapshots
        let missingReferenceBytes = try JSONSerialization.data(withJSONObject: missingReferenceRoot, options: [.sortedKeys])
        try await checkArchiveRejected(store, url: url, bytes: missingReferenceBytes, message: "missing inventory state references are rejected and preserved")

        var duplicateStateRoot = validRoot
        var duplicateStatesByID = duplicateStateRoot["states"] as! [[String: Any]]
        duplicateStatesByID[1]["id"] = duplicateStatesByID[0]["id"]
        duplicateStateRoot["states"] = duplicateStatesByID
        let duplicateStateBytes = try JSONSerialization.data(withJSONObject: duplicateStateRoot, options: [.sortedKeys])
        try await checkArchiveRejected(store, url: url, bytes: duplicateStateBytes, message: "duplicate inventory state IDs are rejected and preserved")

        var duplicateSnapshotRoot = validRoot
        var duplicateSnapshotReferences = duplicateSnapshotRoot["snapshots"] as! [[String: Any]]
        duplicateSnapshotReferences[1]["id"] = duplicateSnapshotReferences[0]["id"]
        duplicateSnapshotRoot["snapshots"] = duplicateSnapshotReferences
        let duplicateSnapshotBytes = try JSONSerialization.data(withJSONObject: duplicateSnapshotRoot, options: [.sortedKeys])
        try await checkArchiveRejected(store, url: url, bytes: duplicateSnapshotBytes, message: "duplicate snapshot IDs are rejected and preserved")

        var duplicateInventoryRoot = validRoot
        var duplicateInventoryStates = duplicateInventoryRoot["states"] as! [[String: Any]]
        duplicateInventoryStates[1]["apps"] = duplicateInventoryStates[0]["apps"]
        duplicateInventoryRoot["states"] = duplicateInventoryStates
        let duplicateInventoryBytes = try JSONSerialization.data(withJSONObject: duplicateInventoryRoot, options: [.sortedKeys])
        try await checkArchiveRejected(store, url: url, bytes: duplicateInventoryBytes, message: "duplicate wire inventory arrays are rejected and preserved")

        let corruptBytes = Data("{this is not valid JSON".utf8)
        try corruptBytes.write(to: url, options: .atomic)
        do {
            _ = try await store.load()
            check(false, "corrupt archive should throw")
        } catch is SDKStatisticsError {
            let preserved = try Data(contentsOf: url)
            check(preserved == corruptBytes, "corrupt archive remains untouched")
        }
        do {
            _ = try await store.append(snapshot(1_700_000_300, [app("new")]))
            check(false, "append must reject corruption")
        } catch is SDKStatisticsError {
            let preserved = try Data(contentsOf: url)
            check(preserved == corruptBytes, "append does not replace corrupt archive")
        }

        let futureBytes = Data("{\"schemaVersion\":99,\"snapshots\":[]}".utf8)
        try futureBytes.write(to: url, options: .atomic)
        do {
            _ = try await store.load()
            check(false, "future schema should throw")
        } catch SDKStatisticsError.futureSchemaVersion(99) {
            let preserved = try Data(contentsOf: url)
            check(preserved == futureBytes, "future schema remains untouched")
        }
        do {
            _ = try await store.append(snapshot(1_700_000_400, [app("newer")]))
            check(false, "append must reject future schema")
        } catch SDKStatisticsError.futureSchemaVersion(99) {
            let preserved = try Data(contentsOf: url)
            check(preserved == futureBytes, "append preserves future schema bytes")
        }
    }

    private static func checkMigrationAndCompaction() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sdk-statistics-migration-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let url = directory.appendingPathComponent("history.json")
        let firstID = UUID(uuidString: "00000000-0000-0000-0000-000000000101")!
        let secondID = UUID(uuidString: "00000000-0000-0000-0000-000000000102")!
        let first = SDKSnapshot(id: firstID, date: Date(timeIntervalSince1970: 1_700_000_001), reason: .background,
                                apps: [app("kept", current: "27.1.0", build: "27.2.0", original: "26.0.0")])
        let second = SDKSnapshot(id: secondID, date: Date(timeIntervalSince1970: 1_700_000_002), reason: .manual,
                                 apps: [app("other", current: "27.0.9", build: nil, original: "28.0.0")])
        let legacyData = try legacyBytes([first, second])
        try legacyData.write(to: url, options: .atomic)

        let store = SDKStatisticsStore(url: url)
        let migrated = try await store.append(snapshot(1_700_000_003, [app("new", current: "28.0.0")], reason: .background))
        check(migrated.schemaVersion == 2 && migrated.snapshots.map(\.id).contains(firstID) && migrated.snapshots.map(\.id).contains(secondID), "v1 migration retains snapshot IDs and returns the current archive version")
        let migratedFirst = migrated.snapshots.first(where: { $0.id == firstID })!
        check(migratedFirst.date == first.date && migratedFirst.reason == .background && migratedFirst.apps == first.apps, "v1 migration preserves dates, reasons, build evidence, and recovery metadata")
        let backupURL = url.appendingPathExtension("v1-backup")
        let preservedLegacyData = try Data(contentsOf: backupURL)
        check(preservedLegacyData == legacyData, "first v1 migration preserves the exact original archive as an immutable backup")
        let migratedBytes = try Data(contentsOf: url)
        let migratedRoot = try JSONSerialization.jsonObject(with: migratedBytes) as! [String: Any]
        let migratedReferences = migratedRoot["snapshots"] as! [[String: Any]]
        check(migratedRoot["schemaVersion"] as? Int == 2 && migratedRoot["states"] != nil, "successful v1 append writes the version 2 wire archive")
        check(migratedReferences.allSatisfy { $0["stateID"] != nil && $0["apps"] == nil }, "v2 snapshots reference inventory states instead of duplicating app arrays")
        let reloaded = try await SDKStatisticsStore(url: url).load()
        check(reloaded.snapshots.map(\.id) == migrated.snapshots.map(\.id), "migrated snapshot IDs and history survive reload")

        let protectedDirectory = directory.appendingPathComponent("existing-backup", isDirectory: true)
        try FileManager.default.createDirectory(at: protectedDirectory, withIntermediateDirectories: true)
        let protectedURL = protectedDirectory.appendingPathComponent("history.json")
        let protectedBackup = protectedURL.appendingPathExtension("v1-backup")
        let sentinel = Data("existing backup must stay unchanged".utf8)
        try sentinel.write(to: protectedBackup)
        try legacyBytes([first]).write(to: protectedURL)
        _ = try await SDKStatisticsStore(url: protectedURL).append(snapshot(1_700_000_004, [app("next")]))
        let preservedSentinel = try Data(contentsOf: protectedBackup)
        check(preservedSentinel == sentinel, "v1 migration never overwrites a pre-existing backup")

        let compactionURL = directory.appendingPathComponent("repeated-history.json")
        let baseApps = (0..<400).map { index in
            app("com.example.app-\(index)", title: "Example app \(index)", current: "27.1.2", build: "27.1.0", version: "1.0", appBuild: "100")
        }
        let repeatedSnapshots = (0..<120).map { index in
            SDKSnapshot(
                id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index + 1))!,
                date: Date(timeIntervalSince1970: 1_700_100_000 + Double(index * 3_600)),
                reason: index.isMultiple(of: 2) ? .background : .foreground,
                apps: baseApps
            )
        }
        let repeatedLegacyData = try legacyBytes(repeatedSnapshots)
        try repeatedLegacyData.write(to: compactionURL, options: .atomic)
        let repeatedAppended = try await SDKStatisticsStore(url: compactionURL).append(
            SDKSnapshot(id: UUID(uuidString: "00000000-0000-0000-0000-000000000999")!,
                        date: Date(timeIntervalSince1970: 1_700_100_000 + 120 * 3_600), reason: .background, apps: baseApps)
        )
        let compactedData = try Data(contentsOf: compactionURL)
        check(compactedData.count * 10 < repeatedLegacyData.count, "repeated hourly inventories produce a materially smaller v2 archive")
        check(repeatedAppended.snapshots.count == 121 && repeatedAppended.snapshots.allSatisfy { $0.apps.count == 400 }, "compaction retains every observation from every repeated capture")
        let compactedReload = try await SDKStatisticsStore(url: compactionURL).load()
        check(compactedReload.snapshots.count == 121 && compactedReload.snapshots.reduce(0) { $0 + $1.apps.count } == 48_400, "compact history reload restores every snapshot and observation")
        let compactRoot = try JSONSerialization.jsonObject(with: compactedData) as! [String: Any]
        check((compactRoot["states"] as! [[String: Any]]).count == 1, "unchanged inventories share one wire state across hourly snapshots")
    }

    private static func legacyBytes(_ snapshots: [SDKSnapshot]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(SDKStatisticsArchive(schemaVersion: 1, snapshots: snapshots))
    }

    private static func checkAppendFailure() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sdk-statistics-blocker-\(UUID().uuidString)")
        let sentinel = Data("preserve this file".utf8)
        try sentinel.write(to: directory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SDKStatisticsStore(url: directory.appendingPathComponent("history.json"))
        do {
            _ = try await store.append(snapshot(1_700_000_500, [app("blocked")]))
            check(false, "append should fail when the parent path is a file")
        } catch is SDKStatisticsError {
            let preserved = try Data(contentsOf: directory)
            check(preserved == sentinel, "failed atomic append leaves existing data untouched")
        }
    }

    private static func checkArchiveRejected(
        _ store: SDKStatisticsStore,
        url: URL,
        bytes: Data,
        message: String
    ) async throws {
        try bytes.write(to: url, options: .atomic)
        do {
            _ = try await store.load()
            check(false, message)
        } catch is SDKStatisticsError {
            let preserved = try Data(contentsOf: url)
            check(preserved == bytes, message)
        }
    }
}
#endif
