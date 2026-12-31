import Foundation

/// The user's answer to "Are you using a VPN?".
enum VPNAnswer: String, Codable, CaseIterable, Sendable {
    /// A VPN the user installed and trusts.
    case mine
    /// The user isn't using a VPN, or doesn't recognize the one that's on.
    case notMine
    case notSure
}

/// How long a remembered answer keeps explaining VPN-shaped findings.
///
/// A VPN the user vouched for months ago must not excuse today's DNS warnings: people install
/// and remove VPNs, and a profile they trusted in June can be gone (or swapped) by August. The
/// answer therefore expires, the next scan reports those findings again, and AI Threat Scan asks the
/// question once more. Everything the user can't explain away (forged certificates, rewritten
/// canaries, public sites pointing at private addresses) is reported regardless of freshness.
enum VPNAnswerFreshness {
    /// Re-ask a week after the last answer.
    static let maxAge: TimeInterval = 7 * 24 * 60 * 60

    /// `maxAge` in whole days, for UI copy.
    static var days: Int { Int(maxAge / 86_400) }

    enum State: Equatable, Sendable {
        /// Nobody has answered yet.
        case neverAnswered
        /// Answered recently enough to explain findings.
        case fresh(VPNAnswer, age: TimeInterval)
        /// Answered, but too long ago to be trusted. Ask again.
        case stale(VPNAnswer, age: TimeInterval)
    }

    /// - Parameters:
    ///   - answer: the remembered answer, if any.
    ///   - answeredAt: when the user gave it. `nil` means it predates timestamps (or was set
    ///     by hand in Settings), which counts as stale so it gets confirmed once.
    static func state(answer: VPNAnswer?, answeredAt: Date?, now: Date = Date(),
                      maxAge: TimeInterval = VPNAnswerFreshness.maxAge) -> State {
        guard let answer else { return .neverAnswered }
        guard let answeredAt else { return .stale(answer, age: .infinity) }
        let age = now.timeIntervalSince(answeredAt)
        // A clock that jumped backwards (or a timestamp from the future) is not trustworthy.
        if age < 0 { return .stale(answer, age: 0) }
        return age < maxAge ? .fresh(answer, age: age) : .stale(answer, age: age)
    }

    /// The answer scans may use right now: fresh answers only.
    static func usableAnswer(answer: VPNAnswer?, answeredAt: Date?, now: Date = Date()) -> VPNAnswer? {
        if case .fresh(let answer, _) = state(answer: answer, answeredAt: answeredAt, now: now) { return answer }
        return nil
    }

    /// True when there is an answer but it has aged out, so the question should come back.
    static func needsReconfirm(answer: VPNAnswer?, answeredAt: Date?, now: Date = Date()) -> Bool {
        if case .stale = state(answer: answer, answeredAt: answeredAt, now: now) { return true }
        return false
    }
}

/// VPNs legitimately do some things that look like attacks from inside the phone, mostly
/// around DNS: ExpressVPN, NordVPN, Mullvad, Proton and others send every DNS lookup to
/// their own servers (even lookups addressed to 1.1.1.1) to prevent leaks, and many block
/// ad or tracker domains. A VPN the user didn't install is itself a classic attack, so
/// AI Threat Scan asks rather than assuming either way.
enum VPNContext {
    static let tunnelID = "network.vpn"

    /// Findings a trusted VPN can explain. Forged certificates, rewritten canaries and public
    /// sites pointing at private addresses are never explained away: a VPN must not do those.
    static let explainablePrefixes = ["network.dns.transit", "network.dns.blocked", "network.dns.nxdomain"]

    static func isExplainable(_ f: Finding) -> Bool {
        explainablePrefixes.contains { f.id.hasPrefix($0) }
    }

    static func tunnelDetected(_ findings: [Finding]) -> Bool {
        findings.contains { $0.id == tunnelID }
    }

    /// Ask when a VPN tunnel is on, the scan shows something it could explain, and nobody has
    /// answered yet. With no tunnel there's no VPN to vouch for: asking would only invite an
    /// "It's mine" that excuses a network's real DNS interception.
    static func shouldAsk(_ report: ScanReport) -> Bool {
        report.vpnAnswer == nil && tunnelDetected(report.findings)
            && report.findings.contains { isExplainable($0) && $0.severity >= .warning }
    }

    /// The two-minute self-test that tells a VPN apart from a hostile network, shown wherever
    /// a VPN-explainable finding appears. It's how BR-001 was confirmed on a real phone.
    static let selfTestSteps: [String] = [
        "Check the VPN is yours: open Settings > General > VPN & Device Management. The VPN listed should be one you installed (for example ExpressVPN), with no profile you don't recognize.",
        "Turn your VPN off and scan again on the same network. If the warning goes away, your VPN caused it: turn it back on and tell AI Threat Scan it's yours. If the warning stays with the VPN off, this network is intercepting your DNS, so don't log in to anything on it.",
    ]

    static var selfTestText: String {
        selfTestSteps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
    }

    static let expectedNote = " You told AI Threat Scan you're using your own VPN. VPNs route DNS through their own servers (to stop leaks) and often block tracking sites, which is what this check saw."

    static func apply(_ answer: VPNAnswer, to findings: [Finding]) -> [Finding] {
        // An answer about "your VPN" only explains anything while a VPN is actually on.
        let tunnel = tunnelDetected(findings)
        return findings.map { f in
            var g = f
            switch answer {
            case .mine:
                if tunnel && isExplainable(f) && f.severity >= .warning {
                    g.severity = .info
                    g.title = "Expected with your VPN: " + f.title.prefix(1).lowercased() + f.title.dropFirst()
                    g.detail += expectedNote
                    g.recommendation = "Nothing to do. If this still appears with your VPN turned off, scan again."
                } else if f.id == tunnelID {
                    g.detail += " You confirmed this VPN is one you installed."
                }
            case .notMine:
                if f.id == tunnelID {
                    g.severity = .warning
                    g.title = "A VPN you don't recognize is on"
                    g.detail = "Your traffic is going through a VPN you didn't set up. Whoever runs it can see where you go online and redirect your traffic. Unknown VPNs usually arrive with a configuration profile from a scam or a \"security\" app."
                    g.recommendation = "Open Settings > VPN and turn it off, then Settings > General > VPN & Device Management and delete any profile or VPN you don't recognize. Scan again afterwards."
                    g.aiContext = "Scam scripts talk victims into installing VPN profiles that route all traffic through the attacker."
                }
            case .notSure:
                if f.id == tunnelID || (isExplainable(f) && f.severity >= .warning) {
                    g.recommendation = "Find out in two minutes:\n" + selfTestText
                }
            }
            return g
        }
    }
}

extension ScanReport {
    /// The same report (same id and date) re-evaluated with the user's VPN answer.
    func applyingVPNAnswer(_ answer: VPNAnswer) -> ScanReport {
        var r = ScanReport(kind: kind, findings: VPNContext.apply(answer, to: findings), date: date)
        r.id = id
        r.vpnAnswer = answer
        r.planTier = planTier
        return r
    }
}
