import SwiftUI

/// Asks whether a VPN explains what the scan saw. VPNs route DNS through their own servers,
/// which looks like interception from inside the phone; an unknown VPN, though, is a threat.
struct VPNQuestionCard: View {
    let report: ScanReport
    @EnvironmentObject private var engine: ScanEngine
    @State private var answered: VPNAnswer?

    private var tunnelSeen: Bool { VPNContext.tunnelDetected(report.findings) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(tunnelSeen ? "Is this VPN yours?" : "Are you using a VPN?")
                    .font(.headline)
            } icon: {
                Image(systemName: "network.badge.shield.half.filled")
                    .foregroundStyle(.blue)
            }
            Text(tunnelSeen
                 ? "A VPN is on, and some of what we found is normal VPN behavior: VPNs like ExpressVPN, NordVPN and Mullvad send all DNS through their own servers. Did you install this VPN yourself?"
                 : "Some of what we found is normal for VPNs like ExpressVPN, NordVPN and Mullvad, which send all DNS through their own servers. Is a VPN on right now?")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            DisclosureGroup("Not sure? Check in two minutes") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(VPNContext.selfTestSteps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(index + 1)")
                                .font(.caption.weight(.bold))
                                .frame(width: 20, height: 20)
                                .glassSurface(cornerRadius: 10, tint: .blue.opacity(0.15))
                                .accessibilityHidden(true)
                            Text(step)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Step \(index + 1). \(step)")
                    }
                }
                .padding(.top, 6)
            }
            .font(.subheadline.weight(.medium))
            .tint(.blue)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(spacing: 8) { buttons }
            }
            Text(tunnelSeen
                 ? "We'll remember your answer for this VPN for \(VPNAnswerFreshness.days) days, then ask again. Change it any time in Settings."
                 : "Real interception, forged certificates and redirected sites are always reported, whatever you answer.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: Metrics.rowRadius, tint: .blue.opacity(0.10))
        .sensoryFeedback(.selection, trigger: answered)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var buttons: some View {
        Button {
            answer(.mine)
        } label: {
            Text(tunnelSeen ? "Yes, it's mine" : "Yes, I'm using a VPN").frame(maxWidth: .infinity)
        }
        .primaryGlassButton(tint: .blue)

        Button {
            answer(.notMine)
        } label: {
            Text(tunnelSeen ? "No, I don't know it" : "No").frame(maxWidth: .infinity)
        }
        .secondaryGlassButton()

        Button {
            answer(.notSure)
        } label: {
            Text("Not sure").frame(maxWidth: .infinity)
        }
        .secondaryGlassButton()
    }

    private func answer(_ a: VPNAnswer) {
        answered = a
        engine.answerVPNQuestion(a)
    }
}
