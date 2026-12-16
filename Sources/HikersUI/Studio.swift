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

    func fitted(to size: CGSize, in area: CGSize, path: Ridge?) -> Camera {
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
    var original: URL? { (home?.world ?? world).state.original }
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
        game.release()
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
                feedback = Self.saveError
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

    static let saveError = "遊び場を保存できません。空き容量を確認してください。"

    private func replace(_ new: World) {
        resume()
        world = new; paused = false
        camera = Camera(); recording = Recording(); deleted = nil; draft = nil; anchor = nil
    }

    func importPhoto(_ image: CGImage, original: URL?, paths: [Ridge]) {
        draft = Draft(image: image, original: original, paths: paths, replacing: true)
        if !paths.isEmpty { commit(); draft = nil }
    }
    func edit() {
        guard let image = world.image else { return }
        interrupt(); anchor = nil
        draft = Draft(image: image, original: world.state.original, paths: game.paths, replacing: false)
    }
    func commit() {
        guard let draft, !draft.paths.isEmpty else { return }
        if draft.replacing {
            var next = Simulation(
                paths: draft.paths, aspect: Double(draft.image.width) / Double(draft.image.height))
            next.moveTeam(from: home?.world.state.game ?? game)
            let photo = World(image: draft.image, original: draft.original, game: next)
            do { try store?.write(photo) } catch {
                feedback = Self.saveError
                return
            }
            home = nil
            replace(photo)
        } else {
            if draft.paths != game.paths {
                game.edit(draft.paths)
                deleted = nil
            }
            self.draft = nil
        }
    }

    func place(_ kind: Kind, at point: CGPoint? = nil) {
        guard !onFrame else { return }
        anchor = nil
        guard game.canAdd(kind) else {
            feedback = kind.person ? "隊員は\(Simulation.peopleLimit)人までです。" : "道具は\(Simulation.itemLimit)個までです。"
            return
        }
        if kind == .bridge {
            if let point { bridgePoint(point) } else { feedback = "橋の両端を順番にタップしてください。" }
            return
        }
        let r = game.paths[0]
        let step = Double(game.actors.count % 7 + 1) / 8
        let p = point ?? r.at(r.left + step * r.width)
        game.add(kind, at: p)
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
    func finishDrag(_ id: Int, overDock: Bool, velocity: CGPoint) {
        guard game.grabbed == id else { return }
        if overDock && !onFrame {
            putAway(id)
        } else {
            game.release(velocity: velocity)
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
