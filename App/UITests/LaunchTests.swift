import XCTest

final class LaunchTests: XCTestCase {
    @MainActor func testSamplePlaybackAndEditing() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["photos"].waitForExistence(timeout: 15))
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
    }
}
