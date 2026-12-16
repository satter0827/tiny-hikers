import CoreGraphics
@testable import HikersCore
import Testing

private let flat = Ridge([CGPoint(x: 30, y: 220), CGPoint(x: 370, y: 220)])!
private let center = CGPoint(x: 200, y: 220)

@Test(arguments: Backdrop.allCases)
func autonomousWorldStaysLive(sample: Backdrop) throws {
    var world = Simulation(sample: sample, seed: 1234)
    var same = world
    var alternate = Simulation(sample: sample, seed: 12)
    var states = Set<Action>()
    for _ in 0..<1800 {
        world.step(); same.step(); alternate.step()
        for a in world.actors where a.kind.person { states.insert(a.action) }
    }
    #expect(world.actors == same.actors)
    #expect(world.actors != alternate.actors)
    #expect(states.contains(.walk))
    #expect(states.contains(.sleep))
    #expect(states.contains(.air))
    #expect(world.tick == 1800)
}

@Test func capacityIdentityAndDeletion() throws {
    var g = Simulation(paths: [flat], aspect: 1)
    for _ in 0..<12 { g.add(.green, at: center) }
    for _ in 0..<24 { g.add(.ball, at: center) }
    #expect(g.population == 12)
    #expect(Set(g.actors.map(\.id)).count == 36)
    #expect(!g.canAdd(.red))
    #expect(g.add(.tent, at: center) == nil)
    #expect(g.add(.bridge, at: center) == nil)
    for _ in 0..<900 { g.step() }
    let original = g.actors
    for a in original { _ = g.remove(a.id) }
    #expect(g.actors.isEmpty)
    #expect(g.remove(1) == nil)
    let first = g.restore(original[0])
    #expect(first)
    let again = g.restore(original[0])
    #expect(!again)
    #expect(g.actors[0].id == original[0].id)
}

@Test func holdingAndShakingReleasesFriends() throws {
    var g = Simulation(sample: .flan)
    let a = g.actors[1]
    #expect(g.hit(at: a.center, radius: 22) == a.id)
    #expect(g.hit(at: .zero, radius: 22) == nil)
    g.grab(a.id)
    g.drag(to: center, velocity: CGPoint(x: 620, y: 0))
    #expect(g.actors.filter { $0.action == .dangling }.count == 3)
    g.drag(to: center.offset(-25, 0), velocity: CGPoint(x: -550, y: 70))
    #expect(g.actors.filter { $0.action == .air }.count == 2)
    #expect(g.grabbed == a.id)
    g.release(velocity: CGPoint(x: 820, y: -760))
    #expect(g.grabbed == nil)
    for _ in 0..<300 { g.step() }
    g.grab(a.id); g.drag(to: center, velocity: .zero)
    let result = g.remove(a.id)
    let saved = try #require(result)
    #expect(g.grabbed == nil)
    let restored = g.restore(saved)
    #expect(restored)
    g.call(to: center, all: true)
    #expect(g.actors.allSatisfy { $0.floor != nil })
    let positions = g.actors.map(\.position)
    g.edit([flat])
    #expect(g.actors.map(\.position) == positions)
    #expect(g.actors.allSatisfy { $0.floor == nil })
}

@Test func equipmentHasConsequences() throws {
    for kind in Kind.allCases where !kind.person && kind != .bridge {
        var g = Simulation(paths: [flat], aspect: 1, seed: 1)
        g.add(.green, at: center)
        let result = g.add(kind, at: center)
        let id = try #require(result)
        g.step()
        switch kind {
        case .rice:
            #expect(g.actors[0].action == .snack)
            g.step()
            #expect(g.actors[1].carriedBy == g.actors[0].id)
        case .tent: #expect(g.actors[0].action == .sleep)
        case .ball: #expect(g.actors[1].velocity.y < 0)
        case .spring: #expect(g.actors[0].velocity.y < -400)
        case .rope, .seesaw: #expect(g.actors[0].support == id)
        case .balloon: #expect(g.actors[1].tether == g.actors[0].id)
        default: #expect(g.actors[0].action == .wave)
        }
        g.tap(id)
        g.grab(id); g.drag(to: center.offset(10, -100), velocity: .zero); g.release()
        for _ in 0..<180 { g.step() }
        _ = g.remove(id)
        #expect(g.actors[0].target == nil)
        for _ in 0..<15 { g.tap(g.actors[0].id); g.step() }
    }
}

