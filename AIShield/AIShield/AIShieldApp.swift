import SwiftUI
import UserNotifications

@main
struct AIShieldApp: App {
    @StateObject private var history: HistoryStore
    @StateObject private var engine: ScanEngine
    @StateObject private var watcher = NetworkWatcher()
    @StateObject private var ai = AISettings()
    @StateObject private var subscriptions = SubscriptionManager.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        if ProcessInfo.processInfo.arguments.contains("-UITestReset") {
            UserDefaults.standard.removeObject(forKey: "hasCompletedOnboarding")
            UserDefaults.standard.removeObject(forKey: Terms.acceptedVersionKey)
            HistoryStore().clear()
        }
        let store = HistoryStore()
        _history = StateObject(wrappedValue: store)
        _engine = StateObject(wrappedValue: ScanEngine(history: store))
        BackgroundScanner.register()
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(engine)
                .environmentObject(history)
                .environmentObject(watcher)
                .environmentObject(ai)
                .environmentObject(subscriptions)
                .task {
                    watcher.start(engine: engine)
                    // First launch scans when onboarding finishes; afterwards, refresh a stale result on open.
                    let onboarded = UserDefaults.standard.bool(forKey: "hasCompletedOnboarding")
                        && !Terms.needsAcceptance(acceptedVersion: UserDefaults.standard.integer(forKey: Terms.acceptedVersionKey))
                    let stale = engine.latest.map { Date().timeIntervalSince($0.date) > 6 * 3600 } ?? true
                    if onboarded && stale { await engine.runFullScan() }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                BackgroundScanner.schedule()
            case .active:
                history.reload()
                engine.syncFromHistory()
                Task { await subscriptions.refresh() }
            default:
                break
            }
        }
    }
}
