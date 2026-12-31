import Foundation

/// The TLS result for one well-known host, as captured by `TLSInterceptionCheck`.
struct TLSObservation: Hashable {
    var host: String
    /// Subject summaries of the evaluated chain, leaf first, anchor last.
    var chainSubjects: [String]
    /// True when the system trust evaluation succeeded.
    var trusted: Bool
    /// Error text when the connection failed (certificate rejected, timeout...).
    var error: String?
    /// True when the failure was a certificate / trust failure rather than a network failure.
    var certificateFailure: Bool
    /// Whether iOS found the leaf in public Certificate Transparency logs. Public CAs must log
    /// every certificate; interception roots installed on the phone are exempt, so their
    /// certificates aren't logged. nil when unknown.
    var certificateTransparency: Bool? = nil
    /// Days between the leaf's notBefore and notAfter. nil when unknown.
    var leafValidityDays: Int? = nil
}

/// Pure decision logic for detecting TLS interception (man-in-the-middle).
enum CertificateHeuristics {
    static let checkID = "network.tls"

    /// Names that show up in the issuer of certificates minted by interception
    /// proxies, debugging tools and "SSL inspection" appliances.
    static let interceptionMarkers: [String] = [
        "mitmproxy", "charles proxy", "charles", "fiddler", "do_not_trust", "burp", "portswigger",
        "proxyman", "http toolkit", "httptoolkit", "packet capture", "surge generated",
        "zscaler", "netskope", "forcepoint", "fortinet", "fortigate", "palo alto", "bluecoat",
        "blue coat", "sophos", "cisco umbrella", "untangle", "websense", "barracuda",
        "checkpoint", "check point", "kaspersky", "avast", "bitdefender", "eset ssl",
        "mcafee web gateway", "squid", "sslsplit", "bettercap", "evilginx",
    ]

    /// Certificate authority families each probe host is known to use. Chains are matched
    /// by substring on any intermediate or root subject, so the lists are deliberately broad.
    static let expectedIssuers: [String: [String]] = [
        "www.google.com": ["GTS", "Google Trust Services", "GlobalSign"],
        "www.apple.com": ["Apple", "DigiCert"],
        "www.microsoft.com": ["Microsoft", "DigiCert"],
        "github.com": ["Sectigo", "USERTrust", "DigiCert", "COMODO"],
    ]

    /// High-value sites an attacker would rather intercept than the usual test sites. A random
    /// sample is probed every scan, so selective interception (only banks, only email) can't
    /// hide behind clean results for the well-known test hosts.
    static let highValueHosts: [String] = [
        "accounts.google.com", "appleid.apple.com", "www.icloud.com", "login.microsoftonline.com",
        "outlook.live.com", "login.yahoo.com", "www.paypal.com", "www.chase.com",
        "www.bankofamerica.com", "www.wellsfargo.com", "www.coinbase.com", "www.binance.com",
        "www.amazon.com", "www.facebook.com", "www.instagram.com", "web.whatsapp.com",
        "signal.org", "www.venmo.com", "www.citi.com", "www.capitalone.com",
    ]

    /// Public CAs may not issue TLS certificates valid for more than 398 days (Apple and the
    /// CA/Browser Forum rules, with limits shrinking further from 2026). iOS rejects longer
    /// public certificates, so a trusted one this long must chain to a privately installed root.
    static let maxPublicValidityDays = 398

    static var baselineHosts: [String] { expectedIssuers.keys.sorted() }

    /// The baseline hosts plus `sample` randomly chosen high-value hosts.
    static func probeHosts<G: RandomNumberGenerator>(sample: Int = 6, using rng: inout G) -> [String] {
        baselineHosts + Array(highValueHosts.shuffled(using: &rng).prefix(sample))
    }

    /// The hosts a confirmation pass must re-test: the fixed baseline, plus every sampled
    /// host that one of the first pass's findings is about (finding IDs end in the host).
    static func hostsToConfirm(_ first: [Finding]) -> [String] {
        let flagged = highValueHosts.filter { host in first.contains { $0.id.hasSuffix(".\(host)") } }
        return baselineHosts + flagged.filter { !baselineHosts.contains($0) }
    }

