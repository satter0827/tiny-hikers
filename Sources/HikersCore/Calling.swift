import Foundation

struct Signal: Sendable {
    static let duration = 0.7
    static let greeting = 1.5
    static let waitForFriends = 4.0
    static let radius = 42.0
    static let safeDrop = 12.0...320.0
    static let sidestep = 45.0
    static let landingMargin = 6.0
    let point: CGPoint
    var elapsed = 0.0
    var count = 0
    var invited = [Int]()
}

extension Array where Element == Ridge {
    /// One-way paths allow a deliberate step down, but never through a second ledge.
    func descent(from origin: Int, to foot: Ground) -> CGPoint? {
        let upper = self[origin], lower = self[foot.index]
        let left = Swift.max(upper.left, lower.left + Signal.landingMargin)
        let right = Swift.min(upper.right, lower.right - Signal.landingMargin)
        guard left <= right else { return nil }
        let start = upper.at(foot.point.x.bounded(left, right))
        let end = lower.at(start.x)
        guard Signal.safeDrop.contains(end.y - start.y),
            landing(from: start.offset(0, 1), to: end)?.index == foot.index
        else { return nil }
        return start
    }

    // If a friend blocks the preferred spot, check the entire arc before stepping down.
    func dropVelocity(from lip: CGPoint, to foot: Ground) -> CGPoint? {
        let lower = self[foot.index]
        let target = lower.at(foot.point.x.bounded(lip.x - Signal.sidestep, lip.x + Signal.sidestep))
        guard abs(target.x - lip.x) <= Signal.sidestep, Signal.safeDrop.contains(target.y - lip.y) else {
            return nil
        }
        let start = lip.offset(0, 1)
        let time = sqrt(2 * (target.y - start.y) / Simulation.gravity)
        let vx = (target.x - start.x) / time
        let dt = Simulation.dt
        var previous = start
        for frame in 1...Int(ceil(time / dt)) {
            let t = Double(frame) * dt
            let point = start.offset(vx * t, Simulation.gravity * t * (t + dt) / 2)
            if let hit = landing(from: previous, to: point) {
                guard hit.index == foot.index, hit.point.x >= lower.left + Signal.landingMargin,
                    hit.point.x <= lower.right - Signal.landingMargin
                else { return nil }
                return CGPoint(x: vx, y: 0)
            }
            previous = point
        }
        return nil
    }
}

extension Simulation {
    public var ripple: (point: CGPoint, age: Double, strength: Int)? {
        // Swift 6.3.3 fails ownership verification when it inlines Signal into HikersView.backdrop.
        @inline(never) get {
            guard let signal else { return nil }
            return (signal.point, signal.elapsed / Signal.duration, signal.count)
        }
    }
    package mutating func advanceRipple(by seconds: Double) {
        guard var wave = signal else { return }
        wave.elapsed += seconds
        signal = wave.elapsed < Signal.duration ? wave : nil
    }
    public func continuingCall(near p: CGPoint) -> Bool {
        guard let ripple else { return false }
        return p.distance(to: ripple.point) <= Signal.radius
    }

    public mutating func call(to point: CGPoint, all: Bool = false) {
        let ground = floors
        guard let foot = ground.nearest(point) else { return }
        if all {
            signal = nil
            var count = 0
            var lastID: Int?
            for i in actors.indices
            where actors[i].kind.person && actors[i].visible && !held.contains(actors[i].id)
                && !actors[i].onFinger
            {
                count += 1
                lastID = actors[i].id
                disconnect(actors[i].id)
                let spot = ground[foot.index].at(foot.point.x + (random() - 0.5) * 160)
                actors[i].land(Ground(index: foot.index, point: spot))
                actors[i].effect = 0.36
            }
            spreadOut(on: ground)
            Trace.current?.record(
                .call, reason: .gather,
                Evidence(tick: tick, actor: count == 1 ? lastID : nil, floor: foot.index, count: count))
            return
        }
        var wave = continuingCall(near: point) ? signal! : Signal(point: point)
        wave.count = min(3, wave.count + 1)
        wave.elapsed = 0
        defer { signal = wave }
        let goal = ground.nearest(wave.point)!
        let candidates = actors.indices.filter {
            let a = actors[$0]
            return a.kind.person && a.settled && !a.keen && !wave.invited.contains(a.id)
        }
        var reachable = candidates.filter {
            let f = actors[$0].floor!
            return ground.canWalk(from: f, to: goal.index) || ground.descent(from: f, to: goal) != nil
        }
        if wave.invited.isEmpty {
            let approaching = reachable.filter {
                let a = actors[$0]
                return a.floor != goal.index || abs(a.position.x - goal.point.x) >= Self.arrivalDistance
            }
            if !approaching.isEmpty { reachable = approaching }
            if reachable.isEmpty { reachable = candidates }
        }
        let desired = wave.count == 1 ? 1 : wave.count == 2 ? 3 : max(3, (population * 3 + 3) / 4)
        while wave.invited.count < desired && !reachable.isEmpty {
            let snapshot = actors
            guard
                let i = pick(
                    reachable,
                    weight: {
                        let a = snapshot[$0]
                        return a.interest(at: goal.point) * (a.kind == .yellow ? 1.6 : 1)
                    })
            else { break }
            actors[i].target = nil
            actors[i].responding = true
            actors[i].peeking = false
            actors[i].facing = goal.point.x < actors[i].position.x ? -1 : 1
            actors[i].action = .idle
            actors[i].wait = wave.invited.isEmpty ? 0 : 0.09 + random() * 0.32
            wave.invited.append(actors[i].id)
            reachable.removeAll { $0 == i }
        }
        let group = actors.indices.filter { wave.invited.contains(actors[$0].id) && actors[$0].responding }
            .sorted { actors[$0].position.x < actors[$1].position.x }
        Trace.current?.record(
            .call,
            Evidence(
                tick: tick,
                actor: group.count == 1 ? actors[group[0]].id : nil, floor: goal.index, count: group.count))
        let path = ground[goal.index]
        let span = min(path.width, Double(max(0, group.count - 1)) * 42)
        let left = (goal.point.x - span / 2).bounded(path.left, path.right - span)
        for (rank, i) in group.enumerated() {
            actors[i].goal = path.at(left + span * Double(rank) / Double(max(1, group.count - 1)))
        }
    }
}
