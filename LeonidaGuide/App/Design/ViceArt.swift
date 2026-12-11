import SwiftUI

// MARK: - Vice palette
//
// Neon-on-sunset colours for the 80s Miami look. Everything here is drawn in
// code: no game art, logos or fonts, so nothing belongs to Rockstar.

extension Theme {
    enum Vice {
        static let pink = Color(red: 1.00, green: 0.18, blue: 0.56)
        static let cyan = Color(red: 0.00, green: 0.88, blue: 1.00)
        static let purple = Color(red: 0.50, green: 0.20, blue: 1.00)
        static let orange = Color(red: 1.00, green: 0.56, blue: 0.24)
        static let sun = Color(red: 1.00, green: 0.88, blue: 0.36)
        static let night = Color(red: 0.05, green: 0.02, blue: 0.13)
    }
}

// MARK: - Neon headline

/// Heavy italic headline with a gradient fill and a soft neon glow.
struct NeonText: View {
    let text: String
    var size: CGFloat = 44
    var colors: [Color] = [Theme.Vice.sun, Theme.Vice.pink]
    var lineLimit = 1

    @ScaledMetric(relativeTo: .largeTitle) private var dynamicScale: CGFloat = 1

    var body: some View {
        let points = size * min(dynamicScale, 1.5)
        Text(text)
            .font(.system(size: points, weight: .black, design: .rounded))
            .italic()
            .foregroundStyle(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
            .shadow(color: (colors.last ?? Theme.Vice.pink).opacity(0.9), radius: points * 0.08)
            .shadow(color: (colors.last ?? Theme.Vice.pink).opacity(0.45), radius: points * 0.3)
            .lineLimit(lineLimit)
            .minimumScaleFactor(0.55)
            .multilineTextAlignment(.leading)
    }
}

// MARK: - Synthwave scene

/// Original illustration: striped sunset sun, neon perspective grid, palm
/// silhouettes and, at night, stars. Static, so it costs one draw and never
/// animates (kind to older GPUs and to Reduce Motion).
struct SynthwaveScene: View {
    /// Tints the lower half of the sun and the horizon glow.
    var accent: Color = Theme.Vice.pink
    var showPalms = true

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas(rendersAsynchronously: true) { context, size in
            let night = colorScheme == .dark
            let horizon = size.height * 0.64
            drawSky(in: &context, size: size, horizon: horizon, night: night)
            if night { drawStars(in: &context, size: size, horizon: horizon) }
            drawSun(in: &context, size: size, horizon: horizon)
            drawGround(in: &context, size: size, horizon: horizon, night: night)
            if showPalms { drawPalms(in: &context, size: size, night: night) }
        }
        .accessibilityHidden(true)
    }

    // MARK: Layers

