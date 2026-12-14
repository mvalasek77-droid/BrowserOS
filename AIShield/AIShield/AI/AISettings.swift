import Foundation
import SwiftUI

/// Which AI runs investigations, and each provider's key, model and consent.
@MainActor
final class AISettings: ObservableObject {
    @AppStorage("ai.activeProvider") private var activeRaw = AIProviderKind.apple.rawValue
    @AppStorage("ai.autoInvestigate") var autoInvestigate = true
    @Published private(set) var revision = 0 // bumps when keys/consent change so views refresh

    /// The provider investigations use. A cloud choice is remembered but only honoured while
    /// Ultra is active, so a lapsed subscription quietly falls back to free Apple Intelligence
    /// and resubscribing restores the customer's choice.
    var active: AIProviderKind {
        get {
            let chosen = AIProviderKind(rawValue: activeRaw) ?? .apple
            if SubscriptionManager.shared.tier >= chosen.requiredTier { return chosen }
            // Fable chosen but only Ultra active: keep Claude if it's set up.
            if chosen == .fable, SubscriptionManager.shared.isUltra { return .anthropic }
            return .apple
        }
        set {
            activeRaw = newValue.rawValue
            objectWillChange.send()
        }
    }

    // MARK: Per-provider configuration

    func hasKey(_ p: AIProviderKind) -> Bool { KeychainStore.get(keyAccount(p))?.isEmpty == false }
    func apiKey(_ p: AIProviderKind) -> String? { KeychainStore.get(keyAccount(p)) }

    func model(_ p: AIProviderKind) -> String {
        let stored = UserDefaults.standard.string(forKey: "ai.model.\(p.rawValue)") ?? ""
        return stored.isEmpty ? p.defaultModel : stored
    }

    func baseURL(_ p: AIProviderKind) -> String {
        let stored = UserDefaults.standard.string(forKey: "ai.baseURL.\(p.rawValue)") ?? ""
        return stored.isEmpty ? p.defaultBaseURL : stored
    }

    func hasConsent(_ p: AIProviderKind) -> Bool {
        p.isOnDevice || UserDefaults.standard.bool(forKey: "ai.consent.\(p.rawValue)")
    }

    /// Saves a cloud provider's setup. Consent must be given explicitly; it is required by
    /// App Review guideline 5.1.2(i) before personal data goes to a third-party AI.
    func configure(_ p: AIProviderKind, key: String, model: String, baseURL: String, consent: Bool) throws {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty { try KeychainStore.set(trimmedKey, for: keyAccount(p)) }
        UserDefaults.standard.set(model.trimmingCharacters(in: .whitespaces), forKey: "ai.model.\(p.rawValue)")
        UserDefaults.standard.set(baseURL.trimmingCharacters(in: .whitespaces), forKey: "ai.baseURL.\(p.rawValue)")
        UserDefaults.standard.set(consent, forKey: "ai.consent.\(p.rawValue)")
        revision += 1
    }

    /// True when the customer picked a cloud provider but Ultra isn't active.
    var ultraLapsed: Bool {
        let chosen = AIProviderKind(rawValue: activeRaw) ?? .apple
        return SubscriptionManager.shared.tier < chosen.requiredTier
    }

    func remove(_ p: AIProviderKind) {
        // Fable shares Claude's key; removing Fable only withdraws its consent.
        if p != .fable { KeychainStore.delete(keyAccount(p)) }
        UserDefaults.standard.removeObject(forKey: "ai.consent.\(p.rawValue)")
        if activeRaw == p.rawValue { active = .apple }
        revision += 1
    }

    /// A cloud provider can run only with a key and the customer's consent.
    func isReady(_ p: AIProviderKind) -> Bool {
        if p.isOnDevice { return AppleIntelligence.availability == .available }
        guard SubscriptionManager.shared.tier >= p.requiredTier, hasKey(p), hasConsent(p) else { return false }
        if p.requiresBaseURL { return URL(string: baseURL(p))?.scheme == "https" && !model(p).isEmpty }
        return true
    }

    var isUltraProtection: Bool { !active.isOnDevice && isReady(active) }

    func makeEngine(for p: AIProviderKind) -> InvestigationEngine? {
        guard isReady(p) else { return nil }
        switch p {
        case .apple:
            return AppleIntelligence.makeEngine()
        case .anthropic:
            return AnthropicEngine(apiKey: apiKey(p) ?? "", model: model(p), profile: .standard)
        case .fable:
            return AnthropicEngine(apiKey: apiKey(p) ?? "", model: model(p), profile: .maxRigor(costCapUSD: maxCostCap))
        case .gemini:
            return GeminiEngine(apiKey: apiKey(p) ?? "", model: model(p))
        case .openai, .grok, .apex:
            guard let url = URL(string: baseURL(p)) else { return nil }
            return OpenAICompatibleEngine(providerName: p.displayName, baseURL: url, apiKey: apiKey(p) ?? "", model: model(p))
        }
    }

    /// Claude and Claude Fable share one Anthropic key.
    private func keyAccount(_ p: AIProviderKind) -> String { "apikey.\(p == .fable ? AIProviderKind.anthropic.rawValue : p.rawValue)" }

    /// Max mode stops gathering evidence and writes its report once this estimated spend is reached.
    @AppStorage("ai.maxCostCap") var maxCostCap: Double = 5
    static let costCapChoices: [Double] = [2, 5, 10, 20]

    /// Automatically investigate scans that find a possible attack.
    @AppStorage("ai.autoInvestigateAttacks") var autoInvestigateAttacks = true
}
