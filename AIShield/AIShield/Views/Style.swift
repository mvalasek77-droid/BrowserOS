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

/// Circular 0–100 gauge.
struct ScoreRing: View {
    var value: Int
    var color: Color
    var symbol: String
    var size: CGFloat = 150

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.15), lineWidth: size * 0.08)
            Circle()
                .trim(from: 0, to: max(0.02, CGFloat(value) / 100))
                .stroke(color, style: StrokeStyle(lineWidth: size * 0.08, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.6), value: value)
            Image(systemName: symbol)
                .font(.system(size: size * 0.38))
                .foregroundStyle(color)
                .symbolRenderingMode(.hierarchical)
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Risk score \(value) out of 100")
    }
}
