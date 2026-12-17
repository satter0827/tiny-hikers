import Foundation

enum Possession {
    static let reach = 265.0
    static let hand = 46.0
    static let protection = 0.32
    static let windup = 0.62
    static let run = 1.15
    static let snack = 1.5
}

extension Simulation {
    private func playmate(for person: Actor, range: Double, sameFloor: Bool = false) -> Int? {
        actors.indices.filter { i in
            let a = actors[i]
            return a.id != person.id && a.kind.person && a.settled && !a.keen && !a.responding
                && (!sameFloor || person.floor == a.floor)
                && a.position.distance(to: person.position) <= range
                && !actors.contains { $0.carriedBy == a.id }
        }.min {
            actors[$0].position.distance(to: person.position)
                < actors[$1].position.distance(to: person.position)
        }
    }

    mutating func claim(_ i: Int, by a: inout Actor, transfer: Bool = false) {
        guard !actors.contains(where: { $0.carriedBy == a.id }) else { return }
        let count = transfer ? actors[i].transfers + 1 : 0
        actors[i].launch(.zero)
        actors[i].angle = 0; actors[i].transfers = count
        actors[i].carriedBy = a.id; actors[i].contactDelay = Possession.protection
        a.target = nil; a.goal = nil; a.lastTarget = actors[i].id
        Trace.current?.record(.pickedUp, Evidence(tick: tick, actor: actors[i].id, related: a.id))
        let ball = actors[i].kind == .ball
        if ball { emit(.catching, a) }
        if let j = playmate(for: a, range: Possession.reach, sameFloor: !ball), let f = a.floor {
            let other = actors[j]
            a.facing = other.position.x < a.position.x ? -1 : 1
            if ball {
                a.action = .wave; a.wait = Possession.windup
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

    private mutating func pass(_ i: Int, from j: Int) {
        let owner = actors[j]
        let friend = playmate(for: owner, range: Possession.reach)
        let direction = friend.map { actors[$0].position.x < owner.position.x ? -1.0 : 1.0 } ?? owner.facing
        let start = owner.position.offset(direction * 24, -20)
        actors[i].position = start
        var speed = CGPoint(x: direction * 144, y: 0)
        if let friend {
            let goal = actors[friend].position.offset(0, -18)
            let time = (start.distance(to: goal) / 340).bounded(0.36, 0.78)
            speed = CGPoint(
                x: (goal.x - start.x) / time,
                y: (goal.y - start.y) / time - Self.gravity * (time + Self.dt) / 2)
            actors[friend].wait = time
            actors[friend].action = .wave
        } else if let f = owner.floor {
            actors[j].goal = floors[f].at(start.x + direction * 64)
        }
        actors[j].facing = direction; actors[j].wait = 0.22; actors[j].action = .wave
        actors[i].launch(speed)
        actors[i].passer = owner.id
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
                    return a.kind.person && a.id != passer && a.settled && !a.keen
                        && a.center.distance(to: item.center) <= 33
                        && !actors.contains { $0.carriedBy == a.id }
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
                let k = playmate(for: owner, range: Possession.reach, sameFloor: true)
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
