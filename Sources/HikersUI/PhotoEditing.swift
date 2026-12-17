import CoreGraphics
import HikersCore
import Foundation

struct Swipe {
    static let slop = 9.0
    private static let fraction = 0.18, flick = 500.0
    private var direction: Int?
    private var dx = 0.0
    var isPending: Bool { direction == nil }

    mutating func update(from start: CGPoint, to end: CGPoint) {
        dx = end.x - start.x
        if isPending && start.distance(to: end) >= Self.slop {
            direction = abs(dx) > abs(end.y - start.y) * 1.25 ? (dx < 0 ? 1 : -1) : 0
        }
        // Crossing back over the start cancels this turn, even with a neighbor on each side.
        if let direction, Double(direction) * dx >= 0 { dx = 0 }
    }
    func offset(width: Double, available: Set<Int>) -> Double {
        guard let direction, direction != 0 else { return 0 }
        return available.contains(direction) ? dx.bounded(-width, width) : dx.bounded(-80, 80) * 0.16
    }
    func destination(width: Double, speed: Double, available: Set<Int>) -> Int? {
        guard let direction, direction != 0, available.contains(direction),
            abs(dx) > width * Self.fraction
                || (abs(dx) > 2 * Self.slop && speed * dx > 0 && abs(speed) > Self.flick)
        else { return nil }
        return direction
    }
}

struct Camera: Equatable {
    var zoom = 1.0
    var offset = CGSize.zero
    var fill = false
    var overview: Bool { !fill && zoom == 1 }
    static let maxZoom = 6.0

    func rect(_ size: CGSize, in area: CGSize) -> CGRect {
        let sx = area.width / size.width, sy = area.height / size.height
        let scale = fill ? max(sx, sy) : min(sx, sy) * zoom
        let w = size.width * scale, h = size.height * scale
        func center(_ space: Double, _ shift: Double) -> Double {
            space > 0 ? space / 2 : (space / 2 + shift).bounded(space, 0)
        }
        return CGRect(
            x: center(area.width - w, offset.width), y: center(area.height - h, offset.height), width: w,
            height: h)
    }
    func pinched(_ size: CGSize, in area: CGSize, about anchor: CGPoint, scale: Double, delta: CGSize)
        -> Camera
    {
        let base = rect(size, in: area)
        let ratio = base.width / Camera().rect(size, in: area).width
        let zoom = (ratio * scale).bounded(1, max(Self.maxZoom, ratio))
        let factor = zoom / ratio
        // Preserve the photo coordinate under the original midpoint, even when starting in fill.
        return Camera(
            zoom: zoom,
            offset: CGSize(
                width: anchor.x + delta.width + (base.midX - anchor.x) * factor - area.width / 2,
                height: anchor.y + delta.height + (base.midY - anchor.y) * factor - area.height / 2))
    }

    static func map(_ point: CGPoint, in rect: CGRect, to size: CGSize) -> CGPoint {
        CGPoint(
            x: (point.x - rect.minX) * size.width / rect.width,
            y: (point.y - rect.minY) * size.height / rect.height)
    }
}

struct Draft {
    var paths: [Ridge]
    var trace: Trace?
    var erase = false {
        didSet { invalid = false }
    }
    var stroke = [CGPoint]()
    var invalid = false
    enum Instruction: String, CaseIterable {
        case draw, extend, erase, aim
    }
    var instruction: Instruction {
        if erase { return invalid ? .aim : .erase }
        return invalid ? .extend : .draw
    }
    mutating func finish() {
        defer { stroke = [] }
        if erase, let p = stroke.last, let hit = paths.nearest(p), hit.point.distance(to: p) < 34 {
            paths.remove(at: hit.index)
            if paths.isEmpty { erase = false }
            invalid = false
        } else if !erase, let path = Ridge(stroke) {
            paths.append(path); invalid = false
        } else {
            invalid = true
        }
    }
}
