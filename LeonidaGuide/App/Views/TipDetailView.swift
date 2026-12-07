import SwiftUI

struct TipDetailView: View {
    let content: GuideContent
    let tip: Tip

    @Environment(ProgressStore.self) private var progress
    @Environment(\.openURL) private var openURL
    @State private var spoilerRevealed = false
    @State private var savedTrigger = 0

    private var category: GuideCategory? { content.category(for: tip) }
    private var tint: Color { Theme.tint(named: category?.tint ?? "") }
    private var isHidden: Bool { tip.spoiler && !progress.showSpoilers && !spoilerRevealed }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                if isHidden {
                    spoilerGate
                } else {
                    article
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }

                confidenceCard
                sourcesCard
                relatedChecklists
                nextTip
            }
            .padding(.horizontal)
            .padding(.bottom, 40)
            .animation(.smooth, value: isHidden)
        }
        .background(AmbientBackground())
        .navigationTitle(category?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    progress.toggleSaved(tip)
                    savedTrigger += 1
                } label: {
                    Image(systemName: progress.isSaved(tip) ? "bookmark.fill" : "bookmark")
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(progress.isSaved(tip) ? "Remove from Saved" : "Save tip")
            }
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share tip")
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: savedTrigger)
        .onAppear { progress.markRead(tip) }
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let category {
                Eyebrow(text: "Chapter \(content.chapterNumber(of: category)) · Section \(content.sectionNumber(of: tip))", color: tint)
            }
            Text(tip.title)
                .font(.largeTitle.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            BadgeRow(tip: tip)
        }
        .padding(.top, 8)
    }

    private var spoilerGate: some View {
        GlassCard(tint: .purple) {
            VStack(alignment: .leading, spacing: 12) {
                Label("Story spoiler", systemImage: "eye.slash.fill")
                    .font(.headline)
                Text("This tip reveals plot details\(tip.chapter.map { " from \($0)" } ?? ""). You can turn spoilers on for every tip in Settings.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Reveal this tip") {
                    spoilerRevealed = true
                }
                .buttonStyle(.glassProminent)
                .tint(.purple)
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: spoilerRevealed)
    }

    private var article: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tip.summary)
                .font(.title3.weight(.medium))
                .foregroundStyle(.secondary)

            if tip.hiddenGem {
                GuideCallout(kind: .secret, text: "Most players miss this one.")
            }
            if tip.category == "missables" {
                GuideCallout(kind: .caution, text: "This can be missed for good. Check it before the chapter's point of no return.")
            }

            if let input = tip.input {
                inputCard(input)
            }

            ForEach(Array(tip.body.enumerated()), id: \.offset) { _, paragraph in
                Text(paragraph)
                    .font(.body)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let pro = tip.proTip {
                GuideCallout(kind: .strategy, text: pro)
            }
        }
        .textSelection(.enabled)
    }

    private func inputCard(_ input: ControllerInput) -> some View {
        @Bindable var store = progress
        return GlassCard(tint: tint) {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Controller", selection: $store.platform) {
                    ForEach(ProgressStore.Platform.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Label {
                    Text(store.platform == .playstation ? input.playstation : input.xbox)
                        .font(.title3.weight(.semibold).monospaced())
                        .contentTransition(.interpolate)
                } icon: {
                    Image(systemName: "gamecontroller.fill").foregroundStyle(tint)
                }
                .animation(.smooth, value: store.platform)
            }
        }
    }

    private var confidenceCard: some View {
        GlassCard {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: tip.confidence.symbol)
                    .font(.title2)
                    .foregroundStyle(Theme.color(for: tip.confidence))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("How sure are we? \(tip.confidence.label)")
                        .font(.subheadline.weight(.semibold))
                    Text(tip.confidence.explanation)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var sourcesCard: some View {
        let sources = content.resolvedSources(for: tip)
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Sources")
            GlassCard {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(sources.enumerated()), id: \.element) { index, source in
                        Button {
                            openURL(source.url)
                        } label: {
                            HStack {
                                Text(source.name)
                                    .font(.subheadline)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 10)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens in Safari")
                        if index < sources.count - 1 { Divider() }
                    }
                }
            }
        }
    }

    /// Checklists that reference this tip — the cross-references printed
    /// guides put in the margin.
    @ViewBuilder private var relatedChecklists: some View {
        let lists = content.checklists.filter { list in list.items.contains { $0.tip == tip.id } }
        if !lists.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "On your checklists")
                ForEach(lists) { list in
                    ChecklistLink(checklist: list) {
                        GlassCard(interactive: true) {
                            HStack(spacing: 12) {
                                Image(systemName: list.symbol)
                                    .foregroundStyle(Theme.tint(named: list.tint))
                                    .accessibilityHidden(true)
                                Text(list.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Spacer(minLength: 0)
                                Text("\(progress.checkedCount(in: list))/\(list.items.count)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var nextTip: some View {
        if let category, let next = followingTip(in: category) {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Up next")
                TipLink(tip: next) {
                    TipRow(tip: next, tint: tint, section: content.sectionNumber(of: next))
                }
            }
        }
    }

    private func followingTip(in category: GuideCategory) -> Tip? {
        let tips = content.tips(in: category)
        guard let index = tips.firstIndex(of: tip), index + 1 < tips.count else { return nil }
        return tips[index + 1]
    }

    private var shareText: String {
        "\(tip.title) — \(tip.summary)\n\nFrom the Lucia field guide (unofficial)."
    }
}
