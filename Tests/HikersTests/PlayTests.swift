import Foundation
@testable import HikersCore
import HikersRendering
@testable import HikersMedia
import Testing

private func path(_ y: Double) -> Ridge {
    Ridge([CGPoint(x: 20, y: y), CGPoint(x: 380, y: y)])!
}

private extension Simulation {
    mutating func run(_ frames: Int) {
        for _ in 0..<frames { step() }
    }
}

@Test func shakeAndRestAreIndependentOfEventFrequency() {
    for rate in [30, 60, 120] {
        var game = Simulation(paths: [path(300)], aspect: 1, seed: 3)
        game.add(.red, at: path(300).at(45))
        game.add(.green, at: path(300).at(200))
        game.add(.yellow, at: path(300).at(265))
        for i in game.actors.indices { game.actors[i].wait = 4 }
        game.grab(1)
        game.drag(to: CGPoint(x: 200, y: 240))
        game.run(6)
        #expect(game.actors[1].reaching && game.held == [1])
        game.run(12)
        #expect(game.held == [1, 2])
        game.drag(to: CGPoint(x: 265, y: 180))
        game.run(55)
        #expect(game.held == [1, 2, 3])
        var motion = TouchTrace()
        for t in 0..<30 {
            for sample in (t * rate / 60)..<((t + 1) * rate / 60) {
                let seconds = Double(sample) / Double(rate)
                let p = CGPoint(x: 265 + 60 * sin(seconds * 8 * Double.pi), y: 180)
                motion.sample(p, at: seconds)
                game.drag(to: p, feeling: motion.feeling)
            }
            game.step()
            if game.held.count == 2 { break }
        }
        #expect(game.held == [1, 2])
        #expect(!game.actors[2].reaching && game.actors[2].action == .air)
        game.run(45)
        #expect(abs(game.actors[0].angle) < 0.01)
        #expect(abs(game.actors[1].velocity.x) < 1)
        game.drag(to: CGPoint(x: 202, y: 138))
        game.step()
        game.release(velocity: CGPoint(x: -500, y: -300), feeling: 1)
        #expect(game.actors[0].velocity != game.actors[1].velocity)
        #expect(game.actors[0].personality.disposition > 0 && game.actors[1].personality.disposition == 0)
        #expect(game.isRestorable)
    }
}

@Test func gesturesIgnoreTransportNoiseAndStaleSpeed() {
    for rate in [30, 60, 120] {
        var straight = TouchTrace(), slow = TouchTrace(), fast = TouchTrace(), tremor = TouchTrace()
        for sample in 0...rate {
            let t = Double(sample) / Double(rate)
            straight.sample(CGPoint(x: 500 * t, y: 0), at: t)
            slow.sample(CGPoint(x: 35 * sin(t * 2 * Double.pi), y: 0), at: t)
            fast.sample(CGPoint(x: 40 * sin(t * 6 * Double.pi), y: 40 * cos(t * 6 * Double.pi)), at: t)
            tremor.sample(CGPoint(x: 2 * sin(t * 36 * Double.pi), y: 0), at: t)
        }
        #expect(straight.feeling == 0 && tremor.feeling == 0)
        #expect(slow.feeling < -0.5 && fast.feeling > 0.8)
        #expect(abs(straight.velocity(scale: 2).x - 250) < 0.01)
        straight.sample(CGPoint(x: 500, y: 0), at: 1.25)
        #expect(straight.velocity(scale: 1) == .zero)
    }
}

@Test func carryingAroundACornerIsNotShaking() {
    var trace = TouchTrace()
    for frame in 0...48 {
        let t = Double(frame) / 60
        trace.sample(CGPoint(x: max(0, t - 0.4) * 600, y: min(t, 0.4) * 600), at: t)
    }
    #expect(trace.feeling == 0)
}

