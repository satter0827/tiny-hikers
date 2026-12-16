import Foundation
import HikersCore
import HikersRendering
import ImageIO
import UniformTypeIdentifiers

public struct World: Sendable {
    public enum Background: Sendable {
        case frame
        case sample(CGImage)
        case photo(CGImage)
    }

    public struct State: Codable, Sendable {
        public var game: Simulation
        public let id: UUID
        public let original: URL?
    }
    public var state: State
    public let background: Background
    public var image: CGImage? {
        switch background {
        case .frame: nil
        case .sample(let image), .photo(let image): image
        }
    }

    public init() {
        state = State(game: .onFrame(), id: UUID(), original: nil)
        background = .frame
    }

    public init(sample: Backdrop) {
        state = State(game: Simulation(sample: sample), id: UUID(), original: nil)
        background = .sample(Artwork.background(sample))
    }

    public init(image: CGImage, original: URL?, game: Simulation) {
        self.init(state: State(game: game, id: UUID(), original: original), image: image)
    }

    init(state: State, image: CGImage) {
        self.state = state; background = .photo(image)
    }
}

/// A manifest is committed only after its immutable photo is in place.
/// Subsequent checkpoints rewrite only the small manifest.
public struct WorldStore: Sendable {
    public let directory: URL
    public init(directory: URL) { self.directory = directory }
    public static let local = WorldStore(
        directory: URL.applicationSupportDirectory.appending(
            path: "com.satter0827.TinyHikers/World", directoryHint: .isDirectory))
    var manifest: URL { directory.appendingPathComponent("world.json") }
    func file(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".png") }

    private struct NumberedSave: Decodable {
        let game: NumberedLayout
        let id: UUID
        let original: URL?
    }

    public func read() throws -> World {
        let trace = Trace.current
        trace?.record(.restoreStarted)
        var stage = Reason.manifestRead
        do {
            let data = try Data(contentsOf: manifest)
            stage = .manifestDecode
            let decoder = JSONDecoder()
            let state: World.State
            do {
                state = try decoder.decode(World.State.self, from: data)
            } catch {
                let saved = try decoder.decode(NumberedSave.self, from: data)
                state = World.State(game: try saved.game.convert(), id: saved.id, original: saved.original)
                trace?.record(.layoutConverted)
            }
            stage = .validation
            let game = state.game
            guard game.isRestorable else { throw MediaError.photo }
            stage = .imageRead
            guard let source = CGImageSourceCreateWithURL(file(state.id) as CFURL, nil),
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { throw MediaError.photo }
            stage = .dimensions
            let shortSide = min(game.size.width, game.size.height)
            guard (Terrain.baseSide...Terrain.baseSide * 2).contains(shortSide),
                Terrain.size(aspect: Double(image.width) / Double(image.height), shortSide: shortSide)
                    == game.size
            else {
                throw MediaError.photo
            }
            trace?.record(.restored, .notice, Evidence(tick: game.tick, count: game.paths.count))
            return World(state: state, image: image)
        } catch {
            if stage == .manifestRead && (error as? CocoaError)?.code == .fileReadNoSuchFile {
                trace?.record(.restoreMissing, reason: stage)
            } else {
                trace?.record(.restoreFailed, .error, reason: stage, error: error)
            }
            throw error
        }
    }

    public func write(_ world: World) throws {
        guard case .photo(let image) = world.background else { return }
        var stage = Reason.directory
        do {
            let manager = FileManager.default
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            var location = directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            stage = .backup
            try location.setResourceValues(values)
            let url = file(world.state.id)
            if !manager.fileExists(atPath: url.path) {
                stage = .imageEncode
                let data = NSMutableData()
                guard
                    let target = CGImageDestinationCreateWithData(
                        data, UTType.png.identifier as CFString, 1, nil)
                else { throw MediaError.encode }
                CGImageDestinationAddImage(target, image, nil)
                guard CGImageDestinationFinalize(target) else { throw MediaError.encode }
                stage = .imageWrite
                try (data as Data).write(to: url, options: .atomic)
            }
            var state = world.state
            state.game.cancelTouch()
            stage = .manifestWrite
            try JSONEncoder().encode(state).write(to: manifest, options: .atomic)
            do { try removePhotos(except: url) } catch {
                Trace.current?.record(.cleanupFailed, .notice, reason: .cleanup, error: error)
            }
            Trace.current?.record(.saved, Evidence(tick: state.game.tick))
        } catch {
            Trace.current?.record(
                .saveFailed, .error, reason: stage, error: error, Evidence(tick: world.state.game.tick))
            throw error
        }
    }

    public func clear() throws {
        let manager = FileManager.default
        guard manager.fileExists(atPath: directory.path) else { return }
        if manager.fileExists(atPath: manifest.path) { try manager.removeItem(at: manifest) }
        try removePhotos(except: nil)
    }

    private func removePhotos(except url: URL?) throws {
        let manager = FileManager.default
        for entry in try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        where entry.pathExtension == "png"
            && UUID(uuidString: entry.deletingPathExtension().lastPathComponent) != nil
            && entry.lastPathComponent != url?.lastPathComponent
        {
            try manager.removeItem(at: entry)
        }
    }
}
