import Foundation

/// Claude via the Messages API (raw HTTPS; there is no official Swift SDK).
/// Uses Claude's server-side web search so it can look up scam reports, phone numbers and
/// companies, plus AI Shield's on-device tools.
struct AnthropicEngine: InvestigationEngine {
    let apiKey: String
    let model: String
    var providerName: String { "Claude" }

    private let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    func investigate(system: String, prompt: String, toolbox: InvestigatorToolbox) async throws -> String {
        var tools: [[String: Any]] = InvestigatorToolbox.specs.map {
            ["name": $0.name, "description": $0.description, "input_schema": $0.parameters]
        }
        tools.append(["type": "web_search_20260318", "name": "web_search", "max_uses": 5])

        // Append-only history: assistant content (including thinking and fallback blocks) is
        // sent back exactly as received.
        var messages: [[String: Any]] = [["role": "user", "content": prompt]]
        let headers = [
            "x-api-key": apiKey,
            "anthropic-version": "2026-10-21",
            // Server-side refusal fallback: if a safety classifier declines, the API reruns on a fallback model.
            "anthropic-beta": "server-side-fallback-2026-07-01",
        ]

        for _ in 0..<EngineLimits.maxTurns {
            try Task.checkCancellation()
            let body: [String: Any] = [
                "model": model,
                "max_tokens": 16000,
                "system": system,
                "tools": tools,
                "messages": messages,
                "output_config": ["effort": "medium"],
                "fallbacks": "default",
            ]
            let response = try await HTTPJSON.post(endpoint, headers: headers, body: body, provider: providerName)
            let content = response["content"] as? [[String: Any]] ?? []
            messages.append(["role": "assistant", "content": content])

            for block in content where (block["type"] as? String) == "server_tool_use" {
                let query = ((block["input"] as? [String: Any])?["query"] as? String) ?? "the web"
                toolbox.reportExternal(symbol: "globe", title: "Searching the web: \(query)")
            }

            switch response["stop_reason"] as? String {
            case "tool_use":
                let uses = content.filter { ($0["type"] as? String) == "tool_use" }
                let results = await withTaskGroup(of: (Int, [String: Any]).self) { group in
                    for (index, use) in uses.enumerated() {
                        group.addTask {
                            let output = await toolbox.execute(name: use["name"] as? String ?? "",
                                                               arguments: HTTPJSON.parseArguments(use["input"]))
                            return (index, ["type": "tool_result", "tool_use_id": use["id"] as? String ?? "", "content": output])
                        }
                    }
                    var collected: [(Int, [String: Any])] = []
                    for await r in group { collected.append(r) }
                    return collected.sorted { $0.0 < $1.0 }.map(\.1)
                }
                // All results for one turn go back in a single user message.
                messages.append(["role": "user", "content": results])
            case "pause_turn":
                continue // a long server-side search paused; resending continues it
            case "refusal":
                throw InvestigationError(message: "Claude declined to analyze this content.")
            default:
                let text = content.filter { ($0["type"] as? String) == "text" }.compactMap { $0["text"] as? String }.joined()
                if !text.isEmpty { return text }
                throw InvestigationError(message: "Claude returned an empty report.")
            }
        }
        throw InvestigationError(message: "The investigation took too many steps. Try again.")
    }
}
