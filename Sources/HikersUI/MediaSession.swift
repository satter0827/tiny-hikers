import CoreGraphics
import Foundation
import HikersCore
import HikersMedia
import HikersRendering
import Observation

@MainActor protocol PhotoSource: AnyObject, Sendable {
    var changes: AsyncStream<Void> { get }
    func request() async
    func refresh()
    func contains(_ id: String) -> Bool
    func adjacent(to id: String) -> [Int: String]
    func image(_ id: String, for purpose: PhotoLibrary.Purpose) async throws -> CGImage
}

extension PhotoLibrary: PhotoSource {}

/// The owner of a foreground operation also owns its cancellation and cleanup.
@MainActor @Observable final class MediaSession {
    private enum Activity {
        case idle, loading(String?), rendering, saving
    }
    let studio: Studio
    let library: any PhotoSource
    private var activity = Activity.idle
    @ObservationIgnored private(set) var task: Task<Void, Never>?
    private(set) var previewImage: CGImage?
    private(set) var revision = 0
    private var nearby: [Int: String] = [:]
    var shared: Delivery?
    var message: String?

    init(store: WorldStore?, diagnostics: Diagnostics? = nil, library: any PhotoSource = PhotoLibrary()) {
        self.library = library
        studio = Studio(store: store, diagnostics: diagnostics)
    }

    var busy: Bool {
        if case .idle = activity { return shared != nil }
        return true
    }
    var loading: Bool {
        if case .loading = activity { return true }
        return false
    }
    private var requestedAsset: String? {
        if case .loading(let id) = activity { return id }
        return nil
    }
    var saving: Bool {
        if case .saving = activity { return true }
        return false
    }
    var containsPersonalImage: Bool {
        if case .photo = studio.world.background { return true }
        return previewImage != nil || !studio.neighbors.isEmpty
    }

    var fixtures: [Backdrop] {
        #if DEBUG
            if ProcessInfo.processInfo.environment["TEST_PLAYGROUND"].flatMap(UUID.init(uuidString:)) != nil {
                return [.flan, .cat, .dogs]
            }
        #endif
        return []
    }

    func accessible(_ id: String) -> Bool {
        fixtures.contains { $0.rawValue == id } || library.contains(id)
    }

    @discardableResult func refreshLibrary() -> Bool {
        // Opening the empty frame or a directly imported file needs no library enumeration.
        guard
            studio.asset != nil || studio.pendingRestore?.asset != nil || studio.recoveryAsset != nil
                || requestedAsset != nil
        else {
            return false
        }
        if fixtures.isEmpty { library.refresh() }
        if let requestedAsset, !accessible(requestedAsset) { cancelTask() }
        if let asset = studio.recoveryAsset, !accessible(asset) { studio.resolveRecovery(accept: false) }
        var hidden = false
        if let id = studio.asset, !accessible(id) {
            if loading { cancelTask() }
            if case .rendering = activity, !studio.sampling { cancelTask() }
            do { try studio.checkpoint(.phase) } catch { message = playText.feedback(.saveError) }
            studio.hideUnavailablePhoto()
            hidden = true
        }
        preparePages()
        return hidden
    }

    func preparePages() {
        if !studio.sampling, !busy, let id = studio.pendingRestore?.asset, accessible(id) {
            openAsset(id)
        }
        revision += 1
        nearby = [:]; studio.neighbors = [:]; studio.directions = []
    }

    func prefetch() async {
        nearby = [:]
        studio.neighbors = [:]; studio.directions = []
        guard !studio.sampling, let id = studio.asset else { return }
        if let index = fixtures.firstIndex(where: { $0.rawValue == id }) {
            for d in [-1, 1] where fixtures.indices.contains(index + d) {
                let sample = fixtures[index + d]
                nearby[d] = sample.rawValue
                studio.neighbors[d] = Artwork.background(sample)
            }
        } else {
            nearby = library.adjacent(to: id)
        }
        studio.directions = Set(nearby.keys)
        let generation = revision
        await withTaskGroup(of: (Int, CGImage?).self) { group in
            for (direction, key) in nearby where studio.neighbors[direction] == nil {
                group.addTask { [library] in (direction, try? await library.image(key, for: .prefetch)) }
            }
            for await (direction, image) in group {
                guard !Task.isCancelled, revision == generation, studio.asset == id, !studio.sampling,
                    let key = nearby[direction], accessible(key)
                else { return }
                studio.neighbors[direction] = image
            }
        }
    }

    func turnPage(_ direction: Int) {
        guard !busy, let id = nearby[direction], studio.directions.contains(direction) else {
            studio.pageOffset = 0; return
        }
        openAsset(id, preview: studio.neighbors[direction])
    }