@Test(arguments: [30, 60, 120])
func onlySustainedPlayChangesMood(rate: Int) {
    var arc = TouchTrace(), correction = TouchTrace(), straight = TouchTrace(), diagonal = TouchTrace()
    for frame in 0...rate {
        let t = Double(frame) / Double(rate)
        arc.sample(CGPoint(x: 200 * t, y: 100 * sin(t * Double.pi)), at: t)
        correction.sample(CGPoint(x: max(0, min(t, 0.12 - t)) * 900, y: 0), at: t)
        let x = 40 * sin(t * 6 * Double.pi)
        straight.sample(CGPoint(x: x, y: 0), at: t)
        diagonal.sample(CGPoint(x: x / sqrt(2), y: x / sqrt(2)), at: t)
    }
    #expect(arc.feeling == 0)
    #expect(correction.feeling == 0)
    #expect(straight.feeling > 0.4)
    #expect(abs(diagonal.feeling - straight.feeling) < 0.01)
}

@Test(arguments: [30, 60, 120])
func gentlePlayFeelsTheSameAfterLeavingTheTray(rate: Int) {
    for travel in [0.0, 350, 550] {
        var trace = TouchTrace()
        for sample in -rate / 2...rate {
            let t = Double(sample) / Double(rate)
            let point =
                t < 0 ? CGPoint(x: 0, y: -2 * t * travel) : CGPoint(x: 35 * sin(t * 2 * Double.pi), y: 0)
            trace.sample(point, at: t)
        }
        #expect(trace.feeling < -0.5)
    }
}

@Test func carryingFriendsToTheBottomDoesNotStoreAPhantomThrow() {
    let floor = path(300)
    var g = Simulation(paths: [floor], aspect: 1, seed: 3)
    for (kind, x) in [(Kind.red, 50.0), (.yellow, 185), (.green, 245)] {
        g.add(kind, at: floor.at(x))
        g.actors[g.actors.count - 1].wait = 8
    }
    g.grab(1)
    g.drag(to: CGPoint(x: 185, y: 240))
    g.run(22)
    g.drag(to: CGPoint(x: 245, y: 180))
    g.run(55)
    #expect(g.held == [1, 2, 3])
    for frame in 0...160 {
        g.drag(to: CGPoint(x: 245, y: 180 + Double(frame) * 1.4))
        g.step()
    }
    g.run(60)
    #expect(g.held == [1, 2, 3])
    for (top, bottom) in zip(g.actors, g.actors.dropFirst()) {
        #expect(abs(bottom.position.y - top.position.y - Hand.link) < 1)
    }
    g.release()
    #expect(g.actors.allSatisfy { abs($0.velocity.y) < 1 })
}

@Test func aSingleCallInvitesSomeoneWhoCanActuallyApproach() {
    let floor = path(300)
    var missed = 0
    for seed in 1...64 {
        var g = Simulation(paths: [floor], aspect: 1, seed: UInt64(seed))
        g.add(.red, at: floor.at(45))
        g.add(.yellow, at: floor.at(310))
        g.call(to: CGPoint(x: 310, y: 200))
        if !g.actors[0].responding { missed += 1 }
    }
    #expect(missed == 0)
}

@Test func palmCatchesOnlyOneAndYieldsToTheGround() {
    var game = Simulation(paths: [path(310)], aspect: 1, seed: 15)
    let p = CGPoint(x: 200, y: 205)
    game.touchSpace(at: p, moving: false)
    game.run(5)
    #expect(game.palm == nil && !game.pressing)
    game.drop(.red, at: p.offset(0, -100))
    game.drop(.green, at: p.offset(20, -100))
    game.run(38)
    #expect(game.actors[0].onFinger && !game.actors[1].onFinger)
    game.touchSpace(at: p.offset(65, -35), moving: true)
    game.step()
    #expect(game.actors[0].position == game.palm)
    var lifted = game
    lifted.release(velocity: CGPoint(x: 30, y: -780))
    #expect(lifted.actors[0].velocity.y == -610)
    #expect(lifted.isRestorable && lifted.palm == nil)
    var interrupted = game
    interrupted.cancelTouch()
    #expect(interrupted.isRestorable && interrupted.actors[0].action == .air)
    game.touchSpace(at: CGPoint(x: 258, y: 310), moving: true)
    game.step()
    #expect(game.actors[0].floor == 0 && game.obstacle != nil)
    game.release()
    #expect(game.obstacle == nil)
}

