import Foundation

/// A reply to one raw DNS question sent straight to a specific public resolver.
struct ResolverReply: Codable, Hashable, Sendable {
    var answered: Bool
    var rcode: Int?
    var texts: [String]
    var milliseconds: Int?

    static let none = ResolverReply(answered: false, rcode: nil, texts: [], milliseconds: nil)
}

/// One sensitive site reached through the phone's own DNS, and whether it proved its identity.
struct SiteCheck: Codable, Hashable, Sendable {
    var host: String
    /// true: valid certificate; false: certificate rejected; nil: couldn't connect.
    var verified: Bool?
}

/// Everything the DNS deep dive measured. Collected by `DNSDeepDiveRunner`; judged here.
struct DNSDeepDiveObservation: Codable, Hashable, Sendable {
    /// DNS servers the phone is configured to use (from the system resolver configuration).
    var configuredServers: [String] = []
    /// The address that actually performs lookups on the phone's behalf, as seen by Akamai.
    var resolverEgressIP: String?
    /// Who owns that address, from the regional internet registry (RDAP).
    var resolverEgressOwner: String?
    /// `id.server` (CHAOS TXT) sent directly to 1.1.1.1.
    var cloudflare: ResolverReply = .none
    /// `o-o.myaddr.l.google.com` TXT sent directly to 8.8.8.8.
    var google: ResolverReply = .none
    /// `version.bind` (CHAOS TXT): identifies an intercepting resolver's software.
    var softwareBanner: String?
    var dohWorks: Bool?
    var dotReachable: Bool?
    /// Fixed-address names resolve to their fixed addresses.
    var canariesCorrect: Bool?
    /// A made-up name got an answer.
    var inventsAnswers: Bool?
    var validatesDNSSEC: Bool?
    var sites: [SiteCheck] = []
    var lookupMilliseconds: Int?
    var vpnActive = false
}

struct DNSDeepDiveReport: Hashable {
    enum Verdict: String, Hashable { case honest, handledLocally, meddling, tampering, offline }
    enum Status: Hashable { case good, neutral, bad, unknown }

    struct Row: Hashable, Identifiable {
        var id: String { label }
        let label: String
        let value: String
        let status: Status
    }

    struct Section: Hashable, Identifiable {
        var id: String { title }
        let title: String
        let symbol: String
        let rows: [Row]
    }

    let verdict: Verdict
    let headline: String
    let explanation: String
    let sections: [Section]
    let actions: [String]

    /// Compact plain text for the AI investigator.
    var aiSummary: String {
        var lines = ["DNS deep dive verdict: \(verdict.rawValue). \(headline). \(explanation)"]
        for s in sections {
            lines.append("\(s.title):")
            lines += s.rows.map { "- \($0.label): \($0.value) [\($0.status)]" }
        }
        return lines.joined(separator: "\n")
    }
}

enum DNSDeepDiveEvaluator {
    // MARK: Reference data

    /// Well-known public DNS services, by address prefix.
    static let knownProviders: [(prefix: String, name: String)] = [
        ("1.1.1.", "Cloudflare"), ("1.0.0.", "Cloudflare"), ("2606:4700:4700:", "Cloudflare"),
        ("8.8.8.8", "Google Public DNS"), ("8.8.4.4", "Google Public DNS"), ("2001:4860:4860:", "Google Public DNS"),
        ("9.9.9.", "Quad9"), ("149.112.112.", "Quad9"), ("2620:fe::", "Quad9"),
        ("208.67.222.", "Cisco OpenDNS"), ("208.67.220.", "Cisco OpenDNS"), ("2620:119:", "Cisco OpenDNS"),
        ("94.140.14.", "AdGuard DNS"), ("94.140.15.", "AdGuard DNS"), ("2a10:50c0:", "AdGuard DNS"),
        ("45.90.28.", "NextDNS"), ("45.90.30.", "NextDNS"), ("2a07:a8c0:", "NextDNS"), ("2a07:a8c1:", "NextDNS"),
        ("185.228.168.", "CleanBrowsing"), ("185.228.169.", "CleanBrowsing"),
        ("76.76.2.", "Control D"), ("76.76.10.", "Control D"),
        ("8.26.56.26", "Comodo Secure DNS"), ("8.20.247.20", "Comodo Secure DNS"),
    ]

    /// Address ranges Google Public DNS performs lookups from (its published egress ranges,
    /// abbreviated). Its `o-o.myaddr` TXT answer reports one of these when Google really answered.
    static let googleEgressPrefixes = ["172.217.", "172.253.", "173.194.", "74.125.", "108.177.", "142.250.",
                                       "2404:6800:", "2607:f8b0:", "2800:3f0:", "2a00:1450:", "2c0f:fb50:"]

    static func providerName(for ip: String) -> String? {
        let lower = ip.lowercased()
        return knownProviders.first { lower.hasPrefix($0.prefix) }?.name
    }

