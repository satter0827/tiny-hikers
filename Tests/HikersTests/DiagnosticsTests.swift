import Foundation
@testable import HikersCore
@testable import HikersMedia
import HikersRendering
@testable import HikersUI
import Testing

private func temporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

private func entries(_ diagnostics: Diagnostics) async throws -> [Entry] {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .millisecondsSince1970
    return try decoder.decode([Entry].self, from: await diagnostics.snapshot())
}

@Test func boundedPrivateHistoryAndDeletion() async throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("events.jsonl")
    let start = Date()
    let first = Diagnostics(directory: root, limit: 2400, now: { start })
    let trace = Trace(first)
    for n in 1...40 { trace.record(.added, Evidence(tick: n)) }
    let events = try await entries(first)
    #expect(!events.isEmpty && events.count < 40)
    #expect(events.last?.sequence == 40)
    #expect(try Data(contentsOf: file).count <= 2400)
    #expect(try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    let handle = try FileHandle(forWritingTo: file)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data("broken".utf8))
    try handle.close()
    let second = Diagnostics(directory: root, now: { start })
    let next = Trace(second)
    next.record(.launch, .notice)
    let failure = NSError(
        domain: "PrivateName", code: 18,
        userInfo: [
            NSLocalizedDescriptionKey: "secret.jpg", NSFilePathErrorKey: "/secret-folder/original.png",
        ])
    next.record(.saveFailed, .error, reason: .imageWrite, error: failure)
    next.record(.saveFailed, .error, reason: .imageWrite, error: failure)
    let recovered = try await entries(second)
    #expect(recovered.count == events.count + 2)
    #expect(recovered.last?.code == 18)
    #expect(recovered.last?.domain == .other)
    #expect(recovered.last?.session != recovered.first?.session)
    #expect(recovered.last?.operation == recovered[events.count].operation)
    let json = String(decoding: await second.snapshot(), as: UTF8.self)
    let disk = try String(contentsOf: file, encoding: .utf8)
    for field in [
        "secret", "PrivateName", "original.png", "broken", "latitude", "position", "paths", "userInfo",
    ] {
        #expect(!json.contains(field) && !disk.contains(field))
    }
    let third = Diagnostics(directory: root, now: { start })
    Trace(third).record(.active, .debug)
    let remaining = try await entries(third)
    #expect(remaining.map(\.event) == [.launch, .saveFailed, .active])
    let expired = Diagnostics(directory: root, now: { start.addingTimeInterval(8 * 86400) })
    #expect(try await entries(expired).isEmpty)
    #expect(!FileManager.default.fileExists(atPath: file.path))
    Trace(expired).record(.active)
    try await expired.clear()
    try await Task.sleep(for: .milliseconds(600))
    #expect(try await entries(expired).isEmpty)
    #expect(!FileManager.default.fileExists(atPath: file.path))
}

@Test func restoreSaveAndRecoveryStages() async throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let diagnostics = Diagnostics(directory: root.appendingPathComponent("logs"))
    let store = WorldStore(directory: root.appendingPathComponent("World"))
    let trace = Trace(diagnostics)
    let sample = World(image: Artwork.background(.dogs), original: nil, game: Simulation(sample: .dogs))
    try trace.measure("Store") {
        #expect(throws: (any Error).self) { try store.read() }
        try store.write(sample)
        let world = try store.read()
        #expect(world.state.id == sample.state.id)
        let wrongSize = World(image: Artwork.background(.flan), original: nil, game: .onFrame())
        #expect(throws: MediaError.photo) { try store.write(wrongSize) }
        #expect(try store.read().state.id == sample.state.id)
        try Data("privatePhoto".utf8).write(to: store.manifest)
        #expect(throws: (any Error).self) { try store.read() }
        let invalid = WorldStore(directory: store.manifest)
        #expect(throws: (any Error).self) { try invalid.write(sample) }
        try store.write(sample)
        trace.record(.saveRecovered)
    }
    let events = try await entries(diagnostics)
    #expect(events.contains { $0.event == .restoreMissing })
    #expect(events.contains { $0.event == .restored })
    #expect(events.contains { $0.event == .restoreFailed && $0.reason == .manifestDecode })
    #expect(events.contains { $0.event == .saveFailed && $0.reason == .dimensions })
    #expect(events.contains { $0.event == .saveFailed && $0.reason == .directory })
    #expect(events.last?.event == .saveRecovered)
    #expect(events.allSatisfy { $0.operation == events.first?.operation })
    let unwritable = Diagnostics(directory: store.manifest)
    Trace(unwritable).record(.launch)
    #expect(try await entries(unwritable).count == 1)
    #expect(try store.read().state.id == sample.state.id)
}

