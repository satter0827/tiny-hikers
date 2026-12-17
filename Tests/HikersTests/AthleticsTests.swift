import CoreGraphics
import Foundation
@testable import HikersCore
@testable import HikersMedia
import HikersRendering
@testable import HikersUI
import Testing

private func ledge(_ y: Double, _ left: Double = 35, _ right: Double = 365) -> Ridge {
    Ridge([CGPoint(x: left, y: y), CGPoint(x: right, y: y)])!
}
private let upper = ledge(135)
private let lower = ledge(315)
private let gap = CGPoint(x: 200, y: 340)

private extension Simulation {
    mutating func advance(_ count: Int) {
        for _ in 0..<count { step() }
    }
}

@Test(arguments: Kind.allCases.filter { $0 != .bridge && $0 != .balloon })
func fallingOntoTheFirstSurface(kind: Kind) throws {
    var g = Simulation(paths: [lower, upper], aspect: 1, seed: 3)
    let point = CGPoint(x: 200, y: 145)
    let spawned = g.drop(kind, at: point)
    let id = try #require(spawned)
    #expect(g.actors[0].position == point)
    #expect(g.shadow(below: point) == lower.at(200))
    for _ in 0..<28 { g.step(); #expect(g.actors[0].position.y >= point.y) }
    for _ in 0..<240 {
        g.step()
        #expect(g.actors[0].position.y > upper.at(200).y)
        if g.actors[0].floor != nil { break }
    }
    #expect(g.actors[0].floor == 0)
    g.grab(id)
    g.drag(to: CGPoint(x: 180, y: 90))
    g.release()
    #expect(g.actors[0].floor == nil)
    g.advance(230)
    #expect(g.actors[0].floor == 1)
}

@Test func sweepCatchesShortAndOverlappingLedges() {
    let paths = [ledge(260), ledge(170, 170, 197)]
    #expect(paths.landing(from: CGPoint(x: 100, y: 90), to: CGPoint(x: 320, y: 310))?.index == 1)
    #expect(paths.landing(from: CGPoint(x: 90, y: 202), to: CGPoint(x: 240, y: 300))?.index == 0)
    #expect(paths.landing(from: CGPoint(x: 190, y: 200), to: CGPoint(x: 184, y: 12)) == nil)
    #expect(paths.landing(from: gap, to: gap.offset(0, 50)) == nil)
}

@Test func trampolineUsesPositionAndDropHeight() {
    func rebound(_ x: Double, _ y: Double) -> CGPoint {
        var g = Simulation(paths: [lower], aspect: 1, seed: 73)
        g.add(.spring, at: lower.at(200)); g.drop(.red, at: CGPoint(x: x, y: y))
        for _ in 0..<70 { g.step(); if g.actors[1].velocity.y < 0 { break } }
        return g.actors[1].velocity
    }
    let low = rebound(180, 265), high = rebound(180, 80), right = rebound(220, 80)
    #expect(low.y < 0 && high.y < low.y)
    #expect(high.x < 0 && right.x > 0 && right.y == high.y)
}

@Test func seesawTransfersImpulseAndResumesFromEitherSide() throws {
    var g = Simulation(paths: [lower], aspect: 1, seed: 7)
    g.add(.seesaw, at: lower.at(200))
    g.drop(.green, at: CGPoint(x: 162, y: 180))
    g.advance(40)
    #expect(g.actors[1].support == g.actors[0].id)
    #expect(g.actors[1].length < 0 && g.isRestorable)
    var copy = try JSONDecoder().decode(Simulation.self, from: JSONEncoder().encode(g))
    for _ in 0..<12 { g.step(); copy.step() }
    #expect(g.actors == copy.actors)
    g.drop(.ball, at: CGPoint(x: 240, y: 72))
    g.advance(47)
    #expect(g.actors[1].velocity.y < -210)
    #expect(g.actors[2].support == g.actors[0].id)
    _ = g.remove(g.actors[0].id)
    #expect(g.actors.allSatisfy { $0.support == nil })
}

@Test func ropeClimbingSwingingAndRelease() throws {
    var g = Simulation(paths: [upper, lower], aspect: 1, seed: 37)
    g.add(.red, at: lower.at(200))
    let result = g.drop(.rope, at: g.actors[0].center)
    let id = try #require(result)
    #expect(g.actors[0].support == id)
    g.advance(18)
    #expect(g.actors[0].position.x != 200 && g.actors[0].position.y < 315)
    #expect(g.isRestorable)
    #expect(g.hit(at: g.actors[1].ropeEnd, radius: 22) == id)
    g.tap(g.actors[0].id)
    #expect(g.actors[0].support == nil && g.actors[0].velocity.y < 0)
    g.advance(180)
    var noAnchor = Simulation(paths: [lower], aspect: 1)
    noAnchor.add(.red, at: lower.at(135))
    let failed = noAnchor.drop(.rope, at: noAnchor.actors[0].center)
    #expect(failed == nil && noAnchor.actors.count == 1)
    for seed in 1...16 {
        var other = Simulation(paths: [upper, lower], aspect: 1, seed: UInt64(seed))
        other.add(.rope, at: upper.at(140))
        other.add(.yellow, at: lower.at(140))
        other.step()
        let ropeID = other.actors[0].id
        #expect(other.actors[1].support == ropeID)
        for _ in 0..<180 {
            let last = other.actors[1].position
            other.step()
            let climber = other.actors[1]
            try #require(climber.position.distance(to: last) < 12)
            if climber.support == nil { break }
        }
        #expect(other.actors[1].floor == 0 && other.actors[1].lastTarget == ropeID)
        other.advance(12)
        #expect(other.actors[1].settled)
    }
}

@MainActor @Test func selectedHikerGetsTheToyEvenWhenHatsOverlap() throws {
    let studio = Studio()
    studio.choose(.cat)
    studio.game = Simulation(paths: [upper, lower], aspect: 1)
    studio.game.add(.red, at: lower.at(200))
    studio.game.add(.red, at: lower.at(200))
    let selected = studio.game.actors[1]
    #expect(studio.game.canGive(.rope, to: selected))
    #expect(studio.game.canGive(.balloon, to: selected))
    studio.give(.balloon, to: selected.id)
    #expect(studio.game.actors.last?.tether == selected.id)
    studio.give(.rope, to: selected.id)
    #expect(studio.game.actors[1].support == studio.game.actors.last?.id)
    #expect(studio.game.actors[0].support == nil)
    studio.tap(selected.id)
    for _ in 0..<Play.balloonsPerPerson { studio.give(.balloon, to: selected.id) }
    #expect(!studio.game.canGive(.balloon, to: studio.game.actors[1]))
    let before = studio.game.actors
    studio.give(.balloon, to: selected.id)
    #expect(studio.game.actors == before)
    studio.putAway(selected.id)
    let remaining = studio.game.actors
    studio.give(.rope, to: selected.id)
    #expect(studio.game.actors == remaining)
}

@Test func balloonLiftPopAndLetGo() {
    var g = Simulation(paths: [lower], aspect: 1, seed: 10)
    g.drop(.green, at: CGPoint(x: 150, y: 185))
    g.drop(.balloon, at: g.actors[0].center)
    g.advance(12)
    #expect(g.actors[0].velocity.y == 85)
    g.drop(.balloon, at: g.actors[0].center)
    let height = g.actors[0].position.y
    g.advance(18)
    #expect(g.actors[0].position.y == height)
    g.drop(.balloon, at: g.actors[0].center)
    g.advance(100)
    #expect(g.actors[0].position.y < height && g.actors[0].position.y >= 132)
    #expect(g.isRestorable)
    g.tap(g.actors[3].id)
    #expect(g.actors.count == 3)
    g.tap(g.actors[0].id)
    #expect(g.actors.filter { $0.tether == g.actors[0].id }.count == 2)
}

@Test func gripCanBeRescuedAndInterrupted() throws {
    var g = Simulation(paths: [ledge(185, 45, 196)], aspect: 1, seed: 42)
    g.drop(.red, at: CGPoint(x: 204, y: 110))
    g.advance(26)
    let id = g.actors[0].id
    guard case .balancing = g.actors[0].peril else { Issue.record("未接地の崖際で踏ん張らない"); return }
    let pose = g
    g.grab(id)
    g.drag(to: CGPoint(x: 95, y: 140))
    g.release()
    g.advance(24)
    #expect(g.actors[0].floor == 0)
    g = pose
    g.actors[0].peril = .hanging(Ground(index: 0, point: g.paths[0].at(196)), 55)
    g.add(.yellow, at: g.paths[0].at(172))
    g.advance(4)
    #expect(g.isRestorable)
    g.advance(38)
    #expect(g.actors[0].floor == 0)
}

@Test func returningActorsCanBeGrabbedOrDismissed() throws {
    var g = Simulation(paths: [upper], aspect: 1, seed: 8)
    g.drop(.green, at: gap)
    g.advance(50)
    #expect(g.population == 1 && !g.actors[0].visible)
    let id = g.actors[0].id
    var removed = g
    _ = removed.remove(id)
    removed.advance(600)
    #expect(removed.actors.isEmpty)
    for _ in 0..<150 { g.step(); if g.actors[0].visible { break } }
    g.advance(21)
    #expect(g.actors[0].peril != nil)
    g.grab(id); g.drag(to: CGPoint(x: 135, y: 85)); g.release()
    g.advance(24)
    #expect(g.actors[0].peril == nil && g.actors[0].floor == 0)
}

@Test func returnStylesAndRigsSurviveRecording() throws {
    let scene = SceneRenderer(Artwork.background(.cat))
    var seen = Set<ReturnStyle>()
    for seed in 1...120 {
        var game = Simulation(paths: [lower], aspect: 1, seed: UInt64(seed))
        game.add(.tent, at: lower.at(75))
        game.add(.yellow, at: lower.at(300))
        game.add(.red, at: lower.at(140))
        game.actors[2].launch(.zero)
        game.actors[2].peril = .absent(1)
        if seed % 3 == 0 { game.lost = LostGear(kind: .rice, tick: 0) }
        game.step()
        guard case .returning(let trip) = game.actors[2].peril else {
            Issue.record("帰還が始まらない"); return
        }
        if seen.insert(trip.style).inserted {
            var tape = Recording()
            for _ in 0..<26 { game.step(); tape.record(game) }
            let frame = try #require(tape.capture(game).last)
            #expect(scene.bitmap(frame: frame, width: 240, height: 240) != nil)
            #expect(game.isRestorable)
            var copy = try JSONDecoder().decode(Simulation.self, from: JSONEncoder().encode(game))
            game.advance(130); copy.advance(130)
            #expect(game.actors == copy.actors)
            #expect(game.actors[2].peril == nil)
            if trip.style == .souvenir { #expect(game.actors.filter { $0.kind == .rice }.count == 1) }
        }
    }
    #expect(seen == [.climb, .balloons, .chute, .tent, .rescue, .rebound, .souvenir])
}

@Test func groupReturnAndLossOfEquipment() {
    var g = Simulation(paths: [upper], aspect: 1, seed: 7)
    for _ in 0..<12 { g.drop(.red, at: gap) }
    g.drop(.tent, at: gap)
    g.advance(50)
    #expect(g.population == 12 && g.actors.count == 12)
    #expect(g.lost?.kind == .tent && g.actors.allSatisfy { !$0.visible })
    g.advance(208)
    #expect(g.actors.allSatisfy { $0.peril == nil && $0.floor != nil })
    #expect(Set(g.actors.map(\.lastReturn)).count == 1)
    g.advance(300)
    #expect(g.lost == nil)
}

@Test func smoothBackgroundAndLayeredEdges() throws {
    let c = try #require(
        CGContext(
            data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 800,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    for y in 0..<200 {
        c.setFillColor(CGColor(gray: Double(y) / 200, alpha: 1))
        c.fill(CGRect(x: 0, y: y, width: 200, height: 1))
    }
    let smooth = try #require(c.makeImage())
    let fake = Subjects(
        width: 8, height: 8, labels: [UInt8](repeating: 0, count: 24) + [UInt8](repeating: 1, count: 40))
    #expect(Photo.terrain(smooth, subjects: fake).isEmpty)
    for y in [35, 125] {
        c.setFillColor(CGColor(gray: y == 35 ? 1 : 0, alpha: 1))
        c.fill(CGRect(x: 25, y: y, width: 149, height: 18))
    }
    let tiers = try #require(c.makeImage())
    #expect(Photo.terrain(tiers).count == 2)
}

@MainActor @Test func dragBoundsAndVisibleDropPosition() {
    let studio = Studio()
    studio.choose(.cat)
    let f = Field(
        rect: CGRect(x: 0, y: -100, width: 400, height: 800), size: CGSize(width: 400, height: 800),
        bin: CGRect(x: 100, y: 420, width: 154, height: 52),
        visible: CGRect(x: 0, y: 25, width: 400, height: 390), camera: Camera())
    studio.place(.yellow, viewport: f.viewport)
    #expect(studio.game.actors.last?.position.y == 197)
    #expect(!f.bin.contains(CGPoint(x: 5, y: 450)))
    #expect(f.bin.contains(CGPoint(x: 130, y: 430)))
}

@Test func playerThrowCanKnockAnotherHikerFromAnEdge() {
    var g = Simulation(paths: [ledge(240, 35, 250)], aspect: 1, seed: 14)
    g.add(.yellow, at: CGPoint(x: 241, y: 240))
    g.actors[0].wait = 2
    g.drop(.ball, at: CGPoint(x: 163, y: 188), velocity: CGPoint(x: 380, y: 0))
    g.advance(10)
    #expect(g.actors[0].floor == nil && g.actors[0].velocity.x > 0)
    #expect(g.actors[1].velocity.x < 0)
    g.advance(64)
    #expect(!g.actors[0].visible)
}

@Test func loadedBridgeCarriesTheGearAndItsPassengers() throws {
    var g = Simulation(paths: [ledge(230, 30, 95), ledge(230, 305, 365)], aspect: 1, seed: 9)
    g.addBridge(from: g.paths[0].at(95), to: g.paths[1].at(305))
    let initial = g.actors[0].position
    g.add(.seesaw, at: initial)
    g.drop(.red, at: initial.offset(-35, -115))
    g.advance(42)
    #expect(g.actors[1].position.y > initial.y)
    #expect(g.actors[0].span?.at(initial.x) == g.actors[1].position)
    #expect(g.actors[2].support == g.actors[1].id)
    _ = g.remove(g.actors[0].id)
    #expect(g.actors.allSatisfy { $0.floor == nil && $0.support == nil })
    #expect(g.isRestorable)
}

@Test func pausedRecoveryAndInterruptedTentKeepTheSameTeam() throws {
    var g = Simulation(paths: [lower], aspect: 1, seed: 2)
    g.add(.tent, at: lower.at(90)); g.add(.red, at: lower.at(185))
    let tent = g.actors[0]
    g.actors[1].launch(.zero)
    let trip = Homecoming(
        style: .tent, groupSlot: nil, start: tent.position, end: Ground(index: 0, point: tent.position),
        host: tent.id, gift: nil, elapsed: 0, duration: 50)
    g.actors[1].peril = .returning(trip)
    g.advance(10)
    _ = g.remove(tent.id)
    let p = g.actors[0].position
    g.step()
    #expect(g.actors[0].position == p)
    g.advance(43)
    #expect(g.actors[0].peril == nil && g.population == 1 && g.actors.count == 1)
}

@Test func groupArrivesWithSpaceBetweenClimbers() {
    var g = Simulation(paths: [upper, lower], aspect: 1, seed: 37)
    for _ in 0..<6 { g.drop(.red, at: gap) }
    g.advance(50)
    g.groupReturn = .climb
    g.advance(96)
    let group = g.actors.sorted { $0.position.x < $1.position.x }
    #expect(zip(group, group.dropFirst()).allSatisfy { $1.position.x - $0.position.x > 40 })
    g.advance(112)
    #expect(g.actors.allSatisfy { $0.visible && $0.settled })
}

@Test func aMissingHikerAndSuspendedGearSurviveRelaunch() throws {
    let photo = Artwork.background(.cat)
    var g = Simulation(sample: .cat, seed: 12)
    g.drop(.red, at: CGPoint(x: 95, y: g.size.height - 12))
    g.advance(32)
    #expect(!g.actors.last!.visible)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = WorldStore(directory: dir)
    try store.write(World(image: photo, original: nil, game: g))
    var resumed = try store.read().state.game
    g.advance(300); resumed.advance(300)
    #expect(g.actors == resumed.actors && resumed.actors.last!.visible)
}

@Test func randomInputNeverStrandsOrDuplicatesAnActor() throws {
    for sample in Backdrop.allCases {
        var g = Simulation(sample: sample, seed: 28)
        var seed: UInt64 = 13
        func index(_ count: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1
            return Int(seed >> 32) % count
        }
        func point() -> CGPoint { CGPoint(x: Double(25 + index(350)), y: Double(90 + index(750))) }
        for round in 0..<240 {
            if !g.actors.isEmpty {
                let id = g.actors[index(g.actors.count)].id
                switch index(6) {
                case 0: _ = g.remove(id)
                case 1: g.tap(id)
                case 2, 3:
                    g.grab(id); g.drag(to: point());
                    g.release(velocity: CGPoint(x: Double(index(900) - 450), y: Double(index(800) - 400)))
                case 4: g.call(to: point(), all: round % 17 == 0)
                default: g.addBridge(from: point(), to: point())
                }
            }
            let kind = Kind.allCases[index(Kind.allCases.count)]
            g.drop(kind, at: point())
            g.advance(12)
            try #require(g.isRestorable)
            try #require(g.actors.allSatisfy { $0.position.x.isFinite && $0.position.y.isFinite })
        }
    }
}

@Test func foodieKeepsTheSnackUntilLanding() throws {
    var game = Simulation(paths: [lower], aspect: 1, seed: 1)
    game.add(.green, at: lower.at(200))
    game.add(.rice, at: lower.at(200))
    game.step()
    let owner = game.actors[0].id
    game.grab(owner)
    game.drag(to: CGPoint(x: 154, y: 84))
    game.step()
    #expect(game.actors[1].carriedBy == owner)
    game.release()
    game.advance(46)
    #expect(game.actors[0].floor == 0 && game.actors[1].carriedBy == owner)
    let scene = SceneRenderer(Artwork.background(.cat))
    #expect(scene.bitmap(frame: Frame(game), width: 240, height: 240) != nil)
    game.advance(24)
    #expect(game.actors[1].carriedBy == nil)
}

@MainActor @Test func unsuitableRopeShowsTheAnchorsAndKeepsTheOldRope() throws {
    let studio = Studio()
    studio.choose(.cat)
    let red = try #require(studio.game.actors.first { $0.kind == .red })
    #expect(!studio.game.canGive(.rope, to: red))
    let before = studio.game.actors
    studio.give(.rope, to: red.id)
    #expect(studio.game.actors == before)
    studio.place(.rope, at: red.center)
    #expect(studio.ropeHint != nil && studio.feedback == nil)
    studio.game.drop(.rope, at: CGPoint(x: 245, y: 160))
    studio.game.advance(50)
    let rope = try #require(studio.game.actors.last)
    studio.game.grab(rope.id)
    studio.game.drag(to: studio.game.actors.first { $0.id == red.id }!.center)
    let success = studio.game.release()
    #expect(!success && studio.game.actors.last == rope)
}

@Test func editingOnlyDropsActorsWhoseGroundWasRemoved() throws {
    var game = Simulation(paths: [upper, lower], aspect: 1, seed: 5)
    game.add(.tent, at: upper.at(140))
    game.add(.green, at: lower.at(342))
    game.add(.rope, at: upper.at(195))
    game.add(.red, at: lower.at(195))
    game.actors[1].wait = 4
    game.step()
    let rope = game.actors[2].id
    #expect(game.actors[3].support == rope)
    game.drop(.yellow, at: CGPoint(x: 55, y: 340))
    game.advance(35)
    try #require(game.actors[1].floor == 1 && !game.actors[4].visible)
    let before = game.actors.map(\.position)
    game.edit([lower])
    #expect(game.isRestorable)
    #expect(game.actors.map(\.position) == before)
    #expect(game.actors[0].floor == nil && game.actors[1].floor == 0)
    #expect(game.actors[2].floor == nil && game.actors[3].support == nil)
    #expect(!game.actors[4].visible)
    game.advance(60)
    #expect(game.actors[0].position == lower.at(140))
    for _ in 0..<100 { if game.actors[4].visible { break }; game.step() }
    guard case .returning(let trip) = game.actors[4].peril else {
        Issue.record("足場の変更後に帰還が始まらない"); return
    }
    game.edit([upper, lower])
    #expect(game.isRestorable)
    guard case .returning(let moved) = game.actors[4].peril else {
        Issue.record("足場の追加で帰還が途切れた"); return
    }
    #expect(moved.end.index == 1 && moved.end.point == trip.end.point)
    game.advance(132)
    #expect(game.actors[4].settled)
}
