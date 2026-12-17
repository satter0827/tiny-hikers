import CoreGraphics
import Foundation

public enum Kind: String, CaseIterable, Codable, Sendable {
    case red, yellow, green, rice, tent, ball, spring, bridge, seesaw, rope, balloon
    public var person: Bool { self == .red || self == .yellow || self == .green }
    public var loose: Bool { self == .ball || self == .rice }
    public var height: Double {
        switch self {
        case .rice: 25
        case .ball: 34
        case .tent: 58
        case .spring: 33
        case .bridge: 40
        case .seesaw: 32
        case .rope: 34
        case .balloon: 48
        default: 72
        }
    }
}
public enum Action: String, Codable, Sendable {
    case idle, walk, air, sleep, snack, wave, dangling
}

public struct Actor: Identifiable, Codable, Equatable, Sendable {
    public internal(set) var id: Int
    public let kind: Kind
    public let pace: Double
    public var position: CGPoint
    public var floor: Int?
    public var action: Action = .idle
    public var facing = 1.0
    public var velocity = CGPoint.zero
    public var angle = 0.0
    public var effect = 0.0
    public var span: Ridge?
    public internal(set) var peril: Peril?
    public internal(set) var support: Int?
    public internal(set) var tether: Int?
    public internal(set) var length = 0.0
    public internal(set) var turn = 0.0
    public internal(set) var landingImpact = 0.0
    public internal(set) var lastReturn: ReturnStyle?
    var grace = 0.0
    var contactDelay = 0.0
    var rideTime = 0.0
    public var visible: Bool {
        if case .absent = peril { return false }
        return true
    }
    var available: Bool {
        visible && peril == nil && action != .dangling && carriedBy == nil && tether == nil
    }
    var settled: Bool { available && floor != nil && support == nil }
    public var ropeEnd: CGPoint { position.offset(sin(angle) * length, cos(angle) * length) }
    public var pivot: CGPoint { position.offset(0, -kind.height * 0.62) }
    public func seat(_ dx: Double) -> CGPoint { pivot.offset(dx, tan(angle) * dx) }

    public internal(set) var personality = Personality()
    public internal(set) var reaching = false
    public internal(set) var onFinger = false
    public internal(set) var peeking = false
    var responding = false
    var afterPlay = false
    var goal: CGPoint?
    var target: Int?
    var lastTarget: Int?
    var wait = 0.0
    var cooldown = 0.0
    public internal(set) var carriedBy: Int?
    var passer: Int?
    var receiver: Int?
    package var popAt: Int?
    var transfers = 0
    var doorway: Int?
    public var enteringTent: Double {
        doorway == nil ? 0 : (1 - wait / Camp.entry).bounded(0, 1)
    }
    public var center: CGPoint { position.offset(0, -kind.height / 2) }
}

public struct Simulation: Codable, Sendable {
    // Save the walk in progress, but never resume the tap sequence that started it.
    private enum CodingKeys: String, CodingKey {
        case size, paths, actors, tick, groupReturn
        case serial, seed, held, pickup, hand, obstacle
    }

    public static let peopleLimit = 12, itemLimit = 24
    public static let frequency = 60
    static let dt = 1.0 / Double(frequency), gravity = 920.0
    public let size: CGSize
    public private(set) var paths: [Ridge]
    public internal(set) var actors: [Actor] = []
    public internal(set) var tick = 0
    public internal(set) var sounds = [SoundEvent]()
    package internal(set) var pendingSounds = [SoundEvent]()
    var lastStepSound = -Simulation.frequency
    var exits: [Int: Exit] = [:]
    public var isThrowing: Bool { !exits.isEmpty }
    public internal(set) var departed: Actor?
    struct Exit: Equatable, Sendable {
        let bounds: CGRect
        let original: Actor
    }
    package var bursts: [Burst] = []
    var aiming: (id: Int, until: Int)?
    var groupReturn: ReturnStyle?

    var serial = 0
    private var seed: UInt64
    var held: [Int] = []
    private var pickup: Actor?
    var hand = Hand()
    var signal: Signal?
    public var grabbed: Int? { held.first }
    public var obstacle: CGPoint?
    public var floors: [Ridge] { paths + actors.compactMap(\.span) }
    public var population: Int { actors.filter(\.kind.person).count }

