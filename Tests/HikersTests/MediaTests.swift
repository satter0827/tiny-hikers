@preconcurrency import AVFoundation
import Darwin
@testable import HikersCore
@testable import HikersMedia
import HikersRendering
import ImageIO
import Testing
import UniformTypeIdentifiers

private func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func jpeg(_ image: CGImage, orientation: Int = 1) throws -> Data {
    let data = NSMutableData()
    let target = try #require(
        CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(
        target, image,
        [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Test camera"],
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 35.0, kCGImagePropertyGPSLatitudeRef: "N",
            ],
        ] as CFDictionary)
    try #require(CGImageDestinationFinalize(target))
    return data as Data
}

private func rgb(_ image: CGImage) throws -> [UInt8] {
    // Decode at the native size to avoid comparing different thumbnail filters.
    let width = image.width, height = image.height
    let ctx = try #require(
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let data = try #require(ctx.data)
    return Array(
        UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
}

private func difference(_ a: CGImage, _ b: CGImage) throws -> Double {
    try #require(a.width == b.width && a.height == b.height)
    let x = try rgb(a), y = try rgb(b)
    let total = zip(x, y).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
    return Double(total) / Double(x.count)
}

@Test func unavailableVisionRequiresAContinuousRidge() throws {
    let blank = try #require(
        CGContext(
            data: nil, width: 240, height: 160, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    blank.setFillColor(CGColor(gray: 0.5, alpha: 1))
    blank.fill(CGRect(x: 0, y: 0, width: 240, height: 160))
    let image = try #require(blank.makeImage())
    #expect(Photo.terrain(image).isEmpty)
    blank.setFillColor(CGColor(gray: 0, alpha: 1))
    for start in stride(from: 0, to: 240, by: 40) {
        blank.fill(CGRect(x: start, y: 0, width: 22, height: 80))
    }
    let fragments = try #require(blank.makeImage())
    #expect(Photo.terrain(fragments).isEmpty)
}

@Test func decodeAndProtectOriginal() async throws {
    let dir = try folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let image = try #require(
        Artwork.background(.cat).cropping(to: CGRect(x: 0, y: 0, width: 480, height: 432)))
    let data = try jpeg(image, orientation: 6)
    let photo = try await Photo.load(data)
    #expect(photo.image.width == 432 && photo.image.height == 480)
    let scene = SceneRenderer(photo.image)
    let frames = recording(.flan, count: 12)
    let output = dir.appendingPathComponent("summit.jpg")
    let exporter = Export(scene, frames: frames)
    try await exporter.write(.photo, to: output)
    let source = try #require(CGImageSourceCreateWithURL(output as CFURL, nil))
    let result = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(result.width == 432 && result.height == 480)
    let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
    #expect(properties[kCGImagePropertyGPSDictionary as String] == nil)
    let tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
    #expect(tiff?[kCGImagePropertyTIFFModel as String] == nil)
    let still = try #require(scene.bitmap(frame: frames.last!, width: 432, height: 480))
    #expect(try difference(still, result) < 4)
    let original = dir.appendingPathComponent("source.jpg")
    try data.write(to: original)
    await #expect(throws: (any Error).self) { try await exporter.write(.photo, to: original) }
    #expect(try Data(contentsOf: original) == data)
    await #expect(throws: MediaError.photo) { _ = try await Photo.load(Data()) }
}

@Test(arguments: [true, false])
func movieRoundTrip(sound: Bool) async throws {
    let dir = try folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("summit.mp4")
    let scene = SceneRenderer(Artwork.background(.dogs))
    let frames = recording(.dogs, count: sound ? 240 : 9)
    try await Export(scene, frames: frames, maximumSide: 400).write(.video, to: file, sound: sound)
    let asset = AVURLAsset(url: file)
    let duration = try await asset.load(.duration)
    #expect(abs(duration.seconds - Double(frames.count) / 30) < 0.001)
    let audio = try await asset.loadTracks(withMediaType: .audio)
    #expect(audio.count == (sound ? 1 : 0))
    let tracks = try await asset.loadTracks(withMediaType: .video)
    let track = try #require(tracks.first)
    let size = try await track.load(.naturalSize)
    #expect(size == CGSize(width: 184, height: 400))
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    reader.add(output)
    try #require(reader.startReading())
    var count = 0
    while let sample = output.copyNextSampleBuffer() {
        // AVFoundation can emit empty markers at edit boundaries.
        guard CMSampleBufferGetNumSamples(sample) > 0 else { continue }
        #expect(CMSampleBufferGetPresentationTimeStamp(sample) == CMTime(value: Int64(count), timescale: 30))
        count += CMSampleBufferGetNumSamples(sample)
    }
    #expect(count == frames.count)
    #expect(reader.status == .completed)
    let generator = AVAssetImageGenerator(asset: asset)
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    for frame in [0, frames.count / 2, frames.count - 1] {
        let decoded = try await generator.image(at: CMTime(value: Int64(frame), timescale: 30)).image
        let expected = try #require(scene.bitmap(frame: frames[frame], width: 184, height: 400))
        let error = try difference(decoded, expected)
        #expect(error < 8)
    }
}

@Test func oddPortraitHasOneExportSize() async throws {
    let dir = try folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let image = try #require(
        Artwork.background(.flan).cropping(to: CGRect(x: 120, y: 50, width: 317, height: 501)))
    let scene = SceneRenderer(image)
    let exporter = Export(scene, frames: recording(.flan, count: 10))
    let jpg = dir.appendingPathComponent("portrait.jpg")
    let mp4 = dir.appendingPathComponent("portrait.mp4")
    try await exporter.write(.photo, to: jpg)
    try await exporter.write(.video, to: mp4, sound: false)
    let source = try #require(CGImageSourceCreateWithURL(jpg as CFURL, nil))
    let still = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: mp4))
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    let (last, actual) = try await generator.image(at: CMTime(value: 9, timescale: 30))
    #expect(actual == CMTime(value: 9, timescale: 30))
    #expect(last.width == still.width && last.height == still.height)
    #expect(last.width == 318 && last.height == 502)
    let error = try difference(last, still)
    #expect(error < 8)
}

