import Foundation

enum SDKScanReason: String, Codable {
    case launch
    case foreground
    case background
    case manual
    case applied
    case restored
    case operationRecovery
}

struct SDKAppObservation: Codable, Hashable, Identifiable {
    /// App identity is scoped to this scanner observation and is only included in detailed exports.
    let id: String
    let title: String
    let currentSDK: ReleaseTag
    let buildSDK: ReleaseTag?
    let appVersion: String?
    let appBuild: String?
    /// Recovery metadata recorded by SDKShift; this does not claim a verified developer SDK.
    let recordedOriginal: ReleaseTag?
    /// Current tag matches a saved SDKShift restore record; updates can make that record stale.
    let isOverridden: Bool
}

enum SDKMetric: String, CaseIterable, Codable {
    case current
    case build
}

enum SDKGrouping: String, CaseIterable {
    case minor
    case exact
}

enum SDKSupportGroup: String, CaseIterable, Codable {
    case older
    case ready
    case unknown
}

struct SDKSupportBucket: Identifiable {
    let group: SDKSupportGroup
    let count: Int
    let total: Int

    var id: String { group.rawValue }
    var percentage: Double {
        guard total > 0 else { return 0 }
        return min(100, max(0, Double(count) * 100 / Double(total)))
    }
}

struct SDKSnapshot: Codable, Identifiable {
    let id: UUID
    let date: Date
    let reason: SDKScanReason
    /// Apps observed by the scanner at this time, not an exhaustive installed-app inventory.
    let apps: [SDKAppObservation]

    init(date: Date = Date(), reason: SDKScanReason, apps: [SDKAppObservation]) {
        self.init(id: UUID(), date: date, reason: reason, apps: apps)
    }

    init(id: UUID, date: Date, reason: SDKScanReason, apps: [SDKAppObservation]) {
        self.id = id
        self.date = date
        self.reason = reason
        self.apps = apps
    }
}

struct SDKBucket: Identifiable {
    let sdk: ReleaseTag?
    let count: Int
    let total: Int

    var id: String { sdk?.description ?? "unknown" }
    var percentage: Double {
        guard total > 0 else { return 0 }
        return min(100, max(0, Double(count) * 100 / Double(total)))
    }
}

extension SDKSnapshot {
    static let supportCutoff = ReleaseTag(major: 27, minor: 1, patch: 0)

    func distribution(metric: SDKMetric, grouping: SDKGrouping) -> [SDKBucket] {
        var counts: [ReleaseTag: Int] = [:]
        var unknownCount = 0

        for app in apps {
            guard let tag = SDKStatisticsOrdering.tag(for: app, metric: metric) else {
                unknownCount += 1
                continue
            }
            let key = SDKStatisticsOrdering.grouped(tag, by: grouping)
            counts[key, default: 0] += 1
        }

        let known = counts.keys.sorted(by: >).map { sdk in
            SDKBucket(sdk: sdk, count: counts[sdk, default: 0], total: apps.count)
        }
        guard unknownCount > 0 else { return known }
        return known + [SDKBucket(sdk: nil, count: unknownCount, total: apps.count)]
    }

    func apps(in bucket: SDKBucket, metric: SDKMetric, grouping: SDKGrouping) -> [SDKAppObservation] {
        apps.filter { app in
            guard let bucketSDK = bucket.sdk else {
                return SDKStatisticsOrdering.tag(for: app, metric: metric) == nil
            }
            guard let tag = SDKStatisticsOrdering.tag(for: app, metric: metric) else { return false }
            return SDKStatisticsOrdering.grouped(tag, by: grouping) == bucketSDK
        }.sorted(by: SDKStatisticsOrdering.observationOrder)
    }

    func supportDistribution(metric: SDKMetric) -> [SDKSupportBucket] {
        var counts = Dictionary(uniqueKeysWithValues: SDKSupportGroup.allCases.map { ($0, 0) })
        for app in apps {
            guard let tag = SDKStatisticsOrdering.tag(for: app, metric: metric) else {
                counts[.unknown, default: 0] += 1
                continue
            }
            counts[tag < Self.supportCutoff ? .older : .ready, default: 0] += 1
        }
        return SDKSupportGroup.allCases.map {
            SDKSupportBucket(group: $0, count: counts[$0, default: 0], total: apps.count)
        }
    }

    func apps(in group: SDKSupportGroup, metric: SDKMetric) -> [SDKAppObservation] {
        apps.filter { app in
            guard let tag = SDKStatisticsOrdering.tag(for: app, metric: metric) else {
                return group == .unknown
            }
            switch group {
            case .older: return tag < Self.supportCutoff
            case .ready: return tag >= Self.supportCutoff
            case .unknown: return false
            }
        }.sorted(by: SDKStatisticsOrdering.observationOrder)
    }
}

enum SDKThresholdDirection: String, CaseIterable {
    case reached
    case dropped
}

/// Derived from adjacent observations, so an upgrade and a later regression are both retained.
/// Missing apps and missing build evidence are not threshold crossings.
struct SDKThresholdChange: Identifiable {
    let snapshotID: UUID
    let previousDate: Date
    let date: Date
    let reason: SDKScanReason
    let metric: SDKMetric
    let before: SDKAppObservation
    let after: SDKAppObservation
    let previousSDK: ReleaseTag
    let sdk: ReleaseTag
    let direction: SDKThresholdDirection

