import Foundation

package struct Burst: Equatable, Sendable {
    package static let duration = Simulation.frequency / 4
    package let point: CGPoint
    package let tick: Int
}

extension Simulation {
    mutating func pop(_ id: Int) {
        guard let balloon = remove(id) else { return }
        bursts.append(Burst(point: balloon.center, tick: tick))
    }

    mutating func resumeBalloon(_ i: Int) {
        let previous = actors[i]
        guard let id = previous.tether else {
            if previous.popAt != nil { actors[i].popAt = tick + Play.popInterval }
            return
        }
        // The owner and the other balloons kept moving during the drag.
        actors[i].launch(.zero)
        guard let owner = actors.firstIndex(where: { $0.id == id && accepts(.balloon, person: $0) })
        else { return }
        attach(i, to: owner)
        if previous.popAt != nil && actors[i].popAt == nil {
            schedulePops(
                actors.indices.filter { $0 == i || (actors[$0].tether == id && actors[$0].popAt != nil) })
        }
    }

    mutating func positionBalloons(of id: Int) {
        guard let owner = actors.first(where: { $0.id == id && $0.visible }) else { return }
        let group = actors.indices.filter { actors[$0].tether == id }
        guard !group.isEmpty else { return }
        let half = Double(group.count - 1) * Play.balloonSpacing / 2
        let edge = Play.balloonMargin + half
        let height = owner.position.y - owner.kind.height - Play.stringLength
        // Leave space for the hat on high paths.
        let side = owner.position.x < size.width / 2 ? 1.0 : -1.0
        let shift = ((Play.balloonTop - height) / 40).bounded(0, 1) * (half + 44)
        let center = (owner.position.x + side * shift).bounded(edge, size.width - edge)
        for (rank, i) in group.enumerated() {
            let dx = Double(rank) * Play.balloonSpacing - half
            let y = height + abs(dx) * 0.4
            actors[i].position = CGPoint(x: center + dx, y: max(Play.balloonTop, y))
        }
        guard group.count == Play.balloonsPerPerson, owner.action == .air,
            owner.position.y <= owner.kind.height + Play.balloonLift + Play.riseSpeed * Self.dt,
            group.contains(where: { actors[$0].popAt == nil })
        else { return }
        schedulePops(group)
    }

    private mutating func schedulePops(_ group: [Int]) {
        // Schedule each balloon independently so tapping one cannot strand the others.
        for (rank, i) in group.enumerated() {
            actors[i].popAt = tick + (rank + 1) * Play.popInterval
        }
    }

    mutating func updateBalloons() {
        for i in actors.indices where actors[i].kind == .balloon && actors[i].action != .dangling {
            let b = actors[i]
            if let id = b.tether, actors.contains(where: { $0.id == id && $0.visible }) {
                if !actors.prefix(i).contains(where: { $0.tether == id }) { positionBalloons(of: id) }
            } else {
                actors[i].tether = nil
                let y = max(Play.balloonTop, b.position.y - 56 * Self.dt)
                let x = (b.position.x + (b.velocity.x + 8 * sin(Double(tick) * Self.dt)) * Self.dt)
                    .bounded(Play.balloonMargin, size.width - Play.balloonMargin)
                actors[i].position = CGPoint(x: x, y: y)
                actors[i].velocity.x *= 0.96
                if y == Play.balloonTop && b.popAt == nil { actors[i].popAt = tick + Play.popInterval }
            }
        }
        for balloon in actors where balloon.kind == .balloon && (balloon.popAt ?? .max) <= tick {
            emit(.pop, balloon)
            pop(balloon.id)
        }
    }
}
