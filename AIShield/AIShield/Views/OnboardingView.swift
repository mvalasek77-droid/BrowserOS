import SwiftUI

/// Three short pages: what the app does, privacy, and an alerts opt-in at the moment it makes sense.
struct OnboardingView: View {
    var onFinish: () -> Void

    @State private var page = 0
    @State private var requestingAlerts = false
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
             body: "AI Shield checks the network you're on for intercepted HTTPS, spoofed DNS and injected content, and checks your iPhone for signs of tampering."),
        Page(symbol: "text.bubble.fill", tint: .purple,
             title: "Catch AI-made scams",
             body: "Paste a text, email or what a caller said. Apple Intelligence investigates it on your iPhone: every link, domain and red flag. Add Claude, Gemini, Grok or Apex AI later for Ultra Protection."),
        Page(symbol: "bell.badge.fill", tint: .orange,
             title: "Get warned automatically",
             body: "AI Shield rescans when you join a new network and alerts you if something changes. Nothing you scan ever leaves your phone."),
    ]

    var body: some View {
        ZStack {
            AmbientBackground(tint: pages[page].tint)

            VStack(spacing: 0) {
                TabView(selection: $page) {
                    ForEach(pages.indices, id: \.self) { i in
                        pageView(pages[i]).tag(i)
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
                    } else {
                        Button {
                            withAnimation(reduceMotion ? nil : .smooth) { page += 1 }
                        } label: {
                            Text("Continue").frame(maxWidth: .infinity, minHeight: 30)
                        }
                        .primaryGlassButton()
                        .controlSize(.large)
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
                Text(p.body)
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
}
