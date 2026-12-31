import Foundation

/// How hard the investigator hunts. Each plan tier hunts deeper than the one below it.
enum HuntDepth: Int, Comparable, CaseIterable, Sendable {
    /// Free (Apple Intelligence, on-device): the most likely attack paths, one check each.
    case focused = 0
    /// Ultra: a wide set of attack paths, plus the attacker's next moves.
    case deep = 1
    /// Max: every plausible path through the full attack chain, chained attacks and evasion.
    case exhaustive = 2

    static func < (a: HuntDepth, b: HuntDepth) -> Bool { a.rawValue < b.rawValue }

    var name: String {
        switch self {
        case .focused: return "Focused hunt"
        case .deep: return "Deep hunt"
        case .exhaustive: return "Exhaustive hunt"
        }
    }

    /// Minimum number of attack paths the investigator must consider and hunt.
    var minimumPaths: Int {
        switch self {
        case .focused: return 3
        case .deep: return 6
        case .exhaustive: return AttackPlaybook.techniques.count
        }
    }

    /// Tool calls the investigator may make in one investigation.
    var toolBudget: Int {
        switch self {
        case .focused: return 12
        case .deep: return 24
        case .exhaustive: return 48
        }
    }

    /// How many playbook entries the attacker_playbook tool returns.
    var playbookSize: Int {
        switch self {
        case .focused: return 4
        case .deep: return 8
        case .exhaustive: return AttackPlaybook.techniques.count
        }
    }
}

/// One way a criminal goes after an iPhone owner, described from the attacker's side so the
/// investigator can reason "if I were them, what would I do, and what would that leave behind?"
/// Descriptions stay at the level a defender needs: goals, moves and traces, not instructions.
struct AttackTechnique: Hashable, Identifiable, Sendable {
    enum Surface: String, CaseIterable, Sendable { case message, network, device, account }

    let id: String
    let name: String
    let surface: Surface
    /// What the attacker wants.
    let goal: String
    /// The attacker's moves, in order.
    let moves: [String]
    /// What those moves leave behind that AI Threat Scan can observe.
    let traces: [String]
    /// How to hunt for those traces with the investigator's tools.
    let hunt: [String]
    /// What the attacker does next if the first stage works.
    let nextMoves: [String]
    /// How the attacker would try to slip past the obvious checks.
    let evasion: [String]
    /// Lower-cased clue words and finding-ID prefixes that make this technique relevant.
    let clues: [String]
}

