import Foundation
import CoreGraphics

public enum Play {
    public static let arm = 53.0
    public static let ropeReach = 266.0
    static let minimumRopeLength = 10.0
    static let balloonsPerPerson = 3
    public static let landingDuration = 0.32
    static let deadline = Simulation.frequency * 8
    static let padRadius = 27.0
    static let maxLift = 805.0
    static let exitSpeed = 165.0
    static let floatGravity = 0.58
    static let balloonSpacing = 34.0
    static let balloonMargin = 20.0
    static let balloonTop = Kind.balloon.height + 4
    static let windup = 0.26
    static let shock = 320.0
    static let impactRadius = 37.0
    static let climbingSpeed = 62.0
    static let hingeLimit = 0.30
}

extension Actor {
    func gripDistance(to p: CGPoint) -> Double {
        ((p.x - position.x) * sin(angle) + (p.y - position.y) * cos(angle)).bounded(0, length)
    }

    public func distanceToRope(_ p: CGPoint) -> Double {
        let along = gripDistance(to: p)
        return position.offset(sin(angle) * along, cos(angle) * along).distance(to: p)
    }
}

extension Simulation {
    func ropeLength(at p: CGPoint) -> Double {
        min(Play.ropeReach, max(0, size.height - p.y - Kind.red.height))
    }

    func canHangRope(at point: CGPoint) -> Bool {
        ropeLength(at: point) > Play.minimumRopeLength
    }

    public func ropeAnchor(near point: CGPoint, handOff: Bool = true) -> CGPoint? {
        if handOff, let index = recipient(for: .rope, near: point) {
            return anchor(above: actors[index])?.point
        }
        guard let foot = shadow(below: point, for: .rope), canHangRope(at: foot)
        else { return nil }
        return foot
    }

    func anchor(above person: Actor) -> Ground? {
        floors.enumerated().compactMap { index, path -> Ground? in
            let q = path.at(person.position.x)
            let dy = person.center.y - q.y
            guard abs(q.x - person.position.x) < 38, dy >= 0, dy <= Play.ropeReach,
                canHangRope(at: q)
            else { return nil }
            return Ground(index: index, point: q)
        }.max { $0.point.y < $1.point.y }
    }

    private func accepts(_ kind: Kind, person: Actor) -> Bool {
        guard person.kind.person && person.available else { return false }
        switch kind {
        case .rope: return true
        case .balloon: return actors.filter { $0.tether == person.id }.count < Play.balloonsPerPerson
        default: return false
        }
    }

    func recipient(for kind: Kind, near p: CGPoint) -> Int? {
        guard kind == .rope || kind == .balloon else { return nil }
        return actors.indices.filter { i in
            actors[i].center.distance(to: p) < 46 && accepts(kind, person: actors[i])
        }.min { actors[$0].center.distance(to: p) < actors[$1].center.distance(to: p) }
    }

    package func canGive(_ kind: Kind, to person: Actor) -> Bool {
        canAdd(kind) && accepts(kind, person: person)
            && (kind != .rope || anchor(above: person) != nil)
    }

    mutating func attach(_ gear: Int, to i: Int) {
        let person = actors[i]
        if actors[gear].kind == .rope {
            guard let foot = anchor(above: person) else { return }
            disconnect(person.id)
            actors[gear].land(foot)
            actors[gear].length = ropeLength(at: foot.point)
            takeRope(i, gear)
            cue(.rope, actors[gear])
        } else {
            let count = actors.filter { $0.tether == person.id }.count
            if person.support != nil || count >= 1 { actors[i].launch(.zero) }
            actors[gear].launch(.zero); actors[gear].tether = person.id
            positionBalloons(of: person.id)
        }
    }

    private mutating func takeRope(_ i: Int, _ k: Int) {
        let rope = actors[k]
        exits[actors[i].id] = nil
        let reach = rope.gripDistance(to: actors[i].center)
        let speed = actors[i].velocity.x
        actors[i].launch(.zero)
        actors[i].support = rope.id
        actors[i].length = reach
        actors[k].turn = (actors[k].turn + speed / 160 + actors[i].facing * 1.1).bounded(-3, 3)
    }

