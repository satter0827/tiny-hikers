import CoreGraphics
import Foundation
import HikersCore
import HikersMedia
import HikersRendering
import Observation

struct Swipe {
    static let slop = 9.0
    private static let fraction = 0.18, flick = 500.0
    private var direction: Int?
    private var dx = 0.0
    var isPending: Bool { direction == nil }

    mutating func update(from start: CGPoint, to end: CGPoint) {
        dx = end.x - start.x
        if isPending && start.distance(to: end) >= Self.slop {
            direction = abs(dx) > abs(end.y - start.y) * 1.25 ? (dx < 0 ? 1 : -1) : 0
        }
        // Crossing back over the start cancels this turn, even with a neighbor on each side.
        if let direction, Double(direction) * dx >= 0 { dx = 0 }
    }
    func offset(width: Double, available: Set<Int>) -> Double {
        guard let direction, direction != 0 else { return 0 }
        return available.contains(direction) ? dx.bounded(-width, width) : dx.bounded(-80, 80) * 0.16
    }
    func destination(width: Double, speed: Double, available: Set<Int>) -> Int? {
        guard let direction, direction != 0, available.contains(direction),
            abs(dx) > width * Self.fraction
                || (abs(dx) > 2 * Self.slop && speed * dx > 0 && abs(speed) > Self.flick)
        else { return nil }
        return direction
    }
}

struct Camera: Equatable {
    var zoom = 1.0
    var offset = CGSize.zero
    var fill = false
    var overview: Bool { !fill && zoom == 1 }
    static let maxZoom = 6.0

    func rect(_ size: CGSize, in area: CGSize) -> CGRect {
        let sx = area.width / size.width, sy = area.height / size.height
        let scale = fill ? max(sx, sy) : min(sx, sy) * zoom
        let w = size.width * scale, h = size.height * scale
        func center(_ space: Double, _ shift: Double) -> Double {
            space > 0 ? space / 2 : (space / 2 + shift).bounded(space, 0)
        }
        return CGRect(
            x: center(area.width - w, offset.width), y: center(area.height - h, offset.height), width: w,
            height: h)
    }
    func pinched(_ size: CGSize, in area: CGSize, about anchor: CGPoint, scale: Double, delta: CGSize)
        -> Camera
    {
        let base = rect(size, in: area)
        let ratio = base.width / Camera().rect(size, in: area).width
        let zoom = (ratio * scale).bounded(1, max(Self.maxZoom, ratio))
        let factor = zoom / ratio
        // Preserve the photo coordinate under the original midpoint, even when starting in fill.
        return Camera(
            zoom: zoom,
            offset: CGSize(
                width: anchor.x + delta.width + (base.midX - anchor.x) * factor - area.width / 2,
                height: anchor.y + delta.height + (base.midY - anchor.y) * factor - area.height / 2))
    }

    static func map(_ point: CGPoint, in rect: CGRect, to size: CGSize) -> CGPoint {
        CGPoint(
            x: (point.x - rect.minX) * size.width / rect.width,
            y: (point.y - rect.minY) * size.height / rect.height)
    }
}

struct Draft {
    var paths: [Ridge]
    var trace: Trace?
    var erase = false {
        didSet { invalid = false }
    }
    var stroke = [CGPoint]()
    var invalid = false
    enum Instruction: String, CaseIterable {
        case draw, extend, erase, aim
    }
    var instruction: Instruction {
        if erase { return invalid ? .aim : .erase }
        return invalid ? .extend : .draw
    }
    mutating func finish() {
        defer { stroke = [] }
        if erase, let p = stroke.last, let hit = paths.nearest(p), hit.point.distance(to: p) < 34 {
            paths.remove(at: hit.index)
            if paths.isEmpty { erase = false }
            invalid = false
        } else if !erase, let path = Ridge(stroke) {
            paths.append(path); invalid = false
        } else {
            invalid = true
        }
    }
}

