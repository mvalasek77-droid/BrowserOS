import Foundation
import Testing
@testable import LeonidaGuide

/// Guards the bundled content. These mirror Scripts/validate_content.py so a
/// broken edit fails both locally (Xcode) and in a Linux CI job.
@Suite("Guide content")
struct GuideContentTests {
    let content: GuideContent

    init() throws {
        // Hosted unit tests run inside the app, so Bundle.main is the app bundle.
        content = try GuideContent.load()
    }

    @Test func decodesWithContent() {
        #expect(content.schemaVersion == 1)
        #expect(content.tips.count >= 80)
        #expect(!content.categories.isEmpty)
    }

    @Test func idsAreUnique() {
        #expect(Set(content.tips.map(\.id)).count == content.tips.count)
        #expect(Set(content.categories.map(\.id)).count == content.categories.count)
    }

    @Test func everyTipHasAKnownCategoryAndSources() {
        let categoryIDs = Set(content.categories.map(\.id))
        for tip in content.tips {
            #expect(categoryIDs.contains(tip.category), "\(tip.id) has unknown category")
            #expect(!tip.sources.isEmpty, "\(tip.id) has no sources")
            #expect(content.resolvedSources(for: tip).count == tip.sources.count, "\(tip.id) cites a missing source")
            #expect(!tip.body.isEmpty, "\(tip.id) has no body")
        }
    }

    @Test func everyCategoryHasAFreePreview() {
        for category in content.categories {
            let tips = content.tips(in: category)
            #expect(!tips.isEmpty, "\(category.id) is empty")
            #expect(tips.contains(where: \.isFree), "\(category.id) has no free tip")
        }
    }

    @Test func officialTipsCiteRockstar() {
        for tip in content.tips where tip.confidence == .official {
            #expect(tip.sources.contains("rockstar"), "\(tip.id) is official without a Rockstar source")
        }
    }

    @Test func everyTintAndSymbolResolves() {
        let known: Set<String> = ["pink", "orange", "teal", "red", "green", "purple", "yellow", "blue", "mint", "indigo", "cyan", "brown"]
        for category in content.categories {
            #expect(known.contains(category.tint), "\(category.id) tint \(category.tint)")
            #expect(!category.symbol.isEmpty)
        }
    }

    @Test func searchMatchesAllTerms() {
        let results = content.search("ankle monitor")
        #expect(!results.isEmpty)
        #expect(results.allSatisfy { $0.searchText.contains("ankle") && $0.searchText.contains("monitor") })
        #expect(content.search("   ").isEmpty)
        #expect(content.search("zzzz-not-a-real-term").isEmpty)
    }

    @Test func tipOfTheDayIsStableWithinADay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let morning = Date(timeIntervalSince1970: 1_796_000_000)
        let evening = morning.addingTimeInterval(60 * 60 * 10)
        let tomorrow = morning.addingTimeInterval(60 * 60 * 24)
        let a = content.tipOfTheDay(for: morning, calendar: calendar)
        let b = content.tipOfTheDay(for: evening, calendar: calendar)
        let c = content.tipOfTheDay(for: tomorrow, calendar: calendar)
        if calendar.isDate(morning, inSameDayAs: evening) { #expect(a == b) }
        #expect(a != c)
    }

    @Test func malformedJSONThrowsInsteadOfCrashing() {
        #expect(throws: GuideLoadError.self) {
            _ = try GuideContent.decode(Data("{\"nope\": true}".utf8))
        }
    }
}
