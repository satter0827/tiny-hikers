import CoreGraphics
import Foundation
import HikersCore
import HikersMedia
import HikersRendering
import Observation

struct Camera: Equatable {
    var zoom = 1.0
    var offset = CGSize.zero
    var full = false

    func fitted(to size: CGSize, in area: CGSize, path: Ridge?, placing: Bool = false) -> Camera {
        if placing && self == Camera() { return Camera(full: true) }
        guard !full, zoom == 1, offset == .zero, let path, area.width > 0, area.height > 0 else {
            return self
        }
        let scale = rect(size, in: area).width / size.width
        let desired = 44.0 / Kind.red.height
        guard scale < desired else { return self }
        let point = path.at((path.left + path.right) / 2)
        let factor = min(6, desired / scale)
        return Camera(
            zoom: factor,
            offset: CGSize(
                width: (size.width / 2 - point.x) * scale * factor,
                height: (size.height / 2 - point.y + 32) * scale * factor))
    }

    func rect(_ size: CGSize, in area: CGSize) -> CGRect {
        let sx = area.width / size.width, sy = area.height / size.height
        let fit = min(sx, sy), fill = max(sx, sy)
        let scale = full ? fit : (fill < fit * 1.22 ? fill : fit) * zoom
        let w = size.width * scale, h = size.height * scale
        func center(_ space: Double, _ shift: Double) -> Double {
            space > 0 ? space / 2 : (space / 2 + shift).bounded(space, 0)
        }
        return CGRect(
            x: center(area.width - w, offset.width), y: center(area.height - h, offset.height), width: w,
            height: h)
    }
    static func map(_ point: CGPoint, in rect: CGRect, to size: CGSize) -> CGPoint {
        CGPoint(
            x: (point.x - rect.minX) * size.width / rect.width,
            y: (point.y - rect.minY) * size.height / rect.height)
    }
}

struct Draft {
    let image: CGImage
    let original: URL?
    var paths: [Ridge]
    var replacing: Bool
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
    var canReset: Bool { !sampling && (!onFrame || store?.hasManifest == true) }
    var image: CGImage? { draft?.image ?? world.image }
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
    enum Replacement { case photo, unreadableSave }
    private(set) var replacement: Replacement?
    var awaitingReplacement: Bool { replacement != nil }
    private var personalWorld: World { home?.world ?? world }
    var hasPhoto: Bool {
        if case .photo = personalWorld.background { return true }
        return false
    }
    var movingPeople: Bool { personalWorld.state.game.population > 0 }
    var ropeHint: UUID?
    var frozen: Bool { paused || draft != nil || reviewing }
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
        home = nil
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

    func drag(to point: CGPoint, feeling: Double = 0, paused: Bool = false) {
        // A deck is lifted on the first drag, before the player decides where to drop it.
        guard let trace = dragTrace, let id = game.grabbed,
            game.actors.contains(where: { $0.id == id && $0.span != nil })
        else {
            game.drag(to: point, feeling: feeling, paused: paused)
            return
        }
        let before = game
        game.drag(to: point, feeling: feeling, paused: paused)
        trace.changes(from: before, to: game, target: id, reason: .bridgeMoved)
    }

