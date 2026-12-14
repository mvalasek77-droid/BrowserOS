import Foundation

/// What the device's resolver returned for a host, plus (optionally) what an
/// encrypted DNS-over-HTTPS resolver returned for the same host.
struct DNSObservation: Hashable {
    var host: String
    var systemAnswers: [String]
    /// nil when the DoH lookup itself failed.
    var dohAnswers: [String]?
}

/// Pure decision logic for DNS hijacking checks. The network I/O lives in `DNSIntegrityCheck`.
enum DNSIntegrityEvaluator {
    static let checkID = "network.dns"

    /// Hosts whose addresses are fixed anycast IPs. If the local resolver answers anything
    /// else for these, DNS is being rewritten.
    static let canaries: [String: Set<String>] = [
        "one.one.one.one": ["1.1.1.1", "1.0.0.1", "2606:4700:4700::1111", "2606:4700:4700::1001"],
        "dns.google": ["8.8.8.8", "8.8.4.4", "2001:4860:4860::8888", "2001:4860:4860::8844"],
    ]

    /// Popular domains whose answers are compared with DoH. CDNs make exact matches
    /// unreliable, so only bogon answers or outright blocking are flagged.
    static let comparisonHosts = ["www.apple.com", "www.google.com", "login.microsoftonline.com", "www.paypal.com"]

    static func evaluate(canaries canaryAnswers: [String: [String]],
                         observations: [DNSObservation],
                         nxProbeHost: String,
                         nxProbeAnswers: [String],
                         transit: [DNSTransitObservation] = []) -> [Finding] {
        var findings: [Finding] = []
        if !transit.isEmpty, let finding = evaluateTransit(transit) { findings.append(finding) }

        // 1. Canaries with fixed addresses.
        for (host, answers) in canaryAnswers.sorted(by: { $0.key < $1.key }) {
            guard let expected = canaries[host], !answers.isEmpty else { continue }
            let unexpected = answers.filter { !expected.contains(normalize($0)) && !isDNS64Synthesis($0, of: expected) }
            if !unexpected.isEmpty {
                findings.append(Finding(
                    id: "\(checkID).canary.\(host)",
                    category: .network,
                    title: "DNS answers are being rewritten",
                    detail: "\(host) always resolves to \(expected.sorted().prefix(2).joined(separator: " / ")), but this network's resolver answered \(unexpected.joined(separator: ", ")).",
                    severity: .critical,
                    recommendation: "Leave this network or turn on a trusted VPN / encrypted DNS. Do not log in to anything until fixed.",
                    aiContext: "Automated attack kits spoof DNS so that convincing AI-generated clone sites load under the real domain name."
                ))
            }
        }

        // 2. Popular domains compared against DoH.
        for obs in observations {
            let bogons = obs.systemAnswers.filter { IPClassifier.isBogon($0) }
            if !bogons.isEmpty {
                findings.append(Finding(
                    id: "\(checkID).bogon.\(obs.host)",
                    category: .network,
                    title: "Public site resolves to a private address",
                    detail: "\(obs.host) resolved to \(bogons.joined(separator: ", ")) (\(IPClassifier.classify(bogons[0]).rawValue)). A public website should never live at that address; traffic is being redirected to a device on this network.",
                    severity: .critical,
                    recommendation: "Disconnect from this Wi-Fi network. If this is your home router, reset it and change its admin password.",
                    aiContext: "A local machine answering for real domains is the setup an attacker needs to serve phishing pages or relay your session."
                ))
            } else if obs.systemAnswers.isEmpty, let doh = obs.dohAnswers, !doh.isEmpty {
                findings.append(Finding(
                    id: "\(checkID).blocked.\(obs.host)",
                    category: .network,
                    title: "A site is blocked by this network's DNS",
                    detail: "\(obs.host) does not resolve on this network, though encrypted DNS finds it. This is usually a content filter, but it can also be used to block security updates.",
                    severity: .warning,
                    recommendation: "If you did not set up a filter (parental controls, ad blocker, workplace policy), treat this network as untrusted."
                ))
            }
        }

        // 3. NXDOMAIN rewriting: a random, unregistered name should not resolve.
        if !nxProbeAnswers.isEmpty {
            findings.append(Finding(
                id: "\(checkID).nxdomain",
                category: .network,
                title: "Resolver invents answers for nonexistent domains",
                detail: "The made-up name \(nxProbeHost) resolved to \(nxProbeAnswers.prefix(3).joined(separator: ", ")). Some ISPs do this for ad pages, but it also means typos can be silently sent to a server someone else controls.",
                severity: .warning,
                recommendation: "Use encrypted DNS (Settings > a DNS profile from a provider you trust) or a VPN.",
                aiContext: "Typo traffic sent to a server under someone else's control is easy for an automated phishing kit to exploit."
            ))
        }

        // Someone else answering DNS is a capability, not proof of misuse. If every answer we
        // could verify was honest (no rewritten canaries, no private addresses, no invented or
        // blocked names), report it as context instead of a warning. HTTPS checks still catch a
        // resolver that lies only about specific sites, because a redirected site can't present
        // a valid certificate.
        let transitID = "\(checkID).transit"
        let otherProblems = findings.contains { $0.id != transitID && $0.severity >= .warning }
        if !otherProblems, let i = findings.firstIndex(where: { $0.id == transitID && $0.severity == .warning }) {
            findings[i] = honestInterception(findings[i])
        }

        if !findings.contains(where: { $0.severity >= .warning }) {
            let transitClean = !transit.isEmpty && !findings.contains(where: { $0.id == "\(checkID).transit" })
            let transitNote = transitClean ? " Direct lookups reach the real resolver without being intercepted." : ""
            findings.append(Finding(
                id: checkID,
                category: .network,
                title: "DNS looks trustworthy",
                detail: "Known fixed addresses resolve correctly, no public site points to a private address, and made-up domains are not answered.\(transitNote)",
                severity: .pass
            ))
        }
        return findings
    }

