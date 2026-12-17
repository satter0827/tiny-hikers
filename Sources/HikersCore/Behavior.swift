import CoreGraphics
import Foundation

enum Camp {
    static let radius = 175.0
    static let step = 65.0
    static let entry = 0.56
}

extension Simulation {
    static let arrivalDistance = 5.0

    // Reserve a little space on either side of each person. Compress only when
    // the whole group cannot fit, and keep the boots on the original contour.
    mutating func spreadOut(on ground: [Ridge], maxShift: Double = .infinity) {
        let people = actors.indices.filter { actors[$0].kind.person && actors[$0].floor != nil }
        guard people.count > 1 else { return }
        let groups = Dictionary(grouping: people, by: { actors[$0].floor! })
        for (f, group) in groups where group.count > 1 {
            let r = ground[f]
            let order = group.sorted { actors[$0].position.x < actors[$1].position.x }
            let gap = min(40, r.width / Double(order.count - 1))
            var lower = r.left
            for (rank, i) in order.enumerated() {
                let x = actors[i].position.x
                let upper = r.right - gap * Double(order.count - 1 - rank)
                let desired = x.bounded(lower, upper)
                let correction = (desired - x).bounded(-maxShift, maxShift)
                if abs(correction) > 0.01 { actors[i].position = r.at(x + correction) }
                lower = desired + gap
            }
        }
    }

    private mutating func choose(_ a: inout Actor, on floor: Int, _ ground: [Ridge]) {
        let path = ground[floor]
        let dice = random()
        let available = actors.filter {
            guard $0.id != a.lastTarget, interested(a, in: $0), let site = $0.playSite(on: ground) else {
                return false
            }
            return ground.canWalk(from: floor, to: site.index)
        }
        if a.kind == .yellow, dice < 0.55,
            let friend = actors.first(where: {
                $0.action == .dangling && $0.kind.person && $0.position.distance(to: a.position) < 155
            })
        {
            a.facing = a.position.x < friend.position.x ? 1 : -1
            a.action = .wave; a.wait = 0.7
        } else if dice < 0.54 + a.enthusiasm * 0.12, !available.isEmpty {
            let index = pick(Array(available.indices)) {
                let item = available[$0]
                return a.preference(for: item.kind) * a.interest(at: item.position)
            }!
            a.target = available[index].id
        } else if dice < (available.isEmpty ? 0.28 : 0.70) {
            a.lastTarget = nil
            a.action = a.kind == .green || random() < 0.35 - a.enthusiasm * 0.2 ? .sleep : .wave
            a.wait = 0.7 + random() * 1.9
        } else if dice < (available.isEmpty ? 0.40 : 0.76) && a.cooldown == 0 {
            hop(&a, along: path, speed: 95, lift: 225)
        } else if a.kind == .yellow,
            let other = actors.first(where: { $0.kind.person && $0.id != a.id && $0.action == .sleep })
        {
            a.goal = path.at(other.position.x + 37)
        } else {
            a.lastTarget = nil
            if let camp = actors.first(where: {
                $0.kind == .tent && $0.settled && $0.floor == floor
                    && $0.position.distance(to: a.position) < Camp.radius
            }), dice < 0.9 {
                a.goal = path.at(camp.position.x + (random() * 2 - 1) * Camp.step)
            } else {
                a.goal = path.at(path.left + random() * path.width)
            }
        }
    }

    // A spontaneous hop needs room to land. User throws and trampolines stay unrestricted.
    private mutating func hop(
        _ a: inout Actor, along path: Ridge, speed: Double, lift: Double, passing: Bool = false
    ) {
        let room = a.facing > 0 ? path.right - a.position.x : a.position.x - path.left
        let flight = 2 * lift / Self.gravity
        let travel = min(speed * flight, max(0, room - 5))
        let landing = path.at(a.position.x + a.facing * travel)
        let safe =
            abs(landing.y - a.position.y) <= 12
            && a.position.y > lift * lift / (2 * Self.gravity) + a.kind.height
        if passing && (!safe || travel < 70) {
            makeWay(&a, on: path)
            return
        }
        a.launch(CGPoint(x: safe ? a.facing * travel / flight : 0, y: -lift), continuing: true)
        a.cooldown = 1.3
    }

    private mutating func makeWay(_ a: inout Actor, on path: Ridge) {
        a.responding = false
        a.action = .wave
        a.wait = 0.45 + random() * 0.6
        a.lastTarget = a.target
        a.goal = path.at(a.position.x - a.facing * 55)
        a.target = nil
    }

