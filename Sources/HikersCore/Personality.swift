import Foundation

/// Sample in screen points so that zooming the photo never changes a gesture's meaning.
public struct TouchTrace {
    private static let window = 0.075
    private static let noise = 6.0
    private var recent: [(point: CGPoint, time: Double)] = []
    private var origin: CGPoint?
    private var last = CGPoint.zero
    private var length = 0.0
    private var began = 0.0
    private var duration = 0.0

    public init() {}

    public mutating func sample(_ point: CGPoint, at time: Double) {
        if origin == nil { origin = point; last = point; began = time }
        let delta = point.distance(to: last)
        if delta >= Self.noise {
            length += delta
            duration = time - began
            last = point
        }
        recent.append((point, time))
        while recent.count > 1 && recent[1].time <= time - Self.window { recent.removeFirst() }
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
        guard let origin, duration >= 0.22 else { return 0 }
        let backtrack = length - origin.distance(to: last)
        guard backtrack > 32 else { return 0 }
        let energy = ((length / duration - 300) / 190).bounded(-1, 1)
        return energy * ((backtrack - 32) / 90).bounded(0, 1)
    }
}

public enum Ornament: Int, CaseIterable, Sendable {
    case pom, sprout, feather, leaves, ribbon, goggles
    public var name: String {
        switch self {
        case .pom: "ぼんぼり"
        case .sprout: "若葉"
        case .feather: "羽根"
        case .leaves: "ふた葉"
        case .ribbon: "リボン"
        case .goggles: "ゴーグル"
        }
    }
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

    mutating func attract(id: Int, excluding: Int? = nil) {
        guard let item = actors.first(where: { $0.id == id }), item.kind != .balloon else { return }
        let candidates = actors.indices.filter {
            let a = actors[$0]
            return a.kind.person && a.id != excluding && a.settled && !a.keen && !a.responding
                && a.lastTarget != id
        }
        let people = actors
        if let i = pick(
            candidates,
            weight: {
                let a = people[$0]
                return a.interest(at: item.position) * a.preference(for: item.kind)
            })
        {
            actors[i].target = id; actors[i].goal = nil; actors[i].wait = 0
        }
    }
}
