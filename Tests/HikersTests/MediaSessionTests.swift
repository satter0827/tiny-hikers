import Foundation
import CoreGraphics
import Photos
@testable import HikersCore
@testable import HikersMedia
import HikersRendering
@testable import HikersUI
import Testing

@MainActor private final class TestPhotos: PhotoSource {
    let changes = AsyncStream<Void> { $0.finish() }
    var allowed: Set<String> = ["A", "B"]
    var network: [Bool] = []
    var delay = false
    func request() async {}
    func refresh() {}
    func contains(_ id: String) -> Bool { allowed.contains(id) }
    func adjacent(to id: String) -> [Int: String] { id == "A" && contains("B") ? [1: "B"] : [:] }
    func image(_ id: String, for purpose: PhotoLibrary.Purpose) async throws -> CGImage {
        network.append(purpose.options.isNetworkAccessAllowed)
        if delay { try await Task.sleep(for: .seconds(30)) }
        guard allowed.contains(id) else { throw MediaError.photo }
        return Artwork.background(id == "A" ? .cat : .flan)
    }
}

@MainActor @Test func libraryPrefetchStaysLocalAndRevocationHidesThePhoto() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let photos = TestPhotos()
    let session = MediaSession(
        store: WorldStore(directory: folder), diagnostics: Diagnostics(directory: folder), library: photos)
    #expect(!session.containsPersonalImage)
    #expect(!session.refreshLibrary())
    session.openAsset("unknown")
    #expect(!session.busy)
    session.openAsset("A")
    #expect(session.loading && session.busy)
    await session.task?.value
    #expect(session.studio.asset == "A")
    #expect(session.containsPersonalImage)
    session.preparePages()
    await session.prefetch()
    #expect(photos.network == [true, false])
    session.turnPage(1)
    await session.task?.value
    #expect(session.studio.asset == "B")
    #expect(photos.network == [true, false])
    session.turnPage(-1)
    #expect(session.studio.pageOffset == 0)
    photos.allowed.remove("B")
    #expect(session.refreshLibrary())
    #expect(!session.containsPersonalImage)
    #expect(session.studio.pendingRestore?.asset == "B")
    photos.allowed.insert("B")
    #expect(!session.refreshLibrary())
    await session.task?.value
    #expect(session.studio.asset == "B")
    photos.delay = true
    session.openAsset("A")
    let pending = session.task
    await Task.yield()
    photos.allowed.remove("A")
    session.refreshLibrary()
    await pending?.value
    #expect(!session.busy && session.previewImage == nil)
    #expect(session.studio.asset == "B")
    session.studio.choose(.dogs)
    #expect(!session.containsPersonalImage)
    await session.prefetch()
    #expect(session.studio.neighbors.isEmpty)
}

@MainActor @Test func importCancellationAndShareCleanupAreIndependent() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let session = MediaSession(store: nil, diagnostics: Diagnostics(directory: folder))
    session.load { Data() }
    let first = session.task
    session.cancelTask()
    session.openFile(folder.appending(path: "missing"))
    await first?.value
    await session.task?.value
    #expect(session.message == playText("error.open"))
    #expect(!session.busy && !session.saving)
    session.message = nil
    session.studio.choose(.cat)
    session.export(.photo, share: true, reduceMotion: true, audible: false)
    #expect(!session.busy)
    session.studio.capture()
    session.export(.photo, share: true, reduceMotion: false, audible: false)
    await session.task?.value
    let item = try #require(session.shared)
    #expect(FileManager.default.fileExists(atPath: item.url.path))
    session.endSharing(item, true)
    #expect(!session.busy && session.message == playText("error.share"))
    #expect(!FileManager.default.fileExists(atPath: item.url.path))
    session.endSharing(item, false)
}

@MainActor @Test func revocationStopsPendingPersonalExportsButNotSamples() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let photos = TestPhotos()
    let session = MediaSession(store: nil, diagnostics: Diagnostics(directory: folder), library: photos)
    let studio = session.studio
    for sample in [false, true] {
        photos.allowed.insert("A")
        studio.importPhoto(Artwork.background(.cat), original: nil, paths: Backdrop.cat.paths, asset: "A")
        if sample { studio.choose(.dogs) }
        studio.capture()
        session.export(.photo, share: true, reduceMotion: true, audible: false)
        let pending = try #require(session.task)
        photos.allowed.remove("A")
        #expect(session.refreshLibrary())
        await pending.value
        #expect(!session.containsPersonalImage)
        #expect((session.shared != nil) == sample)
        if let item = session.shared { session.endSharing(item, false) }
        #expect(!session.busy)
    }
}

@MainActor @Test func revokedPhotoCannotReachSharingBeforeChangeNotification() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let photos = TestPhotos()
    let session = MediaSession(store: nil, diagnostics: Diagnostics(directory: folder), library: photos)
    session.studio.importPhoto(Artwork.background(.cat), original: nil, paths: Backdrop.cat.paths, asset: "A")
    session.studio.capture()
    session.export(.photo, share: true, reduceMotion: true, audible: false)
    let pending = try #require(session.task)
    photos.allowed.remove("A")
    await pending.value
    #expect(!session.containsPersonalImage)
    #expect(session.shared == nil)
    #expect(!session.busy)
}
