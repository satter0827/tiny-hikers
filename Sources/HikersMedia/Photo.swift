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
    public let subjects: Subjects?
    public var aspect: Double { Double(image.width) / Double(image.height) }

    public init(image: CGImage, subjects: Subjects?) {
        self.image = image
        self.subjects = subjects
    }

    public static func load(_ data: Data) async throws -> Photo {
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
            return contrastRidge(image)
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

    // If Vision cannot run, look for one continuous edge below a quiet background.
    // A successful Vision request with no subject still goes straight to drawing.
    static func contrastRidge(_ image: CGImage) -> Subjects? {
        let ratio = min(1, 256.0 / Double(max(image.width, image.height)))
        let w = Int(Double(image.width) * ratio)
        let h = Int(Double(image.height) * ratio)
        guard min(w, h) >= 24,
            let context = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            ),
            let data = context.data
        else { return nil }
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
        let threshold = 55
        var labels = [UInt8](repeating: 0, count: w * h)
        let minimumSpan = max(8, w / 5)
        var segment = [Int]()
        func finish() {
            if segment.count >= minimumSpan {
                for index in segment { labels[index] = 1 }
            }
            segment.removeAll(keepingCapacity: true)
        }
        for x in 0..<w {
            let edge = (2..<(h - 2)).first { y in
                let i = y * w + x
                return contrast(i - 2 * w, i) >= threshold && contrast(i - 2 * w, i + w) >= threshold
            }
            guard let y = edge, y >= h / 12 else { finish(); continue }
            if let last = segment.last, abs(last / w - y) > h / 16 { finish() }
            segment.append(y * w + x)
        }
        finish()
        guard labels.contains(1) else { return nil }
        return Subjects(width: w, height: h, labels: labels)
    }
}
