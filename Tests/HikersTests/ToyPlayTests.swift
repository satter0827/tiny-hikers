import Foundation
@testable import HikersCore
import HikersRendering
@testable import HikersUI
import Testing

private func platform(_ x: Double, _ end: Double, _ y: Double) -> Ridge {
    Ridge([CGPoint(x: x, y: y), CGPoint(x: end, y: y)])!
}

private let screen = CGRect(x: 0, y: 0, width: 400, height: 400)

@Test(arguments: [Kind.red, .rice, .ball])
func springVariesWithinSeededLimits(_ kind: Kind) throws {
    var speeds = Set<Double>()
    for seed in 1...48 {
        var game = Simulation(paths: [platform(25, 375, 310)], aspect: 1, seed: UInt64(seed))
        game.add(.spring, at: game.paths[0].at(200))
        game.add(kind, at: game.paths[0].at(200))
        var actor = game.actors[1]
        var replay = try JSONDecoder().decode(Simulation.self, from: JSONEncoder().encode(game))
        var copy = actor
        game.bounce(&actor, 0)
        replay.bounce(&copy, 0)
        #expect(actor.velocity == copy.velocity)
        #expect(abs(actor.velocity.x) <= Play.springDrift)
        speeds.insert(-actor.velocity.y)
    }
    #expect(speeds.count > 40)
    #expect(speeds.contains { $0 > 460 * sqrt(1 + Play.springVariation) })
    #expect(speeds.allSatisfy { (440...525).contains($0) })
}

@Test(arguments: [-120.0, 0, 120])
func passesReachHandsOnDescent(_ rise: Double) throws {
    let y = min(310, 310 + rise)
    let start = platform(30, 130, y), end = platform(220, 300, y - rise)
    for seed in 1...32 {
        var game = Simulation(paths: [start, end], aspect: 1, seed: UInt64(seed))
        game.add(.yellow, at: start.at(100))
        game.add(.red, at: end.at(260))
        game.add(.ball, at: start.at(100))
        game.actors[0].target = game.actors[2].id
        let receiver = game.actors[1].id
        var flying = false
        for _ in 0..<125 {
            game.step()
            let ball = try #require(game.actors.first { $0.kind == .ball })
            if ball.passer != nil { flying = true }
            if ball.carriedBy == receiver { break }
        }
        #expect(flying && game.actors.last?.carriedBy == receiver)
        #expect(game.actors[1].contactDelay == 0)
    }
}

@Test func passTargetsAnotherHeightAndChecksIntermediateSurfaces() {
    let start = platform(20, 170, 190), end = platform(220, 340, 330)
    for blocked in [false, true] {
        var game = Simulation(
            paths: [start, end] + (blocked ? [platform(185, 340, 220)] : []), aspect: 1, seed: 7)
        game.add(.yellow, at: start.at(110))
        game.add(.green, at: start.at(40))
        game.add(.red, at: end.at(280))
        game.add(.ball, at: start.at(110))
        game.actors[0].target = game.actors[3].id
        game.actors[1].wait = 3
        game.actors[2].wait = 3
        for _ in 0..<40 { game.step(); if game.actors.last?.receiver != nil { break } }
        #expect(game.actors.last?.receiver == game.actors[blocked ? 1 : 2].id)
    }
}

@Test func balloonsBurstAtTopAndLeaveTheHikerFree() throws {
    let floor = platform(20, 380, 310)
    var game = Simulation(paths: [floor], aspect: 1, seed: 13)
    game.add(.red, at: floor.at(30))
    let id = game.actors[0].id
    for _ in 0..<3 { _ = game.give(.balloon, to: id) }
    for _ in 0..<150 { game.step(); if game.actors.last?.popAt != nil { break } }
    #expect(game.actors[0].position.y < 140)
    #expect(Set(game.actors.dropFirst().map(\.position.x)).count == 3)
    let due = game.actors.dropFirst().compactMap(\.popAt)
    #expect(due.count == 3 && due.last! - due.first! == 2 * Play.popInterval)
    var copy = try JSONDecoder().decode(Simulation.self, from: JSONEncoder().encode(game))
    game.tap(game.actors[2].id)
    for _ in 0..<(4 * Play.popInterval) { game.step(); copy.step() }
    #expect(game.actors.count == 1 && copy.actors.count == 1)
    #expect(game.actors[0].velocity.y > 0 && copy.actors[0].velocity.y > 0)
    #expect(game.isRestorable && copy.isRestorable)
}

