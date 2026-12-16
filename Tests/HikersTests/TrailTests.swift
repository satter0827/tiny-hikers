import Foundation
import HikersCore
import HikersMedia
import HikersRendering
@testable import HikersUI
import Testing

private let start = CGPoint(x: 0.12, y: 0.72)
private let top = CGPoint(x: 0.85, y: 0.21)

private func twoSubjects() throws -> Subjects {
    var labels = [UInt8](repeating: 0, count: 10000)
    for y in 0..<100 {
        for x in 0..<100 {
            if x < 35 && y > 34 { labels[y * 100 + x] = 7 }
            if x >= 40 && y > 80 - x / 2 { labels[y * 100 + x] = 2 }
        }
    }
    return try #require(Subjects(width: 100, height: 100, labels: labels))
}

@Test func rejectInvalidInputs() throws {
    #expect(Subjects(width: 0, height: 3, labels: []) == nil)
    #expect(Subjects(width: 2, height: 2, labels: [1, 2, 3]) == nil)
    #expect(Trail([start, top], aspect: 0) == nil)
    #expect(Trail([start, start, start], aspect: 1) == nil)
    #expect(Trail([start, CGPoint(x: 0.13, y: 0.75)], aspect: 1) == nil)
    #expect(Trail([start, CGPoint(x: 1.1, y: 0.34)], aspect: 1) == nil)
    #expect(Trail([start, .zero], aspect: 1) == nil)
    let map = try twoSubjects()
    #expect(map.subject(at: CGPoint(x: -1, y: 0)) == nil)
    #expect(map.subject(at: .zero) == nil)
    #expect(map.subject(at: CGPoint(x: 1, y: 1)) == 2)
    #expect(map.route(for: 33, aspect: 1) == nil)
}

@Test func terrainAndDirection() throws {
    let ridge = [start, CGPoint(x: 0.48, y: 0.39), CGPoint(x: 0.61, y: 0.53), top]
    let peaks = try #require(Trail(ridge, aspect: 1))
    #expect(peaks.performance == .peaks)
    #expect(peaks.firstPeak != nil)
    let steep = try #require(Trail([start, top], aspect: 1))
    #expect(steep.performance == .rescue)
    let flat = try #require(Trail([top, CGPoint(x: 0.12, y: top.y)], aspect: 1))
    #expect(flat.performance == .picnic)
    #expect(cos(flat.direction(at: 12)) < 0)
    for aspect in [0.33, 0.75, 1, 1.5, 2.9] {
        let path = try #require(Trail(ridge, aspect: aspect))
        let expedition = Expedition(trail: path)
        #expect(path.position(at: -100) == path.position(at: 0))
        #expect(path.position(at: path.length + 40) == path.position(at: path.length))
        for frame in 0..<Playback.count {
            for pose in expedition.poses(frame: frame) {
                #expect(pose.y >= 120 * pose.scale && pose.y < 900)
                #expect(pose.x >= 55 * pose.scale && pose.x <= aspect * 900 - 55 * pose.scale)
            }
        }
    }
}

@Test func selectionAndTransaction() throws {
    let photo = Photo(image: ExpeditionRenderer(.ice).background, subjects: try twoSubjects())
    let project = Project(photo: photo)
    #expect(project.subject == 2)
    #expect(project.tools == [.subject, .summit, .trace])
    var studio = Studio(now: 0)
    studio.accept(project, now: 10)
    studio.playback.update(now: 11)
    studio.edit()
    #expect(studio.editing && !studio.playback.playing)
    #expect(studio.tool == .subject)
    #expect(studio.input([.zero]) == false)
    #expect(studio.input([start]) == true)
    #expect(studio.project.subject == 7)
    #expect(studio.current.subject == 2)
    studio.tool = .summit
    #expect(studio.input([CGPoint(x: 0.13, y: 0.25)]) == true)
    let x = try #require(studio.project.trail?.points.last?.x)
    #expect(abs(x - 0.13) < 0.01)
    #expect(studio.project.subject == 7)
    studio.cancel(now: 14)
    #expect(studio.project.subject == 2)
    #expect(studio.playback.frame == 30 && studio.playback.playing)
    studio.edit()
    studio.tool = .trace
    #expect(studio.input([]) == false)
    #expect(studio.input([top, top]) == false)
    #expect(studio.input([start, top]) == true)
    studio.commit(now: 19)
    #expect(studio.current.renderer?.plan.performance == .rescue)
    #expect(!studio.editing && studio.playback.frame == 0 && !studio.playback.loops)
    studio.selectPerformance(.picnic, now: 20)
    #expect(studio.current.renderer?.plan.performance == .picnic)
}

