import SwiftUI

struct SavedView: View {
    let content: GuideContent
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dismiss) private var dismiss

    private var saved: [Tip] { content.tips.filter { progress.isSaved($0) } }

    var body: some View {
        NavigationStack {
            Group {
                if saved.isEmpty {
                    ContentUnavailableView(
                        "Nothing saved yet",
                        systemImage: "bookmark",
                        description: Text("Tap the bookmark on any tip to keep it here for your next session.")
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(saved) { tip in
                                TipLink(tip: tip) {
                                    TipRow(tip: tip, tint: Theme.tint(named: content.category(for: tip)?.tint ?? ""), section: content.sectionNumber(of: tip))
                                }
                                .contextMenu {
                                    Button("Remove from Saved", systemImage: "bookmark.slash", role: .destructive) {
                                        withAnimation(.smooth) { progress.toggleSaved(tip) }
                                    }
                                }
                                .transition(.blurReplace)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.bottom, 32)
                    }
                }
            }
            .background(AmbientBackground())
            .navigationTitle("Saved")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .guideDestinations(content: content)
        }
    }
}
