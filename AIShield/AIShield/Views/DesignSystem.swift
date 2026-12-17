import SwiftUI

// MARK: - Liquid Glass with graceful fallback
//
// iOS 26 gets real Liquid Glass (`glassEffect`, glass button styles, morphing containers).
// iOS 17–18 get an ultra-thin material with a hairline highlight that reads the same way.
// Both respect Reduce Transparency automatically (the system swaps glass/material for opaque fills).

enum Metrics {
    static let cardRadius: CGFloat = 26
    static let rowRadius: CGFloat = 18
    static let spacing: CGFloat = 16
}

extension View {
    /// A floating glass surface.
    @ViewBuilder
    func glassSurface(cornerRadius: CGFloat = Metrics.cardRadius, tint: Color? = nil, interactive: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26.0, *) {
            self.glassEffect(interactive ? Glass.regular.tint(tint).interactive() : Glass.regular.tint(tint), in: shape)
        } else {
            self
                .background {
                    shape.fill(.ultraThinMaterial)
                    if let tint { shape.fill(tint.opacity(0.10)) }
                }
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.05)],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
        }
    }

    /// A glass capsule for chips and small badges.
    @ViewBuilder
    func glassCapsule(tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(Glass.regular.tint(tint), in: Capsule())
        } else {
            self.background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.75))
        }
    }

    @ViewBuilder
    func primaryGlassButton(tint: Color = .accentColor) -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glassProminent).tint(tint)
        } else {
            self.buttonStyle(.borderedProminent).tint(tint)
        }
    }

    @ViewBuilder
    func secondaryGlassButton() -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered)
        }
    }

    /// Hides the tab bar while scrolling down on iOS 26.
    @ViewBuilder
    func minimizingTabBar() -> some View {
        if #available(iOS 26.0, *) {
            self.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }
}

/// Groups glass shapes so they blend and morph into each other on iOS 26.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

// MARK: - Depth background

/// Soft, slowly drifting colour fields behind the glass. The tint follows the threat level,
/// so the whole screen quietly shifts from calm blue/green to amber or red.
///
/// The drift is a single repeating implicit animation on layer offsets, so Core Animation
/// interpolates it on the render server; the blurred layers are not re-rendered per frame.
struct AmbientBackground: View {
    var tint: Color
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drift = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let d: CGFloat = drift ? 1 : -1
            ZStack {
                blob(tint, size: w * 1.1)
                    .offset(x: -w * 0.25 + d * 26, y: -h * 0.28 - d * 20)
                blob(.accentColor, size: w * 0.95)
                    .offset(x: w * 0.35 - d * 24, y: -h * 0.05 + d * 28)
                blob(tint.mix(with: .purple, by: 0.4), size: w * 0.8)
                    .offset(x: -w * 0.1 + d * 32, y: h * 0.35 - d * 22)
            }
            .frame(width: w, height: h)
        }
        .background(scheme == .dark ? Color.black : Color(white: 0.96))
        .ignoresSafeArea()
        .animation(.smooth(duration: 1.2), value: tint)
        .onAppear { startDrift() }
        .onChange(of: reduceMotion) { _, _ in startDrift() }
        .accessibilityHidden(true)
    }

    private func startDrift() {
        guard !reduceMotion else {
            drift = false
            return
        }
        withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) { drift = true }
    }

    private func blob(_ color: Color, size: CGFloat) -> some View {
        Circle()
            .fill(color.opacity(scheme == .dark ? 0.38 : 0.28))
            .frame(width: size, height: size)
            .blur(radius: size * 0.28)
            .drawingGroup()
    }
}

extension Color {
    /// Simple sRGB mix, used for background tints. (Color.mix is iOS 18+.)
    func mix(with other: Color, by amount: Double) -> Color {
        let a = UIColor(self), b = UIColor(other)
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let k = CGFloat(amount)
        return Color(red: r1 + (r2 - r1) * k, green: g1 + (g2 - g1) * k, blue: b1 + (b2 - b1) * k, opacity: a1 + (a2 - a1) * k)
    }
}

// MARK: - Section header

struct SectionHeader: View {
    var title: String
    var symbol: String
    var trailing: String? = nil

    var body: some View {
        HStack {
            Label(title, systemImage: symbol)
                .font(.headline)
            Spacer()
            if let trailing {
                Text(trailing).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
        .accessibilityAddTraits(.isHeader)
    }
}
