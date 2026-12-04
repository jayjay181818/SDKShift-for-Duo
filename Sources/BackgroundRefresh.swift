import BackgroundTasks
import Observation
import UIKit

@MainActor final class SDKShiftAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        BackgroundRefreshCoordinator.shared.register()
        return true
    }
}

@MainActor @Observable
final class BackgroundRefreshCoordinator {
    static let shared = BackgroundRefreshCoordinator()
    static let identifier = (Bundle.main.bundleIdentifier ?? "com.example.sdkshift") + ".statistics.refresh"
    static let interval: TimeInterval = 60 * 60
    private let storage: UserDefaults
    private var registered = false
    private(set) var enabled: Bool
    private(set) var nextEligibleDate: Date?
    private(set) var schedulingIssue: String?
    private(set) var availability = "Hourly requests · iOS chooses when to run"
    private(set) var attempts: [BackgroundScanAttempt]

    init(defaults: UserDefaults = .standard) {
        storage = defaults
        enabled = defaults.object(forKey: "sdkshift.background.enabled") == nil || defaults.bool(forKey: "sdkshift.background.enabled")
        attempts = defaults.data(forKey: "sdkshift.background.attempts.v1")
            .flatMap { try? JSONDecoder().decode([BackgroundScanAttempt].self, from: $0) } ?? []
    }
    func register() {
        guard !registered else { return }
        registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            let cancellation = BackgroundScanCancellation()
            refresh.expirationHandler = { cancellation.cancel() }
            Task { @MainActor in
                let coordinator = BackgroundRefreshCoordinator.shared
                coordinator.scheduleFollowingDelivery()
                let result: BackgroundScanOutcome
                if !coordinator.enabled { result = .disabled }
                else { result = await ShiftWorkspace.shared.collectInBackground(cancellation: cancellation) }
                coordinator.record(result)
                refresh.setTaskCompleted(success: result == .success)
            }
        }
        if !registered { schedulingIssue = "Background task registration failed." }
        refreshAvailability()
    }
    func setEnabled(_ value: Bool) {
        enabled = value
        storage.set(value, forKey: "sdkshift.background.enabled")
        if !value {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
            nextEligibleDate = nil
            schedulingIssue = nil
        }
        refreshAvailability()
        if value { Task { await scheduleIfNeeded() } }
    }
    func refreshAvailability() {
        guard enabled else { availability = "Background collection is off"; return }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { availability = "Paused by Low Power Mode"; return }
        switch UIApplication.shared.backgroundRefreshStatus {
        case .available: availability = "Hourly requests · iOS chooses when to run"
        case .denied: availability = "Background App Refresh is off in Settings"
        case .restricted: availability = "Background App Refresh is restricted"
        @unknown default: availability = "Background availability is unknown"
        }
    }
    func scheduleIfNeeded() async {
        #if DEBUG
        if StatisticsDemo.enabled { return }
        #endif
        refreshAvailability()
        guard registered, enabled else { return }
        let pending = await withCheckedContinuation { continuation in
            BGTaskScheduler.shared.getPendingTaskRequests { continuation.resume(returning: $0) }
        }
        guard enabled else { return }
        if let existing = pending.first(where: { $0.identifier == Self.identifier }) {
            // Opening often must not keep postponing an existing request.
            nextEligibleDate = existing.earliestBeginDate
            schedulingIssue = nil
            return
        }
        let identifier = Self.identifier
        let date = Date().addingTimeInterval(Self.interval)
        do {
            // The iOS 27 submission API must be invoked away from the main thread.
            try await Task.detached(priority: .utility) {
                let request = BGAppRefreshTaskRequest(identifier: identifier)
                request.earliestBeginDate = date
                try await BGTaskScheduler.shared.submitTaskRequest(request)
            }.value
            guard enabled else {
                BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
                return
            }
            nextEligibleDate = date
            schedulingIssue = nil
        } catch {
            nextEligibleDate = nil
            schedulingIssue = "iOS could not schedule a background request. Check Background App Refresh settings."
        }
    }
    private func scheduleFollowingDelivery() {
        guard enabled else { return }
        let identifier = Self.identifier
        let date = Date().addingTimeInterval(Self.interval)
        // Submission callbacks may be delayed arbitrarily. Start the request away
        // from the main thread, without spending the scan's time budget awaiting it.
        DispatchQueue.global(qos: .utility).async {
            let request = BGAppRefreshTaskRequest(identifier: identifier)
            request.earliestBeginDate = date
            BGTaskScheduler.shared.submitTaskRequest(request) { error in
                Task { @MainActor in
                    guard self.enabled else {
                        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
                        return
                    }
                    if error != nil {
                        self.nextEligibleDate = nil
                        self.schedulingIssue = "iOS could not schedule a background request. Check Background App Refresh settings."
                    } else {
                        self.nextEligibleDate = date
                        self.schedulingIssue = nil
                    }
                }
            }
        }
    }
    private func record(_ result: BackgroundScanOutcome) {
        attempts.insert(BackgroundScanAttempt(date: Date(), outcome: result), at: 0)
        attempts = Array(attempts.prefix(100))
        if let data = try? JSONEncoder().encode(attempts) { storage.set(data, forKey: "sdkshift.background.attempts.v1") }
    }
}