@MainActor @Observable final class Studio {
    private let store: WorldStore?
    private(set) var world: World
    // Keep just the original session, even when moving between several samples.
    private var home: (world: World, camera: Camera, paused: Bool, recording: Recording, deleted: Actor?)?
    var sampling: Bool { home != nil }
    var onFrame: Bool { world.image == nil && draft == nil }
    var recovering: Bool { onFrame && pendingRestore == nil }
    var canReset: Bool { !sampling && (!onFrame || store?.hasManifest == true) }
    var image: CGImage? { world.image }
    var original: URL? { personalWorld.state.original }
    var game: Simulation {
        get { world.state.game }
        set { world.state.game = newValue }
        _modify { yield &world.state.game }
    }
    var paused = false
    var camera = Camera()
    var draft: Draft?
    var clip: [Frame] = []
    var reviewing: Bool { !clip.isEmpty }
    var playing = false
    var index = 0
    var deleted: Actor?
    var anchor: CGPoint?
    enum Feedback: Equatable {
        case saveError, peopleLimit, itemLimit, chooseEnds, bridge(Terrain.BridgeIssue)
    }
    var feedback: Feedback?
    private var recovery: (photo: World, paused: Bool, trace: Trace?)?
    var awaitingRecovery: Bool { recovery != nil }
    var recoveryAsset: String? { recovery?.photo.state.asset }
    private var personalWorld: World { home?.world ?? world }
    var asset: String? { personalWorld.state.asset }
    var pendingRestore: World.State?
    var pageOffset = 0.0
    var neighbors: [Int: CGImage] = [:]
    var directions: Set<Int> = []
    var hasPhoto: Bool { personalWorld.image != nil }
    var ropeHint: UUID?
    var frozen: Bool { pageOffset != 0 || paused || draft != nil || reviewing }
    private var recording = Recording()
    private var time: Double?
    private var remainder = 0.0

    let diagnostics: Diagnostics?
    @ObservationIgnored private var motion: Trace?
    @ObservationIgnored private var dragTrace: Trace?
    @ObservationIgnored private var lastDelay = -Double.infinity
    @ObservationIgnored private var suspendedBy: Reason?

    // A deliberate pause in the UI timer isn't evidence of a hang.
    func noteSuspension(_ reason: Reason) {
        if suspendedBy == nil { suspendedBy = reason }
    }

    init(store: WorldStore? = nil, diagnostics: Diagnostics? = nil) {
        self.store = store
        self.diagnostics = diagnostics
        motion = diagnostics.map(Trace.init)
        if let state = try? store?.libraryState() {
            pendingRestore = state
            world = World()
            world.state.game.moveTeam(from: state.game)
            return
        }
        if let diagnostics {
            let trace = Trace(diagnostics)
            trace.record(.launch, .notice)
            world = trace.measure("Restore") { (try? store?.read()) ?? World() }
        } else {
            world = (try? store?.read()) ?? World()
        }
    }

    func checkpoint(_ trigger: Reason = .world, trace: Trace? = nil, recovering: Bool = false) throws {
        guard let store, case .photo = world.background else { return }
        if let trace = trace ?? operation() {
            trace.record(.checkpoint, .debug, Evidence(tick: game.tick, trigger: trigger))
            try trace.measure("Checkpoint") { try store.write(world) }
            if recovering { trace.record(.saveRecovered, .notice) }
        } else {
            try store.write(world)
        }
    }

    func reset() throws {
        let trace = operation()
        do { try store?.clear() } catch {
            trace?.record(.resetFailed, .error, reason: .cleanup, error: error)
            throw error
        }
        home = nil; pendingRestore = nil
        Trace.$current.withValue(trace) { replace(World()) }
    }

    private func operation() -> Trace? { diagnostics.map(Trace.init) }

    func grab(_ id: Int) {
        let trace = operation()
        let occupied = game.grabbed != nil
        game.grab(id)
        let actor = game.actors.first { $0.id == id }
        guard !occupied, game.grabbed == id else {
            trace?.record(
                .rejected, .notice, reason: actor == nil ? .missingActor : .placement,
                Evidence(tick: game.tick, actor: id))
            return
        }
        dragTrace = trace
        trace?.record(.grab, Evidence(tick: game.tick, actor: id, kind: actor?.kind, floor: actor?.floor))
    }

