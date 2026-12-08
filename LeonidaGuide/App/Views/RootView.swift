import SwiftUI

struct RootView: View {
    @Environment(GuideLibrary.self) private var library
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        Group {
            if let content = library.content {
                MainTabs(content: content)
                    .fullScreenCover(isPresented: onboardingBinding) {
                        // Returning users only see the consent step when the
                        // legal documents changed.
                        OnboardingView(startAtConsent: progress.hasCompletedOnboarding)
                    }
            } else {
                ContentUnavailableView(
                    "Guide unavailable",
                    systemImage: "exclamationmark.triangle",
                    description: Text(library.loadError ?? "Please reinstall the app.")
                )
            }
        }
        .tint(Theme.accent)
        .preferredColorScheme(forcedColorScheme)
    }

    /// QA-only override so screenshot runs can force light or dark.
    /// Driven by `-uiStyle light|dark`; ignored in release builds.
    private var forcedColorScheme: ColorScheme? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-uiStyle"), arguments.indices.contains(index + 1) {
            return arguments[index + 1].lowercased() == "dark" ? .dark : .light
        }
        #endif
        return nil
    }

    private var onboardingBinding: Binding<Bool> {
        Binding(
            get: { !progress.hasCompletedOnboarding || !progress.hasAccepted(legalVersion: AppInfo.legalVersion) },
            // Dismissal only happens from the consent button, which records
            // acceptance first; nothing to do here.
            set: { _ in }
        )
    }
}

private struct MainTabs: View {
    let content: GuideContent

    enum TabID: Hashable { case home, guidebook, checklists, saved, search }
    @State private var selection: TabID = .home

    var body: some View {
        TabView(selection: $selection) {
            Tab("Home", systemImage: "house.fill", value: TabID.home) {
                HomeView(content: content)
            }
            Tab("Guidebook", systemImage: "book.closed.fill", value: TabID.guidebook) {
                GuidebookView(content: content)
            }
            Tab("Checklists", systemImage: "checklist", value: TabID.checklists) {
                ChecklistsView(content: content)
            }
            Tab("Saved", systemImage: "bookmark.fill", value: TabID.saved) {
                SavedView(content: content)
            }
            Tab("Search", systemImage: "magnifyingglass", value: TabID.search, role: .search) {
                SearchView(content: content)
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .sensoryFeedback(.selection, trigger: selection)
    }
}
