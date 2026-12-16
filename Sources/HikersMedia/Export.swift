@preconcurrency import AVFoundation
import HikersCore
import HikersRendering
import ImageIO
import UniformTypeIdentifiers

public enum Output: Sendable {
    case video, photo
    public var suffix: String { self == .video ? "mp4" : "jpg" }
}

public struct Export: Sendable {
    public let scene: ExpeditionRenderer
    let maximumSide: Int
    public init(_ scene: ExpeditionRenderer, maximumSide: Int = Photo.maximumSide) {
        self.scene = scene
        self.maximumSide = min(Photo.maximumSide, max(16, maximumSide))
    }

    var size: CGSize {
        let image = scene.background
        let scale = min(1, Double(maximumSide) / Double(max(image.width, image.height)))
        func even(_ pixels: Int) -> Double { max(2, (Double(pixels) * scale / 2).rounded() * 2) }
        return CGSize(width: even(image.width), height: even(image.height))
    }

    public func write(
        _ kind: Output, to destination: URL, sound: Bool = true, frame: Int = Playback.count - 1
    ) async throws {
        try Task.checkCancellation()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Summit." + kind.suffix)
        switch kind {
        case .photo:
            guard let image = scene.bitmap(frame: frame, width: Int(size.width), height: Int(size.height)),
                let target = CGImageDestinationCreateWithURL(
                    file as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
            else { throw MediaError.encode }
            CGImageDestinationAddImage(
                target, image, [kCGImageDestinationLossyCompressionQuality: 0.96] as CFDictionary)
            guard CGImageDestinationFinalize(target) else { throw MediaError.encode }
        case .video:
            let movie = sound ? directory.appendingPathComponent("silent.mp4") : file
            try await render(to: movie)
            if sound {
                let audio = directory.appendingPathComponent("effects.m4a")
                try Effects.write(scene.plan, to: audio)
                try await combine(movie: movie, audio: audio, to: file)
            }
        }
        try Task.checkCancellation()
        // Move only completed output and never replace an existing file.
        try FileManager.default.moveItem(at: file, to: destination)
    }

    private func render(to url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let width = Int(size.width), height = Int(size.height)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [AVVideoAllowFrameReorderingKey: false],
            ])
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input, sourcePixelBufferAttributes: attributes)
        guard writer.canAdd(input) else { throw MediaError.encode }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? MediaError.encode }
        writer.startSession(atSourceTime: .zero)
        defer { if writer.status == .writing { writer.cancelWriting() } }
        guard let pool = adaptor.pixelBufferPool else { throw MediaError.encode }
        for frame in 0..<Playback.count {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? MediaError.encode }
                try await Task.sleep(for: .milliseconds(4))
            }
            try autoreleasepool {
                var result: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &result) == kCVReturnSuccess,
                    let buffer = result
                else { throw MediaError.encode }
                try draw(frame: frame, buffer: buffer)
                let time = CMTime(value: Int64(frame), timescale: Int32(Playback.fps))
                guard adaptor.append(buffer, withPresentationTime: time) else {
                    throw writer.error ?? MediaError.encode
                }
            }
        }
        writer.endSession(atSourceTime: Self.duration)
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? MediaError.encode }
    }

    private func draw(frame: Int, buffer: CVPixelBuffer) throws {
        guard CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { throw MediaError.encode }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer),
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let c = CGContext(
                data: base, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)
        else { throw MediaError.encode }
        c.translateBy(x: 0, y: size.height)
        c.scaleBy(x: 1, y: -1)
        scene.draw(frame: frame, in: c, size: size)
    }

    static let duration = CMTime(value: Int64(Playback.count), timescale: Int32(Playback.fps))

    private func combine(movie: URL, audio: URL, to file: URL) async throws {
        try Task.checkCancellation()
        let composition = AVMutableComposition()
        for (url, type) in [(movie, AVMediaType.video), (audio, .audio)] {
            let source = AVURLAsset(url: url)
            guard let track = try await source.loadTracks(withMediaType: type).first,
                let output = composition.addMutableTrack(
                    withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw MediaError.encode }
            try output.insertTimeRange(
                CMTimeRange(start: .zero, duration: Self.duration), of: track, at: .zero)
        }
        guard
            let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough)
        else { throw MediaError.encode }
        try await session.export(to: file, as: .mp4)
    }
}
