import Foundation
import HikersCore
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
        #expect(item.url.lastPathComponent == (kind == .photo ? "フォトコトコ.jpg" : "フォトコトコ.mp4"))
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
    #expect(studio.size == studio.game.size)
    #expect(studio.world.state.id == before)
    studio.draft?.stroke = [CGPoint(x: 120, y: 300)]
    studio.draft?.finish()
    #expect(studio.draft?.invalid == true)
    studio.draft = nil
    studio.place(.yellow)
    let team = studio.game.actors.filter(\.kind.person)
    studio.importPhoto(photo, original: nil, paths: Backdrop.dogs.paths)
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
    #expect(studio.game.population == 0)
    #expect(studio.deleted == nil)
}

@MainActor @Test func buildingAndUndo() {
    let studio = Studio()
    studio.choose(.dogs)
    studio.place(.bridge)
    #expect(studio.feedback != nil)
    let p = studio.game.paths[0].at(110)
    studio.place(.bridge, at: p); studio.bridgePoint(p)
    #expect(studio.anchor != nil)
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
