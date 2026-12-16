@preconcurrency import AVFoundation
import Darwin
import HikersCore
@testable import HikersMedia
import HikersRendering
import ImageIO
import Testing
import UniformTypeIdentifiers

private func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func jpeg(_ image: CGImage, orientation: Int = 1) throws -> Data {
    let data = NSMutableData()
    let target = try #require(
        CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(
        target, image,
        [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Test camera"],
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 35.0, kCGImagePropertyGPSLatitudeRef: "N",
            ],
        ] as CFDictionary)
    try #require(CGImageDestinationFinalize(target))
    return data as Data
}

private func rgb(_ image: CGImage) throws -> [UInt8] {
    let width = 80, height = 72
    let ctx = try #require(
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let data = try #require(ctx.data)
    return Array(
        UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
}

private func difference(_ a: CGImage, _ b: CGImage) throws -> Double {
    let x = try rgb(a), y = try rgb(b)
    let total = zip(x, y).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
    return Double(total) / Double(x.count)
}

@Test func unavailableVisionRequiresAContinuousRidge() throws {
    for mountain in Mountain.allCases {
        let image = ExpeditionRenderer(mountain).background
        let ridge = try #require(Photo.contrastRidge(image))
        let trail = try #require(ridge.route(for: 1, aspect: Double(image.width) / Double(image.height)))
        let onRidge = trail.points.filter {
            abs($0.y * 900 - mountain.route.height($0.x * 1000)) < 25
        }
        #expect(Double(onRidge.count) >= 0.90 * Double(trail.points.count))
    }
    let blank = try #require(
        CGContext(
            data: nil, width: 240, height: 160, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    blank.setFillColor(CGColor(gray: 0.5, alpha: 1))
    blank.fill(CGRect(x: 0, y: 0, width: 240, height: 160))
    let image = try #require(blank.makeImage())
    #expect(Photo.contrastRidge(image) == nil)
    blank.setFillColor(CGColor(gray: 0, alpha: 1))
    for start in stride(from: 0, to: 240, by: 40) {
        blank.fill(CGRect(x: start, y: 0, width: 22, height: 80))
    }
    let fragments = try #require(blank.makeImage())
    #expect(Photo.contrastRidge(fragments) == nil)
}

@Test func decodeAndProtectOriginal() async throws {
    let dir = try folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let image = try #require(ExpeditionRenderer(.cat).bitmap(frame: 0, width: 480))
    let data = try jpeg(image, orientation: 6)
    let photo = try await Photo.load(data)
    #expect(photo.image.width == 432 && photo.image.height == 480)
    let trail = try #require(Trail([CGPoint(x: 0.1, y: 0.7), CGPoint(x: 0.8, y: 0.3)], aspect: photo.aspect))
    let scene = ExpeditionRenderer(photo: photo.image, plan: Expedition(trail: trail))
    let output = dir.appendingPathComponent("summit.jpg")
    let exporter = Export(scene)
    try await exporter.write(.photo, to: output)
    let source = try #require(CGImageSourceCreateWithURL(output as CFURL, nil))
    let result = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(result.width == 432 && result.height == 480)
    let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
    #expect(properties[kCGImagePropertyGPSDictionary as String] == nil)
    let tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
    #expect(tiff?[kCGImagePropertyTIFFModel as String] == nil)
    let still = try #require(scene.bitmap(frame: Playback.count - 1, width: 432))
    #expect(try difference(still, result) < 4)
    let original = dir.appendingPathComponent("source.jpg")
    try data.write(to: original)
    await #expect(throws: (any Error).self) { try await exporter.write(.photo, to: original) }
    #expect(try Data(contentsOf: original) == data)
    await #expect(throws: MediaError.photo) { _ = try await Photo.load(Data()) }
}

@Test(arguments: [true, false])
func movieRoundTrip(sound: Bool) async throws {
    let dir = try folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("summit.mp4")
    let scene = ExpeditionRenderer(sound ? .cat : .ice)
    try await Export(scene, maximumSide: 400).write(.video, to: file, sound: sound)
    let asset = AVURLAsset(url: file)
    let duration = try await asset.load(.duration)
    #expect(abs(duration.seconds - 8) < 0.001)
    let audio = try await asset.loadTracks(withMediaType: .audio)
    #expect(audio.count == (sound ? 1 : 0))
    let tracks = try await asset.loadTracks(withMediaType: .video)
    let track = try #require(tracks.first)
    let size = try await track.load(.naturalSize)
    #expect(size == CGSize(width: 400, height: 360))
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    reader.add(output)
    try #require(reader.startReading())
    var count = 0
    while let sample = output.copyNextSampleBuffer() {
        // AVFoundation can emit empty markers at edit boundaries.
        guard CMSampleBufferGetNumSamples(sample) > 0 else { continue }
        #expect(CMSampleBufferGetPresentationTimeStamp(sample) == CMTime(value: Int64(count), timescale: 30))
        count += CMSampleBufferGetNumSamples(sample)
    }
    #expect(count == Playback.count)
    #expect(reader.status == .completed)
    let generator = AVAssetImageGenerator(asset: asset)
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    for frame in [0, 120, 239] {
        let decoded = try await generator.image(at: CMTime(value: Int64(frame), timescale: 30)).image
        let expected = try #require(scene.bitmap(frame: frame, width: 400))
        #expect(try difference(decoded, expected) < 8)
    }
}

@Test func oddPortraitHasOneExportSize() async throws {
    let dir = try folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let image = try #require(
        ExpeditionRenderer(.ice).background.cropping(to: CGRect(x: 120, y: 50, width: 317, height: 501)))
    let trail = try #require(
        Trail([CGPoint(x: 0.8, y: 0.67), CGPoint(x: 0.2, y: 0.29)], aspect: 317.0 / 501))
    let scene = ExpeditionRenderer(photo: image, plan: Expedition(trail: trail))
    let exporter = Export(scene)
    let jpg = dir.appendingPathComponent("portrait.jpg")
    let mp4 = dir.appendingPathComponent("portrait.mp4")
    try await exporter.write(.photo, to: jpg)
    try await exporter.write(.video, to: mp4, sound: false)
    let source = try #require(CGImageSourceCreateWithURL(jpg as CFURL, nil))
    let still = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: mp4))
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    let (last, actual) = try await generator.image(at: CMTime(value: 239, timescale: 30))
    #expect(actual == CMTime(value: 239, timescale: 30))
    #expect(last.width == still.width && last.height == still.height)
    #expect(last.width == 318 && last.height == 502)
    let error = try difference(last, still)
    #expect(error < 8)
}