@Test func manualRecoveryAndSampleEditing() {
    var studio = Studio(now: 0)
    let empty = Project(photo: Photo(image: studio.current.photo.image, subjects: nil))
    studio.accept(empty, now: 1)
    #expect(studio.editing && studio.project.tools == [.trace])
    #expect(studio.project.renderer == nil)
    studio.commit(now: 2)
    #expect(studio.editing)
    studio.cancel(now: 3)
    #expect(studio.current.sample == .cat)
    studio.edit()
    #expect(studio.tool == .summit)
    #expect(studio.input([top]) == true)
    studio.commit(now: 4)
    studio.accept(empty, now: 5)
    #expect(studio.input([start, top]) == true)
    studio.commit(now: 6)
    #expect(studio.current.sample == nil)
    #expect(studio.current.trail?.points == [start, top])
    for tool in EditTool.allCases { #expect(!tool.instruction.isEmpty) }
}

@Test func invalidStrokeCannotCommitPreviousRoute() {
    var studio = Studio(now: 0)
    studio.edit()
    studio.tool = .trace
    let accepted = studio.input([top, top])
    #expect(!accepted)
    studio.commit(now: 2)
    #expect(studio.editing)
    #expect(studio.revision == 0)
    let retried = studio.input([start, top])
    #expect(retried)
    studio.commit(now: 3)
    #expect(studio.current.trail?.points == [start, top])
}

@Test func cancelPreservesTheLastPlayingFrame() {
    var studio = Studio(now: 0)
    studio.playback.update(now: 7.99)
    studio.edit()
    studio.cancel(now: 15)
    #expect(studio.playback.frame == Playback.count - 1)
}

@Test func interruptedPhotoDoesNotPlayBehindTheEditor() {
    var studio = Studio(now: 0)
    studio.setActive(false, now: 1)
    studio.accept(Project(sample: .pudding), now: 3)
    studio.playback.update(now: 15)
    #expect(!studio.playback.playing && studio.playback.frame == 0)
    studio.edit()
    studio.setActive(true, now: 20)
    #expect(!studio.playback.playing)
    studio.cancel(now: 21)
    studio.playback.update(now: 22)
    #expect(studio.playback.frame == 30)
    studio.playback.seek(82)
    studio.edit()
    studio.setActive(false, now: 25)
    studio.cancel(now: 26)
    studio.setActive(true, now: 30)
    #expect(!studio.playback.playing && studio.playback.frame == 82)
    studio.edit()
    for tool in EditTool.allCases {
        studio.tool = tool
        studio.input([])
        #expect(!studio.canCommit)
        #expect(studio.instruction != tool.instruction)
    }
}

#if os(macOS)
    @Test func confirmedReplacementPreservesOriginalAndSurvivesFailure() throws {
        let item = try Delivery(.photo)
        defer { item.discard() }
        let dir = item.url.deletingLastPathComponent()
        let source = dir.appendingPathComponent("source.jpg")
        let alias = dir.appendingPathComponent("alias.jpg")
        let output = dir.appendingPathComponent("edited.jpg")
        try Data([1]).write(to: source)
        try FileManager.default.linkItem(at: source, to: alias)
        try Data([2]).write(to: item.url)
        try item.writeConfirmed(to: output, protecting: source)
        try Data([3]).write(to: item.url)
        try item.writeConfirmed(to: output, protecting: source)
        for url in [source, alias] {
            #expect(throws: Delivery.OriginalFile.self) {
                try item.writeConfirmed(to: url, protecting: source)
            }
        }
        try FileManager.default.removeItem(at: item.url)
        #expect(throws: (any Error).self) { try item.writeConfirmed(to: output, protecting: source) }
        #expect(try Data(contentsOf: source) == Data([1]))
        #expect(try Data(contentsOf: alias) == Data([1]))
        #expect(try Data(contentsOf: output) == Data([3]))
    }
#endif

@MainActor @Test func displayCoordinatesAndTemporaryFiles() throws {
    let size = CGSize(width: 200, height: 400)
    #expect(Stage.normalize(CGPoint(x: 50, y: 200), in: size) == CGPoint(x: 0.25, y: 0.5))
    #expect(Stage.normalize(CGPoint(x: 201, y: 20), in: size) == nil)
    for kind in [Output.video, .photo] {
        let item = try Delivery(kind)
        try Data([1]).write(to: item.url)
        #expect(item.url.pathExtension == kind.suffix)
        item.discard()
        #expect(!FileManager.default.fileExists(atPath: item.url.path))
    }
}

@Test func lateShareCompletionCannotDiscardAnotherExport() throws {
    let first = try Delivery(.photo)
    let second = try Delivery(.video)
    defer {
        first.discard()
        second.discard()
    }
    try Data([1]).write(to: first.url)
    try Data([2]).write(to: second.url)
    var active: Delivery? = second
    let finished = first.finishSharing(current: &active)
    #expect(!finished)
    #expect(!FileManager.default.fileExists(atPath: first.url.path))
    #expect(active?.id == second.id)
    #expect(try Data(contentsOf: second.url) == Data([2]))
    let done = second.finishSharing(current: &active)
    #expect(done)
    #expect(active == nil)
    #expect(!FileManager.default.fileExists(atPath: second.url.path))
}

@Test func abandonedShareCleansUpAfterTheLastOwnerReleasesIt() throws {
    func prepare() throws -> URL {
        let item = try Delivery(.photo)
        try Data([3]).write(to: item.url)
        return item.url
    }
    let url = try prepare()
    #expect(!FileManager.default.fileExists(atPath: url.path))
}