    package var isRestorable: Bool {
        let ids = Set(actors.map(\.id))
        let owners = actors.compactMap(\.carriedBy)
        let people = Set(actors.filter { $0.kind.person && $0.visible }.map(\.id))
        let ground = floors
        // Decoding bypasses the checks in add, grab and Ridge.init.
        guard size.width > 0, size.height > 0, !paths.isEmpty, held.isEmpty, pickup == nil,
            hand == Hand(), population <= Self.peopleLimit,
            Kind.allCases.filter(\.person).allSatisfy({ kind in
                let slots = actors.filter { $0.kind == kind }.map { $0.personality.slot }
                return Set(slots).count == slots.count
            }), actors.count - population <= Self.itemLimit,
            ids.count == actors.count, Set(owners).count == owners.count, serial >= 0, serial <= Int32.max,
            tick >= 0, tick < Int.max / 2,
            ground.allSatisfy({ ridge in
                Ridge(ridge.points) == ridge
                    && ridge.points.allSatisfy {
                        (0...size.width).contains($0.x) && (0...size.height).contains($0.y)
                    }
            })
        else { return false }
        return actors.allSatisfy { a in
            a.id > 0 && a.id <= serial && a.action != .dangling
                && (a.floor.map { ground.indices.contains($0) } ?? true)
                && (a.kind == .bridge) == (a.span != nil)
                && a.validMotion(in: self) && a.personality.valid && !a.onFinger
                && (a.carriedBy.map {
                    a.kind.loose && people.contains($0) && a.floor == nil && a.support == nil
                } ?? true)
        }
    }

    public init(paths: [Ridge], aspect: Double, seed: UInt64 = .random(in: 1...UInt64.max)) {
        let top = paths.lazy.flatMap(\.points).map { Double($0.y) }.min() ?? Terrain.headroom
        let scale = Terrain.headroom / top.bounded(Terrain.minimumTop, Terrain.headroom)
        self.paths = scale == 1 ? paths : paths.map { $0.scaled(by: scale) }
        size = Terrain.size(aspect: aspect, shortSide: Terrain.baseSide * scale)
        self.seed = seed
    }

    /// The top edge of the empty print is both the visible border and the only walking surface.
    public static let printBounds = CGRect(x: 44, y: 124, width: Terrain.baseSide - 88, height: 222)

    public static func onFrame(seed: UInt64 = .random(in: 1...UInt64.max)) -> Simulation {
        Trace.current?.record(.frameOpened, .notice, Evidence(tick: 0, seed: seed))
        let edge = Ridge([printBounds.origin, CGPoint(x: printBounds.maxX, y: printBounds.minY)])!
        var game = Simulation(paths: [edge], aspect: 1, seed: seed)
        func point(_ fraction: Double) -> CGPoint { edge.at(edge.left + edge.width * fraction) }
        game.add(.red, at: point(0.16))
        game.add(.yellow, at: point(0.52))
        game.add(.green, at: point(0.82))
        game.actors[0].goal = point(0.39)
        game.actors[1].goal = point(0.66)
        game.actors[2].action = .sleep
        game.actors[2].wait = 3
        return game
    }

    public init(sample: Backdrop, seed: UInt64 = .random(in: 1...UInt64.max)) {
        self.init(paths: sample.paths, aspect: 852.0 / 1846, seed: seed)
        Trace.current?.record(.sample, .notice, Evidence(tick: tick, sample: sample, seed: seed))
        let positions: [Double]
        switch sample {
        case .cat:
            positions = [44, 271, 162]
            add(.spring, at: paths[1].at(232))
            add(.tent, at: paths[0].at(127))
            add(.rice, at: paths[0].at(325))
        case .flan:
            positions = [80, 140, 193]
        case .dogs:
            positions = [206, 52, 337]
            addBridge(from: paths[0].at(134), to: paths[1].at(267))
            add(.spring, at: paths[0].at(97))
            add(.rope, at: paths[0].at(145))
        }
        for (kind, x) in zip([Kind.red, .yellow, .green], positions) {
            let ridge =
                sample == .dogs && kind == .red
                ? floors.last! : paths[sample == .dogs && kind == .green ? 1 : 0]
            add(kind, at: ridge.at(x))
        }
        if sample == .flan { add(.seesaw, at: paths[2].at(245)) }
        if sample == .cat {
            let food = actors.first(where: { $0.kind == .rice })?.id
            for i in actors.indices {
                switch actors[i].kind {
                case .green: actors[i].action = .sleep; actors[i].wait = 1.4
                case .yellow: actors[i].target = food
                case .red: actors[i].action = .wave; actors[i].wait = 1.2
                default: break
                }
            }
        }
        if sample == .dogs { add(.green, at: paths[0].at(97)) }
    }

