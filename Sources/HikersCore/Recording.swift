import CoreGraphics
import Foundation

public struct SoundEvent: Sendable, Equatable {
    public enum Kind: Int, CaseIterable, Sendable {
        case step, wood, land, chew, rope, bounce, catching, spring, seesaw, grab, throwing, pop
    }
    public let kind: Kind
    public let strength: Double
    public let pan: Double
    public init(_ kind: Kind, strength: Double = 1, pan: Double = 0) {
        self.kind = kind; self.strength = strength.bounded(0.15, 1); self.pan = pan.bounded(-1, 1)
    }
    public static let voices = 4
    // When a frame is crowded, keep direct actions ahead of background movement.
    public static func mix(_ events: [SoundEvent]) -> [SoundEvent] {
        guard events.count > voices else { return events }
        return Array(events.sorted { $0.kind.rawValue > $1.kind.rawValue }.prefix(voices))
    }
}

extension Simulation {
    package mutating func takePendingSounds() -> [SoundEvent] {
        defer { pendingSounds = [] }
        return pendingSounds
    }

    private func sound(_ kind: SoundEvent.Kind, _ a: Actor, _ strength: Double) -> SoundEvent {
        SoundEvent(kind, strength: strength, pan: 2 * a.position.x / size.width - 1)
    }
    mutating func cue(_ kind: SoundEvent.Kind, _ a: Actor, _ strength: Double = 1) {
        pendingSounds.append(sound(kind, a, strength))
        if pendingSounds.count > SoundEvent.voices { pendingSounds.removeFirst() }
    }
    mutating func emit(_ kind: SoundEvent.Kind, _ a: Actor, _ strength: Double = 1) {
        if kind == .step || kind == .wood {
            guard tick - lastStepSound >= Self.frequency / 6 else { return }
            lastStepSound = tick
        }
        guard !sounds.contains(where: { $0.kind == kind }), sounds.count < SoundEvent.voices else { return }
        sounds.append(sound(kind, a, strength))
    }
}

extension Actor {
    package var canGreet: Bool {
        kind.person && settled && !responding && !onFinger && !reaching && !peeking
            && (action == .idle || action == .walk)
    }
}

public struct Frame: Sendable, Equatable {
    public let size: CGSize
    public private(set) var actors: [Actor]
    package let bursts: [Burst]
    public let tick: Int
    public var sounds: [SoundEvent]
    package func showing(_ pose: Actor) -> Frame {
        guard let i = actors.firstIndex(where: { $0.id == pose.id }) else { return self }
        var result = self
        result.actors[i] = pose
        return result
    }

    public init(_ simulation: Simulation) {
        bursts = simulation.bursts
        size = simulation.size; actors = simulation.actors; tick = simulation.tick
        sounds = simulation.sounds + simulation.pendingSounds
    }
}

public struct Recording: Sendable {
    public static let fps = 30, seconds = 8, capacity = fps * seconds
    private var frames: [Frame] = []
    private var cursor = 0
    private var sounds: [SoundEvent] = []
    public init() {}
    // A paused interaction belongs to the current picture. Do not queue it for live playback again.
    package mutating func note(_ events: [SoundEvent]) {
        sounds = SoundEvent.mix(sounds + events)
    }

    public mutating func record(_ world: Simulation) {
        sounds += world.sounds
        guard world.tick % (Simulation.frequency / Self.fps) == 0 else { return }
        var frame = Frame(world); frame.sounds = SoundEvent.mix(sounds); sounds = []
        if frames.count < Self.capacity {
            frames.append(frame)
        } else {
            frames[cursor] = frame; cursor = (cursor + 1) % Self.capacity
        }
    }
    public func capture(_ world: Simulation) -> [Frame] {
        var clip = Array(frames[cursor...] + frames[..<cursor])
        var current = Frame(world)
        current.sounds = SoundEvent.mix((clip.last?.sounds ?? []) + sounds + world.pendingSounds)
        if !clip.isEmpty { clip.removeLast() }
        clip.append(current)
        return clip
    }
}
