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

    func testLivePlay() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments.append("-volatile-world")
        app.launch()
        XCTAssertTrue(app.buttons["photos"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["フォトコトコ"].exists)
        XCTAssertFalse(app.staticTexts["フォトコトコ - 写真を歩くこびと"].exists)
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
        tap("一時停止", in: app)
        tap("tools", in: app)
        let ball = app.buttons["add-ball"]
        XCTAssertTrue(ball.waitForExistence(timeout: 5))
        let launch = app.coordinate(withNormalizedOffset: CGVector(dx: 0.51, dy: 0.55))
        ball.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.15, thenDragTo: launch)
        let stage = app.descendants(matching: .any)["stage"]
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        XCTAssertEqual(stage.value as? String, "隊員3人、道具2個")
        capture("seesaw-drop")
        tap("tools", in: app)
        tap("再開", in: app)
        tap("menu", in: app)
        tap("Dogs", in: app)
        tap("tools", in: app)
        capture("playground")
        tap("add-bridge", in: app)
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
        for n in ["rice", "tent", "ball", "spring", "bridge", "flag", "seesaw", "rope", "balloon"] {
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
