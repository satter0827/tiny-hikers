import Foundation

extension Simulation.Exit {
    func crossed(by a: Actor) -> Bool {
        a.velocity.x < 0 && a.position.x < bounds.minX
            || a.velocity.x > 0 && a.position.x > bounds.maxX
    }
}

package struct LandingGuide: Sendable {
    package let point: CGPoint
    package let path: Ridge
}

extension Simulation {
    mutating func invalidateFlight(_ id: Int) {
        exits[id] = nil
        if aiming?.id == id { aiming = nil }
    }

    mutating func aim(at id: Int) {
        aiming = (id, tick + Simulation.frequency * 2 / 5)
    }

    package func guide(for kind: Kind, at p: CGPoint) -> LandingGuide? {
        guard kind != .balloon && kind != .bridge, (0...size.width).contains(p.x) else { return nil }
        let ground = floors
        var body = Actor(id: 0, kind: kind, pace: 0, position: CGPoint(x: p.x, y: size.height))
        body.velocity.y = 1
        return surface(body, from: p, on: ground)?.guide
    }

    package var landingGuide: LandingGuide? {
        guard grabbed == nil, let aiming, tick < aiming.until,
            var a = actors.first(where: { $0.id == aiming.id }),
            a.action == .air, a.kind != .balloon, a.available, a.support == nil,
            !actors.contains(where: { $0.tether == a.id })
        else { return nil }
        let ground = floors
        for _ in 0..<(Simulation.frequency * 4) {
            let old = a.position
            advanceFlight(&a, balloons: 0)
            if let hit = surface(a, from: old, on: ground) { return hit.guide }
            if exits[a.id]?.crossed(by: a) == true || a.position.y > size.height { break }
        }
        return nil
    }

    struct Surface {
        let guide: LandingGuide
        let floor: Int?
        let board: Int?
    }

    func surface(_ a: Actor, from old: CGPoint, on ground: [Ridge]) -> Surface? {
        let foot = ground.landing(from: old, to: a.position)
        if let (k, p) = boardHit(a, from: old), p.y <= (foot?.point.y ?? .infinity) {
            let board = actors[k]
            let line = Ridge([board.seat(-Play.arm), board.seat(Play.arm)])!
            return Surface(guide: LandingGuide(point: p, path: line), floor: nil, board: k)
        }
        guard let foot, a.kind != .rope || canHangRope(at: foot.point) else { return nil }
        return Surface(
            guide: LandingGuide(point: foot.point, path: ground[foot.index]), floor: foot.index, board: nil)
    }
}
