import Foundation

/// Checks an AI key with the smallest possible request: a fixed one-line prompt, a few output
/// tokens, no tools. Costs a tiny fraction of a cent, sends nothing about the customer, and
/// doesn't need the key to be saved first.
enum KeyTester {
    struct Result: Equatable, Sendable {
        let outcome: KeyTestOutcome
        let message: String
    }

    static func test(_ provider: AIProviderKind, key: String, model: String, baseURL: String) async -> Result {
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
            let outcome = KeyTest.classify(status: status, body: body)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            return Result(outcome: outcome, message: KeyTest.message(outcome, provider: name, model: model, milliseconds: ms))
        } catch {
            let outcome = KeyTestOutcome.unreachable(error.localizedDescription)
            return Result(outcome: outcome, message: KeyTest.message(outcome, provider: name, model: model, milliseconds: 0))
        }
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
            body = ["model": model, "max_tokens": 16, "messages": [["role": "user", "content": KeyTest.prompt]]]
        case .gemini:
            url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")
            headers = ["x-goog-api-key": key]
            body = ["contents": [["parts": [["text": KeyTest.prompt]]]], "generationConfig": ["maxOutputTokens": 16]]
        case .openai, .grok, .apex:
            guard let base = URL(string: baseURL), base.scheme == "https" else { return nil }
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
