import Foundation
import Observation

// MARK: - ProgressStore
//
// On-device reading progress, bookmarks and preferences. Everything lives in
// UserDefaults on the device — nothing is sent anywhere (see PRIVACY.md).

@MainActor
@Observable
final class ProgressStore {

    private enum Key {
        static let read = "progress.readTipIDs"
        static let saved = "progress.savedTipIDs"
        static let showSpoilers = "prefs.showSpoilers"
        static let onboarded = "prefs.hasCompletedOnboarding"
        static let platform = "prefs.controllerPlatform"
    }

    enum Platform: String, CaseIterable, Identifiable {
        case playstation, xbox
        var id: String { rawValue }
        var label: String { self == .playstation ? "PlayStation" : "Xbox" }
    }

    private let defaults: UserDefaults

    private(set) var readTipIDs: Set<String> { didSet { persist(readTipIDs, Key.read) } }
    private(set) var savedTipIDs: Set<String> { didSet { persist(savedTipIDs, Key.saved) } }

    var showSpoilers: Bool { didSet { defaults.set(showSpoilers, forKey: Key.showSpoilers) } }
    var hasCompletedOnboarding: Bool { didSet { defaults.set(hasCompletedOnboarding, forKey: Key.onboarded) } }
    var platform: Platform { didSet { defaults.set(platform.rawValue, forKey: Key.platform) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        readTipIDs = Set(defaults.stringArray(forKey: Key.read) ?? [])
        savedTipIDs = Set(defaults.stringArray(forKey: Key.saved) ?? [])
        showSpoilers = defaults.bool(forKey: Key.showSpoilers)
        hasCompletedOnboarding = defaults.bool(forKey: Key.onboarded)
        platform = Platform(rawValue: defaults.string(forKey: Key.platform) ?? "") ?? .playstation
    }

    // MARK: Reading

    func isRead(_ tip: Tip) -> Bool { readTipIDs.contains(tip.id) }

    func markRead(_ tip: Tip) {
        guard !readTipIDs.contains(tip.id) else { return }
        readTipIDs.insert(tip.id)
    }

    /// Fraction of `tips` the user has opened, in 0...1. Empty input → 0.
    func progress(of tips: [Tip]) -> Double {
        guard !tips.isEmpty else { return 0 }
        let read = tips.reduce(into: 0) { count, tip in
            if readTipIDs.contains(tip.id) { count += 1 }
        }
        return Double(read) / Double(tips.count)
    }

    // MARK: Saved

    func isSaved(_ tip: Tip) -> Bool { savedTipIDs.contains(tip.id) }

    func toggleSaved(_ tip: Tip) {
        if savedTipIDs.contains(tip.id) {
            savedTipIDs.remove(tip.id)
        } else {
            savedTipIDs.insert(tip.id)
        }
    }

    // MARK: Reset

    func resetProgress() {
        readTipIDs = []
        savedTipIDs = []
    }

    private func persist(_ ids: Set<String>, _ key: String) {
        defaults.set(ids.sorted(), forKey: key)
    }
}
