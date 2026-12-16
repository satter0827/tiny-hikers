import Foundation
@testable import HikersCore
import HikersMedia
import HikersRendering
@testable import HikersUI
import Testing

#if os(macOS)
    @Test func confirmedReplacementPreservesOriginalAndSurvivesFailure() throws {
        let item = try Delivery(.photo)
        defer { item.discard() }
        let dir = item.url.deletingLastPathComponent()
        let source = dir.appendingPathComponent("source.jpg")
        let alias = dir.appendingPathComponent("alias.jpg")
        let output = dir.appendingPathComponent("edited.jpg")
        try Data([1]).write(to: source)
        try FileManager.default.linkItem(at: source, to: alias)
        try Data([2]).write(to: item.url)
        try item.writeConfirmed(to: output, protecting: source)
        try Data([3]).write(to: item.url)
        try item.writeConfirmed(to: output, protecting: source)
        for url in [source, alias] {
            #expect(throws: Delivery.OriginalFile.self) {
                try item.writeConfirmed(to: url, protecting: source)
            }
        }
        try FileManager.default.removeItem(at: item.url)
        #expect(throws: (any Error).self) { try item.writeConfirmed(to: output, protecting: source) }
        #expect(try Data(contentsOf: source) == Data([1]))
        #expect(try Data(contentsOf: alias) == Data([1]))
        #expect(try Data(contentsOf: output) == Data([3]))
    }
#endif

@MainActor @Test func displayCoordinatesAndTemporaryFiles() throws {
    for kind in [Output.video, .photo] {
        let item = try Delivery(kind)
        try Data([1]).write(to: item.url)
        #expect(item.url.lastPathComponent == playText("app.name") + "." + kind.suffix)
        item.discard()
        #expect(!FileManager.default.fileExists(atPath: item.url.path))
    }
}

@Test func lateShareCompletionCannotDiscardAnotherExport() throws {
    let first = try Delivery(.photo)
    let second = try Delivery(.video)
    defer {
        first.discard()
        second.discard()
    }
    try Data([1]).write(to: first.url)
    try Data([2]).write(to: second.url)
    var active: Delivery? = second
    let finished = first.finishSharing(current: &active)
    #expect(!finished)
    #expect(!FileManager.default.fileExists(atPath: first.url.path))
    #expect(active?.id == second.id)
    #expect(try Data(contentsOf: second.url) == Data([2]))
    let done = second.finishSharing(current: &active)
    #expect(done)
    #expect(active == nil)
    #expect(!FileManager.default.fileExists(atPath: second.url.path))
}

@Test func abandonedShareCleansUpAfterTheLastOwnerReleasesIt() throws {
    func prepare() throws -> URL {
        let item = try Delivery(.photo)
        try Data([3]).write(to: item.url)
        return item.url
    }
    let url = try prepare()
    #expect(!FileManager.default.fileExists(atPath: url.path))
}

@MainActor @Test func captureFreezesARealMoment() throws {
    let studio = Studio()
    studio.choose(.flan)
    studio.advance(now: 0)
    for i in 1...121 { studio.advance(now: Double(i) / 60) }
    let actual = studio.game.tick
    studio.capture()
    #expect(studio.frame.tick == actual)
    #expect(studio.clip.count == actual / 2)
    studio.play()
    #expect(studio.index == 0)
    for i in 0...25 { studio.advance(now: 10 + Double(i) * 0.1) }
    #expect(!studio.playing)
    #expect(studio.game.tick == actual)
    studio.resume()
    #expect(!studio.frozen)
    studio.paused = true; studio.advance(now: 100); studio.advance(now: 140)
    #expect(studio.game.tick == actual)
    studio.paused = false; studio.advance(now: 190)
    #expect(studio.game.tick <= actual + 6)
}

