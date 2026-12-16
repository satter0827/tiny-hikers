import HikersCore
import HikersRendering
import SwiftUI

struct Field {
    let rect: CGRect
    let size: CGSize
    let bottom: Double
    let camera: Camera
    var scale: Double { rect.width / size.width }
    func point(_ p: CGPoint) -> CGPoint { Camera.map(p, in: rect, to: size) }

    static func opening(in area: CGSize, insets: EdgeInsets) -> Field {
        let top = max(10, insets.top) + 44
        let height = max(1, area.height - top - insets.bottom)
        let width = max(1, area.width - insets.leading - insets.trailing)
        let side = min(560, height, width)
        let rect = CGRect(
            x: insets.leading + (width - side) / 2, y: top + (height - side) / 2,
            width: side, height: side)
        return Field(
            rect: rect, size: CGSize(width: Terrain.baseSide, height: Terrain.baseSide),
            bottom: area.height, camera: Camera(full: true))
    }

    var printRect: CGRect {
        Simulation.printBounds.applying(CGAffineTransform(scaleX: scale, y: scale))
            .offsetBy(dx: rect.minX, dy: rect.minY)
    }

    var photoRect: CGRect {
        let border = printRect.width * 0.038
        var inner = printRect.insetBy(dx: border, dy: border)
        inner.size.height -= border * 1.6
        return inner
    }
}

