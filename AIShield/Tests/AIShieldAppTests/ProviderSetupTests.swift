import XCTest
import Foundation
@testable import AIShield

/// Exercise the real Keychain using unique disposable accounts, never a user's provider account.
final class ProviderSetupTests: XCTestCase {
    @MainActor
    private func withSettings(_ run: (AISettings, AISettings, UserDefaults) throws -> Void) throws {
        let name = "ProviderSetupTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let prefix = name + "."
        defer {
            for p in AIProviderKind.allCases where p.requiresKey {
                KeychainStore.delete(prefix + p.rawValue)
            }
            defaults.removePersistentDomain(forName: name)
        }
        try run(AISettings(providerDefaults: defaults, keyPrefix: prefix),
                AISettings(providerDefaults: defaults, keyPrefix: prefix), defaults)
    }

    @MainActor
    func testCloudProviderKeysPersistSeparatelyAndStayOutOfDefaults() async throws {
        try withSettings { first, reopened, defaults in
            for p in AIProviderKind.allCases where p.requiresKey && p != .fable {
                let value = UUID().uuidString
                let endpoint = p.requiresBaseURL ? "https://example.invalid/v1" : p.defaultBaseURL
                let model = p.requiresBaseURL ? "test-model" : p.defaultModel
                XCTAssertFalse(first.hasKey(p))
                try first.configure(p, key: " \(value)\n", model: model, baseURL: endpoint, consent: true)
                XCTAssertTrue(reopened.apiKey(p) == value)
                XCTAssertTrue(reopened.hasConsent(p))
                XCTAssertEqual(reopened.model(p), model)
                XCTAssertEqual(reopened.baseURL(p), endpoint)
                XCTAssertFalse(defaults.dictionaryRepresentation().values.contains { ($0 as? String) == value })
                for other in AIProviderKind.allCases where other.requiresKey && other != p && other != .fable {
                    XCTAssertFalse(reopened.apiKey(other) == value)
                }
            }
            XCTAssertTrue(reopened.apiKey(.fable) == reopened.apiKey(.anthropic))
            XCTAssertFalse(reopened.hasConsent(.fable))
            XCTAssertFalse(reopened.configuredProviders.contains(.fable))
            try reopened.configure(.fable, key: "", model: AIProviderKind.fable.defaultModel, baseURL: "", consent: true)
            XCTAssertEqual(first.configuredProviders.count, 6)
        }
    }

    @MainActor
    func testBlankEditKeepsExistingKeyAndReplacementUpdatesIt() async throws {
        try withSettings { first, reopened, _ in
            let value = UUID().uuidString
            try first.configure(.openai, key: value, model: "one", baseURL: "", consent: true)
            try reopened.configure(.openai, key: "", model: " two\n", baseURL: "", consent: true)
            XCTAssertTrue(first.apiKey(.openai) == value)
            XCTAssertEqual(first.model(.openai), "two")
            let replacement = UUID().uuidString
            try first.configure(.openai, key: replacement, model: "three", baseURL: "", consent: true)
            XCTAssertTrue(reopened.apiKey(.openai) == replacement)
        }
    }

    @MainActor
    func testInvalidSetupNeverReportsSuccessOrChangesExistingSettings() async throws {
        try withSettings { first, reopened, _ in
            for bad in ["", "  \n", "a b", "a\nb"] {
                XCTAssertThrowsError(try first.configure(.gemini, key: bad, model: "m", baseURL: "", consent: true))
            }
            XCTAssertEqual(first.revision, 0)
            XCTAssertFalse(reopened.hasKey(.gemini))
            XCTAssertFalse(reopened.hasConsent(.gemini))
            let value = UUID().uuidString
            try first.configure(.apex, key: value, model: "m", baseURL: "https://example.invalid", consent: true)
            for (model, url) in [(" ", "https://example.invalid"), ("m", "https://"), ("m", "http://example.invalid")] {
                XCTAssertThrowsError(try first.configure(.apex, key: UUID().uuidString, model: model, baseURL: url, consent: false))
            }
            XCTAssertEqual(first.revision, 1)
            XCTAssertTrue(reopened.apiKey(.apex) == value)
            XCTAssertTrue(reopened.hasConsent(.apex))
        }
    }

