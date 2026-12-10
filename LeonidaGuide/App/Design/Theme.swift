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

    /// Brand accent: a Vice hot pink. Defined in the asset catalog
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

    /// Miami palette: neon dusk at night, pastel Art Deco by day.
    private var palette: [Color] {
        if colorScheme == .dark {
            return [
                Color(red: 0.06, green: 0.02, blue: 0.16), Color(red: 0.30, green: 0.04, blue: 0.34), Color(red: 0.02, green: 0.12, blue: 0.26),
                Color(red: 0.42, green: 0.05, blue: 0.30), Color(red: 0.09, green: 0.03, blue: 0.20), Color(red: 0.00, green: 0.24, blue: 0.32),
                Color(red: 0.05, green: 0.02, blue: 0.12), Color(red: 0.34, green: 0.10, blue: 0.16), Color(red: 0.03, green: 0.07, blue: 0.16)
            ]
        }
        return [
            Color(red: 1.00, green: 0.80, blue: 0.88), Color(red: 1.00, green: 0.72, blue: 0.84), Color(red: 0.72, green: 0.94, blue: 1.00),
            Color(red: 1.00, green: 0.82, blue: 0.70), Color(red: 1.00, green: 0.95, blue: 0.95), Color(red: 0.62, green: 0.96, blue: 0.94),
            Color(red: 0.98, green: 0.86, blue: 0.92), Color(red: 1.00, green: 0.84, blue: 0.72), Color(red: 0.80, green: 0.90, blue: 1.00)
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

// MARK: - Guidebook typography
//
// The small, letter-spaced "eyebrow" and the big chapter numeral are what make
// a printed strategy guide feel like a book rather than a feed.

struct Eyebrow: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.bold))
            .tracking(1.2)
            .foregroundStyle(color)
    }
}

/// Two-digit chapter numeral ("07") set in a rounded monospaced face.
struct ChapterNumeral: View {
    let number: Int
    var tint: Color = .accentColor
    var size: CGFloat = 34

    var body: some View {
        Text(number, format: .number.precision(.integerLength(2)))
            .font(.system(size: size, weight: .heavy, design: .rounded).monospacedDigit())
            .foregroundStyle(tint.gradient)
            .accessibilityLabel("Chapter \(number)")
    }
}

// MARK: - Callouts

/// The boxed asides found in printed guides: strategy notes, secrets and
/// warnings about things that can be missed for good.
struct GuideCallout: View {
    enum Kind {
        case strategy, secret, caution

        var label: String {
            switch self {
            case .strategy: "Strategy"
            case .secret: "Secret"
            case .caution: "Caution"
            }
        }

        var symbol: String {
            switch self {
            case .strategy: "lightbulb.max.fill"
            case .secret: "diamond.fill"
            case .caution: "exclamationmark.triangle.fill"
            }
        }

        var tint: Color {
            switch self {
            case .strategy: .teal
            case .secret: .pink
            case .caution: .orange
            }
        }
    }

    let kind: Kind
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: kind.symbol)
                .font(.title3)
                .foregroundStyle(kind.tint)
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Eyebrow(text: kind.label, color: kind.tint)
                Text(text)
                    .font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Theme.spacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) {
            // Coloured spine down the left edge, like a printed sidebar.
            UnevenRoundedRectangle(topLeadingRadius: Theme.smallCornerRadius, bottomLeadingRadius: Theme.smallCornerRadius)
                .fill(kind.tint)
                .frame(width: 4)
        }
        .glassEffect(.regular.tint(kind.tint.opacity(0.14)), in: .rect(cornerRadius: Theme.smallCornerRadius))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(kind.label): \(text)")
    }
}

// MARK: - Stat strip

/// A row of figures ("25 chapters · 286 sections"), used on the cover and on
/// chapter openers.
struct StatStrip: View {
    struct Item: Identifiable {
        let value: Int
        let label: String
        var id: String { label }
    }

    let items: [Item]
    var tint: Color = .accentColor

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                VStack(spacing: 2) {
                    Text(item.value, format: .number)
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundStyle(tint)
                        .contentTransition(.numericText(value: Double(item.value)))
                    Text(item.label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
