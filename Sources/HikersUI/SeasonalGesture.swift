import Foundation
import HikersCore

/// A display-only gesture. The original actor is still used for hit testing, play and recording.
struct SeasonalGesture {
    static let interval = 13 * Simulation.frequency
    static let duration = 2 * Simulation.frequency
    let actor: Actor
    let item: Motif?
    let point: CGPoint
    let alpha: Double
    var itemSize: Double {
        switch item {
        case .bean: 10
        case .longCandy: 42
        default: 26
        }
    }

    init?(frame: Frame, day: Almanac, quiet: Bool) {
        let elapsed = frame.tick - 4 * Simulation.frequency
        guard !quiet, elapsed >= 0, !frame.actors.isEmpty else { return nil }
        let cycle = elapsed / Self.interval
        let offset = elapsed % Self.interval
        guard offset < Self.duration else { return nil }
        let count = frame.actors.count
        let start = (cycle + day.seed) % count
        guard
            let index = frame.actors.indices.lazy.map({ (start + $0) % count })
                .first(where: { frame.actors[$0].canGreet })
        else { return nil }
        var a = frame.actors[index]
        let progress = Double(offset) / Double(Self.duration)
        let amount = sin(progress * .pi)
        alpha = min(1, amount * 3)
        var prop: Motif?
        var dx = 19.0, dy = -31.0
        let mark = day.festival?.today == true ? day.motif : day.weekly
        switch mark {
        case .mochi:
            a.angle = 0.52 * amount * a.facing
        case .mask:
            a.action = .wave
            prop = .bean
            dx += progress * 52
            dy -= amount * 34
        case .chocolate, .candy, .longCandy, .cake, .dumplings, .noodles, .carnation, .rose:
            prop = mark == .cake ? .strawberry : mark
            if mark == .carnation || mark == .rose {
                a.action = .wave
                dy -= amount * 36
            } else if mark == .noodles || mark == .dumplings {
                a.action = .snack
                dy -= 5 * sin(progress * .pi * 4)
            } else if mark == .candy {
                dx += amount * 11
            }
        case .pumpkin:
            a.action = .air
            a.position.y -= 17 * amount
        case .peak, .carp, .swallow, .butterfly, .dragonfly:
            a.action = .wave
        case .sakura, .cherry, .petals, .diamond, .maple, .falling, .crimson, .flake, .snow:
            prop = mark == .diamond ? .plum : mark
            dy = -84 + 13 * amount
            dx = 8 + 12 * progress
            a.angle = sin(progress * .pi * 6) * amount * 0.13
        default:
            a.angle = -0.28 * amount * a.facing
        }
        actor = a
        item = prop
        point = a.position.offset(a.facing * dx, dy)
    }
}
