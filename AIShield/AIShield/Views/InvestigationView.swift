import SwiftUI

/// Live investigation: provider badge, the steps the AI chose to take, then its report.
struct InvestigationCard: View {
    let investigationCase: InvestigationCase
    /// Scan investigations describe verdicts as attack levels rather than scam levels.
    var isScan = false

    @EnvironmentObject private var investigator: Investigator
    @EnvironmentObject private var ai: AISettings
    @EnvironmentObject private var history: HistoryStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            switch investigator.phase {
            case .idle:
                idle
            case .running:
                timeline
            case .finished(let report):
                if !investigator.steps.isEmpty {
                    DisclosureGroup("What the AI checked (\(investigator.steps.count))") { timeline }
                        .font(.subheadline)
                        .tint(.secondary)
                }
                reportView(report)
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.bubble")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Try Again") { start() }.secondaryGlassButton()
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: Metrics.rowRadius, tint: ai.active.tint.opacity(0.08))
        .sensoryFeedback(trigger: investigator.phase) { _, new in
            if case .finished(let r) = new {
                switch r.verdict {
                case .likelyScam: return .error
                case .suspicious: return .warning
                case .likelySafe: return .success
                case nil: return .success
                }
            }
            return nil
        }
        .onChange(of: investigator.phase) { _, new in
            if case .finished(let r) = new, let v = r.verdict {
                AccessibilityNotification.Announcement("Investigation complete. \(label(for: v)).").post()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass.circle.fill")
                .font(.title2)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(ai.active.tint)
                .symbolEffect(.pulse, isActive: investigator.isRunning && !reduceMotion)
            VStack(alignment: .leading, spacing: 1) {
                Text("AI Investigation").font(.headline)
                HStack(spacing: 4) {
                    Image(systemName: ai.active.isOnDevice ? "lock.fill" : "icloud.fill")
                    Text(ai.active.isOnDevice ? "On-device · \(ai.active.displayName)"
                         : ai.active.isMaxRigor ? "Max · \(ai.active.displayName)" : "Ultra Protection · \(ai.active.displayName)")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
            }
            Spacer()
            if investigator.isRunning {
                Button("Stop") { investigator.cancel() }
                    .font(.subheadline)
                    .secondaryGlassButton()
            }
        }
    }

    private var idle: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(isScan
                 ? "The AI thinks like an attacker: how would someone breach this phone or network? Then it hunts for the traces each attack would leave and tells you whether this is real."
                 : "The AI thinks like the scammer: how would they try to get you? Then it hunts for the traces of each attack\(ai.active.supportsWebSearch ? ", searches the web" : "") and gives you a verdict.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Label("\(ai.active.huntDepth.name): \(huntDescription)", systemImage: "theatermasks")
                .font(.caption.weight(.medium))
                .foregroundStyle(ai.active.tint)
            if ai.active.isMaxRigor {
                Label("Max checks everything twice and can take several minutes. Usually $0.50–$4, billed by Anthropic, capped at \(ai.maxCostCap.formatted(.currency(code: "USD").precision(.fractionLength(0)))).",
                      systemImage: "dollarsign.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !ai.isReady(ai.active) {
                Label(ai.active.isOnDevice ? AppleIntelligence.availability.explanation : "Finish setting up \(ai.active.displayName) in Settings.",
                      systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Button {
                start()
            } label: {
                Label("Investigate", systemImage: "sparkle.magnifyingglass").frame(maxWidth: .infinity)
            }
            .primaryGlassButton(tint: ai.active.tint)
            .disabled(!ai.isReady(ai.active))
        }
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 10) {
            if investigator.steps.isEmpty && investigator.isRunning {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Reading the case…").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            ForEach(investigator.steps) { step in
                HStack(alignment: .top, spacing: 10) {
                    Group {
                        if step.status == .running {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: step.symbol).foregroundStyle(ai.active.tint)
                        }
                    }
                    .frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title).font(.subheadline.weight(.medium))
                        if let detail = step.detail {
                            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
                .accessibilityElement(children: .combine)
            }
            if investigator.isRunning && !investigator.steps.isEmpty {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small).frame(width: 22)
                    Text("Weighing the evidence…").font(.caption).foregroundStyle(.secondary)
                }
            }
            if investigator.isRunning, investigator.provider.isMaxRigor {
                VStack(alignment: .leading, spacing: 4) {
                    if let cost = investigator.estimatedCostUSD {
                        Text("Estimated cost so far: \(cost.formatted(.currency(code: "USD"))) of your \(ai.maxCostCap.formatted(.currency(code: "USD").precision(.fractionLength(0)))) cap (billed by Anthropic)")
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    Text("Max investigations can take several minutes. Keep AI Threat Scan open.")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            }
        }
    }

    private func reportView(_ report: InvestigationReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let verdict = report.verdict {
                HStack(spacing: 8) {
                    Text(label(for: verdict))
                        .font(.title3.bold())
                        .foregroundStyle(verdict.color)
                    if let confidence = report.confidence {
                        Text("\(confidence) confidence")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .glassCapsule(tint: verdict.color.opacity(0.2))
                    }
                }
                .accessibilityElement(children: .combine)
            }
            Text(markdown(report.body))
                .font(.subheadline)
                .textSelection(.enabled)
            Label(report.provider.isOnDevice
                  ? "Answered by Apple Intelligence on this iPhone"
                  : "Answered by \(report.provider.displayName) · \(report.answeredBy ?? report.requestedModel ?? "")",
                  systemImage: report.provider.isOnDevice ? "lock.fill" : "cpu")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("investigation.answeredBy")
            if report.answeredByFallback {
                Label("\(report.provider.companyName) answered with a different model than \(report.requestedModel ?? "the one you chose"), usually because the chosen model declined this content.",
                      systemImage: "arrow.triangle.branch")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if let cost = report.estimatedCostUSD {
                Label("Estimated cost: \(cost.formatted(.currency(code: "USD"))), billed by \(report.provider.companyName) to your account.",
                      systemImage: "dollarsign.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("AI can make mistakes. Verify through a channel you trust before acting.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Button("Investigate Again") { start() }
                .font(.subheadline)
                .secondaryGlassButton()
        }
    }

    private var huntDescription: String {
        switch ai.active.huntDepth {
        case .focused: return "the \(HuntDepth.focused.minimumPaths) most likely attack paths"
        case .deep: return "\(HuntDepth.deep.minimumPaths)+ attack paths and the attacker's next moves"
        case .exhaustive: return "every attack path, the full attack chain and evasion tricks"
        }
    }

    private func label(for v: MessageAnalysis.Verdict) -> String {
        guard isScan else { return v.rawValue }
        switch v {
        case .likelyScam: return "Attack likely"
        case .suspicious: return "Needs attention"
        case .likelySafe: return "No attack found"
        }
    }

    private func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }

    private func start() {
        investigator.start(investigationCase, settings: ai, history: history)
    }
}

/// Sheet used from the dashboard to investigate the latest scan.
struct ScanInvestigationSheet: View {
    let report: ScanReport
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var investigator: Investigator

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground(tint: report.assessment.level.color)
                ScrollView {
                    InvestigationCard(investigationCase: .scan(report), isScan: true).padding()
                }
            }
            .navigationTitle("Investigate Scan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .onDisappear { investigator.cancel() }
    }
}
