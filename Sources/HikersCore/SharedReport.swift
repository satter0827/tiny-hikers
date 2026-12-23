import Foundation
import Synchronization

// The shared format deliberately has no reference to a raw entry, error or persistent identifier.
private struct SharedEvent: Encodable {
    let version: String
    let build: String
    let operation: Int
    let elapsedMs: Int
    let event: Event
    let reason: Reason?
}

struct ReportItem: Sendable {
    static let limit = 64
    let version: String
    let build: String
    let operation: UUID
    let elapsedMs: Int
    let event: Event
    let reason: Reason?

    static func encode(_ items: [Self]) throws -> Data {
        try Task.checkCancellation()
        var operations: [UUID: Int] = [:]
        let events = items.map { entry in
            let number = operations[entry.operation] ?? (operations.count + 1)
            operations[entry.operation] = number
            return SharedEvent(
                version: entry.version, build: entry.build,
                operation: number, elapsedMs: entry.elapsedMs,
                event: entry.event, reason: entry.reason)
        }
        return try JSONEncoder().encode(events)
    }
}

// Release builds accept only the fields used by the optional report.
package final class SessionDiagnostics: Sendable {
    private let recent = Mutex<[ReportItem]>([])
    private let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    private let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    private let directory: URL

    package init(directory: URL) {
        self.directory = directory
        try? removePreviousHistory()
    }

    // Never read or export an older build's log. unlinkat cannot remove a directory tree.
    private func removePreviousHistory() throws {
        let folder = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard folder != -1 else {
            if errno == ENOENT { return }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { close(folder) }
        if unlinkat(folder, historyFileName, 0) == -1 && errno != ENOENT {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    func append(_ operation: UUID, _ ms: Int, _ event: Event, _ level: Severity, _ reason: Reason?) {
        guard event.includeInReport(at: level) else { return }
        recent.withLock { items in
            if items.count == ReportItem.limit { items.removeFirst() }
            items.append(
                ReportItem(
                    version: version, build: build, operation: operation,
                    elapsedMs: ms, event: event, reason: reason))
        }
    }

    package func sharedReport() async throws -> Data {
        try ReportItem.encode(recent.withLock { $0 })
    }

    package func clear() async throws {
        recent.withLock { $0.removeAll() }
        try removePreviousHistory()
    }
}