@Test func freeAndTappedBalloonsLeaveOnePopInReplay() throws {
    for manual in [true, false] {
        var game = Simulation(paths: [platform(20, 380, 310)], aspect: 1, seed: 13)
        game.drop(.balloon, at: CGPoint(x: 200, y: 85))
        var tape = Recording()
        if manual { game.tap(game.actors[0].id) }
        for _ in 0..<80 { game.step(); tape.record(game) }
        let clip = tape.capture(game)
        #expect(clip.filter { $0.sounds.contains { $0.kind == .pop } }.count == 1)
        let frame = try #require(clip.first { $0.sounds.contains { $0.kind == .pop } })
        #expect(frame.actors.isEmpty && frame.bursts.count == 1)
        #expect(SceneRenderer(Artwork.background(.cat)).bitmap(frame: frame, width: 240, height: 240) != nil)
        #expect(game.bursts.isEmpty)
    }
}

@Test func visibleGapIsPreviewedOnceAndCancellationRestoresTheDeck() throws {
    var game = Simulation(sample: .dogs, seed: 1)
    let view = CGRect(origin: .zero, size: game.size)
    let bridge = game.actors[0]
    let options = game.bridges(in: view)
    #expect(options.count == 1)
    let lower = try #require(options.first)
    #expect(lower.left == 2 && lower.right == 3)
    #expect(game.bridges(in: view.insetBy(dx: 190, dy: 0)).isEmpty)
    game.grab(bridge.id)
    game.drag(to: lower.center)
    game.cancelTouch()
    #expect(game.actors[0].span == bridge.span)
    game.grab(bridge.id)
    game.drag(to: CGPoint(x: 100, y: 120))
    let invalid = game.release()
    #expect(!invalid && game.actors[0].span == bridge.span)
    game.grab(bridge.id)
    game.drag(to: lower.center)
    let moved = game.release()
    #expect(moved && game.actors[0].span == lower.span)
    #expect(game.isRestorable)
}

@Test func predictedLandingMatchesTheFirstSurfaceAndClearsAtContact() throws {
    let high = platform(40, 140, 200), low = platform(145, 360, 310)
    var game = Simulation(paths: [high, low], aspect: 1, seed: 7)
    let start = CGPoint(x: 100, y: 100)
    #expect(game.guide(for: .tent, at: start)?.point == high.at(100))
    #expect(game.guide(for: .rice, at: CGPoint(x: 10, y: 120)) == nil)
    game.drop(.tent, at: start, velocity: CGPoint(x: 180, y: 0))
    let aim = try #require(game.landingGuide)
    #expect(aim.path == low)
    for _ in 0..<25 { game.step() }
    #expect(game.landingGuide == nil)
    for _ in 0..<30 { game.step() }
    #expect(game.actors[0].position == aim.point)
    game.add(.seesaw, at: low.at(210))
    let seat = game.actors[1].seat(20)
    game.drop(.ball, at: seat.offset(0, -10))
    #expect(game.landingGuide?.point == seat)
    for _ in 0..<10 { game.step() }
    #expect(game.landingGuide == nil && game.actors[2].support != nil)
}

@Test(arguments: Kind.allCases)
func sideThrowCanBeUndone(_ kind: Kind) throws {
    for direction in [-1.0, 1.0] {
        var game = Simulation(paths: [platform(20, 380, 290)], aspect: 1, seed: 17)
        game.add(kind, at: game.paths[0].at(200))
        let actor = try #require(game.actors.first)
        game.grab(actor.id)
        game.drag(to: CGPoint(x: 200 + direction * 180, y: 100), viewport: screen)
        game.release(velocity: CGPoint(x: direction * 330, y: 0), viewport: screen)
        for _ in 0..<20 { if game.departed != nil { break }; game.step() }
        let removed = try #require(game.departed)
        #expect(removed == actor && game.actors.isEmpty)
        let restored = game.restore(removed)
        #expect(restored && game.isRestorable)
    }
}

