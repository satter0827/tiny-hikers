import CoreGraphics
@testable import HikersCore
import Testing

@Test func separateMasksGapsAndCliffsStaySeparate() throws {
    let w = 100, h = 100
    var mask = Array(repeating: UInt8(0), count: w * h)
    for x in 5...92 where !(40...46).contains(x) {
        mask[(x < 67 ? 36 : 54) * w + x] = 1
        if x > 48 { mask[80 * w + x] = 2 }
    }
    let map = try #require(Subjects(width: w, height: h, labels: mask))
    let paths = map.paths(aspect: 1)
    #expect(paths.count == 4)
    #expect(map.paths(aspect: .infinity).isEmpty)
    #expect(Subjects(width: w, height: h, labels: []) == nil)
    #expect(paths.allSatisfy { line in line.points.allSatisfy { p in p.y == line.points[0].y } })
    #expect(paths[0].right <= 374)
    #expect(paths[0].left >= 26)
}

@Test func strokesAndLinks() throws {
    let a = CGPoint(x: 40, y: 180), b = CGPoint(x: 145, y: 190)
    let left = try #require(Ridge([b, b, a]))
    #expect(Ridge([]) == nil)
    #expect(Ridge([a, a.offset(4, 0)]) == nil)
    #expect(left.at(-10) == a)
    #expect(left.at(160) == b)
    #expect(left.at(92.5).y == 185)
    let right = try #require(Ridge([b.offset(110, 10), b.offset(200, 0)]))
    let paths = [left, right]
    #expect(paths.departure(from: 0, toward: 1) == nil)
    let link = try #require(Terrain.bridge(b, right.at(right.left)))
    #expect((paths + [link]).departure(from: 0, toward: 1)?.index == 2)
    #expect(Terrain.bridge(a, a) == nil)
    #expect(paths.nearest(a)?.point == a)
    #expect(paths.landing(from: a.offset(0, -1), to: a)?.index == 0)
    #expect(paths.landing(from: a, to: a.offset(0, -1)) == nil)
}

@Test func highSubjectsKeepTheirContinuousSummit() throws {
    var labels = [UInt8](repeating: 0, count: 100 * 100)
    for x in 10...90 { labels[100 * (12 + abs(x - 50) / 4) + x] = 1 }
    let mask = try #require(Subjects(width: 100, height: 100, labels: labels))
    let paths = mask.paths(aspect: 1)
    #expect(paths.count == 1)
    let game = Simulation(paths: paths, aspect: 1)
    let ridge = try #require(game.paths.first)
    let summit = ridge.at(game.size.width * 0.5)
    #expect(summit.y >= Kind.red.height)
    #expect(abs(summit.y / game.size.height - 0.12) < 0.001)
}
