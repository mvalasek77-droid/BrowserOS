import Foundation
import Testing
@testable import LeonidaGuide

@MainActor
@Suite("Progress store")
struct ProgressStoreTests {
    let defaults: UserDefaults
    let content: GuideContent

    init() throws {
        let suite = "ProgressStoreTests.\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: suite))
        content = try GuideContent.load()
    }

    @Test func freshStoreIsEmpty() {
        let store = ProgressStore(defaults: defaults)
        #expect(store.readTipIDs.isEmpty)
        #expect(store.savedTipIDs.isEmpty)
        #expect(store.showSpoilers == false)
        #expect(store.hasCompletedOnboarding == false)
        #expect(store.platform == .playstation)
        #expect(store.progress(of: content.tips) == 0)
        #expect(store.progress(of: []) == 0)
    }

    @Test func readingIsIdempotentAndPersists() throws {
        let tip = try #require(content.tips.first)
        let store = ProgressStore(defaults: defaults)
        store.markRead(tip)
        store.markRead(tip)
        #expect(store.readTipIDs == [tip.id])

        let reloaded = ProgressStore(defaults: defaults)
        #expect(reloaded.isRead(tip))
        #expect(reloaded.progress(of: [tip]) == 1)
    }

    @Test func savingToggles() throws {
        let tip = try #require(content.tips.last)
        let store = ProgressStore(defaults: defaults)
        store.toggleSaved(tip)
        #expect(store.isSaved(tip))
        store.toggleSaved(tip)
        #expect(!store.isSaved(tip))
    }

    @Test func preferencesPersist() {
        let store = ProgressStore(defaults: defaults)
        store.showSpoilers = true
        store.platform = .xbox
        store.hasCompletedOnboarding = true

        let reloaded = ProgressStore(defaults: defaults)
        #expect(reloaded.showSpoilers)
        #expect(reloaded.platform == .xbox)
        #expect(reloaded.hasCompletedOnboarding)
    }

    @Test func resetClearsProgressButKeepsPreferences() throws {
        let tip = try #require(content.tips.first)
        let store = ProgressStore(defaults: defaults)
        store.showSpoilers = true
        store.markRead(tip)
        store.toggleSaved(tip)
        store.resetProgress()
        #expect(store.readTipIDs.isEmpty)
        #expect(store.savedTipIDs.isEmpty)
        #expect(store.showSpoilers)
    }

    @Test func checklistTicksToggleCountAndPersist() throws {
        let list = try #require(content.checklists.first)
        let item = try #require(list.items.first)
        let store = ProgressStore(defaults: defaults)
        #expect(store.progress(of: list) == 0)

        store.toggleChecked(item)
        #expect(store.isChecked(item))
        #expect(store.checkedCount(in: list) == 1)
        #expect(store.progress(of: list) == 1 / Double(list.items.count))

        let reloaded = ProgressStore(defaults: defaults)
        #expect(reloaded.isChecked(item))

        store.toggleChecked(item)
        #expect(!store.isChecked(item))
    }

    @Test func untickAllOnlyAffectsThatChecklist() throws {
        #expect(content.checklists.count >= 2)
        let first = content.checklists[0], second = content.checklists[1]
        let store = ProgressStore(defaults: defaults)
        for item in first.items + second.items { store.toggleChecked(item) }
        store.uncheckAll(in: first)
        #expect(store.checkedCount(in: first) == 0)
        #expect(store.checkedCount(in: second) == second.items.count)
        #expect(store.progress(of: second) == 1)
    }

    @Test func legalAcceptanceIsVersionedAndSurvivesReset() throws {
        let tip = try #require(content.tips.first)
        let item = try #require(content.checklists.first?.items.first)
        let store = ProgressStore(defaults: defaults)
        #expect(!store.hasAccepted(legalVersion: AppInfo.legalVersion))

        store.acceptLegal(version: AppInfo.legalVersion)
        #expect(store.hasAccepted(legalVersion: AppInfo.legalVersion))
        #expect(!store.hasAccepted(legalVersion: "2099-01-01"), "a newer version must re-prompt")
        #expect(ProgressStore(defaults: defaults).hasAccepted(legalVersion: AppInfo.legalVersion))

        store.markRead(tip)
        store.toggleChecked(item)
        store.resetProgress()
        #expect(store.checkedItemIDs.isEmpty)
        #expect(store.hasAccepted(legalVersion: AppInfo.legalVersion), "reset must not revoke consent")
    }

    @Test func markdownParserHandlesLegalDocs() {
        let blocks = MarkdownBlock.parse("# Title\n\nPara one\ncontinues.\n\n## Section\n- bullet")
        #expect(blocks == [.heading("Title"), .paragraph("Para one continues."), .subheading("Section"), .bullet("bullet")])
        for doc in LegalDocument.allCases {
            #expect(!MarkdownBlock.parse(doc.load()).isEmpty)
            #expect(doc.load().contains("Effective"))
        }
    }
}
