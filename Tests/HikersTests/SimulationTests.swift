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
    g.edit([flat])
    #expect(g.actors.allSatisfy { $0.position.y == 220 })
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
    #expect(g.actors[red].floor == 2)
    let result = g.remove(id)
    let removed = try #require(result)
    #expect(g.actors[red - 1].floor == nil)
    let restored = g.restore(removed)
    #expect(restored)
    g.grab(id); g.drag(to: CGPoint(x: 210, y: 330), velocity: .zero); g.release()
    #expect(g.floors.count == 3)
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
    #expect(g.actors[0].floor != nil)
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

@Test func stationaryGearResettlesWhenBridgeIsRemoved() throws {
    var g = Simulation(sample: .dogs)
    let bridge = try #require(g.actors.first(where: { $0.kind == .bridge }))
    g.add(.tent, at: bridge.position)
    #expect(g.actors.last?.floor == 2)
    _ = g.remove(bridge.id)
    let f = try #require(g.actors.last?.floor)
    #expect(g.paths.indices.contains(f))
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
