import XCTest

final class PilotUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testOpeningContinuesIntoEchoAndHomeRemembersIt() {
        let app = launch()
        let start = app.buttons["pilot-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        assertLabel(app, "pilot-title", contains: "Au clair de la lune")
        screenshot(app, "pilot-home")

        start.tap()
        let elements = app.descendants(matching: .any)
        XCTAssertTrue(elements["key-60"].firstMatch.waitForExistence(timeout: 5))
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
        app.buttons["closeCover"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        assertLabel(app, "pilot-focus", contains: "echo")
    }

    @MainActor
    func testHelpFadesAfterRecovery() {
        let app = launch()
        let start = app.buttons["pilot-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        let keys = app.descendants(matching: .any)
        let d = keys["key-62"].firstMatch
        XCTAssertTrue(d.waitForExistence(timeout: 5))
        d.tap()
        d.tap()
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
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()

        let song = app.descendants(matching: .any)["song-ode-to-joy"].firstMatch
        XCTAssertTrue(song.waitForExistence(timeout: 5))
        XCTAssertTrue(song.isHittable)
        song.tap()

        let goal = app.buttons["path-song-goal"]
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        screenshot(app, "pilot-song")
        goal.tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(goal.waitForNonExistence(timeout: 5))
        app.buttons["closeSongbook"].tap()
        assertLabel(app, "pilot-title", contains: "Ode to Joy")
        screenshot(app, "pilot-ode")
        app.buttons["pilot-start"].tap()
        let keys = app.descendants(matching: .any)
        XCTAssertTrue(keys["key-64"].firstMatch.waitForExistence(timeout: 5))
        // With the left hand deferred, two Es should move the follower on to F.
        for _ in 0..<4 { keys["key-64"].firstMatch.tap() }
        assertLabel(app, "pilot-cue", contains: "F4")
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(en)"]
        app.launch()
        return app
    }

    @MainActor
    private func assertLabel(_ app: XCUIApplication, _ id: String, contains text: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        let element = app.descendants(matching: .any)[id].firstMatch
        let predicate = NSPredicate(format: "label CONTAINS[c] %@", text)
        let match = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [match], timeout: 5), .completed,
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