    func drag(to point: CGPoint, feeling: Double = 0, paused: Bool = false, viewport: CGRect? = nil) {
        // A deck is lifted on the first drag, before the player decides where to drop it.
        guard let trace = dragTrace, let id = game.grabbed,
            game.actors.contains(where: { $0.id == id && $0.span != nil })
        else {
            game.drag(to: point, feeling: feeling, paused: paused, viewport: viewport)
            return
        }
        let before = game
        game.drag(to: point, feeling: feeling, paused: paused, viewport: viewport)
        trace.changes(from: before, to: game, target: id, reason: .bridgeMoved)
    }

    @discardableResult func release(
        velocity: CGPoint = .zero, feeling: Double = 0, interrupted: Bool = false, viewport: CGRect? = nil,
        screenScale: Double = 1
    ) -> Bool {
        let id = game.grabbed
        let accepted: Bool
        if interrupted {
            game.cancelTouch()
            accepted = true
        } else {
            accepted = game.release(
                velocity: velocity, feeling: feeling, viewport: viewport, screenScale: screenScale)
        }
        if let id, let trace = dragTrace {
            let item = game.actors.first { $0.id == id }
            trace.record(
                accepted ? .release : .rejected, reason: interrupted ? .interrupted : .placement,
                Evidence(
                    tick: game.tick, actor: id, kind: item?.kind,
                    related: accepted ? recipient(of: item) : nil, floor: item?.floor, action: item?.action))
        }
        dragTrace = nil
        return accepted
    }

    func tap(_ id: Int) {
        let trace = operation()
        let before = game
        game.tap(id)
        guard let actor = before.actors.first(where: { $0.id == id && $0.visible }) else {
            trace?.record(.rejected, .notice, reason: .missingActor, Evidence(tick: game.tick, actor: id))
            return
        }
        trace?.record(.tap, Evidence(tick: game.tick, actor: id, kind: actor.kind))
        trace?.changes(from: before, to: game, target: id, reason: .impact)
    }

    func call(to point: CGPoint, all: Bool = false) {
        Trace.$current.withValue(operation()) { game.call(to: point, all: all) }
    }

    var size: CGSize { game.size }
    var frame: Frame { reviewing ? clip[index] : Frame(game) }

    func interrupt() {
        time = nil; remainder = 0; suspendedBy = nil
        release(interrupted: true)
        draft?.stroke = []
    }

    @discardableResult func advance(now: Double) -> [SoundEvent] {
        defer { time = now; suspendedBy = nil }
        guard let time else { return [] }
        guard !frozen || playing else {
            if game.ripple != nil { game.advanceRipple(by: max(0, now - time)) }
            guard paused, !reviewing, !game.pendingSounds.isEmpty else { return [] }
            let events = game.takePendingSounds()
            if !onFrame { recording.note(events) }
            return events
        }
        if now - time > 0.25 {
            let details = Evidence(tick: game.tick, delayMs: Int((now - time) * 1000))
            if let suspendedBy {
                operation()?.record(.updatesResumed, reason: suspendedBy, details)
            } else if now - lastDelay > 10 {
                lastDelay = now
                operation()?.record(.slowUpdate, .notice, details)
            }
        }
        let rate = playing ? Recording.fps : Simulation.frequency
        remainder += min(0.1, max(0, now - time)) * Double(rate)
        var events: [SoundEvent] = []
        while remainder >= 1 {
            remainder -= 1
            if playing {
                if index == clip.count - 1 { playing = false; remainder = 0; break }
                index += 1; events += frame.sounds
            } else {
                if let motion { Trace.$current.withValue(motion) { game.step() } } else { game.step() }
                if let departed = game.departed { deleted = departed }
                if world.image != nil { recording.record(game) }
                events += game.sounds
            }
        }
        return events
    }
    func capture() {
        guard !onFrame, draft == nil else { return }
        interrupt(); anchor = nil
        clip = recording.capture(game); index = clip.count - 1
        operation()?.record(.captured, Evidence(tick: game.tick, count: clip.count))
    }
    @discardableResult func play() -> [SoundEvent] {
        guard !clip.isEmpty else { return [] }
        let restart = !playing && index == clip.count - 1
        if restart { index = 0 }
        playing.toggle()
        return restart ? frame.sounds : []
    }
    func resume() {
        playing = false; clip = []; index = 0; interrupt()
    }

