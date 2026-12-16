import CoreGraphics
import Foundation

public enum Kind: Int, CaseIterable, Codable, Sendable {
    case red, yellow, green, rice, tent, ball, spring, bridge, flag
    public var person: Bool { rawValue <= Kind.green.rawValue }
    public var loose: Bool { self == .ball || self == .rice }
    public var name: String {
        ["隊長", "お世話好き", "食いしん坊", "おにぎり", "テント", "ボール", "トランポリン", "つり橋", "旗"][rawValue]
    }
    public var height: Double {
        switch self {
        case .rice: 25
        case .ball: 34
        case .tent: 58
        case .spring: 33
        case .bridge: 40
        case .flag: 63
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
    private var serial = 0
    private var seed: UInt64
    private var held: [Int] = []
    private var dragSpeed = CGPoint.zero
    public var grabbed: Int? { held.first }
    public var obstacle: CGPoint?
    public var floors: [Ridge] { paths + actors.compactMap(\.span) }
    public var population: Int { actors.filter(\.kind.person).count }

    public init(paths: [Ridge], aspect: Double, seed: UInt64 = .random(in: 1...UInt64.max)) {
        self.paths = paths; size = Terrain.size(aspect: aspect); self.seed = seed
    }

    public init(sample: Backdrop, seed: UInt64 = .random(in: 1...UInt64.max)) {
        self.init(paths: sample.paths, aspect: 852.0 / 1846, seed: seed)
        let positions: [Double]
        switch sample {
        case .cat:
            positions = [44, 271, 162]
            add(.tent, at: paths[0].at(127))
            add(.rice, at: paths[0].at(325))
        case .flan: positions = [80, 140, 193]
        case .dogs:
            positions = [206, 52, 337]
            addBridge(from: paths[0].at(134), to: paths[1].at(267))
            add(.spring, at: paths[0].at(97))
            add(.flag, at: paths[1].at(364))
        }
        for (kind, x) in zip([Kind.red, .yellow, .green], positions) {
            let ridge =
                sample == .dogs && kind == .red
                ? floors.last! : paths[sample == .dogs && kind == .green ? 1 : 0]
            add(kind, at: ridge.at(x))
        }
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

    @discardableResult public mutating func add(_ kind: Kind, at p: CGPoint) -> Int? {
        guard canAdd(kind) else { return nil }
        if kind == .bridge {
            return addBridge(from: p.offset(-65, 0), to: p.offset(65, 0))
        }
        guard let foot = floors.nearest(p) else { return nil }
        serial += 1
        let pace = (kind == .green ? 47.0 : kind == .red ? 68 : 57) * (0.8 + random() * 0.4)
        var actor = Actor(id: serial, kind: kind, pace: pace, position: foot.point, floor: foot.index)
        actor.facing = foot.point.x < size.width / 2 ? 1 : -1
        actor.effect = 0.35
        actors.append(actor)
        if !kind.person { attract(id: serial) }
        return serial
    }

    @discardableResult public mutating func addBridge(from: CGPoint, to: CGPoint) -> Int? {
        guard canAdd(.bridge), let a = paths.nearest(from), let b = paths.nearest(to),
            let span = Terrain.bridge(a.point, b.point)
        else { return nil }
        serial += 1
        let middle = span.at((span.left + span.right) / 2)
        actors.append(Actor(id: serial, kind: .bridge, pace: 0, position: middle, span: span))
        return serial
    }

    public mutating func moveTeam(from old: Simulation) {
        guard !paths.isEmpty else { return }
        let team = old.actors.filter(\.kind.person)
        actors.removeAll()
        serial = old.serial
        for (i, member) in team.enumerated() {
            let path = i % paths.count
            let r = paths[path]
            let fraction = Double(i / paths.count + 1) / Double((team.count - 1 - path) / paths.count + 2)
            actors.append(
                Actor(
                    id: member.id, kind: member.kind, pace: member.pace,
                    position: r.at(r.left + r.width * fraction), floor: path))
        }
    }

    public mutating func edit(_ lines: [Ridge]) {
        guard !lines.isEmpty else { return }
        release()
        paths = lines
        actors.removeAll { $0.kind == .bridge }
        for i in actors.indices {
            let ground = paths.nearest(actors[i].position)!
            actors[i].land(ground)
        }
    }

    public func hit(at p: CGPoint, radius: Double) -> Int? {
        var distance = Double.infinity, found: Int?
        for a in actors where a.carriedBy == nil {
            let d = a.span.map { $0.at(p.x).distance(to: p) } ?? a.center.distance(to: p)
            let priority = d + (a.kind.person ? 0 : 6)
            if d <= max(radius, a.kind.height * 0.53), priority <= distance {
                found = a.id; distance = priority
            }
        }
        return found
    }

    @discardableResult public mutating func remove(_ id: Int) -> Actor? {
        guard let index = actors.firstIndex(where: { $0.id == id }) else { return nil }
        if held.contains(id) { release() }
        let removed = actors.remove(at: index)
        let floor = paths.count + actors.prefix(index).compactMap(\.span).count
        for i in actors.indices {
            if actors[i].target == id { actors[i].target = nil; actors[i].wait = 0 }
            if actors[i].carriedBy == id { actors[i].launch(.zero) }
            if removed.span != nil, let f = actors[i].floor, f >= floor {
                if f == floor { detach(i) } else { actors[i].floor = f - 1 }
            }
        }
        return removed
    }

    private mutating func detach(_ i: Int) {
        if actors[i].kind.person || actors[i].kind.loose {
            actors[i].launch(.zero)
        } else if let support = paths.nearest(actors[i].position) {
            actors[i].land(support)
        }
    }

    @discardableResult public mutating func restore(_ actor: Actor) -> Bool {
        guard canAdd(actor.kind), !actors.contains(where: { $0.id == actor.id }) else { return false }
        var copy = actor
        if copy.span == nil { copy.land(floors.nearest(actor.position)!) }
        actors.append(copy)
        return true
    }

    public mutating func call(to point: CGPoint, all: Bool = false) {
        guard let foot = floors.nearest(point) else { return }
        for i in actors.indices where actors[i].kind.person && !held.contains(actors[i].id) {
            if all {
                actors[i].land(
                    Ground(
                        index: foot.index, point: floors[foot.index].at(foot.point.x + (random() - 0.5) * 160)
                    ))
            }
            actors[i].goal = foot.point; actors[i].target = nil; actors[i].wait = 0; actors[i].effect = 0.36
        }
    }

    mutating func attract(id: Int) {
        for i in actors.indices where actors[i].kind.person {
            actors[i].target = id; actors[i].goal = nil; actors[i].wait = 0
        }
    }

    public mutating func tap(_ id: Int) {
        guard let i = actors.firstIndex(where: { $0.id == id }) else { return }
        impact = true
        let dice = random()
        if actors[i].kind.person {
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
        held = [id]; dragSpeed = .zero
        if a.kind.person {
            let nearby = actors.filter {
                $0.kind.person && $0.id != id && $0.position.distance(to: a.position) < 105
            }
            .sorted { $0.position.distance(to: a.position) < $1.position.distance(to: a.position) }
            held.append(contentsOf: nearby.prefix(2).map(\.id))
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
            impact = true
        }
        dragSpeed = velocity
        var anchor = Terrain.confined(p, in: size)
        for (level, id) in held.enumerated() {
            guard let i = actors.firstIndex(where: { $0.id == id }) else { continue }
            let sway = level == 0 ? 0 : (actors[i].position.x - anchor.x).bounded(-38, 38) * 0.66
            if level > 0 { anchor = Terrain.confined(anchor.offset(sway, 55 - abs(sway) * 0.36), in: size) }
            actors[i].launch(.zero)
            actors[i].action = .dangling
            actors[i].position = anchor
            actors[i].angle = level == 0 ? velocity.x.bounded(-450, 450) / 1300 : -sway / 52
        }
    }

    public mutating func release(velocity: CGPoint = .zero) {
        obstacle = nil
        defer { held = []; dragSpeed = .zero }
        for i in actors.indices where held.contains(actors[i].id) {
            let a = actors[i]
            if let span = a.span {
                if let start = paths.nearest(a.position.offset(-span.width / 2, 0)),
                    let end = paths.nearest(a.position.offset(span.width / 2, 0)),
                    let new = Terrain.bridge(start.point, end.point)
                {
                    actors[i].span = new
                    let index = paths.count + actors.prefix(i).compactMap(\.span).count
                    for j in actors.indices where actors[j].floor == index { detach(j) }
                }
                let current = actors[i].span!
                actors[i].position = current.at((current.left + current.right) / 2)
                actors[i].action = .idle; actors[i].angle = 0
            } else if a.kind.person || a.kind.loose {
                let foot = floors.nearest(a.position)!
                if a.position.y > foot.point.y && velocity.y >= -60 {
                    actors[i].land(foot)
                } else {
                    actors[i].launch(
                        CGPoint(x: velocity.x.bounded(-460, 460), y: velocity.y.bounded(-610, 500)))
                }
            } else {
                actors[i].land(floors.nearest(a.position)!)
                attract(id: a.id)
            }
        }
    }
}

extension Actor {
    mutating func land(_ foot: Ground) {
        position = foot.point; floor = foot.index; velocity = .zero; angle = 0; action = .idle
        carriedBy = nil; wait = 0; goal = nil; target = nil
    }
    mutating func launch(_ speed: CGPoint) {
        velocity = speed; floor = nil; action = .air; carriedBy = nil; target = nil; goal = nil; wait = 0;
        effect = 0.32
    }
}
