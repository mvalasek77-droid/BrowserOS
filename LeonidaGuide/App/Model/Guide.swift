import CoreGraphics
import Foundation

// MARK: - Guide content model
//
// Mirrors App/Resources/guide.json. The schema is validated on every build of
// the test target (GuideContentTests) and by Scripts/validate_content.py so a
// bad content edit can never ship a crash.

struct GuideContent: Decodable, Sendable {
    let schemaVersion: Int
    let contentVersion: String
    let updated: String
    let sources: [String: Source]
    let parts: [GuidePart]
    let categories: [GuideCategory]
    let tips: [Tip]
    let checklists: [Checklist]
    /// Schematic map of where things are. Empty for older content.
    let map: GuideMap

    // Lookup tables built once at decode time so list rows never scan the
    // whole tip array to find their section number.
    private let tipsByID: [String: Tip]
    private let tipsByCategory: [String: [Tip]]
    private let chapterNumbers: [String: Int]
    private let sectionNumbers: [String: String]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, contentVersion, updated, sources, parts, categories, tips, checklists, map
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        contentVersion = try c.decode(String.self, forKey: .contentVersion)
        updated = try c.decode(String.self, forKey: .updated)
        sources = try c.decode([String: Source].self, forKey: .sources)
        // Decode into locals first: a struct can't read its own stored
        // properties until every one of them is initialised.
        let categories = try c.decode([GuideCategory].self, forKey: .categories)
        let tips = try c.decode([Tip].self, forKey: .tips)
        self.categories = categories
        self.tips = tips
        checklists = try c.decodeIfPresent([Checklist].self, forKey: .checklists) ?? []
        map = try c.decodeIfPresent(GuideMap.self, forKey: .map) ?? .empty
        // Older content without a table of contents still renders as one part.
        let decodedParts = try c.decodeIfPresent([GuidePart].self, forKey: .parts) ?? []
        parts = decodedParts.isEmpty
            ? [GuidePart(id: "guide", numeral: "I", title: "The Guide", subtitle: "", categories: categories.map(\.id))]
            : decodedParts

        tipsByID = Dictionary(tips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let grouped = Dictionary(grouping: tips, by: \.category)
        tipsByCategory = grouped
        var chapters: [String: Int] = [:]
        var sections: [String: String] = [:]
        for (index, category) in categories.enumerated() {
            let number = index + 1
            chapters[category.id] = number
            for (offset, tip) in (grouped[category.id] ?? []).enumerated() {
                sections[tip.id] = "\(number).\(offset + 1)"
            }
        }
        chapterNumbers = chapters
        sectionNumbers = sections
    }
}

// MARK: - Map

/// A schematic (not to scale) map: named areas laid out on a unit square
/// and pins that each point at the tip explaining them.
struct GuideMap: Decodable, Sendable {
    let note: String
    let areas: [MapArea]
    let pins: [MapPin]
    /// District and landmark names shown once the map is zoomed in.
    let labels: [MapLabel]

    /// Where each pin is drawn, in unit coordinates. Pins sharing an area are
    /// fanned out on a golden-angle spiral inside its ellipse, so they never
    /// sit on top of each other however many an area holds.
    let positions: [String: CGPoint]

    static let empty = GuideMap(note: "", areas: [], pins: [])

    private enum CodingKeys: String, CodingKey { case note, areas, pins, labels }

    init(note: String, areas: [MapArea], pins: [MapPin], labels: [MapLabel] = []) {
        self.note = note
        self.areas = areas
        self.pins = pins
        self.labels = labels
        positions = Self.layout(areas: areas, pins: pins)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            note: try c.decodeIfPresent(String.self, forKey: .note) ?? "",
            areas: try c.decode([MapArea].self, forKey: .areas),
            pins: try c.decode([MapPin].self, forKey: .pins),
            labels: try c.decodeIfPresent([MapLabel].self, forKey: .labels) ?? []
        )
    }

    func area(withID id: String?) -> MapArea? {
        guard let id else { return nil }
        return areas.first { $0.id == id }
    }

    func pins(in area: MapArea) -> [MapPin] {
        pins.filter { $0.area == area.id }
    }

    /// Pins outside every labelled area: listed, never drawn.
    var unplacedPins: [MapPin] {
        let ids = Set(areas.map(\.id))
        return pins.filter { pin in pin.area.map { !ids.contains($0) } ?? true }
    }

    private static func layout(areas: [MapArea], pins: [MapPin]) -> [String: CGPoint] {
        let golden = Double.pi * (3 - 5.0.squareRoot())
        var result: [String: CGPoint] = [:]
        // Pins with a surveyed spot (x, y) go exactly there.
        for pin in pins {
            if let x = pin.x, let y = pin.y { result[pin.id] = CGPoint(x: x, y: y) }
        }
        for area in areas {
            let members = pins.filter { $0.area == area.id && ($0.x == nil || $0.y == nil) }
            for (index, pin) in members.enumerated() {
                // r = sqrt((i + 0.5) / n) spreads points evenly over the disc.
                let r = ((Double(index) + 0.5) / Double(members.count)).squareRoot()
                let angle = Double(index) * golden
                result[pin.id] = CGPoint(
                    x: area.x + area.spreadX * r * cos(angle),
                    y: area.y + area.spreadY * r * sin(angle)
                )
            }
        }
        return result
    }
}