    var id: String { snapshotID.uuidString + ":" + after.id }
    var hasOverrideEvidence: Bool { metric == .current && (before.isOverridden || after.isOverridden) }
}

struct SDKSupportTrendPoint: Identifiable {
    let snapshot: SDKSnapshot
    let day: Date
    let older: Double
    let ready: Double
    let unknown: Double
    var id: UUID { snapshot.id }
    var readyUpperBound: Double { min(100, older + ready) }
}

struct SDKSupportTrendSegment: Identifiable {
    let id: UUID
    var points: [SDKSupportTrendPoint]
}

enum SDKSupportHistory {
    /// Snap inspection to evidence on the chart, including across unscanned days.
    /// Equal distances choose the earlier point, independent of input ordering.
    static func nearestPoint(to date: Date, in segments: [SDKSupportTrendSegment]) -> SDKSupportTrendPoint? {
        segments.flatMap(\.points).min {
            let left = abs($0.day.timeIntervalSince(date))
            let right = abs($1.day.timeIntervalSince(date))
            return left == right ? $0.day < $1.day : left < right
        }
    }

    static func changes(_ snapshots: [SDKSnapshot], metric: SDKMetric,
                        since start: Date = .distantPast, includeOverrides: Bool = false) -> [SDKThresholdChange] {
        let ordered = snapshots.sorted(by: SDKStatisticsOrdering.snapshotOrder)
        guard ordered.count > 1 else { return [] }
        var result: [SDKThresholdChange] = []
        for (previous, current) in zip(ordered, ordered.dropFirst()) {
            if Task.isCancelled { return [] }
            guard current.date >= start, current.date > previous.date else { continue }
            let before = Dictionary(uniqueKeysWithValues: previous.apps.map { ($0.id, $0) })
            for app in current.apps {
                guard let old = before[app.id],
                      let oldSDK = SDKStatisticsOrdering.tag(for: old, metric: metric),
                      let newSDK = SDKStatisticsOrdering.tag(for: app, metric: metric) else { continue }
                let wasReady = oldSDK >= SDKSnapshot.supportCutoff
                let isReady = newSDK >= SDKSnapshot.supportCutoff
                guard wasReady != isReady else { continue }
                let change = SDKThresholdChange(snapshotID: current.id, previousDate: previous.date,
                    date: current.date, reason: current.reason, metric: metric, before: old, after: app,
                    previousSDK: oldSDK, sdk: newSDK, direction: isReady ? .reached : .dropped)
                if includeOverrides || !change.hasOverrideEvidence { result.append(change) }
            }
        }
        return result.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            let order = $0.after.title.localizedStandardCompare($1.after.title)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    /// One actual observation per local calendar day, joined in a single continuous filled chart.
    /// Connecting unscanned days is visual interpolation only; no observations are added to history.
    static func trend(_ snapshots: [SDKSnapshot], metric: SDKMetric,
                      calendar: Calendar = .current) -> [SDKSupportTrendSegment] {
        let days = Dictionary(grouping: snapshots) { calendar.startOfDay(for: $0.date) }
        let daily = days.values.compactMap { $0.max(by: SDKStatisticsOrdering.snapshotOrder) }
            .sorted(by: SDKStatisticsOrdering.snapshotOrder)
        var points: [SDKSupportTrendPoint] = []
        for snapshot in daily where !snapshot.apps.isEmpty {
            let buckets = snapshot.supportDistribution(metric: metric)
            let point = SDKSupportTrendPoint(snapshot: snapshot, day: calendar.startOfDay(for: snapshot.date),
                older: buckets[0].percentage, ready: buckets[1].percentage, unknown: buckets[2].percentage)
            points.append(point)
        }
        guard let first = points.first else { return [] }
        return [SDKSupportTrendSegment(id: first.id, points: points)]
    }
}

struct SDKStatisticsArchive: Codable {
    var schemaVersion: Int = 2
    var snapshots: [SDKSnapshot] = []
}

private struct SDKStatisticsLegacyArchive: Codable {
    let schemaVersion: Int
    let snapshots: [SDKSnapshot]
}

private struct SDKStatisticsWireArchive: Codable {
    let schemaVersion: Int
    let states: [SDKStatisticsWireState]
    let snapshots: [SDKStatisticsWireSnapshot]
}

private struct SDKStatisticsWireState: Codable {
    let id: Int
    let apps: [SDKAppObservation]
}

private struct SDKStatisticsWireSnapshot: Codable {
    let id: UUID
    let date: Date
    let reason: SDKScanReason
    let stateID: Int
}

enum SDKStatisticsError: Error, LocalizedError {
    case archiveReadFailed
    case archiveWriteFailed
    case corruptArchive
    case archiveTooLarge
    case unsupportedSchemaVersion(Int)
    case futureSchemaVersion(Int)
    case invalidSnapshot
    case duplicateSnapshotID(UUID)
    case duplicateStateID(Int)
    case missingStateReference(Int)
    case duplicateObservationID(snapshotID: UUID, appID: String)

