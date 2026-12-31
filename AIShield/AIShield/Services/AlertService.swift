import Foundation
import UserNotifications

/// Local notifications when a scan finds something new and serious.
final class AlertService: @unchecked Sendable {
    static let shared = AlertService()

    func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Whether iOS lets the app show notifications at all.
    func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// A sample alert so customers can see alerts arrive. Returns false if iOS refused it.
    func sendTestAlert() async -> Bool {
        let content = UNMutableNotificationContent()
        content.title = "Test alert"
        content.body = "Alerts from AI Threat Scan are working. You'll get one like this when a scan finds a new threat."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "test-alert", content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
            return true
        } catch {
            return false
        }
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

/// Shows alerts as banners while AI Threat Scan is open. Without a delegate iOS hides an app's
/// notifications while it's in the foreground, and rescans on network changes only run then.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = NotificationPresenter()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}

enum AppSettings {
    /// The user's remembered answer about the VPN that's on (a `VPNAnswer` raw value).
    static let vpnAnswer = "vpnAnswer"
    /// When that answer was given. Answers without this (or older than
    /// `VPNAnswerFreshness.maxAge`) stop excusing findings and the question comes back.
    static let vpnAnsweredAt = "vpnAnsweredAt"
    static let alertsEnabled = "alertsEnabled"
    static let monitorNetworkChanges = "monitorNetworkChanges"
    static let backgroundScans = "backgroundScans"
}


/// Remembers whether the VPN the user runs is theirs, so they're asked once rather than on
/// every scan. Applied only while a VPN tunnel is actually detected: with the VPN off, the
/// same DNS behavior has no innocent explanation and is reported normally.
///
/// Answers expire (`VPNAnswerFreshness.maxAge`): a stale answer stops excusing findings, so
/// the next scan reports them and AI Threat Scan asks again. The user can also reset the answer
/// from Settings at any time.
enum VPNTrust {
    /// The raw answer, fresh or not. Settings shows this; scans must use `stored`.
    static var rememberedRaw: VPNAnswer? {
        UserDefaults.standard.string(forKey: AppSettings.vpnAnswer).flatMap(VPNAnswer.init(rawValue:))
    }

    /// When the answer was given, if it ever was.
    static var answeredAt: Date? {
        let interval = UserDefaults.standard.double(forKey: AppSettings.vpnAnsweredAt)
        return interval > 0 ? Date(timeIntervalSince1970: interval) : nil
    }

    /// The answer scans may use: fresh answers only.
    static var stored: VPNAnswer? {
        VPNAnswerFreshness.usableAnswer(answer: rememberedRaw, answeredAt: answeredAt)
    }

    /// True when the user answered before but the answer has aged out.
    static var needsReconfirm: Bool {
        VPNAnswerFreshness.needsReconfirm(answer: rememberedRaw, answeredAt: answeredAt)
    }

    static var answeredDaysAgo: Int? {
        guard let answeredAt else { return nil }
        return max(0, Int(Date().timeIntervalSince(answeredAt) / 86_400))
    }

    /// Remembers an answer and when it was given.
    static func record(_ answer: VPNAnswer, at date: Date = Date()) {
        let defaults = UserDefaults.standard
        defaults.set(answer.rawValue, forKey: AppSettings.vpnAnswer)
        defaults.set(date.timeIntervalSince1970, forKey: AppSettings.vpnAnsweredAt)
    }

    /// Forgets the answer so the question is asked again on the next scan.
    static func reset() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: AppSettings.vpnAnswer)
        defaults.removeObject(forKey: AppSettings.vpnAnsweredAt)
    }

    static func applyRemembered(to report: ScanReport) -> ScanReport {
        guard let answer = stored, answer != .notSure, VPNContext.tunnelDetected(report.findings) else { return report }
        return report.applyingVPNAnswer(answer)
    }
}
