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
    var erase = false
    var stroke = [CGPoint]()
    var invalid = false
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
    var world: World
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
    var feedback: String?
    var ropeHint: UUID?
    var frozen: Bool { paused || draft != nil || reviewing }
    private var recording = Recording()
    private var time: Double?
    private var remainder = 0.0

    init(_ world: World = World(sample: .cat)) { self.world = world }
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
                recording.record(game)
                impact = impact || game.impact
            }
        }
        return impact
    }
    func capture() {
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
        replace(World(sample: sample, sound: world.state.sound))
    }

    private func replace(_ new: World) {
        resume()
        world = new; paused = false; ropeHint = nil
        camera = Camera(); recording = Recording(); deleted = nil; draft = nil; anchor = nil
    }

    func importPhoto(_ image: CGImage, original: URL?, paths: [Ridge]) {
        draft = Draft(image: image, original: original, paths: paths, replacing: true)
        if !paths.isEmpty { commit() }
    }
    func edit() {
        interrupt(); anchor = nil
        draft = Draft(image: world.image, original: world.state.original, paths: game.paths, replacing: false)
    }
    func commit() {
        guard let draft, !draft.paths.isEmpty else { return }
        if draft.replacing {
            var next = Simulation(
                paths: draft.paths, aspect: Double(draft.image.width) / Double(draft.image.height))
            next.moveTeam(from: game)
            replace(World(image: draft.image, original: draft.original, game: next, sound: world.state.sound))
        } else {
            if draft.paths != game.paths {
                game.edit(draft.paths)
                deleted = nil
            }
            self.draft = nil
        }
    }

    func place(
        _ kind: Kind, at point: CGPoint? = nil, viewport: CGRect? = nil, velocity: CGPoint = .zero,
        feeling: Double = 0
    ) {
        anchor = nil
        guard game.canAdd(kind) else {
            feedback = kind.person ? "隊員は\(Simulation.peopleLimit)人までです。" : "道具は\(Simulation.itemLimit)個までです。"
            return
        }
        if kind == .bridge {
            if let point { bridgePoint(point) } else { feedback = "橋の両端を順番にタップしてください。" }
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
        if game.drop(kind, at: entry, velocity: velocity, handOff: point != nil, feeling: feeling) == nil
            && kind == .rope
        {
            ropeHint = UUID()
        }
    }
    func bridgePoint(_ point: CGPoint) {
        if let anchor {
            if game.addBridge(from: anchor, to: point) == nil {
                feedback = "足場の間隔を広げて、もう一度選んでください。"
            } else {
                self.anchor = nil
            }
        } else {
            anchor = game.paths.nearest(point)?.point
        }
    }
    func putAway(_ id: Int) {
        if let removed = game.remove(id) { deleted = removed }
    }
    func undo() {
        guard let deleted, game.restore(deleted) else { return }
        self.deleted = nil
    }
}
