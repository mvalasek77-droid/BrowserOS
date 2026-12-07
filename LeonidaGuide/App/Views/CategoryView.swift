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
                            TipLink(tip: tip) { TipRow(tip: tip, tint: tint) }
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

    private var header: some View {
        let all = content.tips(in: category)
        let value = progress.progress(of: all)
        return HStack(spacing: 14) {
            Image(systemName: category.symbol)
                .font(.largeTitle)
                .foregroundStyle(tint)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 56, height: 56)
                .glassEffect(.regular.tint(tint.opacity(0.2)), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(category.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ProgressView(value: value)
                    .tint(tint)
                    .accessibilityLabel("\(category.title) progress")
                Text("\(all.filter { progress.isRead($0) }.count) of \(all.count) read")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
