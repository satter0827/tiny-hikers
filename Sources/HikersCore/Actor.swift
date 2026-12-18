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
public enum Action: String, Codable, Sendable, CaseIterable {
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
