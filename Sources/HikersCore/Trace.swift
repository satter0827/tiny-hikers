import Foundation
#if DEBUG
    import OSLog
#endif

package struct Trace: Sendable {
    #if DEBUG
        @TaskLocal package static var current: Trace?
        private let diagnostics: Diagnostics
        let id = UUID()
        private let start = ContinuousClock.now
        private static let signposter = OSSignposter(
            subsystem: Diagnostics.subsystem, category: "Performance")

        package init(_ diagnostics: Diagnostics) { self.diagnostics = diagnostics }
    #else
        package static var current: Trace? { nil }
    #endif

    package static func start(_ diagnostics: Diagnostics?) -> Trace? {
        #if DEBUG
            diagnostics.map(Trace.init)
        #else
            nil
        #endif
    }

    package func record(_ event: Event, _ details: Evidence) {
        record(event, .info, details)
    }

    package func record(
        _ event: Event, _ level: Severity = .info, reason: Reason? = nil,
        error: Error? = nil, _ details: Evidence = Evidence()
    ) {
        #if DEBUG
            let duration = start.duration(to: .now).components
            let ms = Int(duration.seconds * 1000 + duration.attoseconds / 1_000_000_000_000_000)
            diagnostics.append(id, ms, event, level, reason, error, details)
        #endif
    }

    package static func withCurrent<T>(_ trace: Trace?, _ body: () throws -> T) rethrows -> T {
        #if DEBUG
            return try $current.withValue(trace, operation: body)
        #else
            return try body()
        #endif
    }

    package static func measure<T>(_ name: StaticString, trace: Trace?, _ body: () throws -> T) rethrows -> T
    {
        #if DEBUG
            if let trace {
                let interval = signposter.beginInterval(name, id: signposter.makeSignpostID())
                defer { signposter.endInterval(name, interval) }
                return try $current.withValue(trace, operation: body)
            }
        #endif
        return try body()
    }

    package static func measureAsync<T: Sendable>(
        _ name: StaticString, trace: Trace?, _ body: @Sendable () async throws -> T
    ) async rethrows -> T {
        #if DEBUG
            if let trace {
                let interval = signposter.beginInterval(name, id: signposter.makeSignpostID())
                defer { signposter.endInterval(name, interval) }
                return try await $current.withValue(trace) { try await body() }
            }
        #endif
        return try await body()
    }
}
