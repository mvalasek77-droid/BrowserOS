import Foundation
import StoreKit
import SwiftUI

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

    private let cacheKey = PlanTier.storageKey

    #if DEBUG
    /// `-UITestPlan free|ultra|max` launch argument: pins the plan for UI tests.
    static let uiTestPlan: PlanTier? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-UITestPlan"), i + 1 < args.count else { return nil }
        return PlanTier.allCases.first { $0.name.lowercased() == args[i + 1].lowercased() }
    }()
    #endif
    private var updates: Task<Void, Never>?

    private init() {
        // Cached so paid screens don't flicker on launch; StoreKit is the source of truth.
        tier = PlanTier(rawValue: UserDefaults.standard.integer(forKey: cacheKey)) ?? .free
        #if DEBUG
        if let pinned = Self.uiTestPlan { tier = pinned }
        #endif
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
        // UI tests pin the plan exactly (up or down), whatever the device has purchased.
        if let pinned = Self.uiTestPlan {
            best = pinned
        }
        // defaults write com.aishield.app debug.forceTier -int 1 (Ultra) or 2 (Max)
        else if let forced = PlanTier(rawValue: UserDefaults.standard.integer(forKey: "debug.forceTier")), forced > best {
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
