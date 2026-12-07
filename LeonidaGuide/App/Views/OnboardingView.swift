import SwiftUI

struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0

    private struct Page {
        let symbol: String
        let tint: Color
        let title: String
        let body: String
    }

    private let pages: [Page] = [
        Page(symbol: "person.crop.circle.badge.exclamationmark", tint: .pink,
             title: "Everything Lucia",
             body: "Her backstory, her family, her stats, and the mechanics built around her — collected from dozens of guides and community finds."),
        Page(symbol: "checkmark.seal.fill", tint: .green,
             title: "Know what's real",
             body: "Every tip is labelled Official, Confirmed, Reported or Theory, and links to its sources. No rumours dressed up as facts."),
        Page(symbol: "eye.slash.fill", tint: .purple,
             title: "Spoiler-safe",
             body: "Story reveals stay hidden until you choose to see them. Turn them on any time in Settings.")
    ]

    var body: some View {
        VStack(spacing: 24) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    pageView(pages[index]).tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .interactive))

            Button {
                if page < pages.count - 1 {
                    withAnimation(reduceMotion ? nil : .smooth) { page += 1 }
                } else {
                    dismiss()
                }
            } label: {
                Text(page < pages.count - 1 ? "Continue" : "Start reading")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.glassProminent)
            .tint(pages[page].tint)
            .controlSize(.large)
            .padding(.horizontal, 24)

            Text("Unofficial fan guide. Not affiliated with Rockstar Games.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.bottom, 8)
        }
        .background(AmbientBackground())
        .sensoryFeedback(.selection, trigger: page)
        .interactiveDismissDisabled()
    }

    private func pageView(_ page: Page) -> some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: page.symbol)
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(page.tint.gradient)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 140, height: 140)
                .glassEffect(.regular.tint(page.tint.opacity(0.2)), in: .circle)
                .accessibilityHidden(true)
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
}
