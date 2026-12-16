import Foundation

/// Claude via the Messages API (raw HTTPS; there is no official Swift SDK).
///
/// Two profiles:
/// - `.standard`: Claude Opus with web search; balanced effort.
/// - `.maxRigor`: Claude Fable, larger tool/turn budgets, an estimated-spend cap, and a
///   rigor protocol in the system prompt (set by the Investigator).
///
/// History is append-only: assistant content (thinking, fallback and server-tool blocks
/// included) is sent back exactly as received, which preserved thinking requires.
struct AnthropicEngine: InvestigationEngine {
    enum Profile: Sendable {
        case standard
        case maxRigor(costCapUSD: Double)
    }

    let apiKey: String
    let model: String
    let profile: Profile

    var providerName: String {
        if case .maxRigor = profile { return "Claude Fable" }
        return "Claude"
    }

    private let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    private var maxTurns: Int { if case .maxRigor = profile { return 30 } else { return EngineLimits.maxTurns } }
    private var webSearchUses: Int { if case .maxRigor = profile { return 15 } else { return 8 } }
    private var maxTokens: Int { if case .maxRigor = profile { return 32_000 } else { return 16_000 } }
    private var costCap: Double? { if case .maxRigor(let cap) = profile { return cap } else { return nil } }

    func investigate(system: String, prompt: String, toolbox: InvestigatorToolbox) async throws -> String {
        var tools: [[String: Any]] = InvestigatorToolbox.specs.map {
            ["name": $0.name, "description": $0.description, "input_schema": $0.parameters]
        }
        tools.append(["type": "web_search_20260318", "name": "web_search", "max_uses": webSearchUses])

        var messages: [[String: Any]] = [["role": "user", "content": prompt]]
        let headers = [
            "x-api-key": apiKey,
            "anthropic-version": "2026-10-21",
            // Server-side refusal fallback: if a safety classifier declines, the API reruns on a fallback model.
            "anthropic-beta": "server-side-fallback-2026-07-01",
        ]
        var meter = CostMeter()
        var wrapUp = false

        for _ in 0..<maxTurns {
            try Task.checkCancellation()
            var body: [String: Any] = [
                "model": model,
                "max_tokens": maxTokens,
                "system": system,
                "tools": tools,
                "messages": messages,
                // Each turn resends the growing history; caching bills repeats at the cache-read rate.
                "cache_control": ["type": "ephemeral"],
                "output_config": ["effort": costCap == nil ? "medium" : "high"],
                "fallbacks": "default",
            ]
            if wrapUp { body["tool_choice"] = ["type": "none"] }

            let response = try await HTTPJSON.post(endpoint, headers: headers, body: body, provider: providerName)
            meter.add(usage: response["usage"] as? [String: Any], model: (response["model"] as? String) ?? model)
            toolbox.reportCost(meter.estimatedUSD)
            toolbox.reportModel(response["model"] as? String)

            let content = response["content"] as? [[String: Any]] ?? []
            messages.append(["role": "assistant", "content": content])

            for block in content where (block["type"] as? String) == "server_tool_use" {
                let query = ((block["input"] as? [String: Any])?["query"] as? String) ?? "the web"
                toolbox.reportExternal(symbol: "globe", title: "Searching the web: \(query)")
            }

            switch response["stop_reason"] as? String {
            case "tool_use":
                let uses = content.filter { ($0["type"] as? String) == "tool_use" }
                var results = await withTaskGroup(of: (Int, [String: Any]).self) { group in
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
                if let cap = costCap, meter.estimatedUSD >= cap * 0.85, !wrapUp {
                    wrapUp = true
                    toolbox.reportExternal(symbol: "dollarsign.circle", title: "Spending cap nearly reached, writing the report")
                    results.append(["type": "text", "text": "Your spending cap is nearly reached. Stop investigating and write the final report now from the evidence gathered, listing anything you could not verify."])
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

/// Estimates what an investigation costs on the customer's Anthropic account from the
/// usage the API reports. Rates are list prices per million tokens (USD) and may change;
/// the customer's Anthropic console is the source of truth.
struct CostMeter {
    struct Rates { let input, output, cacheWrite, cacheRead: Double }

    static func rates(for model: String) -> Rates {
        let fable = Rates(input: 8, output: 40, cacheWrite: 10, cacheRead: 0.20)
        if model.hasPrefix("claude-opus-5-5") { return Rates(input: 4, output: 20, cacheWrite: 5, cacheRead: 0.20) }
        // Fable, and any model without a known rate (e.g. a customer-edited model ID or a
        // server-side fallback): assume Fable's rates so the cap errs on the safe side.
        return fable
    }

    static let webSearchUSD = 0.01 // $10 per 1,000 searches

    private(set) var estimatedUSD: Double = 0

    mutating func add(usage: [String: Any]?, model: String) {
        guard let usage else { return }
        func n(_ key: String) -> Double { (usage[key] as? NSNumber)?.doubleValue ?? 0 }
        let r = Self.rates(for: model)
        estimatedUSD += (n("input_tokens") * r.input + n("output_tokens") * r.output
                         + n("cache_creation_input_tokens") * r.cacheWrite + n("cache_read_input_tokens") * r.cacheRead) / 1_000_000
        let searches = ((usage["server_tool_use"] as? [String: Any])?["web_search_requests"] as? NSNumber)?.doubleValue ?? 0
        estimatedUSD += searches * Self.webSearchUSD
    }
}
