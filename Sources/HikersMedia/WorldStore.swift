import CryptoKit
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
        public package(set) var original: URL?
        package var asset: String?
        package var key: String?
        fileprivate var pendingRemoval: Set<UUID>?

        init(game: Simulation, id: UUID = UUID(), original: URL? = nil) {
            self.game = game
            self.id = id
            self.original = original
        }
    }
    package static func matches(_ game: Simulation, image: CGImage) -> Bool {
        let side = min(game.size.width, game.size.height)
        return (Terrain.baseSide...Terrain.baseSide * 2).contains(side)
            && Terrain.size(aspect: Double(image.width) / Double(image.height), shortSide: side) == game.size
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

    public init(image: CGImage, original: URL?, game: Simulation, asset: String? = nil, key: String? = nil) {
        self.init(state: State(game: game, original: original), image: image)
        state.asset = asset
        state.key = key
    }

    package init(state: State, image: CGImage) {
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
            path: "com.satter0827.TinyHikers/Playgrounds", directoryHint: .isDirectory))
    var manifest: URL { directory.appendingPathComponent("world.json") }
    func file(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".png") }

    private var layouts: URL { directory.appendingPathComponent("Layouts", isDirectory: true) }

    private func layoutFile(_ key: String) -> URL {
        layouts.appendingPathComponent(Self.digest(Data(key.utf8)) + ".json")
    }

    package static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // Only archive scenery on departure. The active snapshot alone holds the team.
    package func archive(_ world: World) throws {
        try archive(world.state)
    }

    package func archive(_ state: World.State) throws {
        guard let key = state.key else { return }
        let scenery = state.game.scenery
        guard scenery.isRestorable else { throw MediaError.photo }
        try FileManager.default.createDirectory(at: layouts, withIntermediateDirectories: true)
        try JSONEncoder().encode(scenery).write(to: layoutFile(key), options: .atomic)
    }

    package func layout(for key: String?, image: CGImage) throws -> Simulation? {
        guard let key else { return nil }
        let data: Data
        do { data = try Data(contentsOf: layoutFile(key)) } catch CocoaError.fileReadNoSuchFile { return nil }
        let game = try JSONDecoder().decode(Simulation.self, from: data)
        guard game.isRestorable, game.population == 0 else { throw MediaError.photo }
        return World.matches(game, image: image) ? game : nil
    }

    package enum Restoration {
        case empty, local(World), library(World.State), damaged, unavailable
    }

    private func manifestData() throws -> Data? {
        do {
            guard try manifest.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
            else { throw CocoaError(.fileReadUnknown) }
            return try Data(contentsOf: manifest)
        } catch CocoaError.fileReadNoSuchFile { return nil }
    }

    private func decode(_ data: Data) throws -> World.State {
        let state = try JSONDecoder().decode(World.State.self, from: data)
        guard state.game.isRestorable else { throw MediaError.photo }
        return state
    }

    // Only a confirmed recovery may replace damaged data. Filesystem errors always propagate.
    private func previousState(replacingDamaged: Bool) throws -> World.State? {
        guard let data = try manifestData() else { return nil }
        do { return try decode(data) } catch {
            guard replacingDamaged else { throw error }
            return nil
        }
    }

    package func restore() -> Restoration {
        let trace = Trace.current
        trace?.record(.restoreStarted)
        var stage = Reason.manifestRead
        do {
            guard let data = try manifestData() else {
                trace?.record(.restoreMissing, reason: stage)
                return .empty
            }
            stage = .manifestDecode
            let state = try decode(data)
            if state.asset != nil { return .library(state) }
            stage = .imageRead
            let bytes = try Data(contentsOf: file(state.id), options: .mappedIfSafe)
            guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { throw MediaError.photo }
            try validate(state.game, image: image, stage: &stage)
            trace?.record(.restored, .notice, Evidence(tick: state.game.tick, count: state.game.paths.count))
            return .local(World(state: state, image: image))
        } catch {
            trace?.record(.restoreFailed, .error, reason: stage, error: error)
            if error is DecodingError || error is MediaError
                || (error as? CocoaError)?.code == .fileReadNoSuchFile
            {
                return .damaged
            }
            return .unavailable
        }
    }

    private func validate(_ game: Simulation, image: CGImage, stage: inout Reason) throws {
        stage = .validation
        guard game.isRestorable else { throw MediaError.photo }
        stage = .dimensions
        guard World.matches(game, image: image) else { throw MediaError.photo }
    }

    package func write(_ world: World, replacingDamaged: Bool = false) throws {
        guard case .photo(let image) = world.background else { return }
        var stage = Reason.validation
        do {
            try save(world.state, image: image, replacingDamaged: replacingDamaged, stage: &stage)
            Trace.current?.record(.saved, Evidence(tick: world.state.game.tick))
        } catch {
            Trace.current?.record(
                .saveFailed, .error, reason: stage, error: error, Evidence(tick: world.state.game.tick))
            throw error
        }
    }

    private func save(_ snapshot: World.State, image: CGImage, replacingDamaged: Bool, stage: inout Reason)
        throws
    {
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
        stage = .manifestRead
        let previous = try previousState(replacingDamaged: replacingDamaged)
        var retired = previous?.pendingRemoval ?? []
        if let previous, previous.asset == nil { retired.insert(previous.id) }
        retired = retired.filter { $0 != state.id && manager.fileExists(atPath: file($0).path) }
        state.pendingRemoval = retired.isEmpty ? nil : retired
        stage = .manifestEncode
        let encoded = try JSONEncoder().encode(state)
        let creating = state.asset == nil && !manager.fileExists(atPath: url.path)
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

    package func clear(discardingDamaged: Bool = false) throws {
        let manager = FileManager.default
        let data: Data
        do {
            guard let bytes = try manifestData() else { return }
            data = bytes
        } catch { throw MediaError.photo }
        let state: World.State
        do { state = try decode(data) } catch {
            guard discardingDamaged else { throw error }
            // Without a readable manifest we cannot establish ownership of any other file.
            try manager.removeItem(at: manifest)
            return
        }
        var copies = state.pendingRemoval ?? []
        if state.asset == nil { copies.insert(state.id) }
        var files = copies.map(file).filter { manager.fileExists(atPath: $0.path) }
        if manager.fileExists(atPath: layouts.path) {
            let entries = try manager.contentsOfDirectory(
                at: layouts, includingPropertiesForKeys: [.isRegularFileKey])
            files += entries.filter {
                $0.lastPathComponent.range(of: "^[0-9a-f]{64}[.]json$", options: .regularExpression) != nil
            }
        }

        // Retire the manifest last. A failed move must leave the live photo and every layout usable.
        let staging = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        var moved: [(URL, URL)] = []
        do {
            for url in files + [manifest] {
                guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw MediaError.photo
                }
                let staged = staging.appendingPathComponent(url.lastPathComponent)
                try manager.moveItem(at: url, to: staged)
                moved.append((url, staged))
            }
        } catch {
            for (url, staged) in moved.reversed() { try manager.moveItem(at: staged, to: url) }
            try? manager.removeItem(at: staging)
            throw error
        }
        do { try manager.removeItem(at: staging) } catch {
            Trace.current?.record(.cleanupFailed, .notice, reason: .cleanup, error: error)
        }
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
