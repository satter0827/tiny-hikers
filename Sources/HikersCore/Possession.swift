import Foundation

enum Possession {
    static let reach = 265.0
    static let passReach = 370.0
    static let catchRadius = 33.0
    static let lobLift = Kind.red.height
    static let arcLift = 33.0
    static let liftPerPoint = 0.06
    static let hand = 46.0
    static let protection = 0.32
    static let windup = 0.62
    static let run = 1.15
    static let snack = 1.5
}

extension Actor {
    func ignoresContact(with other: Actor) -> Bool {
        kind == .ball && (passer == other.id || (receiver == other.id && velocity.y < 0))
    }
}

extension Simulation {
    private func canReceive(_ a: Actor) -> Bool {
        a.kind.person && a.settled && !a.keen && !a.responding && a.contactDelay <= 0
            && !actors.contains { $0.carriedBy == a.id }
    }

    private func nearbyPlaymate(for person: Actor) -> Int? {
        actors.indices.filter { i in
            let a = actors[i]
            return a.id != person.id && a.floor == person.floor && canReceive(a)
                && a.position.distance(to: person.position) <= Possession.reach
        }.min {
            actors[$0].position.distance(to: person.position)
                < actors[$1].position.distance(to: person.position)
        }
    }

    mutating func claim(_ i: Int, by a: inout Actor, transfer: Bool = false) {
        guard !actors.contains(where: { $0.carriedBy == a.id }) else { return }
        invalidateFlight(actors[i].id)
        let count = transfer ? actors[i].transfers + 1 : 0
        actors[i].launch(.zero)
        actors[i].angle = 0; actors[i].transfers = count
        actors[i].carriedBy = a.id; actors[i].contactDelay = Possession.protection
        a.target = nil; a.goal = nil; a.lastTarget = actors[i].id
        Trace.current?.record(.pickedUp, Evidence(tick: tick, actor: actors[i].id, related: a.id))
        let ball = actors[i].kind == .ball
        if ball { emit(.catching, a) }
        let friend =
            ball
            ? trajectory(from: a, ball: actors[i])?.recipient
            : nearbyPlaymate(for: a)
        if let j = friend, let f = a.floor {
            let other = actors[j]
            a.facing = other.position.x < a.position.x ? -1 : 1
            if ball {
                a.action = .wave; a.wait = Possession.windup + Self.dt
                actors[j].facing = -a.facing; actors[j].action = .wave;
                actors[j].wait = Possession.windup + 2 * Self.dt
            } else {
                a.facing *= -1
                a.goal = floors[f].at(a.position.x + a.facing * 100)
                a.action = .walk; a.wait = 0
            }
            actors[i].wait = ball ? Possession.windup : Possession.run
        } else if ball {
            a.action = .wave; a.wait = 0.24
            actors[i].wait = a.wait
        } else {
            eat(i, owner: &a)
        }
    }

    private mutating func eat(_ i: Int, owner: inout Actor) {
        owner.action = .snack; owner.wait = Possession.snack; owner.goal = nil
        actors[i].wait = 0
        emit(.chew, owner)
    }

    private struct Pass {
        let recipient: Int
        let start, velocity: CGPoint
        let duration: Double
    }

    private func trajectory(from owner: Actor, ball: Actor) -> Pass? {
        let ground = floors
        func distance(_ i: Int) -> Double { actors[i].position.distance(to: owner.position) }
        let candidates = actors.indices.filter {
            actors[$0].id != owner.id && canReceive(actors[$0]) && distance($0) <= Possession.passReach
        }.sorted { a, b in
            let differentLevel = abs(actors[a].position.y - owner.position.y) > Kind.ball.height
            let otherLevel = abs(actors[b].position.y - owner.position.y) > Kind.ball.height
            return differentLevel != otherLevel ? differentLevel : distance(a) < distance(b)
        }
        for index in candidates {
            let friend = actors[index]
            let dx = friend.position.x - owner.position.x
            let start = owner.position.offset(dx.bounded(-22, 22), -20)
            let end = friend.center.offset(0, Kind.ball.height / 2)
            let top = min(start.y, end.y)
            guard top > Kind.ball.height + 2 else { continue }
            let ceiling = Kind.ball.height + 1
            let normal = top - Possession.arcLift - abs(dx) * Possession.liftPerPoint
            // A higher arc can clear the thrower's ledge on the way down.
            for apex in [max(ceiling, normal), max(ceiling, normal - Possession.lobLift)] {
                if let pass = arc(ball, from: start, to: end, recipient: index, apex: apex, over: ground) {
                    return pass
                }
                if apex == ceiling { break }
            }
        }
        return nil
    }

