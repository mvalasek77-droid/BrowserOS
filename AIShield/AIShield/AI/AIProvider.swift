import Foundation
import SwiftUI

/// The AI models that can run investigations. Apple Intelligence is the default and runs
/// on-device; the others are "Ultra Protection" options that use the customer's own API key.
enum AIProviderKind: String, CaseIterable, Identifiable, Codable {
    case apple
    case fable
    case anthropic
    case openai
    case gemini
    case grok
    case apex

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .apple: return "Apple Intelligence"
        case .fable: return "Claude Fable (Max)"
        case .anthropic: return "Claude (Anthropic)"
        case .openai: return "ChatGPT (OpenAI)"
        case .gemini: return "Gemini (Google)"
        case .grok: return "Grok (xAI)"
        case .apex: return "Apex AI"
        }
    }

    var companyName: String {
        switch self {
        case .apple: return "Apple"
        case .anthropic, .fable: return "Anthropic"
        case .openai: return "OpenAI"
        case .gemini: return "Google"
        case .grok: return "xAI"
        case .apex: return "your Apex AI provider"
        }
    }

    var symbol: String {
        switch self {
        case .apple: return "apple.logo"
        case .fable: return "crown.fill"
        case .anthropic: return "sparkle"
        case .openai: return "circle.hexagongrid"
        case .gemini: return "diamond"
        case .grok: return "bolt"
        case .apex: return "server.rack"
        }
    }

    var tint: Color {
        switch self {
        case .apple: return .blue
        case .fable: return .purple
        case .anthropic: return .orange
        case .openai: return .green
        case .gemini: return .teal
        case .grok: return .gray
        case .apex: return .indigo
        }
    }

    var isOnDevice: Bool { self == .apple }
    /// Which plan the provider needs.
    var requiredTier: PlanTier {
        switch self {
        case .apple: return .free
        case .fable: return .max
        default: return .ultra
        }
    }
    /// Maximum-rigor mode: exhaustive verification, bigger budgets.
    var isMaxRigor: Bool { self == .fable }

    /// How deeply this provider hunts: each plan tier is more rigorous than the one below.
    var huntDepth: HuntDepth {
        switch requiredTier {
        case .free: return .focused
        case .ultra: return .deep
        case .max: return .exhaustive
        }
    }
    var requiresKey: Bool { self != .apple }
    /// Apex AI is reached through any OpenAI-compatible endpoint the customer enters.
    var requiresBaseURL: Bool { self == .apex }

    /// Defaults; customers can change the model ID in Settings as providers release new ones.
    var defaultModel: String {
        switch self {
        case .apple: return "on-device"
        case .anthropic: return "claude-opus-5-5"
        case .fable: return "claude-fable-5-2"
        case .openai: return "gpt-5.5"
        case .gemini: return "gemini-2.5-pro"
        case .grok: return "grok-4"
        case .apex: return ""
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .openai: return "https://api.openai.com/v1"
        case .grok: return "https://api.x.ai/v1"
        default: return ""
        }
    }

    /// Whether the investigator can search the live web with this provider.
    var supportsWebSearch: Bool { self == .anthropic || self == .fable }

    var keyHelpURL: URL? {
        switch self {
        case .anthropic, .fable: return URL(string: "https://console.anthropic.com/settings/keys")
        case .openai: return URL(string: "https://platform.openai.com/api-keys")
        case .gemini: return URL(string: "https://aistudio.google.com/apikey")
        case .grok: return URL(string: "https://console.x.ai")
        default: return nil
        }
    }

    var tagline: String {
        switch self {
        case .apple: return "Private, on-device. Included free."
        case .fable: return "Anthropic's most capable model. Obsessively rigorous."
        case .anthropic: return "Deep reasoning plus live web search for known scams."
        case .openai: return "OpenAI's frontier model."
        case .gemini: return "Google's frontier model."
        case .grok: return "xAI's frontier model."
        case .apex: return "Any OpenAI-compatible endpoint."
        }
    }

    /// Exactly what leaves the phone, shown before the customer enables the provider.
    var dataDisclosure: String {
        if isOnDevice {
            return "Apple Intelligence runs entirely on this iPhone. Nothing you investigate is sent anywhere."
        }
        var text = "When \(displayName) is active, the message you ask it to investigate, the links and domains in it, and a summary of your scan results are sent to \(companyName) using your own API key. Your key is stored only in this iPhone's Keychain. \(companyName)'s terms and data policies apply to what you send."
        if supportsWebSearch {
            text += " Claude may also search the web for the phone numbers, companies or domains mentioned in the message."
        }
        if isMaxRigor {
            text += " Max investigations are exhaustive and use far more AI than other modes. Anthropic bills about $0.50–$4 per investigation to your account (more for complex cases), up to the spending cap you set."
        }
        return text
    }
}
