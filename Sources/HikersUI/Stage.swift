import HikersCore
import HikersRendering
import SwiftUI

extension Kind {
    // Ropes and bridges have their own guides. A balloon never lands.
    var showsLandingGuide: Bool { self != .bridge && self != .rope && self != .balloon }
}

struct Field {
    let rect: CGRect
    let size: CGSize
    let bin: CGRect
    let visible: CGRect
    func panelWidth(trailing: CGFloat, largeText: Bool) -> CGFloat? {
        let free = visible.maxX - rect.maxX - trailing
        return !largeText && free >= 260 ? min(540, free) : nil
    }

    var screen: CGRect {
        CGRect(
            origin: point(visible.origin),
            size: CGSize(width: visible.width / scale, height: visible.height / scale))
    }
    var viewport: CGRect {
        let clip = rect.intersection(visible)
        if clip.isNull { return CGRect(origin: .zero, size: size) }
        return CGRect(
            origin: point(clip.origin), size: CGSize(width: clip.width / scale, height: clip.height / scale))
    }
    let camera: Camera
    var scale: Double { rect.width / size.width }
    func point(_ p: CGPoint) -> CGPoint { Camera.map(p, in: rect, to: size) }

    static func photo(in area: CGSize, size: CGSize, camera: Camera, bin: CGRect) -> Field {
        Field(
            rect: camera.rect(size, in: area), size: size, bin: bin,
            visible: CGRect(origin: .zero, size: area), camera: camera)
    }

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
            bin: .null, visible: rect, camera: Camera())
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

