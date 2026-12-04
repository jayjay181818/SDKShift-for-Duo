import Foundation

/// Shared by Swift tasks and the Objective-C scanner; cancellation is cooperative.
final class BackgroundScanCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    private let deadline: TimeInterval
    init(timeout: TimeInterval = 22) {
        deadline = ProcessInfo.processInfo.systemUptime + max(0, timeout)
    }
    func cancel() { lock.lock(); stopped = true; lock.unlock() }
    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return stopped || ProcessInfo.processInfo.systemUptime >= deadline
    }
}

enum BackgroundScanOutcome: String, Codable {
    case success, skipped, expired, failed, storageFailed, locked, disabled
    var title: String {
        switch self {
        case .success: "Background scan saved"
        case .skipped: "Skipped while changes were pending"
        case .expired: "Background time expired"
        case .failed: "Background scan could not read apps"
        case .storageFailed: "Background statistics could not be saved"
        case .locked: "Waiting for protected data"
        case .disabled: "Background collection is off"
        }
    }
}

struct BackgroundScanAttempt: Codable {
    let date: Date
    let outcome: BackgroundScanOutcome
}
