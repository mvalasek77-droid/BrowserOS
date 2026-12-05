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
        // Allowed over plain HTTP by an App Transport Security exception in Info.plist.
        let url = URL(string: "http://captive.apple.com/hotspot-detect.html")!
        guard let result = try? await session.data(from: url),
              let http = result.1 as? HTTPURLResponse else {
            return [Finding(id: Self.checkID, category: .network, title: "Injection check could not run",
                            detail: "The test page could not be fetched.", severity: .info)]
        }
        let body = String(decoding: result.0, as: UTF8.self)
        return [Self.evaluate(statusCode: http.statusCode, body: body, finalHost: http.url?.host)]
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