    func testEveryProviderUsesOnlyTheFixedPromptAndRecognizesAValidReply() async throws {
        let session = stubSession()
        defer { session.invalidateAndCancel() }
        for p in AIProviderKind.allCases where p.requiresKey {
            let result = await KeyTester.test(p, key: UUID().uuidString, model: "fixture",
                                              baseURL: p.requiresBaseURL ? "https://example.invalid/v1" : p.defaultBaseURL,
                                              session: session)
            XCTAssertEqual(result.outcome, .works, p.displayName)
        }
    }

    /// Fable thinks before answering; a reply that is only thinking still proves the key works.
    func testFableThinkingOnlyReplyCountsAsWorking() async {
        let session = stubSession()
        defer { session.invalidateAndCancel() }
        let result = await KeyTester.test(.fable, key: UUID().uuidString, model: "thinking-only", baseURL: "", session: session)
        XCTAssertEqual(result.outcome, .works)
    }

    func testErrorResponsesAndHTMLDoNotValidateOrRevealTheKey() async {
        let session = stubSession()
        defer { session.invalidateAndCancel() }
        let value = UUID().uuidString
        for model in ["bad-key", "html", "empty", "missing", "unexpected"] {
            let result = await KeyTester.test(.openai, key: value, model: model,
                                              baseURL: AIProviderKind.openai.defaultBaseURL, session: session)
            XCTAssertFalse(result.outcome.isSuccess)
            XCTAssertFalse(result.message.contains(value))
            if model == "bad-key" { XCTAssertEqual(result.outcome, .keyRejected) }
        }
    }

    private func stubSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ProviderStub.self]
        return URLSession(configuration: config)
    }
}

/// Intercept every request in this session before any network access.
private final class ProviderStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let client else { return }
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 1024)
            while true {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(contentsOf: buffer.prefix(count))
            }
        }
        let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let model = payload?["model"] as? String ?? ""
        let auth = request.value(forHTTPHeaderField: "Authorization") ?? ""
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(url.scheme, "https")
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains(KeyTest.prompt))
        XCTAssertNil(payload?["tools"])
        var status = 200
        var reply: String
        switch url.host {
        case "api.anthropic.com":
            XCTAssertNotNil(request.value(forHTTPHeaderField: "x-api-key"))
            // Room for Fable's always-on thinking, at low effort.
            XCTAssertEqual(payload?["max_tokens"] as? Int, 256)
            XCTAssertEqual((payload?["output_config"] as? [String: Any])?["effort"] as? String, "low")
            reply = model == "thinking-only"
                ? #"{"type":"message","content":[{"type":"thinking","thinking":""}],"stop_reason":"max_tokens"}"#
                : #"{"content":[{"type":"text","text":"OK"}]}"#
        case "generativelanguage.googleapis.com":
            XCTAssertNotNil(request.value(forHTTPHeaderField: "x-goog-api-key"))
            XCTAssertTrue(url.path.hasSuffix("fixture:generateContent"))
            reply = #"{"candidates":[{"content":{"parts":[{"text":"OK"}]}}]}"#
        default:
            XCTAssertTrue(["api.openai.com", "api.x.ai", "example.invalid"].contains(url.host ?? ""))
            XCTAssertTrue(auth.hasPrefix("Bearer "))
            XCTAssertEqual(url.path, "/v1/chat/completions")
            let field = url.host == "api.openai.com" ? "max_completion_tokens" : "max_tokens"
            XCTAssertEqual(payload?[field] as? Int, 16)
            reply = #"{"choices":[{"message":{"content":"OK"}}]}"#
        }
        if model == "bad-key" { status = 401; reply = "{}" }
        if model == "html" { reply = "<html>Sign in</html>" }
        if model == "empty" { reply = "" }
        if model == "missing" { reply = #"{"choices":[]}"# }
        if model == "unexpected" { status = 400; reply = "{\"error\":\"\(auth)\"}" }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: Data(reply.utf8))
        client.urlProtocolDidFinishLoading(self)
    }
}
