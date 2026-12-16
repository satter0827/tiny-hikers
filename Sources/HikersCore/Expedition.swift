import Foundation

public enum Mountain: String, CaseIterable, Sendable {
    case cat, pudding, ice

    public var trail: Trail {
        let end = self == .cat ? 755 : (self == .pudding ? 712 : 749)
        let ridge = route
        let points = stride(from: 75, through: end, by: 1).map {
            CGPoint(x: Double($0) / 1000, y: ridge.height(Double($0)) / 900)
        }
        return Trail(points, aspect: 1000.0 / 900)!
    }

    public var route: Route {
        switch self {
        case .cat:
            Route([
                (0, 580), (110, 468), (242, 429), (298, 397), (374, 314),
                (390, 310), (488, 395), (563, 378), (626, 382), (746, 246),
                (770, 240), (832, 453), (910, 595), (1000, 715),
            ])
        case .pudding:
            Route([
                (0, 710), (110, 684), (174, 620), (254, 410), (299, 367),
                (442, 344), (607, 345), (725, 364), (760, 397), (874, 678), (1000, 710),
            ])
        case .ice:
            Route([
                (0, 710), (116, 650), (214, 606), (382, 479), (528, 335),
                (620, 288), (692, 272), (742, 255), (782, 260), (878, 457), (1000, 691),
            ])
        }
    }
}

/// A monotone cubic ridge in the same 1000 × 900 coordinate space as the artwork.
public struct Route: Sendable {
    private let points: [(Double, Double)]

    public init(_ ridge: [(Double, Double)]) {
        precondition(ridge.count > 1 && zip(ridge, ridge.dropFirst()).allSatisfy { $0.0 < $1.0 })
        points = ridge
    }

    public func height(_ x: Double) -> Double {
        guard x > points[0].0 else { return points[0].1 }
        guard let end = points.firstIndex(where: { $0.0 >= x }) else { return points.last!.1 }
        func tangent(_ index: Int) -> Double {
            guard index > 0, index + 1 < points.count else { return 0 }
            let (a, b) = points[index - 1]
            let (c, d) = points[index]
            let (e, f) = points[index + 1]
            let left = (d - b) / (c - a)
            let right = (f - d) / (e - c)
            return left * right > 0 ? 2 * left * right / (left + right) : 0
        }
        let (x0, y0) = points[end - 1]
        let (x1, y1) = points[end]
        let t = (x - x0) / (x1 - x0)
        let slope = tangent(end - 1) * (1 - t) - tangent(end) * t
        return y0 + (y1 - y0) * t * t * (3 - 2 * t) + (x1 - x0) * t * (1 - t) * slope
    }
}

public enum Climber: Int, CaseIterable, Sendable {
    case leader, helper, rookie
}

public struct Pose: Sendable, Equatable {
    public let person: Climber
    public let distance, angle, scale: Double
    public let x, y, stride, lift, lean, gaze, reach, sit, wave, flag, lunch: Double
}

public struct Expedition: Sendable {
    public let trail: Trail
    public let performance: Performance
    private let rescueStop: Double
    private static let slipDistance = 58.0

    public init(trail: Trail, performance: Performance? = nil) {
        self.trail = trail
        self.performance = performance ?? trail.performance
        rescueStop = self.performance == .rescue ? Self.rescueLocation(on: trail) : 0
    }

    // Pick a slope under the rookie, not under the leader. Keep the original
    // timing when there are several equally legible places to slip.
    private static func rescueLocation(on trail: Trail) -> Double {
        let preferred = trail.length * 0.70
        let offset = Trail.spacing * 2 * trail.scale
        let slip = slipDistance * trail.scale
        func score(_ stop: Double) -> Double {
            let d = stop - offset
            let drop = trail.position(at: d - slip).y - trail.position(at: d).y
            return min(drop / slip, 0.85) - abs(stop - preferred) / trail.length
        }
        var best = preferred
        let earliest = max(offset + slip, trail.length * 0.46)
        for stop in stride(from: earliest, through: trail.length * 0.94, by: trail.length / 60) {
            if score(stop) > score(best) { best = stop }
        }
        return best
    }

