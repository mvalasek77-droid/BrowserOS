import Foundation

struct URLSignal: Hashable, Codable {
    var reason: String
    var weight: Int
}

struct URLAnalysis: Identifiable, Hashable, Codable {
    var id: String { original }
    var original: String
    var host: String
    var registrableDomain: String
    var signals: [URLSignal]
    var score: Int { min(100, signals.reduce(0) { $0 + $1.weight }) }
    var isSuspicious: Bool { score >= 30 }
}

/// Spots links built to impersonate real brands: lookalike domains, punycode homographs,
/// raw IP addresses, link shorteners and throwaway TLDs. Pure string logic, runs offline.
enum URLThreatAnalyzer {

    /// Brand label -> extra legitimate registrable domains that don't simply equal `<brand>.<tld>`.
    static let brands: [String: Set<String>] = [
        "apple": ["icloud.com", "apple.news", "me.com"],
        "icloud": ["apple.com"],
        "paypal": ["paypal.me"],
        "amazon": ["amzn.to", "amazonaws.com", "a.co"],
        "microsoft": ["live.com", "outlook.com", "office.com", "microsoftonline.com", "office365.com"],
        "google": ["youtube.com", "gmail.com", "goo.gl", "googleusercontent.com", "gstatic.com"],
        "netflix": [],
        "chase": [],
        "wellsfargo": ["wf.com"],
        "bankofamerica": ["bofa.com"],
        "coinbase": [],
        "binance": [],
        "metamask": [],
        "usps": [],
        "fedex": [],
        "dhl": [],
        "facebook": ["fb.com", "meta.com"],
        "instagram": [],
        "whatsapp": ["wa.me"],
        "outlook": ["microsoft.com", "live.com"],
        "office365": ["microsoft.com", "office.com"],
        "docusign": ["docusign.net"],
        "irs": ["irs.gov"],
        "venmo": [],
        "zelle": ["zellepay.com"],
    ]

    /// Words scammers glue onto a brand name: appleid, paypalsecure, chasesupport.
    static let brandSuffixes = ["id", "support", "security", "secure", "login", "signin", "verify",
                                "account", "accounts", "help", "service", "online", "billing", "pay", "wallet"]

    static let shorteners: Set<String> = [
        "bit.ly", "tinyurl.com", "t.co", "goo.gl", "ow.ly", "is.gd", "cutt.ly", "rebrand.ly",
        "shorturl.at", "tiny.cc", "rb.gy", "t.ly", "s.id", "bl.ink", "lnkd.in", "buff.ly", "shorturl.gg",
    ]

    static let riskyTLDs: Set<String> = [
        "zip", "mov", "top", "xyz", "click", "link", "tk", "ml", "ga", "cf", "gq", "work", "support",
        "rest", "icu", "cam", "sbs", "cfd", "lol", "quest", "monster", "buzz", "live", "shop", "online", "site", "info",
    ]

    /// Second-level labels used under country TLDs, e.g. co.uk, com.au.
    static let secondLevelSuffixes: Set<String> = ["co", "com", "net", "org", "gov", "ac", "edu", "ne", "or"]

    static let lureKeywords = ["login", "signin", "sign-in", "verify", "verification", "secure", "account",
                               "update", "wallet", "unlock", "suspend", "confirm", "billing", "recover", "reset"]

    // MARK: Extraction

    private static let urlPattern: NSRegularExpression = {
        // Scheme or www-prefixed URLs, or bare domains with a path or a common TLD.
        let pattern = #"(?i)\b((?:https?://|www\.)[^\s<>"'()]+|[a-z0-9][a-z0-9\-]*(?:\.[a-z0-9\-]+)*\.(?:com|net|org|io|co|me|app|info|biz|xyz|top|click|link|zip|mov|live|shop|online|site|support|ly|gl|gd|at|cc|gy|to|tk|ml|ga|cf|gq|icu|cam|sbs|cfd|lol|ru|cn|uk|de|fr)(?:/[^\s<>"'()]*)?)"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    static func extractURLs(from text: String) -> [String] {
        let range = NSRange(text.startIndex..., in: text)
        var seen = Set<String>()
        var out: [String] = []
        for match in urlPattern.matches(in: text, range: range) {
            guard let r = Range(match.range(at: 1), in: text) else { continue }
            var candidate = String(text[r])
            while let last = candidate.last, ".,;:!?".contains(last) { candidate.removeLast() }
            // Skip email addresses: the match is preceded by '@'.
            if r.lowerBound > text.startIndex, text[text.index(before: r.lowerBound)] == "@" { continue }
            if seen.insert(candidate.lowercased()).inserted { out.append(candidate) }
        }
        return out
    }

    // MARK: Analysis

