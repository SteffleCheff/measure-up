import XCTest

@MainActor
final class TeacherUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func start() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-teacher.showInspector", "YES", "-withGoal", "au-clair-de-la-lune", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(app.buttons["pilot-start"].waitForExistence(timeout: 8))
        return app
    }

    private let opening = [60, 60, 60, 62, 64, 62, 60, 64, 62, 62, 60]

    private func play(_ notes: [Int], in app: XCUIApplication) {
        let keys = app.descendants(matching: .any)
        for note in notes { keys["key-\(note)"].firstMatch.tap() }
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func choose(_ id: String, in app: XCUIApplication) {
        app.buttons["openSongbook"].tap()
        let guided = app.buttons["songs-guided"]
        XCTAssertTrue(guided.waitForExistence(timeout: 5))
        guided.tap()
        let choice = app.buttons["song-" + id]
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        if !choice.isHittable { app.swipeUp() }
        capture("teacher-picker-" + id, app)
        choice.tap()
        app.buttons["path-song-goal"].tap()
        app.buttons["path-song-home"].tap()
        XCTAssertTrue(app.buttons["pilot-start"].waitForExistence(timeout: 5))
    }

    func testFiveGuidedStartingPoints() {
        let app = start()
        for id in ["mary-had-a-little-lamb", "mozart-twinkle-theme", "beethoven-symphony-7-allegretto", "ode-to-joy", "au-clair-de-la-lune"] {
            choose(id, in: app)
            app.buttons["pilot-start"].tap()
            XCTAssertTrue(app.buttons["teacher-toggle"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["teacher-help"].exists)
            app.buttons["closeCover"].tap()
            XCTAssertTrue(app.buttons["pilot-start"].waitForExistence(timeout: 5))
        }
    }

    func testMelodyThenLeftHandPractice() {
        let app = start()
        choose("mary-had-a-little-lamb", in: app)
        app.buttons["pilot-start"].tap()
        app.buttons["song-screenKeys"].tap()
        let passage = app.buttons["song-settings"]
        XCTAssertTrue(passage.waitForExistence(timeout: 5))
        XCTAssertTrue(passage.label.contains("right hand"))
        play([64,62,60,62,64,64,64,62,62,62,64,67,67,64,62,60,62,64,64,64,64,62,62,64,62,60], in: app)
        let next = app.buttons["teacher-next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertEqual(next.label, "Try both hands")
        capture("teacher-hands", app)
        next.tap()
        XCTAssertTrue(passage.label.contains("both hands"))
        app.buttons["teacher-help"].tap()
        app.buttons["Left hand only"].tap()
        XCTAssertTrue(passage.label.contains("left hand"))
        XCTAssertTrue(passage.label.contains("1 to 2"))
        app.buttons["teacher-help"].tap()
        app.buttons["Back to the piece"].tap()
        XCTAssertTrue(passage.label.contains("both hands"))
        XCTAssertTrue(passage.label.contains("1 to 8"))
    }

    func testProgressSheetAndSavedNextStep() {
        let app = start()
        let elements = app.descendants(matching: .any)
        app.buttons["home-progress"].tap()
        let ending = app.buttons["section-13"]
        if !ending.isHittable { app.swipeUp() }
        ending.tap()
        XCTAssertTrue(app.buttons["pilot-start"].waitForExistence(timeout: 5))
        XCTAssertTrue(elements["pilot-focus"].firstMatch.label.contains("Bring back"))
        app.buttons["pilot-start"].tap()
        app.buttons["song-screenKeys"].tap()
        play(opening, in: app)
        let next = app.buttons["teacher-next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertEqual(next.label, "Play from the beginning")
        app.buttons["Finish for today"].tap()
        let journal = app.buttons["home-progress"]
        XCTAssertTrue(journal.waitForExistence(timeout: 5))
        XCTAssertEqual(elements["pilot-focus"].firstMatch.label, "Play from the beginning")
        capture("studio-return", app)
        if !journal.isHittable { app.swipeUp() }
        journal.tap()
        XCTAssertTrue(app.staticTexts["Full score"].waitForExistence(timeout: 5))
        capture("studio-journal", app)
        app.buttons["Done"].tap()
        app.buttons["pilot-start"].tap()
        XCTAssertTrue(app.buttons["song-settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["song-settings"].label.contains("1 to 16"))
    }

    func testFinishAndRemoveHints() {
        let app = start()
        app.buttons["pilot-start"].tap()
        app.buttons["song-screenKeys"].tap()
        let inspect = app.buttons["teacher-toggle"]
        XCTAssertTrue(inspect.waitForExistence(timeout: 5))
        inspect.tap()
        let panel = app.descendants(matching: .any)["teacher-inspector"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        let visible = app.frame.width >= 750
        if !visible { app.buttons["teacher-close"].tap() }
        play([62,62], in: app)
        if visible {
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Show a hint'")).firstMatch.waitForExistence(timeout: 3))
            capture("teacher-hint", app)
        }
        let middle = [62,62,62,62,57,57,62,60,59,57,55]
        play(opening + opening + middle + opening, in: app)
        let next = app.buttons["teacher-next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertEqual(next.label, "Play without hints")
        capture("teacher-result", app)
        next.tap()
        let hints = app.buttons["pilot-hints"]
        XCTAssertTrue(hints.waitForExistence(timeout: 5))
        XCTAssertEqual(hints.label, "Show hints")
        play([60], in: app)
        XCTAssertFalse(next.exists)
    }

    func testRepeatedChangeAndReconnect() {
        let app = start()
        app.buttons["home-progress"].tap()
        let ending = app.buttons["section-13"]
        if !ending.isHittable { app.swipeUp() }
        ending.tap()
        XCTAssertTrue(app.buttons["pilot-start"].waitForExistence(timeout: 5))
        app.buttons["pilot-start"].tap()
        app.buttons["song-screenKeys"].tap()
        let next = app.buttons["teacher-next"]
        play([62] + opening, in: app)
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertEqual(next.label, "Play from the beginning")
        app.buttons["song-playAgain"].tap()
        play([62] + opening, in: app)
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertEqual(next.label, "Practise bars 12–14")
        capture("teacher-focus", app)
        next.tap()
        play([55,60,60,60,62,64,62], in: app)
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertEqual(next.label, "Back to the piece")
        next.tap()
        XCTAssertTrue(app.buttons["song-settings"].label.contains("13 to 16"))
    }
}
