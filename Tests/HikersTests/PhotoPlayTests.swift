import Foundation
@testable import HikersCore
@testable import HikersMedia
import HikersRendering
@testable import HikersUI
import Testing

private let trail = Ridge([CGPoint(x: 12, y: 310), CGPoint(x: 388, y: 310)])!

@Test func swipeCommitsOnlyInTheOriginalDirectionOfTravel() {
    var swipe = Swipe()
    swipe.update(from: .zero, to: CGPoint(x: 8, y: 0))
    #expect(swipe.isPending)
    swipe.update(from: .zero, to: CGPoint(x: -80, y: 4))
    #expect(swipe.offset(width: 390, available: [1]) == -80)
    #expect(swipe.destination(width: 390, speed: 0, available: [1]) == 1)
    #expect(swipe.destination(width: 390, speed: 0, available: [-1]) == nil)
    swipe.update(from: .zero, to: CGPoint(x: -11, y: 0))
    #expect(swipe.destination(width: 390, speed: 600, available: [1]) == nil)
    var flick = Swipe()
    flick.update(from: .zero, to: CGPoint(x: 32, y: 0))
    #expect(flick.destination(width: 390, speed: 600, available: [-1]) == -1)
    var vertical = Swipe()
    vertical.update(from: .zero, to: CGPoint(x: 5, y: 23))
    vertical.update(from: .zero, to: CGPoint(x: -180, y: 30))
    #expect(vertical.offset(width: 390, available: [1]) == 0)
    #expect(vertical.destination(width: 390, speed: -800, available: [1]) == nil)
}

#if os(macOS)
    @MainActor @Test func reopeningIdenticalFilesProtectsTheSelectedOriginal() throws {
        let export = try Delivery(.photo)
        defer { export.discard() }
        let directory = export.url.deletingLastPathComponent()
        let store = WorldStore(directory: directory.appending(path: "play"))
        let studio = Studio(store: store)
        let image = Artwork.background(.flan)
        let first = directory.appending(path: "first.jpg")
        let second = directory.appending(path: "second.jpg")
        let bytes = Data([1, 2, 3])
        let key = WorldStore.digest(bytes)
        try bytes.write(to: first)
        try bytes.write(to: second)
        try Data([4]).write(to: export.url)
        studio.importPhoto(image, original: first, paths: Backdrop.flan.paths, key: key)
        studio.place(.tent)
        studio.paused = true
        let id = studio.world.state.id
        studio.importPhoto(image, original: second, paths: [], key: key)
        #expect(studio.world.state.id == id && studio.paused)
        #expect(studio.game.actors.contains { $0.kind == .tent })
        #expect(throws: Delivery.OriginalFile.self) {
            try export.writeConfirmed(to: second, protecting: studio.original)
        }
        #expect(try Data(contentsOf: second) == bytes)
        #expect(Studio(store: store).original == second)
        studio.choose(.dogs)
        studio.importPhoto(image, original: first, paths: [], key: key)
        #expect(!studio.sampling && studio.original == first && studio.paused)
    }
#endif

@MainActor @Test func layoutAndTeamSurviveBrowsingAndPermissionChanges() throws {
    let store = WorldStore(directory: URL.temporaryDirectory.appending(path: UUID().uuidString))
    defer { try? FileManager.default.removeItem(at: store.directory) }
    let studio = Studio(store: store)
    let first = Artwork.background(.flan), second = Artwork.background(.dogs)
    #expect(try studio.needsAnalysis(first, asset: "A"))
    studio.importPhoto(first, original: nil, paths: Backdrop.flan.paths, asset: "A")
    #expect(try !studio.needsAnalysis(first, asset: "A"))
    studio.place(.tent)
    studio.edit()
    studio.draft?.paths.append(trail)
    studio.commit()
    let paths = studio.game.paths
    studio.paused = true
    studio.importPhoto(second, original: nil, paths: [], asset: "B")
    #expect(studio.game.population == 3 && studio.game.actors.count == 3 && studio.paused)
    studio.place(.yellow)
    studio.place(.spring)
    let team = studio.game.actors.filter(\.kind.person)
    #expect(try !studio.needsAnalysis(first, asset: "A"))
    studio.importPhoto(first, original: nil, paths: [], asset: "A")
    #expect(studio.game.paths == paths && studio.game.actors.first?.kind == .tent)
    #expect(studio.game.actors.filter(\.kind.person).map(\.id) == team.map(\.id))
    #expect(studio.game.actors.filter(\.kind.person).map(\.personality) == team.map(\.personality))
    #expect(!FileManager.default.fileExists(atPath: store.file(studio.world.state.id).path))
    let restored = Studio(store: store)
    #expect(restored.pendingRestore?.asset == "A" && restored.image == nil)
    #expect(try !restored.needsAnalysis(first, asset: "A"))
    restored.importPhoto(first, original: nil, paths: [], asset: "A")
    #expect(restored.game.actors == studio.game.actors)
    restored.paused = true
    restored.hideUnavailablePhoto()
    #expect(restored.paused)
    #expect(restored.image == nil && restored.game.population == team.count)
    restored.importPhoto(second, original: nil, paths: [], asset: "B")
    #expect(restored.game.actors.first?.kind == .spring && restored.game.population == 4)
    #expect(try store.libraryState()?.asset == "B")
    try restored.reset()
    #expect(try store.layout(for: "library/A", image: first) == nil)
}

