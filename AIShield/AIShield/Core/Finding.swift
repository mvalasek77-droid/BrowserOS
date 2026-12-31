import Foundation

/// How serious a single observation is.
enum Severity: Int, Codable, Comparable, CaseIterable {
    case pass = 0
    case info = 1
    case warning = 2
    case critical = 3

    static func < (lhs: Severity, rhs: Severity) -> Bool { lhs.rawValue < rhs.rawValue }

    var label: String {
        switch self {
        case .pass: return "OK"
        case .info: return "Info"
        case .warning: return "Warning"
        case .critical: return "Critical"
        }
    }
}

enum FindingCategory: String, Codable, CaseIterable {
    case network = "Network"
    case device = "Device"
    case message = "Message"
}

/// One result produced by a check.
struct Finding: Identifiable, Codable, Hashable {
    /// Stable id of the check that produced it, plus a suffix when one check yields several findings.
    var id: String
    var category: FindingCategory
    var title: String
    var detail: String
    var severity: Severity
    /// What the user should do about it.
    var recommendation: String?
    /// Why this matters when the attacker is using AI tooling (automated MITM, phishing kits, voice clones...).
    var aiContext: String?

    init(id: String,
         category: FindingCategory,
         title: String,
         detail: String,
         severity: Severity,
         recommendation: String? = nil,
         aiContext: String? = nil) {
        self.id = id
        self.category = category
        self.title = title
        self.detail = detail
        self.severity = severity
        self.recommendation = recommendation
        self.aiContext = aiContext
    }
}
