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

@Test func sharedReportIncludesOnlyRecentContextAndAnonymousOperations() async throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let history = Diagnostics(directory: root)
    let trace = Trace(history)
    for _ in 0..<70 { trace.record(.added, Evidence(actor: 19, seed: 888)) }
    trace.record(.photoFailed, .error, reason: .permission, error: NSError(domain: "secret", code: 1))
    Trace(history).record(.cancelled)
    let data = try await history.sharedReport()
    let report = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
    #expect(report.count == 64)
    let allowed = Set(["version", "build", "operation", "elapsedMs", "event", "reason"])
    for item in report { #expect(Set(item.keys).isSubset(of: allowed)) }
    #expect(report[62]["reason"] as? String == "permission")
    #expect(report[62]["operation"] as? Int == 1)
    #expect(report[63]["operation"] as? Int == 2)
    try await history.clear()
    #expect(try await history.sharedReport() == Data("[]".utf8))
}

#if DEBUG
    private func entries(_ diagnostics: Diagnostics) async throws -> [Entry] {
        await diagnostics.entries()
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
        let json = String(decoding: try await second.sharedReport(), as: UTF8.self)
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

    @Test func noisyPlayRetainsContextAcrossRelaunch() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let diagnostics = Diagnostics(directory: root, limit: 12_000)
        let trace = Trace(diagnostics)
        trace.record(.sample, Evidence(sample: .dogs, seed: 728))
        trace.record(.grab, Evidence(actor: 1))
        trace.record(.invalidState, .fault, reason: .invalidFloor, Evidence(actor: 1))
        for tick in 1...200 { trace.record(.landed, Evidence(tick: tick)) }
        let events = try await entries(diagnostics)
        #expect(events.prefix(3).map(\.event) == [.sample, .grab, .invalidState])
        #expect(events.last?.details.tick == 200)
        #expect(events.map(\.sequence) == events.map(\.sequence).sorted())
        #expect(try Data(contentsOf: root.appendingPathComponent("events.jsonl")).count <= 12_000)
        let next = Diagnostics(directory: root, limit: 12_000)
        Trace(next).record(.launch)
        let loaded = try await entries(next)
        #expect(loaded.first?.details.seed == 728 && loaded.last?.event == .launch)
        #expect(loaded.first?.session != loaded.last?.session)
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
            try store.write(sample, replacingDamaged: true)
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

    @MainActor @Test func repeatedFailuresKeepEachOperationAndActor() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("World")
        let diagnostics = Diagnostics(directory: root.appendingPathComponent("logs"))
        let studio = Studio(store: WorldStore(directory: directory), diagnostics: diagnostics)
        studio.importPhoto(Artwork.background(.dogs), original: nil, paths: Backdrop.dogs.paths)
        let backup = root.appendingPathComponent("backup")
        try FileManager.default.moveItem(at: directory, to: backup)
        try Data().write(to: directory)
        for reason in [Reason.timer, .phase] {
            #expect(throws: (any Error).self) { try studio.checkpoint(reason) }
        }
        let trace = Trace(diagnostics)
        for id in [1, 1, 2] {
            trace.record(.invalidState, .fault, reason: .invalidFloor, Evidence(actor: id))
        }
        let events = try await entries(diagnostics)
        let attempts = events.filter { $0.event == .checkpoint }
        let failures = events.filter { $0.event == .saveFailed }
        #expect(attempts.count == 2)
        #expect(failures.map(\.operation) == attempts.map(\.operation))
        #expect(failures.map(\.reason) == [.directory, .directory])
        #expect(events.filter { $0.level == .fault }.map { $0.details.actor } == [1, 2])

        try FileManager.default.removeItem(at: directory)
        try FileManager.default.moveItem(at: backup, to: directory)
        try studio.checkpoint(.timer, recovering: true)
        let recovery = try await entries(diagnostics).suffix(3)
        #expect(recovery.map(\.event) == [.checkpoint, .saved, .saveRecovered])
        #expect(Set(recovery.map(\.operation)).count == 1)
    }

    @MainActor @Test func unreadableSaveDecisionKeepsItsOperation() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let diagnostics = Diagnostics(directory: root.appendingPathComponent("logs"))
        let folder = root.appendingPathComponent("World")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data([0]).write(to: folder.appendingPathComponent("world.json"))
        let studio = Studio(store: WorldStore(directory: folder), diagnostics: diagnostics)
        for accept in [false, true] {
            let trace = Trace(diagnostics)
            trace.record(.photoStarted, reason: .picker)
            trace.record(.terrainReady, reason: accept ? .manual : .automatic)
            Trace.$current.withValue(trace) {
                studio.importPhoto(
                    Artwork.background(.cat), original: nil, paths: accept ? [] : Backdrop.cat.paths)
            }
            let prompt = try #require(try await entries(diagnostics).last)
            #expect(prompt.event == .recoveryRequested)
            #expect(prompt.operation == trace.id)
            studio.resolveRecovery(accept: accept)
            let result = try await entries(diagnostics).filter { $0.operation == prompt.operation }
            if accept {
                #expect(
                    result.map(\.event) == [
                        .photoStarted, .terrainReady, .recoveryRequested, .saved, .committed,
                    ])
            } else {
                #expect(
                    result.map(\.event) == [.photoStarted, .terrainReady, .recoveryRequested, .cancelled])
            }
        }
    }

    @MainActor @Test func importingAfterAsyncAnalysisKeepsTheSaveFailure() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let diagnostics = Diagnostics(directory: root.appendingPathComponent("logs"))
        let store = WorldStore(directory: root.appendingPathComponent("World"))
        let studio = Studio(store: store, diagnostics: diagnostics)
        studio.importPhoto(Artwork.background(.cat), original: nil, paths: Backdrop.cat.paths)
        let original = studio.world.state.id
        let data = try Data(contentsOf: store.file(original))
        let trace = Trace(diagnostics)
        trace.record(.photoStarted, reason: .file)
        let photo = try await trace.measure("Photo analysis") { try await Photo.load(data) }
        #expect(Trace.current == nil)
        try FileManager.default.moveItem(at: store.directory, to: root.appendingPathComponent("backup"))
        try Data().write(to: store.directory)
        Trace.$current.withValue(trace) {
            studio.importPhoto(photo.image, original: nil, paths: photo.paths)
        }
        #expect(studio.world.state.id == original)
        let result = try await entries(diagnostics).filter { $0.operation == trace.id }
        #expect(result.prefix(2).map(\.event) == [.photoStarted, .decoded])
        #expect(result.contains { $0.event == .visionResult || $0.event == .visionFallback })
        #expect(result.suffix(2).map(\.event) == [.terrainReady, .saveFailed])
        #expect(result.last?.reason == .directory)
    }

    @MainActor @Test func editDecisionKeepsItsOperation() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let diagnostics = Diagnostics(directory: root)
        let studio = Studio(diagnostics: diagnostics)
        studio.choose(.dogs)
        studio.edit()
        studio.commit()
        let events = try await entries(diagnostics)
        let edit = try #require(events.first { $0.event == .edit })
        #expect(events.last?.event == .committed)
        #expect(events.last?.operation == edit.operation)
        studio.edit()
        studio.cancelEdit()
        let cancelled = try await entries(diagnostics).suffix(2)
        #expect(cancelled.map(\.event) == [.edit, .cancelled])
        #expect(cancelled.first?.operation == cancelled.last?.operation)
        #expect(cancelled.first?.operation != edit.operation)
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

    @MainActor @Test func interactionLogMatchesRecipientsAndRejectedTouches() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let diagnostics = Diagnostics(directory: root)
        let studio = Studio(diagnostics: diagnostics)
        studio.choose(.cat)
        let red = try #require(studio.game.actors.first { $0.kind == .red })
        studio.call(to: red.center)
        let responder = try #require(studio.game.actors.first { $0.responding })
        studio.give(.balloon, to: red.id)
        let balloon = try #require(studio.game.actors.last)
        #expect(balloon.tether == red.id)
        studio.grab(balloon.id)
        studio.drag(to: red.center)
        let missing = 99_999
        studio.grab(missing)
        studio.release()
        studio.tap(missing)
        studio.give(.balloon, to: missing)

        let events = try await entries(diagnostics)
        let call = try #require(events.first { $0.event == .call })
        #expect(call.details.count == 1 && call.details.actor == responder.id)
        let added = try #require(events.first { $0.event == .added })
        #expect(added.details.actor == balloon.id && added.details.related == red.id)
        let grab = try #require(events.first { $0.event == .grab })
        let release = try #require(events.first { $0.event == .release })
        #expect(grab.operation == release.operation)
        #expect(release.details.related == red.id)
        #expect(events.filter { $0.details.actor == missing }.map(\.event) == [.rejected, .rejected])
        #expect(events.last?.event == .rejected && events.last?.details.related == missing)

        let high = try #require(Ridge([CGPoint(x: 30, y: 80), CGPoint(x: 360, y: 80)]))
        let low = try #require(Ridge([CGPoint(x: 30, y: 260), CGPoint(x: 360, y: 260)]))
        studio.game = Simulation(paths: [high, low], aspect: 1, seed: 42)
        studio.game.add(.yellow, at: low.at(200))
        let person = studio.game.actors[0]
        studio.place(.rope, at: person.center)
        let rope = try #require(try await entries(diagnostics).last)
        #expect(rope.details.kind == .rope && rope.details.related == person.id)
        #expect(rope.details.actor == studio.game.actors[0].support)
        studio.call(to: person.center, all: true)
        let gathered = try #require(try await entries(diagnostics).last)
        #expect(gathered.event == .call && gathered.details.count == 1)
        #expect(gathered.details.actor == person.id && gathered.reason == .gather)
        #expect(call.reason == nil)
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
        #expect(
            events.contains { $0.event == .sample && $0.details.sample == .dogs && $0.details.seed != nil })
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
        var game = Trace.$current.withValue(trace) { Simulation(sample: .dogs, seed: seed) }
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
        #expect(events.count > 1 && events.count < game.tick)
        #expect(
            events.first?.event == .sample && events.first?.details.seed == seed,
            "first=\(events.first?.sequence ?? 0) last=\(events.last?.sequence ?? 0) count=\(events.count)")
        #expect(events.allSatisfy { $0.level != .fault })
        #expect(try Data(contentsOf: root.appendingPathComponent("events.jsonl")).count <= 1_000_000)
    }

    @Test func futureDatedHistoryIsNotRestoredOrShared() async throws {
        let folder = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let previous = Diagnostics(directory: folder, now: { now.addingTimeInterval(86400) })
        Trace(previous).record(.launch)
        #expect(await previous.entries().count == 1)
        let current = Diagnostics(directory: folder, now: { now })
        #expect(await current.entries().isEmpty)
        #expect(try await current.sharedReport() == Data("[]".utf8))
    }

    @Test func diagnosticCommandAcceptsExactlyTheAppCategories() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "scripts/diagnostic-values.json"))
        let categories = try JSONDecoder().decode([String: [String]].self, from: data)
        let expected = [
            "event": Event.allCases.map(\.rawValue), "reason": Reason.allCases.map(\.rawValue),
            "level": Severity.allCases.map(\.rawValue), "domain": FailureDomain.allCases.map(\.rawValue),
            "platform": Entry.Platform.allCases.map(\.rawValue), "kind": Kind.allCases.map(\.rawValue),
            "action": Action.allCases.map(\.rawValue), "returnStyle": ReturnStyle.allCases.map(\.rawValue),
            "sample": Backdrop.allCases.map(\.rawValue),
        ]
        #expect(categories == expected)
    }

    @Test func restoringAtTheSameInstantPreservesTimestampPrecision() async throws {
        let folder = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let instant = Date(timeIntervalSinceReferenceDate: 820_000_000.000005)
        let previous = Diagnostics(directory: folder, now: { instant })
        Trace(previous).record(.launch)
        #expect(await previous.entries().count == 1)
        let current = Diagnostics(directory: folder, now: { instant })
        #expect(await current.entries().count == 1)
    }
#endif