@MainActor @Test func switchOnlyAfterValidPath() throws {
    let studio = Studio()
    let before = studio.world.state.id
    let photo = Artwork.background(.dogs)
    studio.importPhoto(photo, original: nil, paths: [])
    studio.commit()
    #expect(studio.size == Terrain.size(aspect: Double(photo.width) / Double(photo.height)))
    #expect(studio.size != studio.game.size)
    #expect(studio.world.state.id == before)
    studio.draft?.stroke = [CGPoint(x: 120, y: 300)]
    studio.draft?.finish()
    #expect(studio.draft?.invalid == true)
    studio.draft = nil
    #expect(studio.onFrame && studio.size == studio.game.size)
    studio.importPhoto(photo, original: nil, paths: Backdrop.dogs.paths)
    studio.place(.yellow)
    let team = studio.game.actors.filter(\.kind.person)
    studio.importPhoto(photo, original: nil, paths: Backdrop.dogs.paths)
    #expect(studio.awaitingReplacement)
    studio.resolveReplacement(accept: true)
    #expect(studio.game.actors.map(\.id) == team.map(\.id))
    #expect(studio.game.actors.map(\.pace) == team.map(\.pace))
    studio.edit()
    studio.draft?.erase = true
    studio.draft?.stroke = [Backdrop.dogs.paths[0].at(100)]
    studio.draft?.finish()
    #expect(studio.draft?.paths.count == Backdrop.dogs.paths.count - 1)
    studio.draft?.erase = false
    studio.draft?.stroke = [CGPoint(x: 50, y: 180), CGPoint(x: 210, y: 160)]
    studio.draft?.finish()
    studio.commit()
    #expect(studio.game.paths.last?.left == 50)
    for a in studio.game.actors { studio.putAway(a.id) }
    studio.importPhoto(photo, original: nil, paths: Backdrop.dogs.paths)
    #expect(studio.awaitingReplacement)
    studio.resolveReplacement(accept: true)
    #expect(studio.game.population == 0)
    #expect(studio.deleted == nil)
}

@Test func drawingHintsFollowTheCurrentTool() {
    var draft = Draft(
        image: Artwork.background(.cat), original: nil, paths: Backdrop.cat.paths, replacing: false)
    #expect(draft.instruction == .draw)
    draft.stroke = [.zero]
    draft.finish()
    #expect(draft.instruction == .extend)
    draft.erase = true
    #expect(draft.instruction == .erase)
    draft.stroke = [.zero]
    draft.finish()
    #expect(draft.instruction == .aim)
    draft.erase = false
    #expect(!draft.invalid)
}

@MainActor @Test func namesDistinguishHatsAndExplainTrayActions() throws {
    let studio = Studio()
    studio.choose(.cat)
    for actor in studio.game.actors { studio.putAway(actor.id) }
    for _ in 0..<Simulation.peopleLimit { studio.place(.red) }
    let text = try localized("ja")
    let names = studio.game.actors.map { text.name($0, in: studio.game.actors) }
    #expect(Set(names).count == Simulation.peopleLimit)
    #expect(names.allSatisfy { $0.contains("赤ぼうし") })
    #expect(text.addLabel(.yellow) == "友だちが大好きな黄ぼうしを追加")
    #expect(text.addLabel(.green) == "食いしんぼうの緑ぼうしを追加")
    #expect(text.addLabel(.bridge) == "つり橋をかける")
    #expect(text.addLabel(.rice) == "おにぎりを置く")
}

@MainActor @Test func pausedSceneLetsTheRippleFadeWithoutMovingTheWalkers() {
    let studio = Studio()
    studio.choose(.cat)
    studio.paused = true
    let point = studio.game.paths[1].at(175)
    studio.game.call(to: point)
    let walkers = studio.game.actors
    studio.advance(now: 0)
    studio.advance(now: 0.35)
    #expect(studio.game.continuingCall(near: point))
    studio.advance(now: 0.8)
    #expect(!studio.game.continuingCall(near: point))
    #expect(studio.game.actors == walkers)
}

