import SwiftUI

struct CategoryView: View {
    let content: GuideContent
    let category: GuideCategory

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", unread = "Unread", gems = "Gems"
        var id: String { rawValue }
    }

    @Environment(ProgressStore.self) private var progress
    @State private var filter: Filter = .all

    private var tint: Color { Theme.tint(named: category.tint) }

    private var tips: [Tip] {
        let all = content.tips(in: category)
        switch filter {
        case .all: return all
        case .unread: return all.filter { !progress.isRead($0) }
        case .gems: return all.filter(\.hiddenGem)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.spacing) {
                header
                Picker("Filter", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                if tips.isEmpty {
                    ContentUnavailableView(
                        filter == .unread ? "All caught up" : "Nothing here yet",
                        systemImage: filter == .unread ? "checkmark.seal.fill" : "tray",
                        description: Text(filter == .unread ? "You've read every tip in \(category.title)." : "Try another filter.")
                    )
                    .padding(.top, 24)
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(tips) { tip in
                            TipLink(tip: tip) {
                                TipRow(tip: tip, tint: tint, section: content.sectionNumber(of: tip))
                            }
                                .transition(.blurReplace)
                        }
                    }
                    .animation(.smooth, value: filter)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 32)
        }
        .background(AmbientBackground())
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.large)
        .sensoryFeedback(.selection, trigger: filter)
    }

    private var part: GuidePart? {
        content.parts.first { $0.categories.contains(category.id) }
    }

    /// Chapter opener: part and chapter number, title block, figures and
    /// reading progress — the first page of a chapter in a printed guide.
    private var header: some View {
        let all = content.tips(in: category)
        let value = progress.progress(of: all)
        let readCount = all.filter { progress.isRead($0) }.count
        return VStack(spacing: 12) {
            VicePoster(
                eyebrow: part.map { "Part \($0.numeral) · Chapter \(content.chapterNumber(of: category))" },
                title: category.title,
                symbol: category.symbol,
                accent: tint,
                height: 160,
                titleSize: 38
            )
            .accessibilityHidden(true) // The card below carries the same facts.
            chapterCard(all: all, value: value, readCount: readCount)
        }
    }

    private func chapterCard(all: [Tip], value: Double, readCount: Int) -> some View {
        GlassCard(tint: tint) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let part {
                            Eyebrow(text: "Part \(part.numeral) · \(part.title)")
                        }
                        Eyebrow(text: "Chapter", color: tint)
                    }
                    Spacer()
                    ChapterNumeral(number: content.chapterNumber(of: category), tint: tint, size: 44)
                }
                HStack(spacing: 12) {
                    Image(systemName: category.symbol)
                        .font(.title)
                        .foregroundStyle(tint)
                        .symbolRenderingMode(.hierarchical)
                        .frame(width: 48, height: 48)
                        .glassEffect(.regular.tint(tint.opacity(0.2)), in: .circle)
                        .accessibilityHidden(true)
                    Text(category.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                StatStrip(items: [
                    .init(value: all.count, label: "Sections"),
                    .init(value: all.filter(\.hiddenGem).count, label: "Secrets"),
                    .init(value: all.filter(\.isFree).count, label: "Free"),
                    .init(value: readCount, label: "Read")
                ], tint: tint)
                ProgressView(value: value)
                    .tint(tint)
                    .accessibilityLabel("\(category.title) progress")
                    .accessibilityValue("\(readCount) of \(all.count) read")
            }
        }
    }
}