    private func drawSky(in context: inout GraphicsContext, size: CGSize, horizon: CGFloat, night: Bool) {
        let colors: [Color] = night
            ? [Theme.Vice.night, Color(red: 0.28, green: 0.06, blue: 0.44), Color(red: 0.86, green: 0.18, blue: 0.52), Theme.Vice.orange]
            : [Color(red: 0.52, green: 0.86, blue: 1.00), Color(red: 1.00, green: 0.80, blue: 0.88), Color(red: 1.00, green: 0.66, blue: 0.56), Color(red: 1.00, green: 0.76, blue: 0.46)]
        context.fill(
            Path(CGRect(x: 0, y: 0, width: size.width, height: horizon)),
            with: .linearGradient(Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon))
        )
    }

    private func drawStars(in context: inout GraphicsContext, size: CGSize, horizon: CGFloat) {
        // Deterministic pseudo-random field so the sky never "jumps".
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next() -> CGFloat {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return CGFloat(seed >> 33) / CGFloat(UInt32.max >> 1)
        }
        for _ in 0..<60 {
            let point = CGPoint(x: next() * size.width, y: next() * horizon * 0.6)
            let radius = 0.5 + next() * 1.1
            context.fill(
                Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)),
                with: .color(.white.opacity(0.35 + Double(next()) * 0.5))
            )
        }
    }

    private func drawSun(in context: inout GraphicsContext, size: CGSize, horizon: CGFloat) {
        let radius = min(size.height * 0.46, size.width * 0.3)
        let center = CGPoint(x: size.width * 0.5, y: horizon)
        let disc = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

        // Glow behind the sun.
        context.drawLayer { glow in
            glow.addFilter(.blur(radius: radius * 0.35))
            glow.fill(Path(ellipseIn: disc.insetBy(dx: -radius * 0.1, dy: -radius * 0.1)), with: .color(accent.opacity(0.55)))
        }

        context.drawLayer { sun in
            sun.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: horizon)))
            sun.fill(
                Path(ellipseIn: disc),
                with: .linearGradient(Gradient(colors: [Theme.Vice.sun, Theme.Vice.orange, accent]),
                                      startPoint: CGPoint(x: center.x, y: disc.minY),
                                      endPoint: CGPoint(x: center.x, y: horizon))
            )
            // Classic striped cut-outs, thicker toward the horizon.
            sun.blendMode = .destinationOut
            var y = center.y - radius * 0.45
            var band: CGFloat = radius * 0.035
            while y < horizon {
                sun.fill(Path(CGRect(x: disc.minX, y: y, width: disc.width, height: band)), with: .color(.black))
                y += band * 2.6
                band *= 1.28
            }
        }
    }

    private func drawGround(in context: inout GraphicsContext, size: CGSize, horizon: CGFloat, night: Bool) {
        let ground = CGRect(x: 0, y: horizon, width: size.width, height: size.height - horizon)
        let floor: [Color] = night
            ? [Color(red: 0.16, green: 0.03, blue: 0.26), Theme.Vice.night]
            : [Color(red: 0.36, green: 0.16, blue: 0.48), Color(red: 0.16, green: 0.06, blue: 0.26)]
        context.fill(Path(ground), with: .linearGradient(Gradient(colors: floor), startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: size.height)))

        var grid = Path()
        let vanishing = CGPoint(x: size.width / 2, y: horizon)
        for step in 1...9 {
            let t = CGFloat(step) / 9
            let y = horizon + ground.height * t * t
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: size.width, y: y))
        }
        for k in -14...14 {
            grid.move(to: vanishing)
            grid.addLine(to: CGPoint(x: vanishing.x + CGFloat(k) * size.width * 0.11, y: size.height))
        }
        context.drawLayer { layer in
            layer.clip(to: Path(ground))
            layer.stroke(grid, with: .color(Theme.Vice.cyan.opacity(0.75)), lineWidth: 1)
        }

        // Neon horizon line with glow.
        var line = Path()
        line.move(to: CGPoint(x: 0, y: horizon))
        line.addLine(to: CGPoint(x: size.width, y: horizon))
        context.drawLayer { glow in
            glow.addFilter(.blur(radius: 4))
            glow.stroke(line, with: .color(accent), lineWidth: 4)
        }
        context.stroke(line, with: .color(.white.opacity(0.85)), lineWidth: 1)
    }

    private func drawPalms(in context: inout GraphicsContext, size: CGSize, night: Bool) {
        let silhouette = night ? Color(red: 0.03, green: 0.0, blue: 0.07) : Color(red: 0.20, green: 0.06, blue: 0.24)
        let h = size.height
        drawPalm(in: &context, base: CGPoint(x: size.width * 0.06, y: h), height: h * 0.86, lean: size.width * 0.07, color: silhouette)
        drawPalm(in: &context, base: CGPoint(x: size.width * 0.17, y: h), height: h * 0.58, lean: size.width * 0.03, color: silhouette)
        drawPalm(in: &context, base: CGPoint(x: size.width * 0.94, y: h), height: h * 0.78, lean: -size.width * 0.08, color: silhouette)
    }

    private func drawPalm(in context: inout GraphicsContext, base: CGPoint, height: CGFloat, lean: CGFloat, color: Color) {
        let top = CGPoint(x: base.x + lean, y: base.y - height)
        var trunk = Path()
        trunk.move(to: base)
        trunk.addQuadCurve(to: top, control: CGPoint(x: base.x + lean * 0.15, y: base.y - height * 0.55))
        context.stroke(trunk, with: .color(color), style: StrokeStyle(lineWidth: max(2, height * 0.055), lineCap: .round))

        // Fronds: tapered leaves that arch up from the crown and droop at the tips.
        let length = height * 0.45
        let width = max(2, height * 0.05)
        let fronds: [(dx: CGFloat, reach: CGFloat, lift: CGFloat, droop: CGFloat)] = [
            (-1, 1.0, 0.35, 0.55), (-1, 0.8, 0.5, 0.15), (-0.5, 0.55, 0.55, -0.05), (0.5, 0.55, 0.55, -0.05),
            (1, 0.8, 0.5, 0.15), (1, 1.0, 0.35, 0.55), (-1, 0.6, 0.1, 0.75), (1, 0.6, 0.1, 0.75)
        ]
        for frond in fronds {
            let control = CGPoint(x: top.x + frond.dx * length * frond.reach * 0.5, y: top.y - length * frond.lift)
            let tip = CGPoint(x: top.x + frond.dx * length * frond.reach, y: top.y + length * frond.droop)
            context.fill(leaf(from: top, control: control, to: tip, width: width), with: .color(color))
        }
    }

    /// A leaf outline along a quadratic curve, widest a third of the way out.
    private func leaf(from start: CGPoint, control: CGPoint, to end: CGPoint, width: CGFloat) -> Path {
        func point(_ t: CGFloat) -> CGPoint {
            let u = 1 - t
            return CGPoint(x: u * u * start.x + 2 * u * t * control.x + t * t * end.x,
                           y: u * u * start.y + 2 * u * t * control.y + t * t * end.y)
        }
        let steps = 16
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let a = point(max(t - 0.02, 0)), b = point(min(t + 0.02, 1))
            let dx = b.x - a.x, dy = b.y - a.y
            let n = max(hypot(dx, dy), 0.0001)
            let w = width * pow(sin(.pi * min(t * 1.15, 1)), 0.6) * (1 - t * 0.7)
            let p = point(t)
            left.append(CGPoint(x: p.x - dy / n * w, y: p.y + dx / n * w))
            right.append(CGPoint(x: p.x + dy / n * w, y: p.y - dx / n * w))
        }
        var path = Path()
        path.addLines(left + right.reversed())
        path.closeSubpath()
        return path
    }
}

