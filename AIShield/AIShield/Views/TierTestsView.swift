import SwiftUI

/// The tests one plan adds, each explained. Used in the paywall and in TierTestsView.
struct TierTestList: View {
    let tier: PlanTier

    private var tint: Color { tier == .max ? .purple : tier == .ultra ? .orange : .green }
    private var heading: String {
        switch tier {
        case .free: return "Every plan: \(TierTests.added(by: .free).count) attack tests"
        case .ultra: return "Ultra adds these tests"
        case .max: return "Max adds these tests"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(heading).font(.headline).foregroundStyle(tint).accessibilityAddTraits(.isHeader)
            ForEach(TierTests.added(by: tier)) { test in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: test.symbol)
                        .font(.title3)
                        .foregroundStyle(tint)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(test.name).font(.subheadline.weight(.semibold))
                        Text(test.what).font(.footnote)
                        Text("**Catches:** \(test.why)").font(.footnote).foregroundStyle(.secondary)
                        Text(test.when).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: Metrics.rowRadius, tint: tint.opacity(0.08))
    }
}

/// Settings > What each plan tests.
struct TierTestsView: View {
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @State private var showingUltra = false

    var body: some View {
        ZStack {
            AmbientBackground(tint: .indigo)
            ScrollView {
                VStack(spacing: Metrics.spacing) {
                    Text("Every scan runs the free tests. Ultra and Max add deeper ones. None of the tests use AI, so they cost nothing beyond the subscription. Your plan: **\(subscriptions.tier.name)**.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(PlanTier.allCases, id: \.self) { TierTestList(tier: $0) }
                    if !subscriptions.isMax {
                        Button {
                            showingUltra = true
                        } label: {
                            Label(subscriptions.isUltra ? "Upgrade to Max" : "Get Ultra or Max", systemImage: "sparkles")
                                .frame(maxWidth: .infinity)
                        }
                        .primaryGlassButton(tint: .orange)
                        .controlSize(.large)
                    }
                }
                .padding()
            }
        }
        .navigationTitle("What Each Plan Tests")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingUltra) { UltraPaywallView() }
    }
}

/// Shown in place of a paid test for people on a lower plan.
struct PlanLockedView: View {
    let test: TierTest
    @State private var showingUltra = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("\(test.tier.name) test", systemImage: "lock.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(test.tier == .max ? .purple : .orange)
            Text(test.name).font(.title2.bold())
            Text(test.what)
            Text("**Catches:** \(test.why)").foregroundStyle(.secondary)
            Button {
                showingUltra = true
            } label: {
                Label("Unlock with \(test.tier.name)", systemImage: "sparkles").frame(maxWidth: .infinity)
            }
            .primaryGlassButton(tint: test.tier == .max ? .purple : .orange)
            .controlSize(.large)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface()
        .sheet(isPresented: $showingUltra) { UltraPaywallView() }
    }
}