    mutating func dismount(_ i: Int) {
        let actor = actors[i]
        var speed = CGPoint(x: actor.facing * 90, y: -228)
        if let gear = actors.first(where: { $0.id == actor.support }), gear.kind == .rope {
            speed.x += gear.turn * actor.length * cos(gear.angle)
        }
        for j in actors.indices where actors[j].tether == actor.id {
            actors[j].launch(CGPoint(x: 70, y: -78)); actors[j].cooldown = 1.3
        }
        actors[i].launch(speed); actors[i].cooldown = 0.7
    }

    mutating func swayBridges() {
        var floor = paths.count
        for i in actors.indices where actors[i].span != nil {
            defer { floor += 1 }
            guard let span = actors[i].span, actors[i].action != .dangling else { continue }
            let riders = actors.indices.filter { actors[$0].floor == floor }
            if riders.isEmpty && actors[i].length == 0 { continue }
            let weight = min(10, Double(riders.count) * 3.0)
            let previous = actors[i].length
            let velocity = (actors[i].turn + (weight - previous) * 0.12) * 0.87
            actors[i].turn = velocity
            let offset = abs(velocity) + abs(previous - weight) < 0.01 ? weight : max(0, previous + velocity)
            guard offset != previous,
                let updated = Terrain.bridge(
                    span.at(span.left), span.at(span.right), height: size.height, load: offset)
            else { continue }
            actors[i].length = offset
            actors[i].span = updated
            actors[i].position = updated.at((span.left + span.right) / 2)
            for j in riders { actors[j].position = updated.at(actors[j].position.x) }
        }
    }

    mutating func mechanisms() {
        for i in actors.indices where actors[i].settled {
            let a = actors[i]
            switch a.kind {
            case .rope:
                actors[i].turn = (a.turn - sin(a.angle) * 9 * Self.dt) * 0.992
                actors[i].angle = (a.angle + actors[i].turn * Self.dt).bounded(-1.1, 1.1)
            case .seesaw:
                let load = actors.filter { $0.support == a.id }.reduce(0.0) { sum, rider in
                    sum + rider.length / Play.arm * (rider.kind.person ? 1 : 0.55)
                }
                let target = load.bounded(-1, 1) * Play.hingeLimit
                actors[i].turn = (a.turn + (target - a.angle) * 0.6) * 0.9
                actors[i].angle = (a.angle + actors[i].turn * Self.dt).bounded(
                    -Play.hingeLimit, Play.hingeLimit)
            default: break
            }
        }
    }

    mutating func ride(_ i: Int) {
        guard let k = actors.firstIndex(where: { $0.id == actors[i].support && $0.settled }) else {
            actors[i].launch(.zero); return
        }
        let gear = actors[k]
        actors[i].rideTime += Self.dt
        if gear.kind == .rope {
            if actors[i].rideTime < 0 {
                actors[i].length = min(gear.length, actors[i].length + 110 * Self.dt)
            } else {
                actors[i].length = max(0, actors[i].length - Play.climbingSpeed * Self.dt)
            }
            let d = actors[i].length
            actors[i].position = gear.position.offset(
                sin(gear.angle) * d, cos(gear.angle) * d + min(d, actors[i].kind.height / 2))
            actors[i].angle = -gear.angle
            if d == 0, let floor = gear.floor {
                actors[i].land(Ground(index: floor, point: gear.position))
                actors[i].lastTarget = gear.id
                actors[i].cooldown = 1.1
                actors[i].wait = 0.32
            }
        } else {
            actors[i].position = gear.seat(actors[i].length)
            actors[i].angle = gear.angle
            if actors[i].rideTime > 2.6 {
                dismount(i)
            } else if actors[i].rideTime >= Play.windup && actors[i].peeking {
                let side = actors[i].length
                actors[i].launch(CGPoint(x: 0, y: -285))
                actors[i].position = gear.seat(side)
            }
        }
    }

