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
    let categories: [GuideCategory]
    let tips: [Tip]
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
        tips.filter { $0.category == category.id }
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