    static func analyze(_ raw: String) -> URLAnalysis {
        var normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !normalized.lowercased().hasPrefix("http://") && !normalized.lowercased().hasPrefix("https://") {
            normalized = "https://" + normalized
        }
        let components = URLComponents(string: normalized)
        let host = (components?.host ?? hostFallback(normalized)).lowercased()
        let registrable = registrableDomain(of: host)
        var signals: [URLSignal] = []

        if components?.user != nil || rawAuthority(normalized).contains("@") {
            signals.append(URLSignal(reason: "Hides the real destination behind an '@' (everything before it is ignored)", weight: 45))
        }
        if IPClassifier.isIPLiteral(host) {
            signals.append(URLSignal(reason: "Links to a raw IP address instead of a domain name", weight: 40))
        }
        if host.split(separator: ".").contains(where: { $0.hasPrefix("xn--") }) {
            signals.append(URLSignal(reason: "Punycode domain (\(host)) — often used for look-alike characters", weight: 40))
        }
        if host.unicodeScalars.contains(where: { !$0.isASCII }) {
            signals.append(URLSignal(reason: "Domain contains non-Latin look-alike characters", weight: 45))
        }
        if shorteners.contains(registrable) || shorteners.contains(host) {
            signals.append(URLSignal(reason: "Link shortener hides the real destination", weight: 25))
        }
        if let tld = host.split(separator: ".").last.map(String.init), riskyTLDs.contains(tld) {
            signals.append(URLSignal(reason: "Uses the .\(tld) domain ending, common in throwaway scam sites", weight: 15))
        }
        if let impersonation = brandImpersonation(host: host, registrable: registrable) {
            signals.append(impersonation)
        }
        if host.split(separator: ".").count >= 5 {
            signals.append(URLSignal(reason: "Unusually deep subdomain chain", weight: 10))
        }
        if components?.scheme?.lowercased() == "http" {
            signals.append(URLSignal(reason: "Not encrypted (http://)", weight: 10))
        }
        let pathAndQuery = ((components?.path ?? "") + "?" + (components?.query ?? "")).lowercased()
        let hostLabels = registrable.isEmpty ? host : host.replacingOccurrences(of: registrable, with: "")
        let lureHits = lureKeywords.filter { pathAndQuery.contains($0) || hostLabels.contains($0) || registrable.contains($0) }
        if !lureHits.isEmpty {
            signals.append(URLSignal(reason: "Credential-lure words in link: \(lureHits.prefix(3).joined(separator: ", "))", weight: 10))
        }

        return URLAnalysis(original: raw, host: host, registrableDomain: registrable, signals: signals)
    }

    /// Detects brand names used outside the brand's own domain, and typo-squats like "paypa1" or "arnazon".
    static func brandImpersonation(host: String, registrable: String) -> URLSignal? {
        let regLabel = String(registrable.split(separator: ".").first ?? "")
        for (brand, extras) in brands.sorted(by: { $0.key < $1.key }) {
            let legit = regLabel == brand || extras.contains(registrable)
            if legit { continue }

            // Brand appears in the domain but it's not the brand's domain: paypal.secure-login.net, apple-id-verify.com
            let hostLabels = host.split(separator: ".").map(String.init)
            if hostLabels.contains(where: { label in
                label.split(separator: "-").map(String.init).contains { part in
                    part == brand || brandSuffixes.contains { part == brand + $0 }
                }
            }) {
                return URLSignal(reason: "Uses the name \"\(brand)\" but the real site is \(registrable), not \(brand)'s domain", weight: 50)
            }

            // Typo-squatting on the registrable label.
            guard brand.count >= 4, !regLabel.isEmpty else { continue }
            let deglyphed = normalizeHomoglyphs(regLabel)
            if deglyphed == brand {
                return URLSignal(reason: "\"\(registrable)\" imitates \(brand) with look-alike characters", weight: 55)
            }
            if brand.count >= 6, abs(regLabel.count - brand.count) <= 1, levenshtein(deglyphed, brand) == 1 {
                return URLSignal(reason: "\"\(registrable)\" is one letter away from \(brand)", weight: 45)
            }
        }
        return nil
    }

    static func normalizeHomoglyphs(_ s: String) -> String {
        var t = s.lowercased()
        let pairs: [(String, String)] = [("rn", "m"), ("vv", "w"), ("0", "o"), ("1", "l"), ("3", "e"),
                                         ("4", "a"), ("5", "s"), ("7", "t"), ("8", "b"), ("@", "a"), ("$", "s")]
        for (from, to) in pairs { t = t.replacingOccurrences(of: from, with: to) }
        return t
    }

    static func levenshtein(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var cur = Array(repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &cur)
        }
        return prev[b.count]
    }

    static func registrableDomain(of host: String) -> String {
        if IPClassifier.isIPLiteral(host) { return host }
        let labels = host.split(separator: ".").map(String.init)
        guard labels.count >= 2 else { return host }
        let tld = labels[labels.count - 1]
        let second = labels[labels.count - 2]
        if tld.count == 2, secondLevelSuffixes.contains(second), labels.count >= 3 {
            return labels.suffix(3).joined(separator: ".")
        }
        return labels.suffix(2).joined(separator: ".")
    }

    private static func rawAuthority(_ url: String) -> String {
        guard let schemeEnd = url.range(of: "://") else { return "" }
        let rest = url[schemeEnd.upperBound...]
        let end = rest.firstIndex(where: { "/?#".contains($0) }) ?? rest.endIndex
        return String(rest[..<end])
    }

    private static func hostFallback(_ url: String) -> String {
        var authority = rawAuthority(url)
        if let at = authority.lastIndex(of: "@") { authority = String(authority[authority.index(after: at)...]) }
        if let colon = authority.lastIndex(of: ":"), !authority.hasSuffix("]") { authority = String(authority[..<colon]) }
        return authority
    }
}