    var errorDescription: String? {
        switch self {
        case .archiveReadFailed:
            return "The SDK statistics archive could not be read."
        case .archiveWriteFailed:
            return "The SDK statistics archive could not be written atomically."
        case .corruptArchive:
            return "The SDK statistics archive is corrupt or fails integrity checks."
        case .archiveTooLarge:
            return "The SDK statistics archive exceeds its supported size."
        case .unsupportedSchemaVersion(let version):
            return "SDK statistics schema version \(version) is not supported."
        case .futureSchemaVersion(let version):
            return "SDK statistics schema version \(version) is newer than this app supports."
        case .invalidSnapshot:
            return "A snapshot contains invalid or out-of-range data."
        case .duplicateSnapshotID(let id):
            return "The SDK statistics archive contains duplicate snapshot ID \(id.uuidString)."
        case .duplicateStateID(let id):
            return "The SDK statistics archive contains duplicate inventory state ID \(id)."
        case .missingStateReference(let id):
            return "The SDK statistics archive references missing inventory state ID \(id)."
        case .duplicateObservationID(let snapshotID, _):
            return "Snapshot \(snapshotID.uuidString) contains duplicate app observations."
        }
    }
}

actor SDKStatisticsStore {
    private static let currentSchemaVersion = 2
    private static let maximumArchiveBytes = 64 * 1024 * 1024
    private static let maximumSnapshots = 50_000
    private static let maximumAppsPerSnapshot = 20_000
    private static let maximumUniqueStateObservations = 1_000_000
    private static let maximumLegacyObservations = 1_000_000
    private static let appFieldNames: Set<String> = [
        "id", "title", "currentSDK", "buildSDK", "appVersion", "appBuild", "recordedOriginal", "isOverridden"
    ]
    private static let minimumDate = -62_135_596_800.0
    private static let maximumDate = 253_402_300_799.0

    private let url: URL

    static var defaultURL: URL {
        let supportDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return supportDirectory
            .appendingPathComponent("SDKStatistics", isDirectory: true)
            .appendingPathComponent("history-v1.json", isDirectory: false)
    }

    init(url: URL) {
        self.url = url
    }

    func load() throws -> SDKStatisticsArchive {
        try readArchive().archive
    }

    func append(_ snapshot: SDKSnapshot, cancelled: @Sendable () -> Bool = { false }) throws -> SDKStatisticsArchive {
        guard !cancelled() else { throw CancellationError() }
        let loaded = try readArchive()
        guard !cancelled() else { throw CancellationError() }
        let existing = loaded.archive
        try Self.validate(snapshot)
        guard !existing.snapshots.contains(where: { $0.id == snapshot.id }) else {
            throw SDKStatisticsError.duplicateSnapshotID(snapshot.id)
        }

        var candidate = existing
        guard candidate.snapshots.count < Self.maximumSnapshots else {
            throw SDKStatisticsError.archiveTooLarge
        }
        candidate.snapshots.append(snapshot)
        candidate.snapshots.sort(by: SDKStatisticsOrdering.snapshotOrder)

        let wireArchive = try Self.makeWireArchive(candidate, cancelled: cancelled)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        let data: Data
        do {
            data = try encoder.encode(wireArchive)
        } catch {
            throw SDKStatisticsError.archiveWriteFailed
        }
        guard data.count <= Self.maximumArchiveBytes else { throw SDKStatisticsError.archiveTooLarge }
        guard !cancelled() else { throw CancellationError() }

        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if loaded.sourceSchemaVersion == 1 { try preserveLegacyBackup() }
            guard !cancelled() else { throw CancellationError() }
            try data.write(to: url, options: .atomic)
        } catch {
            if error is CancellationError { throw error }
            if let error = error as? SDKStatisticsError { throw error }
            throw SDKStatisticsError.archiveWriteFailed
        }
        return candidate
    }

    private func preserveLegacyBackup() throws {
        let backupURL = url.appendingPathExtension("v1-backup")
        do {
            try FileManager.default.linkItem(at: url, to: backupURL)
        } catch {
            // A previous migration backup is intentionally immutable.
            if FileManager.default.fileExists(atPath: backupURL.path),
               let attributes = try? FileManager.default.attributesOfItem(atPath: backupURL.path),
               attributes[.type] as? FileAttributeType == .typeRegular {
                return
            }
            throw SDKStatisticsError.archiveWriteFailed
        }
    }

