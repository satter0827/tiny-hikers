import HikersCore
import HikersRendering
import SwiftUI

struct Field {
    let rect: CGRect
    let size: CGSize
    let bin: CGRect
    let visible: CGRect
    var bottom: Double { bin.minY - 5 }
    var viewport: CGRect {
        let clip = rect.intersection(visible)
        if clip.isNull { return CGRect(origin: .zero, size: size) }
        return CGRect(
            origin: point(clip.origin), size: CGSize(width: clip.width / scale, height: clip.height / scale))
    }
    let camera: Camera
    var scale: Double { rect.width / size.width }
    func point(_ p: CGPoint) -> CGPoint { Camera.map(p, in: rect, to: size) }
}

struct Stage: View {
    let studio: Studio
    let field: Field
    @Binding var building: Bool
    @Binding var overBox: Bool
    @Environment(\.accessibilityReduceMotion) private var quiet
    @ViewState private var selected: Int?
    @ViewState private var start: CGPoint?
    @ViewState private var cameraStart: Camera?
    @ViewState private var dragStarted = false

    var body: some View {
        let frame = studio.frame
        let photo = Image(decorative: studio.draft?.image ?? studio.world.image, scale: 1)
        ZStack(alignment: .topLeading) {
            Color.clear
            photo.resizable().frame(width: field.rect.width, height: field.rect.height)
                .position(x: field.rect.midX, y: field.rect.midY)
            Canvas { context, _ in
                context.translateBy(x: field.rect.minX, y: field.rect.minY)
                context.scaleBy(x: field.scale, y: field.scale)
                context.clip(to: Path(CGRect(origin: .zero, size: field.size)))
                if let draft = studio.draft {
                    for path in draft.paths { trace(path.points, &context, draft.erase ? .orange : .mint) }
                    trace(draft.stroke, &context, .yellow)
                } else {
                    context.withCGContext { SceneRenderer.sprites(frame, in: $0, reduceMotion: quiet) }
                    if studio.ropeHint != nil && !studio.reviewing {
                        for r in studio.game.floors { trace(r.points, &context, .mint) }
                    }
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
                        if a.kind != .bridge && a.kind != .balloon,
                            let foot = studio.game.shadow(below: a.position, for: a.kind)
                        {
                            let path = Path(
                                ellipseIn: CGRect(x: foot.x - 16, y: foot.y - 4, width: 32, height: 8))
                            context.fill(path, with: .color(.black.opacity(0.45)))
                            context.stroke(path, with: .color(.yellow), lineWidth: 2 / field.scale)
                        }
                        let p = a.center
                        context.stroke(
                            Path(
                                roundedRect: CGRect(x: p.x - 32, y: p.y - 39, width: 64, height: 78),
                                cornerRadius: 10), with: .color(.yellow),
                            style: StrokeStyle(lineWidth: 3, dash: [12, 7]))
                    }
                }
            }
            if !studio.reviewing { controls }
        }.clipped()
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
                                if studio.draft?.paths.isEmpty == true { studio.draft?.erase = false }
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
            surface.accessibilityLabel("写真の遊び場")
                .accessibilityValue("隊員\(people)人、道具\(studio.game.actors.count - people)個")
                .accessibilityActions {
                    ForEach(studio.game.actors.filter(\.visible)) { actor in
                        let name = "\(actor.kind.name)\(actor.id)"
                        let riding =
                            actor.support != nil
                            || studio.game.actors.contains(where: { $0.tether == actor.id })
                        Button(riding ? "\(name)が手を離す" : "\(name)をタップ") { studio.game.tap(actor.id) }
                        if actor.kind.person {
                            Button("\(name)に風船を渡す") { studio.place(.balloon, at: actor.center) }
                            Button("\(name)にロープを渡す") { studio.place(.rope, at: actor.center) }
                        }
                        Button("\(name)をしまう") { studio.putAway(actor.id) }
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
        guard studio.draft == nil, studio.game.grabbed == nil else { return }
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
        if let id = selected {
            if !dragStarted && start.distance(to: location) >= 5 { studio.game.grab(id); dragStarted = true }
            if dragStarted {
                overBox = field.bin.contains(location)
                studio.game.drag(
                    to: p.offset(0, -10 / field.scale),
                    velocity: CGPoint(x: speed.width / field.scale, y: speed.height / field.scale))
            }
        } else {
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
                if field.bin.contains(location) {
                    studio.putAway(selected)
                } else {
                    if !studio.game.release(
                        velocity: CGPoint(x: speed.width / field.scale, y: speed.height / field.scale))
                    {
                        studio.ropeHint = UUID()
                    }
                }
            } else {
                studio.game.tap(selected)
            }
        } else if let start, start.distance(to: location) < 7 {
            studio.game.call(to: p)
        }
    }
    private func cancel() {
        studio.game.release(); studio.draft?.stroke = []
        cameraStart = nil; start = nil; selected = nil; dragStarted = false; overBox = false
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
