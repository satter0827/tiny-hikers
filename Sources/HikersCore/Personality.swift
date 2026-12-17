import Foundation

/// Sample in screen points so that zooming the photo never changes a gesture's meaning.
public struct TouchTrace {
    private static let window = 0.075
    private var recent: [(point: CGPoint, time: Double)] = []
    private static let noise = 6.0
    private static let strokeRange = 48.0...480.0
    private static let returnRatio = 0.45
    private var path: [(point: CGPoint, time: Double, length: Double)] = []
    private var distance = 0.0
    private var duration = 0.0

    public init() {}

    public mutating func sample(_ point: CGPoint, at time: Double) {
        recent.append((point, time))
        while recent.count > 1 && recent[1].time <= time - Self.window { recent.removeFirst() }
        guard let last = path.last else {
            path.append((point, time, 0))
            return
        }
        let step = point.distance(to: last.point)
        guard step >= Self.noise else { return }
        let length = last.length + step
        while let first = path.first, length - first.length > Self.strokeRange.upperBound {
            path.removeFirst()
        }
        // Find the shortest local return or loop, regardless of the direction of travel.
        for earlier in path.reversed() {
            let travel = length - earlier.length
            if travel >= Self.strokeRange.lowerBound,
                point.distance(to: earlier.point) <= Self.returnRatio * travel
            {
                distance += travel
                duration += time - earlier.time
                path.removeAll(keepingCapacity: true)
                break
            }
        }
        path.append((point, time, length))
    }

    public func velocity(scale: Double) -> CGPoint {
        guard let first = recent.first, let end = recent.last, end.time > first.time else { return .zero }
        // Interpolate the leading edge of the window, including a pause before lift-off.
        let dt = min(end.time - first.time, Self.window)
        let second = recent[1]
        let fraction = (end.time - dt - first.time) / max(0.001, second.time - first.time)
        let start = first.point.offset(
            (second.point.x - first.point.x) * fraction, (second.point.y - first.point.y) * fraction)
        let divisor = max(1.0 / 60, dt) * scale
        return CGPoint(x: (end.point.x - start.x) / divisor, y: (end.point.y - start.y) / divisor)
    }

    public var feeling: Double {
        guard duration >= 0.22 else { return 0 }
        let energy = ((distance / duration - 300) / 190).bounded(-1, 1)
        return energy * ((distance - 32) / 90).bounded(0, 1)
    }
}

public enum Ornament: Int, CaseIterable, Sendable {
    case pom, sprout, feather, leaves, ribbon, goggles
}

public struct Personality: Codable, Equatable, Sendable {
    var slot = 0
    public var ornament: Ornament { Ornament(rawValue: slot % Ornament.allCases.count) ?? .pom }
    public var stitched: Bool { slot >= Ornament.allCases.count }
    public private(set) var disposition = 0.0
    public internal(set) var mood = 0.0
    public var warmth: Double { (disposition + mood * 0.65).bounded(-1, 1) }
    var valid: Bool { (0..<Simulation.peopleLimit).contains(slot) && abs(disposition) <= 1 && abs(mood) <= 1 }
    mutating func feel(_ touch: Double, newborn: Bool = false) {
        guard touch != 0 else { return }
        mood = touch.bounded(-1, 1)
        disposition += (mood - disposition) * (newborn ? 0.32 : 0.085)
    }
}

extension Actor {
    var keen: Bool { action == .snack || (action == .sleep && wait > 0) }
    var enthusiasm: Double { personality.warmth + (personality.ornament == .sprout ? -0.22 : 0) }
    private var warmthForTaste: Double {
        kind == .green ? -enthusiasm : enthusiasm
    }
    func preference(for item: Kind) -> Double {
        switch (kind, item) {
        case (.green, .rice), (.green, .tent), (.red, .spring), (.red, .rope), (.yellow, .ball),
            (.yellow, .seesaw):
            3.5 + warmthForTaste
        default: 1
        }
    }
    func interest(at point: CGPoint) -> Double {
        (1.5 + enthusiasm) / (1 + position.distance(to: point) / 115)
    }
}

extension Simulation {
    func freeSlot(for kind: Kind, reserving saved: Actor? = nil) -> Int {
        let taken = Set(actors.lazy.filter { $0.kind == kind }.map { $0.personality.slot })
        let reserved = saved?.kind == kind ? saved?.personality.slot : nil
        return (0..<Self.peopleLimit).first { !taken.contains($0) && $0 != reserved } ?? reserved ?? 0
    }
    mutating func pick(_ choices: [Int], weight: (Int) -> Double) -> Int? {
        guard !choices.isEmpty else { return nil }
        let weights = choices.map(weight)
        var draw = random() * weights.reduce(0, +)
        for (i, w) in zip(choices, weights) {
            draw -= w
            if draw <= 0 { return i }
        }
        return choices.last
    }

    func interested(_ person: Actor, in item: Actor) -> Bool {
        guard !item.kind.person else { return false }
        if item.kind == .tent
            && (person.position.distance(to: item.position) > Camp.radius
                || actors.contains(where: { $0.doorway == item.id }))
        {
            return false
        }
        let count = actors.lazy.filter { $0.target == item.id || $0.support == item.id }.count
        if item.kind.loose && person.position.distance(to: item.position) > Possession.reach { return false }
        return count < (item.kind == .tent ? 1 : 2)
    }

    mutating func attract(to item: Actor, excluding: Int? = nil) {
        let ground = floors
        guard let site = item.playSite(on: ground) else { return }
        let candidates = actors.indices.filter {
            let a = actors[$0]
            guard a.kind.person, a.id != excluding, interested(a, in: item), a.settled, !a.keen,
                !a.responding,
                a.lastTarget != item.id, let floor = a.floor
            else { return false }
            return ground.canWalk(from: floor, to: site.index)
        }
        let people = actors
        if let i = pick(
            candidates,
            weight: {
                let a = people[$0]
                return a.interest(at: item.position) * a.preference(for: item.kind)
            })
        {
            actors[i].target = item.id; actors[i].goal = nil; actors[i].wait = 0
        }
    }
}