    private func readArchive() throws -> (archive: SDKStatisticsArchive, sourceSchemaVersion: Int) {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else {
            return (SDKStatisticsArchive(), Self.currentSchemaVersion)
        }

        do {
            if let attributes = try? fileManager.attributesOfItem(atPath: url.path),
               let size = attributes[.size] as? NSNumber,
               size.intValue > Self.maximumArchiveBytes {
                throw SDKStatisticsError.archiveTooLarge
            }
        } catch let error as SDKStatisticsError {
            throw error
        } catch {
            throw SDKStatisticsError.archiveReadFailed
        }

        let data: Data
        do {
            data = try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            throw SDKStatisticsError.archiveReadFailed
        }
        guard data.count <= Self.maximumArchiveBytes else { throw SDKStatisticsError.archiveTooLarge }

        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw SDKStatisticsError.corruptArchive
        }
        guard let object = root as? [String: Any],
              let version = object["schemaVersion"] as? Int else {
            throw SDKStatisticsError.corruptArchive
        }
        if version > Self.currentSchemaVersion { throw SDKStatisticsError.futureSchemaVersion(version) }
        switch version {
        case 1:
            try Self.preflightLegacy(object)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .millisecondsSince1970
            let legacy: SDKStatisticsLegacyArchive
            do {
                legacy = try decoder.decode(SDKStatisticsLegacyArchive.self, from: data)
            } catch {
                throw SDKStatisticsError.corruptArchive
            }
            try Self.validate(legacy)
            var snapshots = legacy.snapshots
            snapshots.sort(by: SDKStatisticsOrdering.snapshotOrder)
            return (SDKStatisticsArchive(schemaVersion: Self.currentSchemaVersion, snapshots: snapshots), 1)
        case Self.currentSchemaVersion:
            try Self.preflightWire(object)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .millisecondsSince1970
            let wire: SDKStatisticsWireArchive
            do {
                wire = try decoder.decode(SDKStatisticsWireArchive.self, from: data)
            } catch {
                throw SDKStatisticsError.corruptArchive
            }
            return (try Self.materialize(wire), Self.currentSchemaVersion)
        default:
            throw SDKStatisticsError.unsupportedSchemaVersion(version)
        }
    }

    private static func preflightLegacy(_ object: [String: Any]) throws {
        guard Set(object.keys) == Set(["schemaVersion", "snapshots"]) else {
            throw SDKStatisticsError.corruptArchive
        }
        guard let snapshots = object["snapshots"] as? [Any], snapshots.count <= maximumSnapshots else {
            throw SDKStatisticsError.corruptArchive
        }
        var totalObservations = 0
        for item in snapshots {
            guard let snapshot = item as? [String: Any],
                  Set(snapshot.keys) == Set(["id", "date", "reason", "apps"]),
                  let apps = snapshot["apps"] as? [Any],
                  apps.count <= maximumAppsPerSnapshot else {
                throw SDKStatisticsError.corruptArchive
            }
            guard let id = snapshot["id"] as? String, UUID(uuidString: id) != nil,
                  let date = snapshot["date"] as? NSNumber, date.doubleValue.isFinite,
                  let reason = snapshot["reason"] as? String, SDKScanReason(rawValue: reason) != nil else {
                throw SDKStatisticsError.corruptArchive
            }
            totalObservations += apps.count
            guard totalObservations <= maximumLegacyObservations else {
                throw SDKStatisticsError.archiveTooLarge
            }
            try preflightApps(apps)
        }
    }

    private static func preflightWire(_ object: [String: Any]) throws {
        guard Set(object.keys) == Set(["schemaVersion", "states", "snapshots"]),
              let states = object["states"] as? [Any], states.count <= maximumSnapshots,
              let snapshots = object["snapshots"] as? [Any], snapshots.count <= maximumSnapshots else {
            throw SDKStatisticsError.corruptArchive
        }
        var stateIDs = Set<Int>()
        var totalUniqueObservations = 0
        for value in states {
            guard let state = value as? [String: Any], Set(state.keys) == Set(["id", "apps"]),
                  let id = state["id"] as? Int, id >= 0,
                  let apps = state["apps"] as? [Any], apps.count <= maximumAppsPerSnapshot else {
                throw SDKStatisticsError.corruptArchive
            }
            guard stateIDs.insert(id).inserted else { throw SDKStatisticsError.duplicateStateID(id) }
            totalUniqueObservations += apps.count
            guard totalUniqueObservations <= maximumUniqueStateObservations else {
                throw SDKStatisticsError.archiveTooLarge
            }
            try preflightApps(apps)
        }
        var referencedStateIDs = Set<Int>()
        for value in snapshots {
            guard let snapshot = value as? [String: Any],
                  Set(snapshot.keys) == Set(["id", "date", "reason", "stateID"]),
                  let id = snapshot["id"] as? String, UUID(uuidString: id) != nil,
                  let date = snapshot["date"] as? NSNumber, date.doubleValue.isFinite,
                  let reason = snapshot["reason"] as? String, SDKScanReason(rawValue: reason) != nil,
                  let stateID = snapshot["stateID"] as? Int else {
                throw SDKStatisticsError.corruptArchive
            }
            guard stateIDs.contains(stateID) else { throw SDKStatisticsError.missingStateReference(stateID) }
            referencedStateIDs.insert(stateID)
        }
        guard referencedStateIDs == stateIDs else { throw SDKStatisticsError.corruptArchive }
    }

    private static func preflightApps(_ values: [Any]) throws {
        for value in values {
            guard let app = value as? [String: Any],
                  Set(app.keys).isSubset(of: appFieldNames),
                  app["id"] is String,
                  app["title"] is String,
                  app["isOverridden"] != nil,
                  validTagObject(app["currentSDK"]),
                  validOptionalTagObject(app["buildSDK"]),
                  validOptionalTagObject(app["recordedOriginal"]),
                  validOptionalString(app["appVersion"]),
                  validOptionalString(app["appBuild"]) else {
                throw SDKStatisticsError.corruptArchive
            }
        }
    }

    private static func validTagObject(_ value: Any?) -> Bool {
        guard let object = value as? [String: Any] else { return false }
        return Set(object.keys) == Set(["major", "minor", "patch"])
    }

    private static func validOptionalTagObject(_ value: Any?) -> Bool {
        guard let value else { return true }
        return value is NSNull || validTagObject(value)
    }

    private static func validOptionalString(_ value: Any?) -> Bool {
        guard let value else { return true }
        return value is NSNull || value is String
    }

    private static func validate(_ legacy: SDKStatisticsLegacyArchive) throws {
        guard legacy.schemaVersion == 1 else { throw SDKStatisticsError.corruptArchive }
        guard legacy.snapshots.count <= maximumSnapshots else { throw SDKStatisticsError.archiveTooLarge }
        var totalObservations = 0
        var seenSnapshotIDs = Set<UUID>()
        for snapshot in legacy.snapshots {
            guard seenSnapshotIDs.insert(snapshot.id).inserted else {
                throw SDKStatisticsError.duplicateSnapshotID(snapshot.id)
            }
            try validate(snapshot)
            totalObservations += snapshot.apps.count
            guard totalObservations <= maximumLegacyObservations else {
                throw SDKStatisticsError.archiveTooLarge
            }
        }
    }

    private static func materialize(_ wire: SDKStatisticsWireArchive) throws -> SDKStatisticsArchive {
        guard wire.schemaVersion == currentSchemaVersion else { throw SDKStatisticsError.corruptArchive }
        guard wire.snapshots.count <= maximumSnapshots, wire.states.count <= maximumSnapshots else {
            throw SDKStatisticsError.archiveTooLarge
        }
        var inventories: [Int: [SDKAppObservation]] = [:]
        var distinctInventories = Set<[SDKAppObservation]>()
        var totalUniqueObservations = 0
        var stateIDs = Set<Int>()
        var firstSnapshotByStateID: [Int: UUID] = [:]
        var seenSnapshotIDs = Set<UUID>()
        for reference in wire.snapshots {
            guard seenSnapshotIDs.insert(reference.id).inserted else {
                throw SDKStatisticsError.duplicateSnapshotID(reference.id)
            }
            firstSnapshotByStateID[reference.stateID] = firstSnapshotByStateID[reference.stateID] ?? reference.id
        }
        for state in wire.states {
            guard state.id >= 0 else { throw SDKStatisticsError.corruptArchive }
            guard stateIDs.insert(state.id).inserted else { throw SDKStatisticsError.duplicateStateID(state.id) }
            guard let snapshotID = firstSnapshotByStateID[state.id] else { throw SDKStatisticsError.corruptArchive }
            guard state.apps == state.apps.sorted(by: SDKStatisticsOrdering.observationOrder) else {
                throw SDKStatisticsError.corruptArchive
            }
            try validateInventory(state.apps, snapshotID: snapshotID)
            guard distinctInventories.insert(state.apps).inserted else { throw SDKStatisticsError.corruptArchive }
            totalUniqueObservations += state.apps.count
            guard totalUniqueObservations <= maximumUniqueStateObservations else {
                throw SDKStatisticsError.archiveTooLarge
            }
            inventories[state.id] = state.apps
        }
        guard stateIDs == Set(firstSnapshotByStateID.keys) else {
            throw SDKStatisticsError.corruptArchive
        }

        var snapshots: [SDKSnapshot] = []
        snapshots.reserveCapacity(wire.snapshots.count)
        for reference in wire.snapshots {
            guard let apps = inventories[reference.stateID] else {
                throw SDKStatisticsError.missingStateReference(reference.stateID)
            }
            try validateSnapshotMetadata(date: reference.date, appCount: apps.count)
            snapshots.append(SDKSnapshot(id: reference.id, date: reference.date, reason: reference.reason, apps: apps))
        }
        snapshots.sort(by: SDKStatisticsOrdering.snapshotOrder)
        return SDKStatisticsArchive(schemaVersion: currentSchemaVersion, snapshots: snapshots)
    }

    private static func makeWireArchive(_ archive: SDKStatisticsArchive, cancelled: @Sendable () -> Bool) throws -> SDKStatisticsWireArchive {
        guard archive.snapshots.count <= maximumSnapshots else { throw SDKStatisticsError.archiveTooLarge }
        var stateIDByInventory: [[SDKAppObservation]: Int] = [:]
        var states: [SDKStatisticsWireState] = []
        var references: [SDKStatisticsWireSnapshot] = []
        var totalUniqueObservations = 0
        references.reserveCapacity(archive.snapshots.count)

        for snapshot in archive.snapshots.sorted(by: SDKStatisticsOrdering.snapshotOrder) {
            guard !cancelled() else { throw CancellationError() }
            try validateSnapshotMetadata(date: snapshot.date, appCount: snapshot.apps.count)
            let stateID: Int
            if let existing = stateIDByInventory[snapshot.apps] {
                stateID = existing
            } else {
                let apps = snapshot.apps.sorted(by: SDKStatisticsOrdering.observationOrder)
                if let existing = stateIDByInventory[apps] {
                    stateID = existing
                } else {
                    try validateInventory(apps, snapshotID: snapshot.id)
                    totalUniqueObservations += apps.count
                    guard totalUniqueObservations <= maximumUniqueStateObservations else {
                        throw SDKStatisticsError.archiveTooLarge
                    }
                    stateID = states.count
                    stateIDByInventory[apps] = stateID
                    states.append(SDKStatisticsWireState(id: stateID, apps: apps))
                }
            }
            references.append(SDKStatisticsWireSnapshot(
                id: snapshot.id,
                date: snapshot.date,
                reason: snapshot.reason,
                stateID: stateID
            ))
        }
        return SDKStatisticsWireArchive(schemaVersion: currentSchemaVersion, states: states, snapshots: references)
    }

    private static func validate(_ snapshot: SDKSnapshot) throws {
        try validateSnapshotMetadata(date: snapshot.date, appCount: snapshot.apps.count)
        try validateInventory(snapshot.apps, snapshotID: snapshot.id)
    }

    private static func validateSnapshotMetadata(date: Date, appCount: Int) throws {
        let timestamp = date.timeIntervalSince1970
        guard timestamp.isFinite,
              (minimumDate...maximumDate).contains(timestamp),
              appCount <= maximumAppsPerSnapshot else {
            throw SDKStatisticsError.invalidSnapshot
        }
    }

    private static func validateInventory(_ apps: [SDKAppObservation], snapshotID: UUID) throws {
        var seenAppIDs = Set<String>()
        for app in apps {
            guard !app.id.isEmpty,
                  app.id.utf8.count <= 4_096,
                  app.title.utf8.count <= 16_384,
                  (app.appVersion?.utf8.count ?? 0) <= 4_096,
                  (app.appBuild?.utf8.count ?? 0) <= 4_096,
                  app.currentSDK.isValid,
                  app.buildSDK.map(\.isValid) ?? true,
                  app.recordedOriginal.map(\.isValid) ?? true else {
                throw SDKStatisticsError.invalidSnapshot
            }
            guard seenAppIDs.insert(app.id).inserted else {
                throw SDKStatisticsError.duplicateObservationID(snapshotID: snapshotID, appID: app.id)
            }
        }
    }
}

