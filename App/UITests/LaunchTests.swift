import XCTest

final class LaunchTests: XCTestCase {
    @MainActor func testSamplePlaybackAndEditing() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["photos"].waitForExistence(timeout: 15))
        for name in ["play", "edit", "photo", "pudding"] {
            let bounds = app.buttons[name].frame
            XCTAssertGreaterThanOrEqual(bounds.width, 44, name)
            XCTAssertGreaterThanOrEqual(bounds.height, 44, name)
        }
        for sample in ["pudding", "ice", "cat"] {
            app.buttons[sample].tap()
            XCTAssertTrue(app.buttons[sample].isSelected)
        }
        app.buttons["play"].tap()
        app.buttons["edit"].tap()
        app.buttons["cancel"].tap()
        app.buttons["edit"].tap()
        let stage = app.descendants(matching: .any)["stage"]
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        stage.coordinate(withNormalizedOffset: CGVector(dx: 0.63, dy: 0.4)).tap()
        app.buttons["commit"].tap()
        XCTAssertTrue(app.buttons["photo"].exists)
        XCTAssertTrue(app.buttons["photos"].exists)
        verifyDrawRetryAndReplay(in: app)
        app.buttons["share"].tap()
        XCTAssertTrue(app.buttons["記念写真を共有"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["動画を共有"].isHittable)
        let cancel = app.buttons["取り消す"]
        if cancel.exists {
            cancel.tap()
        } else {
            // A popover omits the cancel action. Tap outside it to dismiss.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        }
        XCTAssertTrue(app.buttons["記念写真を共有"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["edit"].isHittable)
    }

    @MainActor private func verifyDrawRetryAndReplay(in app: XCUIApplication) {
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 15))
        app.buttons["edit"].tap()
        app.segmentedControls.buttons["道を描く"].tap()
        let stage = app.descendants(matching: .any)["stage"]
        let start = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.83, dy: 0.68))
        let summit = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.31, dy: 0.25))
        start.tap()
        let commit = app.buttons["commit"]
        XCTAssertFalse(commit.isEnabled)
        start.press(forDuration: 0.2, thenDragTo: summit)
        XCTAssertTrue(commit.isEnabled)
        commit.tap()
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 5))
    }
}
