import Foundation
import CoreGraphics

public enum ReturnStyle: String, Codable, Sendable {
    case chute, climb, balloons, tent, rescue, rebound, souvenir
}

public struct Homecoming: Codable, Equatable, Sendable {
    public let style: ReturnStyle
    public let groupSlot: Int?
    public let start: CGPoint
    public internal(set) var end: Ground
    public let host: Int?
    public let gift: Kind?
    public var elapsed: Int
    public let duration: Int
    public var progress: Double { Double(elapsed) / Double(duration) }
}

public enum Peril: Codable, Equatable, Sendable {
    case balancing(Ground, Int)
    case hanging(Ground, Int)
    case absent(Int)
    case returning(Homecoming)

    func remapping(_ retained: [Int?]) -> Peril? {
        func remap(_ g: Ground) -> Ground? {
            retained[g.index].map { Ground(index: $0, point: g.point) }
        }
        switch self {
        case .balancing(let g, let t): return remap(g).map { .balancing($0, t) }
        case .hanging(let g, let t): return remap(g).map { .hanging($0, t) }
        case .absent: return self
        case .returning(var trip):
            guard let end = remap(trip.end) else { return nil }
            trip.end = end
            return .returning(trip)
        }
    }
}

struct LostGear: Codable, Sendable {
    let kind: Kind
    let tick: Int
}

extension Actor {
    func validMotion(in game: Simulation) -> Bool {
        func valid(_ g: Ground) -> Bool {
            game.paths.indices.contains(g.index)
                && game.paths[g.index].at(g.point.x).distance(to: g.point) < 0.01
        }
        if let support {
            guard let gear = game.actors.first(where: { $0.id == support && $0.settled }),
                (gear.kind == .seesaw && abs(length) <= Play.arm
                    || gear.kind == .rope && (0...gear.length).contains(length)),
                kind.person || kind.loose, floor == nil, peril == nil
            else { return false }
        }
        if let tether {
            guard
                kind == .balloon
                    && game.actors.contains(where: { $0.id == tether && $0.kind.person && $0.visible })
            else { return false }
        }
        guard peril == nil || (kind.person && floor == nil), abs(length) <= game.size.height,
            abs(angle) < 10000, abs(turn) < 1000, abs(velocity.y) < 50000, abs(velocity.x) < 50000
        else { return false }
        switch peril {
        case .absent(let t): return (0...Play.deadline).contains(t)
        case .balancing(let g, let t), .hanging(let g, let t):
            return valid(g) && (0...Play.deadline).contains(t)
        case .returning(let trip):
            return valid(trip.end) && (1...Play.deadline).contains(trip.duration)
                && (0...trip.duration).contains(trip.elapsed) && trip.gift?.person != true
                && trip.gift != .bridge
        case nil: return true
        }
    }
}

extension Simulation {
    /// Only an actual near miss can catch a ledge. Normal walking stays on the path.
    mutating func catchEdge(_ a: inout Actor, from old: CGPoint) {
        guard a.kind.person, a.cooldown <= 0, a.velocity.y > 0, a.velocity.y < 490, abs(a.velocity.x) < 210
        else { return }
        for (i, path) in paths.enumerated() {
            let right = a.position.x > path.right
            guard right || a.position.x < path.left else { continue }
            let edge = path.at(right ? path.right : path.left)
            guard abs(edge.x - a.position.x) <= 16, edge.y >= old.y, edge.y < a.position.y,
                edge.y + Kind.red.height < size.height,
                shadow(below: a.position).map({ $0.y - edge.y > Kind.red.height }) ?? true
            else { continue }
            let foot = Ground(index: i, point: edge)
            a.facing = right ? -1 : 1
            a.position = edge; a.velocity = .zero; a.angle = 0
            a.peril = .balancing(foot, Int(18 + random() * 30))
            a.goal = nil; a.target = nil
            return
        }
    }

    mutating func disappear(_ a: inout Actor) {
        Trace.current?.record(.fell, reason: .outOfBounds, Evidence(tick: tick, actor: a.id))
        disconnect(a.id)
        a.launch(.zero)
        a.angle = 0
        a.peril = .absent(Int(48 + random() * 72))
        a.grace = 0
    }