@MainActor @Test func replacementDecisionKeepsItsOperation() async throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let diagnostics = Diagnostics(directory: root.appendingPathComponent("logs"))
    let studio = Studio(
        store: WorldStore(directory: root.appendingPathComponent("World")), diagnostics: diagnostics)
    studio.importPhoto(Artwork.background(.dogs), original: nil, paths: Backdrop.dogs.paths)
    for accept in [false, true] {
        studio.importPhoto(Artwork.background(.cat), original: nil, paths: Backdrop.cat.paths)
        let prompt = try #require(try await entries(diagnostics).last)
        #expect(prompt.event == .replacementRequested)
        studio.resolveReplacement(accept: accept)
        let result = try await entries(diagnostics).filter { $0.operation == prompt.operation }
        if accept {
            #expect(result.map(\.event) == [.replacementRequested, .saved, .committed])
        } else {
            #expect(result.map(\.event) == [.replacementRequested, .cancelled])
        }
    }
}

@Test func visionAndEncodingFailuresHaveIndependentOperations() async throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let diagnostics = Diagnostics(directory: root)
    let image = Artwork.background(.cat)
    let vision = Trace(diagnostics)
    vision.measure("Vision") {
        _ = Photo.detect(image) { _, _ in throw CocoaError(.fileReadUnknown) }
        _ = Photo.detect(image) { _, _ in }
    }
    let renderer = SceneRenderer(image)
    let export = Export(renderer, frames: [])
    let destination = root.appendingPathComponent("private.jpg")
    let encode = Trace(diagnostics)
    do {
        try await encode.measure("Encode") {
            try await export.write(.photo, to: destination)
        }
        Issue.record("Expected an error for empty input")
    } catch MediaError.encode {}
    let events = try await entries(diagnostics)
    #expect(events.map(\.event) == [.visionFallback, .visionResult, .exportFailed])
    #expect(events.map(\.reason) == [.vision, .noSubject, .render])
    #expect(events[0].operation == events[1].operation)
    #expect(events[1].operation != events[2].operation)
    #expect(Trace.current == nil)
}

@MainActor @Test func bridgeTraceIdentifiesAffectedRiders() async throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let diagnostics = Diagnostics(directory: root)
    let studio = Studio(diagnostics: diagnostics)
    studio.choose(.dogs)
    let bridge = try #require(studio.game.actors.first { $0.kind == .bridge })
    let red = try #require(studio.game.actors.first { $0.kind == .red })
    let deck = studio.game.paths.count
    #expect(red.floor == deck)
    studio.grab(bridge.id)
    studio.drag(to: bridge.position)
    studio.finishDrag(bridge.id, overDock: true, velocity: .zero)
    studio.undo()
    studio.tap(red.id)
    studio.grab(red.id)
    studio.release()
    studio.call(to: .zero, all: true)
    _ = studio.advance(now: 0)
    _ = studio.advance(now: 1)
    studio.capture()
    let events = try await entries(diagnostics)
    let grab = try #require(events.first { $0.event == .grab })
    let effect = try #require(events.first { $0.event == .supportChanged && $0.details.actor == red.id })
    #expect(events.contains { $0.event == .sample && $0.details.sample == .dogs && $0.details.seed != nil })
    #expect(grab.operation == effect.operation && grab.details.actor == bridge.id)
    #expect(events.contains { $0.operation == grab.operation && $0.event == .removed })
    #expect(effect.details.previousFloor == deck && effect.details.action == .air)
    #expect(effect.reason == .bridgeMoved && effect.details.related == bridge.id)
    #expect(!events.contains { $0.level == .fault })
    #expect(events.contains { $0.event == .slowUpdate })
    let before = Simulation(sample: .dogs, seed: 12)
    var after = before
    _ = after.remove(bridge.id)
    let other = try #require(after.actors.firstIndex { $0.floor == 0 })
    after.actors[other].floor = 999
    Trace(diagnostics).changes(from: before, to: after, target: bridge.id, reason: .bridgeRemoved)
    let faults = try await entries(diagnostics).filter { $0.level == .fault }
    #expect(faults.map(\.reason) == [.invalidFloor, .unrelatedRider])
}

