import Foundation
import CoreGraphics

extension Simulation {
    public mutating func step() {
        tick += 1; impact = pendingImpact == true; pendingImpact = nil
        if let lost, tick - lost.tick > Play.deadline { self.lost = nil }
        if signal != nil && ripple == nil { signal = nil }
        handleTouch()
        prepareGroup()
        swayBridges()
        mechanisms()
        // A rope or balloon already in reach takes priority over a spontaneous hop.
        autoAttach()
        let ground = floors
        var gone: [Int] = []
        var recovered: [(Kind, CGPoint)] = []
        for i in actors.indices {
            actors[i].effect = max(0, actors[i].effect - Self.dt)
            actors[i].cooldown = max(0, actors[i].cooldown - Self.dt)
            actors[i].grace = max(0, actors[i].grace - Self.dt)
            actors[i].contactDelay = max(0, actors[i].contactDelay - Self.dt)
            if actors[i].kind.person && actors[i].action != .dangling {
                actors[i].personality.mood *= 0.995
            }
            if actors[i].effect == 0 { actors[i].landingImpact = 0 }
            if actors[i].kind == .bridge || actors[i].action == .dangling { continue }
            if actors[i].support != nil { ride(i); continue }
            if actors[i].kind == .balloon { continue }
            var a = actors[i]
            if let owner = a.carriedBy {
                if !actors.contains(where: {
                    $0.id == owner
                        && ($0.action == .snack
                            || ($0.kind == .green && ($0.floor == nil || $0.landingImpact > 0) && $0.visible))
                }) {
                    a.launch(CGPoint(x: random() * 200 - 100, y: -160))
                }
            } else if let peril = a.peril {
                updatePeril(&a)
                if case .returning(let trip) = peril, let gift = trip.gift, a.settled {
                    recovered.append((gift, a.position.offset(0, -42)))
                }
            } else if let floor = a.floor {
                if a.kind.loose {
                    roll(&a, on: ground[floor])
                } else if a.kind.person {
                    if a.wait > 0 { a.wait -= Self.dt } else { walk(&a, on: floor, ground) }
                }
            } else {
                fly(&a, ground)
                if a.position.y - a.kind.height > size.height {
                    if a.kind.person { disappear(&a) } else { gone.append(a.id) }
                }
            }
            actors[i] = a
        }
        contacts()
        for id in gone {
            if let item = remove(id) { lost = LostGear(kind: item.kind, tick: tick) }
        }
        for (kind, p) in recovered { drop(kind, at: p, handOff: false) }
        spreadOut(on: ground, maxShift: 2)
        for i in actors.indices {
            if actors[i].kind == .balloon && actors[i].action != .dangling { moveBalloon(i) }
            if let id = actors[i].carriedBy, let owner = actors.first(where: { $0.id == id }) {
                actors[i].position = owner.position.offset(owner.facing * 22, -9)
            }
        }
    }

    private func roll(_ a: inout Actor, on r: Ridge) {
        a.velocity.x = (a.velocity.x + r.slope(a.position.x).bounded(-2, 2) * 4) * 0.95
        let next = a.position.x + a.velocity.x * Self.dt
        a.angle = (a.angle + a.velocity.x * Self.dt / 16).truncatingRemainder(dividingBy: 2 * .pi)
        if next < r.left || next > r.right {
            a.position.x = next; a.position.y = r.at(next).y + 1
            a.launch(CGPoint(x: a.velocity.x, y: 0))
        } else {
            a.position = r.at(next)
        }
    }

