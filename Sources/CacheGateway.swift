import Foundation

/// Serial boundary around the attributed, upstream cache engine.
/// No network icon lookups or application identifiers leave the device.
actor CacheGateway {
    static let shared = CacheGateway()
    func inventory() throws -> [AppEntry] {
        entries(try FDEngine.shared.loadApps())
    }
    func backgroundInventory(cancellation: BackgroundScanCancellation) throws -> [AppEntry] {
        guard !cancellation.isCancelled else { throw CancellationError() }
        let control = FDScanControl(timeout: 22, cancellation: { cancellation.isCancelled })
        let records = try FDEngine.shared.loadApps(control: control)
        guard !cancellation.isCancelled else { throw CancellationError() }
        return entries(records)
    }
    private func entries(_ records: [FDAppRecord]) -> [AppEntry] {
        records.filter {
            !($0.signer.isEmpty && $0.bundleID.hasPrefix("com.apple."))
        }.map { record in
            let packed = record.buildSDK?.uint32Value
            let buildSDK = packed.map { ReleaseTag(major: Int($0 >> 16), minor: Int(($0 >> 8) & 255), patch: Int($0 & 255)) }
            return AppEntry(id: record.bundleID, title: record.name,
                            version: ReleaseTag(major: record.sdkMajor, minor: record.sdkMinor, patch: record.sdkPatch),
                            buildSDK: buildSDK, appVersion: record.appVersion, appBuild: record.appBuild)
        }
    }
    func execute(_ requests: [ChangeRequest], preview: Bool) throws -> String {
        // A fresh snapshot prevents using a stale UI SDK as a restoration baseline.
        let current = Dictionary(uniqueKeysWithValues: try inventory().map { ($0.id, $0.version) })
        for request in requests where current[request.id] != request.app.version {
            throw NSError(domain: "SDKShift", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: ShiftLanguage.text("App information changed. Scan and select again:") + " " + request.app.title])
        }
        let payload = Dictionary(uniqueKeysWithValues: requests.map { ($0.id, $0.target.numbers) })
        return try FDEngine.shared.applyVersions(payload, dryRun: preview)
    }
    func log() -> String { FDEngine.shared.lastLog }
    func recoverySDK(from backup: URL, bundleID: String) throws -> ReleaseTag {
        let values = try FDEngine.shared.backupSDK(at: backup, bundleID: bundleID)
        guard values.count == 3 else {
            throw NSError(domain: "SDKShift", code: 1, userInfo: [NSLocalizedDescriptionKey:
                ShiftLanguage.text("The selected backup could not be read or does not contain a supported SDK record for this app.")])
        }
        let sdk = ReleaseTag(major: values[0].intValue, minor: values[1].intValue, patch: values[2].intValue)
        guard sdk.isValid else { throw NSError(domain: "SDKShift", code: 1) }
        return sdk
    }
}


enum ShiftLanguage {
    static let options: [(code: String, name: String)] = [
        ("en", "English"), ("zh-Hans", "简体中文"), ("zh-Hant", "繁體中文"),
        ("ja", "日本語"), ("ko", "한국어"), ("es", "Español"),
        ("fr", "Français"), ("de", "Deutsch"), ("vi", "Tiếng Việt")
    ]
    static func text(_ key: String) -> String {
        let selected = UserDefaults.standard.string(forKey: "sdkshift.language") ?? "en"
        let code = options.contains(where: { $0.code == selected }) ? selected : "en"
        guard let path = Bundle.main.path(forResource: code, ofType: "lproj"),
              let bundle = Bundle(path: path) else { return key }
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }
}