@Test func retractingBridgeReleasesWalkers() throws {
    var g = Simulation(sample: .dogs, seed: 22)
    let id = try #require(g.actors.first(where: { $0.kind == .bridge })?.id)
    let red = try #require(g.actors.firstIndex(where: { $0.kind == .red }))
    #expect(g.actors[red].floor == g.paths.count)
    let result = g.remove(id)
    let removed = try #require(result)
    #expect(g.actors[red - 1].floor == nil)
    let restored = g.restore(removed)
    #expect(restored)
    g.grab(id); g.drag(to: CGPoint(x: 210, y: 330), velocity: .zero); g.release()
    #expect(g.floors.count == g.paths.count + 1)
    g.edit([flat])
    #expect(g.floors.count == 1)
    #expect(g.add(.bridge, at: center) != nil)
    for _ in 0..<60 { g.step() }
}

@Test func tapCallsAndFingerStopsTraffic() throws {
    var g = Simulation(paths: [flat], aspect: 1, seed: 300)
    g.add(.yellow, at: center)
    g.call(to: center.offset(80, 0)); g.obstacle = center.offset(15, 0)
    g.step()
    #expect(g.actors[0].action == .wave)
    g.release()
    for _ in 0..<90 { g.step() }
    #expect(g.actors[0].position.x < 200)
    g.grab(g.actors[0].id)
    g.drag(to: CGPoint(x: 0, y: 400), velocity: .zero)
    g.release()
    #expect(g.actors[0].action == .air)
    #expect(g.actors[0].position.y > center.y)
}

@Test func crowdKeepsFacesVisibleAndStepsOnPath() {
    var g = Simulation(paths: [flat], aspect: 1, seed: 37)
    for _ in 0..<4 { g.add(.green, at: center) }
    for i in g.actors.indices { g.actors[i].wait = 3 }
    for _ in 0..<120 { g.step() }
    let sorted = g.actors.sorted { $0.position.x < $1.position.x }
    for (a, b) in zip(sorted, sorted.dropFirst()) {
        #expect(a.position.distance(to: b.position) >= 39)
        #expect(flat.at(a.position.x) == a.position)
    }
}

@Test func unsupportedTentFallsIntoTheGapWhenBridgeIsRemoved() throws {
    var g = Simulation(sample: .dogs)
    let bridge = try #require(g.actors.first(where: { $0.kind == .bridge }))
    let gap = bridge.span!.at((g.paths[0].right + g.paths[1].left) / 2)
    g.add(.tent, at: gap)
    #expect(g.actors.last?.floor == g.paths.count)
    _ = g.remove(bridge.id)
    #expect(g.actors.last?.floor == nil)
    g.step()
    #expect(g.actors.last!.position.y > gap.y)
    for _ in 0..<120 { g.step() }
    #expect(!g.actors.contains(where: { $0.kind == .tent }))
}

@Test func smallGapCanBeCrossed() {
    let left = Ridge([CGPoint(x: 30, y: 190), CGPoint(x: 120, y: 190)])!
    let right = Ridge([CGPoint(x: 176, y: 190), CGPoint(x: 320, y: 190)])!
    var g = Simulation(paths: [left, right], aspect: 1, seed: 17)
    g.add(.red, at: left.at(119))
    g.call(to: right.at(201))
    var reached = false
    for _ in 0..<80 { g.step(); if g.actors.first?.floor == 1 { reached = true } }
    #expect(reached)
}

@Test func foodInTheHandOrInFlightIsOutOfReach() throws {
    var g = Simulation(paths: [flat], aspect: 1, seed: 3)
    g.add(.green, at: center)
    let idResult = g.add(.rice, at: center)
    let id = try #require(idResult)
    g.grab(id)
    g.drag(to: center.offset(0, -130), velocity: .zero)
    for _ in 0..<12 { g.step() }
    #expect(g.actors[1].action == .dangling)
    #expect(g.actors[1].position == center.offset(0, -130))
    #expect(g.actors[1].carriedBy == nil)
    g.release()
    g.actors[0].land(Ground(index: 0, point: center))
    g.tap(id)
    g.step()
    #expect(g.actors[1].carriedBy == nil)
    #expect(g.actors[1].velocity.y < 0)
}

@Test func walkersKeepTheirDestinationAcrossGaps() {
    let paths = [30.0, 155, 280].map { x in
        Ridge([CGPoint(x: x, y: 220), CGPoint(x: x + 85, y: 220)])!
    }
    var g = Simulation(paths: paths, aspect: 1, seed: 17)
    g.add(.red, at: paths[0].at(115))
    g.add(.tent, at: paths[2].at(340))
    g.step()
    #expect(g.actors[0].target == g.actors[1].id)
    var arrived = false
    for _ in 0..<240 {
        g.step()
        if g.actors[0].floor == 2 && g.actors[0].action == .sleep { arrived = true; break }
    }
    #expect(arrived)
}

