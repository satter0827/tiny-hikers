import Foundation

public enum Performance: String, CaseIterable, Sendable {
    case peaks = "二つの峰"
    case picnic = "ひと休み"
    case rescue = "急坂"
}

extension CGPoint {
    func distance(to other: CGPoint) -> Double { hypot(other.x - x, other.y - y) }
    func scaled(to size: CGSize) -> CGPoint { CGPoint(x: x * size.width, y: y * size.height) }
}

/// Points are top-left normalized. Distances measure space for the formation.
public struct Trail: Sendable {
    public let points: [CGPoint]
    public let canvas: CGSize
    public let scale: Double
    public let length: Double
    public let firstPeak: Double?
    public let performance: Performance
    private let distances: [Double]
    public static let minimumLength = 0.14
    // A standing climber is about twice as tall as wide. On a vertical segment
    // they need twice the separation to leave each other's faces visible.
    private static let verticalWeight = 0.5
    private static let minimumTravel = 375.0
    static let spacing = 76.0

    public init?(_ input: [CGPoint], aspect: Double) {
        guard aspect.isFinite, aspect > 0 else { return nil }
        let size = CGSize(width: 900 * aspect, height: 900)
        guard size.width.isFinite else { return nil }
        let unit = min(size.width, size.height)
        var kept = [CGPoint]()
        var offsets = [Double]()
        var total = 0.0
        var arc = 0.0
        var clearance = Double.infinity
        for (index, p) in input.enumerated() {
            guard (0...1).contains(p.x), (0...1).contains(p.y) else { return nil }
            let q = p.scaled(to: size)
            if let previous = kept.last {
                let last = previous.scaled(to: size)
                let step = last.distance(to: q)
                if step == 0 || (index + 1 < input.count && step < unit * 0.001) { continue }
                let next = total + hypot(q.x - last.x, (q.y - last.y) * Self.verticalWeight)
                guard next.isFinite, next > total else { continue }
                total = next
                arc += step
            }
            clearance = min(clearance, q.y / 126, q.x / 72, (size.width - q.x) / 72, (size.height - q.y) / 24)
            kept.append(p)
            offsets.append(total)
        }
        guard kept.count >= 2, arc >= unit * Self.minimumLength else { return nil }
        let ratio = min(unit / 900, total / Self.minimumTravel, clearance)
        guard ratio >= unit / 4000 else { return nil }
        self.canvas = size
        self.points = kept
        self.distances = offsets
        self.length = total
        // A peak needs a visible descent before the climb to a taller second summit.
        let summitY = kept.last!.y
        var best: Double?
        var slope = 0.0
        for j in 1..<kept.count {
            let q = kept[j]
            let dy = (kept[j - 1].y - q.y) * size.height
            slope += max(0, dy)
            if best == nil && j + 1 < kept.count && offsets[j] > total * 0.27 && offsets[j] < total * 0.73
                && q.y > summitY + 0.025 && dy >= 0 && kept[j + 1].y > q.y
                && kept[(j + 1)...].contains(where: { $0.y > q.y + 0.045 })
            {
                best = offsets[j]
            }
        }
        // Leave room for all three at the false summit, including an approach.
        let peakScale = (best ?? total) / (Self.spacing * 2.5)
        if peakScale < unit / 4000 { best = nil }
        firstPeak = best
        scale = best == nil ? ratio : min(ratio, peakScale)
        // Include the interpolated boundary when a single stroke has few samples.
        let boundary = total * 0.72
        let tolerance = 0.043 * unit / size.height
        var plateau = true
        for j in 1..<kept.count where offsets[j] >= boundary {
            let t = max(0, (boundary - offsets[j - 1]) / (offsets[j] - offsets[j - 1]))
            let y = kept[j - 1].y + t * (kept[j].y - kept[j - 1].y)
            if abs(y - summitY) >= tolerance || abs(kept[j].y - summitY) >= tolerance {
                plateau = false
                break
            }
        }
        performance = best != nil ? .peaks : (plateau || slope < arc * 0.25 ? .picnic : .rescue)
    }