    public init(_ mountain: Mountain) {
        self.init(
            trail: mountain.trail,
            performance: mountain == .cat ? .peaks : (mountain == .ice ? .rescue : .picnic))
    }

    /// Pure sampling permits random seeks, dropped frames and repeatable exports.
    public func poses(frame: Int) -> [Pose] {
        let time = Double(min(max(0, frame), Playback.photo)) / Double(Playback.fps)
        func ramp(_ start: Double, _ end: Double) -> Double {
            let t = min(1, max(0, (time - start) / (end - start)))
            return t * t * (3 - 2 * t)
        }
        return Climber.allCases.map { person in
            let i = Double(person.rawValue)
            let delay = i * 0.09
            var distance = 0.0
            var sit = 0.0
            var reach = 0.0
            var lunch = 0.0
            var lean = 0.0
            var gaze = 1.0
            var flag = 0.0
            var wave = 0.0
            var walking = 0.0
            let scale = trail.scale
            let gap = scale * Trail.spacing
            let start = (2 - i) * gap
            let finish = trail.length - i * gap
            func walk(_ from: Double, _ to: Double, _ a: Double, _ b: Double) -> Double {
                let t = ramp(a, b)
                walking += sin(.pi * t)
                return from + (to - from) * t
            }
            switch performance {
            case .peaks:
                let peak = (trail.firstPeak ?? trail.length * 0.47) - gap * i
                distance = walk(start, peak, 0.25 + delay, 2.8 + delay)
                distance += walk(peak, finish, 4.45 + delay, 6.45 + delay) - peak
                let notice = ramp(3.25 + delay, 3.65 + delay) - ramp(4.2, 4.6)
                lean = -0.24 * notice
                if person == .leader { flag = 0.7 * (ramp(2.8, 3.3) - ramp(3.8, 4.25)) }
                if person == .helper { wave = notice }
            case .picnic:
                distance = walk(start, finish - 25 * scale * i, 0.2 + delay, 3.9 + delay)
                sit = ramp(4.2 + delay, 4.65 + delay) - ramp(6.2, 6.62)
                if person == .rookie {
                    lunch = ramp(4.8, 5.16) - ramp(5.96, 6.28)
                    lean = -0.16 * lunch
                } else {
                    gaze -= 2 * (ramp(5.08, 5.35) - ramp(6.0, 6.4))
                }
            case .rescue:
                let stop = rescueStop - i * gap
                distance = walk(start, stop, 0.22 + delay, 2.85 + delay)
                let slip = ramp(3, 3.42) - ramp(4.02, 4.65)
                if person == .rookie {
                    distance -= Self.slipDistance * scale * slip
                    lean = -0.52 * slip
                    reach = ramp(3.2, 3.5) - ramp(4.32, 4.72)
                } else if person == .helper {
                    distance += walk(0, -73 * scale, 3.33, 3.98) + walk(0, 73 * scale, 4.02, 4.65)
                    gaze -= 2 * (ramp(3.05, 3.32) - ramp(4.94, 5.26))
                    reach = ramp(3.43, 3.83) - ramp(4.32, 4.72)
                }
                if person != .leader { sit = ramp(4.6, 4.83) - ramp(5.02, 5.33) }
                distance += walk(stop, finish, 5.22 + delay, 6.55 + delay) - stop
            }
            let pose = ramp(6.46, 6.94)
            if person == .leader { flag += pose } else { wave += pose }
            gaze *= 1 - pose
            let point = trail.position(at: distance)
            let angle = trail.direction(at: distance)
            let phase = (distance - start) * .pi / (scale * 23)
            let step = sin(phase) * walking * (1 - 0.28 * abs(sin(angle)))
            return Pose(
                person: person, distance: distance, angle: angle, scale: scale, x: point.x, y: point.y,
                stride: step,
                lift: 4 * abs(step), lean: lean + 0.12 * walking, gaze: gaze,
                reach: reach, sit: sit, wave: wave, flag: flag, lunch: lunch)
        }
    }
}
