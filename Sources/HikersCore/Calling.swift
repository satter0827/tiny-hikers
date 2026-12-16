import Foundation

struct Signal: Codable, Sendable {
    static let duration = Int(0.7 * Double(Simulation.frequency))
    static let radius = 42.0
    let point: CGPoint
    var tick: Int
    var count = 0
    var invited = [Int]()
}

extension Array where Element == Ridge {
    /// One-way paths allow a deliberate step down, but never through a second ledge.
    func descent(from origin: Int, to foot: Ground) -> CGPoint? {
        let upper = self[origin], lower = self[foot.index]
        let left = Swift.max(upper.left, lower.left + 12)
        let right = Swift.min(upper.right, lower.right - 12)
        guard left <= right else { return nil }
        let start = upper.at(foot.point.x.bounded(left, right))
        let end = lower.at(start.x)
        guard (12...320).contains(end.y - start.y),
            landing(from: start.offset(0, 1), to: end)?.index == foot.index
        else { return nil }
        return start
    }
}

extension Simulation {
    public var ripple: (point: CGPoint, age: Double, strength: Int)? {
        guard let signal, (0..<Signal.duration).contains(tick - signal.tick) else { return nil }
        return (signal.point, Double(tick - signal.tick) / Double(Signal.duration), signal.count)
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
            for i in actors.indices
            where actors[i].kind.person && actors[i].visible && !held.contains(actors[i].id)
                && !actors[i].onFinger
            {
                disconnect(actors[i].id)
                let spot = ground[foot.index].at(foot.point.x + (random() - 0.5) * 160)
                actors[i].land(Ground(index: foot.index, point: spot))
                actors[i].effect = 0.36
            }
            spreadOut(on: ground)
            return
        }
        var wave = continuingCall(near: point) ? signal! : Signal(point: point, tick: tick)
        wave.count = min(3, wave.count + 1)
        wave.tick = tick
        defer { signal = wave }
        let goal = ground.nearest(wave.point)!
        let candidates = actors.indices.filter {
            let a = actors[$0]
            return a.kind.person && a.settled && !a.keen && !wave.invited.contains(a.id)
        }
        var reachable = candidates.filter {
            let f = actors[$0].floor!
            return f == goal.index || ground.descent(from: f, to: goal) != nil
                || ground.departure(from: f, toward: goal.index) != nil
        }
        if reachable.isEmpty && wave.invited.isEmpty { reachable = candidates }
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
        let path = ground[goal.index]
        let span = min(path.width, Double(max(0, group.count - 1)) * 42)
        let left = (goal.point.x - span / 2).bounded(path.left, path.right - span)
        for (rank, i) in group.enumerated() {
            actors[i].goal = path.at(left + span * Double(rank) / Double(max(1, group.count - 1)))
        }
    }
}