enum SDKStatisticsExport {
    private static let currentSchemaVersion = 1
    private static let observedScope = "scanner-observed user apps"
    private static let currentProvenance = "scanner-observed LaunchServices tag; may include overrides"
    private static let buildProvenance = "installed executable iOS build SDK load command"
    private static let buildMissingProvenance = "unknown; installed executable unavailable or unsupported"
    private static let recordedOriginalProvenance = "recorded recovery metadata; not independently verified"

    static func summaryCSV(
        _ snapshots: [SDKSnapshot],
        metric: SDKMetric,
        grouping: SDKGrouping
    ) -> Data {
        let header = [
            "timestamp_utc", "snapshot_id", "reason", "coverage_scanner_observed_apps",
            "metric", "sdk_bucket", "count", "total", "percentage", "grouping", "coverage_scope"
        ]
        var rows = [header.map { csvCell($0) }.joined(separator: ",")]
        for snapshot in ordered(snapshots) {
            let buckets = snapshot.distribution(metric: metric, grouping: grouping)
            let exportBuckets: [SDKBucket?] = buckets.isEmpty ? [nil] : buckets.map(Optional.some)
            for bucket in exportBuckets {
                let cells = [
                    csvCell(iso8601(snapshot.date)),
                    csvCell(snapshot.id.uuidString.lowercased()),
                    csvCell(snapshot.reason.rawValue),
                    csvCell(String(snapshot.apps.count)),
                    csvCell(metric.rawValue),
                    csvCell(bucket.map { bucketLabel($0, grouping: grouping) } ?? ""),
                    csvCell(String(bucket?.count ?? 0)),
                    csvCell(String(bucket?.total ?? 0)),
                    csvCell(percentage(bucket?.percentage ?? 0)),
                    csvCell(grouping.rawValue),
                    csvCell(observedScope)
                ]
                rows.append(cells.joined(separator: ","))
            }
        }
        return Data((rows.joined(separator: "\r\n") + "\r\n").utf8)
    }

