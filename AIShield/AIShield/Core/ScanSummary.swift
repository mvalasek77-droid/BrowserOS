import Foundation

/// A plain-language explanation of a scan: what was checked, what was found, and what it
/// means for the user. Built deterministically from findings, so it's instant, free and
/// works offline. The AI investigator can go deeper on top of it.
struct ScanSummary: Hashable {
    enum Tone: Hashable { case reassuring, attention, alarm }

    struct CheckedItem: Hashable, Identifiable {
        var id: String { name }
        let name: String
        /// What this check looked for, in one plain sentence.
        let lookedFor: String
        /// The attacker's move this check hunts for, told from their side.
        let attackerMove: String
        /// nil when the check didn't run in this scan (e.g. network-only rescans).
        let outcome: Severity?
        /// The finding titles that decided the outcome.
        let result: String
        /// The plan this check belongs to; Ultra and Max checks are listed first.
        var tier: PlanTier = .free
    }

    let tone: Tone
    let headline: String
    let explanation: String
    let checked: [CheckedItem]
    /// Concrete next steps, most important first. Empty when nothing needs doing.
    let actions: [String]
    /// Possible innocent explanations to mention before the user panics.
    let innocentExplanations: [String]
    /// Optional good habits, shown when everything is fine.
    let tips: [String]

    var checksRun: Int { checked.filter { $0.outcome != nil }.count }

    /// Max checks, then Ultra, then the checks every plan runs (stable within each group).
    var checkedByTier: [CheckedItem] {
        checked.enumerated().sorted { a, b in
            a.element.tier != b.element.tier ? a.element.tier > b.element.tier : a.offset < b.offset
        }.map(\.element)
    }
}

enum ScanSummaryBuilder {
    private struct Check {
        let name: String
        let lookedFor: String
        let attackerMove: String
        let idPrefixes: [String]
        /// Plan- or audit-only checks: left out of the summary when they didn't run.
        var optional = false
        /// The plan that adds this check.
        var tier: PlanTier = .free
    }

    private static let catalog: [Check] = [
        Check(name: "HTTPS interception",
              lookedFor: "Whether anyone is decrypting your secure connections: certificates for well-known and randomly chosen banking, email and payment sites are checked for forgery, transparency logging and a legitimate lifetime, and both ends of a test connection are compared for a hidden relay.",
              attackerMove: "Set up a fake hotspot or plant a certificate, then quietly decrypt your logins.",
              idPrefixes: ["network.tls"]),
        Check(name: "DNS hijacking",
              lookedFor: "Whether website addresses are being secretly redirected to look-alike servers, compared against encrypted DNS, plus whether DNS requests are intercepted on the way.",
              attackerMove: "Answer your website lookups with their own servers, so a typed bank address opens their copy.",
              idPrefixes: ["network.dns"]),
        Check(name: "DNS watch",
              lookedFor: "Whether this network's DNS has changed since AI Threat Scan last saw it: who handles your lookups, whether something new answers in place of public DNS services, and whether protections were switched off.",
              attackerMove: "Quietly change a router's DNS settings so every device on the network is sent to their servers.",
              idPrefixes: ["network.watch.dns"]),
        Check(name: "Watched sites",
              lookedFor: "Whether the sites you chose to watch prove their identity and resolve to their real addresses.",
              attackerMove: "Target the specific bank or email you use with a convincing copy.",
              idPrefixes: ["network.watched"], optional: true, tier: .max),
        Check(name: "DNS deep dive",
              lookedFor: "Who answers your lookups, whether other DNS services are reachable, and whether every answer is honest.",
              attackerMove: "Take over how your phone looks up sites, so every app connects where they choose.",
              idPrefixes: ["network.audit.dns"], optional: true, tier: .ultra),
        Check(name: "Traffic redirection",
              lookedFor: "Whether a proxy, proxy script or unknown VPN is routing your traffic elsewhere.",
              attackerMove: "Trick you into a profile or VPN that sends all your traffic through their machine.",
              idPrefixes: ["network.proxy", "network.vpn"]),
        Check(name: "Content injection",
              lookedFor: "Whether the network is altering web pages or inserting code, using fixed test pages from Apple and Google.",
              attackerMove: "Rewrite pages on an open network to add fake sign-in forms or malicious code.",
              idPrefixes: ["network.http"]),
        Check(name: "Connection type",
              lookedFor: "How you're connected, and whether that connection is easy to spy on.",
              attackerMove: "Wait for you on open Wi-Fi, where your traffic is easiest to watch.",
              idPrefixes: ["network.path"]),
        Check(name: "Jailbreak & spy tools",
              lookedFor: "Signs your iPhone was jailbroken or has hacking or instrumentation tools running.",
              attackerMove: "Tamper with the phone itself and run surveillance tools on it.",
              idPrefixes: ["device.integrity", "device.jailbreak", "device.injection", "device.frida", "device.debugger", "device.simulator", "device.apptamper"]),
        Check(name: "Passcode",
              lookedFor: "Whether your iPhone is locked and its data encrypted.",
              attackerMove: "Grab an unlocked or unprotected phone and read everything on it.",
              idPrefixes: ["device.passcode"]),
        Check(name: "iOS updates",
              lookedFor: "Whether your iOS version is current enough to block known exploits.",
              attackerMove: "Use a known flaw in an old iOS version to break in.",
              idPrefixes: ["device.os"]),
        Check(name: "Spyware hardening",
              lookedFor: "Whether Lockdown Mode, Apple's defense against targeted spyware, is on.",
              attackerMove: "Use a zero-click exploit against a high-value target's phone.",
              idPrefixes: ["device.lockdown"]),
    ]

