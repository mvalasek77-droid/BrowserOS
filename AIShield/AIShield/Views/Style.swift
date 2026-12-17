import SwiftUI

extension Severity {
    var color: Color {
        switch self {
        case .pass: return .green
        case .info: return .blue
        case .warning: return .orange
        case .critical: return .red
        }
    }

    var symbol: String {
        switch self {
        case .pass: return "checkmark.shield.fill"
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .critical: return "xmark.octagon.fill"
        }
    }
}

extension ThreatLevel {
    var color: Color {
        switch self {
        case .secure: return .green
        case .elevated: return .orange
        case .underAttack: return .red
        }
    }

    var symbol: String {
        switch self {
        case .secure: return "checkmark.shield.fill"
        case .elevated: return "exclamationmark.shield.fill"
        case .underAttack: return "xmark.shield.fill"
        }
    }
}

extension FindingCategory {
    var symbol: String {
        switch self {
        case .network: return "wifi"
        case .device: return "iphone"
        case .message: return "text.bubble"
        }
    }
}

extension MessageAnalysis.Verdict {
    var color: Color {
        switch self {
        case .likelySafe: return .green
        case .suspicious: return .orange
        case .likelyScam: return .red
        }
    }
}

/// Circular 0–100 gauge with an optional radar sweep while work is in progress.
struct ScoreRing: View {
    var value: Int
    var color: Color
    var symbol: String
    var size: CGFloat = 150
    var isActive = false
    var accessibilityName = "Score"

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweep = false

    var body: some View {
        let line = max(6, size * 0.075)
        ZStack {
            Circle().stroke(color.opacity(0.15), lineWidth: line)
            Circle()
                .trim(from: 0, to: max(0.001, CGFloat(value) / 100))
                .stroke(AngularGradient(colors: [color.opacity(0.65), color], center: .center),
                        style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: color.opacity(0.45), radius: line * 0.8)
                .animation(.spring(response: 0.9, dampingFraction: 0.85), value: value)

            if isActive && !reduceMotion {
                Circle()
                    .trim(from: 0, to: 0.22)
                    .stroke(AngularGradient(colors: [.clear, color.opacity(0.9)], center: .center,
                                            startAngle: .degrees(0), endAngle: .degrees(80)),
                            style: StrokeStyle(lineWidth: line * 0.55, lineCap: .round))
                    .padding(-line * 1.1)
                    .rotationEffect(.degrees(sweep ? 360 : 0))
                    .onAppear {
                        sweep = false
                        withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { sweep = true }
                    }
                    .transition(.opacity)
            }

            VStack(spacing: size * 0.02) {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.26, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(color)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.pulse, isActive: isActive && !reduceMotion)
                if size >= 120 {
                    Text("\(value)")
                        .font(.system(size: size * 0.16, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(value)))
                        .animation(.snappy, value: value)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityName)
        .accessibilityValue(isActive ? "Scanning" : "\(value) out of 100")
    }
}