@MainActor @Test(arguments: [-1.0, 1.0]) func onlyDeliberateThrowsExitAtVisibleSides(_ direction: Double)
    throws
{
    let studio = Studio()
    studio.importPhoto(Artwork.background(.cat), original: nil, paths: [trail])
    let person = try #require(studio.game.actors.first)
    let view = CGRect(x: 100, y: 0, width: 200, height: 400)
    studio.grab(person.id)
    studio.drag(to: CGPoint(x: 200 + direction * 90, y: 150))
    studio.finishDrag(
        person.id, overDock: false, velocity: CGPoint(x: direction * 500, y: -20), viewport: view)
    studio.advance(now: 0); studio.advance(now: 0.1)
    #expect(studio.game.population == 2)
    #expect(studio.deleted?.id == person.id)
    studio.undo()
    #expect(studio.game.population == 3)
    let index = try #require(studio.game.actors.firstIndex { $0.id == person.id })
    studio.game.actors[index].position = CGPoint(x: 200 + direction * 90, y: 130)
    studio.game.actors[index].launch(CGPoint(x: direction * 620, y: -30))
    for _ in 0..<80 { studio.game.step() }
    #expect(studio.game.population == 3 && studio.deleted == nil)
}

@Test func ballLeavesTheHandAndCanBeCaught() throws {
    for seed in 1...32 {
        var game = Simulation(paths: [trail], aspect: 1, seed: UInt64(seed))
        game.add(.yellow, at: trail.at(104)); game.add(.red, at: trail.at(270))
        game.add(.ball, at: trail.at(104))
        let owner = game.actors[0].id, receiver = game.actors[1].id
        game.actors[0].target = game.actors[2].id
        game.step()
        #expect(game.actors[2].carriedBy == owner)
        var thrown = false, caught = false
        for _ in 0..<100 {
            game.step()
            if game.actors[2].passer == owner {
                thrown = true
                #expect(game.actors[0].contactDelay == 0)
            }
            if game.actors[2].carriedBy == receiver { caught = true; break }
        }
        #expect(thrown && caught)
    }
}

@Test func riceChangesHandsOnlyWithinReachAndAfterTheDelay() {
    var game = Simulation(paths: [trail], aspect: 1, seed: 5)
    game.add(.green, at: trail.at(100)); game.add(.red, at: trail.at(175)); game.add(.rice, at: trail.at(100))
    game.actors[0].target = game.actors[2].id
    game.step()
    let first = game.actors[0].id, other = game.actors[1].id
    for _ in 0..<12 {
        game.actors[1].position = trail.at(game.actors[0].position.x + 40)
        game.step()
        #expect(game.actors[2].carriedBy == first)
    }
    for _ in 0..<20 {
        game.actors[1].position = trail.at(230)
        game.step()
        #expect(game.actors[2].carriedBy == first)
    }
    game.actors[1].position = trail.at(game.actors[0].position.x + 38)
    game.step()
    #expect(game.actors[2].carriedBy == other)
    for _ in 0..<30 { game.step() }
    #expect(game.actors[2].carriedBy == other)
}

@Test func oneBalloonKeepsTheWalkerGroundedUntilJump() {
    var game = Simulation(paths: [trail], aspect: 1, seed: 1)
    game.add(.yellow, at: trail.at(136))
    let walker = game.actors[0]
    game.drop(.balloon, at: walker.center)
    #expect(game.actors[0].floor == 0)
    game.tap(walker.id)
    for _ in 0..<20 { game.step() }
    #expect(game.actors[0].position.y < walker.position.y - 50 && game.actors[1].tether == walker.id)
    game.tap(game.actors[1].id)
    #expect(game.actors.count == 1)
}

