import SwiftUI

/// "How AI Threat Scan Works": chapter list with reading progress.
struct GuideView: View {
    @AppStorage("guide.readChapters") private var readRaw = ""
    private var read: Set<String> { Set(readRaw.split(separator: ",").map(String.init)) }

    var body: some View {
        ZStack {
            AmbientBackground(tint: .blue)
            ScrollView {
                VStack(spacing: Metrics.spacing) {
                    header
                    ForEach(Array(Guide.chapters.enumerated()), id: \.element.id) { index, chapter in
                        NavigationLink(value: chapter) {
                            ChapterRow(number: index + 1, chapter: chapter, isRead: read.contains(chapter.id))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding()
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("How AI Threat Scan Works")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: GuideChapter.self) { ChapterView(chapter: $0) }
    }

    private var header: some View {
        let done = Guide.chapters.filter { read.contains($0.id) }.count
        let total = Guide.chapters.count
        return VStack(alignment: .leading, spacing: 10) {
            Text("Your guide to staying safe")
                .font(.title2.bold())
            Text("Short chapters in plain language. Start at the top, or jump to what you need.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ProgressView(value: Double(done), total: Double(total)) {
                Text(done == total ? "Guide complete" : "\(done) of \(total) chapters read")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .tint(.blue)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(tint: Color.blue.opacity(0.10))
    }
}

private struct ChapterRow: View {
    let number: Int
    let chapter: GuideChapter
    let isRead: Bool

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: chapter.symbol)
                .font(.title3)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(chapter.tint)
                .frame(width: 44, height: 44)
                .glassSurface(cornerRadius: 14, tint: chapter.tint.opacity(0.18))
            VStack(alignment: .leading, spacing: 3) {
                Text("\(number). \(chapter.title)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(chapter.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                Text("\(chapter.minutes) min read")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            Image(systemName: isRead ? "checkmark.circle.fill" : "chevron.right")
                .foregroundStyle(isRead ? AnyShapeStyle(Color.green) : AnyShapeStyle(HierarchicalShapeStyle.tertiary))
        }
        .padding(14)
        .glassSurface(cornerRadius: Metrics.rowRadius)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(isRead ? "Read" : "Not read")
    }
}

/// One chapter, rendered from `GuideBlock`s, with a "next chapter" footer.
struct ChapterView: View {
    let chapter: GuideChapter

    @AppStorage("guide.readChapters") private var readRaw = ""
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var engine: ScanEngine
    @State private var showingUltra = false
    @State private var showingAISettings = false

    private var next: GuideChapter? {
        guard let i = Guide.chapters.firstIndex(of: chapter), i + 1 < Guide.chapters.count else { return nil }
        return Guide.chapters[i + 1]
    }

    var body: some View {
        ZStack {
            AmbientBackground(tint: chapter.tint)
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.spacing) {
                    HStack(spacing: 14) {
                        Image(systemName: chapter.symbol)
                            .font(.system(size: 30, weight: .semibold))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(chapter.tint)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(chapter.title).font(.title2.bold())
                            Text(chapter.summary).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.bottom, 4)

                    ForEach(Array(chapter.blocks.enumerated()), id: \.offset) { _, block in
                        render(block)
                    }

                    if let next {
                        NavigationLink(value: next) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Next").font(.caption).foregroundStyle(.secondary)
                                    Text(next.title).font(.headline)
                                }
                                Spacer()
                                Image(systemName: "arrow.right.circle.fill").font(.title2).foregroundStyle(next.tint)
                            }
                            .padding(16)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                        .glassSurface(cornerRadius: Metrics.rowRadius, interactive: true)
                        .padding(.top, 8)
                    }
                }
                .padding()
                .padding(.bottom, 24)
            }
        }
        .navigationTitle(chapter.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: markRead)
        .sheet(isPresented: $showingUltra) { UltraPaywallView() }
        .sheet(isPresented: $showingAISettings) {
            NavigationStack { AISettingsView() }
        }
    }

    @ViewBuilder
    private func render(_ block: GuideBlock) -> some View {
        switch block {
        case .text(let s):
            Text(markdown(s)).font(.body)
        case .heading(let s):
            Text(s).font(.title3.bold()).padding(.top, 6).accessibilityAddTraits(.isHeader)
        case .steps(let items):
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(i + 1)")
                            .font(.subheadline.bold().monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(chapter.tint.gradient, in: Circle())
                            .accessibilityHidden(true)
                        Text(markdown(item)).font(.body)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Step \(i + 1). \(String(markdown(item).characters))")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: Metrics.rowRadius)
        case .bullets(let items):
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Circle().fill(chapter.tint).frame(width: 6, height: 6).accessibilityHidden(true)
                        Text(markdown(item)).font(.body)
                    }
                }
            }
        case .tip(let s):
            callout(s, symbol: "lightbulb.fill", tint: .yellow, label: "Tip")
        case .warning(let s):
            callout(s, symbol: "exclamationmark.triangle.fill", tint: .orange, label: "Important")
        case .term(let title, let body):
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                Text(markdown(body)).font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: Metrics.rowRadius)
            .accessibilityElement(children: .combine)
        case .planComparison:
            PlanComparison()
        case .action(let action):
            Button {
                perform(action)
            } label: {
                Label(action.title, systemImage: action.symbol)
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 30)
            }
            .primaryGlassButton(tint: chapter.tint)
            .controlSize(.large)
            .padding(.top, 4)
        }
    }

    private func callout(_ text: String, symbol: String, tint: Color, label: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(tint).font(.title3).accessibilityHidden(true)
            Text(markdown(text)).font(.subheadline)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: Metrics.rowRadius, tint: tint.opacity(0.12))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label). \(String(markdown(text).characters))")
    }

    private func perform(_ action: GuideAction) {
        switch action {
        case .runScan:
            router.tab = .scan
            Task { await engine.runFullScan() }
        case .trySampleMessage:
            router.pendingMessage = Guide.sampleScam
            router.tab = .message
        case .openAISettings:
            showingAISettings = true
        case .showUltra:
            showingUltra = true
        }
    }

    private func markRead() {
        var set = Set(readRaw.split(separator: ",").map(String.init))
        set.insert(chapter.id)
        readRaw = set.sorted().joined(separator: ",")
    }

    private func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}
