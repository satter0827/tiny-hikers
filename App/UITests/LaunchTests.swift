import XCTest

@MainActor final class LaunchTests: XCTestCase {
    private func tap(_ key: String, in app: XCUIApplication) {
        let button = app.buttons[key]
        XCTAssertTrue(button.waitForExistence(timeout: 8), key)
        button.tap()
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    func testDiagnostics() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments.append("-volatile-world")
        app.launch()
        tap("menu", in: app)
        tap("diagnostics", in: app)
        XCTAssertTrue(app.buttons["shareDiagnostics"].waitForExistence(timeout: 8))
        tap("deleteDiagnostics", in: app)
        tap("削除する", in: app)
        XCTAssertTrue(app.staticTexts["diagnosticsDeleted"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["shareDiagnostics"].exists)
        tap("closeDiagnostics", in: app)
        XCTAssertTrue(app.buttons["menu"].waitForExistence(timeout: 5))
    }

    private func launch(isolated: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments.append("-volatile-world")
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
        XCTAssertEqual(frame.label, "写真を選ぶ")
        capture("first-launch")
        tap("menu", in: app)
        tap("Dogs", in: app)
        tap("back", in: app)
        let captureButton = app.buttons["capture"]
        XCTAssertTrue(captureButton.waitForNonExistence(timeout: 5))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertEqual(frame.label, "写真を選ぶ")
        capture("first-landscape")
        // The same touch surface handles the hikers and the inside of the frame.
        let center = frame.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(
            forDuration: 0.15, thenDragTo: frame.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.7)))
        XCTAssertEqual(frame.label, "写真を選ぶ")
        center.tap()
        XCTAssertTrue(captureButton.waitForExistence(timeout: 8))
        XCTAssertEqual(app.otherElements["stage"].value as? String, "隊員3人、道具0個")
    }

    func testPhotoSurvivesSamplesAndReset() {
        let app = launch(isolated: true)
        tap("photos", in: app)
        tap("team", in: app)
        tap("add-2", in: app)
        tap("team", in: app)
        tap("tools", in: app)
        tap("add-4", in: app)
        tap("tools", in: app)
        capture("personal-photo")
        tap("menu", in: app)
        tap("Dogs", in: app)
        tap("menu", in: app)
        tap("Cat", in: app)
        XCTAssertTrue(app.buttons["back"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["capture"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["back"].exists)
        XCTAssertEqual(app.otherElements["stage"].value as? String, "隊員4人、道具1個")
        tap("menu", in: app)
        tap("reset", in: app)
        tap("最初に戻す", in: app)
        XCTAssertTrue(app.buttons["capture"].waitForNonExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["photos"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["capture"].exists)
    }

    func testLivePlay() {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launch()
        tap("menu", in: app)
        tap("Cat", in: app)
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
        tap("add-2", in: app)
        tap("tools", in: app)
        tap("add-5", in: app)
        tap("tools", in: app)
        tap("capture", in: app)
        tap("play", in: app)
        tap("share", in: app)
        XCTAssertTrue(app.buttons["写真を共有"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["動画を共有"].exists)
        if app.buttons["取り消す"].exists {
            tap("取り消す", in: app)
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        }
        XCTAssertTrue(app.buttons["動画を共有"].waitForNonExistence(timeout: 5))
        tap("close", in: app)
        tap("menu", in: app)
        tap("edit", in: app)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.6))
        start.press(
            forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)))
        tap("commit", in: app)
        tap("menu", in: app)
        tap("Flan", in: app)
        capture("pudding")
        tap("menu", in: app)
        tap("Dogs", in: app)
        tap("tools", in: app)
        capture("playground")
        tap("add-7", in: app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.35)).tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.35)).tap()
        tap("capture", in: app)
        XCTAssertTrue(app.buttons["photo"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["video"].exists)
        tap("close", in: app)
        XCUIDevice.shared.orientation = .landscapeLeft
        tap("menu", in: app)
        tap("overview", in: app)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        capture("landscape-overview")
        tap("tools", in: app)
        for n in 3...8 {
            let button = app.buttons["add-\(n)"]
            XCTAssertTrue(button.isHittable)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
        }
        tap("add-6", in: app)
        tap("tools", in: app)
        tap("capture", in: app)
        capture("landscape-capture")
        for key in ["play", "close", "photo", "video", "share"] {
            XCTAssertTrue(app.buttons[key].isHittable, key)
        }
        tap("close", in: app)
    }
}