    mutating func prepareGroup() {
        let team = actors.filter(\.kind.person)
        guard team.count > 1 else { groupReturn = nil; return }
        guard team.allSatisfy({ !$0.visible }) else {
            if !team.contains(where: { !$0.visible }) { groupReturn = nil }
            return
        }
        guard groupReturn == nil else { return }
        let styles: [ReturnStyle] = [.climb, .chute, .balloons]
        groupReturn = styles[Int(random() * Double(styles.count))]

        var rank = 0
        for i in actors.indices where actors[i].kind.person {
            actors[i].peril = .absent(66 + rank * 3)
            rank += 1
        }
    }

    mutating func updatePeril(_ a: inout Actor) {
        switch a.peril {
        case .balancing(let foot, let remaining):
            a.angle = sin(Double(remaining) * 0.5) * 0.26
            if remaining > 0 {
                a.peril = .balancing(foot, remaining - 1)
            } else if random() < 0.22 {
                finishReturn(&a, at: foot)
            } else {
                a.angle = 0
                a.peril = .hanging(foot, Int(60 + random() * 90))
                let candidates = actors.indices.filter {
                    let helper = actors[$0]
                    return helper.kind.person && helper.settled && helper.floor == foot.index && !helper.keen
                        && !helper.responding
                }
                let people = actors
                if let i = pick(
                    candidates,
                    weight: {
                        people[$0].interest(at: foot.point) * (people[$0].kind == .yellow ? 3 : 1)
                    })
                {
                    actors[i].target = nil; actors[i].goal = foot.point; actors[i].wait = 0
                }
            }
        case .hanging(let foot, let remaining):
            let below = foot.point.offset(-a.facing * 9, a.kind.height * 0.82)
            a.position = a.position.offset((below.x - a.position.x) * 0.28, (below.y - a.position.y) * 0.28)
            a.angle = a.facing * 0.2
            let helper = rescuer(at: foot)
            if remaining <= 0 || (helper != nil && remaining < 50) {
                if helper != nil || random() < 0.28 {
                    if let helper { actors[helper].action = .wave; actors[helper].wait = 0.54 }
                    beginReturn(&a, style: .climb, end: foot, start: a.position, frames: 28)
                } else {
                    a.launch(CGPoint(x: -a.facing * 44, y: 36)); a.cooldown = 0.4
                }
            } else {
                a.peril = .hanging(foot, remaining - 1)
            }
        case .absent(let remaining):
            if remaining > 1 { a.peril = .absent(remaining - 1) } else { planReturn(&a) }
        case .returning(var trip):
            if let id = trip.host,
                !actors.contains(where: {
                    $0.id == id && $0.settled && $0.position.distance(to: trip.end.point) < 45
                })
            {
                beginReturn(&a, style: .climb, end: trip.end, start: a.position, frames: 42)
                return
            }
            if trip.style == .rescue, let helper = actors.first(where: { $0.id == trip.host }),
                let index = helper.floor
            {
                trip.end = Ground(index: index, point: helper.position)
            }
            trip.elapsed += 1
            let t = min(1, trip.progress)
            let u = trip.style == .tent ? t * t : t
            let destination = trip.end.point
            var point = trip.start.offset(
                (destination.x - trip.start.x) * u, (destination.y - trip.start.y) * u)
            switch trip.style {
            case .rebound: point.y -= sin(t * .pi) * max(0, size.height * 0.48 + destination.y * 0.35)
            case .chute, .balloons: point.x += 14 * sin(2 * .pi * t)
            case .tent:
                point.y -= 26 * sin(.pi * t)
                point.x += sin(.pi * t) * 24
            case .climb where trip.groupSlot != nil:
                let lip = size.height * 0.84 - Double((trip.groupSlot ?? 0) / 6) * 60
                let rise = (t / 0.18).bounded(0, 1)
                let climb = ((t - 0.36) / 0.64).bounded(0, 1)
                point = CGPoint(
                    x: trip.start.x + (destination.x - trip.start.x) * climb,
                    y: trip.start.y + (lip - trip.start.y) * rise + (destination.y - lip) * climb)
            default: break
            }
            a.position = point
            a.peril = .returning(trip)
            if trip.elapsed >= trip.duration {
                finishReturn(&a, at: trip.end)
            }
        case nil: break
        }
    }

    private func rescuer(at g: Ground) -> Int? {
        actors.indices.first {
            actors[$0].kind.person && actors[$0].settled && actors[$0].floor == g.index
                && actors[$0].position.distance(to: g.point) < 54
        }
    }

