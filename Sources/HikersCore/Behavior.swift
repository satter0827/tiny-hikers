import CoreGraphics
import Foundation

extension Simulation {
    public mutating func step() {
        tick += 1
        impact = pendingImpact == true
        pendingImpact = nil
        let ground = floors
        for i in actors.indices where !actors[i].kind.person && actors[i].kind.loose {
            var a = actors[i]
            if let owner = a.carriedBy {
                if !actors.contains(where: { $0.id == owner && $0.action == .snack }) {
                    a.launch(CGPoint(x: random() * 200 - 100, y: -160))
                }
            } else if a.action != .dangling {
                if let f = a.floor {
                    let r = ground[f]
                    a.velocity.x = (a.velocity.x + r.slope(a.position.x).bounded(-2, 2) * 4) * 0.95
                    a.position = r.at(a.position.x + a.velocity.x * Self.dt)
                    a.angle += a.velocity.x * Self.dt / 16
                    if a.position.x == r.left || a.position.x == r.right { a.velocity.x *= -0.5 }
                } else {
                    fly(&a, ground)
                }
            }
            actors[i] = a
        }
        for i in actors.indices {
            actors[i].effect = max(0, actors[i].effect - Self.dt)
            guard actors[i].kind.person, actors[i].action != .dangling else { continue }
            var a = actors[i]
            a.cooldown = max(0, a.cooldown - Self.dt)
            if let f = a.floor {
                if a.wait > 0 { a.wait -= Self.dt } else { walk(&a, on: f, ground) }
            } else {
                fly(&a, ground)
            }
            actors[i] = a
        }
        spreadOut(on: ground, maxShift: 2)
        for i in actors.indices where actors[i].carriedBy != nil {
            if let owner = actors.first(where: { $0.id == actors[i].carriedBy }) {
                actors[i].position = owner.position.offset(owner.facing * 22, -9)
            }
        }
    }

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

    private mutating func fly(_ a: inout Actor, _ ground: [Ridge]) {
        let old = a.position
        a.velocity.y += Self.gravity * Self.dt
        a.position = old.offset(a.velocity.x * Self.dt, a.velocity.y * Self.dt)
        let margin: Double = a.kind.person ? 43 : 20
        if a.position.x < margin || a.position.x > size.width - margin {
            a.position.x = a.position.x.bounded(margin, size.width - margin)
            if (a.position.x - size.width / 2) * a.velocity.x > 0 { a.velocity.x *= -0.64 }
        }
        if a.position.y < a.kind.height {
            a.position.y = a.kind.height
            a.velocity.y = max(0, a.velocity.y)
        }
        a.angle += a.velocity.x * Self.dt / (a.kind.person ? 38 : 15)
        if let foot = ground.landing(from: old, to: a.position) {
            let speed = a.velocity
            a.land(foot, continuing: true)
            Trace.current?.record(
                .landed, reason: .contact, Evidence(tick: tick, actor: a.id, floor: foot.index))
            if let pad = actors.firstIndex(where: {
                $0.kind == .spring && $0.floor == foot.index && $0.position.distance(to: foot.point) < 27
            }) {
                bounce(&a, pad)
            } else if a.kind.loose {
                a.velocity.x = speed.x * 0.72
                if speed.y > 110 {
                    a.launch(CGPoint(x: a.velocity.x, y: -speed.y * (a.kind == .ball ? 0.73 : 0.34)))
                }
            } else {
                a.effect = 0.18
                if speed.y > 260 {
                    impact = true
                    for i in actors.indices
                    where actors[i].floor == foot.index && actors[i].id != a.id
                        && (actors[i].kind.person || actors[i].kind.loose)
                        && abs(actors[i].position.x - a.position.x) < 30
                    {
                        Trace.current?.record(
                            .supportChanged, reason: .impact,
                            Evidence(
                                tick: tick, actor: actors[i].id, related: a.id, previousFloor: foot.index,
                                action: .air))
                        actors[i].launch(CGPoint(x: actors[i].position.x < a.position.x ? -90 : 90, y: -171))
                    }
                    a.action = .wave; a.wait = 0.34
                }
            }
        } else if a.position.y > size.height {
            a.land(ground.nearest(old)!)
            Trace.current?.record(
                .returned, .notice, reason: .outOfBounds, Evidence(tick: tick, actor: a.id, floor: a.floor))
            a.effect = 0.5
        }
    }

    private mutating func bounce(_ a: inout Actor, _ i: Int) {
        Trace.current?.record(
            .bounced, reason: .contact,
            Evidence(tick: tick, actor: a.id, related: actors[i].id, previousFloor: a.floor))
        let x = (random() - 0.5) * 280
        a.launch(CGPoint(x: x, y: -440 - random() * 130))
        a.cooldown = 1.35
        actors[i].effect = 0.3
        impact = true
        for j in actors.indices
        where actors[j].kind.person && actors[j].floor != nil && actors[j].cooldown == 0
            && actors[j].id != a.id
        {
            actors[j].target = actors[i].id; actors[j].wait = 0
        }
    }

