import Foundation

/// Fetches Apple's plain-HTTP captive-portal page. Its content is fixed, so any change
/// means something on the path rewrote it: a captive portal, or an injecting attacker.
struct HTTPTamperCheck: SecurityCheck {
    let name = "Content injection"
    let category = FindingCategory.network
    static let checkID = "network.http"

    func run() async -> [Finding] {
        let session = Probe.makeSession(timeout: 6)
        defer { session.finishTasksAndInvalidate() }
        // Two independent fixed pages from two companies (both allowed over plain HTTP by
        // App Transport Security exceptions in Info.plist). An attacker who only rewrites
        // one, or a glitch on one, can't produce a false all-clear or a false alarm alone.
        let apple = Started { await self.fetch("http://captive.apple.com/hotspot-detect.html", session: session) }
        let google = Started { await self.fetch("http://connectivitycheck.gstatic.com/generate_204", session: session) }
        let a = await apple.value, g = await google.value

        let appleFinding = a.map { Self.evaluate(statusCode: $0.status, body: $0.body, finalHost: $0.host) }
        let googleFinding = g.map { Self.evaluate204(statusCode: $0.status, body: $0.body, finalHost: $0.host) }
        return Self.combine(apple: appleFinding, google: googleFinding)
    }

    private func fetch(_ string: String, session: URLSession) async -> (status: Int, body: String, host: String?)? {
        guard let url = URL(string: string),
              let result = try? await session.data(from: url),
              let http = result.1 as? HTTPURLResponse else { return nil }
        return (http.statusCode, String(decoding: result.0.prefix(64 * 1024), as: UTF8.self), http.url?.host)
    }

    /// Google's connectivity check must answer 204 with an empty body.
    static func evaluate204(statusCode: Int, body: String, finalHost: String?) -> Finding {
        if statusCode == 204 && body.isEmpty && (finalHost ?? "connectivitycheck.gstatic.com") == "connectivitycheck.gstatic.com" {
            return Finding(id: checkID, category: .network, title: "Web pages are delivered unmodified",
                           detail: "A fixed test response arrived exactly as Google serves it.", severity: .pass)
        }
        return evaluate(statusCode: statusCode, body: body.isEmpty ? "(empty)" : body, finalHost: finalHost)
    }

    /// One finding from both test pages: the worse result wins.
    static func combine(apple: Finding?, google: Finding?) -> [Finding] {
        let results = [apple, google].compactMap { $0 }
        guard let worst = results.max(by: { $0.severity < $1.severity }) else {
            return [Finding(id: checkID, category: .network, title: "Injection check could not run",
                            detail: "The test pages could not be fetched.", severity: .info)]
        }
        if worst.severity == .pass {
            var f = worst
            f.detail = results.count == 2
                ? "Fixed test pages from Apple and Google both arrived exactly as served."
                : worst.detail
            return [f]
        }
        return [worst]
    }

    static func evaluate(statusCode: Int, body: String, finalHost: String?) -> Finding {
        let lower = body.lowercased()
        let pristine = statusCode == 200 && lower.contains("<title>success</title>") && body.count < 400
        if pristine && (finalHost ?? "captive.apple.com") == "captive.apple.com" {
            return Finding(id: checkID, category: .network, title: "Web pages are delivered unmodified",
                           detail: "A fixed test page arrived exactly as Apple serves it.", severity: .pass)
        }
        if lower.contains("<script") || lower.contains("<iframe") {
            return Finding(
                id: checkID, category: .network,
                title: "Network is injecting code into web pages",
                detail: "A known test page came back with scripts or frames added\(finalHost.map { " (served from \($0))" } ?? ""). This network modifies unencrypted traffic.",
                severity: .critical,
                recommendation: "If you haven't just joined a hotel/airport Wi-Fi with a sign-in page, leave this network. Use a VPN on networks you don't control.",
                aiContext: "Injected scripts can serve tailored, AI-written phishing prompts inside pages you trust.")
        }
        return Finding(
            id: checkID, category: .network,
            title: "Network is rewriting web pages",
            detail: "A known test page came back changed (HTTP \(statusCode)\(finalHost.map { ", from \($0)" } ?? "")). Usually this is a Wi-Fi sign-in page; otherwise the network is tampering with traffic.",
            severity: .warning,
            recommendation: "Complete or close the Wi-Fi sign-in page, then scan again. If this persists, use a VPN or another network.")
    }
}
