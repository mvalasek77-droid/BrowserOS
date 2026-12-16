import XCTest
import Foundation
@testable import AIShield

/// Each saved key must drive its own provider: the right endpoint, that provider's key and the
/// saved model, with Claude Fable on the max-rigor profile. Runs a full investigation per
/// provider against a stub server (no network, disposable Keychain accounts).
final class EngineRoutingTests: XCTestCase {
    private struct Expected {
        let host: String
        let pathSuffix: String
        let keyHeader: String
        let keyPrefix: String
    }

    private let expectations: [AIProviderKind: Expected] = [
        .anthropic: Expected(host: "api.anthropic.com", pathSuffix: "/v1/messages", keyHeader: "x-api-key", keyPrefix: ""),
        .fable: Expected(host: "api.anthropic.com", pathSuffix: "/v1/messages", keyHeader: "x-api-key", keyPrefix: ""),
        .openai: Expected(host: "api.openai.com", pathSuffix: "/v1/chat/completions", keyHeader: "Authorization", keyPrefix: "Bearer "),
        .gemini: Expected(host: "generativelanguage.googleapis.com", pathSuffix: ":generateContent", keyHeader: "x-goog-api-key", keyPrefix: ""),
        .grok: Expected(host: "api.x.ai", pathSuffix: "/v1/chat/completions", keyHeader: "Authorization", keyPrefix: "Bearer "),
        .apex: Expected(host: "apex.example.invalid", pathSuffix: "/v1/chat/completions", keyHeader: "Authorization", keyPrefix: "Bearer "),
    ]

    @MainActor
    func testEachProviderKeyRunsItsOwnModelAndEndpoint() async throws {
        let name = "EngineRoutingTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let prefix = name + "."
        let saved = HTTPJSON.session
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RoutingStub.self]
        HTTPJSON.session = URLSession(configuration: config)
        defer {
            HTTPJSON.session = saved
            for p in AIProviderKind.allCases where p.requiresKey { KeychainStore.delete(prefix + p.rawValue) }
            defaults.removePersistentDomain(forName: name)
        }
        let settings = AISettings(providerDefaults: defaults, keyPrefix: prefix)

        var keys: [AIProviderKind: String] = [:]
        // Claude before Fable, which reuses its key.
        let order = [AIProviderKind.anthropic] + AIProviderKind.allCases.filter { $0.requiresKey && $0 != .anthropic }
        for p in order {
            // Fable shares the Anthropic key, as in the app.
            let key = p == .fable ? keys[.anthropic]! : "key-\(p.rawValue)-\(UUID().uuidString)"
            keys[p] = key
            try settings.configure(p, key: p == .fable ? "" : key,
                                   model: p.requiresBaseURL ? "apex-test-model" : p.defaultModel,
                                   baseURL: p.requiresBaseURL ? "https://apex.example.invalid/v1" : p.defaultBaseURL,
                                   consent: true)
        }

        for p in AIProviderKind.allCases where p.requiresKey {
            RoutingStub.reset()
            let engine = try XCTUnwrap(settings.buildEngine(for: p), "\(p.displayName) has no engine")
            let toolbox = InvestigatorToolbox(historySummary: { "" }, report: { _ in })
            let report = try await engine.investigate(system: "system", prompt: "case", toolbox: toolbox)
            XCTAssertEqual(report, "VERDICT: Likely scam", p.displayName)

            let request = try XCTUnwrap(RoutingStub.requests.first, "\(p.displayName) sent nothing")
            let expected = try XCTUnwrap(expectations[p])
            XCTAssertEqual(request.host, expected.host, p.displayName)
            XCTAssertTrue(request.path.hasSuffix(expected.pathSuffix), "\(p.displayName): \(request.path)")
            XCTAssertEqual(request.headers[expected.keyHeader], expected.keyPrefix + keys[p]!, "\(p.displayName) used another key")
            let model = p.requiresBaseURL ? "apex-test-model" : p.defaultModel
            if p == .gemini {
                XCTAssertTrue(request.path.contains("/models/\(model):"), "\(p.displayName) model: \(request.path)")
            } else {
                XCTAssertEqual(request.body["model"] as? String, model, p.displayName)
            }
            // No other provider's key travels with the request.
            for (other, otherKey) in keys where other != p && otherKey != keys[p] {
                XCTAssertFalse(request.headers.values.contains { $0.contains(otherKey) }, "\(p.displayName) carried \(other.displayName)'s key")
            }
            switch p {
            case .fable:
                XCTAssertEqual((request.body["output_config"] as? [String: Any])?["effort"] as? String, "high")
                XCTAssertEqual(request.body["max_tokens"] as? Int, 32_000)
            case .anthropic:
                XCTAssertEqual((request.body["output_config"] as? [String: Any])?["effort"] as? String, "medium")
                XCTAssertEqual(request.body["max_tokens"] as? Int, 16_000)
            default:
                break
            }
        }
    }
}

final class AnsweredByTests: XCTestCase {
    func testFallbackModelIsFlaggedButDatedVersionsAreNot() {
        var r = InvestigationReport(body: "b", provider: .fable)
        r.requestedModel = "claude-fable-5-2"
        r.answeredBy = "claude-fable-5-2"
        XCTAssertFalse(r.answeredByFallback)
        r.answeredBy = "claude-fable-5-2-20261101"
        XCTAssertFalse(r.answeredByFallback)
        r.answeredBy = "claude-opus-5-5"
        XCTAssertTrue(r.answeredByFallback)
        r.answeredBy = nil
        XCTAssertFalse(r.answeredByFallback)
    }

    func testAnthropicEngineReportsTheAnsweringModel() async throws {
        let saved = HTTPJSON.session
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RoutingStub.self]
        HTTPJSON.session = URLSession(configuration: config)
        defer { HTTPJSON.session = saved }
        let engine = AnthropicEngine(apiKey: "k", model: "claude-opus-5-5", profile: .standard)
        let toolbox = InvestigatorToolbox(historySummary: { "" }, report: { _ in })
        _ = try await engine.investigate(system: "s", prompt: "p", toolbox: toolbox)
        XCTAssertEqual(toolbox.reportedModel, "claude-opus-5-5")
    }
}

/// Records each request and answers with a one-turn final report in the provider's format.
private final class RoutingStub: URLProtocol {
    struct Seen {
        let host: String
        let path: String
        let headers: [String: String]
        let body: [String: Any]
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen: [Seen] = []
    static var requests: [Seen] { lock.withLock { seen } }
    static func reset() { lock.withLock { seen = [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let client else { return }
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(contentsOf: buffer.prefix(count))
            }
        }
        let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let headers = request.allHTTPHeaderFields ?? [:]
        Self.lock.withLock { Self.seen.append(Seen(host: url.host ?? "", path: url.path, headers: headers, body: body)) }

        let reply: String
        switch url.host {
        case "api.anthropic.com":
            reply = #"{"type":"message","model":"\#(body["model"] as? String ?? "")","stop_reason":"end_turn","content":[{"type":"text","text":"VERDICT: Likely scam"}],"usage":{"input_tokens":10,"output_tokens":5}}"#
        case "generativelanguage.googleapis.com":
            reply = #"{"candidates":[{"content":{"role":"model","parts":[{"text":"VERDICT: Likely scam"}]},"finishReason":"STOP"}]}"#
        default:
            reply = #"{"choices":[{"message":{"role":"assistant","content":"VERDICT: Likely scam"},"finish_reason":"stop"}]}"#
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: Data(reply.utf8))
        client.urlProtocolDidFinishLoading(self)
    }
}