@Test func aSlowReleaseOrContactDoesNotDiscardAToy() throws {
    let path = platform(20, 380, 180)
    var game = Simulation(paths: [path], aspect: 1, seed: 17)
    game.add(.tent, at: path.at(200))
    game.grab(1)
    let wide = screen.insetBy(dx: -150, dy: 0)
    game.drag(to: CGPoint(x: 480, y: 150), viewport: wide)
    game.release(velocity: CGPoint(x: 30, y: 0), viewport: wide)
    #expect(game.actors[0].position == path.at(200))
    game.grab(1)
    game.drag(to: CGPoint(x: 200, y: 176), viewport: screen)
    game.release(velocity: CGPoint(x: 330, y: 0), viewport: screen)
    for _ in 0..<20 { game.step() }
    #expect(game.actors[0].floor == 0 && !game.isThrowing && game.departed == nil)
}

@Test func gearLostBelowThePhotoNeverComesBackWithAHiker() {
    for seed in 1...32 {
        var game = Simulation(paths: [platform(20, 210, 210)], aspect: 1, seed: UInt64(seed))
        game.drop(.tent, at: CGPoint(x: 320, y: 380))
        game.drop(.red, at: CGPoint(x: 320, y: 380))
        for _ in 0..<260 { game.step() }
        #expect(game.actors.count == 1 && game.population == 1 && game.departed == nil)
    }
}

@Test func firstContactEndsTheLandingGuideEvenWhenTheBallBounces() throws {
    let ridge = platform(15, 385, 180)
    var game = Simulation(paths: [ridge], aspect: 1, seed: 42)
    game.add(.spring, at: ridge.at(160))
    game.drop(.ball, at: CGPoint(x: 160, y: 150))
    let guide = try #require(game.landingGuide)
    #expect(guide.point == ridge.at(160))
    for _ in 0..<20 { game.step(); if game.actors[1].velocity.y < 0 { break } }
    #expect(game.actors[1].velocity.y < 0 && game.landingGuide == nil)
    game.drop(.rice, at: CGPoint(x: 390, y: 100))
    #expect(game.landingGuide == nil)
}

@Test func loadedDeckAndTiltedBoardShowTheirActualContours() throws {
    var game = Simulation(paths: [platform(20, 125, 180), platform(280, 375, 180)], aspect: 1, seed: 3)
    let span = try #require(game.bridge(near: nil, in: screen))
    game.addBridge(span)
    game.add(.tent, at: span.at(200))
    for _ in 0..<15 { game.step() }
    let loaded = try #require(game.actors.first?.span)
    #expect(loaded.at(200).y > span.at(200).y)
    let point = CGPoint(x: 200, y: 100)
    #expect(game.guide(for: .red, at: point)?.path == loaded)
    game.add(.seesaw, at: loaded.at(200))
    game.actors[2].angle = 0.2
    let guide = try #require(game.guide(for: .ball, at: point.offset(20, 0)))
    #expect(guide.point == game.actors[2].seat(20))
    #expect(guide.path.at(guide.point.x).distance(to: guide.point) < 0.01)
}

@Test func aHeldBalloonCannotPopAndTheTimerSurvivesALoad() throws {
    var game = Simulation(paths: [platform(25, 375, 310)], aspect: 1, seed: 6)
    game.drop(.balloon, at: CGPoint(x: 140, y: Play.balloonTop))
    game.step()
    let balloon = try #require(game.actors.first)
    #expect(balloon.popAt != nil)
    var copy = try JSONDecoder().decode(Simulation.self, from: JSONEncoder().encode(game))
    game.grab(balloon.id)
    game.drag(to: CGPoint(x: 140, y: 90))
    for _ in 0...Play.popInterval { game.step(); copy.step() }
    #expect(game.actors.count == 1 && game.bursts.isEmpty)
    #expect(copy.actors.isEmpty && copy.bursts.count == 1)
    game.release()
    game.actors[0].popAt = Int.min
    #expect(!game.isRestorable)
}

@MainActor @Test func aSideFlickUsesTheSameUndoAsTheBin() throws {
    let studio = Studio()
    studio.choose(.dogs)
    let field = Field.photo(
        in: CGSize(width: 400, height: 866), size: studio.game.size, camera: Camera(), bin: .null)
    let bridge = try #require(studio.game.actors.first { $0.kind == .bridge })
    studio.grab(bridge.id)
    studio.drag(to: CGPoint(x: 395, y: 100), viewport: field.screen)
    studio.finishDrag(
        bridge.id, overDock: false, velocity: CGPoint(x: 300, y: 0), viewport: field.screen,
        screenScale: field.scale)
    #expect(studio.deleted?.id == bridge.id)
    studio.undo()
    #expect(studio.game.actors.last?.span == bridge.span)
    #expect(studio.game.isRestorable)
}
