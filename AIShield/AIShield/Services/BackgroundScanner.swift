import Foundation
import BackgroundTasks

/// Periodic network checks while the app is in the background. iOS decides when these
/// actually run (typically every few hours, more often for apps used frequently).
enum BackgroundScanner {
    static let taskID = "com.aishield.app.refresh"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            handle(refresh)
        }
    }

    static func schedule() {
        guard UserDefaults.standard.object(forKey: AppSettings.backgroundScans) as? Bool ?? true else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskID)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(_ task: BGAppRefreshTask) {
        schedule() // queue the next one first
        let work = Task { @MainActor in
            let findings = await ScanEngine.execute(ScanEngine.networkChecks)
            let store = HistoryStore()
            let previous = store.reports.first
            var all = findings
            if let previous { all += previous.findings(in: .device) }
            var scanned = ScanReport(kind: .background, findings: all)
            scanned.planTier = PlanTier.stored
            let report = VPNTrust.applyRemembered(to: scanned)
            store.add(report)
            await AlertService.shared.notifyIfNeeded(new: report, previous: previous)
            task.setTaskCompleted(success: !Task.isCancelled)
        }
        task.expirationHandler = { work.cancel() }
    }
}