    mutating func autoAttach() {
        for k in actors.indices where actors[k].available && actors[k].cooldown <= 0 {
            let gear = actors[k]
            guard
                gear.kind == .balloon
                    || (gear.kind == .rope && gear.settled && gear.length > Play.minimumRopeLength)
            else {
                continue
            }
            for i in actors.indices
            where actors[i].kind.person && actors[i].available && actors[i].support == nil
                && actors[i].cooldown <= 0
            {
                let a = actors[i]
                guard !actors.contains(where: { $0.tether == a.id }) else { continue }
                if gear.kind == .rope && gear.distanceToRope(a.center) < 28
                    && a.center.y > gear.position.y + 18
                {
                    takeRope(i, k)
                    emit(.rope, gear)
                    break
                }
                if gear.kind == .balloon && gear.position.distance(to: a.center) < 55 {
                    attach(k, to: i); break
                }
            }
        }
    }

    mutating func positionBalloons(of owner: Int) {
        for j in actors.indices where actors[j].tether == owner { moveBalloon(j) }
    }

    mutating func moveBalloon(_ i: Int) {
        let b = actors[i]
        if let id = b.tether, let person = actors.first(where: { $0.id == id && $0.visible }) {
            let rank = actors.prefix(i).filter { $0.tether == id }.count
            let n = actors.filter { $0.tether == id }.count
            let halfSpan = Double(n - 1) * Play.balloonSpacing / 2
            let dx = Double(rank) * Play.balloonSpacing - halfSpan
            let margin = Play.balloonMargin + halfSpan
            let y = person.position.y - person.kind.height - 10
            // Make room alongside the hat when the path already touches the top of the photo.
            let side = person.position.x < size.width / 2 ? 1.0 : -1.0
            let shift = min(max(0, Play.balloonTop - y), 40) / 40 * (halfSpan + 44)
            let center = (person.position.x + side * shift).bounded(margin, size.width - margin)
            actors[i].position = CGPoint(x: center + dx, y: max(Play.balloonTop, y + abs(dx) * 0.4))
        } else {
            actors[i].tether = nil
            let dy = max(Play.balloonTop, b.position.y - 56 * Self.dt)
            let dx = (b.position.x + (b.velocity.x + 8 * sin(Double(tick) * Self.dt)) * Self.dt).bounded(
                Play.balloonMargin, size.width - Play.balloonMargin)
            actors[i].position = CGPoint(x: dx, y: dy); actors[i].velocity.x *= 0.96
        }
    }

    mutating func onBoard(_ a: inout Actor, _ k: Int, hitX: Double, impact: Double) {
        let board = actors[k]
        let offset = (hitX - board.position.x).bounded(-Play.arm, Play.arm)
        let side = offset < 0 ? -1.0 : 1.0
        actors[k].turn = side * min(7, impact * 0.025 + 0.8)
        actors[k].effect = 0.28
        var prank = false
        emit(.seesaw, board, max(0.4, impact / 400))
        if impact > 100 {
            for j in actors.indices where actors[j].support == board.id && actors[j].length * side < 0 {
                let lever = (abs(offset) / Play.arm).bounded(0.35, 1)
                let power = min(Play.maxLift, 205 + impact * lever * (a.kind.person ? 1.1 : 0.7))
                actors[j].launch(CGPoint(x: -side * power * 0.34, y: -power))
                actors[j].cooldown = 0.38
                prank = true
            }
        }
        a.launch(.zero)
        a.support = board.id
        a.length = abs(offset) < 15 ? side * 25 : offset
        a.position = board.seat(a.length)
        a.action = a.kind.person ? (prank ? .wave : .idle) : .air
        if !prank { attract(to: board, excluding: a.id) }
    }

    func boardHit(_ a: Actor, from old: CGPoint) -> (Int, CGPoint)? {
        guard a.kind.person || a.kind.loose, a.velocity.y > 0, a.grace <= 0 else { return nil }
        var hit: (Int, CGPoint)?
        for k in actors.indices where actors[k].kind == .seesaw && actors[k].settled {
            let b = actors[k]
            let y0 = old.y - b.seat(old.x - b.position.x).y
            let y1 = a.position.y - b.seat(a.position.x - b.position.x).y
            if y0 <= 0 && y1 >= 0 && y1 > y0 {
                let x = old.x - (a.position.x - old.x) * y0 / (y1 - y0)
                if abs(x - b.position.x) <= Play.arm {
                    let p = b.seat(x - b.position.x)
                    if p.y < (hit?.1.y ?? .infinity) { hit = (k, p) }
                }
            }
        }
        return hit
    }
}