    @discardableResult func release(
        velocity: CGPoint = .zero, feeling: Double = 0, interrupted: Bool = false
    ) -> Bool {
        let id = game.grabbed
        let accepted: Bool
        if interrupted {
            game.cancelTouch()
            accepted = true
        } else {
            accepted = game.release(velocity: velocity, feeling: feeling)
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

    var size: CGSize {
        guard let draft, draft.replacing else { return game.size }
        return Terrain.size(aspect: Double(draft.image.width) / Double(draft.image.height))
    }
    var frame: Frame { reviewing ? clip[index] : Frame(game) }

    func interrupt() {
        time = nil; remainder = 0; suspendedBy = nil
        release(interrupted: true)
        draft?.stroke = []
    }

    @discardableResult func advance(now: Double) -> Bool {
        defer { time = now; suspendedBy = nil }
        guard let time else { return false }
        guard !frozen || playing else {
            if game.ripple != nil { game.advanceRipple(by: max(0, now - time)) }
            return false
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
        var impact = false
        while remainder >= 1 {
            remainder -= 1
            if playing {
                if index == clip.count - 1 { playing = false; remainder = 0; break }
                index += 1; impact = impact || frame.impact
            } else {
                if let motion { Trace.$current.withValue(motion) { game.step() } } else { game.step() }
                if world.image != nil { recording.record(game) }
                impact = impact || game.impact
            }
        }
        return impact
    }
    func capture() {
        guard !onFrame, draft == nil else { return }
        interrupt(); anchor = nil
        clip = recording.capture(game); index = clip.count - 1
        operation()?.record(.captured, Evidence(tick: game.tick, count: clip.count))
    }
    func play() {
        if index == clip.count - 1 { index = 0 }
        playing.toggle()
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
        world = new; replacement = nil; paused = false; ropeHint = nil
        camera = Camera(); recording = Recording(); deleted = nil; draft = nil; anchor = nil
    }

    func importPhoto(_ image: CGImage, original: URL?, paths: [Ridge]) {
        guard !awaitingReplacement else { return }
        cancelEdit()
        draft = Draft(
            image: image, original: original, paths: paths, replacing: true,
            trace: Trace.current ?? operation())
        if !paths.isEmpty { commit() }
    }

    func edit() {
        guard let image = world.image, draft == nil else { return }
        let trace = operation()
        trace?.record(.edit, Evidence(tick: game.tick, count: game.paths.count))
        interrupt(); anchor = nil
        draft = Draft(
            image: image, original: world.state.original, paths: game.paths, replacing: false, trace: trace)
    }

    func cancelEdit() {
        guard let draft else { return }
        draft.trace?.record(.cancelled, reason: .edit)
        self.draft = nil
    }

    func commit() {
        guard let draft, !draft.paths.isEmpty else { return }
        let trace = draft.trace
        if draft.replacing {
            if hasPhoto || store?.hasManifest == true {
                trace?.record(.replacementRequested)
                replacement = hasPhoto ? .photo : .unreadableSave
            } else {
                installPhoto(draft)
            }
            return
        }
        if draft.paths != game.paths {
            game.edit(draft.paths)
            deleted = nil
        }
        self.draft = nil
        trace?.record(.committed, Evidence(tick: game.tick, count: draft.paths.count))
    }

    func resolveReplacement(accept: Bool) {
        guard awaitingReplacement, let draft else { return }
        replacement = nil
        if accept {
            installPhoto(draft)
        } else {
            draft.trace?.record(.cancelled, reason: .photo)
            self.draft = nil
        }
    }

    private func installPhoto(_ draft: Draft) {
        let trace = draft.trace
        var next = Simulation(
            paths: draft.paths, aspect: Double(draft.image.width) / Double(draft.image.height))
        next.moveTeam(from: personalWorld.state.game)
        let photo = World(image: draft.image, original: draft.original, game: next)
        do {
            if let trace {
                try trace.measure("Checkpoint") { try store?.write(photo) }
            } else {
                try store?.write(photo)
            }
        } catch {
            self.draft = nil
            feedback = .saveError
            return
        }
        home = nil
        replace(photo)
        trace?.record(.committed, Evidence(tick: game.tick, count: draft.paths.count))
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
            let trace = operation()
            var id: Int?
            defer {
                trace?.record(
                    id == nil ? .rejected : .added, reason: .bridgeSpan,
                    Evidence(tick: game.tick, actor: id, kind: .bridge))
            }
            guard game.canAdd(.bridge) else { feedback = .itemLimit; return }
            guard let end = game.paths.nearest(point)?.point else { feedback = .chooseEnds; return }
            if let issue = Terrain.bridgeIssue(anchor, end) {
                feedback = .bridge(issue)
            } else {
                id = game.addBridge(from: anchor, to: end)
                if id != nil { self.anchor = nil } else { feedback = .chooseEnds }
            }
        } else {
            anchor = game.paths.nearest(point)?.point
        }
    }
    func finishDrag(_ id: Int, overDock: Bool, velocity: CGPoint, feeling: Double = 0) {
        guard game.grabbed == id else { return }
        if overDock && !onFrame {
            putAway(id)
        } else if !release(velocity: velocity, feeling: feeling) {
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
