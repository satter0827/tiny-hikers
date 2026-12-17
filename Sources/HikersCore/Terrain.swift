import CoreGraphics
import Foundation

extension CGPoint {
    public func distance(to point: CGPoint) -> Double { hypot(point.x - x, point.y - y) }
    public func offset(_ dx: Double, _ dy: Double) -> CGPoint { CGPoint(x: x + dx, y: y + dy) }
}

extension BinaryFloatingPoint {
    public func bounded(_ low: Self, _ high: Self) -> Self { max(low, min(high, self)) }
}

/// Input coordinates are isotropic. Each playable ridge runs left to right.
public struct Ridge: Codable, Equatable, Sendable {
    public let points: [CGPoint]
    public var left: Double { points[0].x }
    public var right: Double { points[points.count - 1].x }
    public var width: Double { right - left }

    public init?(_ stroke: [CGPoint]) {
        guard let first = stroke.first, let last = stroke.last else { return nil }
        var line = [CGPoint]()
        for p in first.x < last.x ? stroke : stroke.reversed() {
            if p.x.isFinite && p.y.isFinite && p.x > (line.last?.x ?? -.infinity) { line.append(p) }
        }
        guard line.count >= 2, line.last!.x - line[0].x >= 24 else { return nil }
        points = line
    }

    public func at(_ x: Double) -> CGPoint {
        let u = x.bounded(left, right)
        var a = 0, b = points.count - 1
        while b - a > 1 {
            let i = (a + b) / 2
            if points[i].x < u { a = i } else { b = i }
        }
        let p = points[a], q = points[b]
        return CGPoint(x: u, y: p.y + (q.y - p.y) * (u - p.x) / (q.x - p.x))
    }

    public func slope(_ x: Double) -> Double {
        let a = at(x - 6), b = at(x + 6)
        return (b.y - a.y) / (b.x - a.x)
    }

    func scaled(by factor: Double) -> Ridge {
        // A uniform enlargement preserves the order and minimum length.
        Ridge(points.map { CGPoint(x: $0.x * factor, y: $0.y * factor) })!
    }
}

public struct Ground: Codable, Equatable, Sendable {
    public let index: Int
    public let point: CGPoint
}

extension Array where Element == Ridge {
    public func nearest(_ p: CGPoint) -> Ground? {
        var result: Ground?
        var d = Double.infinity
        for (i, r) in enumerated() {
            let q = r.at(p.x)
            let distance = q.distance(to: p)
            if distance < d { result = Ground(index: i, point: q); d = distance }
        }
        return result
    }

    /// Intersect the swept foot with each one-way segment, including narrow edges.
    public func landing(from a: CGPoint, to b: CGPoint) -> Ground? {
        guard b.y >= a.y else { return nil }
        var best: Ground?
        var earliest = 2.0
        let dx = b.x - a.x
        for (i, r) in enumerated() where Swift.max(a.x, b.x) >= r.left && Swift.min(a.x, b.x) <= r.right {
            if dx == 0 {
                let foot = r.at(a.x)
                if a.y <= foot.y && b.y >= foot.y && foot.y < (best?.point.y ?? .infinity) {
                    best = Ground(index: i, point: foot)
                }
                continue
            }
            let start = Swift.min(a.x, b.x), end = Swift.max(a.x, b.x)
            var lo = 1, hi = r.points.count - 1
            while lo < hi {
                let mid = (lo + hi) / 2
                if r.points[mid].x < start { lo = mid + 1 } else { hi = mid }
            }
            for k in lo..<r.points.count {
                let left = r.points[k - 1], right = r.points[k]
                if left.x > end { break }
                let slope = (right.y - left.y) / (right.x - left.x)
                let crossing = b.y - a.y - dx * slope
                guard crossing > 0 else { continue }
                let t = (left.y - a.y + (a.x - left.x) * slope) / crossing
                let x = a.x + t * dx
                if t >= 0 && t <= 1 && t < earliest && left.x <= x && x <= right.x {
                    earliest = t
                    best = Ground(index: i, point: r.at(x))
                }
            }
        }
        return best
    }

}

public enum Backdrop: String, Codable, Sendable, CaseIterable {
    case cat = "Cat", flan = "Flan", dogs = "Dogs"

