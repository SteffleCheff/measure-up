import XCTest

final class PilotUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testOpeningContinuesIntoEchoAndHomeRemembersIt() {
        let app = launch()
        let start = app.buttons["pilot-start"]
        XCTAssertTrue(start.waitForExistence(timeout: uiTimeout))
        assertLabel(app, "pilot-title", contains: "Au clair de la lune")
        screenshot(app, "pilot-home")

        start.tapWhenStill()
        XCTAssertTrue(app.buttons["song-screenKeys"].waitForExistence(timeout: uiTimeout))
        XCTAssertFalse(app.buttons["key-60"].exists)
        screenshot(app, "sheet")
        app.buttons["song-screenKeys"].tapWhenStill()
        let elements = app.descendants(matching: .any)
        XCTAssertTrue(elements["key-60"].firstMatch.waitForExistence(timeout: uiTimeout))
        screenshot(app, "pilot-practice")

        for midi in [60, 60, 60, 62] {
            elements["key-\(midi)"].firstMatch.tap()
        }
        XCTAssertFalse(elements["song-done"].firstMatch.exists)
        for midi in [64, 62, 60, 64, 62, 62, 60] {
            elements["key-\(midi)"].firstMatch.tap()
        }
        assertLabel(app, "pilot-cue", contains: "echo")
        XCTAssertFalse(elements["song-done"].firstMatch.exists)

        assertLabel(app, "pilot-hints", contains: "Show hints")
        screenshot(app, "pilot-echo")
        app.buttons["closeCover"].tapWhenStill()
        XCTAssertTrue(start.waitForExistence(timeout: uiTimeout))
        assertLabel(app, "pilot-focus", contains: "echo")
        assertLabel(app, "pilot-start", contains: "Continue from bar 5")
        screenshot(app, "resume")
        app.buttons["play-whole"].tapWhenStill()
        assertLabel(app, "song-settings", contains: "Bars 1 to 16, both hands")
        app.buttons["closeCover"].tapWhenStill()
        assertLabel(app, "pilot-start", contains: "Continue from bar 5")
    }

    @MainActor
    func testHelpFadesAfterRecovery() {
        let app = launch()
        let start = app.buttons["pilot-start"]
        XCTAssertTrue(start.waitForExistence(timeout: uiTimeout))
        start.tapWhenStill()
        app.buttons["song-screenKeys"].tapWhenStill()
        let keys = app.descendants(matching: .any)
        let d = keys["key-62"].firstMatch
        XCTAssertTrue(d.waitForExistence(timeout: uiTimeout))
        d.tapWhenStill()
        d.tapWhenStill()
        assertLabel(app, "pilot-cue", contains: "C4")
        assertLabel(app, "song-listen", contains: "Hear change")
        screenshot(app, "pilot-help")
        keys["key-60"].firstMatch.tap()
        assertLabel(app, "pilot-cue", contains: "Find the melody")
    }

    @MainActor
    func testChoosingAGoalInSongbookChangesHomeTitle() {
        let app = launch()
        let open = app.buttons["openSongbook"]
        XCTAssertTrue(open.waitForExistence(timeout: uiTimeout))
        open.tapWhenStill()

        app.buttons["songs-startSearch"].tapWhenStill()
        app.textFields["songs-search"].tapWhenStill()
        app.textFields["songs-search"].typeText("Ode to Joy")
        let song = app.descendants(matching: .any)["song-ode-to-joy"].firstMatch
        XCTAssertTrue(song.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(song.isHittable)
        song.tapWhenStill()

        let goal = app.buttons["path-song-goal"]
        XCTAssertTrue(goal.waitForExistence(timeout: uiTimeout))
        screenshot(app, "pilot-song")
        goal.tapWhenStill()
        app.buttons["path-song-home"].tapWhenStill()
        assertLabel(app, "pilot-title", contains: "Ode to Joy")
        screenshot(app, "pilot-ode")
        app.buttons["pilot-start"].tapWhenStill()
        app.buttons["song-screenKeys"].tapWhenStill()
        let keys = app.descendants(matching: .any)
        XCTAssertTrue(keys["key-64"].firstMatch.waitForExistence(timeout: uiTimeout))
        // With the left hand deferred, two Es should move the follower on to F.
        for _ in 0..<4 { keys["key-64"].firstMatch.tap() }
        assertLabel(app, "pilot-cue", contains: "F4")
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-withGoal", "au-clair-de-la-lune", "-AppleLanguages", "(en)"]
        app.launch()
        return app
    }

    @MainActor
    private func assertLabel(_ app: XCUIApplication, _ id: String, contains text: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        let element = app.descendants(matching: .any)[id].firstMatch
        let predicate = NSPredicate(format: "label CONTAINS[c] %@", text)
        let match = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [match], timeout: uiTimeout), .completed,
                       "\(id) should contain \(text), got \(element.label)", file: file, line: line)
    }

    @MainActor
    private func screenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
