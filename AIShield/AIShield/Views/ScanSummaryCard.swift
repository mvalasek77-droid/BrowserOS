import SwiftUI

/// "Here's what we checked and what it means", shown after every scan.
struct ScanSummaryCard: View {
    let report: ScanReport
    var startExpanded = false

    @State private var showChecks = false
    private var summary: ScanSummary { ScanSummaryBuilder.build(report) }

    var body: some View {
        let s = summary
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol(s.tone))
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(color(s.tone))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Scan Summary").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(s.headline).font(.title3.bold())
                }
            }

            Text(s.explanation).font(.subheadline)

            if !s.actions.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(s.tone == .alarm ? "Do this now" : "What to do").font(.headline)
                    ForEach(Array(s.actions.enumerated()), id: \.offset) { i, action in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(i + 1)")
                                .font(.caption.bold().monospacedDigit())
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(color(s.tone).gradient, in: Circle())
                                .accessibilityHidden(true)
                            Text(action).font(.subheadline)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Step \(i + 1). \(action)")
                    }
                }
            }

            if !s.innocentExplanations.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Could be harmless", systemImage: "questionmark.circle").font(.subheadline.weight(.semibold))
                    ForEach(s.innocentExplanations, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(cornerRadius: 14)
            }

            if !s.tips.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Stay safe", systemImage: "lightbulb").font(.subheadline.weight(.semibold))
                    ForEach(s.tips, id: \.self) { Text("• \($0)").font(.caption).foregroundStyle(.secondary) }
                }
            }

            DisclosureGroup(isExpanded: $showChecks) {
                VStack(alignment: .leading, spacing: 12) {
                    let items = s.checkedByTier
                    let hasPaid = items.contains { $0.tier > .free }
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        // A heading where each plan's group starts: Max and Ultra in red, first.
                        if hasPaid && (index == 0 || items[index - 1].tier != item.tier) {
                            Text(item.tier == .free ? "Every plan" : "\(item.tier.name) checks")
                                .font(.caption.weight(.bold))
                                .textCase(.uppercase)
                                .foregroundStyle(item.tier == .free ? Color.secondary : Color.red)
                                .padding(.top, index == 0 ? 0 : 6)
                                .accessibilityAddTraits(.isHeader)
                        }
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: item.outcome?.symbol ?? "circle.dashed")
                                .foregroundStyle(item.outcome?.color ?? .secondary)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.name).font(.subheadline.weight(.semibold))
                                        .foregroundStyle(item.tier > .free ? Color.red : Color.primary)
                                    if item.tier > .free {
                                        Text(item.tier.name.uppercased())
                                            .font(.caption2.weight(.heavy))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.red, in: Capsule())
                                            .accessibilityLabel("\(item.tier.name) plan")
                                    }
                                }
                                Text(item.lookedFor).font(.caption).foregroundStyle(.secondary)
                                Label {
                                    Text("Attacker's move we hunted for: \(item.attackerMove)")
                                } icon: {
                                    Image(systemName: "theatermasks")
                                }
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                Text(item.outcome == nil ? item.result : "Result: \(item.result)")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(item.outcome.map { $0 >= .warning ? $0.color : Color.secondary } ?? .secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 8)
            } label: {
                Text("What we checked (\(s.checksRun) checks)").font(.subheadline.weight(.semibold))
            }
            .tint(.primary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: Metrics.rowRadius, tint: color(s.tone).opacity(0.10))
        .onAppear { showChecks = startExpanded }
        .accessibilityElement(children: .contain)
    }

    private func color(_ t: ScanSummary.Tone) -> Color {
        switch t {
        case .reassuring: return .green
        case .attention: return .orange
        case .alarm: return .red
        }
    }

    private func symbol(_ t: ScanSummary.Tone) -> String {
        switch t {
        case .reassuring: return "checkmark.seal.fill"
        case .attention: return "exclamationmark.bubble.fill"
        case .alarm: return "exclamationmark.octagon.fill"
        }
    }
}
