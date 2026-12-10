import SwiftUI

/// The book view of the guide: a cover, a table of contents split into parts,
/// and an A–Z index. Laid out like a printed strategy guide.
struct GuidebookView: View {
    let content: GuideContent

    @Environment(ProgressStore.self) private var progress

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    cover
                    ForEach(content.parts) { part in
                        PartSection(content: content, part: part)
                    }
                    indexLink
                }
                .padding(.horizontal)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(AmbientBackground())
            .navigationTitle("Guidebook")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        IndexView(content: content)
                    } label: {
                        Label("Index", systemImage: "character.book.closed")
                    }
                }
            }
            .guideDestinations(content: content)
        }
    }

    // MARK: Cover

    private var cover: some View {
        let overall = progress.progress(of: content.tips)
        return VStack(spacing: 12) {
            VicePoster(
                eyebrow: "The Complete Field Guide",
                title: "Lucia Caminos",
                subtitle: "Everything about her, her people and her world.",
                accent: Theme.Vice.purple,
                height: 230,
                titleSize: 50
            )
            coverDetails(overall: overall)
        }
    }

    private func coverDetails(overall: Double) -> some View {
        GlassCard(tint: .pink) {
            VStack(alignment: .leading, spacing: 16) {
                StatStrip(items: [
                    .init(value: content.parts.count, label: "Parts"),
                    .init(value: content.categories.count, label: "Chapters"),
                    .init(value: content.tips.count, label: "Sections"),
                    .init(value: content.checklists.count, label: "Checklists")
                ], tint: .pink)
                ProgressView(value: overall) {
                    Text("Read so far")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } currentValueLabel: {
                    Text(overall, format: .percent.precision(.fractionLength(0)))
                        .font(.caption.monospacedDigit())
                }
                .tint(.pink)
                Text("Unofficial · Content \(content.contentVersion)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var indexLink: some View {
        NavigationLink {
            IndexView(content: content)
        } label: {
            GlassCard(interactive: true) {
                HStack(spacing: 14) {
                    Image(systemName: "character.book.closed.fill")
                        .font(.title2)
                        .foregroundStyle(.indigo)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Index").font(.headline)
                        Text("Every section from A to Z")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Part

private struct PartSection: View {
    let content: GuideContent
    let part: GuidePart

    @Environment(ProgressStore.self) private var progress

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Eyebrow(text: "Part \(part.numeral)")
                Text(part.title)
                    .font(.system(.title2, design: .serif).weight(.bold))
                if !part.subtitle.isEmpty {
                    Text(part.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            GlassEffectContainer(spacing: 10) {
                VStack(spacing: 10) {
                    ForEach(content.categories(in: part)) { category in
                        NavigationLink(value: category) {
                            ContentsRow(
                                number: content.chapterNumber(of: category),
                                category: category,
                                count: content.tips(in: category).count,
                                progress: progress.progress(of: content.tips(in: category))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// One line of the table of contents: numeral, title, section count, ring.
private struct ContentsRow: View {
    let number: Int
    let category: GuideCategory
    let count: Int
    let progress: Double

    var body: some View {
        let tint = Theme.tint(named: category.tint)
        GlassCard(tint: tint, interactive: true) {
            HStack(spacing: 14) {
                ChapterNumeral(number: number, tint: tint, size: 30)
                    .frame(minWidth: 44, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(category.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(category.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                VStack(spacing: 4) {
                    ProgressRing(progress: progress, lineWidth: 3, tint: tint)
                        .frame(width: 22, height: 22)
                    Text("\(count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chapter \(number), \(category.title). \(count) sections. \(Int((progress * 100).rounded())) percent read.")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Index

/// A–Z index of every section, with its section number, like the back pages
/// of a printed guide.
struct IndexView: View {
    let content: GuideContent

    // Built once per appearance; 300 titles sort in well under a millisecond.
    @State private var groups: [IndexGroup] = []

    var body: some View {
        List {
            ForEach(groups) { group in
                Section {
                    ForEach(group.tips) { tip in
                        TipLink(tip: tip) {
                            IndexRow(tip: tip, section: content.sectionNumber(of: tip))
                        }
                    }
                } header: {
                    Text(group.letter)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AmbientBackground())
        .navigationTitle("Index")
        .task { if groups.isEmpty { groups = content.alphabeticalIndex() } }
    }
}

private struct IndexRow: View {
    let tip: Tip
    let section: String

    @Environment(PurchaseManager.self) private var purchases
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        HStack(spacing: 12) {
            Text(tip.title)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if !purchases.canRead(tip) {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            } else if progress.isRead(tip) {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Text(section)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
    }

    private var accessibilityText: String {
        var parts = [tip.title, "Section \(section)"]
        if !purchases.canRead(tip) { parts.append("Locked") } else if progress.isRead(tip) { parts.append("Read") }
        return parts.joined(separator: ". ")
    }
}
