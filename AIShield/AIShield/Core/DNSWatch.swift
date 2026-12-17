import Foundation

/// What a network's DNS looked like the last time AI Threat Scan checked it. Stored per network so
/// a later change (a router whose settings were altered, a rogue device starting to answer
/// lookups) can be spotted even when every individual answer still looks plausible.
struct DNSProfile: Codable, Hashable, Sendable {
    enum DirectPath: String, Codable, Sendable { case direct, answeredByOther, blocked }

    var networkKey: String
    var firstSeen: Date
    var lastSeen: Date
    var egressIP: String?
    var egressOwner: String?
    var cloudflare: DirectPath
    var interceptorSoftware: String?
    var inventsAnswers: Bool?
    var validatesDNSSEC: Bool?
    var dohWorks: Bool?

    init(networkKey: String, observation o: DNSDeepDiveObservation, date: Date = Date()) {
        self.networkKey = networkKey
        firstSeen = date
        lastSeen = date
        egressIP = o.resolverEgressIP
        egressOwner = o.resolverEgressOwner
        cloudflare = DNSDeepDiveEvaluator.isGenuineCloudflare(o.cloudflare) ? .direct
            : (o.cloudflare.answered ? .answeredByOther : .blocked)
        interceptorSoftware = o.softwareBanner
        inventsAnswers = o.inventsAnswers
        validatesDNSSEC = o.validatesDNSSEC
        dohWorks = o.dohWorks
    }
}

enum DNSWatch {
    static let findingID = "network.watch.dns"

    /// Identifies "the same network": how the phone connects, which DNS servers it was given,
    /// and whether a VPN is on (a VPN replaces the whole DNS picture).
    static func networkKey(interface: String, servers: [String], vpn: Bool) -> String {
        "\(interface)|\(servers.sorted().joined(separator: ","))|\(vpn ? "vpn" : "direct")"
    }

    /// Whether a profile was recorded with a VPN on. iOS hides a VPN's DNS address, so every VPN
    /// app and location shares one key, and its picture changes whenever the user switches.
    static func isVPN(_ key: String) -> Bool { key.hasSuffix("|vpn") }

    /// The product a DNS server's banner names, without its version: "unbound 1.17.1" and
    /// "unbound 1.19.0" are the same software after an update, "dnsmasq-2.90" is not.
    static func softwareFamily(_ banner: String) -> String {
        let lower = banner.lowercased()
        let name = lower.prefix { $0.isLetter || $0 == " " || $0 == "_" }
            .trimmingCharacters(in: .whitespaces)
        return name.split(separator: " ").first.map(String.init) ?? lower
    }

    /// The first meaningful word of an organisation name, so "ROGERS-CABLE" and "Rogers
    /// Communications Canada Inc." (different address blocks of one provider) count as the same.
    static func ownerToken(_ owner: String) -> String {
        let skip: Set<String> = ["the", "inc", "llc", "ltd"]
        return owner.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            .first { $0.count >= 3 && !skip.contains($0) } ?? owner.lowercased()
    }

