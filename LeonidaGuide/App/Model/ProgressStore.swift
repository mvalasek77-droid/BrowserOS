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
        static let checked = "progress.checkedItemIDs"
        static let legal = "legal.acceptedVersion"
    }

    enum Platform: String, CaseIterable, Identifiable {
        case playstation, xbox
        var id: String { rawValue }
        var label: String { self == .playstation ? "PlayStation" : "Xbox" }
    }

    private let defaults: UserDefaults

    private(set) var readTipIDs: Set<String> { didSet { persist(readTipIDs, Key.read) } }
    private(set) var savedTipIDs: Set<String> { didSet { persist(savedTipIDs, Key.saved) } }
    private(set) var checkedItemIDs: Set<String> { didSet { persist(checkedItemIDs, Key.checked) } }

    /// Version of the Terms/Privacy the user accepted. When `LegalDocument`
    /// bumps its version the onboarding consent step is shown again.
    private(set) var acceptedLegalVersion: String? { didSet { defaults.set(acceptedLegalVersion, forKey: Key.legal) } }

    var showSpoilers: Bool { didSet { defaults.set(showSpoilers, forKey: Key.showSpoilers) } }
    var hasCompletedOnboarding: Bool { didSet { defaults.set(hasCompletedOnboarding, forKey: Key.onboarded) } }
    var platform: Platform { didSet { defaults.set(platform.rawValue, forKey: Key.platform) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        readTipIDs = Set(defaults.stringArray(forKey: Key.read) ?? [])
        savedTipIDs = Set(defaults.stringArray(forKey: Key.saved) ?? [])
        checkedItemIDs = Set(defaults.stringArray(forKey: Key.checked) ?? [])
        acceptedLegalVersion = defaults.string(forKey: Key.legal)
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

    // MARK: Checklists

    func isChecked(_ item: ChecklistItem) -> Bool { checkedItemIDs.contains(item.id) }

    func toggleChecked(_ item: ChecklistItem) {
        if checkedItemIDs.contains(item.id) {
            checkedItemIDs.remove(item.id)
        } else {
            checkedItemIDs.insert(item.id)
        }
    }

    func uncheckAll(in checklist: Checklist) {
        checkedItemIDs.subtract(checklist.items.map(\.id))
    }

    /// Number of ticked items in `checklist`.
    func checkedCount(in checklist: Checklist) -> Int {
        checklist.items.reduce(into: 0) { count, item in
            if checkedItemIDs.contains(item.id) { count += 1 }
        }
    }

    /// Fraction of `checklist` ticked, in 0...1. Empty checklist → 0.
    func progress(of checklist: Checklist) -> Double {
        guard !checklist.items.isEmpty else { return 0 }
        return Double(checkedCount(in: checklist)) / Double(checklist.items.count)
    }

    // MARK: Legal

    func hasAccepted(legalVersion version: String) -> Bool { acceptedLegalVersion == version }

    func acceptLegal(version: String) { acceptedLegalVersion = version }

    // MARK: Reset

    /// Clears reading progress, bookmarks and checklist ticks. Preferences
    /// and legal acceptance are kept: the user already agreed to the terms.
    func resetProgress() {
        readTipIDs = []
        savedTipIDs = []
        checkedItemIDs = []
    }

    private func persist(_ ids: Set<String>, _ key: String) {
        defaults.set(ids.sorted(), forKey: key)
    }
}