@Test func tapsInviteSomeAndLeaveBusyFriendsAlone() throws {
    let floor = path(270)
    var game = Simulation(paths: [floor], aspect: 1, seed: 61)
    for x in stride(from: 40, through: 320, by: 40) {
        game.add(.yellow, at: floor.at(Double(x)))
    }
    game.actors[0].action = .sleep; game.actors[0].wait = 3
    let point = floor.at(225)
    for expected in [1, 3, 6] {
        game.call(to: point)
        #expect(game.actors.filter(\.responding).count == expected)
        #expect(!game.actors[0].responding)
        #expect(game.continuingCall(near: point.offset(5, 8)))
        #expect(!game.continuingCall(near: point.offset(-120, 0)))
    }
    #expect(Set(game.actors.compactMap { $0.goal?.x }).count == 6)
    game.run(45)
    #expect(game.ripple == nil && game.actors[0].action == .sleep)
    game.call(to: point, all: true)
    #expect(game.actors.allSatisfy { $0.settled && !$0.responding })
}

@Test(arguments: [true, false])
func friendsCanGatherAcrossALandscapePhoto(towardRight: Bool) {
    let wide = Ridge([CGPoint(x: 20, y: 300), CGPoint(x: 780, y: 300)])!
    let target = wide.at(towardRight ? 690 : 110)
    for seed in 1...12 {
        var game = Simulation(paths: [wide], aspect: 2, seed: UInt64(seed))
        for (i, kind) in [Kind.green, .red, .yellow, .green, .red].enumerated() {
            let x = 52.0 + 43 * Double(i)
            game.add(kind, at: wide.at(towardRight ? x : game.size.width - x))
            game.actors[i].wait = 3
        }
        var gathered = false
        for frame in 0..<1200 {
            if [0, 9, 18].contains(frame) { game.call(to: target) }
            game.step()
            if game.actors.filter({ abs($0.position.x - target.x) < 105 }).count >= 3 {
                gathered = true
                break
            }
        }
        #expect(gathered, "seed \(seed)")
    }
}

@Test func aSavedWalkResumesWithoutTheTapSequence() throws {
    let floor = path(250)
    var game = Simulation(paths: [floor], aspect: 1, seed: 1)
    game.add(.red, at: floor.at(60))
    game.call(to: floor.at(280))
    let encoded = try JSONEncoder().encode(game)
    var state = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    #expect(state["signal"] == nil)
    state["signal"] = ["tick": 0, "point": [280, 250], "count": 1, "invited": [1]]
    let saved = try JSONSerialization.data(withJSONObject: state)
    let resumed = try JSONDecoder().decode(Simulation.self, from: saved)
    #expect(resumed.isRestorable && resumed.ripple == nil)
    #expect(resumed.actors == game.actors)
}

@Test func interruptingACallKeepsTheWalkButEndsTheTapSequence() {
    let floor = path(250)
    var game = Simulation(paths: [floor], aspect: 1, seed: 1)
    game.add(.red, at: floor.at(60))
    let p = floor.at(280)
    game.call(to: p)
    game.cancelTouch()
    #expect(!game.continuingCall(near: p))
    #expect(game.actors[0].responding && game.actors[0].goal == p)
    game.call(to: p)
    game.grab(1)
    #expect(game.ripple == nil)
    game.cancelTouch()
    game.call(to: p)
    game.touchSpace(at: p, moving: false)
    game.run(Hand.holdTicks)
    #expect(game.pressing && game.ripple == nil)
}

@Test func invitedWalkersLookBeforeDropping() {
    let cat = Backdrop.cat.paths
    var game = Simulation(paths: cat, aspect: 852.0 / 1846, seed: 11)
    game.add(.red, at: cat[0].at(147))
    game.call(to: cat[1].at(183))
    game.run(110)
    #expect(game.actors[0].floor == 1)
    var blocked = Simulation(paths: [path(130), path(220), path(320)], aspect: 1, seed: 9)
    blocked.add(.green, at: path(130).at(35))
    blocked.call(to: path(320).at(106))
    blocked.run(45)
    #expect(blocked.actors[0].peeking && blocked.actors[0].floor == 0)
}

@Test func choicesVaryWithoutLosingTheirBias() {
    func responder(_ seed: UInt64) -> Kind {
        var g = Simulation(paths: [path(255)], aspect: 1, seed: seed)
        g.add(.green, at: path(255).at(160))
        g.add(.red, at: path(255).at(240))
        g.add(.rice, at: path(255).at(200))
        let interested = g.actors.filter { $0.target == 3 }
        #expect(interested.count == 1)
        return interested[0].kind
    }
    let first = (1...128).map { responder(UInt64($0)) }
    #expect(first == (1...128).map { responder(UInt64($0)) })
    #expect((80..<128).contains(first.filter { $0 == .green }.count))
}

