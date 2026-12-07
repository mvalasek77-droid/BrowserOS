import Foundation

/// Max: sites the user names (their bank, work email) that are verified in every scan.
enum WatchedSites {
    /// Turns what someone types ("https://Online.MyBank.com/login", "mybank.com ") into a
    /// host name, or nil if it isn't one.
    static func normalize(_ input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let range = text.range(of: "://") { text = String(text[range.upperBound...]) }
        text = String(text.prefix { $0 != "/" && $0 != "?" && $0 != "#" })
        if let at = text.lastIndex(of: "@") { text = String(text[text.index(after: at)...]) }
        if let colon = text.firstIndex(of: ":") { text = String(text[..<colon]) }
        while text.hasSuffix(".") { text.removeLast() }
        let labels = text.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, text.count <= 253,
              labels.allSatisfy({ !$0.isEmpty && $0.count <= 63 && !$0.hasPrefix("-") && !$0.hasSuffix("-")
                  && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") } }),
              labels.last.map({ $0.allSatisfy(\.isLetter) }) == true else { return nil }
        return text
    }

    /// Adds a site to the list (deduplicated, capped).
    static func adding(_ input: String, to list: [String]) -> (list: [String], error: String?) {
        guard let host = normalize(input) else { return (list, "That doesn't look like a website address. Try something like mybank.com.") }
        if list.contains(host) { return (list, "\(host) is already on your list.") }
        guard list.count < TierTests.maxWatchedSites else { return (list, "You can watch up to \(TierTests.maxWatchedSites) sites.") }
        return (list + [host], nil)
    }

    struct Observation: Hashable {
        var host: String
        var tls: TLSObservation
        /// Addresses from the phone's own DNS.
        var systemAnswers: [String]
        /// Addresses from encrypted DNS (nil if it couldn't be reached).
        var dohAnswers: [String]?
    }

    static let checkID = "network.watched"

    static func evaluate(_ observations: [Observation]) -> [Finding] {
        guard !observations.isEmpty else { return [] }
        var findings: [Finding] = []
        var verified: [String] = []
        var unreachable: [String] = []

        for o in observations.sorted(by: { $0.host < $1.host }) {
            let localOnly = o.systemAnswers.filter { kind in
                [.privateNetwork, .loopback, .linkLocal, .unspecified, .carrierGradeNAT].contains(IPClassifier.classify(kind))
            }
            let dohIsPublic = (o.dohAnswers ?? []).contains { IPClassifier.classify($0) == .publicAddress }
            if o.tls.certificateFailure {
                findings.append(Finding(
                    id: "\(checkID).cert.\(o.host)", category: .network,
                    title: "Fake certificate for \(o.host)",
                    detail: "\(o.host) is on your watched list, and the connection to it presented a certificate your iPhone rejected (\(o.tls.error ?? "untrusted")). Someone may be impersonating it.",
                    severity: .critical,
                    recommendation: "Don't sign in to \(o.host) on this network. Switch to cellular data and scan again.",
                    aiContext: "Targeted interception of a person's own bank or email is how account-takeover kits capture passwords and one-time codes."))
            } else if !localOnly.isEmpty && dohIsPublic {
                findings.append(Finding(
                    id: "\(checkID).dns.\(o.host)", category: .network,
                    title: "\(o.host) is being redirected",
                    detail: "Your network says \(o.host) is at \(localOnly.joined(separator: ", ")), a local address, while encrypted DNS gives its real public address.",
                    severity: .critical,
                    recommendation: "Don't sign in to \(o.host) on this network. Switch to cellular data and scan again."))
            } else if o.tls.error == nil && o.tls.trusted {
                verified.append(o.host)
            } else {
                unreachable.append(o.host)
            }
        }

        if !unreachable.isEmpty {
            findings.append(Finding(
                id: "\(checkID).unreachable", category: .network,
                title: "Couldn't reach \(unreachable.count == 1 ? unreachable[0] : "\(unreachable.count) watched sites")",
                detail: "\(unreachable.joined(separator: ", ")) didn't answer. That's usually the site or the network being slow, not an attack.",
                severity: .info))
        }
        if findings.allSatisfy({ $0.severity < .warning }) && !verified.isEmpty {
            findings.append(Finding(
                id: checkID, category: .network,
                title: "Your watched sites are genuine",
                detail: "\(verified.joined(separator: ", ")) proved their identity with valid certificates, and their addresses match encrypted DNS.",
                severity: .pass))
        }
        return findings
    }
}
