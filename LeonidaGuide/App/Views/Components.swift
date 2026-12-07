import SwiftUI

// MARK: - Tip access

extension PurchaseManager {
    func canRead(_ tip: Tip) -> Bool { tip.isFree || isUnlocked }
}

/// Wraps a row so that free/unlocked tips navigate and locked tips open the
/// paywall. Keeps the gating rule in exactly one place.
struct TipLink<Label: View>: View {
    let tip: Tip
    @ViewBuilder var label: Label

    @Environment(PurchaseManager.self) private var purchases
    @State private var showPaywall = false

    var body: some View {
        if purchases.canRead(tip) {
            NavigationLink(value: tip) { label }
                .buttonStyle(.plain)
        } else {
            Button { showPaywall = true } label: { label }
                .buttonStyle(.plain)
                .accessibilityHint("Locked. Opens the Full Guide unlock.")
                .sheet(isPresented: $showPaywall) { PaywallView() }
        }
    }
}

// MARK: - Tip row

struct TipRow: View {
    let tip: Tip
    var tint: Color = .accentColor

    @Environment(ProgressStore.self) private var progress
    @Environment(PurchaseManager.self) private var purchases

    var body: some View {
        let locked = !purchases.canRead(tip)
        let hideSpoiler = tip.spoiler && !progress.showSpoilers

        GlassCard(interactive: true) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tip.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Text(hideSpoiler ? "Spoiler hidden — open to reveal." : tip.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                    BadgeRow(tip: tip)
                }
                Spacer(minLength: 0)
                StatusGlyph(locked: locked, read: progress.isRead(tip), tint: tint)
            }
        }
        .contentShape(.rect(cornerRadius: Theme.cornerRadius))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText(locked: locked, hideSpoiler: hideSpoiler))
    }

    private func accessibilityText(locked: Bool, hideSpoiler: Bool) -> String {
        var parts = [tip.title]
        parts.append(hideSpoiler ? "Spoiler hidden" : tip.summary)
        parts.append(tip.confidence.label)
        if tip.hiddenGem { parts.append("Hidden gem") }
        if locked { parts.append("Locked") } else if progress.isRead(tip) { parts.append("Read") }
        return parts.joined(separator: ". ")
    }
}

struct BadgeRow: View {
    let tip: Tip

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { badges }
            VStack(alignment: .leading, spacing: 6) { badges }
        }
    }

    @ViewBuilder private var badges: some View {
        ConfidenceBadge(confidence: tip.confidence, compact: true)
        if tip.hiddenGem {
            TagBadge(text: "Hidden gem", systemImage: "diamond.fill", color: .pink)
        }
        if tip.spoiler {
            TagBadge(text: "Spoiler", systemImage: "eye.slash.fill", color: .secondary)
        }
        if let chapter = tip.chapter {
            TagBadge(text: chapter, systemImage: "bookmark", color: .secondary)
        }
    }
}

private struct StatusGlyph: View {
    let locked: Bool
    let read: Bool
    let tint: Color

    var body: some View {
        Group {
            if locked {
                Image(systemName: "lock.fill").foregroundStyle(.secondary)
            } else if read {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(tint)
            } else {
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
        }
        .font(.body.weight(.semibold))
        .contentTransition(.symbolEffect(.replace))
        .accessibilityHidden(true)
    }
}

// MARK: - Section header

struct SectionHeader: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title3.weight(.bold))
            if let subtitle {
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Shared navigation destinations

extension View {
    func guideDestinations(content: GuideContent) -> some View {
        navigationDestination(for: GuideCategory.self) { category in
            CategoryView(content: content, category: category)
        }
        .navigationDestination(for: Tip.self) { tip in
            TipDetailView(content: content, tip: tip)
        }
    }
}
