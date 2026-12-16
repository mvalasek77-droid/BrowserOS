import Foundation
import SwiftUI

/// Which AI runs investigations, and each provider's key, model and consent.
@MainActor
final class AISettings: ObservableObject {
    @AppStorage("ai.activeProvider") private var activeRaw = AIProviderKind.apple.rawValue
    @AppStorage("ai.autoInvestigate") var autoInvestigate = true
    @Published private(set) var revision = 0 // bumps when keys/consent change so views refresh
    private let providerDefaults: UserDefaults
    private let keyPrefix: String

    init(providerDefaults: UserDefaults = .standard, keyPrefix: String = "apikey.") {
        self.providerDefaults = providerDefaults
        self.keyPrefix = keyPrefix
    }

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
        let stored = providerDefaults.string(forKey: "ai.model.\(p.rawValue)") ?? ""
        return stored.isEmpty ? p.defaultModel : stored
    }

    func baseURL(_ p: AIProviderKind) -> String {
        let stored = providerDefaults.string(forKey: "ai.baseURL.\(p.rawValue)") ?? ""
        return stored.isEmpty ? p.defaultBaseURL : stored
    }

    func hasConsent(_ p: AIProviderKind) -> Bool {
        p.isOnDevice || providerDefaults.bool(forKey: "ai.consent.\(p.rawValue)")
    }

    /// A shared Anthropic key alone doesn't opt both models into a billed check.
    var configuredProviders: [AIProviderKind] {
        AIProviderKind.allCases.filter { $0.requiresKey && hasConsent($0) && hasKey($0) }
    }

    /// Saves a cloud provider's setup. Consent must be given explicitly; it is required by
    /// App Review guideline 5.1.2(i) before personal data goes to a third-party AI.
    func configure(_ p: AIProviderKind, key: String, model: String, baseURL: String, consent: Bool) throws {
        let account = keyAccount(p)
        let existing = key.isEmpty ? try KeychainStore.read(account) : nil
        let draft = ProviderDraft(key: key, model: model, baseURL: baseURL)
        if let issue = draft.issue(for: p, hasKey: existing?.isEmpty == false) {
            throw issue
        }
        if !draft.key.isEmpty { try KeychainStore.set(draft.key, for: account) }
        providerDefaults.set(draft.model, forKey: "ai.model.\(p.rawValue)")
        providerDefaults.set(draft.baseURL, forKey: "ai.baseURL.\(p.rawValue)")
        providerDefaults.set(consent, forKey: "ai.consent.\(p.rawValue)")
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
        providerDefaults.removeObject(forKey: "ai.consent.\(p.rawValue)")
        if activeRaw == p.rawValue { active = .apple }
        revision += 1
    }

    /// A cloud provider can run only with a key and the customer's consent.
    func isReady(_ p: AIProviderKind) -> Bool {
        if p.isOnDevice { return AppleIntelligence.availability == .available }
        guard SubscriptionManager.shared.tier >= p.requiredTier, hasKey(p), hasConsent(p) else { return false }
        let setup = ProviderDraft(key: "", model: model(p), baseURL: baseURL(p))
        return setup.issue(for: p, hasKey: true) == nil
    }

    var isUltraProtection: Bool { !active.isOnDevice && isReady(active) }

    func makeEngine(for p: AIProviderKind) -> InvestigationEngine? {
        guard isReady(p) else { return nil }
        return buildEngine(for: p)
    }

    /// The engine for a provider from its saved key, model and endpoint, without the plan and
    /// consent checks (`makeEngine` applies those). Separate so tests can verify the routing.
    func buildEngine(for p: AIProviderKind) -> InvestigationEngine? {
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
    private func keyAccount(_ p: AIProviderKind) -> String { keyPrefix + (p == .fable ? AIProviderKind.anthropic.rawValue : p.rawValue) }

    /// Max mode stops gathering evidence and writes its report once this estimated spend is reached.
    @AppStorage("ai.maxCostCap") var maxCostCap: Double = 5
    static let costCapChoices: [Double] = [2, 5, 10, 20]

    /// Automatically investigate scans that find a possible attack.
    @AppStorage("ai.autoInvestigateAttacks") var autoInvestigateAttacks = true
}

/// One set of validation rules for Test Key, Save and the final write.
struct ProviderDraft {
    let key: String
    let model: String
    let baseURL: String
    private let enteredKey: Bool

    init(key: String, model: String, baseURL: String) {
        enteredKey = !key.isEmpty
        self.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        self.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        self.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    enum Issue: String, LocalizedError {
        case missingKey = "Enter an API key to continue."
        case invalidKey = "Check the key for spaces or line breaks."
        case missingModel = "Enter the model ID."
        case invalidEndpoint = "Enter the full HTTPS base URL for your provider."

        var errorDescription: String? { rawValue }
    }

    func issue(for provider: AIProviderKind, hasKey: Bool) -> Issue? {
        if enteredKey && (key.isEmpty || key.contains(where: \.isWhitespace)) { return .invalidKey }
        if key.isEmpty && !hasKey { return .missingKey }
        if model.isEmpty { return .missingModel }
        if provider.requiresBaseURL {
            guard let url = URL(string: baseURL), url.scheme?.lowercased() == "https",
                  url.host?.isEmpty == false else { return .invalidEndpoint }
        }
        return nil
    }
}
