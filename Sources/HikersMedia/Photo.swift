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
        let subjects = detect(image)
        try Task.checkCancellation()
        return Photo(image: image, subjects: subjects)
    }

    private static func detect(_ image: CGImage) -> Subjects? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do { try handler.perform([request]) } catch { return nil }
        guard let mask = request.results?.first?.instanceMask,
            CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent8,
            CVPixelBufferLockBaseAddress(mask, .readOnly) == kCVReturnSuccess
        else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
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
}
