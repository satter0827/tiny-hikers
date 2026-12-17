import Foundation

extension Simulation.Exit {
    func crossed(by a: Actor, at x: Double) -> Bool {
        a.velocity.x < 0 && x < bounds.minX || a.velocity.x > 0 && x > bounds.maxX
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
        if kind.person, (0...size.width).contains(p.x) {
            return predictedLanding(of: Actor(id: 0, kind: kind, pace: 0, position: p))
        }
        return verticalGuide(for: kind, at: p)
    }

    public func shadow(below p: CGPoint, for kind: Kind = .red) -> CGPoint? {
        verticalGuide(for: kind, at: p)?.point
    }

    private func verticalGuide(for kind: Kind, at p: CGPoint) -> LandingGuide? {
        guard kind != .balloon && kind != .bridge, (0...size.width).contains(p.x) else { return nil }
        let ground = floors
        var body = Actor(id: 0, kind: kind, pace: 0, position: CGPoint(x: p.x, y: size.height))
        body.velocity.y = 1
        return surface(body, from: p, on: ground)?.guide
    }

    package var landingGuide: LandingGuide? {
        guard grabbed == nil, let aiming, tick < aiming.until,
            let a = actors.first(where: { $0.id == aiming.id }),
            a.action == .air, a.kind != .balloon, a.available, a.support == nil,
            !actors.contains(where: { $0.tether == a.id })
        else { return nil }
        return predictedLanding(of: a)
    }

    private func predictedLanding(of actor: Actor) -> LandingGuide? {
        var a = actor
        let ground = floors
        // Bound the prediction even for tall photos.
        for _ in 0..<Play.predictionTicks {
            let old = a.position
            a.advanceContactTimers()
            advanceFlight(&a, balloons: 0)
            if let hit = surface(a, from: old, on: ground) { return hit.guide }
            if exits[a.id]?.crossed(by: a, at: a.position.x) == true || a.position.y > size.height { break }
            if let edge = catchableLedge(a, from: old) {
                return LandingGuide(point: edge.point, path: paths[edge.index])
            }
        }
        return nil
    }

    struct Surface {
        let guide: LandingGuide
        enum Support { case path(Int), board(Int) }
        let support: Support
    }

    func surface(_ a: Actor, from old: CGPoint, on ground: [Ridge]) -> Surface? {
        // Contact and crossing the screen edge can occur within the same step.
        func visibleHit(_ point: CGPoint) -> Bool { exits[a.id]?.crossed(by: a, at: point.x) != true }
        let foot = ground.landing(from: old, to: a.position)
        if let (k, p) = boardHit(a, from: old), p.y <= (foot?.point.y ?? .infinity) {
            guard visibleHit(p) else { return nil }
            let board = actors[k]
            let line = Ridge([board.seat(-Play.arm), board.seat(Play.arm)])!
            return Surface(guide: LandingGuide(point: p, path: line), support: .board(k))
        }
        guard let foot, visibleHit(foot.point), a.kind != .rope || canHangRope(at: foot.point) else {
            return nil
        }
        return Surface(
            guide: LandingGuide(point: foot.point, path: ground[foot.index]), support: .path(foot.index))
    }
}