struct SkyBackground: View, Equatable {
    let landscape: Landscape
    var body: some View {
        Canvas { canvas, _ in
            canvas.withCGContext { landscape.draw(in: $0) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
                Text(playText("photo.open")).font(.title3.bold()).foregroundStyle(.white)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75)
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
    let day: Almanac
    @Binding var overBox: Bool
    let selectPhoto: () -> Void
    let floating: Kind?
    let location: CGPoint
    let turnPage: (Int) -> Void
    @ViewState private var swipe = Swipe()
    @Environment(\.accessibilityReduceMotion) private var quiet
    @ViewState private var selected: Int?
    @ViewState private var start: CGPoint?
    @ViewState private var cameraStart: Camera?
    @ViewState private var motion = TouchTrace()
    @ViewState private var dragStarted = false
    @ViewState private var moved = false

    var body: some View {
        let frame = studio.frame
        let greeting =
            studio.onFrame && studio.game.grabbed == nil && studio.game.ripple == nil && start == nil
            ? SeasonalGesture(frame: frame, day: day, quiet: quiet) : nil
        ZStack(alignment: .topLeading) {
            Color.clear
            if studio.pageOffset != 0 {
                let direction = studio.pageOffset < 0 ? 1 : -1
                if let image = studio.neighbors[direction] {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                        .frame(width: field.visible.width, height: field.visible.height)
                        .offset(x: studio.pageOffset + Double(direction) * field.visible.width)
                }
            }
            ZStack {
                if let image = studio.image {
                    Image(decorative: image, scale: 1).resizable()
                        .frame(width: field.rect.width, height: field.rect.height)
                        .position(x: field.rect.midX, y: field.rect.midY)
                } else {
                    EmptyPrint(field: field, selectPhoto: selectPhoto)
                }
            }
            .clipped().offset(x: studio.pageOffset)
            Canvas { context, _ in
                context.translateBy(x: field.rect.minX, y: field.rect.minY)
                context.scaleBy(x: field.scale, y: field.scale)
                let bounds = CGRect(origin: .zero, size: field.size)
                context.clip(
                    to: Path(
                        studio.game.isThrowing || studio.game.grabbed != nil
                            ? bounds.union(field.screen) : bounds))
                if let draft = studio.draft {
                    for path in draft.paths { trace(path.points, &context, draft.erase ? .orange : .mint) }
                    trace(draft.stroke, &context, .yellow)
                } else {
                    context.withCGContext { cg in
                        let display = greeting.map { frame.showing($0.actor) } ?? frame
                        SceneRenderer.sprites(display, in: cg, reduceMotion: quiet)
                        if let greeting, let item = greeting.item {
                            cg.stamp(item, at: greeting.point, size: greeting.itemSize, alpha: greeting.alpha)
                        }
                    }
                    if !studio.reviewing {
                        drawGuide(&context)
                        drawContact(&context)
                    }
                    if let a = frame.actors.first(where: { $0.id == studio.game.grabbed }) {
                        if !a.kind.person {
                            let p = a.center
                            context.stroke(
                                Path(
                                    roundedRect: CGRect(x: p.x - 32, y: p.y - 39, width: 64, height: 78),
                                    cornerRadius: 10), with: .color(.yellow),
                                style: StrokeStyle(lineWidth: 3, dash: [12, 7]))
                        }
                    }
                }
            }.offset(x: studio.pageOffset)
            if !studio.reviewing { controls.id(studio.world.state.id) }
        }.clipped()
            .onChange(of: studio.world.state.id) { cancel() }
            .onDisappear { cancel() }
    }

    @ViewBuilder private var controls: some View {
        let surface = input.accessibilityElement(children: .ignore).accessibilityIdentifier("stage")
        if let draft = studio.draft {
            surface.accessibilityLabel(playText("path.edit"))
                .accessibilityValue(playText("count.paths", draft.paths.count))
                .accessibilityActions {
                    Button(playText("path.middle")) {
                        let size = field.size
                        studio.draft?.stroke = [0.15, 0.85].map {
                            CGPoint(x: size.width * $0, y: size.height / 2)
                        }
                        studio.draft?.erase = false
                        studio.draft?.finish()
                    }
                    ForEach(draft.paths.indices, id: \.self) { i in
                        Button(playText("path.remove", i + 1)) {
                            if studio.draft?.paths.indices.contains(i) == true {
                                studio.draft?.paths.remove(at: i)
                                studio.draft?.invalid = false
                                if studio.draft?.paths.isEmpty == true { studio.draft?.erase = false }
                            }
                        }
                    }
                }
        } else {
            let people = studio.game.population
            surface.accessibilityLabel(studio.onFrame ? playText("stage.frame") : playText("stage.photo"))
                .accessibilityValue(playText.counts(people: people, toys: studio.game.actors.count - people))
                .accessibilityActions {
                    ForEach(studio.directions.sorted(), id: \.self) { direction in
                        Button(playText(direction > 0 ? "photo.next" : "photo.previous")) {
                            turnPage(direction)
                        }
                    }
                    if studio.onFrame {
                        Button(playText("stage.call")) { studio.call(to: Simulation.printBounds.origin) }
                    }
                    ForEach(studio.game.actors.filter(\.visible)) { actor in
                        let name = playText.name(actor, in: studio.game.actors)
                        let riding = actor.support != nil
                        let floating = studio.game.actors.contains(where: { $0.tether == actor.id })
                        let action =
                            actor.kind == .balloon
                            ? playText("action.pop", name)
                            : playText(floating ? "action.jump" : "action.tap", name)
                        Button(riding ? playText("action.release", name) : action) {
                            studio.tap(actor.id)
                        }
                        if !studio.onFrame {
                            if studio.game.canGive(.balloon, to: actor) {
                                Button(playText("action.balloon", name)) {
                                    studio.give(.balloon, to: actor.id)
                                }
                            }
                            if studio.game.canGive(.rope, to: actor) {
                                Button(playText("action.rope", name)) { studio.give(.rope, to: actor.id) }
                            }
                            Button(playText("action.store", name)) { studio.putAway(actor.id) }
                        }
                    }
                }
        }
    }

    private func drawContact(_ context: inout GraphicsContext) {
        if let wave = studio.game.ripple {
            for ring in 0..<wave.strength {
                let progress = wave.age - 0.14 * Double(ring)
                if progress < 0 { continue }
                let radius = quiet ? 16 : 8 + 36 * progress
                var pixels = Path()
                for n in 0..<20 {
                    let angle = Double(n) * .pi / 10
                    let x = wave.point.x + cos(angle) * radius
                    let y = wave.point.y + sin(angle) * radius * 0.58
                    pixels.addRect(CGRect(x: x.rounded() - 2, y: y.rounded() - 2, width: 4, height: 4))
                }
                context.fill(pixels, with: .color(.white.opacity(1 - wave.age)))
            }
        }
        if let p = studio.game.palm {
            let line = Path(roundedRect: CGRect(x: p.x - 34, y: p.y, width: 68, height: 5), cornerRadius: 2)
            context.stroke(line, with: .color(.black.opacity(0.4)), lineWidth: 2)
            context.fill(line, with: .color(.white.opacity(0.8)))
        }
    }

    private func drawGuide(_ context: inout GraphicsContext) {
        guard !overBox else { return }
        let game = studio.game
        if studio.ropeHint != nil {
            for path in game.floors { trace(path.points, &context, .mint) }
        }
        let held = game.actors.first { $0.id == game.grabbed }
        let guide: LandingGuide?
        if let kind = floating ?? held?.kind {
            let p = held?.position ?? field.point(location)
            guard field.viewport.contains(p) else { return }
            if kind == .bridge {
                for path in game.paths { trace(path.points, &context, .mint) }
                if let span = game.bridge(near: p, in: field.viewport, scale: field.scale) {
                    trace(span.points, &context, .yellow)
                    for x in [span.left, span.right] { mark(span.at(x), &context) }
                }
                return
            }
            if kind == .rope && studio.ropeHint == nil {
                for path in game.floors { trace(path.points, &context, .mint) }
            }
            if kind == .rope, let point = game.ropeAnchor(near: p) {
                mark(point, &context)
                trace([point, p], &context, .yellow)
            }
            guard kind.showsLandingGuide else { return }
            guide = game.guide(for: kind, at: p)
        } else {
            guide = game.landingGuide
        }
        guard let guide else { return }
        let radius = 30 / field.scale
        let a = guide.path.at(guide.point.x - radius), b = guide.path.at(guide.point.x + radius)
        let interior = guide.path.points.filter { a.x < $0.x && $0.x < b.x }
        trace([a] + interior + [b], &context, .mint)
        mark(guide.point, &context)
    }

    private func mark(_ point: CGPoint, _ context: inout GraphicsContext) {
        let r = 4 / field.scale
        let dot = Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r))
        context.stroke(dot, with: .color(.black.opacity(0.65)), lineWidth: 3 / field.scale)
        context.fill(dot, with: .color(.yellow))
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
            FingerSurface(move: move, end: end, cancel: cancel, zoom: zoom) {
                moved || studio.game.pressing || studio.draft != nil
            }
        #else
            Color.clear.contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { event in
                        if NSEvent.modifierFlags.contains(.option) || cameraStart != nil {
                            zoom(1, event.translation, event.startLocation)
                        } else {
                            move(event.location, event.time.timeIntervalSinceReferenceDate)
                        }
                    }.onEnded { event in end(event.location, event.time.timeIntervalSinceReferenceDate) }
                )
                .simultaneousGesture(
                    MagnifyGesture().onChanged { event in
                        let anchor = CGPoint(
                            x: field.visible.width * event.startAnchor.x,
                            y: field.visible.height * event.startAnchor.y)
                        zoom(event.magnification, .zero, anchor)
                    }.onEnded { _ in cancel() })
        #endif
    }

    private func zoom(_ scale: Double, _ delta: CGSize, _ anchor: CGPoint) {
        guard !studio.onFrame, studio.draft == nil else { return }
        if cameraStart == nil { cancel(); cameraStart = field.camera }
        guard let original = cameraStart else { return }
        studio.camera = original.pinched(
            field.size, in: field.visible.size, about: anchor, scale: scale, delta: delta)
    }

    private func move(_ location: CGPoint, _ time: Double) {
        let p = field.point(location)
        if studio.draft != nil {
            if field.rect.contains(location) {
                studio.draft?.stroke.append(Terrain.confined(p, in: field.size))
            }
            return
        }
        if cameraStart != nil { return }
        if start == nil {
            start = location
            selected = field.rect.contains(location) ? studio.game.hit(at: p, radius: 22 / field.scale) : nil
        }
        guard let start else { return }
        motion.sample(location, at: time)
        if start.distance(to: location) >= (selected == nil ? Swipe.slop : 5) { moved = true }
        if let id = selected {
            if !dragStarted && moved { studio.grab(id); dragStarted = true }
            if dragStarted {
                overBox = field.bin.contains(location)
                studio.drag(
                    to: p.offset(0, -10 / field.scale),
                    feeling: motion.feeling, paused: studio.paused,
                    viewport: studio.onFrame ? nil : field.screen)
            }
        } else if !studio.onFrame {
            if studio.game.pressing {
                studio.game.touchSpace(at: p, moving: true)
            } else {
                let wasPending = swipe.isPending
                swipe.update(from: start, to: location)
                if swipe.isPending {
                    if field.rect.contains(start) { studio.game.touchSpace(at: p, moving: false) }
                } else {
                    if wasPending { studio.release(interrupted: true) }
                    studio.pageOffset = swipe.offset(width: field.visible.width, available: studio.directions)
                }
            }
        }
    }
    private func end(_ location: CGPoint, _ time: Double) {
        defer { clear() }
        if cameraStart != nil { return }
        if studio.draft != nil { studio.draft?.finish(); return }
        let p = field.point(location)
        if let selected {
            if dragStarted {
                motion.sample(location, at: time)
                studio.drag(
                    to: p.offset(0, -10 / field.scale), feeling: motion.feeling, paused: studio.paused,
                    viewport: studio.onFrame ? nil : field.screen)
                studio.finishDrag(
                    selected, overDock: field.bin.contains(location),
                    velocity: motion.velocity(scale: field.scale), feeling: motion.feeling,
                    viewport: studio.onFrame ? nil : field.screen, screenScale: field.scale)
            } else if studio.game.continuingCall(near: p) {
                studio.call(to: p)
            } else {
                studio.tap(selected)
            }
        } else if let start {
            motion.sample(location, at: time)
            if !studio.game.pressing && !studio.onFrame {
                swipe.update(from: start, to: location)
                if !swipe.isPending {
                    studio.release()
                    if let direction = swipe.destination(
                        width: field.visible.width,
                        speed: motion.velocity(scale: 1).x, available: studio.directions)
                    {
                        turnPage(direction)
                    } else {
                        rewind()
                    }
                    return
                }
            }
            let tap = !studio.game.pressing && start.distance(to: location) < Swipe.slop
            studio.release(velocity: motion.velocity(scale: field.scale))
            if tap && !moved {
                if studio.onFrame && field.photoRect.contains(start) {
                    if field.photoRect.contains(location) { selectPhoto() }
                } else if studio.onFrame || field.rect.contains(start) {
                    studio.call(to: p)
                }
            }
        }
    }
    private func rewind() {
        withAnimation(quiet ? nil : .easeOut(duration: 0.15)) { studio.pageOffset = 0 }
    }

    private func cancel() {
        rewind()
        studio.release(interrupted: true); studio.draft?.stroke = []
        clear()
    }
    private func clear() {
        motion = TouchTrace(); swipe = Swipe()
        cameraStart = nil; start = nil; selected = nil; dragStarted = false; moved = false; overBox = false
    }
}