    func choose(_ sample: Backdrop) {
        if home == nil {
            interrupt()
            do { try checkpoint() } catch {
                feedback = .saveError
                return
            }
            home = (world, camera, paused, recording, deleted)
        }
        Trace.$current.withValue(operation()) { replace(World(sample: sample)) }
    }

    func goBack() {
        guard let home else { return }
        replace(home.world)
        operation()?.record(.sampleClosed, Evidence(tick: game.tick))
        camera = home.camera
        paused = home.paused
        recording = home.recording
        deleted = home.deleted
        self.home = nil
    }

    private func replace(_ new: World) {
        resume()
        motion = operation()
        world = new; recovery = nil; paused = false; ropeHint = nil
        pageOffset = 0; neighbors = [:]; directions = []
        camera = Camera(); recording = Recording(); deleted = nil; draft = nil; anchor = nil
    }

    func needsAnalysis(_ image: CGImage, asset: String) throws -> Bool {
        if let pendingRestore, pendingRestore.asset == asset, World.matches(pendingRestore.game, image: image)
        {
            return false
        }
        if personalWorld.state.asset == asset && World.matches(personalWorld.state.game, image: image) {
            return false
        }
        return try store?.layout(for: "library/" + asset, image: image) == nil
    }

    // Commit the destination before releasing the current scene, including its replay and undo.
    func importPhoto(
        _ image: CGImage, original: URL?, paths: [Ridge], asset: String? = nil,
        key: String? = nil
    ) {
        guard !awaitingRecovery else { return }
        let trace = Trace.current ?? operation()
        let old = personalWorld
        let wasPaused = home?.paused ?? paused
        let aspect = Double(image.width) / Double(image.height)
        let identity = asset.map { "library/" + $0 } ?? key
        do {
            let photo: World
            if let pendingRestore, let asset, pendingRestore.asset == asset,
                World.matches(pendingRestore.game, image: image)
            {
                photo = World(state: pendingRestore, image: image)
            } else {
                if let identity, old.state.key == identity, World.matches(old.state.game, image: image) {
                    // File contents identify the layout. The selected path identifies the protected original.
                    var current = old
                    if let original, current.state.original != original {
                        current.state.original = original
                        try store?.write(current)
                    }
                    goBack()
                    world = current
                    return
                }
                if let pendingRestore { try store?.archive(pendingRestore) }
                try store?.archive(old)
                var next =
                    try store?.layout(for: identity, image: image)
                    ?? Simulation(
                        paths: paths.isEmpty ? [Terrain.lowerEdge(aspect: aspect)] : paths, aspect: aspect)
                next.moveTeam(from: old.state.game)
                photo = World(image: image, original: original, game: next, asset: asset, key: identity)
            }
            // Paging never replaces an unreadable save. Only an explicit import from the empty frame can do that.
            if old.image == nil, pendingRestore == nil, store?.hasManifest == true {
                recovery = (photo, wasPaused, trace)
                trace?.record(.recoveryRequested)
                return
            }
            install(photo, paused: wasPaused, trace: trace)
        } catch {
            trace?.record(.saveFailed, .error, reason: .layout, error: error)
            feedback = .saveError
        }
    }

    func resolveRecovery(accept: Bool) {
        guard let recovery else { return }
        self.recovery = nil
        guard accept else {
            recovery.trace?.record(.cancelled, reason: .photo)
            return
        }
        install(recovery.photo, paused: recovery.paused, trace: recovery.trace)
    }