@Test func puttingAwayFromADragRestoresTheOriginalLocation() throws {
    var g = Simulation(paths: [flat], aspect: 1, seed: 1)
    let idResult = g.add(.tent, at: flat.at(85))
    let id = try #require(idResult)
    g.grab(id)
    g.drag(to: CGPoint(x: 300, y: 385), velocity: .zero)
    let removedResult = g.remove(id)
    let removed = try #require(removedResult)
    let didRestore = g.restore(removed)
    #expect(didRestore)
    #expect(g.actors.first?.position == flat.at(85))
}

@Test func bridgesAndWalkersStayWithinThePhoto() throws {
    let low = Ridge([CGPoint(x: 30, y: 390), CGPoint(x: 370, y: 390)])!
    var g = Simulation(paths: [low], aspect: 1, seed: 3)
    let idResult = g.addBridge(from: low.at(50), to: low.at(350))
    let id = try #require(idResult)
    let span = try #require(g.actors.first { $0.id == id }?.span)
    #expect(span.points.allSatisfy { $0.y <= g.size.height - 8 })
}

@Test func aFallingHikerDisappearsThenReturnsVisibly() {
    let ledge = Ridge([CGPoint(x: 30, y: 220), CGPoint(x: 118, y: 220)])!
    var g = Simulation(paths: [ledge], aspect: 1, seed: 8)
    g.add(.red, at: ledge.at(110))
    g.actors[0].launch(CGPoint(x: 140, y: -100))
    var hidden = 0, visible = 0
    for _ in 0..<480 {
        g.step()
        let a = g.actors[0]
        if !a.visible { hidden += 1; #expect(g.hit(at: a.center, radius: 44) == nil) }
        if case .returning = a.peril { visible += 1 }
        if a.floor != nil { break }
    }
    #expect(hidden >= 48 && visible >= 48)
    #expect(g.actors[0].floor == 0)
}

@Test func dragAndUndoRebuildsBridgeAtItsOriginalAnchors() throws {
    var g = Simulation(sample: .dogs)
    let bridge = try #require(g.actors.first(where: { $0.kind == .bridge }))
    g.grab(bridge.id)
    g.drag(to: CGPoint(x: 60, y: 770), velocity: .zero)
    let removed = g.remove(bridge.id)
    let saved = try #require(removed)
    let restored = g.restore(saved)
    #expect(restored)
    #expect(g.actors.last == bridge)
}

@Test func aNewPhotoStartsWithMovementWithoutEquipment() {
    let team = Simulation(sample: .cat, seed: 2)
    for seed in 1...16 {
        var game = Simulation(paths: [flat], aspect: 1, seed: UInt64(seed))
        game.moveTeam(from: team)
        let start = game.actors.map(\.position)
        for _ in 0..<30 { game.step() }
        let moving = zip(start, game.actors).contains { $0.distance(to: $1.position) > 5 }
        #expect(moving)
    }
}

@Test func autonomousHopsOnAShortLedgeDoNotFallThroughThePhoto() {
    let ledge = Ridge([CGPoint(x: 175, y: 125), CGPoint(x: 225, y: 125)])!
    var g = Simulation(paths: [ledge], aspect: 1, seed: 3)
    g.add(.green, at: ledge.at(200))
    var lowest = 0.0
    for _ in 0..<3600 { g.step(); lowest = max(lowest, g.actors[0].position.y) }
    #expect(lowest <= 126)
}

@Test func crossingNearTheTopStillReachesTheOtherSide() {
    let a = Ridge([CGPoint(x: 30, y: 80), CGPoint(x: 140, y: 80)])!
    let b = Ridge([CGPoint(x: 200, y: 80), CGPoint(x: 370, y: 80)])!
    var g = Simulation(paths: [a, b], aspect: 1, seed: 3)
    g.add(.red, at: a.at(138))
    g.call(to: b.at(250))
    for _ in 0..<45 { g.step() }
    #expect(g.actors[0].floor == 1)
}

@Test func editingAndGatheringSeparateWalkersEvenWhilePaused() {
    var game = Simulation(paths: [flat], aspect: 1, seed: 21)
    for x in [50.0, 100, 150] { game.add(.yellow, at: flat.at(x)) }
    let new = Ridge([CGPoint(x: 220, y: 190), CGPoint(x: 350, y: 190)])!
    game.edit([new])
    let afterEdit = game.actors.map(\.position.x).sorted()
    #expect(zip(afterEdit, afterEdit.dropFirst()).allSatisfy { $1 - $0 >= 39 })
    game.call(to: new.at(new.right), all: true)
    let gathered = game.actors.map(\.position.x).sorted()
    #expect(zip(gathered, gathered.dropFirst()).allSatisfy { $1 - $0 >= 39 })
}