    // Coordinates measured on the bundled photographs, independent of the viewport.
    public var paths: [Ridge] {
        let lines: [[(Double, Double)]]
        switch self {
        case .cat:
            lines = [
                [
                    (35, 800), (55, 779), (91, 769), (127, 778), (180, 819), (237, 865), (276, 880),
                    (344, 876), (411, 867), (474, 849), (565, 787), (624, 739), (681, 696), (728, 676),
                    (759, 681), (781, 708),
                ], [(245, 1380), (335, 1343), (445, 1323), (528, 1324), (616, 1346), (666, 1383)],
            ]
        case .flan:
            lines = [
                [
                    (48, 638), (94, 611), (132, 622), (171, 683), (199, 738), (277, 743), (359, 760),
                    (422, 782), (444, 801),
                ], [(471, 1262), (558, 1233), (626, 1195), (670, 1150), (677, 1122)],
                [(358, 1596), (430, 1557), (548, 1543), (629, 1519), (741, 1471)],
            ]
        case .dogs:
            lines = [
                [(50, 639), (120, 616), (203, 621), (270, 639), (335, 670), (387, 711), (429, 762)],
                [(516, 772), (552, 684), (585, 687), (660, 703), (727, 677), (771, 653), (802, 678)],
                [(97, 1424), (164, 1368), (253, 1378), (310, 1354), (386, 1414)],
                [(480, 1426), (575, 1345), (668, 1352), (750, 1413)],
            ]
        }
        return lines.map { line in Ridge(line.map { CGPoint(x: $0.0 * 400 / 852, y: $0.1 * 400 / 852) })! }
    }
}

public enum Terrain {
    public static let baseSide = 400.0
    static let headroom = Kind.red.height + 8
    static let minimumTop = headroom / 2
    public static func size(aspect: Double, shortSide: Double = baseSide) -> CGSize {
        CGSize(width: max(shortSide, shortSide * aspect), height: max(shortSide, shortSide / aspect))
    }
    public static func lowerEdge(aspect: Double) -> Ridge {
        let canvas = size(aspect: aspect)
        let y = canvas.height - 1
        return Ridge([CGPoint(x: 26, y: y), CGPoint(x: canvas.width - 26, y: y)])!
    }

    public static func confined(_ p: CGPoint, in size: CGSize, clearanceBelow: Double = 0) -> CGPoint {
        CGPoint(
            x: p.x.bounded(26, size.width - 26), y: p.y.bounded(headroom, size.height - 10 - clearanceBelow))
    }
    public enum BridgeIssue: Equatable, Sendable {
        case tooShort, tooSteep
    }

    static let minimumSpan = 48.0
    public static func bridgeIssue(_ a: CGPoint, _ b: CGPoint) -> BridgeIssue? {
        let maximumSlope = 0.85
        let dx = abs(b.x - a.x)
        if dx < minimumSpan { return .tooShort }
        if abs(b.y - a.y) >= dx * maximumSlope { return .tooSteep }
        return nil
    }

    public static func bridge(_ a: CGPoint, _ b: CGPoint, height: Double = .infinity, load: Double = 0)
        -> Ridge?
    {
        guard bridgeIssue(a, b) == nil else { return nil }
        let dx = abs(b.x - a.x)
        let sag = min(min(24, dx * 0.12) + load, max(0, height - 10 - max(a.y, b.y)))
        return Ridge(
            (0...20).map { i in
                let t = Double(i) / 20
                return a.offset((b.x - a.x) * t, (b.y - a.y) * t + sag * 4 * t * (1 - t))
            })
    }
}

public struct Subjects: Sendable {
    let width, height: Int
    let labels: [UInt8]
    public init?(width: Int, height: Int, labels: [UInt8]) {
        guard width > 1, height > 1, labels.count / width == height, labels.count % width == 0 else {
            return nil
        }
        self.width = width; self.height = height; self.labels = labels
    }

    /// Keep every contiguous upper contour. Empty columns and cliffs never become paths.
    public func paths(aspect: Double) -> [Ridge] {
        guard aspect.isFinite, aspect > 0 else { return [] }
        let size = Terrain.size(aspect: aspect)
        var rows = [UInt8: [CGPoint]](), paths = [Ridge]()
        func finish(_ label: UInt8) {
            guard let line = rows.removeValue(forKey: label), line.count >= 3 else { return }
            let points = line.indices.map { i in
                let window = line[max(0, i - 2)...min(line.count - 1, i + 2)]
                return CGPoint(x: line[i].x, y: window.map(\.y).sorted()[window.count / 2])
            }
            if let path = Ridge(points) { paths.append(path) }
        }
        let dx = size.width / Double(width)
        for x in 0..<width {
            let u = (Double(x) + 0.5) * dx
            if u < 26 || u > size.width - 26 { continue }
            var found = Set<UInt8>()
            for y in 0..<height {
                let label = labels[y * width + x]
                guard label != 0, found.insert(label).inserted else { continue }
                let v = Double(y) * size.height / Double(height)
                guard v >= Terrain.minimumTop, v <= size.height - 10 else { continue }
                if let last = rows[label]?.last, u - last.x > 1.5 * dx || abs(last.y - v) > 40 {
                    finish(label)
                }
                rows[label, default: []].append(CGPoint(x: u, y: v))
            }
        }
        for label in rows.keys.sorted() { finish(label) }
        return Array(paths.sorted { $0.width > $1.width }.prefix(24))
    }
}