    private func install(_ photo: World, paused: Bool, trace: Trace?) {
        do {
            if let trace {
                try trace.measure("Checkpoint") { try store?.write(photo) }
            } else {
                try store?.write(photo)
            }
            home = nil; pendingRestore = nil
            replace(photo)
            self.paused = paused
            trace?.record(.committed, Evidence(tick: game.tick, count: game.paths.count))
        } catch {
            feedback = .saveError
        }
    }

    // A revoked library item must also disappear from a sample's saved return destination.
    func hideUnavailablePhoto() {
        let saved = personalWorld
        guard saved.state.asset != nil else { return }
        pendingRestore = saved.state
        var blank = World()
        blank.state.game.moveTeam(from: saved.state.game)
        let stopped = home?.paused ?? paused
        if sampling {
            home = (blank, Camera(), stopped, Recording(), nil)
        } else {
            replace(blank); paused = stopped
        }
    }

    func edit() {
        guard world.image != nil, draft == nil else { return }
        let trace = operation()
        trace?.record(.edit, Evidence(tick: game.tick, count: game.paths.count))
        interrupt(); anchor = nil
        draft = Draft(paths: game.paths, trace: trace)
    }

    func cancelEdit() {
        guard let draft else { return }
        draft.trace?.record(.cancelled, reason: .edit)
        self.draft = nil
    }

    func commit() {
        guard let draft, !draft.paths.isEmpty else { return }
        if draft.paths != game.paths {
            game.edit(draft.paths)
            deleted = nil
        }
        self.draft = nil
        draft.trace?.record(.committed, Evidence(tick: game.tick, count: draft.paths.count))
    }

    func place(
        _ kind: Kind, at point: CGPoint? = nil, viewport: CGRect? = nil, velocity: CGPoint = .zero,
        feeling: Double = 0
    ) {
        guard !onFrame else { return }
        anchor = nil
        guard game.canAdd(kind) else {
            operation()?.record(.rejected, .notice, reason: .limit, Evidence(tick: game.tick, kind: kind))
            feedback = kind.person ? .peopleLimit : .itemLimit
            return
        }
        if kind == .bridge {
            if let point { bridgePoint(point) } else { feedback = .chooseEnds }
            return
        }
        let view = viewport ?? CGRect(origin: .zero, size: game.size)
        let step = Double(game.actors.count % 7 + 1) / 8
        // A tray tap aims inside the current crop. A direct drag keeps its own position.
        let foot = game.floors.lazy.compactMap { path -> CGPoint? in
            let start = max(view.minX, path.left), end = min(view.maxX, path.right)
            guard start < end else { return nil }
            let candidate = path.at(start + step * (end - start))
            return view.contains(candidate) ? candidate : path.points.first(where: view.contains)
        }.first
        let top = view.minY + min(kind.height, view.height / 2)
        let bottom = (foot?.y ?? view.maxY) - (kind == .balloon ? 18 : 8)
        let y = max(view.minY, kind == .balloon ? max(top, bottom) : min(top, bottom))
        let entry = point ?? CGPoint(x: foot?.x ?? view.midX, y: y)
        let id = game.drop(
            kind, at: entry, velocity: velocity, handOff: point != nil, feeling: feeling, reserving: deleted)
        if id == nil && kind == .rope { ropeHint = UUID() }
        recordPlacement(kind, id: id)
    }

    func give(_ kind: Kind, to personID: Int) {
        guard !onFrame else { return }
        let id = game.give(kind, to: personID)
        recordPlacement(kind, id: id, requested: personID)
    }

    private func recipient(of item: Actor?) -> Int? {
        guard let item else { return nil }
        if item.kind == .rope { return game.actors.first { $0.support == item.id }?.id }
        return item.tether
    }