@Test(arguments: [false, true])
func onlyWalkersWithARouteNoticeTheTent(dropped: Bool) {
    let lanes = [path(130), path(260)]
    var missed = 0
    for seed in 1...64 {
        var game = Simulation(paths: lanes, aspect: 1, seed: UInt64(seed))
        game.add(.green, at: lanes[0].at(185))
        game.add(.red, at: lanes[1].at(80))
        for i in game.actors.indices { game.actors[i].wait = 5 }
        let site = lanes[1].at(185)
        if dropped {
            game.drop(.tent, at: site.offset(0, -40))
            game.run(30)
        } else {
            game.add(.tent, at: site)
        }
        if game.actors[0].target != nil || game.actors[1].target != 3 { missed += 1 }
    }
    #expect(missed == 0)
}

@Test func quirksAndDyeSurviveSavingMovingUndoAndInterruptedPlay() throws {
    var g = Simulation(paths: [path(320)], aspect: 852.0 / 1846, seed: 39)
    let point = CGPoint(x: 120, y: 175)
    g.drop(.red, at: point, feeling: -1)
    let initial = g.actors[0].personality
    #expect(initial.disposition < 0)
    for _ in 0..<8 {
        g.grab(1); g.drag(to: point, feeling: 1); g.release(feeling: 1)
    }
    let trained = g.actors[0].personality
    #expect(trained.disposition > 0 && trained.mood == 1)
    g.grab(1); g.drag(to: point, feeling: -1)
    #expect(g.actors[0].personality.warmth < trained.warmth)
    g.cancelTouch()
    #expect(g.actors[0].personality == trained)
    let removed = g.remove(1)
    let saved = try #require(removed)
    let next = g.preview(.red, feeling: -0.7, reserving: saved)
    g.drop(.red, at: point, feeling: -0.7, reserving: saved)
    #expect(g.actors[0].personality == next.personality && next.personality.slot != saved.personality.slot)
    let restored = g.restore(saved)
    #expect(restored && g.actors.last?.personality == trained && g.actors[0].personality == next.personality)
    for i in 2..<Simulation.peopleLimit {
        g.add(.red, at: path(320).at(30 * Double(i)))
    }
    #expect(Set(g.actors.map { $0.personality.slot }).count == Simulation.peopleLimit)
    #expect(g.isRestorable)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = WorldStore(directory: dir)
    let world = World(image: Artwork.background(.cat), original: nil, game: g)
    try store.write(world)
    let copy = try store.read()
    var moved = Simulation(paths: [path(290)], aspect: 1, seed: 1)
    moved.moveTeam(from: copy.state.game)
    #expect(moved.actors.map(\.personality) == g.actors.map(\.personality))
    let frame = Frame(moved)
    moved.run(300)
    #expect(
        moved.actors[1].personality.mood < 0.4
            && moved.actors[1].personality.disposition == trained.disposition)
    #expect(frame.actors[1].personality == trained)
    let scene = SceneRenderer(Artwork.background(.cat))
    #expect(scene.bitmap(frame: frame, width: 400, height: 400) != nil)
}

@Test func sleepingFriendCannotBlockTheCallToThePaw() {
    for seed in 1...24 {
        var game = Simulation(sample: .cat, seed: UInt64(seed))
        let paw = game.paths[1].at(165)
        var gathered = false
        for tick in 0..<400 {
            if [0, 9, 18].contains(tick) { game.call(to: paw) }
            game.step()
            let nearby = game.actors.filter {
                $0.kind.person && $0.floor == 1 && $0.position.distance(to: paw) < 85
            }
            if nearby.count >= 2 { gathered = true; break }
        }
        #expect(gathered, "seed \(seed)")
    }
    let tiers = [path(120), path(210), path(320)]
    let foot = Ground(index: 2, point: tiers[2].at(125))
    #expect(tiers.dropVelocity(from: tiers[0].at(91), to: foot) == nil)
}
