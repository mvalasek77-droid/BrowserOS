import SwiftUI

struct SearchView: View {
    let content: GuideContent

    @State private var query = ""

    private var results: [Tip] { content.search(query) }
    private let suggestions = ["personality", "Kat", "Burim", "Thrax", "Vault", "Chapter 2", "suppressor", "cheats", "portal", "flamingo", "helicopter", "Tomás"]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if query.trimmingCharacters(in: .whitespaces).isEmpty {
                        SectionHeader(title: "Try searching for")
                        FlowChips(items: suggestions) { query = $0 }
                    } else if results.isEmpty {
                        ContentUnavailableView.search(text: query)
                            .padding(.top, 40)
                    } else {
                        Text("^[\(results.count) result](inflect: true)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        ForEach(results) { tip in
                            TipLink(tip: tip) {
                                TipRow(tip: tip, tint: Theme.tint(named: content.category(for: tip)?.tint ?? ""), section: content.sectionNumber(of: tip))
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 32)
                .animation(.smooth, value: query)
            }
            .background(AmbientBackground())
            .navigationTitle("Search")
            .searchable(text: $query, prompt: "Tips, places, mechanics")
            .guideDestinations(content: content)
        }
    }
}

/// Wrapping row of tappable suggestion chips.
private struct FlowChips: View {
    let items: [String]
    let onTap: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(items, id: \.self) { item in
                Button(item) { onTap(item) }
                    .buttonStyle(.glass)
            }
        }
    }
}

/// Minimal flow layout: places subviews left-to-right, wrapping as needed.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxX, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX; y += rowHeight + spacing; rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
