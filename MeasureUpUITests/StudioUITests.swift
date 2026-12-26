import XCTest

@MainActor
final class StudioUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testLandscapeGoalAndPractice() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-withHistory", "-AppleLanguages", "(en)"]
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let start = app.buttons["pilot-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        capture("studio-landscape", app)
        XCTAssertTrue(start.isHittable)
        start.tap()
        let cue = app.buttons["pilot-cue"]
        XCTAssertTrue(cue.waitForExistence(timeout: 5))
        cue.tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Change hands'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["song-settings"].label.contains("9 to 16"))
        if app.frame.height >= 730 {
            app.buttons["teacher-toggle"].tap()
            XCTAssertTrue(app.buttons["teacher-close"].waitForExistence(timeout: 5))
        }
        capture("studio-practice", app)
        app.buttons["closeCover"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
