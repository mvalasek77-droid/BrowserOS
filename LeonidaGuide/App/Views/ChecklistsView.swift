import SwiftUI

/// All checklists, with overall completion. The printed-guide equivalent is
/// the tear-out "don't miss" pages.
struct ChecklistsView: View {
    let content: GuideContent

    @Environment(ProgressStore.self) private var progress

    private var totals: (checked: Int, all: Int) {
        content.checklists.reduce(into: (checked: 0, all: 0)) { result, list in
            result.checked += progress.checkedCount(in: list)
            result.all += list.items.count
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    summary
                    GlassEffectContainer(spacing: 12) {
                        LazyVStack(spacing: 12) {
                            ForEach(content.checklists) { checklist in
                                ChecklistLink(checklist: checklist) {
                                    ChecklistCard(checklist: checklist)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(AmbientBackground())
            .navigationTitle("Checklists")
            .guideDestinations(content: content)
        }
    }

    private var summary: some View {
        let counts = totals
        let fraction = counts.all == 0 ? 0 : Double(counts.checked) / Double(counts.all)
        return GlassCard(tint: .yellow) {
            HStack(spacing: 18) {
                ZStack {
                    ProgressRing(progress: fraction, lineWidth: 8, tint: .yellow)
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .font(.headline.monospacedDigit())
                        .contentTransition(.numericText(value: fraction))
                }
                .frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Don't miss a thing")
                        .font(.title3.weight(.bold))
                    Text("\(counts.checked) of \(counts.all) items ticked")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                    Text("Ticks are saved on this device only.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ChecklistCard: View {
    let checklist: Checklist

    @Environment(ProgressStore.self) private var progress
    @Environment(PurchaseManager.self) private var purchases

    var body: some View {
        let tint = Theme.tint(named: checklist.tint)
        let done = progress.checkedCount(in: checklist)
        let total = checklist.items.count
        let locked = !purchases.canOpen(checklist)
        GlassCard(tint: tint, interactive: true) {
            HStack(spacing: 14) {
                Image(systemName: checklist.symbol)
                    .font(.title2)
                    .foregroundStyle(tint)
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.tint(tint.opacity(0.2)), in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    if let chapter = checklist.chapter {
                        Eyebrow(text: chapter, color: tint)
                    }
                    Text(checklist.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(checklist.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    if checklist.spoiler {
                        TagBadge(text: "Spoiler", systemImage: "eye.slash.fill")
                    }
                }
                Spacer(minLength: 0)
                if locked {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.secondary)
                } else if done == total, total > 0 {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title3)
                        .foregroundStyle(tint)
                } else {
                    Text("\(done)/\(total)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(done: done, total: total, locked: locked))
        .accessibilityAddTraits(.isButton)
    }

    private func accessibilityText(done: Int, total: Int, locked: Bool) -> String {
        var parts = [checklist.title, checklist.subtitle]
        if checklist.spoiler { parts.append("Spoiler") }
        parts.append(locked ? "Locked" : "\(done) of \(total) done")
        return parts.joined(separator: ". ")
    }
}

// MARK: - Detail

struct ChecklistDetailView: View {
    let content: GuideContent
    let checklist: Checklist

    @Environment(ProgressStore.self) private var progress
    @State private var spoilerRevealed = false
    @State private var confirmClear = false

    private var tint: Color { Theme.tint(named: checklist.tint) }
    private var isHidden: Bool { checklist.spoiler && !progress.showSpoilers && !spoilerRevealed }
    private var done: Int { progress.checkedCount(in: checklist) }
    private var isComplete: Bool { !checklist.items.isEmpty && done == checklist.items.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if isHidden {
                    spoilerGate
                } else {
                    GlassCard {
                        VStack(spacing: 0) {
                            ForEach(Array(checklist.items.enumerated()), id: \.element.id) { index, item in
                                ChecklistRow(content: content, item: item, tint: tint)
                                if index < checklist.items.count - 1 {
                                    Divider().padding(.leading, 40)
                                }
                            }
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 40)
            .animation(.smooth, value: isHidden)
        }
        .background(AmbientBackground())
        .navigationTitle(checklist.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Untick all", systemImage: "arrow.counterclockwise", role: .destructive) {
                        confirmClear = true
                    }
                    .disabled(done == 0)
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
            }
        }
        .confirmationDialog("Untick every item?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Untick all", role: .destructive) {
                withAnimation(.smooth) { progress.uncheckAll(in: checklist) }
            }
        }
        .sensoryFeedback(.success, trigger: isComplete) { _, complete in complete }
    }

    private var header: some View {
        GlassCard(tint: tint) {
            HStack(spacing: 18) {
                ZStack {
                    ProgressRing(progress: progress.progress(of: checklist), lineWidth: 7, tint: tint)
                    Image(systemName: isComplete ? "checkmark.seal.fill" : checklist.symbol)
                        .font(.title2)
                        .foregroundStyle(tint)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(width: 68, height: 68)
                VStack(alignment: .leading, spacing: 4) {
                    if let chapter = checklist.chapter {
                        Eyebrow(text: chapter, color: tint)
                    }
                    Text(checklist.title)
                        .font(.title3.weight(.bold))
                    Text(isComplete ? "Complete — nice work." : "\(done) of \(checklist.items.count) done")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var spoilerGate: some View {
        GlassCard(tint: .purple) {
            VStack(alignment: .leading, spacing: 12) {
                Label("Story spoiler", systemImage: "eye.slash.fill")
                    .font(.headline)
                Text("This checklist names late-story choices. You can turn spoilers on for everything in Settings.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Show checklist") { spoilerRevealed = true }
                    .buttonStyle(.glassProminent)
                    .tint(.purple)
            }
        }
    }
}

private struct ChecklistRow: View {
    let content: GuideContent
    let item: ChecklistItem
    let tint: Color

    @Environment(ProgressStore.self) private var progress
    @State private var tapCount = 0

    var body: some View {
        let checked = progress.isChecked(item)
        HStack(alignment: .top, spacing: 12) {
            Button {
                withAnimation(.snappy) { progress.toggleChecked(item) }
                tapCount += 1
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(checked ? tint : .secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 28)
                    Text(item.text)
                        .font(.body)
                        .foregroundStyle(checked ? .secondary : .primary)
                        .strikethrough(checked, color: .secondary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 12)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.text)
            .accessibilityValue(checked ? "Checked" : "Not checked")
            .accessibilityAddTraits(.isToggle)
            .sensoryFeedback(.impact(weight: .light), trigger: tapCount)

            if let id = item.tip, let tip = content.tip(withID: id) {
                TipLink(tip: tip) {
                    Image(systemName: "info.circle")
                        .font(.title3)
                        .foregroundStyle(tint)
                        .padding(.vertical, 12)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Read more: \(tip.title)")
            }
        }
    }
}
