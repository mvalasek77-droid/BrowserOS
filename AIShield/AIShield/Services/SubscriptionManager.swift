import Foundation
import StoreKit
import SwiftUI

/// Plans:
/// - **Free**: every scan, the message checker and Apple Intelligence investigations.
/// - **Ultra** (monthly): connect Claude, Gemini, Grok or Apex AI.
/// - **Max** (monthly): everything in Ultra plus Claude Fable, the most capable model,
///   in a maximum-rigor investigation mode.
/// AI usage on the cloud tiers is billed by the provider to the customer's own account.
enum PlanTier: Int, Comparable, Codable {
    case free = 0, ultra = 1, max = 2
    static func < (a: PlanTier, b: PlanTier) -> Bool { a.rawValue < b.rawValue }

    var name: String {
        switch self {
        case .free: return "Free"
        case .ultra: return "Ultra"
        case .max: return "Max"
        }
    }
}

@MainActor
final class SubscriptionManager: ObservableObject {
    static let shared = SubscriptionManager()

    enum ProductID {
        static let ultraMonthly = "com.aishield.ultra.monthly"
        static let maxMonthly = "com.aishield.max.monthly"
        static let all: Set<String> = [ultraMonthly, maxMonthly]

        static func tier(for id: String) -> PlanTier {
            switch id {
            case maxMonthly: return .max
            case ultraMonthly: return .ultra
            default: return .free
            }
        }
    }

    @Published private(set) var tier: PlanTier
    @Published private(set) var renewalDate: Date?
    @Published private(set) var willRenew = true

    var isUltra: Bool { tier >= .ultra }
    var isMax: Bool { tier >= .max }

    private let cacheKey = "aishield.plan.tier"
    private var updates: Task<Void, Never>?

    private init() {
        // Cached so paid screens don't flicker on launch; StoreKit is the source of truth.
        tier = PlanTier(rawValue: UserDefaults.standard.integer(forKey: cacheKey)) ?? .free
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }

    /// Re-reads current entitlements. Called on launch, after purchases and when the app becomes active.
    func refresh() async {
        var best = PlanTier.free
        var bestID: String?
        var renewal: Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  ProductID.all.contains(transaction.productID),
                  transaction.revocationDate == nil else { continue }
            let t = ProductID.tier(for: transaction.productID)
            if t >= best {
                best = t
                bestID = transaction.productID
                renewal = transaction.expirationDate
            }
        }
        if let bestID,
           let product = try? await Product.products(for: [bestID]).first,
           let status = try? await product.subscription?.status.first,
           case .verified(let info) = status.renewalInfo {
            willRenew = info.willAutoRenew
        }
        #if DEBUG
        // defaults write com.aishield.app debug.forceTier -int 1 (Ultra) or 2 (Max)
        if let forced = PlanTier(rawValue: UserDefaults.standard.integer(forKey: "debug.forceTier")), forced > best {
            best = forced
        }
        #endif
        tier = best
        renewalDate = renewal
        UserDefaults.standard.set(best.rawValue, forKey: cacheKey)
    }

    /// Required by App Review: a visible way to restore purchases.
    func restore() async {
        try? await AppStore.sync()
        await refresh()
    }
}
