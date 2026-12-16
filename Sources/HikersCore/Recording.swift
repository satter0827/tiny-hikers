import CoreGraphics
import Foundation

extension Actor {
    package var canGreet: Bool {
        kind.person && settled && !responding && !onFinger && !reaching && !peeking
            && (action == .idle || action == .walk)
    }
}

public struct Frame: Sendable, Equatable {
    public let size: CGSize
    public private(set) var actors: [Actor]
    public let tick: Int
    public var impact: Bool
    package func showing(_ pose: Actor) -> Frame {
        guard let i = actors.firstIndex(where: { $0.id == pose.id }) else { return self }
        var result = self
        result.actors[i] = pose
        return result
    }

    public init(_ simulation: Simulation) {
        size = simulation.size; actors = simulation.actors; tick = simulation.tick
        impact = simulation.impact || simulation.pendingImpact == true
    }
}

public struct Recording: Sendable {
    public static let fps = 30, seconds = 8, capacity = fps * seconds
    private var frames: [Frame] = []
    private var cursor = 0
    private var impact = false
    public init() {}
    public mutating func record(_ world: Simulation) {
        impact = impact || world.impact
        guard world.tick % (Simulation.frequency / Self.fps) == 0 else { return }
        var frame = Frame(world); frame.impact = impact; impact = false
        if frames.count < Self.capacity {
            frames.append(frame)
        } else {
            frames[cursor] = frame; cursor = (cursor + 1) % Self.capacity
        }
    }
    public func capture(_ world: Simulation) -> [Frame] {
        var clip = Array(frames[cursor...] + frames[..<cursor])
        var current = Frame(world)
        current.impact = impact || current.impact || clip.last?.impact == true
        if !clip.isEmpty { clip.removeLast() }
        clip.append(current)
        return clip
    }
}