enum AttackPlaybook {
    static let techniques: [AttackTechnique] = [
        AttackTechnique(
            id: "smishing-credential", name: "Phishing link to steal a login", surface: .message,
            goal: "Get the victim's password and one-time code for a bank, Apple ID, email or delivery account.",
            moves: ["Write an urgent, personalized message (AI makes it fluent)", "Register a look-alike domain days before", "Host a cloned login page with a free certificate", "Relay the stolen code to the real site in real time"],
            traces: ["Domain registered very recently", "Look-alike or punycode host, brand name in a subdomain", "Link shortener or raw IP hiding the destination", "Urgency plus a request to log in or 'verify'"],
            hunt: ["inspect_link on every link (domain age, look-alike, certificate issuer)", "analyze_text for urgency and impersonation", "Web search the domain and wording for scam reports"],
            nextMoves: ["Ask for the SMS code 'to confirm it's you'", "Reset the Apple ID or email to lock the victim out", "Reuse the password on other sites"],
            evasion: ["Link goes through a trusted redirect (Google, LinkedIn) first", "Page only shows the phish on mobile or once per visitor", "Domain aged for weeks to dodge 'new domain' checks"],
            clues: ["login", "verify", "account", "password", "suspended", "locked", "bank", "http", "link", "click", "code"]),
        AttackTechnique(
            id: "voice-clone-emergency", name: "Cloned voice or 'family emergency'", surface: .message,
            goal: "Panic a relative into sending money or gift cards before they can check.",
            moves: ["Clone a voice from social media clips", "Message or call from a 'new number'", "Invent an emergency: accident, arrest, lost phone", "Demand secrecy and an untraceable payment"],
            traces: ["New or unknown number claiming to be family", "Secrecy ('don't tell dad')", "Gift cards, crypto, wire or payment apps", "Pressure to act within minutes"],
            hunt: ["analyze_text for voice-clone and secrecy patterns", "Web search the number and script", "Check whether payment details or handles appear elsewhere"],
            nextMoves: ["Ask for more money for 'bail' or 'fees'", "Hand off to a fake lawyer or officer"],
            evasion: ["Uses real names and details scraped from social media", "Switches to a voice call so text tools see little"],
            clues: ["mom", "dad", "grandma", "new number", "accident", "arrested", "bail", "gift card", "don't tell", "urgent", "crypto", "wire"]),
        AttackTechnique(
            id: "impersonation-support", name: "Fake support or authority", surface: .message,
            goal: "Pose as a bank, Apple, the IRS, police or a delivery firm to extract payment or remote access.",
            moves: ["Spoof a trusted brand's name or number", "Claim fraud, a debt or a parcel problem", "Push the victim to call a number or install an app", "Take payment or control of the device"],
            traces: ["Brand name with a sender domain or number it doesn't own", "Request to call back a number in the message", "Request to install a remote-access or 'security' app", "Unusual payment method for an official body"],
            hunt: ["inspect_link on sender and link domains", "Web search the phone number and whether the organization really contacts people this way"],
            nextMoves: ["Remote-access session to the victim's bank", "'Safe account' transfer"],
            evasion: ["Caller ID spoofed to the real company number", "Real company logos and case numbers"],
            clues: ["apple", "irs", "police", "usps", "fedex", "ups", "amazon", "support", "refund", "fraud", "call us", "anydesk", "teamviewer", "invoice"]),
        AttackTechnique(
            id: "deepfake-meeting", name: "Deepfake meeting or executive request", surface: .message,
            goal: "Get an employee to pay an invoice or share data on a fake video call with 'the boss'.",
            moves: ["Send a meeting link on a look-alike domain", "Appear as a known person with deepfaked video or voice", "Request an urgent, confidential transfer"],
            traces: ["Meeting link on an unfamiliar or new domain", "Confidential payment request outside normal process", "Sender domain one letter off"],
            hunt: ["inspect_link on the meeting link and sender domain", "analyze_text", "Web search the domain"],
            nextMoves: ["Follow-up requests for more transfers", "Credential capture via the meeting 'plugin'"],
            evasion: ["Real calendar invite from a compromised account"],
            clues: ["zoom", "teams", "meet", "ceo", "invoice", "transfer", "confidential", "wire"]),
        AttackTechnique(
            id: "evil-twin-mitm", name: "Fake Wi-Fi hotspot (evil twin)", surface: .network,
            goal: "Sit between the victim and the internet to watch, redirect or alter traffic.",
            moves: ["Broadcast a network named like the café, hotel or airport", "Force a sign-in page to harvest details", "Redirect sites through their own DNS", "Intercept HTTPS where the victim accepts a warning or profile"],
            traces: ["Pages rewritten or a sign-in page injected", "DNS answers differ from encrypted DNS", "Unexpected certificate issuer", "Open (unencrypted) Wi-Fi"],
            hunt: ["run_security_scan network", "get_scan_history to see if this started with this network", "Re-run the scan if results are mixed"],
            nextMoves: ["Prompt to install a 'network profile' to keep decrypting", "Phishing pages served for real domains"],
            evasion: ["Only tamper with some domains, leaving the common test sites clean", "Act only after the first few minutes"],
            clues: ["network.http", "network.dns", "network.path", "wi-fi", "wifi", "hotspot", "hotel", "airport", "captive"]),
        AttackTechnique(
            id: "tls-interception", name: "HTTPS decryption with a planted certificate", surface: .network,
            goal: "Read passwords and messages inside 'secure' connections.",
            moves: ["Get a root certificate trusted on the phone (profile or MDM)", "Proxy traffic through an interception tool", "Re-sign every site with that certificate"],
            traces: ["Certificate chain issued by an interception tool or unknown CA", "Certificate rejected by iOS", "Configuration profile or root certificate installed"],
            hunt: ["run_security_scan network (certificate issuers)", "inspect_link on the domains in question to see their certificate issuer", "Ask whether the user installed a profile; check history for when it began"],
            nextMoves: ["Harvest session cookies to bypass passwords", "Inject content into banking pages"],
            evasion: ["Intercept only banking or email domains", "Use a believable CA name"],
            clues: ["network.tls", "certificate", "profile", "trust", "ssl", "https"]),
        AttackTechnique(
            id: "dns-hijack", name: "DNS hijacking to look-alike servers", surface: .network,
            goal: "Send the victim to attacker-controlled servers when they type a real address.",
            moves: ["Take over the router or pose as it", "Answer DNS lookups with their own servers", "Serve cloned sites"],
            traces: ["Known sites resolve to wrong or private addresses", "Made-up domains get answers", "Mismatch with encrypted DNS"],
            hunt: ["run_security_scan network", "inspect_link to compare a domain's DNS with encrypted DNS"],
            nextMoves: ["Phishing pages for banks and email on the real address", "Fake app or 'update' downloads"],
            evasion: ["Hijack only a few target domains"],
            clues: ["network.dns", "dns", "redirect", "router"]),
        AttackTechnique(
            id: "proxy-vpn-redirect", name: "Rogue proxy, VPN or configuration profile", surface: .device,
            goal: "Route all of the phone's traffic through attacker infrastructure, persistently.",
            moves: ["Trick the user into installing a profile, VPN or 'security' app", "Set a global proxy or proxy script", "Keep it across networks"],
            traces: ["Global proxy or PAC script configured", "VPN active that the user doesn't recognize", "Interception persisting across different networks"],
            hunt: ["run_security_scan all", "get_scan_history: does the problem follow the phone across networks?"],
            nextMoves: ["Install a root certificate to decrypt", "Track browsing and location"],
            evasion: ["Name the profile after a carrier, school or employer"],
            clues: ["network.proxy", "network.vpn", "proxy", "vpn", "profile", "mdm", "install"]),
        AttackTechnique(
            id: "device-compromise", name: "Spyware or a tampered iPhone", surface: .device,
            goal: "Run surveillance tools on the phone itself.",
            moves: ["Jailbreak the device or exploit it", "Inject hooking or instrumentation tools", "Hide and persist"],
            traces: ["Jailbreak files or sandbox escape", "Injected libraries, Frida server, debugger attached", "Outdated iOS with known exploits"],
            hunt: ["run_security_scan device", "get_scan_history for when signs first appeared"],
            nextMoves: ["Read messages, mic and location", "Steal authentication tokens"],
            evasion: ["Hide jailbreak traces from simple file checks", "Persist only in memory until reboot"],
            clues: ["device.", "jailbreak", "spyware", "frida", "pegasus", "hacked", "tracking"]),
        AttackTechnique(
            id: "sim-swap-takeover", name: "SIM swap and account takeover", surface: .account,
            goal: "Take over the victim's number to receive their security codes.",
            moves: ["Gather personal details from phishing or leaks", "Convince the carrier to move the number", "Reset email, bank and Apple ID with SMS codes"],
            traces: ["Messages asking for carrier PINs, account numbers or codes", "Unexpected 'SIM changed' or no-service events", "Password reset messages the user didn't request"],
            hunt: ["analyze_text for code and PIN requests", "Web search the sender and the carrier's real contact methods"],
            nextMoves: ["Drain bank and crypto accounts", "Lock the victim out of email"],
            evasion: ["Act at night or on weekends"],
            clues: ["sim", "carrier", "pin", "verification code", "reset", "no service", "port"]),
        AttackTechnique(
            id: "remote-access", name: "Remote-access or screen-sharing scam", surface: .account,
            goal: "Watch or control the victim's screen while they log in to their bank.",
            moves: ["Create a pretext (refund, virus, fraud alert)", "Get the victim to install a screen-sharing app", "Guide them through 'refund' steps while watching"],
            traces: ["Request to install AnyDesk, TeamViewer, a 'support' app or share the screen", "Refund-gone-wrong story", "Request to open a banking app during the call"],
            hunt: ["analyze_text for remote-access requests", "Web search the app name and phone number"],
            nextMoves: ["Transfer money while the screen is 'blanked'", "Ask the victim to buy gift cards to 'fix' an overpayment"],
            evasion: ["Use legitimate apps so nothing looks like malware"],
            clues: ["anydesk", "teamviewer", "screen", "share", "remote", "refund", "virus"]),
    ]

