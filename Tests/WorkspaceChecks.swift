import Foundation

// Compiled alongside the actual ShiftWorkspace.swift; never links the device engine.
actor CacheGateway {
    static let shared = CacheGateway()
    private var apps: [AppEntry] = []
    private var fail = false
    private var inventoryFails = false
    private var expireBackground = false
    private(set) var scans = 0
    func configure(_ values: [AppEntry], fail: Bool = false, inventoryFails: Bool = false, expireBackground: Bool = false) {
        apps = values; self.fail = fail; self.inventoryFails = inventoryFails; self.expireBackground = expireBackground
    }
    func backgroundInventory(cancellation: BackgroundScanCancellation) throws -> [AppEntry] {
        guard !cancellation.isCancelled else { throw CancellationError() }
        let values = try inventory()
        if expireBackground { cancellation.cancel() }
        return values
    }
    func inventory() throws -> [AppEntry] {
        scans += 1
        if inventoryFails { throw NSError(domain: "ScanTest", code: 2) }
        return apps
    }
    func execute(_ requests: [ChangeRequest], preview: Bool) throws -> String {
        if fail { throw NSError(domain: "Test", code: 1) }
        if !preview {
            apps = apps.map { app in
                guard let change = requests.first(where: { $0.id == app.id }) else { return app }
                return AppEntry(id: app.id, title: app.title, version: change.target,
                                buildSDK: app.buildSDK, appVersion: app.appVersion, appBuild: app.appBuild)
            }
        }
        return "mock report"
    }
    func log() -> String { "mock log" }
}
extension ReleaseTag {
    static let fixtureDestination = ReleaseTag(major: 27, minor: 2, patch: 0)
}
@main struct WorkspaceChecks {
    @MainActor static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sdkshift-workspace-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        func makeWorkspace(defaults: UserDefaults, defaultSDK: ReleaseTag,
                           statisticsURL: URL? = nil) -> ShiftWorkspace {
            ShiftWorkspace(defaults: defaults, defaultSDK: defaultSDK,
                           statisticsURL: statisticsURL ?? directory.appendingPathComponent(UUID().uuidString + ".json"))
        }
        for (major, minor, patch) in [(27, 1, 0), (27, 2, 1), (28, 0, 0), (28, 3, 2)] {
            let actual = ReleaseTag.fromSystemVersion(OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: patch))
            assert(actual == ReleaseTag(major: major, minor: minor, patch: patch))
        }
        assert(ReleaseTag.destination == ReleaseTag.fromSystemVersion(ProcessInfo.processInfo.operatingSystemVersion))
        let locale = Locale(identifier: "en")
        let tags = ReleaseTag.fixtureDestination
        let names = ["App 10", "App 2", "Éclair", "抖音", "日本語アプリ", "한국 앱", "123", ""]
        let apps = names.enumerated().map { AppEntry(id: String($0.offset), title: $0.element, version: tags) }
        let ascending = LibraryOrder.nameAscending.sorted(apps, locale: locale)
        assert(ascending.firstIndex(where: { $0.title == "App 2" })! < ascending.firstIndex(where: { $0.title == "App 10" })!)
        assert(LibraryOrder.nameDescending.sorted(apps, locale: locale).map(\.id) == ascending.reversed().map(\.id))
        assert(LibraryOrder.initial("Éclair") == "E")
        assert(LibraryOrder.initial("抖音") == "D")
        assert(LibraryOrder.initial("  apple") == "A")
        assert(LibraryOrder.initial("123") == "#" && LibraryOrder.initial("") == "#")
        assert(LibraryOrder.script("日本語アプリ") == 2)
        assert(LibraryOrder.script("抖音") == 1 && LibraryOrder.script("한국 앱") == 3)
        let grouped = LibraryOrder.writingSystem.sorted(apps, locale: locale).map { LibraryOrder.script($0.title) }
        assert(grouped == grouped.sorted())
        let newer = AppEntry(id: "new", title: "Z", version: ReleaseTag(major: 28, minor: 0, patch: 0))
        assert(LibraryOrder.sdk.sorted(apps + [newer], locale: locale).first?.id == "new")
        let ties = [AppEntry(id: "b", title: "Same", version: tags), AppEntry(id: "a", title: "same", version: tags)]
        assert(LibraryOrder.nameAscending.sorted(ties, locale: locale).map(\.id) == ["a", "b"])
        print("PASS: natural name sorting, reverse order, accents, pinyin index, symbols, script grouping, SDK ordering, deterministic ties")
        let suite = "SDKShift.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let original = ReleaseTag(major: 26, minor: 2, patch: 0)
        let prior = ReleaseTag(major: 27, minor: 1, patch: 0)
        let custom = ReleaseTag(major: 27, minor: 3, patch: 1)
        assert(ReleaseTag.parse(" 27.2 \n") == .fixtureDestination)
        assert(ReleaseTag.parse("27.3.1") == custom)
        assert(ReleaseTag.parse("99.99.99") != nil)
        for invalid in ["", "27", "27.", ".2", "27..2", "27.2.0.1", "0.2", "100.0", "27.100", "27.2.100", "-1.2", "+27.2", "27.a", "٢٧.٢", "27 .2", String(repeating: "9", count: 100)+".2"] {
            assert(ReleaseTag.parse(invalid) == nil, invalid)
        }
        defaults.set(try JSONEncoder().encode(["a": original]), forKey: "originals")
        defaults.set(["a"], forKey: "forced")
        let systemDefault = ReleaseTag(major: 28, minor: 3, patch: 2)
        let systemModel = makeWorkspace(defaults: defaults, defaultSDK: systemDefault)
        systemModel.enqueue(AppEntry(id: "system-test", title: "System default", version: prior))
        assert(systemModel.queue.first?.target == systemDefault)
        let model = makeWorkspace(defaults: defaults, defaultSDK: .fixtureDestination)
        let a = AppEntry(id: "a", title: "A", version: prior)
        let b = AppEntry(id: "b", title: "B", version: .fixtureDestination)
        assert(model.recovery(for: a)?.original == original)
        model.enqueue(a, target: custom)
        model.enqueue(b, target: prior)
        assert(model.queue.count == 2 && model.requests["b"]?.target == prior)
        model.enqueue(b, target: b.version)
        assert(model.requests["b"] == nil)
        model.enqueue(b, target: ReleaseTag(major: 100, minor: 0, patch: 0))
        assert(model.requests["b"] == nil)
        model.busy = true; model.enqueue(b, target: prior)
        assert(model.requests["b"] == nil); model.busy = false
        await CacheGateway.shared.configure([a,b])
        await model.execute(preview: true)
        assert(model.recovery(for: a)?.original == original && model.queue.count == 1)
        await model.execute(preview: false)
        let changed = model.inventory.first(where: { $0.id == "a" })!
        assert(changed.version == custom && model.recovery(for: changed)?.original == original)
        model.enqueue(changed, target: .fixtureDestination)
        await CacheGateway.shared.configure(model.inventory, fail: true)
        await model.execute(preview: false)
        assert(model.recovery(for: changed)?.original == original, "Failed write must retain previous restore point")
        await CacheGateway.shared.configure(model.inventory)
        await model.execute(preview: false)
        let second = model.inventory.first(where: { $0.id == "a" })!
        assert(second.version == .fixtureDestination && model.recovery(for: second)?.original == original)
        let reloaded = makeWorkspace(defaults: defaults, defaultSDK: .fixtureDestination)
        assert(reloaded.recovery(for: second)?.original == original)
        let drift = AppEntry(id: "a", title: "A", version: prior)
        assert(reloaded.recovery(for: drift) == nil)
        model.enqueue(second, restoring: true)
        assert(model.queue.first?.target == original)
        await model.execute(preview: false)
        assert(model.inventory.first?.version == original && model.archive.recovery["a"] == nil)
        model.enqueue(b, target: custom)
        await model.scan()
        assert(model.queue.isEmpty)
        print("PASS: parsing, mixed targets, downgrade, no-op, bounds, busy guard, migration, preview, repeated edits, failure recovery, persistence, drift, restore, rescan")

        // Repair a tag modified by another tool using a user-verified backup value.
        let verifiedSuite = "SDKShift.verified." + UUID().uuidString
        let verifiedDefaults = UserDefaults(suiteName: verifiedSuite)!
        defer { verifiedDefaults.removePersistentDomain(forName: verifiedSuite) }
        let verifiedModel = makeWorkspace(defaults: verifiedDefaults, defaultSDK: .fixtureDestination)
        let external = AppEntry(id: "external.example", title: "External test app", version: prior)
        let knownBefore = ReleaseTag(major: 18, minor: 1, patch: 0)
        assert(!verifiedModel.enqueueVerifiedRecovery(external, verifiedSDK: prior))
        assert(!verifiedModel.enqueueVerifiedRecovery(external, verifiedSDK: ReleaseTag(major: 100, minor: 1, patch: 0)))
        assert(verifiedModel.enqueueVerifiedRecovery(external, verifiedSDK: knownBefore))
        assert(verifiedModel.requests[external.id]?.verifiedRecovery == true)
        await CacheGateway.shared.configure([external])
        await verifiedModel.execute(preview: true)
        assert(verifiedModel.archive.recovery[external.id] == nil && verifiedModel.queue.count == 1)
        verifiedModel.archive.recovery[external.id] = RestorePoint(original: prior, written: prior)
        await CacheGateway.shared.configure([external], fail: true)
        await verifiedModel.execute(preview: false)
        assert(verifiedModel.archive.recovery[external.id]?.original == prior && verifiedModel.queue.count == 1)
        await CacheGateway.shared.configure([external])
        await verifiedModel.execute(preview: false)
        let recovered = verifiedModel.inventory.first(where: { $0.id == external.id })!
        assert(recovered.version == knownBefore && verifiedModel.archive.recovery[external.id] == nil)
        let reopened = makeWorkspace(defaults: verifiedDefaults, defaultSDK: .fixtureDestination)
        assert(reopened.recovery(for: recovered) == nil, "Verified recovery must not offer a bogus undo")
        reopened.enqueue(recovered, target: custom)
        await CacheGateway.shared.configure([recovered])
        await reopened.execute(preview: false)
        let adjusted = reopened.inventory.first(where: { $0.id == external.id })!
        assert(reopened.recovery(for: adjusted)?.original == knownBefore)
        reopened.enqueue(adjusted, restoring: true)
        assert(reopened.queue.first?.target == knownBefore)
        await reopened.execute(preview: false)
        assert(reopened.inventory.first?.version == knownBefore && reopened.archive.recovery[external.id] == nil)
        verifiedModel.enqueueVerifiedRecovery(external, verifiedSDK: knownBefore)
        await verifiedModel.scan()
        assert(verifiedModel.queue.isEmpty)
        print("PASS: verified recovery validation, dry-run isolation, failed-write preservation, cleared old marker, new baseline, rescan")

        let bulkSuite = "SDKShift.bulk." + UUID().uuidString
        let bulkDefaults = UserDefaults(suiteName: bulkSuite)!
        defer { bulkDefaults.removePersistentDomain(forName: bulkSuite) }
        let bulk = makeWorkspace(defaults: bulkDefaults, defaultSDK: .fixtureDestination)
        let bulkTarget = ReleaseTag.fixtureDestination
        let older = AppEntry(id: "bulk.old", title: "Older", version: original)
        let matching = AppEntry(id: "bulk.same", title: "Same", version: bulkTarget)
        let higher = AppEntry(id: "bulk.high", title: "Higher", version: custom)
        bulk.inventory = [older, matching, higher]
        bulk.archive.recovery[higher.id] = RestorePoint(original: prior, written: custom)
        bulk.enqueueVerifiedRecovery(older, verifiedSDK: prior)
        bulk.busy = true
        assert(!bulk.enqueueAll(target: bulkTarget) && bulk.requests[older.id]?.verifiedRecovery == true)
        bulk.busy = false
        assert(!bulk.enqueueAll(target: ReleaseTag(major: 0, minor: 0, patch: 0)))
        assert(bulk.enqueueAll(target: bulkTarget))
        assert(bulk.queue.count == 2 && bulk.requests[matching.id] == nil)
        assert(bulk.queue.allSatisfy { $0.target == bulkTarget && $0.kind == .change })
        assert(bulk.archive.recovery[older.id] == nil)
        await CacheGateway.shared.configure(bulk.inventory)
        await bulk.execute(preview: true)
        assert(bulk.queue.count == 2 && bulk.archive.recovery[older.id] == nil)
        await bulk.execute(preview: false)
        assert(bulk.inventory.allSatisfy { $0.version == bulkTarget })
        assert(bulk.archive.recovery[older.id]?.original == original)
        assert(bulk.archive.recovery[higher.id]?.original == prior)
        assert(bulk.enqueueAll(target: bulkTarget) && bulk.queue.isEmpty)
        bulk.inventory = []
        assert(!bulk.enqueueAll(target: bulkTarget))
        print("PASS: bulk selection, busy/invalid/empty guards, queue replacement, same-version skip, preview isolation, mixed upgrades/downgrades, original recovery preservation")
        let statisticsURL = directory.appendingPathComponent("lifecycle.json")
        let lifecycle = makeWorkspace(defaults: bulkDefaults, defaultSDK: .fixtureDestination, statisticsURL: statisticsURL)
        let built = AppEntry(id: "build.example", title: "Build evidence", version: original,
                             buildSDK: original, appVersion: "2.0", appBuild: "25")
        await CacheGateway.shared.configure([built, matching])
        let scansBefore = await CacheGateway.shared.scans
        await lifecycle.appBecameActive()
        await lifecycle.appBecameActive()
        let scansAfterLaunch = await CacheGateway.shared.scans
        assert(scansAfterLaunch == scansBefore + 1, "Duplicate initial activation must coalesce")
        assert(lifecycle.statistics.snapshots.count == 1 && lifecycle.statistics.snapshots.last?.reason == .launch)
        lifecycle.enqueue(built)
        lifecycle.appEnteredBackground()
        await lifecycle.appBecameActive()
        assert(lifecycle.queue.count == 1 && lifecycle.refreshDeferred && lifecycle.statistics.snapshots.count == 1)
        lifecycle.requests.removeAll()
        await lifecycle.resumeDeferredRefresh()
        assert(!lifecycle.refreshDeferred && lifecycle.statistics.snapshots.last?.reason == .foreground)
        lifecycle.appEnteredBackground(); lifecycle.busy = true
        await lifecycle.appBecameActive()
        assert(lifecycle.refreshDeferred)
        lifecycle.busy = false
        await lifecycle.resumeDeferredRefresh()
        let priorSnapshots = lifecycle.statistics.snapshots.count
        await CacheGateway.shared.configure([], inventoryFails: true)
        await lifecycle.scan()
        assert(lifecycle.inventory.count == 2 && lifecycle.statistics.snapshots.count == priorSnapshots,
               "Failed scans retain inventory and never fabricate an observation")
        lifecycle.busy = true; lifecycle.appEnteredBackground()
        await lifecycle.appBecameActive()
        lifecycle.busy = false
        await lifecycle.resumeDeferredRefresh()
        assert(!lifecycle.refreshDeferred, "Failed deferred refresh must not create an endless retry loop")
        await CacheGateway.shared.configure([built, matching])
        lifecycle.enqueue(built)
        await lifecycle.execute(preview: true)
        assert(lifecycle.statistics.snapshots.count == priorSnapshots, "Preview must not record a write snapshot")
        await lifecycle.execute(preview: false)
        let written = lifecycle.statistics.snapshots.last!.apps.first(where: { $0.id == built.id })!
        assert(written.currentSDK == .fixtureDestination && written.buildSDK == original)
        assert(written.recordedOriginal == original && written.isOverridden && written.appVersion == "2.0")
        assert(lifecycle.statistics.snapshots.last!.reason == .applied)
        lifecycle.enqueue(lifecycle.inventory.first(where: { $0.id == built.id })!, restoring: true)
        await lifecycle.execute(preview: false)
        let restored = lifecycle.statistics.snapshots.last!.apps.first(where: { $0.id == built.id })!
        assert(restored.currentSDK == original && restored.buildSDK == original && !restored.isOverridden)
        assert(lifecycle.statistics.snapshots.last!.reason == .restored)
        let storedCount = lifecycle.statistics.snapshots.count
        let lifecycleReloaded = makeWorkspace(defaults: bulkDefaults, defaultSDK: .fixtureDestination, statisticsURL: statisticsURL)
        await lifecycleReloaded.appBecameActive()
        assert(lifecycleReloaded.statistics.snapshots.count == storedCount + 1)
        print("PASS: lifecycle coalescing, queued/busy refresh deferral, failed scans, separate build evidence, preview isolation, apply/restore snapshots, history reload")

        let blocker = directory.appendingPathComponent("temporarily-unwritable")
        try Data("own test blocker".utf8).write(to: blocker)
        let retryURL = blocker.appendingPathComponent("history.json")
        let retry = makeWorkspace(defaults: bulkDefaults, defaultSDK: .fixtureDestination, statisticsURL: retryURL)
        await CacheGateway.shared.configure([built])
        await retry.scan()
        assert(retry.statistics.snapshots.count == 1 && retry.statisticsIssue != nil)
        try FileManager.default.removeItem(at: blocker)
        await retry.scan()
        assert(retry.statistics.snapshots.count == 2 && retry.statisticsIssue == nil,
               "A later successful save must also persist unsaved observations from this session")
        let retried = try await SDKStatisticsStore(url: retryURL).load()
        assert(retried.snapshots.count == 2)
        print("PASS: history write failures retain session observations and retry them without loss")

        let sampling = makeWorkspace(defaults: bulkDefaults, defaultSDK: .fixtureDestination)
        let recoveryBeforeSampling = bulkDefaults.data(forKey: "sdkshift.workspace.v2")
        await CacheGateway.shared.configure([built, matching])
        sampling.enqueue(built)
        var result = await sampling.collectInBackground(cancellation: BackgroundScanCancellation())
        assert(result == .skipped && sampling.queue.count == 1 && sampling.statistics.snapshots.isEmpty)
        sampling.requests.removeAll()
        sampling.busy = true
        result = await sampling.collectInBackground(cancellation: BackgroundScanCancellation())
        assert(result == .skipped && sampling.busy)
        sampling.busy = false
        let stopped = BackgroundScanCancellation(); stopped.cancel()
        result = await sampling.collectInBackground(cancellation: stopped)
        assert(result == .expired && sampling.statistics.snapshots.isEmpty)
        result = await sampling.collectInBackground(cancellation: BackgroundScanCancellation())
        assert(result == .success && sampling.statistics.snapshots.last?.reason == .background)
        assert(sampling.statistics.snapshots.last?.apps.count == 2 && sampling.notice == nil && !sampling.busy)
        assert(bulkDefaults.data(forKey: "sdkshift.workspace.v2") == recoveryBeforeSampling,
               "Background reads must not write recovery intent or activity entries")
        let captured = sampling.statistics.snapshots.count
        await CacheGateway.shared.configure([], inventoryFails: true)
        result = await sampling.collectInBackground(cancellation: BackgroundScanCancellation())
        assert(result == .failed && sampling.inventory.count == 2 && sampling.statistics.snapshots.count == captured && sampling.notice == nil)
        await CacheGateway.shared.configure([matching], expireBackground: true)
        result = await sampling.collectInBackground(cancellation: BackgroundScanCancellation())
        assert(result == .expired && sampling.inventory.count == 2 && sampling.statistics.snapshots.count == captured)
        print("PASS: background queue/busy isolation, cancellation, persistent captures, failed/expired read preservation, no SDK/recovery writes or alerts")
        let deferredInBackground = makeWorkspace(defaults: bulkDefaults, defaultSDK: .fixtureDestination)
        deferredInBackground.busy = true
        await deferredInBackground.appBecameActive()
        deferredInBackground.appEnteredBackground()
        deferredInBackground.busy = false
        let scansBeforeDeferral = await CacheGateway.shared.scans
        await deferredInBackground.resumeDeferredRefresh()
        let scansAfterDeferral = await CacheGateway.shared.scans
        assert(scansBeforeDeferral == scansAfterDeferral && deferredInBackground.refreshDeferred,
               "Background completion must never start an unbounded foreground discovery scan")
        print("PASS: deferred foreground refresh stays suspended while the app is in the background")
    }
}
