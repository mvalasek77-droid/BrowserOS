import Foundation

/// Overall verdict for a set of findings.
enum ThreatLevel: Int, Codable, Comparable {
    case secure = 0
    case elevated = 1
    case underAttack = 2

    static func < (lhs: ThreatLevel, rhs: ThreatLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    var title: String {
        switch self {
        case .secure: return "No attack detected"
        case .elevated: return "Elevated risk"
        case .underAttack: return "Possible active attack"
        }
    }

    var summary: String {
        switch self {
        case .secure:
            return "None of the checks found signs of interception, tampering or device compromise."
        case .elevated:
            return "Some settings or conditions make an attack easier, or look unusual. Review the warnings."
        case .underAttack:
            return "At least one check found a strong sign that traffic is being intercepted or the device is compromised."
        }
    }
}

struct ThreatAssessment: Codable, Hashable {
    var level: ThreatLevel
    /// 0 (clean) ... 100 (many critical findings).
    var score: Int
    var criticalCount: Int
    var warningCount: Int

    /// 100 = nothing found, 0 = many critical findings. Easier to read than a risk score.
    var protectionScore: Int { max(0, 100 - score) }

    static func assess(_ findings: [Finding]) -> ThreatAssessment {
        let critical = findings.filter { $0.severity == .critical }.count
        let warning = findings.filter { $0.severity == .warning }.count
        // Informational findings (context, guided manual checks) never cost points,
        // so a clean device reads a clean 100.
        let raw = critical * 40 + warning * 12
        let score = min(100, raw)

        let level: ThreatLevel
        if critical > 0 {
            level = .underAttack
        } else if warning > 0 {
            level = .elevated
        } else {
            level = .secure
        }
        return ThreatAssessment(level: level, score: score, criticalCount: critical, warningCount: warning)
    }
}

/// A complete scan, persisted in history.
struct ScanReport: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var date: Date = Date()
    var kind: Kind
    var findings: [Finding]
    var assessment: ThreatAssessment
    /// The user's answer to "Are you using a VPN?", when they were asked about this scan.
    var vpnAnswer: VPNAnswer? = nil
    /// The plan the scan ran on, so its summary can show what Ultra or Max added.
    /// Optional: reports saved before this field decode as nil (treated as Free).
    var planTier: PlanTier? = nil

    enum Kind: String, Codable {
        case full = "Full scan"
        case network = "Network scan"
        case background = "Background scan"
    }

    init(kind: Kind, findings: [Finding], date: Date = Date()) {
        self.kind = kind
        self.date = date
        self.findings = findings.sorted { a, b in
            if a.severity != b.severity { return a.severity > b.severity }
            return a.title < b.title
        }
        self.assessment = ThreatAssessment.assess(findings)
    }

    func findings(in category: FindingCategory) -> [Finding] {
        findings.filter { $0.category == category }
    }
}