    private mutating func choose(_ a: inout Actor, on path: Ridge) {
        let dice = random()
        let available = actors.filter {
            !$0.kind.person && $0.id != a.lastTarget && $0.carriedBy == nil && $0.action != .dangling
        }
        if dice < 0.54, !available.isEmpty {
            let preferred: Kind = a.kind == .green ? .rice : a.kind == .red ? .spring : .ball
            a.target =
                available.first(where: { $0.kind == preferred })?.id
                ?? available[Int(random() * Double(available.count))].id
        } else if dice < (available.isEmpty ? 0.28 : 0.70) {
            a.lastTarget = nil
            a.action = a.kind == .green || random() < 0.35 ? .sleep : .wave
            a.wait = 0.7 + random() * 1.9
        } else if dice < (available.isEmpty ? 0.40 : 0.76) && a.cooldown == 0 {
            hop(&a, along: path, speed: 95, lift: 225)
        } else if a.kind == .yellow,
            let other = actors.first(where: { $0.kind.person && $0.id != a.id && $0.action == .sleep })
        {
            a.goal = path.at(other.position.x + 37)
        } else {
            a.lastTarget = nil
            a.goal = path.at(path.left + random() * path.width)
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
        a.action = .wave
        a.wait = 0.45 + random() * 0.6
        a.lastTarget = a.target
        a.goal = path.at(a.position.x - a.facing * 55)
        a.target = nil
    }

    private mutating func walk(_ a: inout Actor, on f: Int, _ ground: [Ridge]) {
        let path = ground[f]
        if a.target == nil && a.goal == nil { choose(&a, on: path) }
        guard a.floor != nil, a.wait <= 0 else { return }
        let item = actors.firstIndex {
            $0.id == a.target && $0.carriedBy == nil && $0.action != .dangling
        }
        guard let point = item.map({ actors[$0].position }) ?? a.goal, let destination = ground.nearest(point)
        else {
            a.target = nil; a.wait = 0.25; return
        }
        let next: CGPoint
        if f != destination.index {
            guard let leg = ground.departure(from: f, toward: destination.index) else {
                a.lastTarget = a.target; a.target = nil; a.goal = path.at(path.left + random() * path.width)
                return
            }
            next = leg.start
            if a.position.distance(to: next) < 3 {
                let crossing = leg.start.distance(to: leg.end) < 4
                Trace.current?.record(
                    .supportChanged, reason: crossing ? .contact : .jump,
                    Evidence(tick: tick, actor: a.id, previousFloor: f, floor: leg.index))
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
                return
            }
        } else {
            next = destination.point
            if abs(a.position.x - next.x) < 5 {
                if let item, actors[item].action == .air {
                    a.action = .idle
                    return
                }
                a.goal = nil; a.lastTarget = a.target; a.target = nil; a.wait = 0.32; a.action = .idle
                if let item { use(&a, item) }
                return
            }
        }
        a.facing = next.x > a.position.x ? 1 : -1
        let slope = path.slope(a.position.x)
        let speed = a.pace * (a.target == nil ? 1 : 1.45)
        let dx = min(abs(next.x - a.position.x), speed * Self.dt / hypot(1, slope))
        let candidate = path.at(a.position.x + a.facing * dx)
        if let obstacle,
            candidate.distance(to: obstacle) < 28
                && candidate.distance(to: obstacle) < a.position.distance(to: obstacle)
        {
            a.action = .wave; a.wait = 0.5; a.effect = 0.35
            a.target = nil; a.goal = path.at(a.position.x - a.facing * 70)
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
        if (tick + a.id * 4) % 22 == 0 { impact = true }
    }

    private mutating func use(_ a: inout Actor, _ i: Int) {
        a.effect = 0.45
        switch actors[i].kind {
        case .ball:
            actors[i].launch(CGPoint(x: a.facing * (130 + random() * 130), y: -290))
            a.action = .wave; impact = true
        case .spring: bounce(&a, i)
        case .rice:
            actors[i].floor = nil
            actors[i].angle = 0
            actors[i].carriedBy = a.id
            Trace.current?.record(.pickedUp, Evidence(tick: tick, actor: actors[i].id, related: a.id))
            a.action = .snack; a.wait = 1.5
        case .tent:
            if actors.contains(where: { $0.action == .sleep && $0.position.distance(to: a.position) < 25 }) {
                a.goal = floors[a.floor!].at(a.position.x - a.facing * 47); a.action = .wave
            } else {
                a.action = .sleep; a.wait = 2 + random() * 2
            }
        default: a.action = .wave; a.wait = 1.3
        }
    }
}

/// Search from the destination. Only adjacent edges within jumping distance and
/// actual bridge anchors can transfer a walker to another ridge.
extension Array where Element == Ridge {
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
