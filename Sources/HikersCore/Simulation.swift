import CoreGraphics
import Foundation

public enum Kind: String, CaseIterable, Codable, Sendable {
    case red, yellow, green, rice, tent, ball, spring, bridge, flag, seesaw, rope, balloon
    public var person: Bool { self == .red || self == .yellow || self == .green }
    public var loose: Bool { self == .ball || self == .rice }
    public var name: String {
        switch self {
        case .red: "隊長"
        case .yellow: "お世話好き"
        case .green: "食いしん坊"
        case .rice: "おにぎり"
        case .tent: "テント"
        case .ball: "ボール"
        case .spring: "トランポリン"
        case .bridge: "つり橋"
        case .flag: "旗"
        case .seesaw: "シーソー"
        case .rope: "ロープ"
        case .balloon: "風船"
        }
    }
    public var height: Double {
        switch self {
        case .rice: 25
        case .ball: 34
        case .tent: 58
        case .spring: 33
        case .bridge: 40
        case .flag: 63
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
    public let id: Int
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

    var goal: CGPoint?
    var target: Int?
    var lastTarget: Int?
    var wait = 0.0
    var cooldown = 0.0
    public internal(set) var carriedBy: Int?
    public var center: CGPoint { position.offset(0, -kind.height / 2) }
}

public struct Simulation: Codable, Sendable {
    public static let peopleLimit = 12, itemLimit = 24
    public static let frequency = 60
    static let dt = 1.0 / Double(frequency), gravity = 920.0
    public let size: CGSize
    public private(set) var paths: [Ridge]
    public internal(set) var actors: [Actor] = []
    public internal(set) var tick = 0
    public internal(set) var impact = false
    var pendingImpact: Bool?
    var lost: LostGear?
    var groupReturn: ReturnStyle?

    var serial = 0
    private var seed: UInt64
    private var held: [Int] = []
    private var pickup: Actor?
    private var dragSpeed = CGPoint.zero
    public var grabbed: Int? { held.first }
    public var obstacle: CGPoint?
    public var floors: [Ridge] { paths + actors.compactMap(\.span) }
    public var population: Int { actors.filter(\.kind.person).count }

    package var isRestorable: Bool {
        let ids = Set(actors.map(\.id))
        let ground = floors
        // Decoding bypasses the checks in add, grab and Ridge.init.
        guard size.width > 0, size.height > 0, !paths.isEmpty, held.isEmpty, pickup == nil,
            population <= Self.peopleLimit, actors.count - population <= Self.itemLimit,
            ids.count == actors.count, serial >= 0, serial <= Int32.max,
            tick >= 0, tick < Int.max / 2,
            ground.allSatisfy({ ridge in
                Ridge(ridge.points) == ridge
                    && ridge.points.allSatisfy {
                        (0...size.width).contains($0.x) && (0...size.height).contains($0.y)
                    }
            })
        else { return false }
        if let lost, !(0...tick).contains(lost.tick) || lost.kind.person || lost.kind == .bridge {
            return false
        }
        return actors.allSatisfy { a in
            a.id > 0 && a.id <= serial && a.action != .dangling
                && (a.floor.map { ground.indices.contains($0) } ?? true)
                && (a.kind == .bridge) == (a.span != nil)
                && a.validMotion(in: self)
                && (a.carriedBy.map { ids.contains($0) && $0 != a.id } ?? true)
        }
    }

    public init(paths: [Ridge], aspect: Double, seed: UInt64 = .random(in: 1...UInt64.max)) {
        let top = paths.lazy.flatMap(\.points).map { Double($0.y) }.min() ?? Terrain.headroom
        let scale = Terrain.headroom / top.bounded(Terrain.minimumTop, Terrain.headroom)
        self.paths = scale == 1 ? paths : paths.map { $0.scaled(by: scale) }
        size = Terrain.size(aspect: aspect, shortSide: Terrain.baseSide * scale)
        self.seed = seed
    }

    public init(sample: Backdrop, seed: UInt64 = .random(in: 1...UInt64.max)) {
        self.init(paths: sample.paths, aspect: 852.0 / 1846, seed: seed)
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
            add(.flag, at: paths[1].at(364))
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
        guard let foot = floors.nearest(p), let id = spawn(kind, at: foot.point) else { return nil }
        actors[actors.count - 1].land(foot)
        if kind == .rope { actors[actors.count - 1].length = ropeLength(at: foot.point) }
        if !kind.person { attract(id: id) }
        return id
    }

    private mutating func spawn(_ kind: Kind, at point: CGPoint) -> Int? {
        guard canAdd(kind) else { return nil }
        serial += 1
        let pace = (kind == .green ? 47.0 : kind == .red ? 68 : 57) * (0.8 + random() * 0.4)
        var actor = Actor(id: serial, kind: kind, pace: pace, position: point)
        actor.facing = point.x < size.width / 2 ? 1 : -1
        actor.effect = 0.35
        actor.launch(.zero)
        actors.append(actor)
        return serial
    }

    @discardableResult public mutating func drop(
        _ kind: Kind, at p: CGPoint, velocity: CGPoint = .zero, handOff: Bool = true
    )
        -> Int?
    {
        guard kind != .bridge, !paths.isEmpty else { return nil }
        let point = CGPoint(x: p.x.bounded(0, size.width), y: p.y.bounded(0, size.height))
        let recipient = handOff ? recipient(for: kind, near: point) : nil
        if kind == .rope, let recipient, anchor(above: actors[recipient]) == nil { return nil }
        guard let id = spawn(kind, at: point) else { return nil }
        let i = actors.count - 1
        if let recipient { attach(i, to: recipient) } else { actors[i].launch(throwSpeed(velocity)) }
        return id
    }

    public func shadow(below p: CGPoint, for kind: Kind = .red) -> CGPoint? {
        var point = floors.landing(from: p, to: CGPoint(x: p.x, y: size.height))?.point
        if kind.person || kind.loose {
            for board in actors
            where board.kind == .seesaw && board.settled && abs(p.x - board.position.x) <= Play.arm {
                let top = board.seat(p.x - board.position.x)
                if top.y >= p.y && top.y < (point?.y ?? .infinity) { point = top }
            }
        }
        return point
    }
    private func throwSpeed(_ v: CGPoint) -> CGPoint {
        CGPoint(x: v.x.bounded(-460, 460), y: v.y.bounded(-610, 500))
    }

    @discardableResult public mutating func addBridge(from: CGPoint, to: CGPoint) -> Int? {
        guard canAdd(.bridge), let a = paths.nearest(from), let b = paths.nearest(to),
            let span = Terrain.bridge(a.point, b.point, height: size.height)
        else { return nil }
        serial += 1
        let middle = span.at((span.left + span.right) / 2)
        actors.append(Actor(id: serial, kind: .bridge, pace: 0, position: middle, span: span))
        return serial
    }

    public mutating func moveTeam(from old: Simulation) {
        guard !paths.isEmpty else { return }
        let team = old.actors.filter(\.kind.person)
        actors.removeAll(); lost = nil; groupReturn = nil
        serial = old.serial
        for (i, member) in team.enumerated() {
            let path = i % paths.count
            let r = paths[path]
            let fraction = Double(i / paths.count + 1) / Double((team.count - 1 - path) / paths.count + 2)
            var walker = Actor(
                id: member.id, kind: member.kind, pace: member.pace,
                position: r.at(r.left + r.width * fraction), floor: path)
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
        release()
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
        if original != nil {
            held.removeFirst()
            release()
        } else if held.contains(id) {
            release()
        }
        disconnect(id)
        let removed = actors[index]
        liftBridge(at: index)
        actors.remove(at: index)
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
        for i in actors.indices {
            if actors[i].target == id { actors[i].target = nil; actors[i].wait = 0 }
            if (!keepingSnack && actors[i].carriedBy == id) || actors[i].support == id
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

    @discardableResult public mutating func restore(_ actor: Actor) -> Bool {
        guard canAdd(actor.kind), !actors.contains(where: { $0.id == actor.id }) else { return false }
        var copy = actor
        if copy.span == nil {
            copy.land(floors.nearest(actor.position)!)
            if copy.kind == .rope { copy.length = ropeLength(at: copy.position) }
            if copy.kind == .balloon { copy.launch(.zero) }
        }
        actors.append(copy)
        return true
    }

    public mutating func call(to point: CGPoint, all: Bool = false) {
        guard let foot = floors.nearest(point) else { return }
        for i in actors.indices where actors[i].kind.person && !held.contains(actors[i].id) {
            if !actors[i].visible { continue }
            if all {
                disconnect(actors[i].id)
                actors[i].land(
                    Ground(
                        index: foot.index, point: floors[foot.index].at(foot.point.x + (random() - 0.5) * 160)
                    ))
            }
            guard actors[i].settled else { continue }
            actors[i].goal = foot.point; actors[i].target = nil; actors[i].wait = 0; actors[i].effect = 0.36
        }
        if all { spreadOut(on: floors) }
    }

    mutating func attract(id: Int) {
        for i in actors.indices where actors[i].kind.person && actors[i].settled {
            actors[i].target = id; actors[i].goal = nil; actors[i].wait = 0
        }
    }

    public mutating func tap(_ id: Int) {
        guard let i = actors.firstIndex(where: { $0.id == id }) else { return }
        guard actors[i].visible else { return }
        pendingImpact = true
        if actors[i].kind == .balloon { _ = remove(id); return }
        if actors[i].support != nil || actors.contains(where: { $0.tether == id }) {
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
            attract(id: id)
        }
        actors[i].effect = 0.42
    }

    public mutating func grab(_ id: Int) {
        guard let a = actors.first(where: { $0.id == id }) else { return }
        guard a.visible, held.isEmpty else { return }
        held = [id]; pickup = a; dragSpeed = .zero
        disconnect(id, keepingSnack: a.kind == .green)
        if a.kind.person && a.settled {
            let nearby = actors.filter {
                $0.kind.person && $0.settled && $0.id != id && $0.position.distance(to: a.position) < 105
            }
            .sorted { $0.position.distance(to: a.position) < $1.position.distance(to: a.position) }
            for b in nearby.prefix(2) { held.append(b.id); disconnect(b.id, keepingSnack: b.kind == .green) }
        }
    }

    public mutating func drag(to p: CGPoint, velocity: CGPoint) {
        if held.count > 1 && abs(dragSpeed.x - velocity.x) > 850 && dragSpeed.x * velocity.x < 0 {
            for i in actors.indices
            where held.dropFirst().contains(actors[i].id)
                || actors[i].kind == .rice && actors[i].position.distance(to: p) < 130
            {
                actors[i].launch(CGPoint(x: dragSpeed.x * 0.32, y: -220))
            }
            held = Array(held.prefix(1))
            pendingImpact = true
        }
        dragSpeed = velocity
        var anchor = Terrain.confined(p, in: size)
        for (level, id) in held.enumerated() {
            guard let i = actors.firstIndex(where: { $0.id == id }) else { continue }
            let sway = level == 0 ? 0 : (actors[i].position.x - anchor.x).bounded(-38, 38) * 0.66
            if level > 0 { anchor = Terrain.confined(anchor.offset(sway, 55 - abs(sway) * 0.36), in: size) }
            liftBridge(at: i)
            actors[i].launch(.zero)
            actors[i].grace = 0; actors[i].cooldown = 0
            actors[i].action = .dangling
            actors[i].position = anchor
            actors[i].angle = level == 0 ? velocity.x.bounded(-450, 450) / 1300 : -sway / 52
        }
    }

    @discardableResult public mutating func release(velocity: CGPoint = .zero) -> Bool {
        obstacle = nil
        defer { held = []; pickup = nil; dragSpeed = .zero }
        for i in actors.indices where held.contains(actors[i].id) {
            let a = actors[i]
            if let span = pickup?.span {
                guard a.span == nil else { continue }
                let index = deckIndex(at: i)
                for j in actors.indices {
                    if let floor = actors[j].floor, floor >= index { actors[j].floor = floor + 1 }
                }
                let start = paths.nearest(a.position.offset(-span.width / 2, 0))!
                let end = paths.nearest(a.position.offset(span.width / 2, 0))!
                let current = Terrain.bridge(start.point, end.point, height: size.height) ?? span
                actors[i].span = current
                actors[i].position = current.at((current.left + current.right) / 2)
                actors[i].action = .idle; actors[i].angle = 0
            } else if let target = recipient(for: a.kind, near: a.position) {
                if a.kind == .rope && anchor(above: actors[target]) == nil {
                    if let pickup { actors[i] = pickup } else { actors[i].launch(.zero) }
                    return false
                } else {
                    attach(i, to: target)
                }
            } else {
                actors[i].launch(throwSpeed(velocity))
            }
        }
        return true
    }
}

extension Actor {
    mutating func clearConnections() {
        support = nil; tether = nil; peril = nil; rideTime = 0; turn = 0
        landingImpact = 0; length = 0
    }
    mutating func land(_ foot: Ground, continuing: Bool = false) {
        clearConnections()
        position = foot.point; floor = foot.index; velocity = .zero; angle = 0; action = .idle
        carriedBy = nil; wait = 0
        if !continuing { goal = nil; target = nil }
    }
    mutating func launch(_ speed: CGPoint, continuing: Bool = false) {
        clearConnections()
        velocity = speed; floor = nil; action = .air; carriedBy = nil; wait = 0
        if !continuing { goal = nil; target = nil }
        effect = 0.32
    }
}