    mutating func random() -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double(seed >> 11) / 9007199254740992
    }

    public func canAdd(_ kind: Kind) -> Bool {
        kind.person ? population < Self.peopleLimit : actors.count - population < Self.itemLimit
    }

    /// Only initial scenery and fixtures are placed directly on a surface.
    @discardableResult mutating func add(_ kind: Kind, at p: CGPoint) -> Int? {
        if kind == .bridge { return addBridge(from: p.offset(-65, 0), to: p.offset(65, 0)) }
        guard let foot = floors.nearest(p), kind != .rope || canHangRope(at: foot.point),
            let id = spawn(kind, at: foot.point)
        else { return nil }
        actors[actors.count - 1].land(foot)
        if kind == .rope { actors[actors.count - 1].length = ropeLength(at: foot.point) }
        if !kind.person { attract(to: actors[actors.count - 1]) }
        return id
    }

    private mutating func spawn(_ kind: Kind, at point: CGPoint, reserving saved: Actor? = nil) -> Int? {
        guard canAdd(kind) else { return nil }
        serial += 1
        let pace = (kind == .green ? 47.0 : kind == .red ? 68 : 57) * (0.8 + random() * 0.4)
        var actor = Actor(id: serial, kind: kind, pace: pace, position: point)
        if kind.person { actor.personality.slot = freeSlot(for: kind, reserving: saved) }
        actor.facing = point.x < size.width / 2 ? 1 : -1
        actor.effect = 0.35
        actor.launch(.zero)
        actors.append(actor)
        return serial
    }

    // A named action still targets the same hiker if the group moves or overlaps.
    package mutating func give(_ kind: Kind, to personID: Int) -> Int? {
        guard let i = actors.firstIndex(where: { $0.id == personID }),
            canGive(kind, to: actors[i]),
            let id = spawn(kind, at: actors[i].center)
        else { return nil }
        attach(actors.count - 1, to: i)
        return id
    }

    @discardableResult public mutating func drop(
        _ kind: Kind, at p: CGPoint, velocity: CGPoint = .zero, handOff: Bool = true, feeling: Double = 0,
        reserving saved: Actor? = nil
    )
        -> Int?
    {
        guard kind != .bridge, !paths.isEmpty else { return nil }
        let point = CGPoint(x: p.x.bounded(0, size.width), y: p.y.bounded(0, size.height))
        let recipient = handOff ? recipient(for: kind, near: point) : nil
        if kind == .rope && ropeAnchor(near: point, handOff: handOff) == nil { return nil }
        guard let id = spawn(kind, at: point, reserving: saved) else { return nil }
        let i = actors.count - 1
        if kind.person {
            actors[i].personality.feel(feeling, newborn: true)
            actors[i].afterPlay = feeling != 0
        }
        if let recipient {
            attach(i, to: recipient)
        } else {
            actors[i].launch(kind == .rope ? .zero : throwSpeed(velocity))
            aim(at: id)
        }
        if handOff && kind != .rope && velocity != .zero {
            cue(.throwing, actors[i], hypot(velocity.x, velocity.y) / 640)
        }
        return id
    }

    public func preview(_ kind: Kind, feeling: Double, reserving saved: Actor? = nil) -> Actor {
        var actor = Actor(id: serial + 1, kind: kind, pace: 0, position: .zero)
        actor.personality.slot = freeSlot(for: kind, reserving: saved)
        actor.personality.feel(feeling, newborn: true)
        actor.action = feeling > 0.2 ? .dangling : feeling < -0.2 ? .sleep : .idle
        return actor
    }

    func throwSpeed(_ v: CGPoint) -> CGPoint {
        CGPoint(x: v.x.bounded(-460, 460), y: v.y.bounded(-610, 500))
    }

    @discardableResult public mutating func addBridge(from: CGPoint, to: CGPoint) -> Int? {
        guard canAdd(.bridge), let a = paths.nearest(from), let b = paths.nearest(to),
            let span = Terrain.bridge(a.point, b.point, height: size.height)
        else { return nil }
        return addBridge(span)
    }

    @discardableResult package mutating func addBridge(_ span: Ridge) -> Int? {
        guard canAdd(.bridge), !overlapsBridge(span) else { return nil }
        serial += 1
        let middle = span.at((span.left + span.right) / 2)
        actors.append(Actor(id: serial, kind: .bridge, pace: 0, position: middle, span: span))
        return serial
    }

    package var scenery: Simulation {
        var copy = self
        copy.cancelTouch()
        for member in copy.actors where member.kind.person { _ = copy.remove(member.id) }
        copy.exits = [:]; copy.departed = nil; copy.sounds = []; copy.pendingSounds = []
        copy.bursts = []; copy.aiming = nil; copy.signal = nil; copy.groupReturn = nil
        return copy
    }

    public mutating func moveTeam(from old: Simulation) {
        guard !paths.isEmpty else { return }
        let team = old.actors.filter(\.kind.person)
        self = scenery
        serial = max(serial, old.serial)
        // A saved layout may predate the current team. Reassign only conflicting gear IDs.
        let people = Set(team.map(\.id))
        for i in actors.indices where people.contains(actors[i].id) {
            let previous = actors[i].id
            serial += 1
            actors[i].id = serial
            for j in actors.indices where actors[j].support == previous { actors[j].support = serial }
        }
        for (i, member) in team.enumerated() {
            let path = i % paths.count
            let r = paths[path]
            let fraction = Double(i / paths.count + 1) / Double((team.count - 1 - path) / paths.count + 2)
            var walker = Actor(
                id: member.id, kind: member.kind, pace: member.pace,
                position: r.at(r.left + r.width * fraction), floor: path)
            walker.personality = member.personality
            if i == 0 {
                let direction = fraction < 0.5 || random() < 0.5 ? -1.0 : 1.0
                walker.goal = r.at(walker.position.x + direction * (40 + 60 * random()))
            }
            actors.append(walker)
        }
        spreadOut(on: paths)
    }

    public mutating func edit(_ lines: [Ridge]) {
        guard !lines.isEmpty else { return }
        cancelTouch()
        let retained = paths.map { lines.firstIndex(of: $0) }
        for id in actors.filter({ $0.span != nil }).map(\.id) { remove(id) }
        paths = lines
        for i in actors.indices {
            if let f = actors[i].floor {
                if let kept = retained[f] { actors[i].floor = kept } else { detach(i) }
            } else if let peril = actors[i].peril {
                if let remapped = peril.remapping(retained) {
                    actors[i].peril = remapped
                } else {
                    detach(i)
                }
            }
        }
        spreadOut(on: paths)
    }

    public func hit(at p: CGPoint, radius: Double) -> Int? {
        var distance = Double.infinity, found: Int?
        for a in actors where a.visible && a.carriedBy == nil {
            let d = a.span.map { $0.at(p.x).distance(to: p) } ?? a.center.distance(to: p)
            let distanceToGear =
                a.kind == .rope && a.floor != nil
                ? a.distanceToRope(p)
                : a.kind == .seesaw
                    ? a.seat((p.x - a.position.x).bounded(-Play.arm, Play.arm)).distance(to: p) : d
            let priority = distanceToGear + (a.kind.person ? 0 : 6)
            if distanceToGear <= max(radius, a.kind.height * 0.53), priority <= distance {
                found = a.id; distance = priority
            }
        }
        return found
    }

    @discardableResult public mutating func remove(_ id: Int) -> Actor? {
        guard let index = actors.firstIndex(where: { $0.id == id }) else { return nil }
        let original = held.first == id ? pickup : nil
        if held.contains(id) {
            if original != nil { held.removeFirst() }
            finishTouch(velocity: .zero, feeling: nil)
        }
        disconnect(id)
        let removed = actors[index]
        liftBridge(at: index)
        actors.remove(at: index)
        if let owner = removed.tether { positionBalloons(of: owner) }
        return original ?? removed
    }

    // Bridge decks follow the photo paths, in actor order. Removing a deck
    // releases its riders and renumbers every later deck exactly once.
    private func deckIndex(at index: Int) -> Int {
        paths.count + actors.prefix(index).compactMap(\.span).count
    }

    private mutating func liftBridge(at index: Int) {
        guard actors[index].span != nil else { return }
        let deck = deckIndex(at: index)
        actors[index].span = nil
        for i in actors.indices {
            guard let floor = actors[i].floor, floor >= deck else { continue }
            if floor == deck { detach(i) } else { actors[i].floor = floor - 1 }
        }
    }

    mutating func disconnect(_ id: Int, keepingSnack: Bool = false) {
        invalidateFlight(id)
        for i in actors.indices {
            if actors[i].target == id { actors[i].target = nil; actors[i].wait = 0 }
            if actors[i].doorway == id { actors[i].doorway = nil; actors[i].wait = 0.4 }
            if actors[i].passer == id { actors[i].passer = nil; actors[i].receiver = nil }
            if actors[i].receiver == id { actors[i].receiver = nil }
            if (actors[i].carriedBy == id && (!keepingSnack || actors[i].kind != .rice))
                || actors[i].support == id
                || actors[i].tether == id
            {
                actors[i].launch(.zero)
            }
        }
    }

    private mutating func detach(_ i: Int) {
        disconnect(actors[i].id)
        actors[i].launch(.zero)
    }

    package func canRestore(_ actor: Actor) -> Bool {
        guard canAdd(actor.kind), !actors.contains(where: { $0.id == actor.id }) else { return false }
        if let span = actor.span { return !overlapsBridge(span) }
        return true
    }

    @discardableResult public mutating func restore(_ actor: Actor) -> Bool {
        guard canRestore(actor) else { return false }
        var copy = actor
        if copy.kind.person,
            let duplicate = actors.firstIndex(where: {
                $0.kind == copy.kind && $0.personality.slot == copy.personality.slot
            })
        {
            actors[duplicate].personality.slot = freeSlot(for: copy.kind)
        }
        if copy.span == nil {
            copy.land(floors.nearest(actor.position)!)
            if copy.kind == .rope {
                guard canHangRope(at: copy.position) else { return false }
                copy.length = ropeLength(at: copy.position)
            }
            if copy.kind == .balloon { copy.position = actor.position; copy.launch(.zero) }
        }
        actors.append(copy)
        return true
    }

    public mutating func tap(_ id: Int) {
        guard let i = actors.firstIndex(where: { $0.id == id }) else { return }
        guard actors[i].visible else { return }
        invalidateFlight(id)
        cue(actors[i].kind == .balloon ? .pop : .grab, actors[i])
        if actors[i].kind == .balloon { pop(id); return }
        actors[i].doorway = nil
        if actors[i].kind.person, actors.contains(where: { $0.tether == id }) {
            actors[i].launch(CGPoint(x: actors[i].facing * 72, y: -278))
            return
        }
        if actors[i].support != nil {
            dismount(i); return
        }
        if actors[i].peril != nil {
            actors[i].launch(CGPoint(x: actors[i].facing * 55, y: -100))
            actors[i].cooldown = 0.6
            return
        }
        let dice = random()
        if actors[i].kind.person && actors[i].floor == nil {
            actors[i].velocity.x += actors[i].facing * 72
            actors[i].angle += 0.42
        } else if actors[i].kind.person {
            if dice < 0.55 {
                actors[i].launch(CGPoint(x: actors[i].facing * (dice * 160 + 20), y: -240 - dice * 200))
            } else {
                actors[i].action = dice < 0.8 ? .wave : .sleep
                actors[i].wait = 1 + dice
                actors[i].target = nil
            }
        } else {
            if actors[i].kind.loose { actors[i].launch(CGPoint(x: dice * 380 - 190, y: -340)) }
            attract(to: actors[i])
        }
        actors[i].effect = 0.42
    }

    public mutating func grab(_ id: Int) {
        guard let a = actors.first(where: { $0.id == id }) else { return }
        guard a.visible, held.isEmpty else { return }
        signal = nil
        cue(.grab, a)
        held = [id]; pickup = a
        disconnect(id, keepingSnack: a.kind == .green)
    }

    public mutating func drag(
        to p: CGPoint, feeling: Double = 0, paused: Bool = false, viewport: CGRect? = nil
    ) {
        guard let i = actors.firstIndex(where: { $0.id == grabbed }) else { return }
        var point = Terrain.confined(p, in: size)
        if let viewport {
            point.x = p.x.bounded(min(0, viewport.minX), max(size.width, viewport.maxX))
        }
        if hand.grip == nil {
            liftBridge(at: i)
            suspend(i)
            actors[i].position = point
        }
        if !actors[i].kind.person || paused { actors[i].position = point }
        hand.grip = point
        if actors[i].kind.person, let pickup {
            actors[i].personality.mood = feeling == 0 ? pickup.personality.mood : feeling
        }
    }

    public mutating func cancelTouch() {
        signal = nil
        if let pickup, let i = actors.firstIndex(where: { $0.id == grabbed }) {
            actors[i].personality = pickup.personality
        }
        finishTouch(velocity: .zero, feeling: nil)
    }

    @discardableResult public mutating func release(
        velocity: CGPoint = .zero, feeling: Double = 0, viewport: CGRect? = nil, screenScale: Double = 1
    ) -> Bool {
        departed = nil
        if let pickup {
            let speed = hypot(velocity.x, velocity.y)
            if pickup.kind != .rope && speed > 70 { cue(.throwing, pickup, speed / 640) }
            if let grip = hand.grip, let viewport, abs(velocity.x) * screenScale >= Play.exitSpeed,
                abs(velocity.x) > abs(velocity.y) * 0.7
            {
                if pickup.kind == .bridge || pickup.kind == .balloon || pickup.kind == .rope {
                    // These attach on release. Only an outward flick next to the screen edge can remove one.
                    let distance = velocity.x < 0 ? grip.x - viewport.minX : viewport.maxX - grip.x
                    if distance <= abs(throwSpeed(velocity).x) * Play.exitHorizon {
                        let removed = remove(pickup.id)
                        departed = removed
                        return true
                    }
                } else {
                    exits[pickup.id] = Exit(bounds: viewport, original: pickup)
                }
            }
        }
        let id = grabbed
        let accepted = finishTouch(
            velocity: velocity, feeling: feeling, viewport: viewport, scale: screenScale)
        if accepted, let id { aim(at: id) }
        return accepted
    }

    @discardableResult private mutating func finishTouch(
        velocity: CGPoint, feeling: Double?, viewport: CGRect? = nil, scale: Double = 1
    ) -> Bool {
        let cancelled = feeling == nil
        obstacle = nil
        defer { held = []; pickup = nil; hand = Hand() }
        endContact(cancelled ? .zero : velocity)
        for i in actors.indices where held.contains(actors[i].id) {
            let a = actors[i]
            if let pickup, pickup.span != nil {
                guard a.span == nil else { continue }
                let index = deckIndex(at: i)
                for j in actors.indices {
                    if let floor = actors[j].floor, floor >= index { actors[j].floor = floor + 1 }
                }
                let photo = CGRect(origin: .zero, size: size)
                let view = photo.intersection(viewport ?? photo)
                guard !cancelled, view.contains(a.position),
                    let current = bridge(near: a.position, in: view, scale: scale)
                else {
                    actors[i] = pickup
                    return cancelled
                }
                actors[i].span = current
                actors[i].position = current.at((current.left + current.right) / 2)
                actors[i].action = .idle; actors[i].angle = 0
            } else if a.kind.person {
                let direct = a.id == grabbed
                if direct, let feeling {
                    actors[i].personality.feel(feeling)
                    actors[i].afterPlay = true
                }
                let speed =
                    direct && velocity != .zero
                    ? CGPoint(
                        x: velocity.x * 0.68 + a.velocity.x * 0.32, y: velocity.y * 0.68 + a.velocity.y * 0.32
                    ) : a.velocity
                if exits[a.id] != nil, let grip = hand.grip {
                    // The final finger sample may be ahead of the last physics step.
                    actors[i].position.x = grip.x
                } else if !(0...size.width).contains(a.position.x) {
                    actors[i].position = Terrain.confined(a.position, in: size)
                }
                actors[i].launch(cancelled ? .zero : throwSpeed(speed))
                actors[i].turn = cancelled ? 0 : a.turn
            } else if !(0...size.width).contains(a.position.x), exits[a.id] == nil, let pickup {
                actors[i] = pickup
                if pickup.kind == .balloon { resumeBalloon(i) }
            } else if a.kind == .rope && (cancelled || ropeAnchor(near: a.position) == nil) {
                if let pickup { actors[i] = pickup }
                return false
            } else if let target = recipient(for: a.kind, near: a.position) {
                attach(i, to: target)
            } else {
                actors[i].launch(a.kind == .rope ? .zero : throwSpeed(velocity))
            }
        }
        return true
    }
}

extension Actor {
    mutating func clearConnections() {
        receiver = nil; popAt = nil
        support = nil; tether = nil; doorway = nil; passer = nil; transfers = 0; peril = nil; rideTime = 0;
        turn = 0
        landingImpact = 0; length = 0; onFinger = false; reaching = false; peeking = false
    }
    mutating func land(_ foot: Ground, continuing: Bool = false) {
        clearConnections()
        position = foot.point; floor = foot.index; velocity = .zero; angle = 0; action = .idle
        carriedBy = nil; wait = 0
        if !continuing { goal = nil; target = nil; responding = false }
    }
    mutating func launch(_ speed: CGPoint, continuing: Bool = false) {
        clearConnections()
        velocity = speed; floor = nil; action = .air; carriedBy = nil; wait = 0
        if !continuing { goal = nil; target = nil; responding = false }
        effect = 0.32
    }
}