    /// Plain-language description of a configured DNS server.
    static func describeServer(_ ip: String, vpnActive: Bool) -> String {
        if let name = providerName(for: ip) { return "\(name) (\(ip))" }
        switch IPClassifier.classify(ip) {
        case .privateNetwork, .carrierGradeNAT, .linkLocal:
            return vpnActive ? "your VPN's DNS server (\(ip))" : "your Wi-Fi router or a device on your network (\(ip))"
        case .loopback:
            return "a DNS service running on this iPhone (\(ip)), such as a filtering app"
        default:
            return "a server run by your internet provider or network (\(ip))"
        }
    }

    /// What kind of server a `version.bind` banner points to.
    static func describeSoftware(_ banner: String) -> String {
        let b = banner.lowercased()
        if b.contains("dnsmasq") { return "dnsmasq, built into most home routers (and Pi-hole)" }
        if b.contains("unbound") { return "Unbound, used by Pi-hole, some routers and internet providers" }
        if b.contains("powerdns") || b.contains("pdns") { return "PowerDNS, common at internet providers" }
        if b.contains("microsoft") || b.contains("windows") { return "Windows DNS, typical of a company network" }
        if b.contains("knot") { return "Knot Resolver, used by some internet providers" }
        if b.contains("bind") || b.range(of: #"^9\.\d+"#, options: .regularExpression) != nil {
            return "BIND, common at internet providers and companies"
        }
        return banner
    }

    static func isGenuineCloudflare(_ r: ResolverReply) -> Bool {
        r.texts.contains(where: DNSIntegrityEvaluator.isGenuineCloudflareID)
    }

    static func isGenuineGoogle(_ r: ResolverReply) -> Bool {
        r.texts.contains { text in
            let ip = text.split(separator: " ").first.map(String.init)?.lowercased() ?? ""
            return googleEgressPrefixes.contains { ip.hasPrefix($0) }
        }
    }

    // MARK: Interpreting raw measurements

    /// Whether the fixed-address canaries resolved to their fixed addresses. nil if none resolved.
    static func canariesCorrect(_ answers: [String: [String]]) -> Bool? {
        var checked = false
        for (host, list) in answers {
            guard let expected = DNSIntegrityEvaluator.canaries[host], !list.isEmpty else { continue }
            checked = true
            if list.contains(where: { !expected.contains(DNSIntegrityEvaluator.normalize($0))
                && !DNSIntegrityEvaluator.isDNS64Synthesis($0, of: expected) }) { return false }
        }
        return checked ? true : nil
    }

    /// A validating resolver refuses `dnssec-failed.org` (deliberately broken signatures) while
    /// still resolving a correctly signed control domain. nil when the control didn't resolve.
    static func dnssecValidation(brokenAnswers: [String], controlAnswers: [String]) -> Bool? {
        guard !controlAnswers.isEmpty else { return nil }
        return brokenAnswers.isEmpty
    }

    /// The organisation that holds an IP address, from an RDAP IP-network response: the
    /// registrant's name if published, else the network name.
    static func rdapOwner(_ json: [String: Any]) -> String? {
        let entities = json["entities"] as? [[String: Any]] ?? []
        if let entity = entities.first(where: { ($0["roles"] as? [String])?.contains("registrant") == true }),
           let vcard = entity["vcardArray"] as? [Any], vcard.count > 1, let fields = vcard[1] as? [[Any]],
           let fn = fields.first(where: { ($0.first as? String) == "fn" }), fn.count > 3,
           let name = fn[3] as? String, !name.isEmpty {
            return name
        }
        if let name = json["name"] as? String, !name.isEmpty { return name }
        return nil
    }

    /// Converts a raw UDP probe result into a timed reply.
    static func reply(_ observation: DNSTransitObservation, milliseconds: Int) -> ResolverReply {
        switch observation {
        case .answered(let rcode, let texts): return ResolverReply(answered: true, rcode: rcode, texts: texts, milliseconds: milliseconds)
        case .noResponse: return .none
        }
    }

    /// Large DNS operators an iPhone feature, DNS app or router upstream setting can hand lookups to.
    static let bigDNSOperators: [(match: String, name: String)] = [
        ("cloudflare", "Cloudflare"), ("google", "Google"), ("akamai", "Akamai"), ("apple", "Apple"),
        ("quad9", "Quad9"), ("nextdns", "NextDNS"), ("adguard", "AdGuard"), ("cisco", "Cisco OpenDNS"),
        ("opendns", "Cisco OpenDNS"), ("fastly", "Fastly"), ("control d", "Control D"), ("cleanbrowsing", "CleanBrowsing"),
    ]

