@preconcurrency import AVFoundation
import Darwin
import HikersCore
import HikersRendering
import ImageIO
import UniformTypeIdentifiers

public enum Output: Sendable {
    case video, photo
    public var suffix: String { self == .video ? "mp4" : "jpg" }
}

/// Both the encoder and the system share sheet may be interrupted by process termination.
package struct ExportFiles: Sendable {
    package static let current = ExportFiles(
        root: FileManager.default.temporaryDirectory.appendingPathComponent(
            "com.satter0827.TinyHikers.Exports"))
    private let folder: URL

    init(root: URL) {
        let pid = getpid()
        folder = root.appendingPathComponent(String(pid))
        let manager = FileManager.default
        guard (try? root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
            let entries = try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        else { return }
        for entry in entries {
            guard let owner = pid_t(entry.lastPathComponent), owner > 0,
                String(owner) == entry.lastPathComponent
            else { continue }
            // Signal zero probes existence without signaling a running editor.
            if owner == pid || (kill(owner, 0) == -1 && errno == ESRCH) {
                try? manager.removeItem(at: entry)
            }
        }
    }

    package func createDirectory() throws -> URL {
        let location = folder.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: location, withIntermediateDirectories: true)
        return location
    }
}

public struct Export: Sendable {
    public let scene: SceneRenderer
    let maximumSide: Int
    let frames: [Frame]
    public init(_ scene: SceneRenderer, frames: [Frame], maximumSide: Int = Photo.maximumSide) {
        self.scene = scene
        self.frames = frames
        self.maximumSide = min(Photo.maximumSide, max(16, maximumSide))
    }

    var size: CGSize {
        let image = scene.background
        let scale = min(1, Double(maximumSide) / Double(max(image.width, image.height)))
        func even(_ pixels: Int) -> Double { max(2, (Double(pixels) * scale / 2).rounded() * 2) }
        return CGSize(width: even(image.width), height: even(image.height))
    }

    public func write(
        _ kind: Output, to destination: URL, sound: Bool = true, frame: Int? = nil
    ) async throws {
        var stage = Reason.render
        do {
            try Task.checkCancellation()
            guard !frames.isEmpty else { throw MediaError.encode }
            stage = .directory
            let directory = try ExportFiles.current.createDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let file = directory.appendingPathComponent("Summit." + kind.suffix)
            stage = .render
            Trace.current?.record(.exportStep, reason: stage)
            switch kind {
            case .photo:
                guard
                    let image = scene.bitmap(
                        frame: frames[min(frames.count - 1, max(0, frame ?? frames.count - 1))],
                        width: Int(size.width), height: Int(size.height)),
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
                    stage = .effects
                    Trace.current?.record(.exportStep, reason: stage)
                    try Effects.write(frames.map(\.sounds), to: audio)
                    stage = .mux
                    Trace.current?.record(.exportStep, reason: stage)
                    try await combine(movie: movie, audio: audio, to: file)
                }
            }
            try Task.checkCancellation()
            // Move only completed output and never replace an existing file.
            stage = .finalize
            try FileManager.default.moveItem(at: file, to: destination)
            Trace.current?.record(.encoded, .notice, reason: stage)
        } catch {
            if !(error is CancellationError) && !Task.isCancelled {
                Trace.current?.record(.exportFailed, .error, reason: stage, error: error)
            }
            throw error
        }
    }

    private func render(to url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let width = Int(size.width), height = Int(size.height)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_IEC_sRGB,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
                ],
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
        for frame in 0..<frames.count {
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
                let time = CMTime(value: Int64(frame), timescale: Int32(Recording.fps))
                guard adaptor.append(buffer, withPresentationTime: time) else {
                    throw writer.error ?? MediaError.encode
                }
            }
        }
        writer.endSession(atSourceTime: duration)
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
        scene.draw(frame: frames[frame], in: c, size: size)
    }

    var duration: CMTime { CMTime(value: Int64(frames.count), timescale: Int32(Recording.fps)) }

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
                CMTimeRange(start: .zero, duration: duration), of: track, at: .zero)
        }
        guard
            let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough)
        else { throw MediaError.encode }
        try await session.export(to: file, as: .mp4)
    }
}
