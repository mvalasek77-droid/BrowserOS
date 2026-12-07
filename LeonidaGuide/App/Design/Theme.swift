import SwiftUI

// MARK: - Theme
//
// A small, deliberate design system: one ambient background, one card
// primitive built on iOS 26 Liquid Glass, and semantic colours that adapt to
// light/dark mode and Increase Contrast automatically.

enum Theme {
    static let cornerRadius: CGFloat = 24
    static let smallCornerRadius: CGFloat = 14
    static let spacing: CGFloat = 16

    /// Brand accent: a Leonida sunset coral. Defined in the asset catalog
    /// (AccentColor) so it adapts per appearance; this mirrors it for code.
    static let accent = Color.accentColor

    static func tint(named name: String) -> Color {
        switch name {
        case "pink": .pink
        case "orange": .orange
        case "teal": .teal
        case "red": .red
        case "green": .green
        case "purple": .purple
        case "yellow": .yellow
        case "blue": .blue
        case "mint": .mint
        case "indigo": .indigo
        case "cyan": .cyan
        case "brown": .brown
        default: .accentColor
        }
    }

    static func color(for confidence: Confidence) -> Color {
        switch confidence {
        case .official: .blue
        case .confirmed: .green
        case .reported: .orange
        case .theory: .purple
        }
    }
}

// MARK: - Ambient background

/// Slow-moving sunset mesh behind the glass. Static when Reduce Motion is on.
struct AmbientBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            let drift = Float(sin(t / 6) * 0.08)
            MeshGradient(
                width: 3, height: 3,
                points: [
                    [0, 0], [0.5, 0], [1, 0],
                    [0, 0.5], [0.5 + drift, 0.5 - drift], [1, 0.5],
                    [0, 1], [0.5, 1], [1, 1]
                ],
                colors: palette
            )
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var palette: [Color] {
        if colorScheme == .dark {
            return [
                Color(red: 0.07, green: 0.05, blue: 0.16), Color(red: 0.20, green: 0.06, blue: 0.24), Color(red: 0.05, green: 0.10, blue: 0.20),
                Color(red: 0.32, green: 0.08, blue: 0.22), Color(red: 0.10, green: 0.06, blue: 0.18), Color(red: 0.03, green: 0.18, blue: 0.24),
                Color(red: 0.05, green: 0.04, blue: 0.10), Color(red: 0.24, green: 0.10, blue: 0.10), Color(red: 0.04, green: 0.06, blue: 0.12)
            ]
        }
        return [
            Color(red: 1.00, green: 0.86, blue: 0.80), Color(red: 1.00, green: 0.78, blue: 0.86), Color(red: 0.82, green: 0.92, blue: 1.00),
            Color(red: 1.00, green: 0.80, blue: 0.70), Color(red: 0.99, green: 0.95, blue: 0.93), Color(red: 0.74, green: 0.95, blue: 0.94),
            Color(red: 0.98, green: 0.90, blue: 0.86), Color(red: 1.00, green: 0.88, blue: 0.76), Color(red: 0.88, green: 0.93, blue: 1.00)
        ]
    }
}

// MARK: - Glass card

struct GlassCard<Content: View>: View {
    var tint: Color?
    var interactive = false
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(Theme.spacing)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(glass, in: .rect(cornerRadius: Theme.cornerRadius))
    }

    private var glass: Glass {
        var glass = Glass.regular
        if let tint { glass = glass.tint(tint.opacity(0.18)) }
        if interactive { glass = glass.interactive() }
        return glass
    }
}

// MARK: - Badges

struct ConfidenceBadge: View {
    let confidence: Confidence
    var compact = false

    var body: some View {
        Label(confidence.label, systemImage: confidence.symbol)
            .labelStyle(.titleAndIcon)
            .font(compact ? .caption2.weight(.semibold) : .caption.weight(.semibold))
            .foregroundStyle(Theme.color(for: confidence))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Theme.color(for: confidence).opacity(0.14), in: .capsule)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(confidence.label). \(confidence.explanation)")
    }
}

struct TagBadge: View {
    let text: String
    let systemImage: String
    var color: Color = .secondary

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.12), in: .capsule)
    }
}

// MARK: - Progress ring

struct ProgressRing: View {
    let progress: Double
    var lineWidth: CGFloat = 6
    var tint: Color = .accentColor

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth(duration: 0.6), value: progress)
        }
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
    }
}
