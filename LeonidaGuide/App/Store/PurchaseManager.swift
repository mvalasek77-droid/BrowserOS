import Foundation
import Observation
import StoreKit

// MARK: - PurchaseManager
//
// One non-consumable in-app purchase ("Full Guide", $1.99 / Tier 2) unlocks
// every tip. StoreKit 2 is the single source of truth: the unlocked state is
// derived from verified transactions on every launch, never from a flag we
// persist ourselves, so it can't be spoofed by editing app storage.

@MainActor
@Observable
final class PurchaseManager {

    static let fullGuideProductID = "com.leonidaguide.app.fullguide"

    enum State: Equatable {
        case idle
        case loading
        case purchasing
        case pending
        case failed(String)
    }

    private(set) var product: Product?
    private(set) var isUnlocked = false
    private(set) var state: State = .idle

    /// Localised price from the App Store (e.g. "$1.99", "1,99 €").
    /// Falls back to a neutral label while the product is loading.
    var displayPrice: String { product?.displayPrice ?? "—" }

    // Lives for the app's lifetime (owned by the App struct), so it is never cancelled.
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    init() {
        updatesTask = Task { [weak self] in
            // Transactions completed outside the app (Ask to Buy approval,
            // purchases on another device, refunds) arrive here.
            for await update in Transaction.updates {
                await self?.handle(update)
            }
        }
    }

    // MARK: Lifecycle

    func prepare() async {
        await loadProduct()
        await refreshEntitlements()
    }

    func loadProduct() async {
        guard product == nil else { return }
        state = .loading
        do {
            product = try await Product.products(for: [Self.fullGuideProductID]).first
            state = product == nil
                ? .failed("The Full Guide isn't available right now. Please try again later.")
                : .idle
        } catch {
            state = .failed("Couldn't reach the App Store. Check your connection and try again.")
        }
    }

    func refreshEntitlements() async {
        var unlocked = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.fullGuideProductID,
               transaction.revocationDate == nil {
                unlocked = true
            }
        }
        isUnlocked = unlocked
    }

    // MARK: Purchasing

    /// Handles the result of SwiftUI's `PurchaseAction`, which presents the
    /// system sheet in the correct window scene.
    func handlePurchaseResult(_ result: Product.PurchaseResult) async {
        switch result {
        case .success(let verification):
            await handle(verification)
            state = .idle
        case .pending:
            state = .pending
        case .userCancelled:
            state = .idle
        @unknown default:
            state = .idle
        }
    }

    func beginPurchase() { state = .purchasing }

    func purchaseFailed(_ error: Error) {
        state = .failed("The purchase couldn't be completed. You haven't been charged.")
    }

    func restore() async {
        state = .loading
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            state = isUnlocked ? .idle : .failed("No previous purchase was found for this Apple Account.")
        } catch {
            state = .failed("Restore didn't complete. Please try again.")
        }
    }

    func clearError() {
        if case .failed = state { state = .idle }
    }

    // MARK: Private

    private func handle(_ result: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = result else {
            // Unverified transactions are ignored: never unlock on a bad signature.
            return
        }
        if transaction.productID == Self.fullGuideProductID {
            isUnlocked = transaction.revocationDate == nil
        }
        await transaction.finish()
    }
}
