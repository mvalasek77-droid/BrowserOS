import Foundation

/// What one connection to Cloudflare's diagnostics endpoint looked like from both ends:
/// the TLS version and HTTP protocol this phone negotiated, and what Cloudflare reports
/// it received (its /cdn-cgi/trace page echoes the TLS version and protocol it saw).
///
/// If something on the path terminates TLS and opens its own connection onward (an
/// interception proxy, even one with a trusted certificate), the two ends disagree.
struct TraceObservation: Hashable, Sendable {
    /// "1.1.1.1" (no SNI, addressed by IP) or a hostname.
    var target: String
    /// e.g. "TLSv1.3". nil when unknown.
    var clientTLS: String?
    /// ALPN protocol as URLSession reports it: "h2", "h3", "http/1.1".
    var clientProtocol: String?
    /// Parsed key=value lines of the trace page.
    var trace: [String: String]
    var error: String?
}

enum TLSTerminationEvaluator {
    static let checkID = "network.tls.termination"

    static func parseTrace(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if !key.isEmpty { out[key] = value }
        }
        return out
    }

    /// Maps URLSession's ALPN names to the names Cloudflare's trace uses.
    static func traceName(forALPN alpn: String) -> String {
        switch alpn.lowercased() {
        case "h2": return "http/2"
        case "h3", "h3-29": return "http/3"
        case "http/1.1": return "http/1.1"
        default: return alpn.lowercased()
        }
    }

    static func evaluate(_ observations: [TraceObservation]) -> [Finding] {
        var findings: [Finding] = []
        var compared = 0

        for obs in observations where obs.error == nil && !obs.trace.isEmpty {
            var mismatches: [String] = []
            if let client = obs.clientTLS, let server = obs.trace["tls"], !server.isEmpty, server.lowercased() != "off" {
                compared += 1
                if client.lowercased() != server.lowercased() {
                    mismatches.append("this iPhone negotiated \(client) but the server received \(server)")
                }
            }
            if let alpn = obs.clientProtocol, let server = obs.trace["http"], !server.isEmpty {
                let client = traceName(forALPN: alpn)
                if client != server.lowercased() {
                    mismatches.append("this iPhone spoke \(client) but the server received \(server)")
                }
            }
            if !mismatches.isEmpty {
                findings.append(Finding(
                    id: "\(checkID).\(obs.target)",
                    category: .network,
                    title: "Secure connections are being relayed by a middleman",
                    detail: "Testing a secure connection to \(obs.target), \(mismatches.joined(separator: "; ")). The two ends of an encrypted connection always agree unless something in between decrypts it and opens its own connection onward.",
                    severity: .critical,
                    recommendation: CertificateHeuristics.interceptionRecommendation,
                    aiContext: "TLS-terminating proxies can read and alter everything, and some evade certificate checks by using a trusted root."))
            } else if let client = obs.clientTLS, client.lowercased().hasPrefix("tlsv1."), let minor = Int(client.dropFirst(6)), minor < 3 {
                findings.append(Finding(
                    id: "\(checkID).downgrade.\(obs.target)",
                    category: .network,
                    title: "Secure connection was downgraded",
                    detail: "Your iPhone and \(obs.target) both support TLS 1.3, yet the connection used \(client). Something on the network is forcing older, weaker encryption.",
                    severity: .warning,
                    recommendation: "Avoid logging in to anything on this network. Use cellular data or a VPN you trust."))
            }
        }

        // Context worth surfacing either way.
        if observations.contains(where: { $0.trace["gateway"] == "on" }) {
            findings.append(Finding(
                id: "\(checkID).gateway", category: .network,
                title: "Traffic is filtered by a security gateway",
                detail: "Your traffic passes through Cloudflare Gateway, a filter usually set up by an employer or school.",
                severity: .info,
                recommendation: "Expected on a work or school device. If this is a personal phone, check Settings > General > VPN & Device Management."))
        }

        if !findings.contains(where: { $0.severity >= .warning }) {
            if compared == 0 {
                findings.append(Finding(id: checkID, category: .network, title: "Connection relay check could not run",
                                        detail: "The test server couldn't be reached, so this check was skipped.", severity: .info))
            } else {
                findings.append(Finding(id: checkID, category: .network, title: "No middleman on secure connections",
                                        detail: "Both ends of \(compared) test connection\(compared == 1 ? "" : "s") saw the same encryption and protocol, so nothing in between is decrypting and relaying them.",
                                        severity: .pass))
            }
        }
        return findings
    }
}
