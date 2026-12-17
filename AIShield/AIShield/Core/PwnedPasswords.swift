import Foundation

/// The Have I Been Pwned "Pwned Passwords" range API, used with k-anonymity: only the first
/// five hex characters of the password's SHA-1 hash are sent, and the reply lists every
/// leaked hash with that prefix, so the service never learns which password was checked.
/// It's free and needs no API key.
enum PwnedPasswords {
    static func rangeURL(prefix: String) -> URL? {
        URL(string: "https://api.pwnedpasswords.com/range/\(prefix)")
    }

    /// Splits an uppercase SHA-1 hex digest into the 5-character prefix sent to the API and
    /// the 35-character suffix that stays on the phone.
    static func split(sha1Hex: String) -> (prefix: String, suffix: String)? {
        let hex = sha1Hex.uppercased()
        guard hex.count == 40, hex.allSatisfy({ $0.isHexDigit }) else { return nil }
        return (String(hex.prefix(5)), String(hex.dropFirst(5)))
    }

    /// How many times the suffix appears in a range response ("SUFFIX:COUNT" per line).
    /// Padding entries (count 0) are ignored.
    static func count(suffix: String, in body: String) -> Int {
        let target = suffix.uppercased()
        for line in body.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ":")
            guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces).uppercased() == target else { continue }
            return Int(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0
        }
        return 0
    }

    /// Plain-language result.
    static func verdict(count: Int) -> (title: String, detail: String, safe: Bool) {
        if count == 0 {
            return ("Not found in known breaches",
                    "This password doesn't appear in the breach database. That's good, but it's still best to use a unique password for every account, ideally from a password manager.",
                    true)
        }
        let times = count == 1 ? "once" : "\(count.formatted()) times"
        return ("Found in data breaches \(times)",
                "Criminals have this password and try it automatically on banks, email and shopping sites. Change it everywhere you use it, starting with email and banking, and turn on two-factor authentication.",
                false)
    }
}