@MainActor @Test func buildingAndUndo() {
    let studio = Studio()
    studio.choose(.dogs)
    studio.place(.bridge)
    #expect(studio.feedback != nil)
    let p = studio.game.paths[0].at(110)
    studio.place(.bridge, at: p); studio.bridgePoint(p)
    #expect(studio.anchor != nil)
    #expect(studio.feedback == .bridge(.tooShort))
    studio.bridgePoint(studio.game.paths[1].at(305))
    #expect(studio.anchor == nil)
    let id = studio.game.actors.last!.id
    studio.putAway(id)
    #expect(studio.deleted?.id == id)
    studio.undo()
    #expect(studio.deleted == nil)
    for _ in 0..<15 { studio.place(.green) }
    #expect(studio.game.population == 12)
}

@Test func mapFromZoomedViewport() {
    let camera = Camera(zoom: 2, offset: CGSize(width: 15, height: 35))
    let size = CGSize(width: 400, height: 600)
    let rect = camera.rect(size, in: size)
    #expect(rect.width == 800)
    #expect(Camera.map(CGPoint(x: 215, y: 335), in: rect, to: size) == CGPoint(x: 200, y: 300))
    let fit = Camera(full: true).rect(size, in: CGSize(width: 320, height: 320))
    #expect(fit.height == 320)
}

@Test func automaticZoomOnlyFramesSmallSprites() {
    let portrait = Terrain.size(aspect: 0.45)
    let area = CGSize(width: 844, height: 390)
    let path = Backdrop.cat.paths[0]
    let camera = Camera().fitted(to: portrait, in: area, path: path)
    #expect(camera.zoom > 1)
    #expect(camera.fitted(to: portrait, in: area, path: path) == camera)
    #expect(Camera(full: true).fitted(to: portrait, in: area, path: path).zoom == 1)
}