    /// IPv6-only networks (many cellular carriers) run DNS64: the resolver answers with an
    /// IPv6 address that embeds the real IPv4 address in its low 32 bits (e.g. 64:ff9b::808:808
    /// for 8.8.8.8). That is translation, not spoofing.
    static func isDNS64Synthesis(_ address: String, of expected: Set<String>) -> Bool {
        guard let g = IPClassifier.parseIPv6(address) else { return false }
        let embedded = "\(g[6] >> 8).\(g[6] & 0xff).\(g[7] >> 8).\(g[7] & 0xff)"
        return expected.contains(embedded)
    }

    /// A random label under a real TLD that is practically guaranteed not to be registered.
    static func makeNXProbeHost() -> String {
        let letters = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        let label = String((0..<24).map { _ in letters.randomElement()! })
        return "aishield-\(label).com"
    }

    /// Lower-cases and re-expands IPv6 so "2606:4700:4700:0:0:0:0:1111" equals "2606:4700:4700::1111".
    static func normalize(_ address: String) -> String {
        guard let groups = IPClassifier.parseIPv6(address) else { return address }
        // Find the longest run of zero groups (length >= 2) and compress it, RFC 5952 style.
        var bestStart = -1, bestLen = 0, curStart = -1, curLen = 0
        for (i, g) in groups.enumerated() {
            if g == 0 {
                if curStart < 0 { curStart = i; curLen = 0 }
                curLen += 1
                if curLen > bestLen { bestStart = curStart; bestLen = curLen }
            } else {
                curStart = -1; curLen = 0
            }
        }
        let hex = groups.map { String($0, radix: 16) }
        if bestLen < 2 { return hex.joined(separator: ":") }
        let head = hex[0..<bestStart].joined(separator: ":")
        let tail = hex[(bestStart + bestLen)...].joined(separator: ":")
        return head + "::" + tail
    }

    /// The interception finding when every DNS answer checked out.
    static func honestInterception(_ f: Finding) -> Finding {
        let reply = f.detail.range(of: #"\(\"[^"]*\"\)"#, options: .regularExpression).map { String(f.detail[$0]) } ?? ""
        var g = f
        g.severity = .info
        g.title = "This network answers DNS itself"
        g.detail = "Lookups AI Threat Scan sent to Cloudflare (1.1.1.1) were answered by a different server\(reply.isEmpty ? "" : " \(reply)"). Your Wi-Fi router, internet provider or VPN is handling DNS on its own, which many do on purpose (parental controls, ad blocking, or the provider's own DNS service). Every answer AI Threat Scan checked was correct, so there's no sign it's being misused."
        g.recommendation = "Nothing urgent. On your home Wi-Fi, this is usually a router or provider setting (look for DNS, parental controls or security filtering in the router's app). On public Wi-Fi, prefer cellular data for banking. If you use a VPN, turning it off and scanning again shows whether it's the cause."
        g.aiContext = "A resolver that answers honestly today could lie tomorrow; HTTPS certificate checks are what stop a lying resolver from impersonating real sites."
        return g
    }
}