    /// Techniques ranked by how well they fit the clues, trimmed to the hunt depth.
    /// Every surface that has a matching clue stays represented, so a narrow first impression
    /// doesn't hide a whole class of attack.
    static func relevant(focus: AttackTechnique.Surface?, clues: String, depth: HuntDepth) -> [AttackTechnique] {
        let haystack = clues.lowercased()
        let words = Set(haystack.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        // Short clues ("ups", "sim", "pin") must match whole words, or "groups" would mean UPS.
        func matches(_ clue: String) -> Bool {
            guard clue.count <= 4, clue.allSatisfy(\.isLetter) else { return haystack.contains(clue) }
            return words.contains(clue) || words.contains(clue + "s")
        }
        func score(_ t: AttackTechnique) -> Int {
            var s = t.clues.reduce(0) { $0 + (matches($1) ? 2 : 0) }
            if let focus, t.surface == focus { s += 3 }
            return s
        }
        let ranked = techniques.enumerated()
            .sorted { (a, b) in
                let (sa, sb) = (score(a.element), score(b.element))
                return sa != sb ? sa > sb : a.offset < b.offset
            }
            .map(\.element)
        guard depth != .exhaustive else { return ranked }
        var picked = Array(ranked.prefix(depth.playbookSize))
        // Keep at least one technique from each surface with a clue match.
        for surface in AttackTechnique.Surface.allCases where !picked.contains(where: { $0.surface == surface }) {
            guard let best = ranked.first(where: { $0.surface == surface && score($0) > 0 }) else { continue }
            // Make room by dropping the lowest-ranked pick whose surface is covered twice.
            if let drop = picked.lastIndex(where: { p in picked.filter { $0.surface == p.surface }.count > 1 }) {
                picked.remove(at: drop)
            }
            picked.append(best)
        }
        return picked
    }

    /// The text the attacker_playbook tool returns. Deeper hunts get more of each entry.
    static func briefing(focus: AttackTechnique.Surface?, clues: String, depth: HuntDepth) -> String {
        let entries = relevant(focus: focus, clues: clues, depth: depth).map { t -> String in
            var lines = ["## \(t.name) [\(t.surface.rawValue)]", "Attacker's goal: \(t.goal)"]
            lines.append("Attacker's moves: " + t.moves.joined(separator: " → "))
            lines.append("Traces it leaves: " + t.traces.joined(separator: "; "))
            lines.append("How to hunt: " + t.hunt.joined(separator: "; "))
            if depth >= .deep { lines.append("If it works, they next: " + t.nextMoves.joined(separator: "; ")) }
            if depth >= .exhaustive { lines.append("How they'd evade your checks: " + t.evasion.joined(separator: "; ")) }
            return lines.joined(separator: "\n")
        }
        return """
        Attacker playbook (\(depth.name), \(entries.count) attack paths). For each path, decide whether this case fits it, then hunt for its traces.
        \(entries.joined(separator: "\n\n"))
        """
    }
}
