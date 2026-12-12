import SwiftUI

struct MessageScannerView: View {
    /// Long enough for any real message or email; keeps analysis instant on huge pastes.
    static let maxLength = 20_000

    @State private var text = ""
    @State private var analysis: MessageAnalysis?
    @StateObject private var investigator = Investigator()
    @EnvironmentObject private var ai: AISettings
    @EnvironmentObject private var history: HistoryStore
    @EnvironmentObject private var router: AppRouter
    @FocusState private var editorFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground(tint: analysis?.verdict.color ?? .purple)
                ScrollView {
                    VStack(alignment: .leading, spacing: Metrics.spacing) {
                        Text(ai.active.isOnDevice
                             ? "Paste a text, email, DM or what a caller said. Checked on this iPhone only."
                             : "Paste a text, email, DM or what a caller said. AI investigations use \(ai.active.displayName) (Ultra Protection).")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)

                        editor
                        actions

                        if let analysis {
                            Group {
                                InvestigationCard(investigationCase: .message(trimmed, analysis))
                                AnalysisResultView(analysis: analysis)
                            }
                            .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .top)),
                                                    removal: .opacity))
                        }
                    }
                    .padding()
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Check a Message")
            .environmentObject(investigator)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editorFocused = false }
                }
            }
        }
        .sensoryFeedback(trigger: analysis) { _, new in
            switch new?.verdict {
            case .likelyScam: return .error
            case .suspicious: return .warning
            case .likelySafe: return .success
            case nil: return nil
            }
        }
        .onAppear(perform: consumePendingMessage)
        .onChange(of: router.pendingMessage) { _, _ in consumePendingMessage() }
        .onChange(of: text) { _, new in
            if new.count > Self.maxLength { text = String(new.prefix(Self.maxLength)) }
            if analysis != nil {
                investigator.reset()
                withAnimation(.smooth) { analysis = nil }
            }
        }
    }

    private func consumePendingMessage() {
        guard let pending = router.pendingMessage else { return }
        router.pendingMessage = nil
        text = pending
    }

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .focused($editorFocused)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 170)
                .padding(10)
                .accessibilityLabel("Message to check")
            if text.isEmpty {
                Text("e.g. \u{201C}Hi mom, it's me, I lost my phone. This is my new number. I need $500 in gift cards urgently, please don't tell dad.\u{201D}")
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 18)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .glassSurface(cornerRadius: Metrics.rowRadius, tint: editorFocused ? Color.accentColor.opacity(0.10) : nil)
        .overlay(alignment: .bottomTrailing) {
            if text.count > Self.maxLength / 2 {
                Text("\(text.count) / \(Self.maxLength)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(10)
            }
        }
    }

    private var actions: some View {
        GlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                // PasteButton reads the clipboard without iOS's "Allow Paste" prompt.
                PasteButton(payloadType: String.self) { strings in
                    guard let first = strings.first else { return }
                    Task { @MainActor in text = first }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.capsule)
                .accessibilityLabel("Paste")

                if !text.isEmpty {
                    Button {
                        investigator.reset()
                        withAnimation(.smooth) { text = ""; analysis = nil }
                    } label: {
                        Label("Clear", systemImage: "xmark")
                    }
                    .secondaryGlassButton()
                    .transition(.scale.combined(with: .opacity))
                }

                Spacer()

                Button {
                    editorFocused = false
                    let input = trimmed
                    let result = MessageThreatAnalyzer.analyze(input)
                    investigator.reset()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.82)) {
                        analysis = result
                    }
                    // Proactive mode: anything not clearly safe gets a full AI investigation.
                    if ai.autoInvestigate, result.verdict != .likelySafe, ai.isReady(ai.active) {
                        investigator.start(.message(input, result), settings: ai, history: history)
                    }
                } label: {
                    Label("Analyze", systemImage: "sparkle.magnifyingglass")
                        .font(.headline)
                }
                .primaryGlassButton()
                .disabled(trimmed.isEmpty)
            }
            .controlSize(.large)
            .animation(.smooth, value: text.isEmpty)
        }
    }
}

struct AnalysisResultView: View {
    var analysis: MessageAnalysis

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            HStack(spacing: 18) {
                ScoreRing(value: analysis.score, color: analysis.verdict.color,
                          symbol: analysis.verdict.symbol, size: 84, accessibilityName: "Scam risk")
                VStack(alignment: .leading, spacing: 4) {
                    Text(analysis.verdict.rawValue)
                        .font(.title2.bold())
                        .foregroundStyle(analysis.verdict.color)
                    Text("Risk \(analysis.score) of 100 · \(analysis.signals.count) red flag\(analysis.signals.count == 1 ? "" : "s")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(18)
            .glassSurface(tint: analysis.verdict.color.opacity(0.14))
            .accessibilityElement(children: .combine)

            if !analysis.signals.isEmpty {
                card(title: "Red flags", symbol: "flag.fill") {
                    ForEach(analysis.signals) { signal in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(signal.name).font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("+\(signal.weight)")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .accessibilityLabel("adds \(signal.weight) points")
                            }
                            Text(signal.explanation).font(.caption).foregroundStyle(.secondary)
                            if !signal.evidence.isEmpty {
                                Text(signal.evidence.prefix(5).map { "\u{201C}\($0)\u{201D}" }.joined(separator: "  "))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.orange)
                            }
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            if !analysis.links.isEmpty {
                card(title: "Links", symbol: "link") {
                    ForEach(analysis.links) { link in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Image(systemName: link.isSuspicious ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                    .foregroundStyle(link.isSuspicious ? .red : .green)
                                Text(link.host.isEmpty ? link.original : link.host)
                                    .font(.subheadline.monospaced())
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text(link.isSuspicious ? "Suspicious" : "No issues")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(link.isSuspicious ? .red : .secondary)
                            }
                            ForEach(link.signals, id: \.self) { s in
                                Text("• \(s.reason)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            card(title: "What to do", symbol: "checklist") {
                ForEach(analysis.advice, id: \.self) { tip in
                    Label(tip, systemImage: "arrow.turn.down.right")
                        .font(.subheadline)
                        .labelStyle(TipLabelStyle())
                }
            }
        }
    }

    private func card<Content: View>(title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .glassSurface(cornerRadius: Metrics.rowRadius)
    }
}

private struct TipLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.foregroundStyle(.tint).font(.caption)
            configuration.title
        }
    }
}

extension MessageAnalysis.Verdict {
    var symbol: String {
        switch self {
        case .likelySafe: return "checkmark"
        case .suspicious: return "questionmark"
        case .likelyScam: return "exclamationmark"
        }
    }
}