    /// When the phone is set to use a local or provider server but lookups come out at a big
    /// DNS operator, explains the usual causes (iCloud Private Relay, a DNS profile or app, or
    /// the router's own upstream setting). nil when there's nothing to explain.
    static func forwardingNote(_ o: DNSDeepDiveObservation) -> String? {
        guard !o.vpnActive, let owner = o.resolverEgressOwner, !o.configuredServers.isEmpty,
              !o.configuredServers.contains(where: { providerName(for: $0) != nil }) else { return nil }
        let lower = owner.lowercased()
        guard let match = bigDNSOperators.first(where: { lower.contains($0.match) })?.name else { return nil }
        return "Your iPhone is set to ask \(describeServer(o.configuredServers[0], vpnActive: false)), but the lookups come out at \(owner). That's normal and usually means one of: your router is set to forward DNS to \(match); iCloud Private Relay is on (Settings > your name > iCloud > Private Relay); or a DNS profile or app such as 1.1.1.1, NextDNS or AdGuard is installed (Settings > General > VPN & Device Management)."
    }

    // MARK: Evaluation

    static func evaluate(_ o: DNSDeepDiveObservation) -> DNSDeepDiveReport {
        let cfGenuine = isGenuineCloudflare(o.cloudflare)
        let googleGenuine = isGenuineGoogle(o.google)
        let cfIntercepted = o.cloudflare.answered && !cfGenuine
        let googleIntercepted = o.google.answered && !googleGenuine
        let intercepted = cfIntercepted || googleIntercepted
        let failedSites = o.sites.filter { $0.verified == false }.map(\.host)
        let verifiedSites = o.sites.filter { $0.verified == true }.count
        let reachedSites = o.sites.filter { $0.verified != nil }.count
        let offline = o.configuredServers.isEmpty && o.resolverEgressIP == nil && !o.cloudflare.answered
            && !o.google.answered && o.dohWorks != true && reachedSites == 0

        // Section 1: who answers.
        var who: [DNSDeepDiveReport.Row] = []
        who.append(.init(label: "Your iPhone asks",
                         value: o.configuredServers.isEmpty
                            ? (o.vpnActive ? "Your VPN's DNS server (iOS doesn't show its address)" : "iOS didn't share the address")
                            : o.configuredServers.prefix(3).map { describeServer($0, vpnActive: o.vpnActive) }.joined(separator: "; "),
                         status: o.configuredServers.isEmpty && !o.vpnActive ? .unknown : .neutral))
        if let egress = o.resolverEgressIP {
            let owner = o.resolverEgressOwner.map { "\($0) (\(egress))" } ?? egress
            who.append(.init(label: "Lookups are done by", value: owner, status: .neutral))
        }
        if let banner = o.softwareBanner, !banner.isEmpty {
            who.append(.init(label: "Software answering", value: describeSoftware(banner), status: .neutral))
        }
        if let note = forwardingNote(o) {
            who.append(.init(label: "Why the difference", value: note, status: .neutral))
        }
        if o.vpnActive {
            who.append(.init(label: "VPN", value: "On. Your VPN normally handles DNS itself.", status: .neutral))
        }

        // Section 2: reaching other DNS services.
        func reachRow(_ name: String, _ ip: String, _ r: ResolverReply, genuine: Bool, detail: String?) -> DNSDeepDiveReport.Row {
            let ms = r.milliseconds.map { ", \($0) ms" } ?? ""
            if genuine { return .init(label: "\(name) (\(ip))", value: "Reached directly\(detail.map { " (\($0))" } ?? "")\(ms)", status: .good) }
            if r.answered {
                let reply = r.texts.first.map { "\"\($0)\"" } ?? (r.rcode == 5 ? "it refused the request" : "error code \(r.rcode ?? -1)")
                return .init(label: "\(name) (\(ip))", value: "Answered by a different server instead (\(reply))", status: .neutral)
            }
            return .init(label: "\(name) (\(ip))", value: "Blocked: no reply", status: .neutral)
        }
        var reach: [DNSDeepDiveReport.Row] = [
            reachRow("Cloudflare", "1.1.1.1", o.cloudflare, genuine: cfGenuine,
                     detail: o.cloudflare.texts.first(where: DNSIntegrityEvaluator.isGenuineCloudflareID).map { "data center \($0)" }),
            reachRow("Google", "8.8.8.8", o.google, genuine: googleGenuine, detail: nil),
        ]
        if let doh = o.dohWorks {
            reach.append(.init(label: "Encrypted DNS (HTTPS)", value: doh ? "Works" : "Blocked on this network", status: doh ? .good : .neutral))
        }
        if let dot = o.dotReachable {
            reach.append(.init(label: "Encrypted DNS (TLS, port 853)", value: dot ? "Reachable" : "Blocked on this network", status: dot ? .good : .neutral))
        }

        // Section 3: honesty.
        var honesty: [DNSDeepDiveReport.Row] = []
        if let c = o.canariesCorrect {
            honesty.append(.init(label: "Fixed addresses", value: c ? "Correct" : "Wrong: names with fixed addresses were redirected", status: c ? .good : .bad))
        }
        if let nx = o.inventsAnswers {
            honesty.append(.init(label: "Made-up names", value: nx ? "Answered anyway (made-up sites get a fake address)" : "Correctly reported as nonexistent", status: nx ? .bad : .good))
        }
        if reachedSites > 0 {
            let value = failedSites.isEmpty
                ? "\(verifiedSites) of \(reachedSites) banking, email and big-tech sites proved they're real"
                : "Fake certificate for \(failedSites.joined(separator: ", ")): your DNS sent you to an impostor"
            honesty.append(.init(label: "Sites your DNS points to", value: value, status: failedSites.isEmpty ? .good : .bad))
        }
        if let v = o.validatesDNSSEC {
            honesty.append(.init(label: "Signature checking (DNSSEC)", value: v ? "On: forged answers for signed sites are rejected" : "Off: answers aren't checked against site signatures", status: v ? .good : .neutral))
        }
        if let ms = o.lookupMilliseconds {
            honesty.append(.init(label: "Lookup speed", value: "\(ms) ms", status: ms > 400 ? .neutral : .good))
        }

        let sections = [
            DNSDeepDiveReport.Section(title: "Who answers your lookups", symbol: "person.wave.2", rows: who),
            DNSDeepDiveReport.Section(title: "Reaching other DNS services", symbol: "point.3.connected.trianglepath.dotted", rows: reach),
            DNSDeepDiveReport.Section(title: "Are the answers honest?", symbol: "checkmark.shield", rows: honesty),
        ]

        // Verdict.
        let lying = o.canariesCorrect == false || !failedSites.isEmpty
        let whoHandles: String = {
            if o.vpnActive { return "your VPN" }
            if let banner = o.softwareBanner, banner.lowercased().contains("dnsmasq") { return "your Wi-Fi router" }
            if let owner = o.resolverEgressOwner { return owner }
            if let server = o.configuredServers.first, IPClassifier.classify(server) == .privateNetwork { return "your Wi-Fi router" }
            return "your network or internet provider"
        }()

        var actions: [String] = []
        let verdict: DNSDeepDiveReport.Verdict
        let headline: String
        let explanation: String
        if offline {
            verdict = .offline
            headline = "Couldn't run the deep dive"
            explanation = "Nothing could be reached. Check that you're online and try again."
        } else if lying {
            verdict = .tampering
            headline = "Your DNS is giving false answers"
            explanation = "Lookups on this network are being redirected to the wrong places. That's how attackers send people to convincing fake sites while the address looks right."
            actions = [
                "Stop entering passwords or opening banking apps on this connection.",
                "Turn off Wi-Fi and use cellular data, then run the deep dive again.",
                "If this is your home Wi-Fi, restart the router, change its admin password and update its software.",
            ]
        } else if o.inventsAnswers == true {
            verdict = .meddling
            headline = "Your DNS invents answers for sites that don't exist"
            explanation = "Real sites resolve correctly, but mistyped or made-up names are sent to a server chosen by \(whoHandles). Usually that's an ad or search page; it also means a typo can take you somewhere you didn't intend."
            actions = ["Check your router or provider settings for \"DNS assist\", \"search assist\" or similar and turn it off, or use a VPN or a DNS service you trust."]
        } else if intercepted {
            verdict = .handledLocally
            headline = "\(whoHandles.prefix(1).uppercased() + whoHandles.dropFirst()) handles your DNS, honestly"
            explanation = "When apps try to use other DNS services such as Cloudflare or Google, \(whoHandles) answers instead. Many routers, providers and VPNs do this on purpose (filtering, parental controls, preventing leaks). Every answer we checked was correct."
            if o.vpnActive {
                actions.append("Nothing to do: this is your VPN keeping DNS inside the tunnel.")
            } else {
                actions.append("Nothing urgent. To use a DNS service of your choice, look for DNS settings in your router's app, or ask your provider.")
            }
        } else {
            verdict = .honest
            headline = "Your DNS is honest"
            explanation = "Lookups are answered truthfully and nothing is redirecting your DNS."
        }
        if verdict != .tampering && verdict != .offline {
            if o.dohWorks == false {
                actions.append("This network blocks encrypted DNS. For banking, cellular data is the safer choice here.")
            }
            if o.validatesDNSSEC == false {
                actions.append("Optional: a DNS service that checks signatures (DNSSEC), such as Cloudflare 1.1.1.1 or Quad9, adds protection against forged answers. Set it up with the provider's app or DNS profile.")
            }
        }
        return DNSDeepDiveReport(verdict: verdict, headline: headline, explanation: explanation, sections: sections, actions: actions)
    }
}
