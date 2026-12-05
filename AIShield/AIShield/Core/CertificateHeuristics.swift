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

    static var probeHosts: [String] { expectedIssuers.keys.sorted() }

    static func evaluate(_ observations: [TLSObservation]) -> [Finding] {
        var findings: [Finding] = []
        var reachable = 0

        for obs in observations {
            if obs.certificateFailure {
                findings.append(Finding(
                    id: "\(checkID).rejected.\(obs.host)",
                    category: .network,
                    title: "Fake certificate presented for \(obs.host)",
                    detail: "iOS rejected the certificate offered for \(obs.host)\(obs.error.map { ": \($0)" } ?? ""). Major sites always have valid certificates, so something on this network is impersonating them.",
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
                    recommendation: "If this is not a work-managed device, open Settings > General > VPN & Device Management and remove unknown profiles, then Settings > General > About > Certificate Trust Settings and turn off roots you don't recognize.",
                    aiContext: "A trusted interception root lets an attacker feed your traffic to automated tools that harvest credentials and session tokens at scale."
                ))
                continue
            }

            if let expected = expectedIssuers[obs.host] {
                let matches = expected.contains { family in
                    lowered.contains { $0.contains(family.lowercased()) }
                }
                if !matches {
                    findings.append(Finding(
                        id: "\(checkID).unexpected.\(obs.host)",
                        category: .network,
                        title: "Unexpected certificate authority for \(obs.host)",
                        detail: "The chain for \(obs.host) is \(obs.chainSubjects.joined(separator: " → ")). It is trusted by this device but is not from the authorities this site normally uses (\(expected.joined(separator: ", "))). A custom root certificate may be installed.",
                        severity: .warning,
                        recommendation: "Check Settings > General > About > Certificate Trust Settings for root certificates you didn't install.",
                        aiContext: "Installed root certificates are how stealthy interception avoids browser warnings."
                    ))
                }
            }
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
                    detail: "Certificates for \(reachable) major sites came from their usual authorities.",
                    severity: .pass
                ))
            }
        }
        return findings
    }
}