    /// Compares today's measurement with the stored profile for this network.
    static func compare(previous: DNSProfile?, current: DNSProfile) -> [Finding] {
        guard let previous else {
            return [Finding(id: findingID, category: .network,
                            title: "Learning this network's DNS",
                            detail: "First DNS check on this network\(current.egressOwner.map { ". Lookups are handled by \($0)" } ?? ""). AI Threat Scan will warn you if that changes.",
                            severity: .info)]
        }

        var worse: [String] = []
        var better: [String] = []
        if let was = previous.egressOwner, let now = current.egressOwner, ownerToken(was) != ownerToken(now) {
            worse.append("Lookups are now handled by \(now) instead of \(was).")
        }
        // A missing reply can be packet loss, so only a real answer from someone else counts.
        if previous.cloudflare == .direct && current.cloudflare == .answeredByOther {
            worse.append("Something on the network has started answering DNS requests meant for other services.")
        } else if previous.cloudflare == .answeredByOther && current.cloudflare == .direct {
            better.append("DNS requests to other services are no longer intercepted.")
        }
        if let was = previous.interceptorSoftware, let now = current.interceptorSoftware,
           softwareFamily(was) != softwareFamily(now) {
            worse.append("The software answering DNS changed from \(was) to \(now).")
        }
        if previous.inventsAnswers == false && current.inventsAnswers == true {
            worse.append("Made-up site names now get answers.")
        }
        if previous.validatesDNSSEC == true && current.validatesDNSSEC == false {
            worse.append("Signature checking (DNSSEC) has been switched off.")
        } else if previous.validatesDNSSEC == false && current.validatesDNSSEC == true {
            better.append("Signature checking (DNSSEC) is now on.")
        }
        if previous.dohWorks == true && current.dohWorks == false {
            worse.append("Encrypted DNS is now blocked.")
        }

        let since = previous.firstSeen.formatted(date: .abbreviated, time: .omitted)
        // With a VPN on, the VPN app decides all of this, and it changes when the user picks
        // another location or app. The network itself can't touch DNS inside the tunnel, so
        // report the change without the warning and learn it.
        if !worse.isEmpty && isVPN(current.networkKey) {
            return [Finding(id: findingID, category: .network,
                            title: "Your VPN's DNS changed",
                            detail: (worse + better).joined(separator: " ") + " That's normal after switching VPN location or app. The network you're on can't see or change lookups inside the VPN.",
                            severity: .info)]
        }
        if !worse.isEmpty {
            return [Finding(id: findingID + ".changed", category: .network,
                            title: "This network's DNS changed",
                            detail: (worse + better).joined(separator: " ") + " (Compared with what AI Threat Scan has seen on this network since \(since).)",
                            severity: .warning,
                            recommendation: "If you changed your router's DNS, switched provider or installed a DNS app, open this warning and tap \"I made this change\". If you or your provider didn't change anything, treat this network with suspicion: avoid logging in on it, and if it's your router, restart it, change its admin password and update its software. Open the DNS deep dive for details.",
                            aiContext: "Changing a router's DNS settings is a common first step in automated phishing campaigns: every device on the network is then quietly sent to look-alike sites.")]
        }
        if !better.isEmpty {
            return [Finding(id: findingID, category: .network,
                            title: "This network's DNS improved",
                            detail: better.joined(separator: " "), severity: .info)]
        }
        return [Finding(id: findingID, category: .network,
                        title: "DNS unchanged on this network",
                        detail: "Same as AI Threat Scan has seen here since \(since)\(current.egressOwner.map { ", handled by \($0)" } ?? "").",
                        severity: .pass)]
    }

    /// The profile to store after a check: keeps when the network was first seen, and keeps
    /// earlier values for anything this check couldn't measure.
    static func merge(previous: DNSProfile?, current: DNSProfile) -> DNSProfile {
        guard let previous else { return current }
        var merged = current
        merged.firstSeen = previous.firstSeen
        merged.egressOwner = current.egressOwner ?? previous.egressOwner
        merged.egressIP = current.egressIP ?? previous.egressIP
        if current.cloudflare == .blocked && previous.cloudflare != .blocked { merged.cloudflare = previous.cloudflare }
        merged.interceptorSoftware = current.interceptorSoftware ?? previous.interceptorSoftware
        merged.inventsAnswers = current.inventsAnswers ?? previous.inventsAnswers
        merged.validatesDNSSEC = current.validatesDNSSEC ?? previous.validatesDNSSEC
        merged.dohWorks = current.dohWorks ?? previous.dohWorks
        return merged
    }

    struct Outcome: Hashable {
        let findings: [Finding]
        /// The profile to keep as this network's normal.
        let stored: DNSProfile
        /// A worse state waiting for the user to confirm it was their own change.
        let pending: DNSProfile?
    }

    /// Compares and decides what to store. A change for the worse is NOT learned as the new
    /// normal: the warning repeats on every scan until the user confirms they made the change
    /// (then `pending` becomes the stored profile), so an attacker can't make it go away by
    /// simply waiting for the next scan.
    static func check(previous: DNSProfile?, current: DNSProfile) -> Outcome {
        let findings = compare(previous: previous, current: current)
        if let previous, findings.contains(where: { $0.severity >= .warning }) {
            var kept = previous
            kept.lastSeen = current.lastSeen
            return Outcome(findings: findings, stored: kept, pending: merge(previous: previous, current: current))
        }
        return Outcome(findings: findings, stored: merge(previous: previous, current: current), pending: nil)
    }

    /// Keeps the most recently seen networks only.
    static func prune(_ profiles: [String: DNSProfile], keep: Int = 30) -> [String: DNSProfile] {
        guard profiles.count > keep else { return profiles }
        let kept = profiles.values.sorted { $0.lastSeen > $1.lastSeen }.prefix(keep)
        return Dictionary(uniqueKeysWithValues: kept.map { ($0.networkKey, $0) })
    }
}
