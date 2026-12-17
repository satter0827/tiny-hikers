import Foundation
@testable import HikersCore
import HikersRendering
@testable import HikersUI
import Testing

private func platform(_ x: Double, _ end: Double, _ y: Double) -> Ridge {
    Ridge([CGPoint(x: x, y: y), CGPoint(x: end, y: y)])!
}

private let screen = CGRect(x: 0, y: 0, width: 400, height: 400)

@MainActor @Test func undoDoesNotDoubleABridgeAfterItsGapWasReused() throws {
    let studio = Studio()
    studio.choose(.dogs)
    let old = try #require(studio.game.actors.first { $0.kind == .bridge })
    studio.putAway(old.id)
    studio.place(.bridge, at: old.position)
    let replacement = try #require(studio.game.actors.first { $0.kind == .bridge })
    #expect(old.id != replacement.id)
    #expect(!studio.game.canRestore(old))
    studio.undo()
    #expect(studio.game.actors.filter { $0.kind == .bridge }.map(\.id) == [replacement.id])
    #expect(studio.game.isRestorable)
}

@Test func bridgePreviewKeepsTheWholeDeckInView() {
    let left = platform(20, 100, 190), right = platform(300, 380, 190)
    let game = Simulation(paths: [left, right], aspect: 1, seed: 8)
    let crop = CGRect(x: 0, y: 0, width: 400, height: 200)
    #expect(game.bridges(in: crop).isEmpty)
    #expect(game.bridges(in: screen).count == 1)
}

@Test func balloonAtTheCeilingFinishesPoppingWhenAHikerComesNear() {
    let high = platform(20, 360, 100)
    var game = Simulation(paths: [high], aspect: 1, seed: 8)
    game.add(.red, at: high.at(120))
    game.actors[0].wait = 1
    game.actors[0].cooldown = 2 * Simulation.dt
    game.drop(.balloon, at: CGPoint(x: 120, y: Play.balloonTop), handOff: false)
    game.step()
    #expect(game.actors.last?.popAt != nil)
    for _ in 0..<Play.popInterval { game.step() }
    #expect(game.actors.count == 1)
    #expect(game.bursts.count == 1)
}

@Test func balloonReturnedFromTheMarginRestartsItsCountdown() throws {
    var game = Simulation(paths: [platform(20, 360, 260)], aspect: 1, seed: 8)
    game.drop(.balloon, at: CGPoint(x: 120, y: Play.balloonTop))
    game.step()
    let balloon = try #require(game.actors.first)
    let wide = screen.insetBy(dx: -130, dy: 0)
    game.grab(balloon.id)
    game.drag(to: CGPoint(x: -50, y: 150), viewport: wide)
    for _ in 0...Play.popInterval { game.step() }
    game.release(viewport: wide)
    #expect(game.isRestorable)
    game.step()
    #expect(game.actors.count == 1)
    for _ in 0...Play.popInterval { game.step() }
    #expect(game.actors.isEmpty)
}

@Test func returningOneOfThreeBalloonsKeepsThePopsSeparate() throws {
    let high = platform(20, 360, 134)
    var game = Simulation(paths: [high], aspect: 1, seed: 8)
    game.add(.yellow, at: high.at(200))
    for _ in 0..<3 { _ = game.give(.balloon, to: game.actors[0].id) }
    let first = game.actors[1]
    let wide = screen.insetBy(dx: -130, dy: 0)
    game.grab(first.id)
    game.drag(to: CGPoint(x: -50, y: 150), viewport: wide)
    for _ in 0..<Play.popInterval { game.step() }
    game.release(viewport: wide)
    let times = game.actors.compactMap(\.popAt).sorted()
    try #require(times.count == 3)
    #expect(times[1] - times[0] == Play.popInterval && times[2] - times[1] == Play.popInterval)
    #expect(game.isRestorable)
    var pops = 0
    for _ in 0..<(3 * Play.popInterval) {
        game.step()
        pops += game.sounds.filter { $0.kind == .pop }.count
    }
    #expect(pops == 3 && game.actors.count == 1)
}

@Test func guideAnticipatesCatchingALedgeWithoutConsumingRandomness() throws {
    let upper = platform(30, 160, 175), lower = platform(100, 360, 320)
    var game = Simulation(paths: [upper, lower], aspect: 1, seed: 7)
    let release = CGPoint(x: 168, y: 120)
    let preview = try #require(game.guide(for: .red, at: release))
    #expect(game.shadow(below: release) == lower.at(168))
    game.drop(.red, at: release)
    var control = game
    let aim = try #require(game.landingGuide)
    #expect(preview.point == aim.point)
    #expect(aim.point == upper.at(160))
    for _ in 0..<30 {
        _ = game.landingGuide
        game.step()
        control.step()
        if game.actors[0].peril != nil { break }
    }
    #expect(game.actors == control.actors)
    #expect(game.actors[0].peril != nil && game.actors[0].position == aim.point)
    #expect(game.landingGuide == nil)
    game.drop(.tent, at: release)
    #expect(game.landingGuide?.point == lower.at(168))
}

@Test(arguments: [-1.0, 1.0]) func sideExitAndLandingRespectWhichComesFirst(_ direction: Double) {
    let ridge = platform(20, 380, 200)
    let crop = screen.insetBy(dx: 100, dy: 0)
    for landsFirst in [false, true] {
        var game = Simulation(paths: [ridge], aspect: 1, seed: 13)
        game.add(.tent, at: ridge.at(200))
        game.grab(1)
        game.drag(to: CGPoint(x: 200 + direction * 98, y: landsFirst ? 199.95 : 199), viewport: crop)
        game.release(velocity: CGPoint(x: direction * 360, y: 60), viewport: crop)
        #expect((game.landingGuide != nil) == landsFirst)
        game.step()
        #expect((game.departed == nil) == landsFirst)
        #expect(game.actors.count == (landsFirst ? 1 : 0))
    }
}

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

