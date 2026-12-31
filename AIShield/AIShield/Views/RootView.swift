import SwiftUI

enum AppTab: Hashable {
    case scan, message, history, settings
}

/// Lets any screen switch tabs (e.g. "Check a message" card on the dashboard).
@MainActor
final class AppRouter: ObservableObject {
    @Published var tab: AppTab = .scan
    /// Text to load into Check Message (from the guide's "Try it" button).
    @Published var pendingMessage: String?
}

struct RootView: View {
    @EnvironmentObject private var engine: ScanEngine
    @StateObject private var router = AppRouter()
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage(Terms.acceptedVersionKey) private var acceptedTermsVersion = 0

    var body: some View {
        TabView(selection: $router.tab) {
            DashboardView()
                .tabItem { Label("Scan", systemImage: "shield.lefthalf.filled") }
                .tag(AppTab.scan)
            MessageScannerView()
                .tabItem { Label("Check Message", systemImage: "text.bubble") }
                .tag(AppTab.message)
            HistoryView()
                .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
                .tag(AppTab.history)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .minimizingTabBar()
        .environmentObject(router)
        .sensoryFeedback(.selection, trigger: router.tab)
        .fullScreenCover(isPresented: .init(get: { !hasCompletedOnboarding }, set: { _ in })) {
            OnboardingView {
                hasCompletedOnboarding = true
                Task { await engine.runFullScan() }
            }
        }
        // Onboarded before the current terms: ask again before anything else.
        .fullScreenCover(isPresented: .init(get: { hasCompletedOnboarding && Terms.needsAcceptance(acceptedVersion: acceptedTermsVersion) },
                                            set: { _ in })) {
            TermsUpdateView {}
        }
    }
}