    static func build(_ report: ScanReport) -> ScanSummary {
        let findings = report.findings

        let checked: [ScanSummary.CheckedItem] = catalog.compactMap { check in
            let matches = findings.filter { f in check.idPrefixes.contains { f.id.hasPrefix($0) } }
            if check.optional && matches.isEmpty { return nil }
            guard let worst = matches.map(\.severity).max() else {
                return .init(name: check.name, lookedFor: check.lookedFor, attackerMove: check.attackerMove, outcome: nil,
                             result: "Not checked in this scan", tier: check.tier)
            }
            let deciding = matches.filter { $0.severity == worst }.map(\.title)
            return .init(name: check.name, lookedFor: check.lookedFor, attackerMove: check.attackerMove, outcome: worst,
                         result: deciding.joined(separator: "; "), tier: check.tier)
        }
        // On Ultra and Max the HTTPS test covers every banking site, not 6 at random: say so.
        var shown = checked
        if (report.planTier ?? .free) >= .ultra,
           let https = checked.first(where: { $0.name == "HTTPS interception" }), https.outcome != nil {
            shown.append(.init(name: "Full banking sweep",
                               lookedFor: "All \(CertificateHeuristics.highValueHosts.count) banking, email, payment and messaging sites were checked for interception, instead of 6 picked at random.",
                               attackerMove: "Intercept only a few banks or email providers and leave everything else alone, hoping a spot check misses it.",
                               outcome: https.outcome, result: https.result, tier: .ultra))
        }

        let critical = findings.filter { $0.severity == .critical }
        let warnings = findings.filter { $0.severity == .warning }
        let networkCritical = critical.contains { $0.category == .network }
        let deviceCritical = critical.contains { $0.category == .device }
        let ran = shown.filter { $0.outcome != nil }.count

        var innocent: [String] = []
        if findings.contains(where: { ($0.id.hasPrefix("network.tls") && $0.severity >= .warning) || $0.id.hasPrefix("network.proxy") || $0.id == "device.managed" }) {
            innocent.append("Work or school iPhones often inspect traffic on purpose. If your device is managed by an organization, ask its IT team.")
        }
        if findings.contains(where: { VPNContext.isExplainable($0) && $0.severity >= .warning }) {
            innocent.append("VPNs such as ExpressVPN, NordVPN and Mullvad send all DNS through their own servers and block some sites, which looks like DNS interception. To check, turn your VPN off and scan again: if the warning goes away, your VPN caused it.")
        }
        if findings.contains(where: { $0.id.hasPrefix("network.tls.rejected") }) {
            innocent.append("Some Wi-Fi sign-in pages interfere with secure sites until you log in. Sign in, then scan again.")
        }
        if findings.contains(where: { $0.id == HTTPTamperCheckID.value && $0.severity >= .warning }) {
            innocent.append("Hotel, airport and café Wi-Fi often rewrite pages until you complete their sign-in page.")
        }
        if findings.contains(where: { $0.id == "device.debugger" }) {
            innocent.append("A debugger is expected if you're running AI Threat Scan from Xcode.")
        }

        if !critical.isEmpty {
            var actions: [String] = []
            if networkCritical {
                actions += [
                    "Stop entering passwords or opening banking apps on this connection.",
                    "Turn off Wi-Fi and use cellular data, or connect to a VPN you trust.",
                    "Run another scan to confirm you're safe on the new connection.",
                ]
            }
            if deviceCritical {
                actions += [
                    "Back up your photos, then restore your iPhone (Recovery Mode) to remove anything installed on it.",
                    "Change your Apple ID password from another trusted device.",
                ]
            }
            actions += critical.compactMap(\.recommendation)
            let what = critical.map { "• \($0.title): \($0.detail)" }.joined(separator: "\n")
            return ScanSummary(
                tone: .alarm,
                headline: networkCritical ? "This network may be attacking your connection" : "Your iPhone may be compromised",
                explanation: "We ran \(ran) checks and \(critical.count == 1 ? "one found" : "\(critical.count) found") strong evidence of an attack:\n\(what)\n\nThis doesn't always mean someone is targeting you personally, but traffic or data could be exposed until you act.",
                checked: shown,
                actions: dedupe(actions),
                innocentExplanations: innocent,
                tips: [])
        }

        if !warnings.isEmpty {
            let what = warnings.map { "• \($0.title)" }.joined(separator: "\n")
            return ScanSummary(
                tone: .attention,
                headline: "No attack found, but \(warnings.count == 1 ? "one thing needs" : "\(warnings.count) things need") your attention",
                explanation: "We ran \(ran) checks. None showed an active attack, but these make one easier or look unusual:\n\(what)",
                checked: shown,
                actions: dedupe(warnings.compactMap(\.recommendation)),
                innocentExplanations: innocent,
                tips: [])
        }

        var tips = findings.filter { $0.severity == .info }.compactMap(\.recommendation)
        tips.append("Scan again whenever you join a new Wi-Fi network, especially in hotels, airports and cafés.")
        let networkRan = checked.prefix(5).contains { $0.outcome != nil }
        let deviceRan = checked.suffix(3).contains { $0.outcome != nil }
        let scope = networkRan && deviceRan ? "your connection is private and your iPhone shows no signs of tampering"
            : networkRan ? "your connection is private" : "your iPhone shows no signs of tampering"
        return ScanSummary(
            tone: .reassuring,
            headline: "You're safe",
            explanation: "We ran \(ran) checks and none found signs of an attack: \(scope). No one appears to be intercepting, redirecting or altering your traffic.",
            checked: shown,
            actions: [],
            innocentExplanations: [],
            tips: dedupe(tips))
    }

    private static func dedupe(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }
}

/// Finding id of the content-injection check (kept in Core so the summary doesn't depend on the iOS check).
enum HTTPTamperCheckID {
    static let value = "network.http"
}
