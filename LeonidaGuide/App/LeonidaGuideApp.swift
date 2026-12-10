import SwiftUI

@main
struct LeonidaGuideApp: App {
    @State private var library = GuideLibrary()
    @State private var progress = ProgressStore()
    @State private var purchases = PurchaseManager()

    var body: some Scene {
        WindowGroup {
            if Self.isUnitTestHost {
                // Unit tests only need the process, not the UI. Skipping the
                // Liquid Glass scene keeps tests independent of GPU shader
                // compilation, which crashes the iOS 26 Simulator's display
                // server on some Intel Macs.
                Color.clear
            } else {
                RootView()
                    .environment(library)
                    .environment(progress)
                    .environment(purchases)
                    .task { await purchases.prepare() }
            }
        }
    }

    /// True when launched by XCTest/Swift Testing as the host for unit tests.
    private static var isUnitTestHost: Bool {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCTestConfigurationFilePath"] != nil || environment["XCTestBundlePath"] != nil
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
