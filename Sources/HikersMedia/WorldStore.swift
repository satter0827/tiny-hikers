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
        fileprivate var pendingRemoval: Set<UUID>?

        init(game: Simulation, id: UUID = UUID(), original: URL? = nil) {
            self.game = game
            self.id = id
            self.original = original
        }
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
        state = State(game: .onFrame())
        background = .frame
    }

    public init(sample: Backdrop) {
        state = State(game: Simulation(sample: sample))
        background = .sample(Artwork.background(sample))
    }

    public init(image: CGImage, original: URL?, game: Simulation) {
        self.init(state: State(game: game, original: original), image: image)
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
    package var hasManifest: Bool {
        (try? manifest.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }
    func file(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".png") }

    private struct NumberedSave: Decodable {
        let game: NumberedLayout
        let id: UUID
        let original: URL?
    }

    private func savedState() throws -> World.State {
        try decodeState(Data(contentsOf: manifest))
    }

    private func decodeState(_ data: Data, trace: Trace? = nil) throws -> World.State {
        let decoder = JSONDecoder()
        do {
            return try decoder.decode(World.State.self, from: data)
        } catch {
            let saved = try decoder.decode(NumberedSave.self, from: data)
            let game = try saved.game.convert()
            trace?.record(.layoutConverted)
            return World.State(game: game, id: saved.id, original: saved.original)
        }
    }

    public func read() throws -> World {
        let trace = Trace.current
        trace?.record(.restoreStarted)
        var stage = Reason.manifestRead
        do {
            let data = try Data(contentsOf: manifest)
            stage = .manifestDecode
            let state = try decodeState(data, trace: trace)
            stage = .imageRead
            guard let source = CGImageSourceCreateWithURL(file(state.id) as CFURL, nil),
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { throw MediaError.photo }
            try validate(state.game, image: image, stage: &stage)
            trace?.record(.restored, .notice, Evidence(tick: state.game.tick, count: state.game.paths.count))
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

    private func validate(_ game: Simulation, image: CGImage, stage: inout Reason) throws {
        stage = .validation
        guard game.isRestorable else { throw MediaError.photo }
        stage = .dimensions
        let shortSide = min(game.size.width, game.size.height)
        guard (Terrain.baseSide...Terrain.baseSide * 2).contains(shortSide),
            Terrain.size(aspect: Double(image.width) / Double(image.height), shortSide: shortSide)
                == game.size
        else {
            throw MediaError.photo
        }
    }

    public func write(_ world: World) throws {
        guard case .photo(let image) = world.background else { return }
        var stage = Reason.validation
        do {
            try save(world.state, image: image, stage: &stage)
            Trace.current?.record(.saved, Evidence(tick: world.state.game.tick))
        } catch {
            Trace.current?.record(
                .saveFailed, .error, reason: stage, error: error, Evidence(tick: world.state.game.tick))
            throw error
        }
    }

    private func save(_ snapshot: World.State, image: CGImage, stage: inout Reason) throws {
        var state = snapshot
        state.game.cancelTouch()
        try validate(state.game, image: image, stage: &stage)
        stage = .directory
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        var location = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        stage = .backup
        try location.setResourceValues(values)
        let url = file(state.id)
        // Keep ownership of earlier copies across a failed deletion or an interrupted cleanup.
        let previous = try? savedState()
        var retired = previous?.pendingRemoval ?? []
        if let previous { retired.insert(previous.id) }
        retired = retired.filter { $0 != state.id && manager.fileExists(atPath: file($0).path) }
        state.pendingRemoval = retired.isEmpty ? nil : retired
        stage = .manifestEncode
        let encoded = try JSONEncoder().encode(state)
        let creating = !manager.fileExists(atPath: url.path)
        if creating {
            stage = .imageEncode
            let data = NSMutableData()
            guard
                let target = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
            else { throw MediaError.encode }
            CGImageDestinationAddImage(target, image, nil)
            guard CGImageDestinationFinalize(target) else { throw MediaError.encode }
            stage = .imageWrite
            try (data as Data).write(to: url, options: .atomic)
        }
        do {
            stage = .manifestWrite
            try encoded.write(to: manifest, options: .atomic)
        } catch {
            if creating {
                do { try manager.removeItem(at: url) } catch {
                    Trace.current?.record(.cleanupFailed, .notice, reason: .cleanup, error: error)
                }
            }
            throw error
        }
        for id in retired {
            do { try removePhoto(id) } catch {
                Trace.current?.record(.cleanupFailed, .notice, reason: .cleanup, error: error)
            }
        }
    }

    public func clear() throws {
        let manager = FileManager.default
        guard manager.fileExists(atPath: manifest.path) else { return }
        guard hasManifest else { throw MediaError.photo }
        // An unreadable manifest identifies no photo we can safely remove.
        if let state = try? savedState() {
            for id in state.pendingRemoval ?? [] where id != state.id { try removePhoto(id) }
            try removePhoto(state.id)
        }
        try manager.removeItem(at: manifest)
    }

    private func removePhoto(_ id: UUID) throws {
        let url = file(id)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw MediaError.photo
        }
        try FileManager.default.removeItem(at: url)
    }
}