@Test(arguments: [false, true]) func lobClearsTheThrowersOwnLedgeWhenThereIsRoom(_ blocked: Bool) throws {
    let upper = platform(30, blocked ? 335 : 258, 190), lower = platform(280, 380, 350)
    var game = Simulation(paths: [upper, lower], aspect: 1, seed: 7)
    game.add(.yellow, at: upper.at(90))
    game.add(.red, at: lower.at(305))
    game.add(.ball, at: upper.at(90))
    game.actors[0].target = game.actors[2].id
    game.actors[1].wait = 3
    let receiver = game.actors[1].id
    var caught = false
    for _ in 0..<130 {
        game.step()
        let ball = try #require(game.actors.first { $0.kind == .ball })
        if ball.carriedBy == receiver { caught = true; break }
        if ball.passer != nil { #expect(ball.position.y >= Kind.ball.height) }
        if ball.floor != nil { break }
    }
    #expect(caught == !blocked)
}

@Test func returningABalloonDoesNotTetherItToAMissingWalker() throws {
    var game = Simulation(paths: [platform(25, 130, 165)], aspect: 1, seed: 23)
    game.drop(.green, at: CGPoint(x: 300, y: 365))
    game.drop(.balloon, at: game.actors[0].center)
    let balloon = try #require(game.actors.last)
    #expect(balloon.tether != nil)
    let wide = screen.insetBy(dx: -150, dy: 0)
    game.grab(balloon.id)
    game.drag(to: CGPoint(x: 460, y: 100), viewport: wide)
    for _ in 0..<36 { game.step() }
    #expect(!game.actors[0].visible)
    game.release(viewport: wide)
    #expect(game.actors.last?.tether == nil)
    #expect(game.isRestorable)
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

@Test(arguments: Kind.allCases, [screen, screen.insetBy(dx: 100, dy: 0), screen.insetBy(dx: -300, dy: 0)])
func sideThrowCanBeUndone(_ kind: Kind, view: CGRect) throws {
    for direction in [-1.0, 1.0] {
        var game = Simulation(paths: [platform(20, 380, 290)], aspect: 1, seed: 17)
        game.add(kind, at: game.paths[0].at(200))
        let actor = try #require(game.actors.first)
        game.grab(actor.id)
        let x = view.midX + direction * (view.width / 2 - 20)
        game.drag(to: CGPoint(x: x, y: 100), viewport: view)
        game.release(velocity: CGPoint(x: direction * 330, y: 0), viewport: view)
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

@Test func earlierSavesFinishTheReturnWithoutBringingGearBack() throws {
    let path = platform(20, 360, 230)
    var game = Simulation(paths: [path], aspect: 1, seed: 14)
    game.drop(.red, at: CGPoint(x: 200, y: 385))
    game.actors[0].peril = .returning(
        Homecoming(
            style: .souvenir, groupSlot: nil, start: game.actors[0].position,
            end: Ground(index: 0, point: path.at(200)), host: nil, gift: .tent, elapsed: 100, duration: 101))
    var resumed = try JSONDecoder().decode(Simulation.self, from: JSONEncoder().encode(game))
    #expect(resumed.isRestorable)
    resumed.step()
    #expect(resumed.actors.count == 1 && resumed.actors[0].settled)
}

@Test func rescueKeepsAStableDestinationWhenTheHelperWalksOntoABridge() throws {
    let left = platform(25, 120, 200), right = platform(230, 380, 200)
    var game = Simulation(paths: [left, right], aspect: 1, seed: 28)
    let span = try #require(game.bridge(near: nil, in: screen))
    game.addBridge(span)
    game.add(.yellow, at: span.at(135))
    game.actors[1].wait = 1
    #expect(game.actors[1].floor == game.paths.count)
    let start = CGPoint(x: 160, y: 335)
    game.drop(.red, at: start)
    let destination = Ground(index: 0, point: left.at(120))
    game.actors[2].peril = .returning(
        Homecoming(
            style: .rescue, groupSlot: nil, start: start, end: destination,
            host: game.actors[1].id, gift: nil, elapsed: 5, duration: 124))
    game.step()
    try #require(game.isRestorable)
    game.edit([left, right])
    var copy = try JSONDecoder().decode(Simulation.self, from: JSONEncoder().encode(game))
    for _ in 0..<50 { copy.step() }
    let rescued = try #require(copy.actors.first { $0.kind == .red })
    #expect(rescued.floor == destination.index && rescued.peril == nil)
    #expect(copy.isRestorable)
}

@Test func aPassCanMissWhenTheReceiverIsPickedUp() throws {
    let start = platform(30, 130, 300), end = platform(220, 320, 185)
    var game = Simulation(paths: [start, end], aspect: 1, seed: 25)
    game.add(.yellow, at: start.at(70))
    game.add(.red, at: end.at(275))
    game.add(.ball, at: start.at(70))
    game.actors[0].target = game.actors[2].id
    for _ in 0..<60 { game.step(); if game.actors.last?.receiver != nil { break } }
    let receiver = try #require(game.actors.last?.receiver)
    game.grab(receiver)
    game.drag(to: CGPoint(x: 360, y: 125))
    for _ in 0..<80 {
        game.step()
        #expect(game.actors.last?.carriedBy != receiver)
    }
    #expect(game.actors.last?.receiver == nil)
    game.release()
    #expect(game.isRestorable)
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
