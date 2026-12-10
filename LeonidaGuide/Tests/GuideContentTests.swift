import CoreGraphics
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
            #expect(tips.contains { $0.isFree }, "\(category.id) has no free tip")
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

    // MARK: Guidebook structure

    @Test func partsCoverEveryChapterOnceInBookOrder() {
        let flattened = content.parts.flatMap(\.categories)
        #expect(flattened == content.categories.map(\.id))
        #expect(Set(flattened).count == flattened.count)
        for part in content.parts {
            #expect(content.categories(in: part).count == part.categories.count, "\(part.id) names a missing chapter")
        }
    }

    @Test func chapterAndSectionNumbersAreSequential() throws {
        for (index, category) in content.categories.enumerated() {
            #expect(content.chapterNumber(of: category) == index + 1)
            for (offset, tip) in content.tips(in: category).enumerated() {
                #expect(content.sectionNumber(of: tip) == "\(index + 1).\(offset + 1)")
            }
        }
        let numbers = content.tips.map { content.sectionNumber(of: $0) }
        #expect(Set(numbers).count == numbers.count, "section numbers must be unique")
        #expect(!numbers.contains(""))
    }

    @Test func checklistsAreWellFormed() {
        #expect(!content.checklists.isEmpty)
        #expect(content.checklists.contains { $0.isFree }, "at least one checklist must be free")
        let itemIDs = content.checklists.flatMap { $0.items.map(\.id) }
        #expect(Set(itemIDs).count == itemIDs.count, "checklist item ids must be unique")
        for list in content.checklists {
            #expect(!list.items.isEmpty, "\(list.id) is empty")
            for item in list.items {
                if let id = item.tip {
                    #expect(content.tip(withID: id) != nil, "\(item.id) links to missing tip \(id)")
                }
            }
        }
    }

    @Test func indexListsEveryTipOnceAlphabetically() {
        let groups = content.alphabeticalIndex()
        let all = groups.flatMap(\.tips)
        #expect(all.count == content.tips.count)
        #expect(Set(all.map(\.id)).count == content.tips.count)
        let letters = groups.map(\.letter)
        #expect(letters.filter { $0 != "#" } == letters.filter { $0 != "#" }.sorted())
        if let hash = letters.firstIndex(of: "#") { #expect(hash == letters.count - 1) }
        for group in groups {
            let titles = group.tips.map(\.title)
            #expect(titles == titles.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        }
    }

    @Test func contentWithoutPartsFallsBackToOnePart() throws {
        let json = """
        {"schemaVersion":1,"contentVersion":"t","updated":"t","sources":{},
         "categories":[{"id":"a","title":"A","subtitle":"s","symbol":"star","tint":"pink"}],"tips":[]}
        """
        let decoded = try GuideContent.decode(Data(json.utf8))
        #expect(decoded.parts.count == 1)
        #expect(decoded.parts.first?.categories == ["a"])
        #expect(decoded.checklists.isEmpty)
        #expect(decoded.map.pins.isEmpty)
    }

    @Test func mapPinsLinkToRealTipsAndKnownAreas() {
        let map = content.map
        #expect(!map.pins.isEmpty)
        #expect(Set(map.pins.map(\.id)).count == map.pins.count)
        let areaIDs = Set(map.areas.map(\.id))
        for pin in map.pins {
            #expect(content.tip(withID: pin.tip) != nil, "\(pin.id) links to a missing tip")
            if let area = pin.area {
                #expect(areaIDs.contains(area), "\(pin.id) is in unknown area \(area)")
            }
        }
        // Placed pins plus "Other spots" account for every pin exactly once.
        let placed = map.areas.reduce(0) { $0 + map.pins(in: $1).count }
        #expect(placed + map.unplacedPins.count == map.pins.count)
    }

    @Test func mapPinsAreLaidOutInsideTheirAreaAndApart() throws {
        let map = content.map
        for area in map.areas {
            var points: [CGPoint] = []
            for pin in map.pins(in: area) where pin.x == nil {
                points.append(try #require(map.positions[pin.id], "\(pin.id) has no position"))
            }
            for point in points {
                let dx = (point.x - area.x) / area.spreadX
                let dy = (point.y - area.y) / area.spreadY
                #expect(dx * dx + dy * dy <= 1.0001, "a pin left \(area.id)")
                #expect((0...1).contains(point.x) && (0...1).contains(point.y))
            }
            for (i, a) in points.enumerated() {
                for b in points[(i + 1)...] {
                    #expect(a != b, "two pins share a spot in \(area.id)")
                }
            }
        }
        #expect(map.unplacedPins.allSatisfy { map.positions[$0.id] == nil })
        for pin in map.pins where pin.x != nil {
            let point = try #require(map.positions[pin.id])
            #expect(point == CGPoint(x: pin.x ?? -1, y: pin.y ?? -1), "\(pin.id) ignores its exact spot")
        }
        for label in map.labels {
            #expect((0...1).contains(label.x) && (0...1).contains(label.y), "\(label.name) is off the map")
        }
    }
}
