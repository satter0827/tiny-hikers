import Foundation

struct Hand: Codable, Equatable, Sendable {
    static let chainLimit = 3
    static let link = 60.0
    static let joinTicks = Simulation.frequency / 5
    static let holdTicks = Simulation.frequency / 6
    static let radius = 34.0
    static let shake = 520.0
    var grip: CGPoint?
    var candidate: Int?
    var dwell = 0
    var cooldown = 0
    var peak = CGPoint.zero
    var contact: CGPoint?
    var began = 0
    var active = false
    var platform: CGPoint?
    var rider: Int?
}

extension Simulation {
    public var palm: CGPoint? { hand.platform }
    public var pressing: Bool { hand.active }

    public mutating func touchSpace(at point: CGPoint, moving: Bool) {
        guard held.isEmpty else { return }
        if hand.contact == nil { hand.began = tick }
        hand.contact = point
        if moving { hand.active = true }
    }

    mutating func suspend(_ i: Int) {
        actors[i].launch(.zero)
        actors[i].grace = 0; actors[i].cooldown = 0
        actors[i].action = .dangling
    }

    mutating func endContact(_ velocity: CGPoint) {
        for i in actors.indices {
            if actors[i].id == hand.candidate { actors[i].reaching = false }
            if actors[i].id == hand.rider {
                actors[i].launch(velocity.y < -120 ? throwSpeed(velocity) : .zero)
            }
        }
    }

    mutating func handleTouch() {
        if let p = hand.contact {
            guard hand.active || tick - hand.began >= Hand.holdTicks else { return }
            signal = nil
            hand.active = true
            let nearGround = (floors.nearest(p)?.point.distance(to: p) ?? .infinity) < 30
            obstacle = nearGround ? p : nil
            hand.platform = nearGround ? nil : Terrain.confined(p, in: size)
            if let i = actors.firstIndex(where: { $0.id == hand.rider }) {
                let next = hand.platform ?? p
                if let foot = floors.landing(from: actors[i].position, to: next) {
                    actors[i].land(foot); hand.rider = nil
                } else if nearGround {
                    actors[i].launch(.zero); hand.rider = nil
                } else {
                    actors[i].position = next
                }
            }
        }
        guard var anchor = hand.grip, let first = actors.firstIndex(where: { $0.id == grabbed }),
            actors[first].kind.person
        else { return }
        // Integrate bodies at the simulation rate, even while the finger is stationary.
        for (depth, id) in held.enumerated() {
            guard let i = actors.firstIndex(where: { $0.id == id }) else { continue }
            var a = actors[i]
            // Keep the spring target reachable even with friends hanging below it.
            let clearance = Double(held.count - depth - 1) * Hand.link
            let gripX = anchor.x
            anchor = Terrain.confined(anchor, in: size, clearanceBelow: clearance)
            anchor.x = gripX
            let old = a.velocity
            let stiffness = depth == 0 ? 850.0 : 360.0
            let damping = depth == 0 ? 41.0 : 19.0
            func speed(_ delta: Double, _ v: Double) -> Double {
                (v + (delta * stiffness - v * damping) * Self.dt).bounded(-1350, 1350)
            }
            let dx = anchor.x - a.position.x, dy = anchor.y - a.position.y
            a.velocity = CGPoint(x: speed(dx, old.x), y: speed(dy, old.y))
            let drift = depth == 0 ? 30.0 : 42.0
            let lag = (a.velocity.x * Self.dt - dx).bounded(-drift, drift)
            let rise = depth == 0 ? 0 : lag * lag / (2 * Hand.link)
            a.position = Terrain.confined(
                anchor.offset(lag, (a.velocity.y * Self.dt - dy).bounded(-drift, drift) - rise * 0.3),
                in: size, clearanceBelow: clearance)
            a.position.x = anchor.x + lag
            let twist = (old.x * a.velocity.y - old.y * a.velocity.x) / 24000
            let tilt = -lag / 48
            a.turn = (a.turn + ((tilt - a.angle) * 200 - a.turn * 19) * Self.dt + twist).bounded(-16, 16)
            a.angle = (a.angle + a.turn * Self.dt).bounded(-1.35, 1.35)
            actors[i] = a
            anchor = a.position.offset(0, Hand.link)
        }
        hand.cooldown = max(0, hand.cooldown - 1)
        let v = actors[first].velocity
        let moving = hypot(v.x, v.y)
        if held.count > 1 && hand.cooldown == 0
            && hand.peak.x * v.x + hand.peak.y * v.y < -Hand.shake * Hand.shake,
            let i = actors.firstIndex(where: { $0.id == held.last })
        {
            held.removeLast()
            let speed = actors[i].velocity, turn = actors[i].turn
            actors[i].launch(throwSpeed(speed))
            actors[i].turn = turn
            actors[i].contactDelay = 0.22
            hand.cooldown = Simulation.frequency / 2
            emit(.throwing, actors[i])
        }
        if moving >= Hand.shake { hand.peak = v } else { hand.peak.x *= 0.85; hand.peak.y *= 0.85 }
        var next: Int?
        if held.count < Hand.chainLimit && moving < 95 && hand.cooldown == 0 {
            next =
                actors.filter {
                    $0.kind.person && $0.settled && !$0.keen
                        && $0.position.distance(to: anchor) <= Hand.radius
                }.min { $0.position.distance(to: anchor) < $1.position.distance(to: anchor) }?.id
        }
        if next != hand.candidate {
            if let i = actors.firstIndex(where: { $0.id == hand.candidate }) { actors[i].reaching = false }
            hand.dwell = 0; hand.candidate = next
        }
        if let next, let i = actors.firstIndex(where: { $0.id == next }) {
            hand.dwell += 1
            actors[i].reaching = true
            actors[i].wait = 2 * Self.dt
            if hand.dwell >= Hand.joinTicks {
                disconnect(next)
                suspend(i)
                held.append(next)
                hand.dwell = 0; hand.candidate = nil
                emit(.grab, actors[i])
            }
        }
    }

    mutating func catchOnFinger(_ a: inout Actor, from old: CGPoint, before surface: Double) -> Bool {
        guard let p = palm, hand.rider == nil, a.kind.person, old.y <= p.y, a.position.y >= p.y,
            a.velocity.y > 0, p.y < surface,
            !actors.contains(where: { $0.tether == a.id })
        else { return false }
        let x = old.x + (a.position.x - old.x) * (p.y - old.y) / (a.position.y - old.y)
        guard abs(x - p.x) <= Hand.radius else { return false }
        a.launch(.zero); a.action = .dangling; a.onFinger = true
        a.position = p; a.angle = 0
        hand.rider = a.id; invalidateFlight(a.id); emit(.catching, a)
        return true
    }
}