    private func greet(_ a: inout Actor) {
        let following = actors.contains { $0.responding && $0.id != a.id }
        a.responding = false; a.goal = nil; a.action = .wave
        a.wait = following ? Signal.waitForFriends : Signal.greeting
    }

    mutating func walk(_ a: inout Actor, on f: Int, _ ground: [Ridge]) {
        let path = ground[f]
        a.peeking = false
        if a.target == nil && a.goal == nil { choose(&a, on: f, ground) }
        guard a.floor != nil, a.wait <= 0 else { return }
        let item = actors.firstIndex { $0.id == a.target }
        guard
            let destination = item.flatMap({ actors[$0].playSite(on: ground) })
                ?? a.goal.flatMap(ground.nearest)
        else {
            a.target = nil; a.wait = 0.25; return
        }
        let next: CGPoint
        if f != destination.index {
            if a.responding, let lip = ground.descent(from: f, to: destination) {
                next = lip
                if abs(a.position.x - lip.x) <= 2 {
                    a.position = lip.offset(0, 1)
                    a.launch(.zero, continuing: true)
                    return
                }
            } else if let leg = ground.departure(from: f, toward: destination.index) {
                next = leg.start
                if a.position.distance(to: next) < 3 {
                    cross(&a, leg, ground)
                    return
                }
            } else if a.responding {
                next = path.at(destination.point.x < (path.left + path.right) / 2 ? path.left : path.right)
                if abs(a.position.x - next.x) < 4 {
                    a.peeking = true; a.responding = false; a.action = .idle; a.wait = 1.3; a.goal = nil
                    return
                }
            } else {
                a.lastTarget = a.target; a.target = nil; a.goal = path.at(path.left + random() * path.width)
                return
            }
        } else {
            next = destination.point
            if abs(a.position.x - next.x) < Self.arrivalDistance {
                a.goal = nil; a.lastTarget = a.target; a.target = nil; a.wait = 0.32; a.action = .idle
                if a.responding { greet(&a) }
                if let item, a.grace <= 0 { use(&a, item) }
                return
            }
        }
        a.facing = next.x > a.position.x ? 1 : -1
        let slope = path.slope(a.position.x)
        let speed = a.pace * (1 + a.enthusiasm * 0.16) * (a.target == nil ? 1 : 1.45)
        let dx = min(abs(next.x - a.position.x), speed * Self.dt / hypot(1, slope))
        let candidate = path.at(a.position.x + a.facing * dx)
        if let obstacle,
            candidate.distance(to: obstacle) < 28
                && candidate.distance(to: obstacle) < a.position.distance(to: obstacle)
        {
            a.action = .wave; a.wait = 0.5; a.effect = 0.35
            a.responding = false; a.target = nil; a.goal = path.at(a.position.x - a.facing * 70)
            return
        }
        if a.cooldown == 0,
            let pad = actors.firstIndex(where: {
                $0.kind == .spring && $0.floor == f && $0.position.distance(to: candidate) < 16
            })
        {
            bounce(&a, pad); return
        }
        if let other = actors.first(where: {
            $0.kind.person && $0.floor == f && $0.id != a.id
                && ($0.position.x - a.position.x) * a.facing > 0 && abs($0.position.x - candidate.x) < 41
        }) {
            if a.responding {
                if f != destination.index,
                    let velocity = ground.dropVelocity(from: a.position, to: destination)
                {
                    a.position.y += 1
                    a.launch(velocity, continuing: true)
                    return
                }
                if other.responding && other.facing == a.facing { a.action = .idle; return }
                if other.position.distance(to: next) < 38 {
                    greet(&a)
                    return
                }
                // Wait for the next chance to hop past a slower walker.
                if a.cooldown > 0 { a.action = .idle; return }
            }
            if a.cooldown > 0 || other.position.distance(to: next) < 35 {
                makeWay(&a, on: path)
                return
            }
            if other.action != .walk || other.id < a.id {
                hop(&a, along: path, speed: 130, lift: 280, passing: true)
                return
            }
        }
        a.position = candidate; a.action = .walk
        if (tick + a.id * 4) % 22 == 0 { emit(f >= paths.count ? .wood : .step, a) }
    }

