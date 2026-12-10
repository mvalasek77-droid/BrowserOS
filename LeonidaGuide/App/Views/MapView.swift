import SwiftUI

/// A neon, schematic map of Vice City and its surroundings. Areas show a count bubble at full view;
/// tap one (or pinch) to zoom in and see each pin. Every pin opens the
/// section that explains it, and the same pins are listed below the map so
/// nothing depends on precise tapping.
struct MapView: View {
    let content: GuideContent

    @Environment(PurchaseManager.self) private var purchases
    @Environment(ProgressStore.self) private var progress
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var hiddenKinds: Set<MapPin.Kind> = []
    @State private var selectedID: String?
    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var mapSize: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero

    private static let maxZoom: CGFloat = 5
    /// Below this zoom, areas show a count bubble instead of single pins.
    private static let pinZoom: CGFloat = 2
    private static let focusZoom: CGFloat = 3

    private var map: GuideMap { content.map }

    private var visiblePins: [MapPin] {
        map.pins.filter(isVisible)
    }

    /// Kind filter plus the spoiler rule: a pin whose section is a spoiler
    /// stays off the map until spoilers are turned on, since titles are shown
    /// to everyone.
    private func isVisible(_ pin: MapPin) -> Bool {
        guard !hiddenKinds.contains(pin.kind) else { return false }
        if !progress.showSpoilers, content.tip(withID: pin.tip)?.spoiler == true { return false }
        return true
    }

    /// Spoiler rule only, for the chip counts (which ignore the kind filter).
    private func passesSpoilerRule(_ pin: MapPin) -> Bool {
        progress.showSpoilers || content.tip(withID: pin.tip)?.spoiler != true
    }

    private var selectedPin: MapPin? {
        guard let selectedID else { return nil }
        return visiblePins.first { $0.id == selectedID }
    }

