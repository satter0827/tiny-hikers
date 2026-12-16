import Foundation

/// Only the saved layout predating named item kinds. New snapshots always encode Simulation.
package struct NumberedLayout: Decodable {
    struct Piece: Decodable {
        let id, kind: Int
        let pace: Double
        let position: CGPoint
        let floor: Int?
        let action: Action
        let facing: Double
        let velocity: CGPoint
        let angle, effect: Double
        let span: Ridge?
        let goal: CGPoint?
        let target, lastTarget, carriedBy: Int?
        let wait, cooldown: Double
    }
    let size: CGSize
    let paths: [Ridge]
    let actors: [Piece]
    let serial, tick: Int
    let seed: UInt64
    let impact: Bool
    let pendingImpact: Bool?
    let held: [Int]
    let dragSpeed: CGPoint
    let pickup: Piece?

    package func convert() throws -> Simulation {
        let kinds: [Kind] = [.red, .yellow, .green, .rice, .tent, .ball, .spring, .bridge]
        let removedFlag = 8
        guard held.isEmpty, pickup == nil, dragSpeed == .zero,
            actors.count <= Simulation.peopleLimit + Simulation.itemLimit,
            Set(actors.map(\.id)).count == actors.count
        else { throw ImportError.invalidLayout }
        let retired = Set(actors.filter { $0.kind == removedFlag }.map(\.id))
        var game = Simulation(layout: self)
        for old in actors where old.kind != removedFlag {
            guard kinds.indices.contains(old.kind) else { throw ImportError.invalidLayout }
            let kind = kinds[old.kind]
            var a = Actor(
                id: old.id, kind: kind, pace: old.pace, position: old.position, floor: old.floor,
                action: old.action, facing: old.facing, velocity: old.velocity, angle: old.angle,
                effect: old.effect, span: old.span)
            if kind.person { a.personality.slot = game.freeSlot(for: kind) }
            a.goal = old.goal; a.wait = old.wait; a.cooldown = old.cooldown
            a.target = old.target.flatMap { retired.contains($0) ? nil : $0 }
            a.lastTarget = old.lastTarget.flatMap { retired.contains($0) ? nil : $0 }
            a.carriedBy = old.carriedBy
            game.actors.append(a)
        }
        return game
    }

    private enum ImportError: Error { case invalidLayout }
}