@Test func relaunchRemovesInterruptedExportsOnly() throws {
    let root = try folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = FileManager.default
    let abandoned = root.appendingPathComponent(String(pid_t.max))
    let active = root.appendingPathComponent(String(getppid()))
    let unrelated = root.appendingPathComponent("other")
    for entry in [abandoned, active, unrelated] {
        try manager.createDirectory(at: entry, withIntermediateDirectories: false)
        try Data([1]).write(to: entry.appendingPathComponent("file"))
    }
    let first = try ExportFiles(root: root).createDirectory()
    #expect(!manager.fileExists(atPath: abandoned.path))
    try Data([2]).write(to: first.appendingPathComponent("interrupted.mp4"))
    let second = try ExportFiles(root: root).createDirectory()
    #expect(!manager.fileExists(atPath: first.path))
    for url in [second, active, unrelated] { #expect(manager.fileExists(atPath: url.path)) }
}

@Test func canceledVideoDoesNotLeaveOutput() async throws {
    let dir = try folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("cancel.mp4")
    let job = Task {
        try await Export(SceneRenderer(Artwork.background(.flan)), frames: recording(.flan, count: 4)).write(
            .video, to: file)
    }
    job.cancel()
    await #expect(throws: CancellationError.self) { try await job.value }
    #expect(!FileManager.default.fileExists(atPath: file.path))
}

@Test func persistentWorldReusesImageAndSurvivesInterruptions() throws {
    let dir = try folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = WorldStore(directory: dir)
    var world = World(
        image: Artwork.background(.dogs), original: nil, game: Simulation(sample: .dogs))
    try store.write(world)
    let file = store.file(world.state.id)
    let date = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    world.state.game.step()
    world.state.game.grab(world.state.game.actors.last!.id)
    world.state.game.drag(to: CGPoint(x: 180, y: 185))
    try store.write(world)
    let loaded = try store.read()
    #expect(loaded.state.id == world.state.id)
    #expect(loaded.state.game.tick == 1)
    #expect(loaded.state.game.grabbed == nil)
    #expect(try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == date)
    try store.write(World(sample: .cat))
    try store.write(World())
    #expect(FileManager.default.fileExists(atPath: file.path))
    #expect(try store.read().state.id == world.state.id)
    try store.write(World(image: Artwork.background(.flan), original: nil, game: Simulation(sample: .flan)))
    #expect(!FileManager.default.fileExists(atPath: file.path))
    try Data([0]).write(to: store.manifest)
    #expect(throws: (any Error).self) { try store.read() }
}

@Test func failedManifestDoesNotLeaveAnUnselectedPhotoOnDisk() throws {
    let dir = try folder()
    let manager = FileManager.default
    defer { try? manager.removeItem(at: dir) }
    let store = WorldStore(directory: dir)
    // Force the atomic replacement to fail after the image was written.
    try manager.createDirectory(at: store.manifest, withIntermediateDirectories: false)
    let photo = World(image: Artwork.background(.flan), original: nil, game: Simulation(sample: .flan))
    #expect(throws: (any Error).self) { try store.write(photo) }
    #expect(!manager.fileExists(atPath: store.file(photo.state.id).path))
    #expect(throws: MediaError.photo) { try store.clear() }
    #expect(manager.fileExists(atPath: store.manifest.path))
}

@Test func anUnrestorableReplacementKeepsTheLastGoodSave() throws {
    let dir = try folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = WorldStore(directory: dir)
    let first = World(image: Artwork.background(.dogs), original: nil, game: Simulation(sample: .dogs))
    try store.write(first)
    let invalid = World(image: Artwork.background(.flan), original: nil, game: .onFrame())
    #expect(throws: MediaError.photo) { try store.write(invalid) }
    #expect(try store.read().state.id == first.state.id)
    #expect(!FileManager.default.fileExists(atPath: store.file(invalid.state.id).path))
}

@Test func aLaterCheckpointRetriesCleanupOnlyForKnownCopies() throws {
    let dir = try folder()
    let manager = FileManager.default
    defer { try? manager.removeItem(at: dir) }
    let store = WorldStore(directory: dir)
    let first = World(image: Artwork.background(.flan), original: nil, game: Simulation(sample: .flan))
    try store.write(first)
    let old = store.file(first.state.id)
    let original = dir.appendingPathComponent(UUID().uuidString + ".png")
    try manager.copyItem(at: old, to: original)
    try manager.setAttributes([.immutable: true], ofItemAtPath: old.path)
    defer { try? manager.setAttributes([.immutable: false], ofItemAtPath: old.path) }
    let second = World(image: Artwork.background(.dogs), original: nil, game: Simulation(sample: .dogs))
    try store.write(second)
    #expect(try store.read().state.id == second.state.id)
    #expect(manager.fileExists(atPath: old.path))
    try manager.setAttributes([.immutable: false], ofItemAtPath: old.path)
    try store.write(second)
    #expect(!manager.fileExists(atPath: old.path))
    #expect(manager.fileExists(atPath: original.path))
    #expect(try store.read().state.id == second.state.id)
}

@Test func changingAndClearingPhotosProtectsOtherFiles() throws {
    let dir = try folder()
    let manager = FileManager.default
    defer { try? manager.removeItem(at: dir) }
    let store = WorldStore(directory: dir)
    let original = dir.appendingPathComponent(UUID().uuidString + ".png")
    let bytes = Data([1, 2, 3])
    try bytes.write(to: original)
    let first = World(image: Artwork.background(.flan), original: original, game: Simulation(sample: .flan))
    try store.write(first)
    #expect(manager.fileExists(atPath: original.path))
    try store.write(World(image: Artwork.background(.dogs), original: nil, game: Simulation(sample: .dogs)))
    #expect(!manager.fileExists(atPath: store.file(first.state.id).path))
    try store.clear()
    #expect(try Data(contentsOf: original) == bytes)
    #expect(try manager.contentsOfDirectory(atPath: dir.path) == [original.lastPathComponent])
}

@Test func fallbackFindsCleanEdges() throws {
    let c = try #require(
        CGContext(
            data: nil, width: 180, height: 180, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    c.setFillColor(CGColor(gray: 1, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: 180, height: 90))
    let image = try #require(c.makeImage())
    #expect(Photo.terrain(image).count == 1)
}

@Test func invalidSavedIdentitiesAndUnfinishedDragsAreRejected() throws {
    let dir = try folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = WorldStore(directory: dir)
    try store.write(World(image: Artwork.background(.flan), original: nil, game: Simulation(sample: .flan)))
    let data = try Data(contentsOf: store.manifest)
    let original = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    for fault in ["duplicate", "drag", "serial", "tick"] {
        var state = original
        var game = try #require(state["game"] as? [String: Any])
        var actors = try #require(game["actors"] as? [[String: Any]])
        switch fault {
        case "duplicate": actors[1]["id"] = actors[0]["id"]
        case "drag": actors[0]["action"] = "dangling"
        case "serial": game["serial"] = 0
        default: game["tick"] = Int.max
        }
        game["actors"] = actors
        state["game"] = game
        try JSONSerialization.data(withJSONObject: state).write(to: store.manifest)
        #expect(throws: MediaError.photo) { try store.read() }
    }
}

@Test func aSelectedFrameSurvivesLaterDeletionAndReducedMotion() async throws {
    let dir = try folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    var world = Simulation(sample: .dogs, seed: 17)
    world.grab(world.actors.last!.id)
    world.drag(to: CGPoint(x: 180, y: 200))
    let selected = Frame(world)
    for actor in world.actors { world.remove(actor.id) }
    let last = Frame(world)
    let renderer = SceneRenderer(Artwork.background(.dogs), reduceMotion: true)
    let file = dir.appendingPathComponent("frame.jpg")
    try await Export(renderer, frames: [selected, last], maximumSide: 600).write(.photo, to: file, frame: 0)
    let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
    let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let expected = try #require(
        renderer.bitmap(frame: selected, width: decoded.width, height: decoded.height))
    let later = try #require(renderer.bitmap(frame: last, width: decoded.width, height: decoded.height))
    let error = try difference(decoded, expected)
    #expect(error < 4)
    #expect(try difference(decoded, later) > error + 1)
}

@Test func numberedLayoutKeepsThePhotoAndAssignsDistinctHats() throws {
    // Encoded by 72161be with two red hikers, a tent and their former meeting point.
    let snapshot = #"""
        {"game":{"actors":[
        {"action":"idle","angle":0,"cooldown":0,"effect":0.35,"facing":1,"floor":0,"id":1,"kind":0,"pace":72.57558418375015,"position":[70,300],"target":4,"velocity":[0,0],"wait":0},
        {"action":"idle","angle":0,"cooldown":0,"effect":0.35,"facing":-1,"floor":0,"id":2,"kind":0,"pace":56.33908194009024,"position":[225,300],"target":4,"velocity":[0,0],"wait":0},
        {"action":"idle","angle":0,"cooldown":0,"effect":0.35,"facing":-1,"floor":0,"id":3,"kind":4,"pace":58.188265139095,"position":[316,300],"velocity":[0,0],"wait":0},
        {"action":"idle","angle":0,"cooldown":0,"effect":0.35,"facing":1,"floor":0,"id":4,"kind":8,"pace":68.34195834963332,"position":[30,300],"velocity":[0,0],"wait":0}
        ],"dragSpeed":[0,0],"held":[],"impact":false,"paths":[{"points":[[25,300],[380,300]]}],"seed":18399784447835434794,"serial":4,"size":[400,866.6666666666666],"tick":0},"id":"00000000-0000-0000-0000-000000001234"}
        """#
    let dir = try folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = WorldStore(directory: dir)
    let id = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000001234"))
    let placeholder = World.State(game: Simulation(sample: .cat), id: id, original: nil)
    try store.write(World(state: placeholder, image: Artwork.background(.cat)))
    let photo = try Data(contentsOf: store.file(id))
    let original = Data(snapshot.utf8)
    try original.write(to: store.manifest)
    let world = try store.read()
    let team = world.state.game.actors
    #expect(world.state.id == id)
    #expect(team.map(\.kind) == [.red, .red, .tent])
    #expect(team.map(\.position.x) == [70, 225, 316])
    #expect(team[0].personality.ornament != team[1].personality.ornament)
    #expect(team.allSatisfy { $0.target == nil })
    #expect(try Data(contentsOf: store.manifest) == original)
    try store.write(world)
    #expect(try Data(contentsOf: store.file(id)) == photo)
    let updated = try JSONDecoder().decode(World.State.self, from: Data(contentsOf: store.manifest))
    #expect(updated.game.actors == team)
    #expect(updated.game.serial == 4 && updated.game.isRestorable)
    try Data(snapshot.replacingOccurrences(of: #""kind":8"#, with: #""kind":99"#).utf8).write(
        to: store.manifest)
    #expect(throws: (any Error).self) { try store.read() }
}
