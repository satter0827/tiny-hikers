import XCTest

@MainActor final class LaunchTests: XCTestCase {
    private func tap(_ key: String, in app: XCUIApplication) {
        // A system sheet can expose a button and its label with the same identifier.
        let button = app.buttons.matching(identifier: key).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), key)
        button.tap()
    }

    private func selectMenuItem(
        _ key: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line
    ) {
        let item = app.buttons[key]
        XCTAssertTrue(item.waitForExistence(timeout: 8), key, file: file, line: line)
        XCTAssertTrue(item.isEnabled, key, file: file, line: line)
        // XCTest can return an invalid hit point for visible buttons in the menu's scroll view.
        item.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(item.waitForNonExistence(timeout: 5), key, file: file, line: line)
    }

    private func openPhotoFromFrame(
        in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line
    ) {
        // The touch surface over the frame also handles the hikers. Tap inside the photo area.
        app.buttons["photos"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["capture"].waitForExistence(timeout: 8), file: file, line: line)
    }

    private func assertStage(
        _ expected: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line
    ) {
        // A tap may finish before the accessibility snapshot reflects the new count.
        let stage = app.otherElements.matching(identifier: "stage")
        let updated = stage.matching(NSPredicate(format: "value == %@", expected)).firstMatch
        XCTAssertTrue(updated.waitForExistence(timeout: 5), expected, file: file, line: line)
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private func checkReportAndCancelSharing(in app: XCUIApplication) {
        let preview = app.staticTexts["reportPreview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        let report = preview.label
        tap("shareDiagnostics", in: app)
        let sheet = app.otherElements["ActivityListView"]
        // On first use, the system sheet can appear well before it loads the two lines as one caption.
        let sharePreviewTimeout: TimeInterval = 30
        let caption = report.replacingOccurrences(of: "\n", with: " ")
        let content = sheet.descendants(matching: .any).matching(NSPredicate(format: "label == %@", caption))
        XCTAssertTrue(content.firstMatch.waitForExistence(timeout: sharePreviewTimeout), caption)
        // With large text, the share sheet expands and provides its own close button.
        let close = sheet.buttons["header.closeButton"]
        if close.exists {
            close.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        }
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 8))
        XCTAssertEqual(preview.label, report)
    }

    func testDiagnostics() {
        let app = launch()
        tap("menu", in: app)
        selectMenuItem("diagnostics", in: app)
        let share = app.buttons["shareDiagnostics"]
        XCTAssertTrue(share.waitForExistence(timeout: 8))
        XCTAssertEqual(share.label, "共有")
        XCTAssertFalse(share.isEnabled)
        let preview = app.staticTexts["reportPreview"]
        XCTAssertFalse(preview.exists)
        tap("report-openPhoto", in: app)
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertTrue(share.isEnabled)
        XCTAssertTrue(
            preview.label.wholeMatch(of: /写真を開けなかった\nアプリのバージョン \d+\.\d+\.\d+/) != nil, preview.label)
        let original = preview.label
        checkReportAndCancelSharing(in: app)
        tap("report-other", in: app)
        XCTAssertEqual(preview.label, original.replacingOccurrences(of: "写真を開けなかった", with: "その他"))
        checkReportAndCancelSharing(in: app)
        tap("closeDiagnostics", in: app)
        tap("menu", in: app)
        selectMenuItem("diagnostics", in: app)
        XCTAssertTrue(share.waitForExistence(timeout: 8))
        XCTAssertFalse(share.isEnabled)
        XCTAssertFalse(preview.exists)
        tap("deleteDiagnostics", in: app)
        tap("削除する", in: app)
        XCTAssertTrue(app.staticTexts["diagnosticsDeleted"].waitForExistence(timeout: 5))
        XCTAssertFalse(share.isEnabled)
        tap("closeDiagnostics", in: app)
        XCTAssertTrue(app.buttons["menu"].waitForExistence(timeout: 5))
    }

    private func launch(isolated: Bool = false, language: String = "ja", large: Bool = false)
        -> XCUIApplication
    {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-volatile-world", "-AppleLanguages", "(\(language))"]
        app.launchEnvironment["TEST_SKY_DATE"] = "2026-04-10T03:00:00Z"
        if large {
            app.launchArguments += [
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM",
            ]
        }
        if isolated { app.launchEnvironment["TEST_PLAYGROUND"] = UUID().uuidString }
        app.launch()
        XCTAssertTrue(app.buttons["photos"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["フォトコトコ"].exists)
        XCTAssertFalse(app.staticTexts["フォトコトコ - 写真を歩くこびと"].exists)
        for key in ["team", "tools", "capture", "Cat", "Flan", "Dogs", "back"] {
            XCTAssertFalse(app.buttons[key].exists, key)
        }
        return app
    }

    func testOpeningAndSamples() {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launch(isolated: true)
        let frame = app.buttons["photos"]
        XCTAssertEqual(frame.label, "写真を選んで遊ぶ")
        capture("first-launch")
        // Tap the white margin below the photo, away from the walking surface.
        frame.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1))
            .withOffset(CGVector(dx: 0, dy: 6)).tap()
        XCTAssertEqual(frame.label, "写真を選んで遊ぶ")
        XCTAssertFalse(app.buttons["capture"].exists)
        tap("menu", in: app)
        XCTAssertTrue(app.staticTexts["おためしの遊び場"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["Cat"].label, "ねこ山")
        XCTAssertEqual(app.buttons["Flan"].label, "プリン島")
        XCTAssertEqual(app.buttons["Dogs"].label, "わんこ公園")
        let sky = app.buttons["local-sky"]
        XCTAssertTrue(sky.waitForExistence(timeout: 5))
        XCTAssertEqual(sky.label, "現在地の空に合わせる")
        let fallback = app.staticTexts["現在地を取得できないため、地域の代表地点の空を表示しています。"]
        func setLocalSky(_ enabled: Bool) {
            sky.tap()
            if enabled {
                XCTAssertTrue(fallback.waitForExistence(timeout: 5))
            } else {
                XCTAssertTrue(fallback.waitForNonExistence(timeout: 5))
            }
            XCTAssertEqual(sky.isSelected, enabled)
        }
        if sky.isSelected { setLocalSky(false) }
        setLocalSky(true)
        setLocalSky(false)
        capture("sample-menu")
        selectMenuItem("Dogs", in: app)
        tap("back", in: app)
        let captureButton = app.buttons["capture"]
        XCTAssertTrue(captureButton.waitForNonExistence(timeout: 5))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertEqual(frame.label, "写真を選んで遊ぶ")
        capture("first-landscape")
        // The same touch surface handles the hikers and the inside of the frame.
        let center = frame.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(
            forDuration: 0.15, thenDragTo: frame.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.7)))
        XCTAssertEqual(frame.label, "写真を選んで遊ぶ")
        openPhotoFromFrame(in: app)
        XCTAssertEqual(frame.label, "写真")
        XCTAssertEqual(app.buttons["team"].label, "こびと")
        XCTAssertEqual(app.buttons["tools"].label, "遊び道具")
        XCTAssertEqual(captureButton.label, "リプレイ")
        assertStage("こびと3人、遊び道具0個", in: app)
        capture("photo-landscape")
        tap("capture", in: app)
        XCTAssertTrue(app.buttons["photo"].waitForExistence(timeout: 5))
        capture("photo-landscape-replay")
        tap("close", in: app)
    }

    private func checkLanguage(
        _ language: String, opening: String, cat: String, replay: String, save: String, large: Bool = false
    ) {
        let app = launch(language: language, large: large)
        XCTAssertEqual(app.buttons["photos"].label, opening)
        tap("menu", in: app)
        XCTAssertTrue(app.buttons["Cat"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["Cat"].label, cat)
        selectMenuItem("diagnostics", in: app)
        tap("report-other", in: app)
        checkReportAndCancelSharing(in: app)
        tap("closeDiagnostics", in: app)
        tap("menu", in: app)
        selectMenuItem("Cat", in: app)
        XCTAssertTrue(app.buttons["capture"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["capture"].label, replay)
        tap("capture", in: app)
        XCTAssertTrue(app.buttons["photo"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["photo"].label, save)
        for id in ["photo", "video", "close", "share"] { XCTAssertTrue(app.buttons[id].isHittable, id) }
        capture("replay-" + language)
        tap("close", in: app)
    }

    func testEnglish() {
        checkLanguage(
            "en", opening: "Choose a Photo", cat: "Cat Mountain", replay: "Replay", save: "Save Photo",
            large: true)
    }

    func testTraditionalChinese() {
        checkLanguage("zh-Hant", opening: "選張照片來玩", cat: "貓咪山", replay: "重播", save: "儲存照片")
    }

    func testKorean() {
        checkLanguage("ko", opening: "사진으로 놀기", cat: "고양이 산", replay: "다시 보기", save: "사진 저장")
    }

    func testReturnToPersonalPhotoFromSample() {
        let app = launch(isolated: true)
        openPhotoFromFrame(in: app)
        tap("tools", in: app)
        tap("add-tent", in: app)
        tap("tools", in: app)
        tap("menu", in: app)
        selectMenuItem("Dogs", in: app)
        tap("photos", in: app)
        XCTAssertTrue(app.buttons["back"].waitForNonExistence(timeout: 5))
        assertStage("こびと3人、遊び道具1個", in: app)
    }

    func testPhotoSurvivesSamplesAndReset() {
        let app = launch(isolated: true)
        tap("menu", in: app)
        selectMenuItem("Dogs", in: app)
        XCTAssertTrue(app.buttons["back"].waitForExistence(timeout: 5))
        tap("photos", in: app)
        XCTAssertTrue(app.buttons["back"].waitForNonExistence(timeout: 5))
        assertStage("こびと3人、遊び道具0個", in: app)
        tap("team", in: app)
        tap("add-green", in: app)
        assertStage("こびと4人、遊び道具0個", in: app)
        tap("team", in: app)
        tap("tools", in: app)
        tap("add-tent", in: app)
        assertStage("こびと4人、遊び道具1個", in: app)
        tap("tools", in: app)
        capture("personal-photo")
        tap("menu", in: app)
        selectMenuItem("Dogs", in: app)
        tap("menu", in: app)
        selectMenuItem("Cat", in: app)
        XCTAssertTrue(app.buttons["back"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["capture"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["back"].exists)
        assertStage("こびと4人、遊び道具1個", in: app)
        tap("menu", in: app)
        XCTAssertEqual(app.buttons["reset"].label, "遊び場をリセット")
        capture("play-menu")
        selectMenuItem("reset", in: app)
        XCTAssertTrue(
            app.staticTexts["すべての写真の道と道具、仲間、リプレイが消えます。元の写真と保存した作品は残ります。"].waitForExistence(timeout: 5))
        capture("reset-confirmation")
        tap("confirm-reset", in: app)
        XCTAssertTrue(app.buttons["capture"].waitForNonExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["photos"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["capture"].exists)
    }

    func testPagingWhilePausedAndPrivateReport() {
        let app = launch(isolated: true)
        openPhotoFromFrame(in: app)
        let pauseFrame = app.buttons["toggle-pause"].frame
        tap("toggle-pause", in: app)
        XCTAssertEqual(app.buttons["resume"].frame, pauseFrame)
        let stage = app.otherElements["stage"]
        let fit = app.buttons["fit-fill"]
        XCTAssertEqual(fit.label, "画面いっぱいに表示")
        stage.pinch(withScale: 1.8, velocity: 1.2)
        XCTAssertEqual(fit.label, "写真全体を表示")
        capture("zoom-paused")
        tap("team", in: app)
        XCTAssertEqual(fit.label, "写真全体を表示")
        capture("zoom-team")
        tap("fit-fill", in: app)
        XCTAssertEqual(fit.label, "画面いっぱいに表示")
        tap("add-red", in: app)
        tap("tools", in: app)
        tap("add-tent", in: app)
        tap("tools", in: app)
        tap("toggle-dock", in: app)
        XCTAssertFalse(app.buttons["tools"].exists)
        let point = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.23))
        point.press(
            forDuration: 0.02, thenDragTo: point.withOffset(CGVector(dx: -155, dy: 0)), withVelocity: .fast,
            thenHoldForDuration: 0)
        assertStage("こびと4人、遊び道具0個", in: app)
        point.press(
            forDuration: 0.02, thenDragTo: point.withOffset(CGVector(dx: 155, dy: 0)), withVelocity: .fast,
            thenHoldForDuration: 0)
        assertStage("こびと4人、遊び道具1個", in: app)
        tap("resume", in: app)
        tap("menu", in: app)
        selectMenuItem("diagnostics", in: app)
        tap("report-movement", in: app)
        XCTAssertTrue(app.staticTexts["reportPreview"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["shareDiagnostics"].isEnabled)
        XCTAssertFalse(
            app.staticTexts.allElementsBoundByIndex.contains {
                $0.label.contains("{") || $0.label.contains("/") || $0.label.contains(".json")
            })
        capture("report")
        tap("closeDiagnostics", in: app)
    }

    func testLivePlay() {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launch()
        tap("menu", in: app)
        selectMenuItem("Cat", in: app)
        XCTAssertTrue(app.buttons["capture"].waitForExistence(timeout: 5))
        for key in ["photos", "team", "tools", "capture", "sound", "menu"] {
            XCTAssertGreaterThanOrEqual(app.buttons[key].frame.height, 44, key)
            XCTAssertGreaterThanOrEqual(app.buttons[key].frame.width, 44, key)
        }
        capture("camp")
        let tent = app.coordinate(withNormalizedOffset: CGVector(dx: 0.318, dy: 0.442))
        tent.press(
            forDuration: 0.15, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.94)))
        tap("undo", in: app)
        tap("team", in: app)
        tap("add-green", in: app)
        tap("tools", in: app)
        for gear in ["seesaw", "rope", "balloon", "ball"] {
            let item = app.buttons["add-\(gear)"]
            XCTAssertTrue(item.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(item.frame.width, 44)
            XCTAssertGreaterThanOrEqual(item.frame.height, 44)
            tap("add-\(gear)", in: app)
        }
        capture("course")
        tap("tools", in: app)
        tap("capture", in: app)
        tap("play", in: app)
        tap("share", in: app)
        XCTAssertTrue(app.buttons["share-photo"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["share-video"].exists)
        XCTAssertEqual(app.sheets.buttons.matching(identifier: "share-photo").firstMatch.label, "この場面を写真で共有")
        XCTAssertEqual(
            app.sheets.buttons.matching(identifier: "share-video").firstMatch.label, "リプレイ全体を動画で共有")
        capture("share-choices")
        if app.buttons["cancel-share"].exists {
            tap("cancel-share", in: app)
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        }
        XCTAssertTrue(app.buttons["share-video"].waitForNonExistence(timeout: 5))
        tap("close", in: app)
        tap("menu", in: app)
        selectMenuItem("edit", in: app)
        XCTAssertTrue(app.buttons["switch-tool"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["commit"].label, "完成")
        capture("draw-path")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.6))
        start.press(
            forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)))
        tap("commit", in: app)
        tap("menu", in: app)
        selectMenuItem("Flan", in: app)
        capture("pudding")
        tap("toggle-pause", in: app)
        tap("tools", in: app)
        let ball = app.buttons["add-ball"]
        XCTAssertTrue(ball.waitForExistence(timeout: 5))
        let launch = app.coordinate(withNormalizedOffset: CGVector(dx: 0.51, dy: 0.55))
        ball.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.15, thenDragTo: launch)
        assertStage("こびと3人、遊び道具2個", in: app)
        capture("seesaw-drop")
        tap("tools", in: app)
        tap("resume", in: app)
        tap("menu", in: app)
        selectMenuItem("Dogs", in: app)
        tap("tools", in: app)
        capture("playground")
        let bridge = app.buttons["add-bridge"]
        bridge.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.15, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.51, dy: 0.76)))
        assertStage("こびと4人、遊び道具4個", in: app)
        tap("tools", in: app)
        tap("capture", in: app)
        XCTAssertTrue(app.buttons["photo"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["video"].exists)
        tap("close", in: app)
        XCUIDevice.shared.orientation = .landscapeLeft
        tap("fit-fill", in: app)
        tap("fit-fill", in: app)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        capture("landscape-overview")
        tap("tools", in: app)
        for n in ["rice", "tent", "ball", "spring", "bridge", "seesaw", "rope", "balloon"] {
            let button = app.buttons["add-\(n)"]
            XCTAssertTrue(button.isHittable)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
        }
        tap("add-spring", in: app)
        tap("tools", in: app)
        tap("capture", in: app)
        capture("landscape-capture")
        for key in ["play", "close", "photo", "video", "share"] {
            XCTAssertTrue(app.buttons[key].isHittable, key)
        }
        tap("close", in: app)
    }
}