struct MapArea: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let x: Double
    let y: Double
    let spreadX: Double
    let spreadY: Double
    let tint: String
    /// Zoom used when the area's bubble is tapped; nil for the default.
    let zoom: Double?
}

struct MapLabel: Decodable, Identifiable, Hashable, Sendable {
    let name: String
    let x: Double
    let y: Double
    var id: String { name }
}

struct MapPin: Decodable, Identifiable, Hashable, Sendable {
    enum Kind: String, Decodable, CaseIterable, Identifiable, Sendable {
        case weapon, vehicle, collectible, secret, radio, shop, story
        var id: String { rawValue }

        var label: String {
            switch self {
            case .weapon: "Weapons"
            case .vehicle: "Vehicles"
            case .collectible: "Collectibles"
            case .secret: "Secrets"
            case .radio: "Radio"
            case .shop: "Shops"
            case .story: "Story"
            }
        }

        var symbol: String {
            switch self {
            case .weapon: "scope"
            case .vehicle: "car.fill"
            case .collectible: "star.fill"
            case .secret: "sparkles"
            case .radio: "radio.fill"
            case .shop: "bag.fill"
            case .story: "flag.fill"
            }
        }

        var tint: String {
            switch self {
            case .weapon: "red"
            case .vehicle: "cyan"
            case .collectible: "yellow"
            case .secret: "purple"
            case .radio: "pink"
            case .shop: "mint"
            case .story: "orange"
            }
        }
    }

    let id: String
    let title: String
    let kind: Kind
    /// MapArea id, or nil for a spot outside the labelled areas.
    let area: String?
    let place: String
    let tip: String
    /// Optional exact spot on the map; otherwise laid out inside the area.
    let x: Double?
    let y: Double?
}

/// A top-level division of the book ("Part II · The Story").
struct GuidePart: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let numeral: String
    let title: String
    let subtitle: String
    let categories: [String]
}

/// A tickable list, like the "before you leave" pages in a printed guide.
struct Checklist: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let symbol: String
    let tint: String
    let isFree: Bool
    let spoiler: Bool
    let chapter: String?
    let items: [ChecklistItem]

    private enum CodingKeys: String, CodingKey {
        case id, title, subtitle, symbol, tint, isFree, spoiler, chapter, items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        subtitle = try c.decode(String.self, forKey: .subtitle)
        symbol = try c.decode(String.self, forKey: .symbol)
        tint = try c.decode(String.self, forKey: .tint)
        isFree = try c.decodeIfPresent(Bool.self, forKey: .isFree) ?? false
        spoiler = try c.decodeIfPresent(Bool.self, forKey: .spoiler) ?? false
        chapter = try c.decodeIfPresent(String.self, forKey: .chapter)
        items = try c.decode([ChecklistItem].self, forKey: .items)
    }
}

/// One letter of the A–Z index.
struct IndexGroup: Identifiable, Hashable, Sendable {
    let letter: String
    let tips: [Tip]
    var id: String { letter }
}

struct ChecklistItem: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let text: String
    /// Optional tip that explains the item in depth.
    let tip: String?
}

struct Source: Decodable, Hashable, Sendable {
    let name: String
    let url: URL
}

struct GuideCategory: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let symbol: String
    let tint: String
}

struct Tip: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let category: String
    let title: String
    let summary: String
    let body: [String]
    let proTip: String?
    let confidence: Confidence
    let isFree: Bool
    let spoiler: Bool
    let hiddenGem: Bool
    let chapter: String?
    let input: ControllerInput?
    let sources: [String]

    private enum CodingKeys: String, CodingKey {
        case id, category, title, summary, body, proTip, confidence, isFree
        case spoiler, hiddenGem, chapter, input, sources
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        category = try c.decode(String.self, forKey: .category)
        title = try c.decode(String.self, forKey: .title)
        summary = try c.decode(String.self, forKey: .summary)
        body = try c.decode([String].self, forKey: .body)
        proTip = try c.decodeIfPresent(String.self, forKey: .proTip)
        confidence = try c.decode(Confidence.self, forKey: .confidence)
        isFree = try c.decode(Bool.self, forKey: .isFree)
        spoiler = try c.decodeIfPresent(Bool.self, forKey: .spoiler) ?? false
        hiddenGem = try c.decodeIfPresent(Bool.self, forKey: .hiddenGem) ?? false
        chapter = try c.decodeIfPresent(String.self, forKey: .chapter)
        input = try c.decodeIfPresent(ControllerInput.self, forKey: .input)
        sources = try c.decode([String].self, forKey: .sources)
    }

    /// Lower-cased haystack used by search. Built once per tip.
    var searchText: String {
        ([title, summary, proTip ?? "", chapter ?? ""] + body).joined(separator: " ").lowercased()
    }
}