    private func cross(_ a: inout Actor, _ leg: (start: CGPoint, end: CGPoint, index: Int), _ ground: [Ridge])
    {
        let crossing = leg.start.distance(to: leg.end) < 4
        Trace.current?.record(
            .supportChanged, reason: crossing ? .contact : .jump,
            Evidence(tick: tick, actor: a.id, previousFloor: a.floor, floor: leg.index))
        if crossing {
            a.floor = leg.index; a.position = leg.end
        } else {
            // Land just past the lip. Gravity is applied before each position update.
            let landing = ground[leg.index].at(
                leg.end.x + (leg.end.x > leg.start.x ? 3 : -3))
            func timeFromCeiling(_ y: Double) -> Double {
                sqrt(2 * max(0, y - a.kind.height) / Self.gravity)
            }
            let clearance = timeFromCeiling(a.position.y) + timeFromCeiling(landing.y)
            let duration = (clearance / Self.dt).rounded(.down).bounded(1, 32) * Self.dt
            let speed = CGPoint(
                x: (landing.x - a.position.x) / duration,
                y: (landing.y - a.position.y) / duration - Self.gravity * (duration + Self.dt) / 2)
            a.launch(speed, continuing: true)
        }
    }

    mutating func leaveTent(_ a: inout Actor) {
        defer { a.doorway = nil }
        guard let door = a.doorway,
            actors.contains(where: {
                $0.id == door && $0.settled && $0.floor == a.floor
                    && $0.position.distance(to: a.position) < Play.arm
            })
        else { return }
        let exits = actors.indices.filter {
            actors[$0].kind == .tent && actors[$0].settled && actors[$0].id != door
        }
        guard let index = pick(exits, weight: { _ in 1 }), let floor = actors[index].floor else { return }
        let tent = actors[index]
        a.land(Ground(index: floor, point: tent.position))
        a.lastTarget = tent.id; a.wait = 0.62; a.action = .wave; a.effect = 0.42
        a.goal = floors[floor].at(tent.position.x + a.facing * Camp.step)
        actors[index].effect = 0.42
    }

    private mutating func use(_ a: inout Actor, _ i: Int) {
        a.effect = 0.45
        switch actors[i].kind {
        case .ball, .rice:
            claim(i, by: &a)
        case .spring: bounce(&a, i)
        case .seesaw:
            let rider = actors.first { $0.support == actors[i].id && $0.kind.person }
            let side = rider.map { $0.length > 0 ? -1.0 : 1.0 } ?? a.facing
            let x = actors[i].position.x + side * Play.arm * 0.75
            onBoard(&a, i, hitX: x, impact: 0)
            a.peeking = rider != nil
        case .rope:
            if actors[i].length > 65 {
                a.launch(.zero)
                emit(.rope, a)
                a.support = actors[i].id; a.rideTime = -0.8
                actors[i].turn = a.facing * 2.4
            }
        case .tent:
            if actors.contains(where: { $0.action == .sleep && $0.position.distance(to: a.position) < 25 }) {
                a.goal = floors[a.floor!].at(a.position.x - a.facing * 47); a.action = .wave
            } else {
                a.action = .sleep
                if actors.contains(where: { $0.kind == .tent && $0.settled && $0.id != actors[i].id }) {
                    a.doorway = actors[i].id; a.wait = Camp.entry
                    actors[i].effect = Camp.entry
                } else {
                    a.wait = 2 + random() * 2
                }
            }
        default: a.action = .wave; a.wait = 1.3
        }
    }
}

extension Actor {
    func playSite(on ground: [Ridge]) -> Ground? {
        guard !kind.person, available else { return nil }
        if span != nil { return ground.nearest(position) }
        guard let floor, support == nil else { return nil }
        return Ground(index: floor, point: position)
    }
}

/// Search from the destination. Only adjacent edges within jumping distance and
/// actual bridge anchors can transfer a walker to another ridge.
extension Array where Element == Ridge {
    func canWalk(from origin: Int, to destination: Int) -> Bool {
        origin == destination || departure(from: origin, toward: destination) != nil
    }

    func departure(from origin: Int, toward goal: Int) -> (start: CGPoint, end: CGPoint, index: Int)? {
        var queue = [goal], visited: Set<Int> = [goal], cursor = 0
        while cursor < queue.count {
            let i = queue[cursor]; cursor += 1
            let b = self[i]
            for j in indices where !visited.contains(j) {
                let a = self[j]
                let links = [a.left, a.right, b.left, b.right].map { (a.at($0), b.at($0)) }
                guard let pair = links.min(by: { $0.0.distance(to: $0.1) < $1.0.distance(to: $1.1) }) else {
                    continue
                }
                let d = pair.0.distance(to: pair.1)
                guard d < 4 || (d <= 76 && (a.right < b.left || a.left > b.right)) else { continue }
                if j == origin { return (pair.0, pair.1, i) }
                visited.insert(j); queue.append(j)
            }
        }
        return nil
    }
}