@Test func returnTraceConnectsStartAndLanding() async throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let diagnostics = Diagnostics(directory: root)
    let path = try #require(Ridge([CGPoint(x: 35, y: 315), CGPoint(x: 365, y: 315)]))
    var game = Simulation(paths: [path], aspect: 1, seed: 17)
    game.add(.yellow, at: path.at(300))
    game.add(.red, at: path.at(140))
    let id = game.actors[1].id
    game.actors[1].launch(.zero)
    game.actors[1].peril = .absent(1)
    Trace.$current.withValue(Trace(diagnostics)) {
        for _ in 0..<170 { game.step() }
    }
    let events = try await entries(diagnostics).filter { $0.details.actor == id }
    let start = try #require(events.first { $0.event == .returnStarted })
    let end = try #require(events.first { $0.event == .returned })
    #expect(start.operation == end.operation && start.sequence < end.sequence)
    #expect(start.details.returnStyle != nil && start.details.returnStyle == end.details.returnStyle)
    #expect(end.details.floor == 0)
}

@MainActor @Test func intentionalPausesAreNotSlowUpdates() async throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let diagnostics = Diagnostics(directory: root)
    let studio = Studio(diagnostics: diagnostics)
    _ = studio.advance(now: 0)
    studio.noteSuspension(.menu)
    _ = studio.advance(now: 2.25)
    _ = studio.advance(now: 3)
    let events = try await entries(diagnostics)
    let resumed = try #require(events.first { $0.event == .updatesResumed })
    #expect(resumed.reason == .menu && resumed.details.delayMs == 2250)
    let gaps = events.filter { $0.event == .slowUpdate }
    #expect(gaps.map { $0.details.delayMs } == [750])
}

@Test func diagnosticsDoNotAlterSeededSimulation() async throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let diagnostics = Diagnostics(directory: root)
    let trace = Trace(diagnostics)
    let seed: UInt64 = 728
    var game = Simulation(sample: .dogs, seed: seed)
    let foot = game.paths[0].points[0]
    while game.canAdd(.green) { game.add(.green, at: foot) }
    while game.canAdd(.ball) { game.add(.ball, at: foot) }
    #expect(game.actors.count == 36)
    var reference = game
    let seconds = ProcessInfo.processInfo.environment["LONG_RUN"] == "1" ? 1800 : 8
    for _ in 0..<(seconds * Simulation.frequency) {
        Trace.$current.withValue(trace) { game.step() }
        reference.step()
    }
    #expect(game.actors == reference.actors, "seed=\(seed) tick=\(game.tick)")
    #expect(game.isRestorable)
    let events = try await entries(diagnostics)
    #expect(!events.isEmpty && events.count < game.tick)
    #expect(events.allSatisfy { $0.level != .fault })
    #expect(try Data(contentsOf: root.appendingPathComponent("events.jsonl")).count <= 1_000_000)
}
