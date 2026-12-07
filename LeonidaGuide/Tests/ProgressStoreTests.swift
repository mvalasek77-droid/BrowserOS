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

    @Test func markdownParserHandlesLegalDocs() {
        let blocks = MarkdownBlock.parse("# Title\n\nPara one\ncontinues.\n\n## Section\n- bullet")
        #expect(blocks == [.heading("Title"), .paragraph("Para one continues."), .subheading("Section"), .bullet("bullet")])
        for doc in LegalDocument.allCases {
            #expect(!MarkdownBlock.parse(doc.load()).isEmpty)
            #expect(doc.load().contains("Effective"))
        }
    }
}
