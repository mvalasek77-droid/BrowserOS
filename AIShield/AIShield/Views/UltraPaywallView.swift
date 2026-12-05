import SwiftUI
import StoreKit

enum AppLinks {
    /// Apple's standard license agreement. Replace if you publish your own terms.
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    /// TODO before release: replace with your hosted privacy policy (App Review requires one).
    static let privacy = URL(string: "https://aishield.app/privacy")!
    static let manageSubscriptions = URL(string: "https://apps.apple.com/account/subscriptions")!
}

/// Free vs Ultra, and the subscription purchase. Built on SubscriptionStoreView so prices,
/// trials, renewal terms and restore are rendered by StoreKit exactly as App Review expects.
struct UltraPaywallView: View {
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SubscriptionStoreView(productIDs: SubscriptionManager.ProductID.all) {
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                        .font(.system(size: 54, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.orange)
                        .frame(width: 104, height: 104)
                        .glassSurface(cornerRadius: 52, tint: .orange.opacity(0.2))
                        .accessibilityHidden(true)
                    VStack(spacing: 6) {
                        Text("AI Shield Ultra").font(.largeTitle.bold())
                        Text("Bring the world's most capable AI models to every investigation.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    PlanComparison()
                    Label("Ultra lets you connect your own Claude, Gemini, Grok or Apex AI account. That provider bills its AI usage to your account, separately from this subscription. Typical investigations cost a few cents.",
                          systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(14)
                        .glassSurface(cornerRadius: 14)
                }
                .padding(.horizontal)
                .padding(.top, 24)
            }
        }
        .subscriptionStoreControlStyle(.prominentPicker)
        .subscriptionStoreButtonLabel(.multiline)
        .storeButton(.visible, for: .restorePurchases)
        .storeButton(.visible, for: .cancellation)
        .subscriptionStorePolicyDestination(url: AppLinks.terms, for: .termsOfService)
        .subscriptionStorePolicyDestination(url: AppLinks.privacy, for: .privacyPolicy)
        .onInAppPurchaseCompletion { _, result in
            await subscriptions.refresh()
            if case .success(.success(_)) = result { dismiss() }
        }
        .background(AmbientBackground(tint: .orange))
        .tint(.orange)
    }
}

/// Side-by-side Free and Ultra features, reused by the guide.
struct PlanComparison: View {
    private struct Row: Identifiable {
        let id = UUID()
        let feature: String
        let free: Bool
        let ultra: Bool
    }

    private let rows: [Row] = [
        Row(feature: "Network & device attack scans", free: true, ultra: true),
        Row(feature: "Automatic rescans & alerts", free: true, ultra: true),
        Row(feature: "Scam message & link checker", free: true, ultra: true),
        Row(feature: "AI investigations with Apple Intelligence", free: true, ultra: true),
        Row(feature: "Claude, Gemini, Grok or Apex AI investigators", free: false, ultra: true),
        Row(feature: "Live web search for known scams (Claude)", free: false, ultra: true),
        Row(feature: "Longer messages & deeper reports", free: false, ultra: true),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Feature").frame(maxWidth: .infinity, alignment: .leading)
                Text("Free").frame(width: 54)
                Text("Ultra").frame(width: 54).foregroundStyle(.orange)
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            ForEach(rows) { row in
                Divider()
                HStack {
                    Text(row.feature).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                    mark(row.free).frame(width: 54)
                    mark(row.ultra).frame(width: 54)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.feature): \(row.free ? "included free" : "Ultra only")")
            }
        }
        .glassSurface(cornerRadius: Metrics.rowRadius)
    }

    private func mark(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "minus")
            .foregroundStyle(on ? Color.green : Color.secondary)
    }
}
