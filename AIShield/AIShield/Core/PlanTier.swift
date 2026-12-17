import Foundation

/// Plans:
/// - **Free**: every attack scan, the message checker and Apple Intelligence investigations.
/// - **Ultra** (monthly): deeper tests (all banking sites every scan, the DNS deep dive, the
///   password breach check) and Claude, ChatGPT, Gemini, Grok or Apex AI investigators.
/// - **Max** (monthly): everything in Ultra plus watched sites, the full audit and Claude
///   Fable in a maximum-rigor investigation mode.
/// AI usage on the cloud tiers is billed by the provider to the customer's own account.
enum PlanTier: Int, Comparable, Codable, CaseIterable, Sendable {
    case free = 0, ultra = 1, max = 2
    static func < (a: PlanTier, b: PlanTier) -> Bool { a.rawValue < b.rawValue }

    var name: String {
        switch self {
        case .free: return "Free"
        case .ultra: return "Ultra"
        case .max: return "Max"
        }
    }

    /// Where SubscriptionManager caches the verified plan, so checks running off the main
    /// actor (including background refresh) can read it.
    static let storageKey = "aishield.plan.tier"

    /// The last plan StoreKit verified. Free when nothing is cached.
    static var stored: PlanTier {
        PlanTier(rawValue: UserDefaults.standard.integer(forKey: storageKey)) ?? .free
    }
}
