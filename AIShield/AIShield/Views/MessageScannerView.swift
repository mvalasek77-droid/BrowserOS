import SwiftUI
import UIKit

struct MessageScannerView: View {
    @State private var text = ""
    @State private var analysis: MessageAnalysis?
    @FocusState private var editorFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Paste a text, email, DM or what a caller said. AI Shield checks it for the patterns used by AI-written phishing, voice-clone \"family emergency\" calls and deepfake payment scams. Everything stays on your phone.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $text)
                            .focused($editorFocused)
                            .frame(minHeight: 160)
                            .padding(8)
                            .scrollContentBackground(.hidden)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                        if text.isEmpty {
                            Text("e.g. \"Hi mom, it's me, I lost my phone. This is my new number. I need $500 in gift cards urgently, please don't tell dad.\"")
                                .foregroundStyle(.tertiary)
                                .padding(16)
                                .allowsHitTesting(false)
                        }
                    }

                    HStack {
                        Button {
                            if let s = UIPasteboard.general.string { text = s }
                        } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                        .buttonStyle(.bordered)

                        Button(role: .destructive) {
                            text = ""; analysis = nil
                        } label: { Label("Clear", systemImage: "xmark") }
                        .buttonStyle(.bordered)
                        .disabled(text.isEmpty)

                        Spacer()

                        Button {
                            editorFocused = false
                            withAnimation { analysis = MessageThreatAnalyzer.analyze(text) }
                        } label: { Label("Analyze", systemImage: "sparkle.magnifyingglass") }
                        .buttonStyle(.borderedProminent)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if let analysis {
                        AnalysisResultView(analysis: analysis)
                    }
                }
                .padding()
            }
            .navigationTitle("Check a Message")
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

struct AnalysisResultView: View {
    var analysis: MessageAnalysis

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                ScoreRing(value: analysis.score, color: analysis.verdict.color,
                          symbol: analysis.verdict == .likelySafe ? "checkmark" : "exclamationmark", size: 72)
                VStack(alignment: .leading, spacing: 4) {
                    Text(analysis.verdict.rawValue).font(.title2.bold()).foregroundStyle(analysis.verdict.color)
                    Text("Risk score \(analysis.score)/100").font(.subheadline).foregroundStyle(.secondary)
                }
            }

            if !analysis.signals.isEmpty {
                card(title: "Red flags") {
                    ForEach(analysis.signals) { signal in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(signal.name).font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("+\(signal.weight)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Text(signal.explanation).font(.caption).foregroundStyle(.secondary)
                            if !signal.evidence.isEmpty {
                                Text(signal.evidence.prefix(5).map { "“\($0)”" }.joined(separator: "  "))
                                    .font(.caption2).foregroundStyle(.orange)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            if !analysis.links.isEmpty {
                card(title: "Links") {
                    ForEach(analysis.links) { link in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Image(systemName: link.isSuspicious ? "link.badge.plus" : "link")
                                    .foregroundStyle(link.isSuspicious ? .red : .green)
                                Text(link.host).font(.subheadline.monospaced()).lineLimit(1)
                                Spacer()
                                Text(link.isSuspicious ? "Suspicious" : "No issues")
                                    .font(.caption).foregroundStyle(link.isSuspicious ? .red : .secondary)
                            }
                            ForEach(link.signals, id: \.self) { s in
                                Text("• \(s.reason)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            card(title: "What to do") {
                ForEach(analysis.advice, id: \.self) { tip in
                    Label(tip, systemImage: "hand.point.right").font(.subheadline)
                }
            }
        }
    }

    @ViewBuilder
    private func card<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}