    static func supportCSV(_ snapshots: [SDKSnapshot], metric: SDKMetric) -> Data {
        let header = [
            "timestamp_utc", "snapshot_id", "reason", "coverage_scanner_observed_apps",
            "metric", "cutoff", "group", "count", "total", "percentage", "coverage_scope"
        ]
        var rows = [header.map { csvCell($0) }.joined(separator: ",")]
        for snapshot in ordered(snapshots) {
            for bucket in snapshot.supportDistribution(metric: metric) {
                let cells = [
                    csvCell(iso8601(snapshot.date)),
                    csvCell(snapshot.id.uuidString.lowercased()),
                    csvCell(snapshot.reason.rawValue),
                    csvCell(String(snapshot.apps.count)),
                    csvCell(metric.rawValue),
                    csvCell(SDKSnapshot.supportCutoff.description),
                    csvCell(bucket.group.rawValue),
                    csvCell(String(bucket.count)),
                    csvCell(String(bucket.total)),
                    csvCell(percentage(bucket.percentage)),
                    csvCell(observedScope)
                ]
                rows.append(cells.joined(separator: ","))
            }
        }
        return Data((rows.joined(separator: "\r\n") + "\r\n").utf8)
    }

    static func thresholdChangesCSV(_ changes: [SDKThresholdChange]) -> Data {
        var rows = ["observed_at_utc,previous_observation_utc,snapshot_id,metric,direction,cutoff,app_id,app_title,previous_sdk,sdk,previous_app_version,app_version,previous_app_build,app_build,matching_override_evidence,scan_reason"]
        for change in changes {
            let fields = [
                iso8601(change.date), iso8601(change.previousDate), change.snapshotID.uuidString.lowercased(),
                change.metric.rawValue, change.direction.rawValue, SDKSnapshot.supportCutoff.description,
                change.after.id, change.after.title, change.previousSDK.description, change.sdk.description,
                change.before.appVersion ?? "", change.after.appVersion ?? "",
                change.before.appBuild ?? "", change.after.appBuild ?? "",
                change.hasOverrideEvidence ? "true" : "false", change.reason.rawValue
            ]
            rows.append(fields.map { csvCell($0, userControlled: true) }.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\r\n") + "\r\n").utf8)
    }

    static func observationsCSV(_ snapshots: [SDKSnapshot]) -> Data {
        let header = [
            "timestamp_utc", "snapshot_id", "reason", "coverage_scanner_observed_apps",
            "app_id", "app_title", "app_version", "app_build", "current_sdk",
            "current_sdk_provenance", "build_sdk", "build_sdk_provenance",
            "recorded_original_sdk", "recorded_original_sdk_provenance", "is_overridden", "override_marker_provenance"
        ]
        var rows = [header.map { csvCell($0) }.joined(separator: ",")]
        for snapshot in ordered(snapshots) {
            for app in snapshot.apps.sorted(by: SDKStatisticsOrdering.observationOrder) {
                let cells = [
                    csvCell(iso8601(snapshot.date)),
                    csvCell(snapshot.id.uuidString.lowercased()),
                    csvCell(snapshot.reason.rawValue),
                    csvCell(String(snapshot.apps.count)),
                    csvCell(app.id, userControlled: true),
                    csvCell(app.title, userControlled: true),
                    csvCell(app.appVersion ?? "", userControlled: true),
                    csvCell(app.appBuild ?? "", userControlled: true),
                    csvCell(app.currentSDK.description),
                    csvCell(currentProvenance),
                    csvCell(app.buildSDK?.description ?? ""),
                    csvCell(app.buildSDK == nil ? buildMissingProvenance : buildProvenance),
                    csvCell(app.recordedOriginal?.description ?? ""),
                    csvCell(app.recordedOriginal == nil ? "not recorded" : recordedOriginalProvenance),
                    csvCell(app.isOverridden ? "true" : "false"),
                    csvCell(app.isOverridden ? "current tag matches a saved SDKShift restore record; may predate app update" : "no matching restore record")
                ]
                rows.append(cells.joined(separator: ","))
            }
        }
        return Data((rows.joined(separator: "\r\n") + "\r\n").utf8)
    }

    static func json(_ snapshots: [SDKSnapshot], includeAppDetails: Bool) throws -> Data {
        let records = ordered(snapshots).map { snapshot in
            ExportSnapshot(
                id: snapshot.id.uuidString.lowercased(),
                timestampUTC: iso8601(snapshot.date),
                reason: snapshot.reason.rawValue,
                coverage: ExportCoverage(scope: observedScope, observedApps: snapshot.apps.count),
                distributions: ExportDistributions(
                    current: metricDistribution(snapshot, metric: .current),
                    build: metricDistribution(snapshot, metric: .build)
                ),
                observations: includeAppDetails
                    ? snapshot.apps.sorted(by: SDKStatisticsOrdering.observationOrder).map(exportObservation)
                    : nil
            )
        }
        let document = ExportDocument(
            schemaVersion: currentSchemaVersion,
            provenanceNotes: [
                "Snapshots contain scanner-observed user apps only; an absent app is not confirmed uninstalled.",
                "Current SDK values are LaunchServices tags and may include SDKShift or other tool overrides.",
                "Build SDKs are read from accessible installed executable iOS load commands; missing evidence is unknown.",
                "A recorded original SDK is recovery metadata and is not independently verified.",
                "isOverridden means a current tag matches a saved SDKShift restore record; app updates may make the record stale.",
                "Support groups use the fixed 27.1.0 SDK tag cutoff; this threshold does not prove actual UI compatibility.",
                "Support Unknown is separate and means the selected SDK measurement is missing or unverifiable; recorded originals are not used."
            ],
            snapshots: records
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(document)
    }

    private static func metricDistribution(_ snapshot: SDKSnapshot, metric: SDKMetric) -> ExportMetricDistribution {
        ExportMetricDistribution(
            minor: snapshot.distribution(metric: metric, grouping: .minor).map { exportBucket($0, grouping: .minor) },
            exact: snapshot.distribution(metric: metric, grouping: .exact).map { exportBucket($0, grouping: .exact) },
            support: snapshot.supportDistribution(metric: metric).map(exportSupportBucket)
        )
    }

    private static func exportSupportBucket(_ bucket: SDKSupportBucket) -> ExportSupportBucket {
        ExportSupportBucket(
            group: bucket.group.rawValue,
            count: bucket.count,
            total: bucket.total,
            percentage: bucket.percentage
        )
    }

    private static func exportBucket(_ bucket: SDKBucket, grouping: SDKGrouping) -> ExportBucket {
        ExportBucket(
            sdk: bucket.sdk.map { bucketLabel($0, grouping: grouping) },
            label: bucket.sdk.map { bucketLabel($0, grouping: grouping) } ?? "Unknown",
            count: bucket.count,
            total: bucket.total,
            percentage: bucket.percentage
        )
    }

    private static func exportObservation(_ app: SDKAppObservation) -> ExportObservation {
        ExportObservation(
            id: app.id,
            title: app.title,
            appVersion: app.appVersion,
            appBuild: app.appBuild,
            currentSDK: app.currentSDK.description,
            currentSDKProvenance: currentProvenance,
            buildSDK: app.buildSDK?.description,
            buildSDKProvenance: app.buildSDK == nil ? buildMissingProvenance : buildProvenance,
            recordedOriginalSDK: app.recordedOriginal?.description,
            recordedOriginalSDKProvenance: app.recordedOriginal == nil ? "not recorded" : recordedOriginalProvenance,
            isOverridden: app.isOverridden
        )
    }

    private static func bucketLabel(_ bucket: SDKBucket, grouping: SDKGrouping) -> String {
        guard let sdk = bucket.sdk else { return "Unknown" }
        return bucketLabel(sdk, grouping: grouping)
    }

    private static func bucketLabel(_ sdk: ReleaseTag, grouping: SDKGrouping) -> String {
        switch grouping {
        case .minor: return "\(sdk.major).\(sdk.minor)"
        case .exact: return sdk.description
        }
    }

    private static func ordered(_ snapshots: [SDKSnapshot]) -> [SDKSnapshot] {
        snapshots.sorted(by: SDKStatisticsOrdering.snapshotOrder)
    }

    private static func csvCell(_ raw: String, userControlled: Bool = false) -> String {
        var value = raw
        if userControlled {
            let firstNonWhitespace = raw.unicodeScalars.first {
                !CharacterSet.whitespacesAndNewlines.contains($0)
            }
            let formulaStart = firstNonWhitespace.map { "=+-@".unicodeScalars.contains($0) } ?? false
            let startsWithControl = raw.unicodeScalars.first.map {
                $0.value == 9 || $0.value == 10 || $0.value == 13
            } ?? false
            if formulaStart || startsWithControl { value = "'" + value }
        }
        if value.contains(",") || value.contains("\"") || value.contains("\r") || value.contains("\n") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private static func percentage(_ value: Double) -> String {
        String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private static func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

private enum SDKStatisticsOrdering {
    static func tag(for app: SDKAppObservation, metric: SDKMetric) -> ReleaseTag? {
        switch metric {
        case .current: return app.currentSDK
        case .build: return app.buildSDK
        }
    }

    static func grouped(_ tag: ReleaseTag, by grouping: SDKGrouping) -> ReleaseTag {
        switch grouping {
        case .minor: return ReleaseTag(major: tag.major, minor: tag.minor, patch: 0)
        case .exact: return tag
        }
    }

    static func snapshotOrder(_ lhs: SDKSnapshot, _ rhs: SDKSnapshot) -> Bool {
        if lhs.date != rhs.date { return lhs.date < rhs.date }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    static func observationOrder(_ lhs: SDKAppObservation, _ rhs: SDKAppObservation) -> Bool {
        if lhs.id != rhs.id { return lhs.id < rhs.id }
        if lhs.title != rhs.title { return lhs.title < rhs.title }
        if lhs.currentSDK != rhs.currentSDK { return lhs.currentSDK > rhs.currentSDK }
        if lhs.buildSDK != rhs.buildSDK { return (lhs.buildSDK?.description ?? "") < (rhs.buildSDK?.description ?? "") }
        if lhs.appVersion != rhs.appVersion { return (lhs.appVersion ?? "") < (rhs.appVersion ?? "") }
        if lhs.appBuild != rhs.appBuild { return (lhs.appBuild ?? "") < (rhs.appBuild ?? "") }
        if lhs.recordedOriginal != rhs.recordedOriginal {
            return (lhs.recordedOriginal?.description ?? "") < (rhs.recordedOriginal?.description ?? "")
        }
        return !lhs.isOverridden && rhs.isOverridden
    }
}

private struct ExportDocument: Encodable {
    let schemaVersion: Int
    let provenanceNotes: [String]
    let snapshots: [ExportSnapshot]
}

private struct ExportSnapshot: Encodable {
    let id: String
    let timestampUTC: String
    let reason: String
    let coverage: ExportCoverage
    let distributions: ExportDistributions
    let observations: [ExportObservation]?
}

private struct ExportCoverage: Encodable {
    let scope: String
    let observedApps: Int
}

private struct ExportDistributions: Encodable {
    let current: ExportMetricDistribution
    let build: ExportMetricDistribution
}

private struct ExportMetricDistribution: Encodable {
    let minor: [ExportBucket]
    let exact: [ExportBucket]
    let support: [ExportSupportBucket]
}

private struct ExportSupportBucket: Encodable {
    let group: String
    let count: Int
    let total: Int
    let percentage: Double
}

private struct ExportBucket: Encodable {
    let sdk: String?
    let label: String
    let count: Int
    let total: Int
    let percentage: Double
}

private struct ExportObservation: Encodable {
    let id: String
    let title: String
    let appVersion: String?
    let appBuild: String?
    let currentSDK: String
    let currentSDKProvenance: String
    let buildSDK: String?
    let buildSDKProvenance: String
    let recordedOriginalSDK: String?
    let recordedOriginalSDKProvenance: String
    let isOverridden: Bool
}
