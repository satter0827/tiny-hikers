import Foundation
@testable import HikersCore
import Testing

@Test func sessionReportKeepsOnlyRecentContextWithoutCreatingFiles() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let history = SessionDiagnostics(directory: folder)
    let operation = UUID()
    for ms in 0..<70 { history.append(operation, ms, .added, .info, nil) }
    history.append(operation, 70, .landed, .info, nil)
    history.append(UUID(), 71, .checkpoint, .error, .directory)
    let data = try await history.sharedReport()
    let report = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
    #expect(report.count == 64)
    #expect(report.first?["elapsedMs"] as? Int == 7)
    #expect(report.first?["operation"] as? Int == 1)
    #expect(report.last?["operation"] as? Int == 2)
    #expect(report.last?["reason"] as? String == "directory")
    #expect(!String(decoding: data, as: UTF8.self).contains(operation.uuidString))
    try await history.clear()
    #expect(try await history.sharedReport() == Data("[]".utf8))
    #expect(!FileManager.default.fileExists(atPath: folder.path))
}

@Test func sessionCleanupOnlyRemovesThePreviousLog() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let folder = root.appending(path: "Diagnostics", directoryHint: .isDirectory)
    let file = folder.appending(path: "events.jsonl")
    let manager = FileManager.default
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? manager.removeItem(at: root) }
    try Data("old log".utf8).write(to: file)
    let history = SessionDiagnostics(directory: folder)
    #expect(!manager.fileExists(atPath: file.path))
    try manager.createDirectory(at: file, withIntermediateDirectories: false)
    let other = file.appending(path: "keep")
    try Data().write(to: other)
    history.append(UUID(), 0, .launch, .notice, nil)
    await #expect(throws: POSIXError.self) { try await history.clear() }
    #expect(try await history.sharedReport() == Data("[]".utf8))
    #expect(manager.fileExists(atPath: other.path))
    let link = root.appending(path: "link", directoryHint: .isDirectory)
    try manager.removeItem(at: file)
    try Data("keep".utf8).write(to: file)
    try manager.createSymbolicLink(at: link, withDestinationURL: folder)
    let linked = SessionDiagnostics(directory: link)
    await #expect(throws: POSIXError.self) { try await linked.clear() }
    #expect(manager.fileExists(atPath: file.path))
}

#if !DEBUG
    @Test func releaseDiagnosticsLeaveNoHistoryOnDisk() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "events.jsonl")
        let other = root.appending(path: "world.json")
        let data = Data("fixture".utf8)
        try data.write(to: file)
        try data.write(to: other)
        let history = Diagnostics(directory: root)
        let trace = Trace(history)
        trace.record(.photoFailed, .error, reason: .decode, error: NSError(domain: "secret", code: 1234))
        trace.record(.invalidState, .fault, reason: .invalidFloor, Evidence(actor: 321, seed: 1789))
        trace.record(.background)
        let report = try await history.sharedReport()
        let events = try #require(JSONSerialization.jsonObject(with: report) as? [[String: Any]])
        #expect(
            events.compactMap { $0["event"] as? String } == ["photoFailed", "invalidState", "background"])
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(try Data(contentsOf: other) == data)
        let next = Diagnostics(directory: root)
        #expect(try await next.sharedReport() == Data("[]".utf8))
        try await history.clear()
        #expect(try await history.sharedReport() == Data("[]".utf8))
    }
#endif