    /// Who signed a certificate iOS rejected, when the chain was captured. For an interception
    /// tool it also explains why iOS refused it even if its root was trusted: iOS doesn't accept
    /// user-installed roots for some sites, Apple's among them.
    static func rejectedIssuerNote(_ obs: TLSObservation) -> String {
        guard let issuer = obs.chainSubjects.dropFirst().first, !issuer.isEmpty, issuer != "?" else { return "" }
        let isTool = interceptionMarkers.contains { issuer.lowercased().contains($0) }
        return isTool
            ? " It was issued by \"\(issuer)\", an interception proxy. iOS refuses such certificates for some sites even when the proxy's root is trusted on this iPhone."
            : " It was issued by \"\(issuer)\"."
    }

    static func probeHosts(sample: Int = 6) -> [String] {
        var rng = SystemRandomNumberGenerator()
        return probeHosts(sample: sample, using: &rng)
    }

    /// The chain's root, as iOS summarizes it: what "This change is expected" remembers.
    static func anchor(_ obs: TLSObservation) -> String? {
        guard obs.chainSubjects.count > 1, let last = obs.chainSubjects.last, last != "?" else { return nil }
        return last
    }

    /// - Parameter accepted: host → root the user confirmed as expected for that host.
    static func evaluate(_ observations: [TLSObservation], accepted: [String: String] = [:]) -> [Finding] {
        var findings: [Finding] = []
        var reachable = 0
        // Hosts whose certificates iOS confirmed in Certificate Transparency logs. Comparing
        // hosts with each other (rather than trusting the flag on its own) keeps an
        // unavailable CT signal from ever raising a false alarm.
        let logged = observations.filter { $0.certificateTransparency == true && $0.error == nil }.count

        for obs in observations {
            if obs.certificateFailure {
                findings.append(Finding(
                    id: "\(checkID).rejected.\(obs.host)",
                    category: .network,
                    title: "Fake certificate presented for \(obs.host)",
                    detail: "iOS rejected the certificate offered for \(obs.host)\(obs.error.map { ": \($0.hasSuffix(".") ? String($0.dropLast()) : $0)" } ?? "").\(rejectedIssuerNote(obs)) Major sites always have valid certificates, so something on this network is impersonating them.",
                    severity: .critical,
                    recommendation: "Disconnect from this network now. Never tap \"Continue\" or \"Trust\" on certificate warnings.",
                    aiContext: "Automated MITM tools offer forged certificates and hope the user accepts the warning."
                ))
                continue
            }
            guard obs.error == nil, !obs.chainSubjects.isEmpty else { continue }
            reachable += 1

            let issuers = Array(obs.chainSubjects.dropFirst())
            let lowered = issuers.map { $0.lowercased() }

            if let marker = interceptionMarkers.first(where: { m in lowered.contains { $0.contains(m) } }) {
                let issuer = issuers.first { $0.lowercased().contains(marker) } ?? marker
                findings.append(Finding(
                    id: "\(checkID).intercepted.\(obs.host)",
                    category: .network,
                    title: "HTTPS traffic is being decrypted",
                    detail: "The certificate for \(obs.host) was issued by \"\(issuer)\", an interception proxy, not the site's real certificate authority. Whoever runs it can read and change everything you send over HTTPS, passwords included.",
                    severity: .critical,
                    recommendation: interceptionRecommendation,
                    aiContext: "A trusted interception root lets an attacker feed your traffic to automated tools that harvest credentials and session tokens at scale."
                ))
                continue
            }

            if let days = obs.leafValidityDays, days > maxPublicValidityDays {
                findings.append(Finding(
                    id: "\(checkID).validity.\(obs.host)",
                    category: .network,
                    title: "Forged certificate for \(obs.host)",
                    detail: "The certificate for \(obs.host) is valid for \(days) days. Public certificate authorities can't issue certificates longer than \(maxPublicValidityDays) days, and iOS rejects public ones that try, so this one was signed by a root installed on this iPhone. Chain: \(obs.chainSubjects.joined(separator: " → ")).",
                    severity: .critical,
                    recommendation: interceptionRecommendation,
                    aiContext: "Interception tools mint long-lived certificates from a root the victim was talked into trusting."
                ))
                continue
            }

            if obs.certificateTransparency == false, logged > 0 {
                findings.append(Finding(
                    id: "\(checkID).unlogged.\(obs.host)",
                    category: .network,
                    title: "Unlogged certificate for \(obs.host)",
                    detail: "Every public certificate must appear in public Certificate Transparency logs, and \(logged) other site\(logged == 1 ? "" : "s") in this scan did. The one presented for \(obs.host) is not logged, which is what a certificate from a privately installed interception root looks like. Chain: \(obs.chainSubjects.joined(separator: " → ")).",
                    severity: .critical,
                    recommendation: interceptionRecommendation,
                    aiContext: "Selective interception targets only valuable sites (banks, email) and leaves the rest alone to avoid notice."
                ))
                continue
            }

            if let expected = expectedIssuers[obs.host] {
                let matches = expected.contains { family in
                    lowered.contains { $0.contains(family.lowercased()) }
                }
                if !matches, let root = anchor(obs), accepted[obs.host] == root {
                    // The user confirmed this exact site and root as expected. A different root
                    // (or a missing one) still raises the warning below.
                } else if !matches, obs.certificateTransparency == true, issuers.contains(where: isKnownPublicCA) {
                    // iOS verified the certificate in public Certificate Transparency logs, which
                    // certificates from a root installed on the phone never are: the site itself
                    // moved to another public authority.
                    findings.append(Finding(
                        id: "\(checkID).changedca.\(obs.host)",
                        category: .network,
                        title: "\(obs.host) changed certificate authority",
                        detail: "\(obs.host) now uses \(issuers.first ?? "a different authority") (chain: \(obs.chainSubjects.joined(separator: " → "))) instead of the authorities it normally uses (\(expected.joined(separator: ", "))). iOS confirmed this certificate is published in public Certificate Transparency logs, as every genuine certificate must be. Certificates from a root installed on this iPhone are not, so this is the site's own change, not interception.",
                        severity: .info,
                        aiContext: "Verified genuine: publicly logged and issued by a public certificate authority. Sites switch authorities routinely. This is not evidence of interception."
                    ))
                } else if !matches {
                    findings.append(Finding(
                        id: "\(checkID).unexpected.\(obs.host)",
                        category: .network,
                        title: "Unexpected certificate authority for \(obs.host)",
                        detail: "The chain for \(obs.host) is \(obs.chainSubjects.joined(separator: " → ")). It is trusted by this device but is not from the authorities this site normally uses (\(expected.joined(separator: ", "))). A custom root certificate may be installed.",
                        severity: .warning,
                        recommendation: "Check Settings > General > About > Certificate Trust Settings for root certificates you didn't install. If this device is managed by your work or school, or you know the site changed its certificate, open this warning and tap \"This change is expected\".",
                        aiContext: "Installed root certificates are how stealthy interception avoids browser warnings. iOS could not confirm this certificate in public Certificate Transparency logs."
                    ))
                }
            }
        }

        // One authority signing certificates for unrelated companies is the signature of an
        // interception proxy, whatever it calls itself.
        let issuedBy = Dictionary(grouping: observations.filter { $0.error == nil && $0.chainSubjects.count > 1 },
                                  by: { $0.chainSubjects[1] })
        let alreadyFlagged = Set(findings.filter { $0.severity == .critical }.compactMap { f in
            observations.first { f.id.hasSuffix(".\($0.host)") }?.host
        })
        if let match = issuedBy.first(where: { entry in
                !isKnownPublicCA(entry.key)
                && Set(entry.value.map { company($0.host) }).count >= 3
                && entry.value.contains { !alreadyFlagged.contains($0.host) } }) {
            let issuer = match.key
            let hosts = match.value.map(\.host).sorted()
            findings.append(Finding(
                id: "\(checkID).sameissuer",
                category: .network,
                title: "One authority is signing every site",
                detail: "\(hosts.count) unrelated companies' sites (\(hosts.prefix(4).joined(separator: ", "))) all presented certificates from the same issuer, \"\(issuer)\". Real sites use many different authorities; a single issuer for all of them means something on the path is re-signing your traffic.",
                severity: .critical,
                recommendation: interceptionRecommendation,
                aiContext: "Man-in-the-middle proxies re-sign every site with one certificate authority."
            ))
        }

        if findings.isEmpty {
            if reachable == 0 {
                findings.append(Finding(
                    id: checkID,
                    category: .network,
                    title: "HTTPS check could not run",
                    detail: "None of the test sites could be reached, so certificate interception could not be checked.",
                    severity: .info,
                    recommendation: "Re-run the scan once you are online."
                ))
            } else {
                findings.append(Finding(
                    id: checkID,
                    category: .network,
                    title: "HTTPS is not being intercepted",
                    detail: "Checked \(reachable) sites, including randomly chosen banking, email and payment sites. Every certificate came from a public authority\(logged > 0 ? ", was published in public transparency logs" : "")\(observations.contains { $0.leafValidityDays != nil } ? " and had a legitimate lifetime" : ""), and unrelated sites used their own authorities.",
                    severity: .pass
                ))
            }
        }
        return findings
    }

