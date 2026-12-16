import CoreGraphics
import Foundation
import HikersCore
import HikersRendering
import Testing

@Test func ridgeHitsKnotsWithoutOvershooting() {
    let ridge = Route([(0, 8), (5, 3), (12, 5)])
    #expect(ridge.height(-2) == 8)
    #expect(ridge.height(0) == 8)
    #expect(ridge.height(5) == 3)
    #expect(ridge.height(12) == 5)
    #expect(ridge.height(14) == 5)
    for x in stride(from: 0.0, through: 12.0, by: 0.1) {
        #expect((3...8).contains(ridge.height(x)))
    }
}

@Test(arguments: Mountain.allCases)
func everyFrameIsReproducibleAndOnCourse(_ mountain: Mountain) throws {
    let plan = Expedition(mountain)
    let first = plan.poses(frame: 0)
    let last = plan.poses(frame: Playback.photo)
    #expect(first == plan.poses(frame: -1))
    #expect(last == plan.poses(frame: 240))
    #expect(last[0].flag == 1 && last[1].wave == 1 && last[2].wave == 1)
    var previous = first
    for frame in 0..<Playback.count {
        let poses = plan.poses(frame: frame)
        #expect(poses.map(\.person) == Climber.allCases)
        #expect(poses == plan.poses(frame: frame))
        if frame >= Playback.photo { #expect(poses == last) }
        for (p, prior) in zip(poses, previous) {
            #expect(CGPoint(x: p.x, y: p.y) == plan.trail.position(at: p.distance))
            #expect((65...930).contains(p.x) && (130...860).contains(p.y))
            #expect(abs(p.x - prior.x) < 18)
            #expect(p.x.isFinite && p.y.isFinite && p.lean.isFinite)
            #expect((0...1).contains(p.sit) && (0...1).contains(p.flag))
        }
        #expect(poses[0].distance > poses[1].distance + 55 && poses[1].distance > poses[2].distance + 55)
        previous = poses
    }
}

@Test func twoPeaks() {
    let cat = Expedition(.cat)
    let pause = cat.poses(frame: 111)
    #expect(pause[0].flag > 0 && pause[0].flag < 1)
    #expect(pause[1].wave > 0)
    #expect(pause.allSatisfy { $0.lean < 0 })
    #expect(cat.poses(frame: 133)[0].flag == 0)
    #expect(cat.poses(frame: 200)[0].y < pause[0].y)
}

@Test func lunchBreak() {
    let pudding = Expedition(.pudding)
    let lunch = pudding.poses(frame: 168)
    #expect(lunch.allSatisfy { $0.sit == 1 })
    #expect(lunch.map(\.lunch) == [0, 0, 1])
    #expect(lunch[0].gaze < 0 && lunch[1].gaze < 0)
    #expect(pudding.poses(frame: 210).allSatisfy { $0.sit == 0 && $0.lunch == 0 })
}

@Test func rescue() {
    let ice = Expedition(.ice)
    let top = ice.poses(frame: 90)
    let rescue = ice.poses(frame: 120)
    #expect(rescue[2].y > top[2].y)
    #expect(rescue[1].x < top[1].x)
    #expect(rescue[1].gaze == -1)
    #expect(rescue.map(\.reach) == [0, 1, 1])
    #expect(ice.poses(frame: 148).map(\.sit) == [0, 1, 1])
}

@Test(arguments: Mountain.allCases)
func bitmapScenes(_ mountain: Mountain) throws {
    let renderer = ExpeditionRenderer(mountain)
    func pixels(_ frame: Int) throws -> Data {
        let image = try #require(renderer.bitmap(frame: frame, width: 400))
        #expect(image.width == 400 && image.height == 360)
        let data = try #require(image.dataProvider?.data)
        return data as Data
    }
    let start = try pixels(0)
    let end = try pixels(239)
    #expect(start != end)
    #expect(try pixels(210) != end)
    #expect(try pixels(215) == end)
    for frame in [52, 110, 120, 148, 168, 195] {
        let sample = try pixels(frame)
        #expect(sample != start && sample != end)
        #expect(try pixels(frame) == sample)
    }
    #expect(renderer.bitmap(frame: 0, width: 0) == nil)
}
