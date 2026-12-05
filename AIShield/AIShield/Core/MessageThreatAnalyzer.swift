import Foundation

struct MessageSignal: Identifiable, Hashable, Codable {
    var id: String { name }
    var name: String
    var explanation: String
    var weight: Int
    /// The phrases that triggered it.
    var evidence: [String]
}

struct MessageAnalysis: Hashable, Codable {
    enum Verdict: String, Codable {
        case likelySafe = "Likely safe"
        case suspicious = "Suspicious"
        case likelyScam = "Likely scam"
    }

    var score: Int
    var verdict: Verdict
    var signals: [MessageSignal]
    var links: [URLAnalysis]
    var advice: [String]
}

/// Scores a pasted message (SMS, email, DM, call transcript) for the patterns used by
/// AI-assisted social engineering: LLM-written phishing, cloned-voice "family emergency"
/// scripts, deepfake meeting lures, fake support, and payment / code-theft requests.
///
/// This is deliberately rule-based and on-device: nothing you paste leaves the phone.
/// AI-written scams are fluent, so it keys on *what the message asks you to do*, not spelling mistakes.
enum MessageThreatAnalyzer {

    struct Rule {
        let name: String
        let explanation: String
        let weight: Int
        let phrases: [String]
    }

    static let rules: [Rule] = [
        Rule(name: "Pressure / urgency",
             explanation: "Scammers rush you so you don't stop to verify.",
             weight: 15,
             phrases: ["urgent", "immediately", "right now", "asap", "within 24 hours", "within 24hrs", "act now",
                       "final notice", "last chance", "expires today", "will be suspended", "will be closed",
                       "will be locked", "has been locked", "has been suspended", "time sensitive", "before it's too late",
                       "as soon as possible", "don't delay", "today only"]),
        Rule(name: "Impersonates an authority or company",
             explanation: "Claims to be a bank, government agency, tech company, delivery service or your boss.",
             weight: 12,
             phrases: ["irs", "tax refund", "social security administration", "police", "fbi", "customs", "court",
                       "fraud department", "security team", "apple support", "microsoft support", "amazon support",
                       "paypal", "your bank", "bank of america", "wells fargo", "chase", "usps", "fedex", "dhl", "ups",
                       "package could not be delivered", "delivery attempt", "ceo", "your manager", "hr department",
                       "it department", "helpdesk", "help desk", "geek squad", "norton", "mcafee"]),
        Rule(name: "Asks for hard-to-reverse payment",
             explanation: "Gift cards, crypto and wire transfers can't be clawed back. No real organization demands them.",
             weight: 30,
             phrases: ["gift card", "itunes card", "apple card code", "google play card", "steam card", "bitcoin", "btc",
                       "crypto", "usdt", "ethereum", "wallet address", "wire transfer", "wire the", "western union",
                       "moneygram", "zelle", "venmo", "cash app", "cashapp", "bitcoin atm", "send money", "payment link"]),
        Rule(name: "Asks for login details or codes",
             explanation: "Real services never ask you to send passwords or one-time codes.",
             weight: 30,
             phrases: ["verify your account", "confirm your identity", "confirm your account", "verify your identity",
                       "your password", "enter your password", "one-time code", "one time code", "verification code",
                       "6-digit code", "6 digit code", "security code", "2fa", "passcode", "social security number",
                       "ssn", "pin number", "your pin", "apple id", "seed phrase", "recovery phrase", "secret phrase",
                       "send me the code", "read me the code", "tell me the code", "share the code"]),
        Rule(name: "Secrecy request",
             explanation: "Being told to keep it secret is a classic isolation tactic.",
             weight: 20,
             phrases: ["don't tell", "do not tell", "keep this between us", "keep it between us", "keep this confidential",
                       "don't mention", "do not share this", "don't call", "do not call", "can't talk right now",
                       "cannot talk right now", "only text"]),
        Rule(name: "\"Family emergency\" script (voice-clone scams)",
             explanation: "AI voice cloning lets scammers sound like a relative in trouble. Hang up and call them back on a number you already have.",
             weight: 25,
             phrases: ["it's me", "its me", "new number", "lost my phone", "broke my phone", "phone broke",
                       "i'm in trouble", "im in trouble", "been arrested", "in jail", "bail", "car accident",
                       "in the hospital", "need help mom", "need help dad", "hi mom", "hi mum", "hi dad", "grandma", "grandpa",
                       "kidnapped", "lawyer needs", "don't tell mom", "don't tell dad"]),
        Rule(name: "Deepfake call or meeting lure",
             explanation: "Real-time face and voice deepfakes are used in fake video calls to authorize payments.",
             weight: 15,
             phrases: ["video call", "join the meeting", "join this meeting", "zoom link", "teams link", "teams meeting",
                       "google meet", "voice note", "voice message", "camera is broken", "can't turn on my camera",
                       "on a call right now"]),
        Rule(name: "Remote-access or app install request",
             explanation: "Remote-control apps give the scammer your screen, including banking apps.",
             weight: 30,
             phrases: ["anydesk", "teamviewer", "quicksupport", "quick support", "rustdesk", "screen share",
                       "share your screen", "screen sharing", "install this app", "download this app", "install the profile",
                       "install this profile", "configuration profile", "testflight", "trust the certificate"]),
        Rule(name: "Too-good-to-be-true offer",
             explanation: "Prizes, refunds, investment returns and job offers are common LLM-generated lures.",
             weight: 15,
             phrases: ["you have won", "you've won", "congratulations", "claim your prize", "claim your reward",
                       "refund", "guaranteed return", "investment opportunity", "double your", "risk-free", "risk free",
                       "work from home", "earn $", "per day", "trading platform", "airdrop", "unclaimed"]),
        Rule(name: "Generic AI-style phrasing",
             explanation: "Polished but impersonal wording typical of mass-generated messages. Weak on its own.",
             weight: 5,
             phrases: ["i hope this message finds you well", "i hope this email finds you well", "kindly",
                       "rest assured", "we regret to inform you", "dear customer", "dear user", "dear valued customer",
                       "dear account holder", "as an ai", "please be advised", "we have detected unusual activity",
                       "unusual activity", "suspicious activity", "unauthorized login", "unauthorized access"]),
    ]

