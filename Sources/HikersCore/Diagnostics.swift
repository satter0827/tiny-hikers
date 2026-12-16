import Foundation
import OSLog

// Fields accepted from callers are enums, numbers and per-operation IDs only.
// Never interpolate Error descriptions, image metadata, URLs or gesture coordinates.
package enum Event: String, Codable, Sendable {
    case launch, active, inactive, background, disappeared, slowUpdate, updatesResumed
    case restoreStarted, restoreMissing, restoreFailed, layoutConverted, restored
    case checkpoint, saveFailed, saveRecovered, saved, cleanupFailed, resetFailed, frameOpened, sampleClosed
    case photoStarted, decoded, visionFallback, visionResult, terrainReady, photoFailed, cancelled
    case exportStarted, exportStep, encoded, delivered, exportFailed, sharePresented, shareDismissed
    case replacementRequested, sample, edit, committed, captured, grab, release, tap, call, added, removed,
        undone, rejected
    case supportChanged, bridgeDetached, bounced, landed, fell, returnStarted, returned, pickedUp,
        invalidState
}

package enum Reason: String, Codable, Sendable {
    case manifestRead, manifestDecode, validation, imageRead, dimensions
    case directory, backup, imageEncode, imageWrite, manifestEncode, manifestWrite, cleanup
    case timer, phase, world, actors, edit, exit, menu, processing, dialog
    case picker, file, decode, vision, noSubject, invalidMask, mask, manual, automatic
    case photo, video, render, effects, mux, finalize, permission, original, save, share
    case limit, bridgeSpan, placement, gather, missingActor, bridgeRemoved, bridgeMoved, renumbered
    case unrelatedRider, invalidFloor, impact, outOfBounds, jump, contact, interrupted
}

package enum Severity: String, Codable, Sendable {
    case debug, info, notice, error, fault
}

package struct Evidence: Codable, Sendable {
    package var tick: Int?
    package var actor: Int?
    package var kind: Kind?
    package var related: Int?
    package var previousFloor: Int?
    package var floor: Int?
    package var action: Action?
    package var count: Int?
    package var sound: Bool?
    package var share: Bool?
    package var sample: Backdrop?
    package var seed: UInt64?
    package var trigger: Reason?
    package var delayMs: Int?
    package var returnStyle: ReturnStyle?

    package init(
        tick: Int? = nil, actor: Int? = nil, kind: Kind? = nil, related: Int? = nil,
        previousFloor: Int? = nil, floor: Int? = nil, action: Action? = nil, count: Int? = nil,
        sound: Bool? = nil, share: Bool? = nil, sample: Backdrop? = nil, seed: UInt64? = nil,
        trigger: Reason? = nil, delayMs: Int? = nil, returnStyle: ReturnStyle? = nil
    ) {
        self.tick = tick; self.actor = actor; self.kind = kind; self.related = related
        self.previousFloor = previousFloor; self.floor = floor; self.action = action
        self.count = count; self.sound = sound; self.share = share; self.sample = sample
        self.seed = seed; self.trigger = trigger; self.delayMs = delayMs; self.returnStyle = returnStyle
    }
}

enum FailureDomain: String, Codable, Sendable {
    case cocoa, posix, av, vision, photos, decoding, other

    init(_ error: Error) {
        if error is DecodingError { self = .decoding; return }
        switch (error as NSError).domain {
        case NSCocoaErrorDomain: self = .cocoa
        case NSPOSIXErrorDomain: self = .posix
        case "AVFoundationErrorDomain": self = .av
        case "com.apple.Vision": self = .vision
        case "PHPhotosErrorDomain": self = .photos
        default: self = .other
        }
    }
}

struct Entry: Codable, Sendable {
    let session: UUID
    let sequence: Int
    let time: Date
    let version: String
    let build: String
    let platform: Platform
    let os: String
    let operation: UUID
    let elapsedMs: Int
    let level: Severity
    let event: Event
    let reason: Reason?
    let domain: FailureDomain?
    let code: Int?
    let details: Evidence

