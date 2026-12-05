import Foundation
import StoreKit
import SwiftUI

/// AI Shield Ultra: a monthly auto-renewing subscription that unlocks the cloud AI
/// investigators (Claude, Gemini, Grok, Apex AI). Everything else, including Apple
/// Intelligence investigations, stays free.
@MainActor
final class SubscriptionManager: ObservableObject {
    static let shared = SubscriptionManager()

    enum ProductID {
        static let ultraMonthly = "com.aishield.ultra.monthly"
        static let all: Set<String> = [ultraMonthly]
    }

    @Published private(set) var isUltra: Bool
    @Published private(set) var renewalDate: Date?
    @Published private(set) var willRenew = true

    private let cacheKey = "aishield.ultra.active"
    private var updates: Task<Void, Never>?

    private init() {
        // Cached so Ultra screens don't flicker on launch; StoreKit is the source of truth.
        isUltra = UserDefaults.standard.bool(forKey: cacheKey)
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
        var active = false
        var renewal: Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  ProductID.all.contains(transaction.productID),
                  transaction.revocationDate == nil else { continue }
            active = true
            renewal = transaction.expirationDate
        }
        if active,
           let product = try? await Product.products(for: [ProductID.ultraMonthly]).first,
           let status = try? await product.subscription?.status.first,
           case .verified(let info) = status.renewalInfo {
            willRenew = info.willAutoRenew
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "debug.forceUltra") { active = true }
        #endif
        isUltra = active
        renewalDate = renewal
        UserDefaults.standard.set(active, forKey: cacheKey)
    }

    /// Required by App Review: a visible way to restore purchases.
    func restore() async {
        try? await AppStore.sync()
        await refresh()
    }
}
