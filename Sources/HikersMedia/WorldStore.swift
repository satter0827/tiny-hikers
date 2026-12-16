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

    private func savedState() throws -> World.State {
        try JSONDecoder().decode(World.State.self, from: Data(contentsOf: manifest))
    }

    public func read() throws -> World {
        let state = try savedState()
        guard let source = CGImageSourceCreateWithURL(file(state.id) as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw MediaError.photo }
        try validate(state.game, image: image)
        return World(state: state, image: image)
    }

    private func validate(_ game: Simulation, image: CGImage) throws {
        let shortSide = min(game.size.width, game.size.height)
        guard game.isRestorable, (Terrain.baseSide...Terrain.baseSide * 2).contains(shortSide),
            Terrain.size(aspect: Double(image.width) / Double(image.height), shortSide: shortSide)
                == game.size
        else {
            throw MediaError.photo
        }
    }

    public func write(_ world: World) throws {
        guard case .photo(let image) = world.background else { return }
        var state = world.state
        state.game.release()
        try validate(state.game, image: image)
        let encoded = try JSONEncoder().encode(state)
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        var location = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try location.setResourceValues(values)
        let url = file(state.id)
        let creating = !manager.fileExists(atPath: url.path)
        let previous = creating ? try? savedState() : nil
        if creating {
            let data = NSMutableData()
            guard
                let target = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
            else { throw MediaError.encode }
            CGImageDestinationAddImage(target, image, nil)
            guard CGImageDestinationFinalize(target) else { throw MediaError.encode }
            try (data as Data).write(to: url, options: .atomic)
        }
        do {
            try encoded.write(to: manifest, options: .atomic)
        } catch {
            if creating { try? manager.removeItem(at: url) }
            throw error
        }
        if let previous, previous.id != state.id { try? removePhoto(for: previous) }
    }

    public func clear() throws {
        let manager = FileManager.default
        guard manager.fileExists(atPath: manifest.path) else { return }
        try removePhoto(for: savedState())
        try manager.removeItem(at: manifest)
    }

    private func removePhoto(for state: World.State) throws {
        let url = file(state.id)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw MediaError.photo
        }
        try FileManager.default.removeItem(at: url)
    }
}
