import SwiftUI
import StoreKit

enum AppLinks {
    /// Apple's standard license agreement. Replace if you publish your own terms.
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    /// Hosted on the repository's GitHub Pages (docs/ai-threat-scan on master).
    static let privacy = URL(string: "https://mvalasek77-droid.github.io/BrowserOS/ai-threat-scan/privacy.html")!
    static let support = URL(string: "https://mvalasek77-droid.github.io/BrowserOS/ai-threat-scan/support.html")!
    static let manageSubscriptions = URL(string: "https://apps.apple.com/account/subscriptions")!
}

/// Free, Ultra and Max, and the subscription purchase. Built on SubscriptionStoreView so prices,
/// trials, renewal terms and restore are rendered by StoreKit exactly as App Review expects.
struct UltraPaywallView: View {
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // Wrapped so the sheet can always be closed and found, even when the App Store can't
        // load the products (offline, or not yet set up) and StoreKit hides the content below.
        NavigationStack {
            store
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }.accessibilityIdentifier("paywall.close")
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var store: some View {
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
                        Text("Ultra & Max").font(.largeTitle.bold())
                        Text("Deeper tests on every scan, plus the world's most capable AI models for investigations. Max adds your own watched sites, a full audit and an obsessively rigorous investigator.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    PlanComparison()
                    TierTestList(tier: .ultra)
                    TierTestList(tier: .max)
                    CostDisclosure()
                }
                .padding(.horizontal)
                .padding(.top, 24)
            }
        }
        .subscriptionStoreControlStyle(.prominentPicker)
        .subscriptionStoreButtonLabel(.multiline)
        .storeButton(.visible, for: .restorePurchases)
        // Our Close button (above) is the one way out; StoreKit's own X would be a second.
        .storeButton(.hidden, for: .cancellation)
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

/// Plain-language costs, shown before purchase. Both paid tiers have two parts: the App Store
/// subscription, and AI usage the customer's own provider bills directly.
struct CostDisclosure: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("What you'll pay", systemImage: "dollarsign.circle").font(.subheadline.weight(.semibold))
            Text("**Subscription:** the monthly price shown below, billed by Apple. Cancel anytime in Settings.")
            Text("**Ultra AI usage:** your Claude, ChatGPT, Gemini, Grok or Apex AI account bills each investigation directly. With Claude Opus 5.5 ($4 / $20 per million input / output tokens) that's typically about $0.10–$1. Scans and the new Ultra tests don't use AI and cost nothing extra.")
            Text("**Getting a key:** after subscribing, open Settings > AI Investigator and pick a provider. Step-by-step instructions, prices and a link to create your key are on that screen. It takes about 5 minutes.")
            Text("**Max AI usage:** Max uses Claude Fable from your Anthropic account. Fable costs $8 per million input tokens, $40 per million output tokens and about $0.01 per web search. Because Max checks everything, a typical investigation costs **$0.50–$4**, sometimes more for complex cases. You set a per-investigation spending cap (default $5), see a live cost estimate while it runs, and can stop anytime.")
            Text("Set a monthly spending limit in your provider's console too, so you're always in control. \(AIProviderKind.tokenExplainer)")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassSurface(cornerRadius: 14)
    }
}

/// Side-by-side Free, Ultra and Max features, reused by the guide.
struct PlanComparison: View {
    private struct Row: Identifiable {
        let id = UUID()
        let feature: String
        let tier: PlanTier
    }

    private let rows: [Row] = {
        var rows = [Row(feature: "\(TierTests.added(by: .free).count) attack tests: interception, DNS, DNS watch, redirection, injection, device", tier: .free)]
        rows += [
            Row(feature: "Scan summary: what was checked & what to do", tier: .free),
            Row(feature: "Automatic rescans & alerts", tier: .free),
            Row(feature: "AI investigations with Apple Intelligence", tier: .free),
            Row(feature: "AI thinks like an attacker: 3 likeliest attack paths", tier: .free),
        ]
        rows += TierTests.added(by: .ultra).map { Row(feature: "Test: \($0.name)", tier: .ultra) }
        rows += [
            Row(feature: "Claude, ChatGPT, Gemini, Grok or Apex AI investigators", tier: .ultra),
            Row(feature: "Live web search for known scams (Claude)", tier: .ultra),
            Row(feature: "Deep hunt: 6+ attack paths & attacker's next moves", tier: .ultra),
        ]
        rows += TierTests.added(by: .max).map { Row(feature: "Test: \($0.name)", tier: .max) }
        rows += [
            Row(feature: "Claude Fable, obsessively rigorous mode", tier: .max),
            Row(feature: "Exhaustive hunt: full attack chain & evasion tricks", tier: .max),
            Row(feature: "Auto-investigate detected attacks", tier: .max),
            Row(feature: "Per-investigation spending cap & live cost", tier: .max),
        ]
        return rows
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Feature").frame(maxWidth: .infinity, alignment: .leading)
                Text("Free").frame(width: 44)
                Text("Ultra").frame(width: 44).foregroundStyle(.orange)
                Text("Max").frame(width: 44).foregroundStyle(.purple)
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            ForEach(rows) { row in
                Divider()
                HStack {
                    Text(row.feature).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                    mark(row.tier <= .free).frame(width: 44)
                    mark(row.tier <= .ultra).frame(width: 44)
                    mark(true).frame(width: 44)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.feature): \(row.tier == .free ? "included free" : row.tier == .ultra ? "Ultra and Max" : "Max only")")
            }
        }
        .glassSurface(cornerRadius: Metrics.rowRadius)
    }

    private func mark(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "minus")
            .foregroundStyle(on ? Color.green : Color.secondary)
    }
}
