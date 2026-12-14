import SwiftUI

/// First launch: a short tutorial, the terms of use with stated limitations (which must be
/// accepted), then an alerts opt-in at the moment it makes sense.
struct OnboardingView: View {
    var onFinish: () -> Void

    @State private var page = 0
    @State private var requestingAlerts = false
    @State private var acceptedTerms = false
    @AppStorage(Terms.acceptedVersionKey) private var acceptedVersion = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Page {
        let symbol: String
        let tint: Color
        let title: String
        let body: String
    }

    private let pages: [Page] = [
        Page(symbol: "shield.lefthalf.filled", tint: .blue,
             title: "Spot attacks as they happen",
             body: "AI Threat Scan checks the network you're on for intercepted HTTPS, spoofed DNS and injected content, and checks your iPhone for signs of tampering."),
        Page(symbol: "gauge.with.dots.needle.67percent", tint: .green,
             title: "Scan, then read the result",
             body: "Tap **Scan Now** on the Scan tab. Your score is green when no attack is found, orange when something deserves a look, and red for a likely attack. Tap any result to see what it means and exactly what to do."),
        Page(symbol: "text.bubble.fill", tint: .purple,
             title: "Catch AI-made scams",
             body: "On **Check Message**, paste a text, email or what a caller said. Apple Intelligence investigates every link and red flag on your iPhone, free."),
        Page(symbol: "sparkles", tint: .orange,
             title: "Free, Ultra & Max",
             body: "Every scan's \(TierTests.added(by: .free).count) attack tests are free. **Ultra** adds deeper tests and AI models like Claude; **Max** adds checks on your own sites and the most rigorous AI. See **Settings > What Each Plan Tests** anytime."),
        Page(symbol: "doc.text.magnifyingglass", tint: .indigo,
             title: "Before you start",
             body: ""),
        Page(symbol: "bell.badge.fill", tint: .orange,
             title: "Get warned automatically",
             body: "AI Threat Scan rescans when you join a new network and alerts you if something changes. Nothing you scan leaves your phone unless you turn on a cloud AI provider."),
    ]

    private var termsPage: Int { pages.count - 2 }
    /// Swiping can't skip past the terms until they're accepted.
    private var lastReachablePage: Int { acceptedTerms ? pages.count - 1 : termsPage }

