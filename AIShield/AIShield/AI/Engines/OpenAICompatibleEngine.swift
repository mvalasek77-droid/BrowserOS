import Foundation

/// Chat Completions-style APIs with tool calling: xAI Grok, and Apex AI or any compatible endpoint.
struct OpenAICompatibleEngine: InvestigationEngine {
    let providerName: String
    let baseURL: URL
    let apiKey: String
    let model: String

    func investigate(system: String, prompt: String, toolbox: InvestigatorToolbox) async throws -> String {
        let endpoint = baseURL.appendingPathComponent("chat/completions")
        let tools: [[String: Any]] = InvestigatorToolbox.specs.map {
            ["type": "function", "function": ["name": $0.name, "description": $0.description, "parameters": $0.parameters]]
        }
        var messages: [[String: Any]] = [
            ["role": "system", "content": system],
            ["role": "user", "content": prompt],
        ]

        for _ in 0..<EngineLimits.maxTurns {
            try Task.checkCancellation()
            let body: [String: Any] = ["model": model, "messages": messages, "tools": tools, "tool_choice": "auto"]
            let response = try await HTTPJSON.post(endpoint, headers: ["Authorization": "Bearer \(apiKey)"], body: body, provider: providerName)
            toolbox.reportModel(response["model"] as? String)
            guard let choice = (response["choices"] as? [[String: Any]])?.first,
                  let message = choice["message"] as? [String: Any] else {
                throw InvestigationError(message: "\(providerName) returned an empty response.")
            }
            messages.append(message)
            let calls = message["tool_calls"] as? [[String: Any]] ?? []

            if calls.isEmpty {
                if let text = message["content"] as? String, !text.isEmpty { return text }
                if (choice["finish_reason"] as? String) == "content_filter" {
                    throw InvestigationError(message: "\(providerName) declined to analyze this content.")
                }
                throw InvestigationError(message: "\(providerName) returned an empty report.")
            }

            for call in calls {
                let function = call["function"] as? [String: Any] ?? [:]
                let output = await toolbox.execute(name: function["name"] as? String ?? "",
                                                   arguments: HTTPJSON.parseArguments(function["arguments"]))
                messages.append(["role": "tool", "tool_call_id": call["id"] as? String ?? "", "content": output])
            }
        }
        throw InvestigationError(message: "The investigation took too many steps. Try again.")
    }
}