@Test func seesawWalkerTakesOffAfterWindup() {
    var game = Simulation(paths: [trail], aspect: 1, seed: 7)
    game.add(.green, at: trail.at(135)); game.add(.yellow, at: trail.at(200))
    game.add(.seesaw, at: trail.at(200))
    let board = game.actors[2].id
    var first = game.actors[0]
    game.onBoard(&first, 2, hitX: 158, impact: 0)
    game.actors[0] = first
    game.actors[1].target = board
    game.step()
    #expect(game.actors[1].peeking)
    var lifted = false
    for _ in 0..<90 {
        game.step()
        if game.actors[0].velocity.y < -300 && game.actors[1].action == .wave { lifted = true; break }
    }
    #expect(lifted)
}

@Test func audioEventsAreDistinctBoundedAndPanned() {
    let crowded = Array(repeating: SoundEvent(.step), count: 8) + [SoundEvent(.pop)]
    #expect(SoundEvent.mix(crowded).count == SoundEvent.voices)
    #expect(SoundEvent.mix(crowded).first?.kind == .pop)
    #expect(Effects.playback(crowded).frameLength > 0)
    var signatures = Set<[Float]>()
    for kind in SoundEvent.Kind.allCases {
        let pcm = Effects.buffer([[SoundEvent(kind, pan: 1)], [], []])
        let data = pcm.floatChannelData!
        let n = Int(pcm.frameLength)
        let right = Array(UnsafeBufferPointer(start: data[1], count: n))
        let left = Array(UnsafeBufferPointer(start: data[0], count: n))
        #expect(right.map(abs).max()! > left.map(abs).max()!)
        signatures.insert(right)
    }
    #expect(signatures.count == SoundEvent.Kind.allCases.count)
    var game = Simulation(paths: [trail], aspect: 1)
    for n in 0..<12 { game.add(.green, at: trail.at(Double(n) * 30 + 16)) }
    var count = 0
    for _ in 0..<Simulation.frequency {
        game.step()
        count += game.sounds.filter { $0.kind == .step }.count
        #expect(game.sounds.count <= SoundEvent.voices)
    }
    #expect(count <= 6)
}

@Test func snackDisappearsOnlyAfterTheLastBite() {
    var game = Simulation(paths: [trail], aspect: 1, seed: 1)
    game.add(.green, at: trail.at(100)); game.add(.rice, at: trail.at(100))
    game.step()
    let owner = game.actors[0].id
    #expect(game.actors[0].action == .snack)
    for _ in 0..<70 { game.step() }
    #expect(game.actors.count == 2 && game.actors.last?.carriedBy == owner)
    for _ in 0..<30 { game.step() }
    #expect(game.actors.count == 1 && game.actors.first?.id == owner)
    #expect(game.lost == nil && game.isRestorable)
}

@Test func tentDoorsKeepTheSameVisitorAndCancelSafely() throws {
    let high = try #require(Ridge([CGPoint(x: 245, y: 115), CGPoint(x: 360, y: 115)]))
    var game = Simulation(paths: [trail, high], aspect: 1, seed: 1)
    game.add(.green, at: trail.at(90))
    game.add(.tent, at: trail.at(90))
    game.add(.tent, at: high.at(290))
    let person = game.actors[0], exit = game.actors[2].id
    #expect(!game.interested(person, in: game.actors[2]))
    game.step()
    #expect(game.actors[0].doorway == game.actors[1].id)
    var interrupted = game
    interrupted.remove(exit)
    var moved = game
    moved.grab(game.actors[1].id); moved.drag(to: trail.at(210)); moved.release()
    var restored = try JSONDecoder().decode(Simulation.self, from: JSONEncoder().encode(game))
    for _ in 0..<38 {
        game.step(); interrupted.step(); moved.step(); restored.step()
    }
    #expect(game.actors[0].floor == 1 && game.actors[0].position == high.at(290))
    #expect(game.population == 1 && game.actors[0].id == person.id && game.actors == restored.actors)
    #expect(interrupted.actors[0].floor == 0 && interrupted.actors[0].doorway == nil)
    #expect(moved.actors[0].floor == 0 && moved.actors[0].doorway == nil)
}

