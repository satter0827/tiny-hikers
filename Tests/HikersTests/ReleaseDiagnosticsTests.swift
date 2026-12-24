import Foundation
@testable import HikersCore
@testable import HikersMedia
@testable import HikersUI
import Synchronization
import Testing

#if !DEBUG
    @MainActor @Test(arguments: [false, true], [false, true]) func releaseDiagnosticsLeaveNoHistoryOnDisk(
        previousLog: Bool, temporary: Bool
    ) async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let app = root.appending(path: "com.satter0827.TinyHikers")
        let folder = app.appending(path: temporary ? "UITestDiagnostics" : "Diagnostics")
        let file = folder.appending(path: "events.jsonl")
        let manager = FileManager.default
        try manager.createDirectory(at: app, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        let fixture = Data("previous debug session".utf8)
        if previousLog {
            try manager.createDirectory(at: folder, withIntermediateDirectories: false)
            try fixture.write(to: file)
        }
        var directoryRequests = 0
        for _ in 0..<2 {
            let diagnostics: Diagnostics? = Diagnostics.forApp(temporary: temporary) {
                directoryRequests += 1
                return root
            }
            let store = WorldStore(directory: app.appending(path: "Playgrounds"))
            let media = MediaSession(store: store, diagnostics: diagnostics)
            #expect(diagnostics == nil)
            #expect(media.studio.operation() == nil)
            media.load { throw NSError(domain: "private", code: 42) }
            await media.task?.value
            #expect(media.message == playText("error.open"))
            media.message = nil
            media.load { throw CancellationError() }
            await media.task?.value
            #expect(media.message == nil)
            #expect(ReportIssue.other.report(version: "1.2.3") != nil)
            #expect(directoryRequests == 0)
            if previousLog {
                #expect(try Data(contentsOf: file) == fixture)
            } else {
                #expect(!manager.fileExists(atPath: folder.path))
            }
        }
    }
#endif

@Test func untracedWorkRunsOnceAndPropagatesErrors() async throws {
    var writes = 0
    #expect(throws: MediaError.self) {
        try Trace.measure("Checkpoint", trace: nil) {
            writes += 1
            throw MediaError.photo
        }
    }
    #expect(writes == 1)
    let calls = Mutex(0)
    let result = await Trace.measureAsync("Photo analysis", trace: nil) { () async -> Int in
        #expect(Trace.current == nil)
        return calls.withLock {
            $0 += 1; return $0
        }
    }
    #expect(result == 1)
    await #expect(throws: CancellationError.self) {
        try await Trace.measureAsync("Encode", trace: nil) { () async throws -> Void in
            calls.withLock { $0 += 1 }
            throw CancellationError()
        }
    }
    #expect(calls.withLock { $0 } == 2)
}