    static let interceptionRecommendation = "Stop entering passwords on this connection. If this is not a work-managed device, open Settings > General > VPN & Device Management and remove unknown profiles, then Settings > General > About > Certificate Trust Settings and turn off roots you don't recognize. Then scan again."

    /// Domains owned by the same company, which legitimately share an issuing CA.
    static let companyAliases: [String: String] = [
        "microsoftonline.com": "microsoft", "live.com": "microsoft", "microsoft.com": "microsoft",
        "apple.com": "apple", "icloud.com": "apple",
        "facebook.com": "meta", "instagram.com": "meta", "whatsapp.com": "meta",
        "paypal.com": "paypal", "venmo.com": "paypal",
        "google.com": "google",
    ]

    /// The company behind a host, so www.apple.com, appleid.apple.com and www.icloud.com count once.
    static func company(_ host: String) -> String {
        let parts = host.lowercased().split(separator: ".")
        let domain = parts.count >= 2 ? parts[(parts.count - 2)...].joined(separator: ".") : host.lowercased()
        return companyAliases[domain] ?? domain
    }

    /// Public CAs that issue for many unrelated companies, so sharing one is normal.
    static let publicCAMarkers: [String] = [
        "digicert", "sectigo", "usertrust", "comodo", "globalsign", "gts", "google trust", "let's encrypt",
        "isrg", "amazon", "microsoft", "apple", "entrust", "godaddy", "go daddy", "starfield", "baltimore",
        "cloudflare", "thawte", "geotrust", "rapidssl", "identrust", "certum", "buypass", "ssl.com",
        "actalis", "harica", "zerossl", "trustwave", "quovadis", "swisssign", "telia", "verisign", "symantec",
        "encryption everywhere", "geotrust", "emsign", "certainly",
    ]

    /// Let's Encrypt and Google intermediates are summarized by short codes such as "R11", "E6" or "WR2".
    static func isKnownPublicCA(_ subject: String) -> Bool {
        let lower = subject.lowercased()
        if publicCAMarkers.contains(where: { lower.contains($0) }) { return true }
        let code = subject.trimmingCharacters(in: .whitespaces)
        return code.count <= 4 && code.first.map { "REWY".contains($0) } == true && code.dropFirst().allSatisfy { $0.isNumber || $0.isUppercase }
    }
}
