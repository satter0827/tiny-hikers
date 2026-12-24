import Foundation
@testable import HikersCore
import HikersMedia
import HikersRendering
@testable import HikersUI
import Testing

private let languages = ["ja", "en", "zh-Hant", "ko"]

func localized(_ language: String) throws -> PlayText {
    let root = try #require(playText.bundle.resourceURL)
    let url = root.appending(path: "\(language).lproj")
    let bundle = try #require(Bundle(url: url))
    return PlayText(bundle: bundle, locale: Locale(identifier: language))
}

private func translations(_ text: PlayText) throws -> [String: String] {
    let url = try #require(text.bundle.url(forResource: "Localizable", withExtension: "strings"))
    let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
    return try #require(plist as? [String: String])
}

@Test(arguments: languages) func completeTranslations(_ language: String) throws {
    let text = try localized(language)
    let baseline = try translations(localized("en"))
    let strings = try translations(text)
    #expect(Set(strings.keys) == Set(baseline.keys))
    for key in [
        "fill", "overview", "photo.short", "photo.previous", "photo.next", "controls.show", "controls.hide",
        "report.title", "report.details", "report.question", "report.privacy", "report.version",
        "report.delete",
        "report.confirm",
        "report.deleted", "report.error", "help.contact", "help.privacy", "error.restore", "report.clear",
        "action.jump",
    ] {
        #expect(strings[key] != nil)
    }
    #expect(text("app.name") == (language == "ja" ? "フォトコトコ" : "Photokotoko"))
    for (key, value) in strings {
        #expect(!value.isEmpty && value != key)
        let slots = /%(?:\d+\$)?(?:@|ld)/
        func arguments(_ format: String) -> [String] {
            format.matches(of: slots).map { String($0.output) }.sorted()
        }
        #expect(arguments(value) == arguments(baseline[key] ?? ""))
    }
    for kind in Kind.allCases {
        #expect(strings["kind.\(kind.rawValue)"] != nil)
        #expect(!text.addLabel(kind).contains("add."))
    }
    for sample in Backdrop.allCases { #expect(strings["sample.\(sample.rawValue)"] != nil) }
    for tool in Draft.Instruction.allCases { #expect(strings["path.\(tool.rawValue)"] != nil) }
    for issue: Studio.Feedback in [
        .saveError, .peopleLimit, .itemLimit, .noGap,
    ] {
        #expect(
            strings.values.contains(text.feedback(issue))
                || text.feedback(issue).contains("\(Simulation.peopleLimit)")
                || text.feedback(issue).contains("\(Simulation.itemLimit)"))
    }
    #expect(text.time(frame: Recording.fps, total: Recording.capacity).contains("8"))
    for n in [0, 1, 2] {
        #expect(text("count.paths", n).contains(String(n)))
        #expect(text.counts(people: n, toys: n).filter { $0.isNumber }.count == 2)
    }
}

@Test(arguments: languages) func reportSharesOnlySelectedIssueAndPublicVersion(_ language: String) throws {
    let text = try localized(language)
    let strings = try translations(text)
    let versions = [
        "ja": "アプリのバージョン 1.2.3", "en": "App version 1.2.3",
        "zh-Hant": "App 版本 1.2.3", "ko": "앱 버전 1.2.3",
    ]
    let version = try #require(versions[language])
    for issue in ReportIssue.allCases {
        let label = try #require(strings["report.\(issue.rawValue)"])
        #expect(issue.report(version: "1.2.3", text: text) == "\(label)\n\(version)")
        #expect(issue.report(version: nil, text: text) == nil)
        #expect(issue.report(version: "", text: text) == nil)
    }
}

@Test(arguments: languages) func guideUsesTheControlsShownInTheApp(_ language: String) throws {
    let text = try localized(language)
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    let filename = language == "ja" ? "usage.md" : "usage.\(language).md"
    let guide = try String(contentsOf: root.appending(path: "docs/guides/\(filename)"), encoding: .utf8)
    for key in [
        "sky.local", "photo.open", "photo.choose", "photo.short", "back", "undo", "team", "toys", "replay",
        "gather",
        "path.edit", "path.done", "save.photo", "save.video", "share.photo", "share.video", "stage.photo",
        "reset", "reset.clear", "recovery.clear", "recovery.start", "report.title", "share", "report.other",
    ] {
        let found = guide.contains(text(key))
        #expect(found, "\(filename) — \(key)")
    }
}

@Test func countsFollowTheChosenLanguage() throws {
    let english = try localized("en")
    #expect(english.counts(people: 0, toys: 1) == "0 hikers, 1 toy")
    #expect(english.counts(people: 1, toys: 2) == "1 hiker, 2 toys")
    #expect(try localized("ja").counts(people: 3, toys: 0) == "こびと3人、遊び道具0個")
    #expect(try localized("zh-Hant").counts(people: 3, toys: 0) == "3 位登山客、0 個玩具")
    #expect(try localized("ko").counts(people: 3, toys: 0) == "꼬마 3명, 장난감 0개")
}

@Test func englishPluralRulesAreIndependentOfTheRegion() throws {
    let bundle = try localized("en").bundle
    let japanese = PlayText(bundle: bundle, locale: Locale(identifier: "ja_JP"))
    let french = PlayText(bundle: bundle, locale: Locale(identifier: "fr_FR"))
    #expect(japanese.counts(people: 1, toys: 1) == "1 hiker, 1 toy")
    #expect(french.counts(people: 0, toys: 2) == "0 hikers, 2 toys")
    #expect(french("count.paths", 0) == "0 paths")
    #expect(french.time(frame: Recording.fps / 2, total: Recording.fps) == "0,5 / 1,0 s")
}

@MainActor @Test(arguments: languages) func distinguishPeopleAndToys(_ language: String) throws {
    let text = try localized(language)
    let studio = Studio()
    studio.choose(.cat)
    for actor in studio.game.actors { studio.putAway(actor.id) }
    for _ in 0..<Simulation.peopleLimit { studio.place(.red) }
    let people = studio.game.actors
    let names = Set(people.map { text.name($0, in: people) })
    #expect(names.count == Simulation.peopleLimit)
    #expect(names.allSatisfy { !$0.contains("hat.") && $0.contains(text("kind.red")) })
    studio.place(.tent)
    let first = try #require(studio.game.actors.last)
    #expect(text.name(first, in: studio.game.actors) == text("kind.tent"))
    studio.place(.tent)
    let last = try #require(studio.game.actors.last)
    #expect(text.name(first, in: studio.game.actors).hasSuffix("1"))
    #expect(text.name(last, in: studio.game.actors).hasSuffix("2"))
}

@MainActor @Test func selectingCurrentPhotoPreservesHome() throws {
    let studio = Studio()
    let image = Artwork.background(.cat)
    studio.importPhoto(image, original: nil, paths: Backdrop.cat.paths, key: "cat")
    studio.place(.tent)
    studio.advance(now: 0)
    studio.advance(now: 0.1)
    studio.paused = true
    studio.camera.fill = true
    let home = studio.world
    studio.choose(.dogs)
    studio.importPhoto(image, original: nil, paths: [], key: "cat")
    #expect(studio.camera.fill && studio.paused)
    #expect(studio.game.actors == home.state.game.actors)
    #expect(studio.world.state.id == home.state.id)
    studio.capture()
    #expect(studio.clip.count > 1)
}

@MainActor @Test func importingAPhotoNeedsConsentBeforeReplacingAnUnreadableSave() throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let store = WorldStore(directory: directory)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let manifest = directory.appending(path: "world.json")
    let invalid = Data([0, 1, 2])
    try invalid.write(to: manifest)
    let studio = Studio(store: store)
    let photo = Artwork.background(.cat)
    studio.choose(.dogs)
    studio.importPhoto(photo, original: nil, paths: Backdrop.cat.paths)
    try #require(studio.awaitingRecovery)
    #expect(try Data(contentsOf: manifest) == invalid)
    studio.resolveRecovery(accept: false)
    #expect(studio.sampling)
    studio.goBack()
    #expect(studio.onFrame && studio.canReset)
    studio.importPhoto(photo, original: nil, paths: [])
    #expect(studio.awaitingRecovery)
    #expect(try Data(contentsOf: manifest) == invalid)
    studio.resolveRecovery(accept: true)
    #expect(studio.hasPhoto)
    #expect(try store.read().state.id == studio.world.state.id)
}