    private mutating func fly(_ a: inout Actor, _ ground: [Ridge]) {
        let old = a.position
        let n = a.kind.person ? actors.filter { $0.tether == a.id }.count : 0
        if n >= 2 {
            a.velocity.y = n == 2 ? 0 : -83
            a.velocity.x *= 0.92
        } else {
            a.velocity.y += Self.gravity * Self.dt
            if n == 1 { a.velocity.y = min(a.velocity.y, 85) }
        }
        a.position = old.offset(a.velocity.x * Self.dt, a.velocity.y * Self.dt)
        let margin = min(20.0, max(0, min(old.x, size.width - old.x)))
        if a.position.x < margin || a.position.x > size.width - margin {
            a.position.x = a.position.x.bounded(margin, size.width - margin)
            if (a.position.x - size.width / 2) * a.velocity.x > 0 { a.velocity.x *= -0.64 }
        }
        let ceiling = a.kind.height + (n > 0 ? 60 : 0)
        if a.position.y < ceiling && a.velocity.y < 0 {
            a.position.y = old.y
            a.velocity.y = 0
        }
        if a.kind.person {
            a.angle += (a.velocity.x / 38 + a.turn) * Self.dt
            a.turn *= 0.98
        } else if a.kind.loose {
            a.angle += a.velocity.x * Self.dt / 15
        }
        if n >= 2 { return }
        let foot = ground.landing(from: old, to: a.position)
        let board = boardHit(a, from: old)
        if catchOnFinger(&a, from: old, before: min(foot?.point.y ?? .infinity, board?.1.y ?? .infinity)) {
            return
        }
        if let (k, point) = board, point.y <= (foot?.point.y ?? .infinity) {
            onBoard(&a, k, hitX: point.x, impact: a.velocity.y)
            return
        }
        if let foot {
            let speed = a.velocity
            a.land(foot, continuing: true)
            Trace.current?.record(
                .landed, reason: .contact, Evidence(tick: tick, actor: a.id, floor: foot.index))
            if !a.kind.person && !a.kind.loose {
                if a.kind == .rope { a.length = ropeLength(at: foot.point) }
                a.effect = Play.landingDuration
                attract(id: a.id); impact = true
                return
            }
            if a.cooldown <= 0 && a.grace <= 0,
                let pad = actors.firstIndex(where: {
                    $0.kind == .spring && $0.settled && $0.floor == foot.index
                        && $0.position.distance(to: foot.point) < Play.padRadius
                })
            {
                bounce(&a, pad, speed: speed)
            } else if a.kind.loose {
                a.velocity.x = speed.x * 0.72
                if speed.y > 110 {
                    a.launch(CGPoint(x: a.velocity.x, y: -speed.y * (a.kind == .ball ? 0.73 : 0.34)))
                } else {
                    attract(id: a.id)
                }
            } else {
                a.landingImpact = speed.y
                a.effect = Play.landingDuration
                if speed.y > Play.shock {
                    impact = true
                    a.action = a.kind == .red ? .wave : .idle
                    a.wait = 0.32
                }
                if a.afterPlay {
                    a.afterPlay = false
                    if a.enthusiasm > 0.25 {
                        a.action = .wave; a.wait = 0.85
                    } else if a.enthusiasm < -0.15 {
                        a.goal = ground[foot.index].at(a.position.x - a.facing * 45)
                        a.wait = 0.36; a.peeking = true
                    }
                }
            }
        } else {
            catchEdge(&a, from: old)
        }
    }

    /// Resolve each pair at most once, after all bodies have advanced.
    private mutating func contacts() {
        let bodies = actors.indices.filter {
            let a = actors[$0]
            return (a.kind.person || a.kind.loose) && a.visible && a.action != .dangling && a.carriedBy == nil
                && a.grace <= 0 && a.contactDelay <= 0
        }
        for i in bodies where actors[i].contactDelay <= 0 && actors[i].peril == nil {
            let a = actors[i]
            let landed = a.landingImpact > Play.shock && a.effect == Play.landingDuration
            let thrown = abs(a.velocity.x) > 145 || (a.kind == .ball && a.velocity.y > 225)
            guard landed || thrown else { continue }
            for j in bodies where i != j && actors[j].contactDelay <= 0 {
                let b = actors[j]
                if case .returning = b.peril { continue }
                let direction = b.position.x < a.position.x ? -1.0 : 1.0
                if landed {
                    guard b.floor == a.floor || b.peril != nil,
                        b.position.distance(to: a.position) < Play.impactRadius
                    else { continue }
                } else {
                    let dx = b.center.x - a.center.x, dy = b.center.y - a.center.y
                    guard hypot(dx, dy) < 32, dx * a.velocity.x + dy * a.velocity.y > 0 else { continue }
                }
                let strength = landed ? a.landingImpact : min(640, hypot(a.velocity.x, a.velocity.y))
                actors[j].launch(
                    CGPoint(x: direction * min(190, 70 + strength * 0.19), y: -min(245, 95 + strength * 0.24))
                )
                Trace.current?.record(
                    .supportChanged, reason: .impact,
                    Evidence(tick: tick, actor: b.id, related: a.id, previousFloor: b.floor, action: .air))
                actors[j].contactDelay = 0.20
                if !landed {
                    actors[i].velocity.x *= -0.46
                    actors[i].velocity.y = -max(110, strength * 0.45)
                    actors[i].contactDelay = 0.20
                    impact = true
                    break
                }
            }
        }
    }

    mutating func bounce(_ a: inout Actor, _ i: Int, speed: CGPoint = .zero) {
        Trace.current?.record(
            .bounced, reason: .contact,
            Evidence(tick: tick, actor: a.id, related: actors[i].id, previousFloor: a.floor))
        let offset = (a.position.x - actors[i].position.x) / Play.padRadius
        let lift = min(Play.maxLift, 415 + max(0, speed.y) * 0.54)
        let direction = abs(offset) < 0.08 && speed.x == 0 ? a.facing * 0.13 : offset
        a.launch(CGPoint(x: (speed.x * 0.58 + direction * 210).bounded(-340, 340), y: -lift))
        a.cooldown = 0.33
        actors[i].effect = 0.3
        impact = true
        attract(id: actors[i].id, excluding: a.id)
    }
}
