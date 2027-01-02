import XCTest

@MainActor
final class TeacherUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func start() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-teacher.showInspector", "YES", "-withGoal", "au-clair-de-la-lune", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(app.buttons["pilot-start"].waitForExistence(timeout: uiTimeout))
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
        app.buttons["openSongbook"].tapWhenStill()
        let guided = app.buttons["songs-guided"]
        XCTAssertTrue(guided.waitForExistence(timeout: uiTimeout))
        guided.tapWhenStill()
        let choice = app.buttons["song-" + id]
        XCTAssertTrue(choice.waitForExistence(timeout: uiTimeout))
        if !choice.isHittable { app.swipeUp() }
        capture("teacher-picker-" + id, app)
        choice.tapWhenStill()
        app.buttons["path-song-goal"].tapWhenStill()
        app.buttons["path-song-home"].tapWhenStill()
        XCTAssertTrue(app.buttons["pilot-start"].waitForExistence(timeout: uiTimeout))
    }

    func testFiveGuidedStartingPoints() {
        let app = start()
        for id in ["mary-had-a-little-lamb", "mozart-twinkle-theme", "beethoven-symphony-7-allegretto", "ode-to-joy", "au-clair-de-la-lune"] {
            choose(id, in: app)
            app.buttons["pilot-start"].tapWhenStill()
            XCTAssertTrue(app.buttons["teacher-toggle"].waitForExistence(timeout: uiTimeout))
            XCTAssertTrue(app.buttons["teacher-help"].exists)
            app.buttons["closeCover"].tapWhenStill()
            XCTAssertTrue(app.buttons["pilot-start"].waitForExistence(timeout: uiTimeout))
        }
    }

    func testMelodyThenLeftHandPractice() {
        let app = start()
        choose("mary-had-a-little-lamb", in: app)
        app.buttons["pilot-start"].tapWhenStill()
        app.buttons["song-screenKeys"].tapWhenStill()
        let passage = app.buttons["song-settings"]
        XCTAssertTrue(passage.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(passage.label.contains("right hand"))
        play([64,62,60,62,64,64,64,62,62,62,64,67,67,64,62,60,62,64,64,64,64,62,62,64,62,60], in: app)
        let next = app.buttons["teacher-next"]
        XCTAssertTrue(next.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(next.label, "Try both hands")
        capture("teacher-hands", app)
        next.tapWhenStill()
        XCTAssertTrue(passage.label.contains("both hands"))
        app.buttons["teacher-help"].tapWhenStill()
        app.buttons["Left hand only"].tapWhenStill()
        XCTAssertTrue(passage.label.contains("left hand"))
        XCTAssertTrue(passage.label.contains("1 to 2"))
        app.buttons["teacher-help"].tapWhenStill()
        app.buttons["Back to the piece"].tapWhenStill()
        XCTAssertTrue(passage.label.contains("both hands"))
        XCTAssertTrue(passage.label.contains("1 to 8"))
    }

    func testProgressSheetAndSavedNextStep() {
        let app = start()
        let elements = app.descendants(matching: .any)
        app.buttons["home-progress"].tapWhenStill()
        let ending = app.buttons["section-13"]
        if !ending.isHittable { app.swipeUp() }
        ending.tapWhenStill()
        XCTAssertTrue(app.buttons["pilot-start"].waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(elements["pilot-focus"].firstMatch.label.contains("Bring back"))
        app.buttons["pilot-start"].tapWhenStill()
        app.buttons["song-screenKeys"].tapWhenStill()
        play(opening, in: app)
        let next = app.buttons["teacher-next"]
        XCTAssertTrue(next.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(next.label, "Play from the beginning")
        app.buttons["Finish for today"].tapWhenStill()
        let journal = app.buttons["home-progress"]
        XCTAssertTrue(journal.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(elements["pilot-focus"].firstMatch.label, "Play from the beginning")
        capture("studio-return", app)
        if !journal.isHittable { app.swipeUp() }
        journal.tapWhenStill()
        XCTAssertTrue(app.staticTexts["Full score"].waitForExistence(timeout: uiTimeout))
        capture("studio-journal", app)
        app.buttons["Done"].tapWhenStill()
        app.buttons["pilot-start"].tapWhenStill()
        XCTAssertTrue(app.buttons["song-settings"].waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(app.buttons["song-settings"].label.contains("1 to 16"))
    }

    func testFinishAndRemoveHints() {
        let app = start()
        app.buttons["pilot-start"].tapWhenStill()
        app.buttons["song-screenKeys"].tapWhenStill()
        let inspect = app.buttons["teacher-toggle"]
        XCTAssertTrue(inspect.waitForExistence(timeout: uiTimeout))
        inspect.tapWhenStill()
        let panel = app.descendants(matching: .any)["teacher-inspector"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: uiTimeout))
        let visible = app.frame.width >= 750
        if !visible { app.buttons["teacher-close"].tapWhenStill() }
        play([62,62], in: app)
        if visible {
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Show a hint'")).firstMatch.waitForExistence(timeout: uiTimeout))
            capture("teacher-hint", app)
        }
        let middle = [62,62,62,62,57,57,62,60,59,57,55]
        play(opening + opening + middle + opening, in: app)
        let next = app.buttons["teacher-next"]
        XCTAssertTrue(next.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(next.label, "Play without hints")
        capture("teacher-result", app)
        next.tapWhenStill()
        let hints = app.buttons["pilot-hints"]
        XCTAssertTrue(hints.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(hints.label, "Show hints")
        play([60], in: app)
        XCTAssertFalse(next.exists)
    }

    private func openLastLine(_ app: XCUIApplication) {
        app.buttons["home-progress"].tapWhenStill()
        let ending = app.buttons["section-13"]
        if !ending.isHittable { app.swipeUp() }
        ending.tapWhenStill()
        XCTAssertTrue(app.buttons["pilot-start"].waitForExistence(timeout: uiTimeout))
        app.buttons["pilot-start"].tapWhenStill()
        app.buttons["song-screenKeys"].tapWhenStill()
    }

    /// Gets stuck twice at the start of bar 13, then plays the last line after one wrong key.
    private func reachTheOffer(_ app: XCUIApplication) {
        openLastLine(app)
        for _ in 1...2 {
            play([65, 67], in: app)
            app.buttons["song-restart"].tapWhenStill()
        }
        play([62] + opening, in: app)
        XCTAssertTrue(app.buttons["teacher-next"].waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(app.buttons["teacher-next"].label, "Practise bars 13 through 14")
        XCTAssertEqual(app.staticTexts["teacher-message"].label, "Hear the tune return. Start bar 13 on middle C.")
    }

    /// One key in a run with the beat: the helper answers on the result card, with no switch on.
    func testTheBeatHelperSpeaksOnTheResultCard() {
        let app = start()
        openLastLine(app)
        play(opening, in: app)
        app.buttons["teacher-options"].tapWhenStill()
        app.buttons["Try with the beat"].tapWhenStill()
        play([60], in: app)
        let message = app.staticTexts["teacher-message"]
        XCTAssertTrue(message.waitForExistence(timeout: 60))
        XCTAssertEqual(message.label, "Bar 13 got away. Play it once more.")
        XCTAssertEqual(app.buttons["teacher-next"].label, "Play again")
        capture("teacher-beat", app)
    }

    func testRepeatedChangeAndReconnect() {
        let app = start()
        reachTheOffer(app)
        capture("teacher-offer", app)
        let next = app.buttons["teacher-next"]
        next.tapWhenStill()
        play([60, 60, 60, 62, 64, 62], in: app)
        XCTAssertTrue(next.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(next.label, "Back to the piece")
        XCTAssertEqual(app.staticTexts["teacher-message"].label, "Try it in the piece.")
        next.tapWhenStill()
        XCTAssertTrue(app.buttons["song-settings"].label.contains("13 to 16"))
    }

    func testDecliningTheOfferShowsTheOrdinaryNextStep() {
        let app = start()
        openLastLine(app)
        // Stuck on the first two Cs, both times. The older rule would answer "Not now" with bars 12 to 14.
        let stuck = [65, 60, 65] + opening.dropFirst()
        play(stuck, in: app)
        XCTAssertTrue(app.buttons["teacher-next"].waitForExistence(timeout: uiTimeout))
        app.buttons["song-playAgain"].tapWhenStill()
        play(stuck, in: app)
        XCTAssertTrue(app.buttons["teacher-decline"].waitForExistence(timeout: uiTimeout))
        app.buttons["teacher-decline"].tapWhenStill()
        let next = app.buttons["teacher-next"]
        XCTAssertEqual(next.label, "Play from the beginning")
        XCTAssertFalse(app.buttons["teacher-decline"].exists)
        capture("teacher-declined", app)
        app.buttons["Finish for today"].tapWhenStill()
        XCTAssertTrue(app.buttons["pilot-start"].waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(app.descendants(matching: .any)["pilot-focus"].firstMatch.label, "Play from the beginning")
    }
}
