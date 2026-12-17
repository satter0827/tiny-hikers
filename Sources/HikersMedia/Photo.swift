import Foundation
import HikersCore
import ImageIO
import Vision

public enum MediaError: Error {
    case photo, encode, permission
}

public struct Photo: Sendable {
    public static let maximumSide = 1920
    public let image: CGImage
    public let paths: [Ridge]
    public var aspect: Double { Double(image.width) / Double(image.height) }

    public init(image: CGImage, subjects: Subjects?) {
        self.image = image
        if let trace = Trace.current {
            paths = trace.measure("Terrain") { Self.terrain(image, subjects: subjects) }
            trace.record(
                .terrainReady, .notice, reason: paths.isEmpty ? .manual : .automatic,
                Evidence(count: paths.count))
        } else {
            paths = Self.terrain(image, subjects: subjects)
        }
    }

    package static func openFile(_ data: Data) async throws -> (Photo, String) {
        (try await load(data), "file/" + WorldStore.digest(data))
    }

    public static func load(_ data: Data) async throws -> Photo {
        try await analyze(decode(data))
    }

    package static func decode(_ data: Data) async throws -> CGImage {
        try Task.checkCancellation()
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumSide,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            min(decoded.width, decoded.height) >= 16,
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let c = CGContext(
                data: nil, width: decoded.width, height: decoded.height, bitsPerComponent: 8,
                bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw MediaError.photo }
        let rect = CGRect(x: 0, y: 0, width: decoded.width, height: decoded.height)
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        c.fill(rect)
        c.draw(decoded, in: rect)
        guard let image = c.makeImage() else { throw MediaError.photo }
        try Task.checkCancellation()
        Trace.current?.record(.decoded)
        return image
    }

    package static func analyze(_ image: CGImage) async throws -> Photo {
        try Task.checkCancellation()
        let subjects = detect(image)
        try Task.checkCancellation()
        return Photo(image: image, subjects: subjects)
    }

    static func detect(
        _ image: CGImage,
        perform: (VNImageRequestHandler, VNRequest) throws -> Void = { try $0.perform([$1]) }
    ) -> Subjects? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do { try perform(handler, request) } catch {
            Trace.current?.record(.visionFallback, .notice, reason: .vision, error: error)
            return nil
        }
        guard let mask = request.results?.first?.instanceMask else {
            Trace.current?.record(.visionResult, .notice, reason: .noSubject)
            return nil
        }
        guard
            CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent8,
            CVPixelBufferLockBaseAddress(mask, .readOnly) == kCVReturnSuccess
        else {
            Trace.current?.record(.visionResult, .error, reason: .invalidMask)
            return nil
        }
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(mask) else {
            Trace.current?.record(.visionResult, .error, reason: .invalidMask)
            return nil
        }
        Trace.current?.record(.visionResult, reason: .mask)
        let w = CVPixelBufferGetWidth(mask), h = CVPixelBufferGetHeight(mask)
        let stride = CVPixelBufferGetBytesPerRow(mask)
        var labels = [UInt8]()
        labels.reserveCapacity(w * h)
        for row in 0..<h {
            let pointer = base.advanced(by: row * stride).assumingMemoryBound(to: UInt8.self)
            labels.append(contentsOf: UnsafeBufferPointer(start: pointer, count: w))
        }
        return Subjects(width: w, height: h, labels: labels)
    }

    /// Vision supplies silhouettes. Follow separate horizontal edges for ledges below them.
    static func terrain(_ image: CGImage, subjects: Subjects? = nil) -> [Ridge] {
        let aspect = Double(image.width) / Double(image.height)
        let primary = subjects?.paths(aspect: aspect) ?? []
        let size = Terrain.size(aspect: aspect)
        let ratio = min(1, 256.0 / Double(max(image.width, image.height)))
        let w = max(16, Int(Double(image.width) * ratio))
        let h = max(16, Int(Double(image.height) * ratio))
        guard
            let context = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            ),
            let data = context.data
        else { return primary }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        defer { withExtendedLifetime(context) {} }
        let rgb = data.assumingMemoryBound(to: UInt8.self)
        func contrast(_ a: Int, _ b: Int) -> Int {
            var peak = 0
            for channel in 0..<3 {
                peak = max(peak, abs(Int(rgb[a * 4 + channel]) - Int(rgb[b * 4 + channel])))
            }
            return peak
        }
        let dx = size.width / Double(w), dy = size.height / Double(h)
        let minimumSpan = max(8, w / 5)
        var traces = [[CGPoint]](), lines = [Ridge]()
        var detail = 0
        func finish(_ trace: [CGPoint]) {
            guard trace.count >= minimumSpan else { return }
            let smoothed = trace.indices.map { i in
                let slice = trace[max(0, i - 2)...min(i + 2, trace.count - 1)]
                return CGPoint(x: trace[i].x, y: slice.map(\.y).sorted()[slice.count / 2])
            }
            if let path = Ridge(smoothed) { lines.append(path) }
        }
        for x in 0..<w {
            let u = (Double(x) + 0.5) * dx
            guard u >= 26, u <= size.width - 26 else { continue }
            var next = [[CGPoint]]()
            var previous = -5
            for y in 2..<(h - 2) {
                let i = y * w + x
                let difference = contrast(i - 2 * w, i + w)
                // An isolated step has local contrast even when the image is short.
                if contrast(i - w, i) >= 26 { detail += 1 }
                guard difference >= 55, y - previous >= 4, contrast(i - 2 * w, i) >= 45 else { continue }
                let v = Double(y) * dy
                guard v >= 40, v <= size.height - 10 else { continue }
                previous = y
                let point = CGPoint(x: u, y: v)
                if let match = traces.indices.min(by: {
                    abs(traces[$0].last!.y - v) < abs(traces[$1].last!.y - v)
                }), abs(traces[match].last!.y - v) <= min(30, 3 * dy) {
                    var trace = traces.remove(at: match)
                    trace.append(point)
                    next.append(trace)
                } else {
                    next.append([point])
                }
            }
            for trace in traces { finish(trace) }
            traces = next
        }
        for trace in traces { finish(trace) }
        // Uniform and softly shaded backgrounds can still get a spurious Vision label.
        guard detail >= 4 else { return [] }
        var paths = primary
        let lowerBound = primary.first?.points.map(\.y).min() ?? 0
        let limit = min(24, paths.count + 4)
        for line in lines.sorted(by: { $0.width > $1.width }) where paths.count < limit {
            guard let top = line.points.map(\.y).min(), top >= lowerBound else { continue }
            let overlaps = paths.contains { existing in
                line.points.contains { p in
                    let other = existing.at(p.x)
                    return abs(other.x - p.x) < 16 && abs(other.y - p.y) < Kind.red.height * 0.86
                }
            }
            if !overlaps { paths.append(line) }
        }
        return paths
    }
}