#if os(iOS)
    private struct FingerSurface: UIViewRepresentable {
        let move: (CGPoint, Double) -> Void
        let end: (CGPoint, Double) -> Void
        let cancel: () -> Void
        let zoom: (Double, CGSize, CGPoint) -> Void
        let committed: () -> Bool

        func makeUIView(context: Context) -> Surface {
            let v = Surface()
            v.isMultipleTouchEnabled = true
            v.events = self
            return v
        }
        func updateUIView(_ view: Surface, context: Context) { view.events = self }

        final class Surface: UIView {
            var events: FingerSurface?
            private var pair: (CGPoint, Double)?
            private var primary: UITouch?
            private var single = false

            private func update(_ touches: Set<UITouch>, _ event: UIEvent?) {
                let active =
                    event?.touches(for: self)?.filter { $0.phase != .ended && $0.phase != .cancelled } ?? []
                if active.count >= 2 && pair == nil && events?.committed() == true {
                    single = true
                }
                if active.count >= 2 && !single {
                    let a = active.first!.location(in: self), b = active.dropFirst().first!.location(in: self)
                    let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                    let d = max(1, a.distance(to: b))
                    if pair == nil { pair = (mid, d) }
                    if let (center, baseline) = pair {
                        events?.zoom(
                            d / baseline, CGSize(width: mid.x - center.x, height: mid.y - center.y), center)
                    }
                } else if pair == nil {
                    if primary == nil && !single { primary = touches.first }
                    guard let primary, touches.contains(primary) else { return }
                    events?.move(primary.location(in: self), primary.timestamp)
                }
            }
            override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
                update(touches, event)
            }
            override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
                update(touches, event)
            }
            override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
                if let primary, touches.contains(primary), pair == nil {
                    events?.end(primary.location(in: self), primary.timestamp)
                    self.primary = nil
                }
                if event?.touches(for: self)?.contains(where: { $0.phase != .ended && $0.phase != .cancelled }
                ) == true {
                    return
                }
                if pair != nil { events?.cancel() }
                primary = nil; pair = nil; single = false
            }
            override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { clear() }
            private func clear() { events?.cancel(); primary = nil; pair = nil; single = false }
        }
    }
#endif