// MARK: - Poster

/// A banner made from the synthwave scene with a neon title: used as the
/// hero on Home, the Guidebook cover, chapter openers, the map and paywall.
struct VicePoster<Accessory: View>: View {
    var eyebrow: String?
    let title: String
    var subtitle: String?
    var symbol: String?
    var accent: Color = Theme.Vice.pink
    var height: CGFloat = 220
    var titleSize: CGFloat = 46
    @ViewBuilder var accessory: Accessory

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            SynthwaveScene(accent: accent)
            // Scrim so text stays legible over the bright sun.
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                // The symbol sits inline with the eyebrow so a two-line title
                // can never push the text up underneath it.
                if eyebrow != nil || symbol != nil {
                    HStack(spacing: 8) {
                        if let symbol {
                            Image(systemName: symbol)
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(Theme.Vice.cyan)
                                .shadow(color: Theme.Vice.cyan, radius: 5)
                                .accessibilityHidden(true)
                        }
                        if let eyebrow {
                            Eyebrow(text: eyebrow, color: Theme.Vice.cyan)
                                .shadow(color: Theme.Vice.cyan.opacity(0.8), radius: 4)
                        }
                    }
                }
                NeonText(text: title, size: titleSize, lineLimit: 2)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(2)
                }
            }
            .padding(Theme.spacing)
        }
        .overlay(alignment: .topTrailing) {
            accessory.padding(Theme.spacing)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(.rect(cornerRadius: Theme.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius)
                .strokeBorder(LinearGradient(colors: [Theme.Vice.pink, Theme.Vice.cyan], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
                .shadow(color: Theme.Vice.pink.opacity(0.6), radius: 8)
        }
        .accessibilityElement(children: .combine)
    }
}

extension VicePoster where Accessory == EmptyView {
    init(eyebrow: String? = nil, title: String, subtitle: String? = nil, symbol: String? = nil,
         accent: Color = Theme.Vice.pink, height: CGFloat = 220, titleSize: CGFloat = 46) {
        self.init(eyebrow: eyebrow, title: title, subtitle: subtitle, symbol: symbol,
                  accent: accent, height: height, titleSize: titleSize) { EmptyView() }
    }
}
