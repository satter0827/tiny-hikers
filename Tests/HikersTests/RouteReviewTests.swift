import Foundation
import HikersCore
import HikersRendering
import Testing

@Test func rescueHappensOnTheClimb() throws {
    let trail = try #require(
        Trail(
            [
                CGPoint(x: 0.08, y: 0.8), CGPoint(x: 0.53, y: 0.8), CGPoint(x: 0.92, y: 0.25),
            ], aspect: 1.5))
    let hike = Expedition(trail: trail)
    #expect(hike.performance == .rescue)
    let before = hike.poses(frame: 90)
    let slip = hike.poses(frame: 120)
    #expect(slip[2].y > before[2].y + 20 * trail.scale)
}

@Test func actualPeakIsTheFirstStop() throws {
    let trail = try #require(
        Trail(
            [
                CGPoint(x: 0.14, y: 0.56), CGPoint(x: 0.272, y: 0.4), CGPoint(x: 0.33, y: 0.47),
                CGPoint(x: 0.56, y: 0.26),
            ], aspect: 1))
    let hike = Expedition(trail: trail)
    let firstPeak = try #require(trail.firstPeak)
    #expect(abs(hike.poses(frame: 99)[0].distance - firstPeak) < 0.01)
}

@Test func portraitClimbKeepsFacesApart() throws {
    let path = try #require(Trail([CGPoint(x: 0.5, y: 0.86), CGPoint(x: 0.5, y: 0.20)], aspect: 0.8))
    let plan = Expedition(trail: path)
    let last = plan.poses(frame: Playback.photo)
    for (a, b) in zip(last, last.dropFirst()) {
        #expect(abs(a.y - b.y) >= 122 * path.scale)
    }
    for f in 0..<Playback.count {
        for pose in plan.poses(frame: f) {
            for side in [-1.0, 1.0] {
                let foot = path.foothold(for: pose, side: side)
                #expect(abs(foot.x - 360) < 0.0001)
                #expect((180...774).contains(foot.y))
            }
        }
    }
    let arrival = plan.poses(frame: Playback.photo - 1)
    #expect(arrival.allSatisfy { abs($0.stride) < 0.0001 })
}

@Test func autoRouteUsesAvailableSideOfSummit() throws {
    // A centered summit can have more space on the side with fewer pixels.
    var labels = [UInt8](repeating: 0, count: 10000)
    for x in 35...57 {
        let top = x <= 46 ? 28 : 28 + (x - 46) * 3
        for y in top...90 { labels[y * 100 + x] = 1 }
    }
    let subjects = try #require(Subjects(width: 100, height: 100, labels: labels))
    let path = try #require(subjects.route(for: 1, aspect: 1, goal: CGPoint(x: 0.465, y: 0.28)))
    #expect(path.points.first!.x > path.points.last!.x)
}

@Test func summitKeepsExactCoordinatesAtAnyZoom() throws {
    let goal = CGPoint(x: 0.8012, y: 0.2897)
    let path = try #require(
        Trail([CGPoint(x: 0.12, y: 0.62), CGPoint(x: 0.801, y: 0.29), goal], aspect: 1.5))
    #expect(path.points.last == goal)
}
