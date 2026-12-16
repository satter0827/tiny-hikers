import CoreGraphics
import Foundation
@testable import HikersCore
@testable import HikersMedia
@testable import HikersUI
import Testing

private func shelf(_ y: Double, _ left: Double = 32, _ right: Double = 368) -> Ridge {
    Ridge([CGPoint(x: left, y: y), CGPoint(x: right, y: y)])!
}

@Test(arguments: [true, false])
func liftingOneBridgeOnlyDropsItsOwnRiders(putAway: Bool) throws {
    let left = shelf(150, 35, 95), right = shelf(150, 305, 365)
    let lower = shelf(270, 35, 95), other = shelf(270, 305, 365)
    var g = Simulation(paths: [left, right, lower, other], aspect: 1, seed: 12)
    g.addBridge(from: left.at(95), to: right.at(305))
    g.addBridge(from: lower.at(95), to: other.at(305))
    let first = g.actors[0], second = g.actors[1]
    g.add(.red, at: first.position)
    g.add(.tent, at: second.position)
    g.grab(first.id)
    g.drag(to: CGPoint(x: 208, y: 120), velocity: .zero)
    #expect(g.actors[2].floor == nil)
    #expect(g.shadow(below: CGPoint(x: 200, y: 75)) == second.position)
    for _ in 0..<15 { g.step() }
    #expect(g.actors[2].position.y > first.position.y + 15)
    if putAway {
        let returned = g.remove(first.id)
        let saved = try #require(returned)
        #expect(saved.span == first.span)
        let restored = g.restore(saved)
        #expect(restored)
    } else {
        g.release()
    }
    let floor = try #require(g.actors.first { $0.kind == .tent }?.floor)
    #expect(g.floors[floor] == g.actors.first { $0.id == second.id }?.span)
    #expect(g.floors.count == 6 && g.isRestorable)
}

@MainActor @Test func tapInZoomedViewDropsOnTheVisibleLevel() throws {
    let studio = Studio()
    studio.game = Simulation(paths: [shelf(125), shelf(335)], aspect: 1, seed: 42)
    let crop = CGRect(x: 64, y: 202, width: 206, height: 175)
    studio.place(.tent, viewport: crop)
    studio.place(.balloon, viewport: crop)
    #expect(studio.game.actors.allSatisfy { crop.contains($0.position) })
    for _ in 0..<45 { studio.game.step() }
    #expect(studio.game.actors.first?.floor == 1)
}

@Test func helperAndVictimMayBeMovedDuringRecovery() throws {
    var g = Simulation(paths: [shelf(280)], aspect: 1, seed: 11)
    g.add(.red, at: CGPoint(x: 115, y: 280))
    g.add(.green, at: CGPoint(x: 315, y: 280))
    let start = CGPoint(x: 120, y: 350)
    let host = g.actors[0]
    g.actors[1].launch(.zero)
    g.actors[1].position = start
    g.actors[1].peril = .returning(
        Homecoming(
            style: .rescue, groupSlot: nil, start: start, end: Ground(index: 0, point: host.position),
            host: host.id, gift: nil, elapsed: 0, duration: 88))
    g.grab(host.id)
    g.drag(to: CGPoint(x: 246, y: 100), velocity: .zero)
    g.step()
    #expect(g.actors[1].position == start)
    g.release()
    for _ in 0..<50 { g.step() }
    #expect(g.actors[1].peril == nil && g.isRestorable)
}

@Test func noHeightDetailDoesNotInventAPlayground() throws {
    for height in [20, 24, 32, 128, 192] {
        let c = try #require(
            CGContext(
                data: nil, width: 180, height: height, bitsPerComponent: 8, bytesPerRow: 720,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let mask = Subjects(
            width: 32, height: 16,
            labels: [UInt8](repeating: 0, count: 8 * 32) + [UInt8](repeating: 1, count: 8 * 32))
        for y in 0..<height {
            c.setFillColor(CGColor(gray: Double(y) / Double(height), alpha: 1))
            c.fill(CGRect(x: 0, y: y, width: 180, height: 1))
        }
        let image = try #require(c.makeImage())
        #expect(Photo.terrain(image, subjects: mask).isEmpty, "height \(height)")
    }
}

@Test func grabbingAnAngledRopeKeepsTheSameGripPoint() throws {
    var g = Simulation(paths: [shelf(100)], aspect: 1, seed: 6)
    g.add(.rope, at: g.paths[0].at(72))
    g.actors[0].angle = 0.93
    let start = g.actors[0].ropeEnd.offset(0, Kind.red.height / 2)
    g.drop(.yellow, at: start)
    g.step()
    #expect(g.actors[1].support == g.actors[0].id)
    #expect(g.actors[1].position.distance(to: start) < 10)
}

@Test func aRecoveredRopeLandsAsGearInsteadOfAttachingToItsFinder() {
    var g = Simulation(paths: [shelf(240)], aspect: 1, seed: 71)
    g.drop(.green, at: CGPoint(x: 150, y: 320))
    let end = Ground(index: 0, point: g.paths[0].at(150))
    let trip = Homecoming(
        style: .souvenir, groupSlot: nil, start: g.actors[0].position, end: end,
        host: nil, gift: .rope, elapsed: 123, duration: 124)
    g.actors[0].peril = .returning(trip)
    for _ in 0..<21 { g.step() }
    #expect(g.actors.filter { $0.kind == .rope && $0.floor == 0 }.count == 1)
}

@Test func liftingTheDeckReleasesBothTheRopeAndTheClimber() {
    var game = Simulation(paths: [shelf(130, 35, 85), shelf(130, 300, 365), shelf(331)], aspect: 1, seed: 1)
    game.addBridge(from: game.paths[0].at(80), to: game.paths[1].at(320))
    game.add(.rope, at: game.actors[0].position)
    game.add(.green, at: game.paths[2].at(200))
    game.step()
    #expect(game.actors.last?.support == game.actors[1].id)
    game.grab(game.actors[0].id)
    game.drag(to: CGPoint(x: 145, y: 185), velocity: .zero)
    #expect(game.actors[1].floor == nil && game.actors.last?.support == nil)
    game.release()
    #expect(game.isRestorable)
}

@Test(arguments: Backdrop.allCases)
func toolsExposeLowerPlatformsAndPreserveManualZoom(sample: Backdrop) {
    let game = Simulation(sample: sample, seed: 21)
    for view in [
        CGSize(width: 390, height: 505), CGSize(width: 320, height: 310), CGSize(width: 754, height: 198),
    ] {
        let camera = Camera().fitted(to: game.size, in: view, path: game.paths.first, placing: true)
        let rect = camera.rect(game.size, in: view)
        #expect(rect.minY >= -0.001 && rect.maxY <= view.height + 0.001)
        let manual = Camera(zoom: 2, offset: CGSize(width: 20, height: -70))
        #expect(manual.fitted(to: game.size, in: view, path: game.paths.first, placing: true) == manual)
    }
}

@MainActor @Test func tappingRopeIconAtAShallowRidgeDoesNotRequireAnAnchorAboveTheHiker() {
    let studio = Studio()
    var game = Simulation(paths: [shelf(80)], aspect: 1, seed: 31)
    game.add(.green, at: CGPoint(x: 116, y: 80))
    studio.game = game
    studio.place(.rope)
    #expect(studio.ropeHint == nil)
    for _ in 0..<25 { studio.game.step() }
    #expect(studio.game.actors.contains { $0.kind == .rope && $0.floor == 0 })
}