    // Keep setup, user actions and failures longer than routine physics and autosaves.
    var isContext: Bool {
        switch event {
        case .landed, .bounced, .supportChanged, .fell, .returnStarted, .returned, .pickedUp,
            .checkpoint, .saved, .updatesResumed, .slowUpdate:
            false
        default:
            true
        }
    }

    func repeats(_ prior: Entry) -> Bool {
        operation == prior.operation && event == prior.event && reason == prior.reason
            && domain == prior.domain && code == prior.code && details.actor == prior.details.actor
            && details.related == prior.details.related && details.floor == prior.details.floor
            && (0..<30).contains(time.timeIntervalSince(prior.time))
    }

    enum Platform: String, Codable {
        case mac, iPhone, simulator
        static var current: Self {
            #if targetEnvironment(simulator)
                .simulator
            #elseif os(iOS)
                .iPhone
            #else
                .mac
            #endif
        }
    }
}

package struct Trace: Sendable {
    // Scoped to the operation, including its async work. Uninstrumented library calls are silent.
    @TaskLocal package static var current: Trace?
    let diagnostics: Diagnostics
    let id = UUID()
    private let start = ContinuousClock.now
    private static let signposter = OSSignposter(subsystem: Diagnostics.subsystem, category: "Performance")

    package init(_ diagnostics: Diagnostics) { self.diagnostics = diagnostics }

    package func record(_ event: Event, _ details: Evidence) {
        record(event, .info, details)
    }

    package func record(
        _ event: Event, _ level: Severity = .info, reason: Reason? = nil,
        error: Error? = nil, _ details: Evidence = Evidence()
    ) {
        let duration = start.duration(to: .now).components
        let ms = Int(duration.seconds * 1000 + duration.attoseconds / 1_000_000_000_000_000)
        diagnostics.append(id, ms, event, level, reason, error, details)
    }

    package func measure<T>(_ name: StaticString, _ body: () throws -> T) rethrows -> T {
        let interval = Self.signposter.beginInterval(name, id: Self.signposter.makeSignpostID())
        defer { Self.signposter.endInterval(name, interval) }
        return try Self.$current.withValue(self, operation: body)
    }

    package func measure<T: Sendable>(_ name: StaticString, _ body: @Sendable () async throws -> T)
        async rethrows -> T
    {
        let interval = Self.signposter.beginInterval(name, id: Self.signposter.makeSignpostID())
        defer { Self.signposter.endInterval(name, interval) }
        return try await Self.$current.withValue(self) { try await body() }
    }
}

