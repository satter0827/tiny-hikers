import Foundation
import HikersCore
import HikersRendering
import ImageIO
import UniformTypeIdentifiers

public struct World: Sendable {
    public struct State: Codable, Sendable {
        public var game: Simulation
        public var sound: Bool
        public let sample: Backdrop?
        public let id: UUID
        public let original: URL?
    }
    public var state: State
    public let image: CGImage

    public init(sample: Backdrop, sound: Bool = false) {
        self.state = State(
            game: Simulation(sample: sample), sound: sound, sample: sample, id: UUID(), original: nil)
        image = Artwork.background(sample)
    }

    public init(image: CGImage, original: URL?, game: Simulation, sound: Bool) {
        self.image = image
        state = State(game: game, sound: sound, sample: nil, id: UUID(), original: original)
    }

    init(state: State, image: CGImage) {
        self.state = state; self.image = image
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

    public func read() throws -> World {
        let state = try JSONDecoder().decode(World.State.self, from: Data(contentsOf: manifest))
        let game = state.game
        let floors = game.floors
        guard !game.paths.isEmpty, game.grabbed == nil, game.tick >= 0,
            floors.allSatisfy({ Ridge($0.points) == $0 }),
            game.actors.allSatisfy({ a in
                a.id > 0 && (a.floor.map { floors.indices.contains($0) } ?? true)
                    && (a.kind == .bridge) == (a.span != nil)
            })
        else { throw MediaError.photo }
        let image: CGImage
        if let sample = state.sample {
            image = Artwork.background(sample)
        } else {
            guard let source = CGImageSourceCreateWithURL(file(state.id) as CFURL, nil),
                let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { throw MediaError.photo }
            image = decoded
        }
        guard Terrain.size(aspect: Double(image.width) / Double(image.height)) == game.size else {
            throw MediaError.photo
        }
        return World(state: state, image: image)
    }

    public func write(_ world: World) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        var location = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try location.setResourceValues(values)
        let url = file(world.state.id)
        if world.state.sample == nil && !manager.fileExists(atPath: url.path) {
            let data = NSMutableData()
            guard
                let target = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
            else { throw MediaError.encode }
            CGImageDestinationAddImage(target, world.image, nil)
            guard CGImageDestinationFinalize(target) else { throw MediaError.encode }
            try (data as Data).write(to: url, options: .atomic)
        }
        var state = world.state
        state.game.release()
        try JSONEncoder().encode(state).write(to: manifest, options: .atomic)
        for entry in try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        where entry.pathExtension == "png"
            && UUID(uuidString: entry.deletingPathExtension().lastPathComponent) != nil
            && entry.lastPathComponent != url.lastPathComponent
        {
            try manager.removeItem(at: entry)
        }
    }
}
