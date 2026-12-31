import Foundation

/// Gemini via the Generative Language API with function calling.
struct GeminiEngine: InvestigationEngine {
    let apiKey: String
    let model: String
    var providerName: String { "Gemini" }

    func investigate(system: String, prompt: String, toolbox: InvestigatorToolbox) async throws -> String {
        guard let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent") else {
            throw InvestigationError(message: "Invalid Gemini model ID.")
        }
        let declarations: [[String: Any]] = InvestigatorToolbox.specs.map {
            ["name": $0.name, "description": $0.description, "parameters": $0.parameters]
        }
        var contents: [[String: Any]] = [["role": "user", "parts": [["text": prompt]]]]

        for _ in 0..<EngineLimits.maxTurns {
            try Task.checkCancellation()
            let body: [String: Any] = [
                "systemInstruction": ["parts": [["text": system]]],
                "contents": contents,
                "tools": [["functionDeclarations": declarations]],
            ]
            let response = try await HTTPJSON.post(endpoint, headers: ["x-goog-api-key": apiKey], body: body, provider: providerName)
            toolbox.reportModel(response["modelVersion"] as? String)
            guard let candidate = (response["candidates"] as? [[String: Any]])?.first else {
                throw InvestigationError(message: "Gemini declined to analyze this content.")
            }
            if let reason = candidate["finishReason"] as? String, ["SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST"].contains(reason) {
                throw InvestigationError(message: "Gemini declined to analyze this content.")
            }
            guard let content = candidate["content"] as? [String: Any] else {
                throw InvestigationError(message: "Gemini returned an empty response.")
            }
            // Model turns are echoed back unchanged (they can carry thought signatures).
            contents.append(content)
            let parts = content["parts"] as? [[String: Any]] ?? []
            let calls = parts.compactMap { $0["functionCall"] as? [String: Any] }

            if calls.isEmpty {
                let text = parts.compactMap { $0["text"] as? String }.joined()
                if !text.isEmpty { return text }
                throw InvestigationError(message: "Gemini returned an empty report.")
            }

            var responses: [[String: Any]] = []
            for call in calls {
                let name = call["name"] as? String ?? ""
                let output = await toolbox.execute(name: name, arguments: HTTPJSON.parseArguments(call["args"]))
                var fr: [String: Any] = ["name": name, "response": ["result": output]]
                if let id = call["id"] { fr["id"] = id }
                responses.append(["functionResponse": fr])
            }
            contents.append(["role": "user", "parts": responses])
        }
        throw InvestigationError(message: "The investigation took too many steps. Try again.")
    }
}
