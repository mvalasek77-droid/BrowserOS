import SwiftUI

struct RootView: View {
    @Environment(GuideLibrary.self) private var library
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        Group {
            if let content = library.content {
                MainTabs(content: content)
                    .fullScreenCover(isPresented: onboardingBinding) {
                        OnboardingView()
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
    }

    private var onboardingBinding: Binding<Bool> {
        Binding(
            get: { !progress.hasCompletedOnboarding },
            set: { presented in if !presented { progress.hasCompletedOnboarding = true } }
        )
    }
}

private struct MainTabs: View {
    let content: GuideContent

    enum TabID: Hashable { case guide, saved, settings, search }
    @State private var selection: TabID = .guide

    var body: some View {
        TabView(selection: $selection) {
            Tab("Guide", systemImage: "book.pages.fill", value: TabID.guide) {
                HomeView(content: content)
            }
            Tab("Saved", systemImage: "bookmark.fill", value: TabID.saved) {
                SavedView(content: content)
            }
            Tab("Settings", systemImage: "gearshape.fill", value: TabID.settings) {
                SettingsView(content: content)
            }
            Tab("Search", systemImage: "magnifyingglass", value: TabID.search, role: .search) {
                SearchView(content: content)
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .sensoryFeedback(.selection, trigger: selection)
    }
}
