import XCTest

@MainActor
final class StudioUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testLandscapeGoalAndPractice() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-teacher.showInspector", "YES", "-withGoal", "au-clair-de-la-lune", "-withHistory", "-AppleLanguages", "(en)"]
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let start = app.buttons["pilot-start"]
        XCTAssertTrue(start.waitForExistence(timeout: uiTimeout))
        capture("studio-landscape", app)
        XCTAssertTrue(start.isHittable)
        start.tapWhenStill()
        let cue = app.buttons["pilot-cue"]
        XCTAssertTrue(cue.waitForExistence(timeout: uiTimeout))
        cue.tapWhenStill()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Change hands'")).firstMatch.tapWhenStill()
        XCTAssertTrue(app.buttons["song-settings"].label.contains("9 to 16"))
        if app.frame.height >= 730 {
            app.buttons["teacher-toggle"].tapWhenStill()
            XCTAssertTrue(app.buttons["teacher-close"].waitForExistence(timeout: uiTimeout))
        }
        capture("studio-practice", app)
        app.buttons["closeCover"].tapWhenStill()
        XCTAssertTrue(start.waitForExistence(timeout: uiTimeout))
    }

    func testFullScore() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-withGoal", "fur-elise", "-AppleLanguages", "(en)"]
        app.launch()
        let play = app.buttons["Play the whole piece"]
        XCTAssertTrue(play.waitForExistence(timeout: uiTimeout))
        play.tapWhenStill()
        XCTAssertTrue(app.buttons["song-screenKeys"].waitForExistence(timeout: uiTimeout))
        XCTAssertFalse(app.buttons["key-60"].exists)
        capture("full-score", app)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["song-settings"].isHittable)
        capture("wide-score", app)
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
