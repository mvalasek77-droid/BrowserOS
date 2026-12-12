import SwiftUI

/// A neon, schematic map of Leonida. Areas show a count bubble at full view;
/// tap one (or pinch, or double-tap) to zoom in and see each pin. Past the
/// base image's resolution the visible part is drawn from full-resolution
/// tiles, so the map stays sharp up to `maxZoom`. Every pin opens the
/// section that explains it, and the same pins are listed below the map so
/// nothing depends on precise tapping.
struct MapView: View {
    let content: GuideContent

    @Environment(PurchaseManager.self) private var purchases
    @Environment(ProgressStore.self) private var progress
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    @State private var hiddenKinds: Set<MapPin.Kind> = []
    @State private var selectedID: String?
    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var mapSize: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero

    private static let maxZoom: CGFloat = 10
    private static let zoomStep: CGFloat = 2
    /// Below this zoom, areas show a count bubble instead of single pins.
    private static let pinZoom: CGFloat = 2
    private static let focusZoom: CGFloat = 3
    /// District names appear from this zoom on.
    private static let labelZoom: CGFloat = 2.5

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
            let offset = clamped(pan + drag, scale: scale, size: size)
            ZStack(alignment: .topLeading) {
                Image("LeonidaMap")
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size.width, height: size.height)
                    .accessibilityHidden(true)
                if scale * size.width * displayScale > MapTiles.baseWidth {
                    MapTileLayer(visible: visibleRect(size: size, scale: scale, offset: offset), size: size)
                }
                if scale >= Self.labelZoom {
                    ForEach(map.labels) { label in
                        DistrictLabel(name: label.name)
                            .scaleEffect(1 / scale)
                            .position(x: label.x * size.width, y: label.y * size.height)
                            .transition(.opacity)
                    }
                }
                ForEach(map.areas) { area in
                    areaOverlay(area, size: size, scale: scale)
                }
            }
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .offset(offset)
            .contentShape(.rect)
            .simultaneousGesture(magnifyGesture(size: size))
            .simultaneousGesture(panGesture(size: size), including: zoom > 1 ? .all : .subviews)
            .simultaneousGesture(doubleTapGesture(size: size))
        }
        .coordinateSpace(.named(Self.frameSpace))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { mapSize = $0 }
        .aspectRatio(0.8, contentMode: .fit)
        .clipShape(.rect(cornerRadius: Theme.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius)
                .strokeBorder(LinearGradient(colors: [Theme.Vice.pink, Theme.Vice.cyan], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
        }
        .overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow(text: "State of", color: Theme.Vice.cyan)
                NeonText(text: "Leonida", size: 30)
            }
            .padding(Theme.spacing)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .overlay(alignment: .bottomTrailing) { zoomControls }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Map of Leonida")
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
                        focus(on: CGPoint(x: area.x, y: area.y), zoom: area.zoom.map { CGFloat($0) } ?? Self.focusZoom)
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
                Button("Zoom out", systemImage: "minus") { changeZoom(by: 1 / Self.zoomStep) }
                    .disabled(zoom <= 1)
                Button("Zoom in", systemImage: "plus") { changeZoom(by: Self.zoomStep) }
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

    private static let frameSpace = "mapFrame"

    /// Double-tap zooms in on the tapped spot; at full zoom it goes back out.
    private func doubleTapGesture(size: CGSize) -> some Gesture {
        SpatialTapGesture(count: 2, coordinateSpace: .named(Self.frameSpace))
            .onEnded { value in
                guard zoom < Self.maxZoom else {
                    focus(on: CGPoint(x: 0.5, y: 0.5), zoom: 1)
                    return
                }
                let offset = clamped(pan, scale: zoom, size: size)
                let point = CGPoint(
                    x: 0.5 + (value.location.x - size.width / 2 - offset.width) / (zoom * size.width),
                    y: 0.5 + (value.location.y - size.height / 2 - offset.height) / (zoom * size.height)
                )
                focus(on: point, zoom: min(zoom * Self.zoomStep, Self.maxZoom))
            }
    }

    /// The part of the map on screen, in unit coordinates. `scaleEffect`
    /// scales about the centre, then `offset` moves the result.
    private func visibleRect(size: CGSize, scale: CGFloat, offset: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        let x0 = 0.5 - (0.5 + offset.width / size.width) / scale
        let y0 = 0.5 - (0.5 + offset.height / size.height) / scale
        return CGRect(x: x0, y: y0, width: 1 / scale, height: 1 / scale)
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

/// Draws the full-resolution tiles that cover `visible` (unit coordinates)
/// over the base image. Only those few tiles are ever decoded.
private struct MapTileLayer: View {
    let visible: CGRect
    let size: CGSize

    var body: some View {
        let columns = MapTiles.range(visible.minX, visible.maxX, count: MapTiles.columns)
        let rows = MapTiles.range(visible.minY, visible.maxY, count: MapTiles.rows)
        let tileWidth = size.width / CGFloat(MapTiles.columns)
        let tileHeight = size.height / CGFloat(MapTiles.rows)
        ForEach(rows, id: \.self) { row in
            ForEach(columns, id: \.self) { column in
                if let image = MapTiles.image(row: row, column: column) {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: tileWidth, height: tileHeight)
                        .position(x: (CGFloat(column) + 0.5) * tileWidth,
                                  y: (CGFloat(row) + 0.5) * tileHeight)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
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

private struct DistrictLabel: View {
    let name: String

    var body: some View {
        Text(name)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.black.opacity(0.45), in: .capsule)
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
