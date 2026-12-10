import SwiftUI

struct HomeView: View {
    let content: GuideContent

    @Environment(ProgressStore.self) private var progress
    @Environment(PurchaseManager.self) private var purchases
    @State private var showPaywall = false
    @State private var showSettings = false
    @State private var showSaved = false

    private let columns = [GridItem(.adaptive(minimum: 160), spacing: Theme.spacing)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    hero
                    if let tip = content.tipOfTheDay() {
                        tipOfTheDay(tip)
                    }
                    if !purchases.isUnlocked {
                        unlockBanner
                    }
                    hiddenGems
                    categories
                    footer
                }
                .padding(.horizontal)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(AmbientBackground())
            .navigationTitle("Lucia")
            .toolbarTitleDisplayMode(.inline)
            .guideDestinations(content: content)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Saved", systemImage: "bookmark") { showSaved = true }
                    Button("Settings", systemImage: "gearshape") { showSettings = true }
                }
            }
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .sheet(isPresented: $showSettings) { SettingsView(content: content) }
            .sheet(isPresented: $showSaved) { SavedView(content: content) }
        }
    }

    // MARK: Hero

    private var hero: some View {
        let overall = progress.progress(of: content.tips)
        let readCount = content.tips.filter { progress.isRead($0) }.count
        return VicePoster(
            eyebrow: "Unofficial field guide",
            title: "Lucia",
            subtitle: "\(readCount) of \(content.tips.count) tips read · updated \(content.updated)",
            height: 240,
            titleSize: 64
        ) {
            ZStack {
                Circle().fill(.black.opacity(0.35))
                ProgressRing(progress: overall, lineWidth: 6, tint: Theme.Vice.cyan)
                Text(overall, format: .percent.precision(.fractionLength(0)))
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(value: overall))
            }
            .frame(width: 60, height: 60)
        }
        .accessibilityLabel("Your Lucia file. \(readCount) of \(content.tips.count) tips read, \(Int((overall * 100).rounded())) percent.")
    }

    // MARK: Tip of the day

    private func tipOfTheDay(_ tip: Tip) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Tip of the day", subtitle: "A new one every morning")
            TipLink(tip: tip) {
                TipRow(tip: tip, tint: Theme.tint(named: content.category(for: tip)?.tint ?? ""), section: content.sectionNumber(of: tip))
            }
        }
    }

    // MARK: Unlock

    private var unlockBanner: some View {
        Button { showPaywall = true } label: {
            GlassCard(tint: .orange, interactive: true) {
                HStack(spacing: 14) {
                    Image(systemName: "lock.open.fill")
                        .font(.title2)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Unlock all \(content.tips.count) tips")
                            .font(.headline)
                        Text("One-time purchase · \(purchases.displayPrice) · No subscription")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the Full Guide purchase screen")
    }

    // MARK: Hidden gems

    private var hiddenGems: some View {
        let gems = content.tips.filter(\.hiddenGem)
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Hidden gems", subtitle: "Things most players never find")
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 12) {
                    LazyHStack(spacing: 12) {
                        ForEach(gems) { tip in
                            TipLink(tip: tip) {
                                GemCard(tip: tip, category: content.category(for: tip))
                            }
                        }
                    }
                    .scrollTargetLayout()
                }
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    // MARK: Categories

    private var categories: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Browse", subtitle: "\(content.categories.count) chapters of intel")
            GlassEffectContainer(spacing: Theme.spacing) {
                LazyVGrid(columns: columns, spacing: Theme.spacing) {
                    ForEach(content.categories) { category in
                        NavigationLink(value: category) {
                            CategoryTile(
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

    private var footer: some View {
        Text("Unofficial fan guide. Not affiliated with, endorsed by, or sponsored by Rockstar Games or Take-Two Interactive. Game titles and character names belong to their owners.")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Tiles

private struct CategoryTile: View {
    let number: Int
    let category: GuideCategory
    let count: Int
    let progress: Double

    var body: some View {
        let tint = Theme.tint(named: category.tint)
        GlassCard(tint: tint, interactive: true) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: category.symbol)
                        .font(.title2)
                        .foregroundStyle(tint)
                        .symbolRenderingMode(.hierarchical)
                    Spacer()
                    ProgressRing(progress: progress, lineWidth: 3, tint: tint)
                        .frame(width: 22, height: 22)
                }
                Text(category.title)
                    .font(.headline)
                    .lineLimit(2, reservesSpace: true)
                Text("Chapter \(number) · \(count) tips")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chapter \(number), \(category.title). \(count) tips. \(Int((progress * 100).rounded())) percent read.")
        .accessibilityAddTraits(.isButton)
    }
}

private struct GemCard: View {
    let tip: Tip
    let category: GuideCategory?

    @Environment(PurchaseManager.self) private var purchases
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        let tint = Theme.tint(named: category?.tint ?? "")
        let hidden = tip.spoiler && !progress.showSpoilers
        GlassCard(tint: tint, interactive: true) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(category?.title ?? "", systemImage: category?.symbol ?? "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(tint)
                        .lineLimit(1)
                    Spacer()
                    if !purchases.canRead(tip) {
                        Image(systemName: "lock.fill").foregroundStyle(.secondary).font(.caption)
                    }
                }
                Text(tip.title)
                    .font(.headline)
                    .lineLimit(2, reservesSpace: true)
                Text(hidden ? "Spoiler hidden" : tip.summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(3, reservesSpace: true)
            }
        }
        .frame(width: 260)
        .accessibilityElement(children: .combine)
    }
}