// All mutable state, including deletion and the scheduled flush, belongs to queue.
package final class Diagnostics: @unchecked Sendable {
    static let subsystem = "com.satter0827.TinyHikers"
    private let queue = DispatchQueue(label: "com.satter0827.TinyHikers.diagnostics", qos: .utility)
    private let logger = Logger(subsystem: Diagnostics.subsystem, category: "Events")
    private let session = UUID()
    private let file: URL
    private let limit: Int
    private var sequence = 0
    private var lines: [(date: Date, data: Data, context: Bool)] = []
    private var oldest = Date.distantFuture
    private var bytes = 0
    private var written = 0
    private var scheduled = false
    private var lastFailure: Entry?
    private let encoder = JSONEncoder()
    private let version: String
    private let build: String
    private let os: String
    private let now: @Sendable () -> Date

    package init(directory: URL, limit: Int = 1_000_000, now: @escaping @Sendable () -> Date = { Date() }) {
        file = directory.appendingPathComponent("events.jsonl")
        self.limit = limit
        self.now = now
        let v = ProcessInfo.processInfo.operatingSystemVersion
        os = "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = .sortedKeys
        queue.async { self.loadPrevious() }
    }

    private func loadPrevious() {
        guard let data = try? Data(contentsOf: file) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let cutoff = now().addingTimeInterval(-7 * 86400)
        // Only restore known fields. A partial trailing line after a crash is harmless.
        let entries = data.suffix(limit).split(separator: 10).compactMap {
            try? decoder.decode(Entry.self, from: Data($0))
        }
        for entry in entries where entry.session == entries.last?.session && entry.time >= cutoff {
            guard
                [entry.version, entry.build, entry.os].allSatisfy({
                    $0.count <= 32 && $0.allSatisfy { "0123456789.".contains($0) }
                })
            else { continue }
            add(entry)
        }
        if lines.isEmpty { try? FileManager.default.removeItem(at: file) } else { persist() }
    }

    fileprivate func append(
        _ operation: UUID, _ ms: Int, _ event: Event, _ level: Severity,
        _ reason: Reason?, _ error: Error?, _ details: Evidence
    ) {
        let time = now()
        let code = error.map { ($0 as NSError).code }
        let domain = error.map(FailureDomain.init)
        queue.async { [self] in
            let entry = Entry(
                session: session, sequence: sequence + 1, time: time, version: version,
                build: build, platform: .current, os: os, operation: operation, elapsedMs: ms,
                level: level, event: event, reason: reason, domain: domain, code: code, details: details)
            if event == .saveFailed || level == .fault {
                if let lastFailure, entry.repeats(lastFailure) { return }
                lastFailure = entry
            } else if event == .saved || event == .saveRecovered {
                lastFailure = nil
            }
            sequence = entry.sequence
            guard let line = add(entry) else { return }
            let message = String(decoding: line.dropLast(), as: UTF8.self)
            switch level {
            case .debug: logger.debug("\(message, privacy: .public)")
            case .info: logger.info("\(message, privacy: .public)")
            case .notice: logger.notice("\(message, privacy: .public)")
            case .error: logger.error("\(message, privacy: .public)")
            case .fault: logger.fault("\(message, privacy: .public)")
            }
            if level == .error || level == .fault || event == .background || event == .disappeared {
                persist()
            } else if !scheduled {
                scheduled = true
                queue.asyncAfter(deadline: .now() + 0.5) { [self] in
                    scheduled = false; persist()
                }
            }
        }
    }

    @discardableResult private func add(_ entry: Entry) -> Data? {
        guard var data = try? encoder.encode(entry) else { return nil }
        data.append(10)
        bytes += data.count
        oldest = min(oldest, entry.time)
        lines.append((entry.time, data, entry.isContext))
        prune()
        return data
    }

    private func prune() {
        let cutoff = now().addingTimeInterval(-7 * 86400)
        guard bytes > limit || oldest < cutoff else { return }
        // Keep the recent tail, then older context. Leave room for the next batch.
        let compact = bytes > limit
        let target = compact ? limit * 4 / 5 : limit
        let recent = compact ? limit * 3 / 5 : limit
        bytes = 0
        oldest = .distantFuture
        lines = lines.reversed().filter { line in
            guard line.date >= cutoff, bytes + line.data.count <= target,
                bytes < recent || line.context
            else { return false }
            bytes += line.data.count
            oldest = min(oldest, line.date)
            return true
        }.reversed()
        written = 0
        if lines.isEmpty { try? FileManager.default.removeItem(at: file) }
    }

    private func persist() {
        guard written < lines.count else { return }
        do {
            var data = Data()
            for line in lines.dropFirst(written) { data.append(line.data) }
            if written == 0 {
                var folder = file.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try folder.setResourceValues(values)
                try data.write(to: file, options: .atomic)
            } else {
                let handle = try FileHandle(forWritingTo: file)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            }
            written = lines.count
        } catch {
            // Retry a full replacement next time. Never propagate a log failure to the game.
            written = 0
        }
    }

    package func snapshot() async -> Data {
        await withCheckedContinuation { continuation in
            queue.async(qos: .userInitiated, flags: .enforceQoS) { [self] in
                prune()
                persist()
                var data = Data("[\n".utf8)
                for (i, line) in lines.enumerated() {
                    if i > 0 { data.append(contentsOf: ",\n".utf8) }
                    data.append(line.data.dropLast())
                }
                data.append(contentsOf: "\n]".utf8)
                continuation.resume(returning: data)
            }
        }
    }

    package func clear() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async(qos: .userInitiated, flags: .enforceQoS) { [self] in
                do {
                    if FileManager.default.fileExists(atPath: file.path) {
                        try FileManager.default.removeItem(at: file)
                    }
                    lines.removeAll(); oldest = .distantFuture; bytes = 0; written = 0; lastFailure = nil
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
    }
}
