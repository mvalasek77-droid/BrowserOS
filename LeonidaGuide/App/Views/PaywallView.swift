import StoreKit
import SwiftUI

struct PaywallView: View {
    @Environment(PurchaseManager.self) private var purchases
    @Environment(GuideLibrary.self) private var library
    @Environment(\.purchase) private var purchase
    @Environment(\.dismiss) private var dismiss
    @State private var successTrigger = false
    @State private var legal: LegalDocument?

    private var tipCount: Int { library.content?.tips.count ?? 0 }
    private var categoryCount: Int { library.content?.categories.count ?? 0 }
    private var gemCount: Int { library.content?.tips.filter(\.hiddenGem).count ?? 0 }
    private var checklistCount: Int { library.content?.checklists.count ?? 0 }
    private var pinCount: Int { library.content?.map.pins.count ?? 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    hero
                    features
                    purchaseSection
                    legalFooter
                }
                .padding(.horizontal)
                .padding(.bottom, 32)
            }
            .background(AmbientBackground())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                }
            }
            .sheet(item: $legal) { LegalDocumentView(document: $0) }
        }
        .task { await purchases.loadProduct() }
        .sensoryFeedback(.success, trigger: successTrigger)
        .onChange(of: purchases.isUnlocked) { _, unlocked in
            guard unlocked else { return }
            successTrigger = true
            Task {
                try? await Task.sleep(for: .milliseconds(700))
                dismiss()
            }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: Sections

    private var hero: some View {
        VStack(spacing: 12) {
            VicePoster(
                eyebrow: purchases.isUnlocked ? "Unlocked" : "One-time purchase",
                title: "The Full Guide",
                symbol: purchases.isUnlocked ? "lock.open.fill" : "book.pages.fill",
                accent: Theme.Vice.orange,
                height: 200,
                titleSize: 44
            )
            Text("Every tip, secret and source. One purchase, yours forever.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 12)
    }

    private var features: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                feature("book.closed.fill", "\(tipCount) numbered sections", "\(categoryCount) chapters with an A–Z index and every source linked.", .pink)
                feature("checklist", "\(checklistCount) checklists", "Missables, 100% completion and the best-ending steps.", .yellow)
                feature("map.fill", "\(pinCount) spots on the map", "Free guns, vehicles and secrets, each with its exact place.", .cyan)
                feature("diamond.fill", "\(gemCount) hidden gems", "Mechanics and details most players never find.", .orange)
                feature("checkmark.seal.fill", "Confidence on every claim", "Official, confirmed, reported or theory — never hype.", .green)
                feature("eye.slash.fill", "Spoiler-safe", "Story reveals stay hidden until you ask.", .purple)
                feature("hand.raised.fill", "Private by design", "No accounts, no ads, no tracking.", .teal)
            }
        }
    }

    private func feature(_ symbol: String, _ title: String, _ detail: String, _ tint: Color) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var purchaseSection: some View {
        VStack(spacing: 12) {
            if purchases.isUnlocked {
                Label("Unlocked — thank you!", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .glassEffect(.regular.tint(.green.opacity(0.2)), in: .capsule)
            } else {
                Button(action: buy) {
                    HStack {
                        if purchases.state == .purchasing || purchases.state == .loading {
                            ProgressView()
                        }
                        Text(buttonTitle)
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glassProminent)
                .tint(.pink)
                .controlSize(.large)
                .disabled(purchases.product == nil || purchases.state == .purchasing)
                .accessibilityHint("One-time purchase of \(purchases.displayPrice)")

                Button("Restore Purchase") {
                    Task { await purchases.restore() }
                }
                .buttonStyle(.glass)
                .disabled(purchases.state == .loading)
            }

            statusMessage
        }
    }

    @ViewBuilder private var statusMessage: some View {
        switch purchases.state {
        case .pending:
            Text("Your purchase is waiting for approval. The guide unlocks automatically once it's approved.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        case .failed(let message):
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(message).font(.footnote)
            }
            .accessibilityElement(children: .combine)
            .onTapGesture { purchases.clearError() }
        default:
            EmptyView()
        }
    }

    private var buttonTitle: String {
        guard purchases.product != nil else {
            return purchases.state == .loading ? "Loading…" : "Unavailable"
        }
        return "Unlock for \(purchases.displayPrice)"
    }

    private var legalFooter: some View {
        VStack(spacing: 8) {
            Text("One-time payment charged to your Apple Account. No subscription. Unofficial fan guide, not affiliated with Rockstar Games or Take-Two Interactive.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 16) {
                Button("Terms of Use") { legal = .terms }
                Button("Privacy Policy") { legal = .privacy }
            }
            .font(.caption.weight(.semibold))
        }
    }

    // MARK: Actions

    private func buy() {
        guard let product = purchases.product else { return }
        purchases.beginPurchase()
        Task {
            do {
                let result = try await purchase(product)
                await purchases.handlePurchaseResult(result)
            } catch {
                purchases.purchaseFailed(error)
            }
        }
    }
}