    public func position(at distance: Double) -> CGPoint {
        let d = min(max(distance, 0), length)
        var lo = 0, hi = points.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if distances[mid] <= d { lo = mid } else { hi = mid }
        }
        let f = (d - distances[lo]) / (distances[hi] - distances[lo])
        let a = points[lo], b = points[hi]
        return CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f).scaled(to: canvas)
    }

    public func direction(at distance: Double) -> Double {
        let a = position(at: distance - 8 * scale)
        let b = position(at: distance + 8 * scale)
        return atan2(b.y - a.y, b.x - a.x)
    }

    public func foothold(for pose: Pose, side: Double) -> CGPoint {
        let offset = side * (9 + 7.5 * pose.stride) + 9 * pose.sit
        let factor = hypot(cos(pose.angle), sin(pose.angle) * Self.verticalWeight)
        return position(at: pose.distance + offset * scale * factor)
    }
}

/// A label map in image coordinates, detached from Vision and its pixel buffer.
public struct Subjects: Sendable {
    public let width, height: Int
    public let labels: [UInt8]
    public let candidates: [UInt8]

    public init?(width: Int, height: Int, labels: [UInt8]) {
        guard width > 1, height > 1, labels.count / width == height,
            labels.count % width == 0
        else { return nil }
        self.width = width
        self.height = height
        self.labels = labels
        var scores = [Int](repeating: 0, count: 256)
        for (offset, id) in labels.enumerated() where id != 0 {
            let dx = abs(offset % width - width / 2)
            let dy = abs(offset / width - height / 2)
            scores[Int(id)] += dx < width / 4 && dy < height / 4 ? 3 : 1
        }
        candidates = (1...255).filter { scores[$0] > 0 }.sorted {
            scores[$0] == scores[$1] ? $0 < $1 : scores[$0] > scores[$1]
        }.map { UInt8($0) }
    }

    public func subject(at p: CGPoint) -> UInt8? {
        guard (0...1).contains(p.x), (0...1).contains(p.y) else { return nil }
        let col = min(width - 1, Int(p.x * Double(width)))
        let row = min(height - 1, Int(p.y * Double(height)))
        let label = labels[row * width + col]
        return label == 0 ? nil : label
    }

    public func route(for id: UInt8, aspect: Double, goal: CGPoint? = nil) -> Trail? {
        guard candidates.contains(id), aspect.isFinite, aspect > 0 else { return nil }
        var segments = [[CGPoint]](), segment = [CGPoint]()
        let step = max(1, width / 400)
        let edge = min(0.08, 0.08 / aspect)
        func finish() {
            if segment.count >= 3 { segments.append(segment) }
            segment = []
        }
        for x in stride(from: 0, to: width, by: step) {
            let u = (Double(x) + 0.5) / Double(width)
            guard u >= edge && u <= 1 - edge,
                let y = (0..<height).first(where: { labels[$0 * width + x] == id })
            else { finish(); continue }
            let v = Double(y) / Double(height)
            guard v >= 0.075 * min(1, aspect), v < 0.98 else { finish(); continue }
            if let last = segment.last, abs(last.y - v) > 0.125 { finish() }
            segment.append(CGPoint(x: u, y: v))
        }
        finish()
        func score(_ p: CGPoint) -> Double {
            if let goal { return hypot((p.x - goal.x) * aspect, p.y - goal.y) }
            return p.y + 0.01 * abs(p.x - 0.66)
        }
        let paths = segments.compactMap { line -> (Double, Trail)? in
            let smoothed = line.indices.map { i -> CGPoint in
                let window = line[max(i - 2, 0)...min(i + 2, line.count - 1)]
                let y = window.map(\.y).sorted()[window.count / 2]
                return CGPoint(x: line[i].x, y: y)
            }
            guard let index = smoothed.indices.min(by: { score(smoothed[$0]) < score(smoothed[$1]) }) else {
                return nil
            }
            let approaches = [Array(smoothed[...index]), Array(smoothed[index...].reversed())]
            guard
                let trail = approaches.compactMap({ Trail($0, aspect: aspect) })
                    .max(by: { $0.length * $0.scale < $1.length * $1.scale })
            else { return nil }
            let rank = goal == nil ? -trail.length * trail.scale : score(smoothed[index])
            return (rank, trail)
        }
        return paths.min(by: { $0.0 < $1.0 })?.1
    }
}
