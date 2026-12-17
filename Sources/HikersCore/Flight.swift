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
        aiming = (id, tick + Play.guideTicks)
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
        // Bound the prediction even for tall photos.
        for _ in 0..<Play.predictionTicks {
            let old = a.position
            advanceFlight(&a, balloons: 0)
            if let hit = surface(a, from: old, on: ground) { return hit.guide }
            if exits[a.id]?.crossed(by: a) == true || a.position.y > size.height { break }
        }
        return nil
    }

    struct Surface {
        let guide: LandingGuide
        enum Support { case path(Int), board(Int) }
        let support: Support
    }

    func surface(_ a: Actor, from old: CGPoint, on ground: [Ridge]) -> Surface? {
        let foot = ground.landing(from: old, to: a.position)
        if let (k, p) = boardHit(a, from: old), p.y <= (foot?.point.y ?? .infinity) {
            let board = actors[k]
            let line = Ridge([board.seat(-Play.arm), board.seat(Play.arm)])!
            return Surface(guide: LandingGuide(point: p, path: line), support: .board(k))
        }
        guard let foot, a.kind != .rope || canHangRope(at: foot.point) else { return nil }
        return Surface(
            guide: LandingGuide(point: foot.point, path: ground[foot.index]), support: .path(foot.index))
    }
}
