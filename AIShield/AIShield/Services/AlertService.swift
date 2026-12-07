import Foundation
import UserNotifications

/// Local notifications when a scan finds something new and serious.
final class AlertService: @unchecked Sendable {
    static let shared = AlertService()

    func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    var alertsEnabled: Bool {
        UserDefaults.standard.object(forKey: AppSettings.alertsEnabled) as? Bool ?? true
    }

    /// Notifies about critical/warning findings that weren't present in the previous report.
    func notifyIfNeeded(new report: ScanReport, previous: ScanReport?) async {
        guard alertsEnabled else { return }
        let before = Set(previous?.findings.filter { $0.severity >= .warning }.map(\.id) ?? [])
        let fresh = report.findings.filter { $0.severity >= .warning && !before.contains($0.id) }
        guard let worst = fresh.max(by: { $0.severity < $1.severity }) else { return }

        let content = UNMutableNotificationContent()
        content.title = worst.severity == .critical ? "⚠️ Possible attack detected" : "Security warning"
        content.body = fresh.count == 1 ? worst.title : "\(worst.title) and \(fresh.count - 1) more"
        content.sound = .default
        content.interruptionLevel = worst.severity == .critical ? .timeSensitive : .active
        let request = UNNotificationRequest(identifier: report.id.uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}

enum AppSettings {
    /// The user's remembered answer about the VPN that's on (a `VPNAnswer` raw value).
    static let vpnAnswer = "vpnAnswer"
    static let alertsEnabled = "alertsEnabled"
    static let monitorNetworkChanges = "monitorNetworkChanges"
    static let backgroundScans = "backgroundScans"
}


/// Remembers whether the VPN the user runs is theirs, so they're asked once rather than on
/// every scan. Applied only while a VPN tunnel is actually detected: with the VPN off, the
/// same DNS behavior has no innocent explanation and is reported normally.
enum VPNTrust {
    static var stored: VPNAnswer? {
        get { UserDefaults.standard.string(forKey: AppSettings.vpnAnswer).flatMap(VPNAnswer.init(rawValue:)) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: AppSettings.vpnAnswer) }
    }

    static func applyRemembered(to report: ScanReport) -> ScanReport {
        guard let answer = stored, answer != .notSure, VPNContext.tunnelDetected(report.findings) else { return report }
        return report.applyingVPNAnswer(answer)
    }
}