@MainActor @Test func editAndResumeKeepTheScaleOfAHighRidge() throws {
    let photo = Artwork.background(.cat)
    let studio = Studio()
    let high = try #require(Ridge([CGPoint(x: 30, y: 48), CGPoint(x: 320, y: 48)]))
    studio.importPhoto(photo, original: nil, paths: [high])
    let size = studio.size
    #expect(size.width > Terrain.baseSide)
    studio.edit()
    #expect(studio.size == size)
    studio.commit()
    studio.capture()
    #expect(studio.frame.size == size)
    studio.resume()
    let store = WorldStore(directory: URL.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    defer { try? FileManager.default.removeItem(at: store.directory) }
    try store.write(studio.world)
    let restored = try store.read()
    #expect(restored.state.game.size == size)
    #expect(restored.state.game.actors == studio.game.actors)
}

@MainActor @Test func newPhotoStartsPlayingButAbandoningADraftKeepsThePreviousPause() {
    let studio = Studio()
    studio.paused = true
    let before = studio.game.actors
    let image = Artwork.background(.dogs)
    studio.importPhoto(image, original: nil, paths: [])
    studio.draft = nil
    #expect(studio.paused)
    #expect(studio.game.actors == before)
    studio.importPhoto(image, original: nil, paths: Backdrop.dogs.paths)
    #expect(!studio.frozen)
}

@Test(arguments: [CGSize(width: 390, height: 844), CGSize(width: 844, height: 390)])
func onlyTheInsideOfThePrintSelectsAPhoto(area: CGSize) {
    let field = Field.opening(in: area, insets: .init())
    let frame = field.printRect
    let photo = field.photoRect
    #expect(frame.contains(photo))
    #expect(photo.contains(CGPoint(x: frame.midX, y: frame.midY)))
    #expect(!photo.contains(CGPoint(x: frame.midX, y: frame.minY + 1)))
    #expect(!photo.contains(CGPoint(x: frame.midX, y: frame.maxY - 1)))
    #expect(photo.minX > frame.minX && photo.maxX < frame.maxX)
}

@MainActor @Test func openingSupportsPlayWithoutAPhoto() throws {
    let studio = Studio()
    #expect(studio.onFrame)
    #expect(studio.image == nil)
    #expect(studio.game.actors.map(\.kind) == [.red, .yellow, .green])
    let field = Field.opening(in: CGSize(width: 390, height: 844), insets: .init())
    let edge = try #require(studio.game.paths.first)
    #expect(field.point(field.printRect.origin).distance(to: edge.at(edge.left)) < 0.01)
    #expect(abs(field.printRect.width / field.scale - edge.width) < 0.01)
    let yellow = studio.game.actors[1]
    #expect(studio.game.actors.last?.action == .sleep)
    studio.game.grab(yellow.id)
    studio.game.drag(to: CGPoint(x: 155, y: 225))
    #expect(studio.game.actors.filter { $0.action == .dangling }.count == 1)
    studio.game.release(velocity: CGPoint(x: 60, y: 200))
    // The delay and route home vary. Wait for this hiker to land, not just to cross the edge.
    for i in 0...Play.deadline {
        studio.advance(now: Double(i) / Double(Simulation.frequency))
        if studio.game.actors.contains(where: { $0.id == yellow.id && $0.floor == 0 }) { break }
    }
    let returned = try #require(studio.game.actors.first { $0.id == yellow.id })
    #expect(returned.floor == 0 && returned.lastReturn != nil)
    #expect(returned.position == edge.at(returned.position.x))
    #expect(returned.personality == yellow.personality)
    studio.place(.tent); studio.putAway(yellow.id); studio.edit(); studio.capture()
    #expect(studio.draft == nil && !studio.reviewing)
    #expect(studio.game.actors.count == 3)
    let team = studio.game.actors
    studio.choose(.dogs); studio.goBack()
    #expect(studio.onFrame && studio.game.actors == team)
    studio.choose(.dogs)
    #expect(studio.game.population == 4)
    studio.importPhoto(Artwork.background(.flan), original: nil, paths: Backdrop.flan.paths)
    #expect(!studio.sampling && !studio.onFrame)
    #expect(studio.game.actors.map(\.pace) == team.map(\.pace))
    studio.capture()
    #expect(studio.clip.count == 1)
}

@MainActor @Test func aDragOnlyAffectsThePlaygroundWhereItStarted() throws {
    let studio = Studio()
    let id = try #require(studio.game.actors.first?.id)
    studio.game.grab(id)
    studio.game.drag(to: CGPoint(x: 180, y: 390))
    studio.finishDrag(id, overDock: true, velocity: .zero)
    #expect(studio.game.grabbed == nil && studio.game.population == 3)
    studio.game.grab(id)
    studio.choose(.flan)
    let sample = studio.game.actors
    #expect(sample.contains { $0.id == id })
    studio.finishDrag(id, overDock: true, velocity: .zero)
    #expect(studio.game.actors == sample)
    studio.game.grab(id)
    studio.interrupt()
    studio.finishDrag(id, overDock: true, velocity: .zero)
    #expect(studio.game.population == 3)
    studio.game.grab(id)
    studio.finishDrag(id, overDock: true, velocity: .zero)
    #expect(studio.game.population == 2)
    studio.goBack()
    #expect(studio.game.grabbed == nil && studio.game.population == 3)
}

@MainActor @Test func undoBelongsToThePlaygroundThatRemovedTheItem() throws {
    let studio = Studio()
    studio.importPhoto(Artwork.background(.flan), original: nil, paths: Backdrop.flan.paths)
    studio.place(.tent)
    let tent = try #require(studio.game.actors.last)
    studio.putAway(tent.id)
    studio.choose(.dogs)
    #expect(studio.deleted == nil)
    studio.choose(.cat)
    studio.putAway(try #require(studio.game.actors.first).id)
    studio.goBack()
    #expect(studio.deleted == tent)
    studio.undo()
    #expect(studio.game.actors.contains { $0.id == tent.id && $0.kind == .tent })
    studio.putAway(tent.id)
    studio.choose(.dogs)
    studio.importPhoto(Artwork.background(.cat), original: nil, paths: Backdrop.cat.paths)
    #expect(studio.awaitingReplacement)
    studio.resolveReplacement(accept: true)
    #expect(!studio.sampling && studio.deleted == nil)
}

@MainActor @Test func samplesNeverReplaceThePersonalSession() throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let store = WorldStore(directory: directory)
    defer { try? FileManager.default.removeItem(at: directory) }
    let studio = Studio(store: store)
    try studio.checkpoint()
    studio.choose(.cat); try studio.checkpoint()
    #expect(Studio(store: store).onFrame)
    let original = directory.appending(path: "original.jpg")
    studio.importPhoto(Artwork.background(.flan), original: original, paths: Backdrop.flan.paths)
    try Data([7]).write(to: original)
    studio.place(.red); studio.place(.yellow); studio.place(.tent)
    studio.advance(now: 0); studio.advance(now: 0.1)
    studio.paused = true
    studio.camera = Camera(full: true)
    let mine = studio.world
    let team = studio.game.actors.filter(\.kind.person)
    studio.choose(.dogs); studio.choose(.cat)
    #expect(studio.original == original)
    studio.putAway(studio.game.actors.last!.id)
    studio.place(.ball); try studio.checkpoint()
    let restored = Studio(store: store)
    #expect(restored.world.state.id == mine.state.id)
    #expect(restored.game.actors == mine.state.game.actors)
    studio.goBack()
    #expect(studio.paused && studio.camera.full)
    #expect(studio.game.actors == mine.state.game.actors)
    studio.capture()
    #expect(studio.clip.count > 1)
    studio.resume()
    studio.choose(.cat); studio.choose(.dogs)
    let sample = studio.world.state.id
    studio.importPhoto(Artwork.background(.cat), original: nil, paths: [])
    #expect(studio.world.state.id == sample)
    studio.draft = nil
    #expect(try store.read().state.id == mine.state.id)
    studio.importPhoto(Artwork.background(.cat), original: nil, paths: Backdrop.cat.paths)
    #expect(studio.awaitingReplacement)
    studio.resolveReplacement(accept: true)
    #expect(studio.game.actors.map(\.id) == team.map(\.id))
    #expect(studio.game.actors.map(\.pace) == team.map(\.pace))
    #expect(try store.read().state.id == studio.world.state.id)
    for actor in studio.game.actors { studio.putAway(actor.id) }
    studio.choose(.dogs)
    studio.importPhoto(Artwork.background(.flan), original: nil, paths: [])
    studio.draft?.paths = Backdrop.flan.paths
    studio.commit()
    #expect(studio.awaitingReplacement && !studio.movingPeople)
    studio.resolveReplacement(accept: true)
    #expect(studio.game.population == 0)
    try studio.reset()
    #expect(studio.onFrame && Studio(store: store).onFrame)
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["original.jpg"])
}

@MainActor @Test func unreadableSaveIsNotOverwrittenByOpeningOrSampling() throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let store = WorldStore(directory: directory)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let manifest = directory.appending(path: "world.json")
    let invalid = Data([0, 1, 2])
    try invalid.write(to: manifest)
    let studio = Studio(store: store)
    #expect(studio.onFrame && studio.canReset)
    studio.choose(.flan); try studio.checkpoint()
    #expect(!studio.canReset)
    #expect(try Data(contentsOf: manifest) == invalid)
    let blocked = Studio(store: WorldStore(directory: manifest))
    blocked.importPhoto(Artwork.background(.dogs), original: nil, paths: Backdrop.dogs.paths)
    #expect(blocked.onFrame && blocked.feedback == .saveError)
    #expect(try Data(contentsOf: manifest) == invalid)
    let unknown = directory.appending(path: UUID().uuidString + ".png")
    try invalid.write(to: unknown)
    studio.goBack()
    #expect(studio.canReset)
    try studio.reset()
    #expect(!studio.canReset)
    #expect(!FileManager.default.fileExists(atPath: manifest.path))
    #expect(try Data(contentsOf: unknown) == invalid)
    #expect(Studio(store: store).onFrame)
}
