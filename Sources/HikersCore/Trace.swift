import Foundation
#if DEBUG
    import OSLog
#endif

package struct Trace: Sendable {
    // Scoped to the operation, including its async work. Uninstrumented library calls are silent.
    @TaskLocal package static var current: Trace?
    let diagnostics: Diagnostics
    let id = UUID()
    private let start = ContinuousClock.now
    #if DEBUG
        private static let signposter = OSSignposter(
            subsystem: Diagnostics.subsystem, category: "Performance")
    #endif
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
        #if DEBUG
            diagnostics.append(id, ms, event, level, reason, error, details)
        #else
            diagnostics.append(id, ms, event, level, reason)
        #endif
    }

    package func measure<T>(_ name: StaticString, _ body: () throws -> T) rethrows -> T {
        #if DEBUG
            let interval = Self.signposter.beginInterval(name, id: Self.signposter.makeSignpostID())
            defer { Self.signposter.endInterval(name, interval) }
        #endif
        return try Self.$current.withValue(self, operation: body)
    }

    package func measure<T: Sendable>(_ name: StaticString, _ body: @Sendable () async throws -> T)
        async rethrows -> T
    {
        #if DEBUG
            let interval = Self.signposter.beginInterval(name, id: Self.signposter.makeSignpostID())
            defer { Self.signposter.endInterval(name, interval) }
        #endif
        return try await Self.$current.withValue(self) { try await body() }
    }
}
