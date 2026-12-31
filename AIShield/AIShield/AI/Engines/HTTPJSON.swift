import Foundation

/// Minimal JSON-over-HTTPS client for the cloud engines, with errors customers can understand.
enum HTTPJSON {
    /// A `var` only so tests can route requests to a stub; the app never replaces it.
    static var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        // Max-rigor turns think at length and may run several web searches server-side
        // before the first byte comes back, so allow long silences.
        config.timeoutIntervalForRequest = 600
        config.timeoutIntervalForResource = 900
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    static func post(_ url: URL, headers: [String: String], body: [String: Any], provider: String) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw InvestigationError(message: "Couldn't reach \(provider): \(error.localizedDescription)")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (200..<300).contains(status) else {
            throw InvestigationError(message: describe(status: status, json: json, provider: provider))
        }
        return json
    }

    private static func describe(status: Int, json: [String: Any], provider: String) -> String {
        let detail = ((json["error"] as? [String: Any])?["message"] as? String) ?? (json["error"] as? String) ?? ""
        switch status {
        case 401, 403: return "\(provider) rejected the API key. Check it in Settings > AI Investigator."
        case 404: return "\(provider) doesn't recognize the model or endpoint. Check the model ID in Settings. \(detail)"
        case 429: return "\(provider) rate limit or quota reached. Try again shortly."
        case 500...599: return "\(provider) is having problems right now (\(status)). Try again shortly."
        default: return "\(provider) error \(status). \(detail)"
        }
    }

    static func parseArguments(_ raw: Any?) -> [String: Any] {
        if let dict = raw as? [String: Any] { return dict }
        if let text = raw as? String, let data = text.data(using: .utf8),
           let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] { return dict }
        return [:]
    }
}

enum EngineLimits {
    /// Model turns per investigation; each may contain several tool calls.
    static let maxTurns = 14
}