    private var scale: CGFloat {
        min(max(zoom * pinch, 1), Self.maxZoom)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if map.pins.isEmpty {
                        ContentUnavailableView(
                            "No map yet",
                            systemImage: "map",
                            description: Text("This edition of the guide has no map.")
                        )
                    } else {
                        filterBar
                        mapCard
                        if let pin = selectedPin {
                            PinCard(content: content, pin: pin, area: map.area(withID: pin.area)) {
                                withAnimation(reduceMotion ? nil : .smooth) { selectedID = nil }
                            }
                            .transition(.blurReplace)
                        }
                        Label(map.note, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        pinList
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 32)
                .animation(reduceMotion ? nil : .smooth, value: selectedID)
            }
            .scrollIndicators(.hidden)
            .background(AmbientBackground())
            .navigationTitle("Map")
            .guideDestinations(content: content)
            .sensoryFeedback(.selection, trigger: selectedID)
            .sensoryFeedback(.impact(weight: .light), trigger: zoom)
        }
    }

    // MARK: Filters

    private var filterBar: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(MapPin.Kind.allCases) { kind in
                        let count = map.pins.filter { $0.kind == kind && passesSpoilerRule($0) }.count
                        if count > 0 {
                            KindChip(kind: kind, count: count, isOn: !hiddenKinds.contains(kind)) {
                                toggle(kind)
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func toggle(_ kind: MapPin.Kind) {
        withAnimation(reduceMotion ? nil : .smooth) {
            if hiddenKinds.contains(kind) {
                hiddenKinds.remove(kind)
            } else {
                hiddenKinds.insert(kind)
            }
        }
    }

    // MARK: Map

    private var mapCard: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let scale = self.scale
            ZStack(alignment: .topLeading) {
                MapArtwork(areas: map.areas)
                ForEach(map.areas) { area in
                    areaOverlay(area, size: size, scale: scale)
                }
            }
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .offset(clamped(pan + drag, scale: scale, size: size))
            .contentShape(.rect)
            .simultaneousGesture(magnifyGesture(size: size))
            .simultaneousGesture(panGesture(size: size), including: zoom > 1 ? .all : .subviews)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { mapSize = $0 }
        .aspectRatio(0.8, contentMode: .fit)
        .clipShape(.rect(cornerRadius: Theme.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius)
                .strokeBorder(LinearGradient(colors: [Theme.Vice.pink, Theme.Vice.cyan], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
        }
        .overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow(text: "Welcome to", color: Theme.Vice.cyan)
                NeonText(text: "Vice City", size: 30)
            }
            .padding(Theme.spacing)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .overlay(alignment: .bottomTrailing) { zoomControls }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Map of Vice City and its surroundings")
    }

    @ViewBuilder
    private func areaOverlay(_ area: MapArea, size: CGSize, scale: CGFloat) -> some View {
        let pins = visiblePins.filter { $0.area == area.id }
        let tint = Theme.tint(named: area.tint)
        if scale < Self.pinZoom {
            Group {
                if pins.isEmpty {
                    AreaLabel(name: area.name, tint: tint)
                } else {
                    Button {
                        focus(on: CGPoint(x: area.x, y: area.y), zoom: Self.focusZoom)
                    } label: {
                        ClusterBubble(name: area.name, count: pins.count, tint: tint)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(area.name), \(pins.count) spots")
                    .accessibilityHint("Zooms in on \(area.name).")
                }
            }
            .scaleEffect(1 / scale)
            .position(x: area.x * size.width, y: area.y * size.height)
        } else {
            AreaLabel(name: area.name, tint: tint)
                .scaleEffect(1 / scale)
                .position(x: area.x * size.width, y: (area.y - area.spreadY) * size.height - 22 / scale)
            ForEach(pins) { pin in
                if let point = map.positions[pin.id] {
                    Button {
                        selectedID = selectedID == pin.id ? nil : pin.id
                    } label: {
                        PinMarker(kind: pin.kind, isSelected: pin.id == selectedID)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(pin.title), \(pin.kind.label)")
                    .accessibilityAddTraits(pin.id == selectedID ? .isSelected : [])
                    .scaleEffect(1 / scale)
                    .position(x: point.x * size.width, y: point.y * size.height)
                    .zIndex(pin.id == selectedID ? 1 : 0)
                }
            }
        }
    }

    private var zoomControls: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                if zoom > 1 {
                    Button("Show all", systemImage: "arrow.down.right.and.arrow.up.left") {
                        focus(on: CGPoint(x: 0.5, y: 0.5), zoom: 1)
                    }
                    .transition(.blurReplace)
                }
                Button("Zoom out", systemImage: "minus") { changeZoom(by: 1 / 1.6) }
                    .disabled(zoom <= 1)
                Button("Zoom in", systemImage: "plus") { changeZoom(by: 1.6) }
                    .disabled(zoom >= Self.maxZoom)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
        }
        .padding(12)
    }

    // MARK: Gestures

    private func magnifyGesture(size: CGSize) -> some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, state, _ in state = value.magnification }
            .onEnded { value in
                let newZoom = min(max(zoom * value.magnification, 1), Self.maxZoom)
                pan = clamped(pan * (newZoom / zoom), scale: newZoom, size: size)
                zoom = newZoom
            }
    }

    private func panGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($drag) { value, state, _ in state = value.translation }
            .onEnded { value in pan = clamped(pan + value.translation, scale: zoom, size: size) }
    }

    private func changeZoom(by factor: CGFloat) {
        let newZoom = min(max(zoom * factor, 1), Self.maxZoom)
        withAnimation(reduceMotion ? nil : .smooth) {
            pan = clamped(pan * (newZoom / zoom), scale: newZoom, size: mapSize)
            zoom = newZoom
        }
    }

    /// Zooms so the unit-square point sits in the middle of the map.
    private func focus(on point: CGPoint, zoom newZoom: CGFloat) {
        let target = CGSize(width: (0.5 - point.x) * mapSize.width * newZoom,
                            height: (0.5 - point.y) * mapSize.height * newZoom)
        withAnimation(reduceMotion ? nil : .smooth) {
            zoom = newZoom
            pan = clamped(target, scale: newZoom, size: mapSize)
        }
    }

    /// Keeps the zoomed map covering the frame: no empty edges.
    private func clamped(_ offset: CGSize, scale: CGFloat, size: CGSize) -> CGSize {
        let maxX = (scale - 1) * size.width / 2
        let maxY = (scale - 1) * size.height / 2
        return CGSize(width: min(max(offset.width, -maxX), maxX),
                      height: min(max(offset.height, -maxY), maxY))
    }

    // MARK: List

    private var pinList: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(map.areas) { area in
                let pins = visiblePins.filter { $0.area == area.id }
                if !pins.isEmpty {
                    pinSection(title: area.name, tint: Theme.tint(named: area.tint), pins: pins)
                }
            }
            let others = map.unplacedPins.filter(isVisible)
            if !others.isEmpty {
                pinSection(title: "Other spots", tint: .secondary, pins: others)
            }
        }
    }

    private func pinSection(title: String, tint: Color, pins: [MapPin]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow(text: "\(title) · \(pins.count)", color: tint)
            GlassEffectContainer(spacing: 10) {
                VStack(spacing: 10) {
                    ForEach(pins) { pin in
                        if let tip = content.tip(withID: pin.tip) {
                            TipLink(tip: tip) {
                                PinRow(pin: pin, isLocked: !purchases.canRead(tip))
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Pieces

private func + (lhs: CGSize, rhs: CGSize) -> CGSize {
    CGSize(width: lhs.width + rhs.width, height: lhs.height + rhs.height)
}

private func * (lhs: CGSize, rhs: CGFloat) -> CGSize {
    CGSize(width: lhs.width * rhs, height: lhs.height * rhs)
}

private struct KindChip: View {
    let kind: MapPin.Kind
    let count: Int
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        let tint = Theme.tint(named: kind.tint)
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: kind.symbol)
                    .foregroundStyle(isOn ? tint : Color.secondary)
                Text(kind.label)
                Text(count, format: .number)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .opacity(isOn ? 1 : 0.55)
            .glassEffect(.regular.tint(isOn ? tint.opacity(0.25) : Color.clear).interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(kind.label), \(count)")
        .accessibilityValue(isOn ? "Shown" : "Hidden")
        .accessibilityAddTraits(.isToggle)
    }
}

private struct PinMarker: View {
    let kind: MapPin.Kind
    let isSelected: Bool

    var body: some View {
        let tint = Theme.tint(named: kind.tint)
        Image(systemName: kind.symbol)
            .font(.system(size: isSelected ? 15 : 12, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: isSelected ? 34 : 26, height: isSelected ? 34 : 26)
            .background(Circle().fill(tint.gradient))
            .overlay(Circle().strokeBorder(.white.opacity(isSelected ? 1 : 0.75), lineWidth: isSelected ? 2.5 : 1.5))
            .shadow(color: tint.opacity(0.9), radius: isSelected ? 10 : 5)
            .frame(width: 44, height: 44) // Comfortable hit target.
            .contentShape(.circle)
    }
}

private struct ClusterBubble: View {
    let name: String
    let count: Int
    let tint: Color

    var body: some View {
        VStack(spacing: 3) {
            Text(count, format: .number)
                .font(.headline.monospacedDigit())
                .foregroundStyle(.white)
                .frame(minWidth: 36, minHeight: 36)
                .background(Circle().fill(tint.gradient))
                .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.5))
                .shadow(color: tint, radius: 8)
            AreaLabel(name: name, tint: .white)
        }
        .contentShape(.rect)
    }
}

private struct AreaLabel: View {
    let name: String
    let tint: Color

    var body: some View {
        Text(name.uppercased())
            .font(.caption2.weight(.heavy))
            .tracking(1.2)
            .foregroundStyle(tint)
            .shadow(color: .black.opacity(0.9), radius: 2)
            .shadow(color: tint.opacity(0.7), radius: 4)
            .fixedSize()
            .accessibilityHidden(true)
    }
}

private struct PinRow: View {
    let pin: MapPin
    let isLocked: Bool

    var body: some View {
        let tint = Theme.tint(named: pin.kind.tint)
        GlassCard(interactive: true) {
            HStack(spacing: 12) {
                Image(systemName: pin.kind.symbol)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(tint.gradient))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(pin.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(isLocked ? "Exact spot in the Full Guide" : pin.place)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: isLocked ? "lock.fill" : "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PinCard: View {
    let content: GuideContent
    let pin: MapPin
    let area: MapArea?
    let onClose: () -> Void

    @Environment(PurchaseManager.self) private var purchases

    var body: some View {
        let tint = Theme.tint(named: pin.kind.tint)
        let tip = content.tip(withID: pin.tip)
        let locked = tip.map { !purchases.canRead($0) } ?? true
        GlassCard(tint: tint) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Eyebrow(text: [pin.kind.label, area?.name].compactMap { $0 }.joined(separator: " · "), color: tint)
                        Text(pin.title)
                            .font(.title3.weight(.bold))
                    }
                    Spacer()
                    Button("Close", systemImage: "xmark", action: onClose)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                }
                Label(locked ? "The exact spot is in the Full Guide." : pin.place,
                      systemImage: locked ? "lock.fill" : "mappin.and.ellipse")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let tip {
                    TipLink(tip: tip) {
                        Label(locked ? "Unlock to read" : "Read the section", systemImage: locked ? "lock.open.fill" : "book.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .glassEffect(.regular.tint(tint.opacity(0.3)).interactive(), in: .capsule)
                    }
                }
            }
        }
    }
}

// MARK: - Artwork

/// The map drawing itself: neon coastline over a night sea. Shapes are
/// schematic and drawn in a unit square, so they scale to any width.
private struct MapArtwork: View {
    let areas: [MapArea]

    // Peninsula outline, clockwise from the north-west.
    private static let coast: [CGPoint] = [
        CGPoint(x: 0.02, y: 0.12), CGPoint(x: 0.16, y: 0.10), CGPoint(x: 0.30, y: 0.08), CGPoint(x: 0.45, y: 0.05),
        CGPoint(x: 0.62, y: 0.03), CGPoint(x: 0.76, y: 0.04), CGPoint(x: 0.85, y: 0.12), CGPoint(x: 0.88, y: 0.28),
        CGPoint(x: 0.92, y: 0.44), CGPoint(x: 0.95, y: 0.57), CGPoint(x: 0.94, y: 0.70), CGPoint(x: 0.89, y: 0.80),
        CGPoint(x: 0.81, y: 0.86), CGPoint(x: 0.72, y: 0.87), CGPoint(x: 0.63, y: 0.81), CGPoint(x: 0.53, y: 0.71),
        CGPoint(x: 0.47, y: 0.57), CGPoint(x: 0.45, y: 0.44), CGPoint(x: 0.47, y: 0.33), CGPoint(x: 0.40, y: 0.27),
        CGPoint(x: 0.30, y: 0.29), CGPoint(x: 0.18, y: 0.31), CGPoint(x: 0.08, y: 0.29), CGPoint(x: 0.02, y: 0.27)
    ]

    var body: some View {
        Canvas { context, size in
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * size.width, y: y * size.height) }

            // Sea.
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(
                    Gradient(colors: [Color(red: 0.02, green: 0.06, blue: 0.18), Theme.Vice.night, Color(red: 0.12, green: 0.03, blue: 0.22)]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height))
            )
            var grid = Path()
            let step = size.width / 12
            for x in stride(from: step, to: size.width, by: step) {
                grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: step, to: size.height, by: step) {
                grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(Theme.Vice.cyan.opacity(0.08)), lineWidth: 0.5)

            // Land: smoothed outline, barrier island and the Keys.
            var land = Path()
            let points = Self.coast.map { pt($0.x, $0.y) }
            land.move(to: mid(points[points.count - 1], points[0]))
            for (index, point) in points.enumerated() {
                land.addQuadCurve(to: mid(point, points[(index + 1) % points.count]), control: point)
            }
            land.closeSubpath()
            land.addRoundedRect(in: CGRect(x: 0.957 * size.width, y: 0.48 * size.height, width: 0.018 * size.width, height: 0.24 * size.height),
                                cornerSize: CGSize(width: 4, height: 4))
            for index in 0..<11 {
                let t = CGFloat(index) / 10
                let p = quad(pt(0.74, 0.885), pt(0.56, 0.985), pt(0.28, 0.935), t)
                let w = size.width * (0.045 - 0.02 * t)
                land.addEllipse(in: CGRect(x: p.x - w / 2, y: p.y - w * 0.18, width: w, height: w * 0.36))
            }

            context.drawLayer { glow in
                glow.addFilter(.blur(radius: 6))
                glow.stroke(land, with: .color(Theme.Vice.pink.opacity(0.85)), lineWidth: 4)
            }
            context.fill(land, with: .linearGradient(
                Gradient(colors: [Color(red: 0.26, green: 0.07, blue: 0.36), Color(red: 0.14, green: 0.04, blue: 0.24)]),
                startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            context.stroke(land, with: .color(Theme.Vice.pink), lineWidth: 1.2)

            // Area glows.
            for area in areas {
                let rect = CGRect(x: (area.x - area.spreadX * 1.5) * size.width, y: (area.y - area.spreadY * 1.5) * size.height,
                                  width: area.spreadX * 3 * size.width, height: area.spreadY * 3 * size.height)
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: 12))
                    layer.fill(Path(ellipseIn: rect), with: .color(Theme.tint(named: area.tint).opacity(0.35)))
                }
            }

            // Route 1: down the east coast and out along the Keys.
            var road = Path()
            road.move(to: pt(0.86, 0.48))
            road.addQuadCurve(to: pt(0.74, 0.87), control: pt(0.90, 0.76))
            road.addQuadCurve(to: pt(0.28, 0.935), control: pt(0.56, 0.985))
            context.stroke(road, with: .color(Theme.Vice.cyan.opacity(0.6)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
        }
        .accessibilityHidden(true)
    }

    private func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }

    private func quad(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        let u = 1 - t
        return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x,
                       y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
    }
}