struct NightSky: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.035, green: 0.075, blue: 0.18),
                Color(red: 0.08, green: 0.17, blue: 0.33), Color(red: 0.04, green: 0.09, blue: 0.21),
            ],
            startPoint: .top, endPoint: .bottom
        )
        .overlay {
            Canvas { canvas, size in
                let stars: [(Double, Double)] = [
                    (0.12, 0.19), (0.26, 0.28), (0.59, 0.16),
                    (0.86, 0.29), (0.06, 0.55), (0.94, 0.6), (0.2, 0.8),
                    (0.42, 0.9), (0.82, 0.78), (0.75, 0.87),
                ]
                for (i, point) in stars.enumerated() {
                    let x = (size.width * point.0).rounded(), y = (size.height * point.1).rounded()
                    if i % 3 == 0 {
                        let light = GraphicsContext.Shading.color(Color(red: 1, green: 0.84, blue: 0.43))
                        canvas.fill(Path(CGRect(x: x - 4, y: y - 1, width: 8, height: 2)), with: light)
                        canvas.fill(Path(CGRect(x: x - 1, y: y - 5, width: 2, height: 10)), with: light)
                    } else {
                        canvas.fill(
                            Path(CGRect(x: x, y: y, width: 3, height: 3)), with: .color(.white.opacity(0.45)))
                    }
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct EmptyPrint: View {
    let field: Field
    let selectPhoto: () -> Void
    var body: some View {
        let rect = field.printRect
        let photo = field.photoRect
        RoundedRectangle(cornerRadius: 4)
            .fill(Color(red: 1, green: 0.985, blue: 0.94))
            .frame(width: rect.width, height: rect.height)
            .shadow(color: .black.opacity(0.24), radius: 0, y: 6)
            .position(x: rect.midX, y: rect.midY)
        Button(action: selectPhoto) {
            VStack(spacing: 12) {
                Image(decorative: Artwork.icons[0], scale: 1)
                    .resizable().interpolation(.none).scaledToFit()
                    .frame(height: rect.height * 0.29)
                Text("写真を選ぶ").font(.title3.bold()).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.65)
            }
            .frame(width: photo.width, height: photo.height)
            .background(Color(red: 0.12, green: 0.25, blue: 0.42))
        }
        .accessibilityIdentifier("photos")
        .position(x: photo.midX, y: photo.midY)
    }
}

struct Stage: View {
    let studio: Studio
    let field: Field
    @Binding var building: Bool
    @Binding var overBox: Bool
    let selectPhoto: () -> Void
    @Environment(\.accessibilityReduceMotion) private var quiet
    @ViewState private var selected: Int?
    @ViewState private var start: CGPoint?
    @ViewState private var cameraStart: Camera?
    @ViewState private var dragStarted = false
    @ViewState private var moved = false

    var body: some View {
        let frame = studio.frame
        ZStack(alignment: .topLeading) {
            Color.clear
            ZStack {
                if let image = studio.image {
                    Image(decorative: image, scale: 1).resizable()
                        .frame(width: field.rect.width, height: field.rect.height)
                        .position(x: field.rect.midX, y: field.rect.midY)
                        .transition(.scale(scale: 0.54).combined(with: .opacity))
                } else {
                    EmptyPrint(field: field, selectPhoto: selectPhoto)
                }
            }
            .animation(quiet ? nil : .easeOut(duration: 0.24), value: studio.onFrame)
            Canvas { context, _ in
                context.translateBy(x: field.rect.minX, y: field.rect.minY)
                context.scaleBy(x: field.scale, y: field.scale)
                context.clip(to: Path(CGRect(origin: .zero, size: field.size)))
                if let draft = studio.draft {
                    for path in draft.paths { trace(path.points, &context, draft.erase ? .orange : .mint) }
                    trace(draft.stroke, &context, .yellow)
                } else {
                    context.withCGContext { SceneRenderer.sprites(frame, in: $0, reduceMotion: quiet) }
                    if building {
                        for r in studio.game.paths { trace(r.points, &context, .white) }
                        if let anchor = studio.anchor {
                            context.fill(
                                Path(
                                    ellipseIn: CGRect(x: anchor.x - 8, y: anchor.y - 8, width: 16, height: 16)
                                ), with: .color(.yellow))
                        }
                    }
                    if let a = frame.actors.first(where: { $0.id == studio.game.grabbed }) {
                        let p = a.center
                        context.stroke(
                            Path(
                                roundedRect: CGRect(x: p.x - 32, y: p.y - 39, width: 64, height: 78),
                                cornerRadius: 10), with: .color(.yellow),
                            style: StrokeStyle(lineWidth: 3, dash: [12, 7]))
                    }
                }
            }
            if !studio.reviewing { controls.id(studio.world.state.id) }
        }.clipped()
            .onChange(of: studio.world.state.id) { cancel() }
            .onDisappear { cancel() }
    }

    @ViewBuilder private var controls: some View {
        let surface = input.accessibilityElement(children: .ignore).accessibilityIdentifier("stage")
        if let draft = studio.draft {
            surface.accessibilityLabel("足場を描く")
                .accessibilityValue("足場\(draft.paths.count)本")
                .accessibilityActions {
                    Button("写真の中央に足場を追加") {
                        let size = field.size
                        studio.draft?.stroke = [0.15, 0.85].map {
                            CGPoint(x: size.width * $0, y: size.height / 2)
                        }
                        studio.draft?.erase = false
                        studio.draft?.finish()
                    }
                    ForEach(draft.paths.indices, id: \.self) { i in
                        Button("足場\(i+1)を消す") {
                            if studio.draft?.paths.indices.contains(i) == true {
                                studio.draft?.paths.remove(at: i)
                            }
                        }
                    }
                }
        } else if building {
            surface.accessibilityLabel(studio.anchor == nil ? "橋の始点" : "橋の終点")
                .accessibilityActions {
                    ForEach(studio.game.paths.indices, id: \.self) { i in
                        let ridge = studio.game.paths[i]
                        Button("足場\(i+1)の左端") { bridge(at: ridge.at(ridge.left)) }
                        Button("足場\(i+1)の右端") { bridge(at: ridge.at(ridge.right)) }
                    }
                }
        } else {
            let people = studio.game.population
            surface.accessibilityLabel(studio.onFrame ? "写真のふち" : "写真の遊び場")
                .accessibilityValue("隊員\(people)人、道具\(studio.game.actors.count - people)個")
                .accessibilityActions {
                    if studio.onFrame {
                        Button("こびとを呼ぶ") { studio.game.call(to: Simulation.printBounds.origin) }
                    }
                    ForEach(studio.game.actors) { actor in
                        Button("\(actor.kind.name)\(actor.id)をタップ") { studio.game.tap(actor.id) }
                    }
                }
        }
    }

    private func bridge(at point: CGPoint) {
        studio.bridgePoint(point)
        if studio.anchor == nil { building = false }
    }

    private func trace(_ line: [CGPoint], _ c: inout GraphicsContext, _ color: Color) {
        var path = Path(); path.addLines(line)
        c.stroke(path, with: .color(.black.opacity(0.6)), lineWidth: 5 / field.scale)
        c.stroke(
            path, with: .color(color),
            style: StrokeStyle(lineWidth: 3 / field.scale, dash: [6 / field.scale, 3 / field.scale]))
    }

    @ViewBuilder private var input: some View {
        #if os(iOS)
            FingerSurface(move: move, end: end, cancel: cancel, zoom: zoom)
        #else
            Color.clear.contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { event in
                        if NSEvent.modifierFlags.contains(.option) || cameraStart != nil {
                            zoom(1, event.translation)
                        } else {
                            move(event.location, event.velocity)
                        }
                    }.onEnded { event in end(event.location, event.velocity) }
                )
                .simultaneousGesture(
                    MagnifyGesture().onChanged { zoom($0.magnification, .zero) }.onEnded { _ in cancel() })
        #endif
    }

    private func zoom(_ scale: Double, _ delta: CGSize) {
        guard !studio.onFrame, studio.draft == nil, studio.game.grabbed == nil else { return }
        if cameraStart == nil { studio.game.obstacle = nil; cameraStart = field.camera }
        guard let original = cameraStart else { return }
        studio.camera = Camera(
            zoom: (original.zoom * scale).bounded(1, 6),
            offset: CGSize(
                width: original.offset.width + delta.width, height: original.offset.height + delta.height))
    }

    private func move(_ location: CGPoint, _ speed: CGSize) {
        let p = field.point(location)
        if studio.draft != nil {
            if field.rect.contains(location) {
                studio.draft?.stroke.append(Terrain.confined(p, in: field.size))
            }
            return
        }
        if building || cameraStart != nil { return }
        if start == nil {
            start = location; selected = studio.game.hit(at: p, radius: 22 / field.scale)
        }
        guard let start else { return }
        if start.distance(to: location) >= 5 { moved = true }
        if let id = selected {
            if !dragStarted && moved { studio.game.grab(id); dragStarted = true }
            if dragStarted {
                overBox = !studio.onFrame && location.y >= field.bottom
                studio.game.drag(
                    to: p.offset(0, -10 / field.scale),
                    velocity: CGPoint(x: speed.width / field.scale, y: speed.height / field.scale))
            }
        } else if !studio.onFrame {
            studio.game.obstacle = p
        }
    }
    private func end(_ location: CGPoint, _ speed: CGSize) {
        defer { cancel() }
        if cameraStart != nil { return }
        if studio.draft != nil { studio.draft?.finish(); return }
        let p = field.point(location)
        if building {
            bridge(at: p)
        } else if let selected {
            if dragStarted {
                studio.finishDrag(
                    selected, overDock: location.y >= field.bottom,
                    velocity: CGPoint(x: speed.width / field.scale, y: speed.height / field.scale))
            } else {
                studio.game.tap(selected)
            }
        } else if let start, !moved, start.distance(to: location) < 7 {
            if studio.onFrame && field.photoRect.contains(start) {
                if field.photoRect.contains(location) { selectPhoto() }
            } else {
                studio.game.call(to: p)
            }
        }
    }
    private func cancel() {
        studio.game.release(); studio.draft?.stroke = []
        cameraStart = nil; start = nil; selected = nil; dragStarted = false; moved = false; overBox = false
    }
}

#if os(iOS)
    private struct FingerSurface: UIViewRepresentable {
        let move: (CGPoint, CGSize) -> Void
        let end: (CGPoint, CGSize) -> Void
        let cancel: () -> Void
        let zoom: (Double, CGSize) -> Void

        func makeUIView(context: Context) -> Surface {
            let v = Surface()
            v.isMultipleTouchEnabled = true
            v.events = self
            return v
        }
        func updateUIView(_ view: Surface, context: Context) { view.events = self }

        final class Surface: UIView {
            var events: FingerSurface?
            private var previous: CGPoint?
            private var timestamp = 0.0
            private var speed = CGSize.zero
            private var pair: (CGPoint, Double)?

            private func update(_ touches: Set<UITouch>, _ event: UIEvent?) {
                let active =
                    event?.touches(for: self)?.filter { $0.phase != .ended && $0.phase != .cancelled } ?? []
                if active.count >= 2 {
                    let a = active.first!.location(in: self), b = active.dropFirst().first!.location(in: self)
                    let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                    let d = max(1, a.distance(to: b))
                    if pair == nil { pair = (mid, d) }
                    if let (center, baseline) = pair {
                        events?.zoom(d / baseline, CGSize(width: mid.x - center.x, height: mid.y - center.y))
                    }
                } else if pair == nil, let t = touches.first {
                    let p = t.location(in: self)
                    let dt = max(0.008, t.timestamp - timestamp)
                    if let previous {
                        speed = CGSize(width: (p.x - previous.x) / dt, height: (p.y - previous.y) / dt)
                    }
                    previous = p; timestamp = t.timestamp; events?.move(p, speed)
                }
            }
            override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
                update(touches, event)
            }
            override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
                update(touches, event)
            }
            override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
                if let touch = touches.first, pair == nil {
                    events?.end(touch.location(in: self), touch.timestamp - timestamp > 0.09 ? .zero : speed)
                }
                if event?.touches(for: self)?.contains(where: { $0.phase != .ended && $0.phase != .cancelled }
                ) == true {
                    return
                }
                clear()
            }
            override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { clear() }
            private func clear() { events?.cancel(); pair = nil; previous = nil; speed = .zero }
        }
    }
#endif
