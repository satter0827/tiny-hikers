import Foundation

let historyFileName = "events.jsonl"

#if DEBUG
    import OSLog

    // All mutable state, including deletion and the scheduled flush, belongs to queue.
    package final class Diagnostics: @unchecked Sendable {
        private static let retention: TimeInterval = 7 * 86400
        static let subsystem = "com.satter0827.TinyHikers"
        private let queue = DispatchQueue(label: "com.satter0827.TinyHikers.diagnostics", qos: .utility)
        private let logger = Logger(subsystem: Diagnostics.subsystem, category: "Events")
        private let session = UUID()
        private let file: URL
        private let limit: Int
        private var sequence = 0
        private var lines: [(date: Date, data: Data, context: Bool)] = []
        private var oldest = Date.distantFuture
        private var newest = Date.distantPast
        private var bytes = 0
        private var written = 0
        private var scheduled = false
        private var lastFailure: Entry?
        private let encoder = JSONEncoder()
        private let version: String
        private let build: String
        private let os: String
        private let now: @Sendable () -> Date

        package init(directory: URL, limit: Int = 1_000_000, now: @escaping @Sendable () -> Date = { Date() })
        {
            file = directory.appendingPathComponent(historyFileName)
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

        private var retentionWindow: ClosedRange<Date> {
            let end = now()
            // The timestamp can round up slightly when it is decoded from JSON milliseconds.
            let millisecond: TimeInterval = 0.001
            return end.addingTimeInterval(-Self.retention)...end.addingTimeInterval(millisecond)
        }

        private func loadPrevious() {
            guard let data = try? Data(contentsOf: file) else { return }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .millisecondsSince1970
            let window = retentionWindow
            // Only restore known fields. A partial trailing line after a crash is harmless.
            let entries = data.suffix(limit).split(separator: 10).compactMap { line -> Entry? in
                guard let entry = try? decoder.decode(Entry.self, from: Data(line)),
                    window.contains(entry.time),
                    [entry.version, entry.build, entry.os].allSatisfy({
                        (1...32).contains($0.count) && $0.allSatisfy { "0123456789.".contains($0) }
                    })
                else { return nil }
                return entry
            }
            for entry in entries where entry.session == entries.last?.session { add(entry) }
            if lines.isEmpty { try? FileManager.default.removeItem(at: file) } else { persist() }
        }

        func append(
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
                add(entry)
                if level == .fault { logger.fault("Invalid game state") }
                if level == .error { logger.error("Operation failed") }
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

        private func add(_ entry: Entry) {
            guard var data = try? encoder.encode(entry) else { return }
            data.append(10)
            bytes += data.count
            oldest = min(oldest, entry.time)
            newest = max(newest, entry.time)
            lines.append((entry.time, data, entry.event.isContext))
            prune()
        }

        private func prune() {
            let window = retentionWindow
            guard bytes > limit || oldest < window.lowerBound || newest > window.upperBound else { return }
            // Keep the recent tail, then older context. Leave room for the next batch.
            let compact = bytes > limit
            let target = compact ? limit * 4 / 5 : limit
            let recent = compact ? limit * 3 / 5 : limit
            bytes = 0
            oldest = .distantFuture
            newest = .distantPast
            lines = lines.reversed().filter { line in
                guard window.contains(line.date), bytes + line.data.count <= target,
                    bytes < recent || line.context
                else { return false }
                bytes += line.data.count
                oldest = min(oldest, line.date)
                newest = max(newest, line.date)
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

        func entries() async -> [Entry] {
            await withCheckedContinuation { continuation in
                queue.async(qos: .userInitiated, flags: .enforceQoS) { [self] in
                    prune()
                    persist()
                    let decoder = JSONDecoder()
                    decoder.dateDecodingStrategy = .millisecondsSince1970
                    continuation.resume(
                        returning: lines.compactMap { try? decoder.decode(Entry.self, from: $0.data) })
                }
            }
        }

        package func sharedReport() async throws -> Data {
            let history = await entries()
            let recent = history.lazy.filter { $0.event.includeInReport(at: $0.level) }.suffix(
                ReportItem.limit)
            return try ReportItem.encode(
                recent.map {
                    ReportItem(
                        version: $0.version, build: $0.build, operation: $0.operation,
                        elapsedMs: $0.elapsedMs, event: $0.event, reason: $0.reason)
                })
        }

        package func clear() async throws {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                queue.async(qos: .userInitiated, flags: .enforceQoS) { [self] in
                    do {
                        if FileManager.default.fileExists(atPath: file.path) {
                            try FileManager.default.removeItem(at: file)
                        }
                        lines.removeAll(); oldest = .distantFuture; newest = .distantPast
                        bytes = 0; written = 0; lastFailure = nil
                        continuation.resume()
                    } catch { continuation.resume(throwing: error) }
                }
            }
        }
    }
#else
    package typealias Diagnostics = SessionDiagnostics
#endif
