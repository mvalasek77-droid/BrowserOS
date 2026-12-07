import SwiftUI

@main
struct LeonidaGuideApp: App {
    @State private var library = GuideLibrary()
    @State private var progress = ProgressStore()
    @State private var purchases = PurchaseManager()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(progress)
                .environment(purchases)
                .task { await purchases.prepare() }
        }
    }
}

/// Loads bundled content once. Loading is synchronous and tiny (~100 KB), so
/// it happens at launch; failure is surfaced in the UI rather than crashing.
@MainActor
@Observable
final class GuideLibrary {
    let content: GuideContent?
    let loadError: String?

    init(bundle: Bundle = .main) {
        do {
            content = try GuideContent.load(from: bundle)
            loadError = nil
        } catch {
            content = nil
            loadError = error.localizedDescription
        }
    }
}