    static func analyze(_ text: String) -> MessageAnalysis {
        let lowered = " " + text.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\n", with: " ") + " "

        // Bridge once: NSString literal search is UTF-16 and far faster than repeated String scans.
        let haystack = NSString(string: lowered)
        var signals: [MessageSignal] = []
        for rule in rules {
            let hits = rule.phrases.filter { containsPhrase(haystack, $0) }
            guard !hits.isEmpty else { continue }
            // Extra matches in the same category add a little, capped.
            let weight = rule.weight + min(10, (hits.count - 1) * 3)
            signals.append(MessageSignal(name: rule.name, explanation: rule.explanation, weight: weight, evidence: hits))
        }

        let links = URLThreatAnalyzer.extractURLs(from: text).map(URLThreatAnalyzer.analyze)
        let badLinks = links.filter { $0.isSuspicious }
        if !badLinks.isEmpty {
            let worst = badLinks.map(\.score).max() ?? 0
            signals.append(MessageSignal(
                name: "Deceptive link",
                explanation: "At least one link is built to look like somewhere it isn't.",
                weight: min(40, 15 + worst / 3),
                evidence: badLinks.map(\.host)))
        }

        // Combinations that are far more telling than either part.
        let names = Set(signals.map(\.name))
        func has(_ prefix: String) -> Bool { names.contains { $0.hasPrefix(prefix) } }
        if has("Pressure") && (has("Asks for hard") || has("Asks for login")) {
            signals.append(MessageSignal(name: "Pressure + money or codes",
                                         explanation: "Urgency combined with a payment or code request is the core pattern of almost every scam.",
                                         weight: 20, evidence: []))
        }
        if has("\"Family emergency\"") && (has("Asks for hard") || has("Secrecy")) {
            signals.append(MessageSignal(name: "Emergency + money or secrecy",
                                         explanation: "Matches the voice-clone \"grandparent scam\" pattern.",
                                         weight: 20, evidence: []))
        }
        if has("Impersonates") && !links.isEmpty && (has("Asks for login") || !badLinks.isEmpty) {
            signals.append(MessageSignal(name: "Impersonation + link",
                                         explanation: "A message claiming to be a company that sends you to a link to sign in is classic phishing.",
                                         weight: 15, evidence: []))
        }

        signals.sort { $0.weight > $1.weight }
        let score = min(100, signals.reduce(0) { $0 + $1.weight })
        let verdict: MessageAnalysis.Verdict = score >= 50 ? .likelyScam : (score >= 20 ? .suspicious : .likelySafe)
        return MessageAnalysis(score: score, verdict: verdict, signals: signals, links: links,
                               advice: advice(for: names, verdict: verdict, hasLinks: !links.isEmpty))
    }

    /// Whole-word-ish match: the phrase must not be glued to letters before it
    /// ("ups" must not match "groups"; "chase" must not match "purchase").
    /// Longer phrases may take a suffix ("gift cards", "urgently"); short ones must stand alone.
    static func containsPhrase(_ haystack: String, _ phrase: String) -> Bool {
        containsPhrase(NSString(string: haystack), phrase)
    }

    static func containsPhrase(_ haystack: NSString, _ phrase: String) -> Bool {
        let letters = CharacterSet.letters
        func isLetter(at index: Int) -> Bool {
            guard index >= 0, index < haystack.length,
                  let scalar = Unicode.Scalar(haystack.character(at: index)) else { return false }
            return letters.contains(scalar)
        }
        let allowSuffix = phrase.count >= 6
        var searchRange = NSRange(location: 0, length: haystack.length)
        while true {
            let r = haystack.range(of: phrase, options: .literal, range: searchRange)
            guard r.location != NSNotFound else { return false }
            if !isLetter(at: r.location - 1) && (allowSuffix || !isLetter(at: r.location + r.length)) {
                return true
            }
            let next = r.location + 1
            searchRange = NSRange(location: next, length: haystack.length - next)
        }
    }

    private static func advice(for names: Set<String>, verdict: MessageAnalysis.Verdict, hasLinks: Bool) -> [String] {
        var out: [String] = []
        if verdict == .likelySafe {
            out.append("No common scam patterns found. If something still feels off, verify through a channel you already trust.")
            return out
        }
        out.append("Don't reply, pay, or tap links in this message.")
        if names.contains(where: { $0.hasPrefix("\"Family emergency\"") || $0.hasPrefix("Deepfake") }) {
            out.append("Call the person back on a number you already have. Agree on a family code word that a voice clone wouldn't know.")
        }
        if names.contains(where: { $0.hasPrefix("Asks for login") }) {
            out.append("Never share passwords or one-time codes. If you already did, change the password and sign out other sessions.")
        }
        if names.contains(where: { $0.hasPrefix("Asks for hard") }) {
            out.append("If you already paid, contact your bank or card issuer immediately and report it to local police / ftc.gov / actionfraud.police.uk.")
        }
        if names.contains(where: { $0.hasPrefix("Remote-access") }) {
            out.append("Don't install apps, profiles or certificates someone sends you.")
        }
        if hasLinks {
            out.append("To check an account, open the company's app or type its address yourself instead of using the link.")
        }
        return out
    }
}