    private mutating func finishReturn(_ a: inout Actor, at end: Ground) {
        if case .returning(let trip) = a.peril {
            Trace.current?.record(
                .returned, .notice,
                Evidence(tick: tick, actor: a.id, floor: end.index, returnStyle: trip.style))
        } else {
            Trace.current?.record(
                .landed, reason: .contact, Evidence(tick: tick, actor: a.id, floor: end.index))
        }
        a.land(end)
        a.grace = 1.5; a.cooldown = 1.5; a.effect = 0.4; a.wait = 0.35
        a.action = .wave
    }

    private func beginReturn(
        _ a: inout Actor, style: ReturnStyle, end: Ground, start: CGPoint, frames: Int, host: Int? = nil,
        gift: Kind? = nil, slot: Int? = nil
    ) {
        Trace.current?.record(
            .returnStarted,
            Evidence(tick: tick, actor: a.id, related: host, floor: end.index, returnStyle: style))
        a.position = start; a.angle = 0; a.lastReturn = style
        a.peril = .returning(
            Homecoming(
                style: style, groupSlot: slot, start: start, end: end, host: host, gift: gift, elapsed: 0,
                duration: frames))
    }

    // Reserve separate arrival points for climbers who are still in the air.
    private mutating func destination() -> Ground {
        let occupied = actors.compactMap { actor -> CGPoint? in
            if case .returning(let trip) = actor.peril { return trip.end.point }
            if actor.settled && (actor.kind.person || actor.kind == .spring || actor.kind == .seesaw) {
                return actor.position
            }
            return nil
        }
        var best = Ground(index: 0, point: paths[0].at(paths[0].left))
        var clearance = -1.0
        for (i, path) in paths.enumerated() {
            let slots = Int((path.width / 42).bounded(1, 12))
            for j in 0..<slots {
                let p = path.at(path.left + path.width * (Double(j) + 0.5) / Double(slots))
                let score = min(100, occupied.map { $0.distance(to: p) }.min() ?? 100) + random() * 10
                if score > clearance { best = Ground(index: i, point: p); clearance = score }
            }
        }
        return best
    }

    private mutating func planReturn(_ a: inout Actor) {
        var choices: [ReturnStyle] = [.chute, .chute, .climb, .balloons, .rebound]
        let tent = actors.first { $0.kind == .tent && $0.settled && $0.floor! < paths.count }
        let helper = actors.firstIndex {
            $0.kind.person && $0.settled && $0.floor! < paths.count && $0.wait < 1
        }
        if tent != nil { choices += [.tent, .tent, .tent] }
        if helper != nil { choices += [.rescue, .rescue] }
        if actors.contains(where: { $0.kind == .balloon }) { choices += [.balloons, .balloons] }
        if let lost, canAdd(lost.kind) {
            choices += Array(
                repeating: lost.kind == .spring ? .rebound : lost.kind == .balloon ? .balloons : .souvenir,
                count: 8)
        }
        choices.removeAll { $0 == a.lastReturn }
        let style = groupReturn ?? choices[Int(random() * Double(choices.count))]
        var end = destination()
        var slot: Int?
        var host: Int?
        var gift: Kind?
        if style == .tent, let tent {
            end = Ground(index: tent.floor!, point: tent.position); host = tent.id
        } else if style == .rescue, let helper {
            end = Ground(index: actors[helper].floor!, point: actors[helper].position);
            host = actors[helper].id
            actors[helper].action = .wave; actors[helper].wait = 3.2
        } else if style == .souvenir {
            gift = lost?.kind; lost = nil
        } else if (style == .rebound && lost?.kind == .spring)
            || (style == .balloons && lost?.kind == .balloon)
        {
            lost = nil
        }
        var start = CGPoint(x: end.point.x, y: size.height + a.kind.height)
        if groupReturn != nil {
            let rank = actors.prefix(while: { $0.id != a.id }).filter(\.kind.person).count
            let count = min(6, population - rank / 6 * 6)
            slot = rank
            start.x = size.width * (Double(rank % 6) + 0.5) / Double(count)
        }
        if style == .chute { start.y = 0 }
        if style == .tent {
            start = end.point.offset(-10, 0)
            if let index = actors.firstIndex(where: { $0.id == host }) { actors[index].effect = 0.75 }
        }
        if style == .climb && groupReturn == nil {
            start.x = end.point.x < size.width / 2 ? -20 : size.width + 20;
            start.y = min(size.height, end.point.y + 168)
        }
        beginReturn(
            &a, style: style, end: end, start: start, frames: style == .tent ? 50 : 124, host: host,
            gift: gift, slot: slot)
    }
}