    func openAsset(_ id: String, preview: CGImage? = nil) {
        guard !busy, accessible(id) else { studio.pageOffset = 0; return }
        if let sample = fixtures.first(where: { $0.rawValue == id }) {
            studio.importPhoto(Artwork.background(sample), original: nil, paths: sample.paths, asset: id)
            studio.pageOffset = 0
            return
        }
        let source = studio.world.state.id
        let trace = studio.operation()
        trace?.record(.photoStarted, .notice, reason: .picker)
        activity = .loading(id)
        task = Task {
            defer { finish() }
            var stage = Reason.decode
            do {
                let image: CGImage
                if let preview {
                    image = preview
                } else {
                    image = try await Trace.measureAsync("Load photo", trace: trace) { [library] in
                        try await library.image(id, for: .display)
                    }
                }
                try Task.checkCancellation()
                guard studio.world.state.id == source, accessible(id) else { throw MediaError.photo }
                previewImage = image
                stage = .layout
                var paths = [Ridge]()
                if try studio.needsAnalysis(image, asset: id) {
                    stage = .vision
                    paths = try await Trace.measureAsync("Photo analysis", trace: trace) {
                        try await Photo.analyze(image).paths
                    }
                }
                try Task.checkCancellation()
                guard studio.world.state.id == source, accessible(id) else { throw MediaError.photo }
                Trace.withCurrent(trace) {
                    studio.importPhoto(image, original: nil, paths: paths, asset: id)
                }
            } catch {
                if Task.isCancelled || error is CancellationError {
                    trace?.record(.cancelled, reason: stage)
                    return
                }
                trace?.record(.photoFailed, .error, reason: stage, error: error)
                message = playText("error.open")
            }
        }
    }

    func openFile(_ url: URL) {
        load(original: url) {
            guard url.isFileURL else { throw MediaError.photo }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try Data(contentsOf: url)
        }
    }

    func cancelTask() {
        guard !saving else { return }
        task?.cancel()
        reset()
    }

    private func reset() {
        task = nil
        activity = .idle
        previewImage = nil
        studio.pageOffset = 0
    }

    private func finish() {
        if !Task.isCancelled { reset() }
    }

    func load(original: URL? = nil, _ data: @escaping @Sendable () async throws -> Data) {
        guard !busy else { return }
        activity = .loading(nil)
        let origin = studio.world.state.id
        let trace = studio.operation()
        let source = original == nil ? Reason.picker : .file
        trace?.record(.photoStarted, .notice, reason: source)
        task = Task {
            var stage = source
            defer { finish() }
            do {
                try Task.checkCancellation()
                let bytes = try await data()
                stage = .decode
                let (photo, key) = try await Trace.measureAsync("Photo analysis", trace: trace) {
                    try await Photo.openFile(bytes)
                }
                try Task.checkCancellation()
                guard studio.world.state.id == origin else { throw CancellationError() }
                Trace.withCurrent(trace) {
                    studio.importPhoto(
                        photo.image, original: original, paths: photo.paths,
                        key: key)
                }
            } catch {
                if Task.isCancelled || error is CancellationError {
                    trace?.record(.cancelled, reason: stage); return
                }
                trace?.record(.photoFailed, .error, reason: stage, error: error)
                if !Task.isCancelled { message = playText("error.open") }
            }
        }
    }

    func export(_ kind: Output, share: Bool, reduceMotion: Bool, audible: Bool) {
        guard studio.reviewing, !busy, let image = studio.world.image else { return }
        // A sample may have a library photo as its return destination.
        let asset = studio.world.state.asset
        studio.playing = false
        let renderer = SceneRenderer(image, reduceMotion: reduceMotion)
        let frames = studio.clip
        let frame = studio.index
        let effects = audible
        activity = .rendering
        let trace = studio.operation()
        trace?.record(
            .exportStarted, .notice, reason: kind == .video ? .video : .photo,
            Evidence(tick: studio.game.tick, count: frames.count, sound: effects, share: share))
        task = Task {
            var stage = Reason.directory
            defer { finish() }
            do {
                try checkExportPermission(for: asset)
                let item = try Delivery(kind, trace: trace)
                var handedOff = false
                defer { if !handedOff { item.discard() } }
                stage = .render
                try await Trace.measureAsync("Encode", trace: trace) {
                    try await Export(renderer, frames: frames).write(
                        kind, to: item.url, sound: effects, frame: frame)
                }
                try checkExportPermission(for: asset)
                if share {
                    trace?.record(.sharePresented, reason: .share)
                    shared = item
                    handedOff = true
                } else {
                    // Once the system owns the save, it controls cancellation.
                    stage = .save
                    activity = .saving
                    if try await item.save(protecting: studio.original) {
                        trace?.record(.delivered, .notice, reason: .save)
                        message = kind == .video ? playText("saved.video") : playText("saved.photo")
                    } else {
                        trace?.record(.cancelled, reason: .save)
                    }
                }
            } catch is Delivery.OriginalFile {
                trace?.record(.rejected, .notice, reason: .original)
                message = playText("error.original")
            } catch MediaError.permission {
                trace?.record(.rejected, .notice, reason: .permission)
                message = playText("error.permission", playText("app.name"))
            } catch {
                if Task.isCancelled || error is CancellationError {
                    trace?.record(.cancelled, reason: stage); return
                }
                if stage != .render { trace?.record(.exportFailed, .error, reason: stage, error: error) }
                if !Task.isCancelled { message = share ? playText("error.export") : playText("error.save") }
            }
        }
    }

    private func checkExportPermission(for asset: String?) throws {
        try Task.checkCancellation()
        // A PhotoKit change notification may still be queued when encoding finishes.
        if let asset, !accessible(asset) {
            refreshLibrary()
            throw CancellationError()
        }
    }

    func endSharing(_ item: Delivery, _ failed: Bool) {
        guard item.finishSharing(current: &shared) else { return }
        if failed { message = playText("error.share") }
    }
}
