import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Availability of the on-device model, independent of OS version so the rest of the app can ask.
enum AppleIntelligence {
    enum Availability: Equatable {
        case available
        case unsupportedOS
        case deviceNotEligible
        case notEnabled
        case modelNotReady
        case unavailable

        var explanation: String {
            switch self {
            case .available: return "Ready. Runs privately on this iPhone."
            case .unsupportedOS: return "Requires iOS 26 or later."
            case .deviceNotEligible: return "This iPhone doesn't support Apple Intelligence. Add a cloud AI key for AI investigations."
            case .notEnabled: return "Turn on Apple Intelligence in Settings > Apple Intelligence & Siri."
            case .modelNotReady: return "Apple Intelligence is still downloading. Try again later."
            case .unavailable: return "Apple Intelligence is unavailable right now."
            }
        }
    }

    static var availability: Availability {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(let reason):
                switch reason {
                case .deviceNotEligible: return .deviceNotEligible
                case .appleIntelligenceNotEnabled: return .notEnabled
                case .modelNotReady: return .modelNotReady
                @unknown default: return .unavailable
                }
            }
        }
        #endif
        return .unsupportedOS
    }

    static func makeEngine() -> InvestigationEngine? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), availability == .available {
            return AppleIntelligenceEngine()
        }
        #endif
        return nil
    }
}

#if canImport(FoundationModels)

/// On-device investigation with Apple's Foundation Models framework. The model calls the same
/// on-device tools as the cloud engines; nothing leaves the phone.
@available(iOS 26.0, *)
struct AppleIntelligenceEngine: InvestigationEngine {
    var providerName: String { "Apple Intelligence" }

    func investigate(system: String, prompt: String, toolbox: InvestigatorToolbox) async throws -> String {
        let session = LanguageModelSession(
            tools: [AttackerPlaybookTool(toolbox: toolbox),
                    InspectLinkTool(toolbox: toolbox), SecurityScanTool(toolbox: toolbox),
                    AnalyzeTextTool(toolbox: toolbox), ScanHistoryTool(toolbox: toolbox),
                    DNSDeepDiveTool(toolbox: toolbox)],
            instructions: system)
        do {
            return try await session.respond(to: prompt).content
        } catch let error as LanguageModelSession.GenerationError {
            switch error {
            case .exceededContextWindowSize:
                throw InvestigationError(message: "This case is too long for the on-device model. Shorten the message, or add a cloud AI key for Ultra Protection.")
            case .guardrailViolation:
                throw InvestigationError(message: "Apple Intelligence declined to analyze this content.")
            default:
                throw InvestigationError(message: "Apple Intelligence couldn't finish: \(error.localizedDescription)")
            }
        }
    }
}

@available(iOS 26.0, *)
private struct InspectLinkTool: Tool {
    let toolbox: InvestigatorToolbox
    let name = "inspect_link"
    let description = "Investigate a link or domain without opening it: phishing heuristics, domain age, DNS and HTTPS certificate."

    @Generable
    struct Arguments {
        @Guide(description: "A full link or bare domain, for example paypa1.com")
        var target: String
    }

    func call(arguments: Arguments) async throws -> String {
        await toolbox.execute(name: name, arguments: ["target": arguments.target])
    }
}

@available(iOS 26.0, *)
private struct SecurityScanTool: Tool {
    let toolbox: InvestigatorToolbox
    let name = "run_security_scan"
    let description = "Run AI Shield's network or device detectors now and return any problems."

    @Generable
    enum Scope {
        case network, device, all
    }

    @Generable
    struct Arguments {
        @Guide(description: "network: interception, DNS spoofing, proxies. device: jailbreak, injected code. all: both.")
        var scope: Scope
    }

    func call(arguments: Arguments) async throws -> String {
        await toolbox.execute(name: name, arguments: ["scope": "\(arguments.scope)"])
    }
}

@available(iOS 26.0, *)
private struct AnalyzeTextTool: Tool {
    let toolbox: InvestigatorToolbox
    let name = "analyze_text"
    let description = "Score text for scam patterns such as urgency, payment or code requests and impersonation."

    @Generable
    struct Arguments {
        @Guide(description: "The text to score")
        var text: String
    }

    func call(arguments: Arguments) async throws -> String {
        await toolbox.execute(name: name, arguments: ["text": arguments.text])
    }
}

@available(iOS 26.0, *)
private struct AttackerPlaybookTool: Tool {
    let toolbox: InvestigatorToolbox
    let name = "attacker_playbook"
    let description = "Think like the attacker: the attack paths a criminal would likely use here, the traces each leaves and how to hunt for them. Call this first."

    @Generable
    enum Focus {
        case message, network, device, account, all
    }

    @Generable
    struct Arguments {
        @Guide(description: "Where the attack most likely is")
        var focus: Focus
        @Guide(description: "Key words from the case: brands, payment methods, requests, finding names")
        var clues: String
    }

    func call(arguments: Arguments) async throws -> String {
        await toolbox.execute(name: name, arguments: ["focus": "\(arguments.focus)", "clues": arguments.clues])
    }
}

@available(iOS 26.0, *)
private struct DNSDeepDiveTool: Tool {
    let toolbox: InvestigatorToolbox
    let name = "dns_deep_dive"
    let description = "Deep dive into this phone's DNS: who answers lookups, whether other DNS services are reachable, and whether answers are honest. Use when a DNS finding is involved."

    @Generable
    struct Arguments {
        @Guide(description: "Why you are running it, in a few words")
        var reason: String
    }

    func call(arguments: Arguments) async throws -> String {
        await toolbox.execute(name: name, arguments: ["reason": arguments.reason])
    }
}

@available(iOS 26.0, *)
private struct ScanHistoryTool: Tool {
    let toolbox: InvestigatorToolbox
    let name = "get_scan_history"
    let description = "Summaries of recent scans, to tell whether a problem is new or recurring."

    @Generable
    struct Arguments {
        @Guide(description: "How many recent scans to include", .range(1...10))
        var limit: Int
    }

    func call(arguments: Arguments) async throws -> String {
        await toolbox.execute(name: name, arguments: ["limit": arguments.limit])
    }
}

#endif
