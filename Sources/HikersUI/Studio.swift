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
    private(set) var awaitingReplacement = false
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

    init(store: WorldStore? = nil) {
        self.store = store
        world = (try? store?.read()) ?? World()
    }

    func checkpoint() throws {
        try store?.write(world)
    }

    func reset() throws {
        try store?.clear()
        home = nil
        replace(World())
    }
    var size: CGSize {
        guard let draft, draft.replacing else { return game.size }
        return Terrain.size(aspect: Double(draft.image.width) / Double(draft.image.height))
    }
    var frame: Frame { reviewing ? clip[index] : Frame(game) }

    func interrupt() {
        time = nil; remainder = 0
        game.cancelTouch()
        draft?.stroke = []
    }

    @discardableResult func advance(now: Double) -> Bool {
        defer { time = now }
        guard let time else { return false }
        guard !frozen || playing else { return false }
        let rate = playing ? Recording.fps : Simulation.frequency
        remainder += min(0.1, max(0, now - time)) * Double(rate)
        var impact = false
        while remainder >= 1 {
            remainder -= 1
            if playing {
                if index == clip.count - 1 { playing = false; remainder = 0; break }
                index += 1; impact = impact || frame.impact
            } else {
                game.step()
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
        replace(World(sample: sample))
    }

    func goBack() {
        guard let home else { return }
        replace(home.world)
        camera = home.camera
        paused = home.paused
        recording = home.recording
        deleted = home.deleted
        self.home = nil
    }

    private func replace(_ new: World) {
        resume()
        world = new; awaitingReplacement = false; paused = false; ropeHint = nil
        camera = Camera(); recording = Recording(); deleted = nil; draft = nil; anchor = nil
    }

    func importPhoto(_ image: CGImage, original: URL?, paths: [Ridge]) {
        guard !awaitingReplacement else { return }
        draft = Draft(image: image, original: original, paths: paths, replacing: true)
        if !paths.isEmpty { commit() }
    }

    func edit() {
        guard let image = world.image, draft == nil else { return }
        interrupt(); anchor = nil
        draft = Draft(image: image, original: world.state.original, paths: game.paths, replacing: false)
    }

    func commit() {
        guard let draft, !draft.paths.isEmpty else { return }
        if draft.replacing {
            if hasPhoto { awaitingReplacement = true } else { installPhoto(draft) }
        } else {
            if draft.paths != game.paths {
                game.edit(draft.paths)
                deleted = nil
            }
            self.draft = nil
        }
    }

    func resolveReplacement(accept: Bool) {
        guard awaitingReplacement, let draft else { return }
        awaitingReplacement = false
        if accept { installPhoto(draft) } else { self.draft = nil }
    }

    private func installPhoto(_ draft: Draft) {
        var next = Simulation(
            paths: draft.paths, aspect: Double(draft.image.width) / Double(draft.image.height))
        next.moveTeam(from: personalWorld.state.game)
        let photo = World(image: draft.image, original: draft.original, game: next)
        do { try store?.write(photo) } catch {
            self.draft = nil
            feedback = .saveError
            return
        }
        home = nil
        replace(photo)
    }

    func place(
        _ kind: Kind, at point: CGPoint? = nil, viewport: CGRect? = nil, velocity: CGPoint = .zero,
        feeling: Double = 0
    ) {
        guard !onFrame else { return }
        anchor = nil
        guard game.canAdd(kind) else {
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
        if game.drop(
            kind, at: entry, velocity: velocity, handOff: point != nil, feeling: feeling, reserving: deleted)
            == nil
            && kind == .rope
        {
            ropeHint = UUID()
        }
    }
    func bridgePoint(_ point: CGPoint) {
        if let anchor {
            guard game.canAdd(.bridge) else { feedback = .itemLimit; return }
            guard let end = game.paths.nearest(point)?.point else { feedback = .chooseEnds; return }
            if let issue = Terrain.bridgeIssue(anchor, end) {
                feedback = .bridge(issue)
            } else if game.addBridge(from: anchor, to: end) != nil {
                self.anchor = nil
            } else {
                feedback = .chooseEnds
            }
        } else {
            anchor = game.paths.nearest(point)?.point
        }
    }
    func finishDrag(_ id: Int, overDock: Bool, velocity: CGPoint, feeling: Double = 0) {
        guard game.grabbed == id else { return }
        if overDock && !onFrame {
            putAway(id)
        } else if !game.release(velocity: velocity, feeling: feeling) {
            ropeHint = UUID()
        }
    }
    func putAway(_ id: Int) {
        guard !onFrame else { return }
        if let removed = game.remove(id) { deleted = removed }
    }
    func undo() {
        guard let deleted, game.restore(deleted) else { return }
        self.deleted = nil
    }
}