struct ControllerInput: Decodable, Hashable, Sendable {
    let playstation: String
    let xbox: String
}

/// How much weight a tip deserves. Shown on every card so users can judge
/// community claims for themselves — the guide never presents a rumour as fact.
enum Confidence: String, Decodable, CaseIterable, Sendable {
    case official, confirmed, reported, theory

    var label: String {
        switch self {
        case .official: "Official"
        case .confirmed: "Confirmed"
        case .reported: "Reported"
        case .theory: "Theory"
        }
    }

    var symbol: String {
        switch self {
        case .official: "checkmark.seal.fill"
        case .confirmed: "checkmark.circle.fill"
        case .reported: "person.2.wave.2.fill"
        case .theory: "questionmark.diamond.fill"
        }
    }

    var explanation: String {
        switch self {
        case .official: "Stated by Rockstar Games."
        case .confirmed: "Multiple independent guides agree."
        case .reported: "Reported by one or two sources; not yet widely verified."
        case .theory: "Disputed or unverified. Treat as speculation."
        }
    }
}

enum GuideLoadError: LocalizedError {
    case missingResource
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .missingResource: "The guide content is missing from the app bundle."
        case .invalid(let detail): "The guide content couldn't be read. \(detail)"
        }
    }
}

extension GuideContent {
    static func load(from bundle: Bundle = .main) throws -> GuideContent {
        guard let url = bundle.url(forResource: "guide", withExtension: "json") else {
            throw GuideLoadError.missingResource
        }
        return try decode(Data(contentsOf: url))
    }

    static func decode(_ data: Data) throws -> GuideContent {
        do {
            return try JSONDecoder().decode(GuideContent.self, from: data)
        } catch {
            throw GuideLoadError.invalid(String(describing: error))
        }
    }

    func tips(in category: GuideCategory) -> [Tip] {
        tipsByCategory[category.id] ?? []
    }

    func tip(withID id: String) -> Tip? { tipsByID[id] }

    func categories(in part: GuidePart) -> [GuideCategory] {
        part.categories.compactMap { id in categories.first { $0.id == id } }
    }

    /// 1-based chapter number in book order ("Chapter 7").
    func chapterNumber(of category: GuideCategory) -> Int {
        chapterNumbers[category.id] ?? 0
    }

    /// Section number like "7.3": chapter, then position within the chapter.
    func sectionNumber(of tip: Tip) -> String {
        sectionNumbers[tip.id] ?? ""
    }

    /// Every tip, alphabetised and grouped by first letter, for the index.
    func alphabeticalIndex() -> [IndexGroup] {
        let sorted = tips.sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        let grouped = Dictionary(grouping: sorted) { tip -> String in
            let first = tip.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .first
            guard let first, first.isLetter else { return "#" }
            return String(first).uppercased()
        }
        return grouped.keys.sorted { lhs, rhs in
            // "#" (titles starting with digits or symbols) goes last.
            if lhs == "#" { return false }
            if rhs == "#" { return true }
            return lhs < rhs
        }
        .map { IndexGroup(letter: $0, tips: grouped[$0] ?? []) }
    }

    func category(for tip: Tip) -> GuideCategory? {
        categories.first { $0.id == tip.category }
    }

    func resolvedSources(for tip: Tip) -> [Source] {
        tip.sources.compactMap { sources[$0] }
    }

    /// Deterministic "tip of the day": the same tip all day, a new one tomorrow.
    func tipOfTheDay(for date: Date = .now, calendar: Calendar = .current) -> Tip? {
        guard !tips.isEmpty else { return nil }
        let day = calendar.ordinality(of: .day, in: .era, for: date) ?? 0
        return tips[day % tips.count]
    }

    func search(_ query: String) -> [Tip] {
        let terms = query.lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        guard !terms.isEmpty else { return [] }
        return tips.filter { tip in
            let haystack = tip.searchText
            return terms.allSatisfy { haystack.contains($0) }
        }
    }
}