@MainActor @Test func failedReplacementKeepsThePreviousPhoto() throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let studio = Studio(store: WorldStore(directory: directory))
    studio.importPhoto(Artwork.background(.cat), original: nil, paths: Backdrop.cat.paths)
    let home = studio.world
    let manifest = directory.appending(path: "world.json")
    try FileManager.default.removeItem(at: manifest)
    try FileManager.default.createDirectory(at: manifest, withIntermediateDirectories: false)
    studio.importPhoto(Artwork.background(.flan), original: nil, paths: Backdrop.flan.paths)
    #expect(studio.feedback == .saveError)
    #expect(studio.draft == nil && studio.world.state.id == home.state.id)
    #expect(studio.game.actors == home.state.game.actors)
}

@Test func bridgeAdviceUsesTheSameLimitsAsConstruction() {
    for (point, reason): (CGPoint, Terrain.BridgeIssue?) in [
        (CGPoint(x: 47, y: 0), .tooShort), (CGPoint(x: 48, y: 0), nil),
        (CGPoint(x: 100, y: 85), .tooSteep), (CGPoint(x: 100, y: 84), nil),
    ] {
        #expect(Terrain.bridgeIssue(.zero, point) == reason)
        #expect((Terrain.bridge(.zero, point) == nil) == (reason != nil))
    }
}

@Test(arguments: languages) func missingTextNeverReadsOutInternalKeys(_ language: String) throws {
    let text = try localized(language)
    #expect(text("internal.missing") == text("app.name"))
}

@Test func onlyConfiguredPublicLinksAreVisible() throws {
    _ = try #require(Publication.current)
    let links = Publication(
        privacyURL: "https://support.test/privacy", supportURL: "file:///private", contactEmail: "")
    #expect(links.link(\.privacyURL)?.host == "support.test")
    #expect(links.link(\.supportURL) == nil)
    #expect(links.link(\.contactEmail) == nil)
}