    var body: some View {
        ZStack {
            AmbientBackground(tint: pages[page].tint)

            VStack(spacing: 0) {
                TabView(selection: $page) {
                    ForEach(0...lastReachablePage, id: \.self) { i in
                        Group {
                            if i == termsPage { termsView } else { pageView(pages[i]) }
                        }
                        .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .interactive))

                VStack(spacing: 12) {
                    if page == pages.count - 1 {
                        Button {
                            requestingAlerts = true
                            Task {
                                _ = await AlertService.shared.requestAuthorization()
                                requestingAlerts = false
                                onFinish()
                            }
                        } label: {
                            Label("Turn On Alerts & Scan", systemImage: "bell.and.waves.left.and.right")
                                .frame(maxWidth: .infinity, minHeight: 30)
                        }
                        .primaryGlassButton()
                        .controlSize(.large)
                        .disabled(requestingAlerts)

                        Button("Not Now") { onFinish() }
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("onboarding.notNow")
                    } else if page == termsPage {
                        Button {
                            acceptedVersion = Terms.currentVersion
                            UserDefaults.standard.set(Date(), forKey: Terms.acceptedDateKey)
                            withAnimation(reduceMotion ? nil : .smooth) { page += 1 }
                        } label: {
                            Text("Accept & Continue").frame(maxWidth: .infinity, minHeight: 30)
                        }
                        .primaryGlassButton()
                        .controlSize(.large)
                        .disabled(!acceptedTerms)
                        .accessibilityIdentifier("onboarding.accept")
                    } else {
                        Button {
                            withAnimation(reduceMotion ? nil : .smooth) { page += 1 }
                        } label: {
                            Text("Continue").frame(maxWidth: .infinity, minHeight: 30)
                        }
                        .primaryGlassButton()
                        .controlSize(.large)
                        .accessibilityIdentifier("onboarding.continue")
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
        .sensoryFeedback(.selection, trigger: page)
        .interactiveDismissDisabled()
    }

    private func pageView(_ p: Page) -> some View {
        VStack(spacing: 28) {
            Spacer()
            Image(systemName: p.symbol)
                .font(.system(size: 64, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(p.tint)
                .frame(width: 140, height: 140)
                .glassSurface(cornerRadius: 70, tint: p.tint.opacity(0.25))
                .symbolEffect(.bounce, value: page)
                .accessibilityHidden(true)
            VStack(spacing: 12) {
                Text(p.title)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                Text(.init(p.body))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            Spacer()
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    private var termsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Before you start").font(.largeTitle.bold()).padding(.top, 24)
                Text("What AI Threat Scan can't do, so you know how far to rely on it:")
                    .foregroundStyle(.secondary)
                TermsLimitationsList()
                TermsAcceptToggle(accepted: $acceptedTerms)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
        }
    }
}

/// The stated limitations, used in onboarding and Settings > Terms & Limitations.
struct TermsLimitationsList: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Terms.limitations) { item in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: item.symbol)
                        .font(.title3)
                        .foregroundStyle(.indigo)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.subheadline.weight(.semibold))
                        Text(item.detail).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A checkbox (not a Toggle, so it's unambiguous to tap and to automate) plus the links.
struct TermsAcceptToggle: View {
    @Binding var accepted: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                Link("Terms of Use", destination: AppLinks.terms)
                Link("Privacy Policy", destination: AppLinks.privacy)
            }
            .font(.subheadline.weight(.semibold))
            Button {
                accepted.toggle()
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: accepted ? "checkmark.square.fill" : "square")
                        .font(.title2)
                        .foregroundStyle(accepted ? Color.accentColor : .secondary)
                    Text(Terms.acceptanceStatement)
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(.primary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("onboarding.acceptTerms")
            .accessibilityValue(accepted ? "accepted" : "not accepted")
            .accessibilityAddTraits(accepted ? .isSelected : [])
            .sensoryFeedback(.selection, trigger: accepted)
        }
        .padding(16)
        .glassSurface(cornerRadius: Metrics.rowRadius)
    }
}

/// For people who completed onboarding before the current terms version: accept to continue.
struct TermsUpdateView: View {
    var onAccept: () -> Void
    @State private var accepted = false
    @AppStorage(Terms.acceptedVersionKey) private var acceptedVersion = 0

    var body: some View {
        ZStack {
            AmbientBackground(tint: .indigo)
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Terms & Limitations").font(.largeTitle.bold()).padding(.top, 24)
                        Text("Please review what AI Threat Scan can't do and accept the terms to keep using it.")
                            .foregroundStyle(.secondary)
                        TermsLimitationsList()
                        TermsAcceptToggle(accepted: $accepted)
                    }
                    .padding(.horizontal, 24)
                }
                Button {
                    acceptedVersion = Terms.currentVersion
                    UserDefaults.standard.set(Date(), forKey: Terms.acceptedDateKey)
                    onAccept()
                } label: {
                    Text("Accept & Continue").frame(maxWidth: .infinity, minHeight: 30)
                }
                .primaryGlassButton()
                .controlSize(.large)
                .disabled(!accepted)
                .accessibilityIdentifier("onboarding.accept")
                .padding(24)
            }
        }
        .interactiveDismissDisabled()
    }
}

/// Settings > Terms & Limitations: re-read anytime.
struct TermsSettingsView: View {
    var body: some View {
        ZStack {
            AmbientBackground(tint: .indigo)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TermsLimitationsList()
                    HStack(spacing: 16) {
                        Link("Terms of Use", destination: AppLinks.terms)
                        Link("Privacy Policy", destination: AppLinks.privacy)
                    }
                    .font(.subheadline.weight(.semibold))
                    if let date = UserDefaults.standard.object(forKey: Terms.acceptedDateKey) as? Date {
                        Text("You accepted these terms on \(date.formatted(date: .long, time: .omitted)).")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Terms & Limitations")
        .navigationBarTitleDisplayMode(.inline)
    }
}