    private func recordPlacement(_ kind: Kind, id: Int?, requested: Int? = nil) {
        guard let trace = operation() else { return }
        let item = game.actors.first { $0.id == id }
        trace.record(
            id == nil ? .rejected : .added, reason: .placement,
            Evidence(
                tick: game.tick, actor: id, kind: kind,
                related: id == nil ? requested : recipient(of: item), floor: item?.floor))
    }
    func bridgePoint(_ point: CGPoint) {
        if let anchor {
            guard game.canAdd(.bridge) else { feedback = .itemLimit; return }
            guard let end = game.paths.nearest(point)?.point else { feedback = .chooseEnds; return }
            if let issue = Terrain.bridgeIssue(anchor, end) {
                feedback = .bridge(issue)
            } else if let id = game.addBridge(from: anchor, to: end) {
                operation()?.record(
                    .added, reason: .bridgeSpan, Evidence(tick: game.tick, actor: id, kind: .bridge))
                self.anchor = nil
            } else {
                feedback = .chooseEnds
            }
        } else {
            anchor = game.paths.nearest(point)?.point
        }
    }
    func finishDrag(
        _ id: Int, overDock: Bool, velocity: CGPoint, feeling: Double = 0, viewport: CGRect? = nil,
        screenScale: Double = 1
    ) {
        guard game.grabbed == id else { return }
        if overDock && !onFrame {
            putAway(id)
        } else if !release(velocity: velocity, feeling: feeling, viewport: viewport, screenScale: screenScale)
        {
            ropeHint = UUID()
        }
    }
    func putAway(_ id: Int) {
        guard !onFrame else { return }
        let dragging = game.grabbed == id
        let trace = dragging ? dragTrace : operation()
        let before = game
        guard let removed = game.remove(id) else {
            trace?.record(.rejected, .notice, reason: .missingActor, Evidence(tick: game.tick, actor: id))
            return
        }
        deleted = removed
        trace?.record(.removed, Evidence(tick: game.tick, actor: id, kind: removed.kind))
        trace?.changes(from: before, to: game, target: id, reason: .bridgeRemoved)
        if dragging { dragTrace = nil }
    }
    func undo() {
        guard let deleted else { return }
        guard game.restore(deleted) else {
            operation()?.record(
                .rejected, .notice, reason: .placement, Evidence(tick: game.tick, actor: deleted.id))
            return
        }
        operation()?.record(.undone, Evidence(tick: game.tick, actor: deleted.id, kind: deleted.kind))
        self.deleted = nil
    }
}

// Compare stable actor IDs. When a bridge disappears, later deck indices shift by one.
extension Trace {
    func changes(from before: Simulation, to after: Simulation, target: Int, reason: Reason) {
        let bridges = before.actors.filter { $0.span != nil }
        let deck = bridges.firstIndex { $0.id == target }.map { before.paths.count + $0 }
        if let deck,
            reason == .bridgeRemoved
                || (reason == .bridgeMoved
                    && (before.actors.first { $0.id == target }?.span
                        != after.actors.first { $0.id == target }?.span
                        || before.actors.contains { rider in
                            rider.floor == deck && after.actors.first { $0.id == rider.id }?.floor != deck
                        }))
        {
            record(
                .bridgeDetached, reason: reason,
                Evidence(tick: after.tick, actor: target, previousFloor: deck))
        }
        let floorCount = after.floors.count
        for actor in after.actors {
            guard let old = before.actors.first(where: { $0.id == actor.id }) else { continue }
            let details = Evidence(
                tick: after.tick, actor: actor.id, kind: actor.kind, related: target,
                previousFloor: old.floor, floor: actor.floor, action: actor.action)
            if let floor = actor.floor, !(0..<floorCount).contains(floor) {
                record(.invalidState, .fault, reason: .invalidFloor, details)
            }
            var cause = deck == nil && reason != .impact ? Reason.placement : reason
            if let deck, let floor = old.floor, floor != deck {
                let shifts = floor > deck && floorCount < before.paths.count + bridges.count
                if actor.floor != (shifts ? floor - 1 : floor) {
                    record(.invalidState, .fault, reason: .unrelatedRider, details)
                }
                if shifts { cause = .renumbered }
            }
            if old.floor != actor.floor || old.action != actor.action {
                record(.supportChanged, reason: cause, details)
            }
        }
    }
}
