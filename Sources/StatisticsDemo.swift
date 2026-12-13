#if DEBUG
import Foundation

/// Explicit simulator-only UI fixture. Never opens the cache engine or writes SDK tags.
enum StatisticsDemo {
    static var enabled: Bool {
        #if targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("--statistics-preview")
        #else
        false
        #endif
    }
    static func archive(now: Date = Date()) -> SDKStatisticsArchive {
        let requested = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("--statistics-preview-days=") }
            .flatMap { Int($0.split(separator: "=").last ?? "") } ?? 30
        let days = [1, 2, 30, 90].contains(requested) ? requested : 30
        var archive = SDKStatisticsArchive()
        for day in stride(from: days - 1, through: 0, by: -1) {
            if days >= 30 && day == 12 { continue } // An intentional observation gap for layout checks.
            let progress = days - 1 - day
            let apps = (0..<378).map { index in
                let ready = index < min(320, 200 + progress) && !(index == 40 && progress > days / 2)
                let original = ReleaseTag(major: ready ? 27 : 26, minor: ready ? 1 : 2, patch: 0)
                // Apply and later restore one synthetic tag without changing its build SDK.
                let overridden = index == 376 && progress >= days / 3 && progress < max(days / 3 + 1, days * 2 / 3)
                return SDKAppObservation(id: "example.preview.app\(index)", title: "Sample App \(index + 1)",
                                         currentSDK: overridden ? ReleaseTag(major: 27, minor: 2, patch: 0) : original,
                                         buildSDK: index == 377 ? nil : original, appVersion: "1.\(progress / 7)",
                                         appBuild: String(100 + progress), recordedOriginal: overridden ? original : nil,
                                         isOverridden: overridden)
            }
            let date = Calendar.current.date(byAdding: .day, value: -day, to: now) ?? now
            archive.snapshots.append(SDKSnapshot(date: date, reason: .launch, apps: apps))
        }
        return archive
    }
}
#endif