    private func arc(
        _ ball: Actor, from start: CGPoint, to end: CGPoint, recipient index: Int,
        apex: Double, over ground: [Ridge]
    ) -> Pass? {
        // Gravity precedes movement each tick. Solve for a descending arrival at hand height.
        let duration = sqrt(2 * (start.y - apex) / Self.gravity) + sqrt(2 * (end.y - apex) / Self.gravity)
        let steps = Int((duration / Self.dt).rounded(.down))
        guard steps > 0 else { return nil }
        let t = Double(steps) * Self.dt
        let velocity = CGPoint(
            x: (end.x - start.x) / t, y: (end.y - start.y) / t - Self.gravity * (t + Self.dt) / 2)
        var trial = ball
        trial.position = start
        trial.launch(velocity)
        for _ in 0..<steps {
            let old = trial.position
            trial.advanceContactTimers()
            advanceFlight(&trial, balloons: 0)
            if surface(trial, from: old, on: ground) != nil { return nil }
            if trial.velocity.y > 0 && trial.position.distance(to: end) <= Possession.catchRadius {
                return Pass(recipient: index, start: start, velocity: velocity, duration: t)
            }
        }
        return nil
    }

    private mutating func pass(_ i: Int, from j: Int) {
        let owner = actors[j]
        let pass = trajectory(from: owner, ball: actors[i])
        let direction = pass.map { $0.velocity.x < 0 ? -1.0 : 1.0 } ?? owner.facing
        let start = pass?.start ?? owner.position.offset(direction * 24, -20)
        actors[i].position = start
        let speed = pass?.velocity ?? CGPoint(x: direction * 144, y: 0)
        if let pass {
            actors[pass.recipient].wait = pass.duration
            actors[pass.recipient].action = .wave
        } else if let f = owner.floor {
            actors[j].goal = floors[f].at(start.x + direction * 64)
        }
        actors[j].facing = direction; actors[j].wait = 0.22; actors[j].action = .wave
        actors[i].launch(speed)
        actors[i].passer = owner.id
        actors[i].receiver = pass.map { actors[$0.recipient].id }
        emit(.throwing, owner, hypot(speed.x, speed.y) / 460)
    }

    // Resolve ownership once, after every body has moved and before hard collisions.
    mutating func possessions() {
        var eaten = [Int]()
        for i in actors.indices where actors[i].kind.loose {
            let item = actors[i]
            guard let id = item.carriedBy else {
                guard item.kind == .ball, let passer = item.passer, item.velocity.y >= 0 else { continue }
                if let j = actors.indices.first(where: { j in
                    let a = actors[j]
                    return a.id != passer && a.center.distance(to: item.center) <= Possession.catchRadius
                        && canReceive(a)
                }) {
                    var a = actors[j]; claim(i, by: &a); actors[j] = a
                }
                continue
            }
            guard let j = actors.firstIndex(where: { $0.id == id && $0.visible }) else {
                actors[i].launch(.zero); continue
            }
            let owner = actors[j]
            if item.kind == .rice && owner.kind == .green && (owner.floor == nil || owner.landingImpact > 0) {
                continue
            }
            if item.kind == .rice && item.wait <= 0 && owner.action == .snack && owner.wait <= 0 {
                eaten.append(item.id)
                actors[j].action = .idle; actors[j].wait = 0.65
                continue
            }
            if !owner.settled || (item.wait <= 0 && (owner.action != .snack || owner.wait <= 0)) {
                actors[i].launch(CGPoint(x: owner.facing * 82, y: -154)); continue
            }
            if item.wait <= 0 { continue }
            actors[i].wait -= Self.dt
            if actors[i].wait <= 0 {
                if item.kind == .ball {
                    pass(i, from: j)
                } else {
                    var a = owner; eat(i, owner: &a); actors[j] = a
                }
            } else if item.transfers < 1,
                let k = nearbyPlaymate(for: owner)
            {
                let gap = owner.position.distance(to: actors[k].position)
                if item.contactDelay <= 0 && gap <= Possession.hand && actors[k].cooldown <= 0 {
                    actors[j].wait = 0.35; actors[j].action = .wave; actors[j].cooldown = 1
                    var a = actors[k]; claim(i, by: &a, transfer: true); actors[k] = a
                } else if item.kind == .rice {
                    actors[k].goal = owner.position; actors[k].target = nil
                }
            }
        }
        for id in eaten { remove(id) }
    }
}
