/// Time is represented by an integer frame, including a one-second still at the end.
public struct Playback: Equatable, Sendable {
    public static let fps = 30
    public static let count = 8 * fps
    public static let photo = 7 * fps
    public private(set) var frame = 0
    public private(set) var playing = true
    public var loops = true
    public private(set) var rate = 1.0
    private var origin: Double
    private var offset = 0

    public init(now: Double) {
        origin = now
    }

    public mutating func update(now: Double) {
        guard playing else { return }
        let elapsed = max(0, now - origin)
        let next = offset + Int(elapsed * Double(Self.fps) * rate)
        if !loops && next >= Self.count {
            seek(Self.count - 1)
        } else {
            frame = next % Self.count
        }
    }

    public mutating func seek(_ index: Int) {
        playing = false
        frame = min(max(0, index), Self.count - 1)
    }

    public mutating func play(now: Double, restart: Bool = false) {
        if restart || frame == Self.count - 1 { frame = 0 }
        resume(now: now)
    }

    public mutating func resume(now: Double) {
        offset = frame
        origin = now
        playing = true
    }

    public mutating func setRate(_ value: Double, now: Double) {
        guard value == 0.5 || value == 1 else { return }
        update(now: now)
        rate = value
        offset = frame
        origin = now
    }
}