@Test func relaunchRemovesInterruptedExportsOnly() throws {
    let root = try folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = FileManager.default
    let abandoned = root.appendingPathComponent(String(pid_t.max))
    let active = root.appendingPathComponent(String(getppid()))
    let unrelated = root.appendingPathComponent("other")
    for entry in [abandoned, active, unrelated] {
        try manager.createDirectory(at: entry, withIntermediateDirectories: false)
        try Data([1]).write(to: entry.appendingPathComponent("file"))
    }
    let first = try ExportFiles(root: root).createDirectory()
    #expect(!manager.fileExists(atPath: abandoned.path))
    try Data([2]).write(to: first.appendingPathComponent("interrupted.mp4"))
    let second = try ExportFiles(root: root).createDirectory()
    #expect(!manager.fileExists(atPath: first.path))
    for url in [second, active, unrelated] { #expect(manager.fileExists(atPath: url.path)) }
}

@Test func canceledVideoDoesNotLeaveOutput() async throws {
    let dir = try folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("cancel.mp4")
    let job = Task { try await Export(ExpeditionRenderer(.pudding)).write(.video, to: file) }
    job.cancel()
    await #expect(throws: CancellationError.self) { try await job.value }
    #expect(!FileManager.default.fileExists(atPath: file.path))
}
