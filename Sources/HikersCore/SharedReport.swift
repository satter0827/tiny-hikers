import Foundation

// The shared format deliberately has no reference to a raw entry, error or persistent identifier.
private struct SharedEvent: Encodable {
    let version: String
    let build: String
    let operation: Int
    let elapsedMs: Int
    let event: Event
    let reason: Reason?
}

extension Diagnostics {
    package func sharedReport() async throws -> Data {
        let context = await entries().filter { $0.isContext || $0.level == .error || $0.level == .fault }
        try Task.checkCancellation()
        var operations: [UUID: Int] = [:]
        let maximumEvents = 64
        let events = context.suffix(maximumEvents).map { entry in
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