@Test func bridgePlacementGuideMatchesItsDeck() throws {
    var game = Simulation(paths: [trail], aspect: 1, seed: 18)
    let bridge = game.addBridge(from: trail.at(90), to: trail.at(225))
    let id = try #require(bridge)
    game.grab(id)
    let point = trail.at(247)
    game.drag(to: point)
    let preview = try #require(game.movedBridge(to: point))
    game.release()
    #expect(game.actors.first?.span == preview)
    #expect(game.movedBridge(to: point) == nil)
    #expect(game.ropeAnchor(near: point) == point)
}

@Test func ballCanMissAfterTheReceiverMoves() {
    var game = Simulation(paths: [trail], aspect: 1, seed: 55)
    game.add(.yellow, at: trail.at(110)); game.add(.green, at: trail.at(260));
    game.add(.ball, at: trail.at(110))
    game.actors[0].target = game.actors[2].id
    for _ in 0..<40 { game.step() }
    #expect(game.actors[2].passer == game.actors[0].id)
    game.grab(game.actors[1].id)
    game.drag(to: CGPoint(x: 345, y: 132))
    for _ in 0..<40 { game.step() }
    #expect(game.actors[2].carriedBy == nil && game.actors[2].passer == nil)
}

@MainActor @Test func replayIncludesTheFirstSoundOnlyWhenStartingOver() throws {
    let studio = Studio()
    studio.choose(.flan)
    studio.advance(now: 0)
    studio.tap(try #require(studio.game.actors.first?.id))
    studio.advance(now: 0.1)
    studio.capture()
    let first = try #require(studio.clip.first)
    #expect(first.sounds.contains { $0.kind == .grab })
    let start = studio.play()
    #expect(start == first.sounds)
    let pause = studio.play()
    #expect(pause.isEmpty)
}

@Test func ropeLandsOnTheHighlightedFootingAfterAFastDrag() throws {
    let shelf = try #require(Ridge([CGPoint(x: 20, y: 140), CGPoint(x: 380, y: 140)]))
    var game = Simulation(paths: [shelf, trail], aspect: 1, seed: 5)
    let p = CGPoint(x: 145, y: 87)
    let expected = try #require(game.ropeAnchor(near: p))
    let speed = CGPoint(x: 250, y: -120)
    let added = game.drop(.rope, at: p, velocity: speed)
    let id = try #require(added)
    for _ in 0..<80 { game.step() }
    #expect(game.actors.first?.position == expected)
    game.grab(id)
    let newPoint = CGPoint(x: 224, y: 98)
    game.drag(to: newPoint)
    let next = try #require(game.ropeAnchor(near: newPoint))
    game.release(velocity: speed)
    for _ in 0..<80 { game.step() }
    #expect(game.actors.first?.position == next)
    let original = game.actors.first
    game.grab(id)
    game.drag(to: CGPoint(x: 230, y: 350))
    let moved = game.release()
    #expect(!moved && game.actors.first == original)
}

@Test(arguments: [-1.0, 1.0]) func sideThrowAcrossWideMargins(_ direction: Double) throws {
    var game = Simulation(paths: [trail], aspect: 0.46, seed: 13)
    let added = game.add(.red, at: trail.at(195))
    let id = try #require(added)
    let field = Field.photo(
        in: CGSize(width: 874, height: 402), size: game.size, camera: Camera(), bin: .null)
    let point = field.point(CGPoint(x: direction < 0 ? 10 : 864, y: 120))
    game.grab(id)
    game.drag(to: point, viewport: field.screen)
    game.release(
        velocity: CGPoint(x: direction * 600, y: -18), viewport: field.screen, screenScale: field.scale)
    for _ in 0..<16 { game.step() }
    #expect(game.population == 0)
}

@Test func highBalloonsAreIndividuallyReachable() throws {
    let high = try #require(Ridge([CGPoint(x: 30, y: 80), CGPoint(x: 370, y: 80)]))
    var game = Simulation(paths: [high], aspect: 1, seed: 1)
    game.add(.green, at: high.at(200))
    for _ in 0..<3 { game.drop(.balloon, at: game.actors[0].center) }
    game.step()
    for _ in 0..<3 {
        let b = try #require(game.actors.first { $0.kind == .balloon })
        #expect(CGRect(origin: .zero, size: game.size).contains(b.center))
        #expect(game.hit(at: b.center, radius: 22) == b.id)
        game.tap(b.id)
    }
    #expect(game.actors.count == 1)
}

@Test func marginReleaseAndSlowDragsDoNotDismissAnyone() throws {
    var g = Simulation(paths: [trail], aspect: 0.46, seed: 9)
    let spawned = g.add(.green, at: trail.at(180))
    let id = try #require(spawned)
    let screen = CGRect(x: -730, y: 0, width: 1860, height: 870)
    for paused in [false, true] {
        g.grab(id)
        g.drag(to: CGPoint(x: -700, y: 115), paused: paused, viewport: screen)
        if !paused { g.step() }
        #expect(g.actors[0].position.x < -600)
        g.release(velocity: CGPoint(x: -275, y: 0), viewport: screen, screenScale: 0.4)
        #expect(!g.isThrowing && g.actors[0].position.x >= 0)
        for _ in 0..<90 { g.step() }
        #expect(g.population == 1 && g.isRestorable)
    }
}

@Test func failedResetLeavesTheActivePhotoAndItsLayoutReadable() throws {
    let fm = FileManager.default
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let store = WorldStore(directory: dir)
    let picture = Artwork.background(.flan)
    let world = World(image: picture, original: nil, game: Simulation(sample: .flan), key: "test")
    try store.write(world)
    try store.archive(world)
    let files = try fm.contentsOfDirectory(
        at: dir.appendingPathComponent("Layouts"), includingPropertiesForKeys: nil)
    let layout = try #require(files.first)
    defer {
        try? fm.setAttributes([.immutable: false], ofItemAtPath: layout.path)
        try? fm.removeItem(at: dir)
    }
    try fm.setAttributes([.immutable: true], ofItemAtPath: layout.path)
    #expect(throws: (any Error).self) { try store.clear() }
    #expect(try store.read().state.id == world.state.id)
    #expect(try store.layout(for: "test", image: picture)?.paths == world.state.game.paths)
}

@Test func restoredPossessionsMustBelongToOneRealWalker() {
    var game = Simulation(paths: [trail], aspect: 1, seed: 1)
    game.add(.red, at: trail.at(140))
    game.add(.rice, at: trail.at(140))
    game.add(.ball, at: trail.at(170))
    game.actors[1].launch(.zero)
    game.actors[2].launch(.zero)
    game.actors[1].carriedBy = game.actors[2].id
    #expect(!game.isRestorable)
    game.actors[1].carriedBy = game.actors[0].id
    game.actors[2].carriedBy = game.actors[0].id
    #expect(!game.isRestorable)
    game.actors[1].carriedBy = nil
    game.actors[2].carriedBy = nil
    game.actors[0].carriedBy = game.actors[1].id
    #expect(!game.isRestorable)
}

@Test func poppingABalloonRepositionsTheOthersBeforeTheNextTick() throws {
    var g = Simulation(paths: [trail], aspect: 1, seed: 1)
    g.add(.green, at: trail.at(38))
    for _ in 0..<3 { g.drop(.balloon, at: g.actors[0].center) }
    for _ in 0..<15 { g.step() }
    let selected = try #require(g.actors.last)
    g.tap(selected.id)
    let pair = Array(g.actors.suffix(2))
    #expect(pair.allSatisfy { $0.tether == g.actors[0].id })
    let offset = pair.map { $0.position.x - g.actors[0].position.x }.reduce(0, +)
    #expect(abs(offset) < 1)
}

@Test func zoomKeepsTheDetailBetweenTheFingers() {
    let area = CGSize(width: 390, height: 844)
    let size = CGSize(width: 400, height: 640)
    let anchor = CGPoint(x: 273, y: 536)
    let motion = CGSize(width: 19, height: -15)
    for c in [Camera(), Camera(fill: true), Camera(zoom: 2.2, offset: CGSize(width: 74, height: 66))] {
        let before = Camera.map(anchor, in: c.rect(size, in: area), to: size)
        let next = c.pinched(size, in: area, about: anchor, scale: 2.2, delta: motion)
        let after = Camera.map(
            anchor.offset(motion.width, motion.height), in: next.rect(size, in: area), to: size)
        #expect(before.distance(to: after) < 0.001)
        let reset = next.pinched(size, in: area, about: anchor, scale: 0.03, delta: .zero)
        #expect(reset.rect(size, in: area) == Camera().rect(size, in: area))
    }
}

@Test func reversingASwipeDoesNotSelectTheOtherPhoto() {
    var page = Swipe()
    page.update(from: .zero, to: CGPoint(x: -140, y: 0))
    page.update(from: .zero, to: CGPoint(x: 132, y: 0))
    #expect(page.offset(width: 390, available: [1, -1]) == 0)
    #expect(page.destination(width: 390, speed: 650, available: [1, -1]) == nil)
}

@MainActor @Test func pausedActionsSoundOnceWithoutAdvancingTime() throws {
    let studio = Studio()
    studio.choose(.flan)
    studio.paused = true
    studio.advance(now: 0)
    let person = try #require(studio.game.actors.first { $0.kind.person })
    studio.tap(person.id)
    let immediate = studio.advance(now: 0.05)
    #expect(studio.game.tick == 0)
    #expect(immediate.map(\.kind) == [.grab])
    let quiet = studio.advance(now: 0.1)
    #expect(quiet.isEmpty)
    studio.paused = false
    let resumed = studio.advance(now: 0.18)
    #expect(resumed.allSatisfy { $0.kind != .grab })
    studio.capture()
    let replaySounds = studio.clip.flatMap(\.sounds)
    let grabs = replaySounds.filter { $0.kind == .grab }
    #expect(grabs.count == 1)
}

@MainActor @Test func bottomEdgeOnlyDoesNotCreateAnInvisibleRope() {
    let studio = Studio()
    studio.importPhoto(Artwork.background(.cat), original: nil, paths: [])
    let middle = CGPoint(x: 200, y: 115)
    #expect(studio.game.shadow(below: middle) != nil)
    #expect(Kind.ball.showsLandingShadow && Kind.red.showsLandingShadow)
    for kind in [Kind.rope, .bridge, .balloon] { #expect(!kind.showsLandingShadow) }
    #expect(studio.game.ropeAnchor(near: middle) == nil)
    studio.place(.rope, at: middle)
    #expect(studio.ropeHint != nil)
    studio.place(.rope)
    #expect(!studio.game.actors.contains { $0.kind == .rope })
}

@MainActor @Test func browsingManyTimesKeepsOnlyTheTeamInCommon() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = WorldStore(directory: folder)
    let studio = Studio(store: store)
    let photos = [Backdrop.flan, .dogs, .cat]
    let images = photos.map(Artwork.background)
    let gear: [Kind] = [.rice, .tent, .ball]
    for i in images.indices {
        studio.importPhoto(images[i], original: nil, paths: photos[i].paths, asset: photos[i].rawValue)
        studio.place(gear[i])
    }
    let team = studio.game.actors.filter(\.kind.person)
    for step in 0..<60 {
        let i = [1, 0, 1, 2][step % 4]
        studio.importPhoto(images[i], original: nil, paths: [], asset: photos[i].rawValue)
        try #require(studio.game.isRestorable && studio.feedback == nil)
        let people = studio.game.actors.filter(\.kind.person)
        #expect(people.map(\.id) == team.map(\.id))
        #expect(people.map(\.personality) == team.map(\.personality))
        #expect(studio.game.actors.filter { !$0.kind.person }.map(\.kind) == [gear[i]])
        #expect(studio.game.paths == photos[i].paths)
    }
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
    #expect(!files.contains { $0.hasSuffix(".png") })
}

@Test func unhookedRopeCannotSettleOnTheBottomEdge() throws {
    let bottom = Terrain.lowerEdge(aspect: 1)
    var game = Simulation(paths: [trail, bottom], aspect: 1, seed: 18)
    let placed = game.add(.rope, at: trail.at(180))
    let id = try #require(placed)
    game.edit([bottom])
    for _ in 0..<100 { game.step() }
    #expect(!game.actors.contains { $0.id == id })
    #expect(game.isRestorable)
}

@Test func directRopeHandOffSoundsExactlyOnce() throws {
    let overhead = try #require(Ridge([CGPoint(x: 40, y: 114), CGPoint(x: 330, y: 114)]))
    var game = Simulation(paths: [trail, overhead], aspect: 1, seed: 18)
    game.add(.red, at: trail.at(120))
    let placed = game.drop(.rope, at: game.actors[0].center)
    let id = try #require(placed)
    #expect(game.actors[0].support == id)
    game.step()
    #expect(game.sounds.filter { $0.kind == .rope }.count == 1)
    game.step()
    #expect(!game.sounds.contains { $0.kind == .rope })
}
