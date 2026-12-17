import Foundation

/// Checks an AI key with the smallest possible request: a fixed one-line prompt, a few output
/// tokens, no tools. Costs a tiny fraction of a cent, sends nothing about the customer, and
/// doesn't need the key to be saved first.
enum KeyTester {
    struct Result: Equatable, Sendable {
        let outcome: KeyTestOutcome
        let message: String
    }

    static func test(_ provider: AIProviderKind, key: String, model: String, baseURL: String,
                     session: URLSession = session) async -> Result {
        let name = provider.companyName
        guard let request = request(provider, key: key, model: model, baseURL: baseURL) else {
            return Result(outcome: .other(0, "the endpoint address isn't valid"),
                          message: "That endpoint address isn't valid. It should start with https://")
        }
        let start = Date()
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            let outcome = classifyResponse(provider, status: status, body: body)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            return Result(outcome: outcome, message: KeyTest.message(outcome, provider: name, model: model, milliseconds: ms))
        } catch {
            let outcome = KeyTestOutcome.unreachable(error.localizedDescription)
            return Result(outcome: outcome, message: KeyTest.message(outcome, provider: name, model: model, milliseconds: 0))
        }
    }

    /// A proxy login page or an empty 2xx response cannot confirm a key.
    private static func classifyResponse(_ provider: AIProviderKind, status: Int, body: [String: Any]) -> KeyTestOutcome {
        if (200..<300).contains(status) {
            let field: String
            switch provider {
            case .apple: return .other(0, "")
            case .anthropic, .fable: field = "content"
            case .gemini: field = "candidates"
            case .grok, .openai, .apex: field = "choices"
            }
            // Anthropic's 200 with a message object proves the key, model and billing even when the
            // reply holds only thinking (or nothing) because the token limit was reached.
            if (provider == .anthropic || provider == .fable), body["error"] == nil, body["type"] as? String == "message" {
                return KeyTest.classify(status: status, body: body)
            }
            guard body["error"] == nil, let replies = body[field] as? [[String: Any]], !replies.isEmpty else {
                return .other(status, "Unexpected response. The key could not be verified.")
            }
        }
        let classification = KeyTest.classify(status: status, body: body)
        // Provider diagnostics sometimes echo credentials. Never display the raw body.
        if case .other = classification { return .other(status, "") }
        return classification
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    private static func request(_ provider: AIProviderKind, key: String, model: String, baseURL: String) -> URLRequest? {
        let url: URL?
        var headers: [String: String] = [:]
        let body: [String: Any]
        switch provider {
        case .apple:
            return nil
        case .anthropic, .fable:
            url = URL(string: "https://api.anthropic.com/v1/messages")
            headers = ["x-api-key": key, "anthropic-version": "2026-10-21"]
            // Fable (and newer Claude models) always think first: 16 tokens can be spent before any
            // reply text, which the check then took for a failure although the key worked.
            // Low effort and room for a short thought keep the test to a fraction of a cent.
            body = ["model": model, "max_tokens": 256, "output_config": ["effort": "low"],
                    "messages": [["role": "user", "content": KeyTest.prompt]]]
        case .gemini:
            url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")
            headers = ["x-goog-api-key": key]
            body = ["contents": [["parts": [["text": KeyTest.prompt]]]], "generationConfig": ["maxOutputTokens": 16]]
        case .openai, .grok, .apex:
            guard let base = URL(string: baseURL), base.scheme?.lowercased() == "https",
                  base.host?.isEmpty == false else { return nil }
            url = base.appendingPathComponent("chat/completions")
            headers = ["Authorization": "Bearer \(key)"]
            // OpenAI's current models reject max_tokens and take max_completion_tokens instead.
            let limitKey = provider == .openai ? "max_completion_tokens" : "max_tokens"
            body = ["model": model, limitKey: 16, "messages": [["role": "user", "content": KeyTest.prompt]]]
        }
        guard let url, let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.httpBody = data
        return request
    }
}
