import SwiftUI

struct OnboardingView: View {
    /// Skip the intro pages and go straight to consent (returning users whose
    /// accepted Terms version is out of date).
    let startAtConsent: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(ProgressStore.self) private var progress
    @State private var page: Int
    @State private var agreed = false
    @State private var legal: LegalDocument?

    private struct Page {
        let symbol: String
        let tint: Color
        let title: String
        let body: String
    }

    private static let pages: [Page] = [
        Page(symbol: "book.closed.fill", tint: .pink,
             title: "The complete Lucia guide",
             body: "Numbered chapters, a full walkthrough, an A–Z index and checklists — her story, her people and her world in one book."),
        Page(symbol: "map.fill", tint: .cyan,
             title: "Find the good stuff",
             body: "A map of Vice City and its surroundings marks free weapons, vehicles, secrets and collectibles, each linked to the section that explains it."),
        Page(symbol: "checkmark.seal.fill", tint: .green,
             title: "Know what's real",
             body: "Every section is labelled Official, Confirmed, Reported or Theory, and links to its sources. No rumours dressed up as facts."),
        Page(symbol: "eye.slash.fill", tint: .purple,
             title: "Spoiler-safe",
             body: "Story reveals stay hidden until you choose to see them. Turn them on any time in Settings.")
    ]

    private var pages: [Page] { Self.pages }
    private var consentPage: Int { Self.pages.count }

    init(startAtConsent: Bool = false) {
        self.startAtConsent = startAtConsent
        _page = State(initialValue: startAtConsent ? Self.pages.count : 0)
    }
    private var onConsent: Bool { page == consentPage }
    private var tint: Color { onConsent ? .orange : pages[page].tint }

    var body: some View {
        VStack(spacing: 24) {
            TabView(selection: $page) {
                if !startAtConsent {
                    ForEach(pages.indices, id: \.self) { index in
                        pageView(pages[index], isCover: index == 0).tag(index)
                    }
                }
                consentView.tag(consentPage)
            }
            .tabViewStyle(.page(indexDisplayMode: startAtConsent ? .never : .always))
            .indexViewStyle(.page(backgroundDisplayMode: .interactive))

            Button(action: advance) {
                Text(onConsent ? "Agree and start reading" : "Continue")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.glassProminent)
            .tint(tint)
            .controlSize(.large)
            .disabled(onConsent && !agreed)
            .padding(.horizontal, 24)
            .accessibilityHint(onConsent && !agreed ? "Tick the agreement box first." : "")

            Text("Unofficial fan guide. Not affiliated with Rockstar Games.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.bottom, 8)
        }
        .background(AmbientBackground())
        .sensoryFeedback(.selection, trigger: page)
        .sensoryFeedback(.impact(weight: .light), trigger: agreed)
        .interactiveDismissDisabled()
        .sheet(item: $legal) { LegalDocumentView(document: $0) }
    }

    private func advance() {
        if onConsent {
            guard agreed else { return }
            progress.acceptLegal(version: AppInfo.legalVersion)
            progress.hasCompletedOnboarding = true
            dismiss()
        } else {
            withAnimation(reduceMotion ? nil : .smooth) { page += 1 }
        }
    }

    private func pageView(_ page: Page, isCover: Bool) -> some View {
        VStack(spacing: 20) {
            Spacer()
            if isCover {
                VicePoster(eyebrow: "Unofficial field guide", title: "Lucia", height: 260, titleSize: 72)
                    .padding(.horizontal, 24)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: page.symbol)
                    .font(.system(size: 64, weight: .semibold))
                    .foregroundStyle(page.tint.gradient)
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 140, height: 140)
                    .glassEffect(.regular.tint(page.tint.opacity(0.2)), in: .circle)
                    .accessibilityHidden(true)
            }
            Text(page.title)
                .font(.largeTitle.weight(.bold))
                .multilineTextAlignment(.center)
            Text(page.body)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Consent

    private var consentView: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "doc.text.fill")
                    .font(.system(size: 56, weight: .semibold))
                    .foregroundStyle(Color.orange.gradient)
                    .frame(width: 124, height: 124)
                    .glassEffect(.regular.tint(.orange.opacity(0.2)), in: .circle)
                    .accessibilityHidden(true)
                    .padding(.top, 40)
                Text(startAtConsent ? "Our terms have changed" : "Before you start")
                    .font(.largeTitle.weight(.bold))
                    .multilineTextAlignment(.center)
                Text("The guide stores your progress only on this device and collects no personal data. Please read and accept the Terms of Use and Privacy Policy.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                GlassEffectContainer(spacing: 10) {
                    VStack(spacing: 10) {
                        Button("Read the Terms of Use", systemImage: "doc.text") { legal = .terms }
                            .buttonStyle(.glass)
                            .frame(maxWidth: .infinity)
                        Button("Read the Privacy Policy", systemImage: "hand.raised") { legal = .privacy }
                            .buttonStyle(.glass)
                            .frame(maxWidth: .infinity)
                    }
                }

                Button {
                    agreed.toggle()
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: agreed ? "checkmark.square.fill" : "square")
                            .font(.title2)
                            .foregroundStyle(agreed ? Color.orange : Color.secondary)
                            .contentTransition(.symbolEffect(.replace))
                        Text("I have read and agree to the Terms of Use, and I have read the Privacy Policy.")
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(Theme.spacing)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(agreed ? Color.orange.opacity(0.18) : Color.clear).interactive(), in: .rect(cornerRadius: Theme.cornerRadius))
                .accessibilityLabel("I have read and agree to the Terms of Use, and I have read the Privacy Policy")
                .accessibilityValue(agreed ? "Checked" : "Not checked")
                .accessibilityAddTraits(.isToggle)
            }
            .padding(.horizontal, 24)
        }
        .scrollIndicators(.hidden)
    }
}
