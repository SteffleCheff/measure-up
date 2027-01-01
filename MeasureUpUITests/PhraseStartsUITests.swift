import XCTest

final class PhraseStartsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// The sections of the imported song: practise one, come back, and see the list follow a saved change.
    @MainActor
    func testPractiseASectionThatFollowsTheEdits() {
        let app = launch(opensEditor: false)
        let part = app.buttons["path-song-part-1"]
        XCTAssertTrue(element(app, "screen-path-song").waitForExistence(timeout: uiTimeout))
        for _ in 0..<12 where !(part.exists && part.isHittable) { app.swipeUp() }
        XCTAssertEqual(part.label, "Bars 5–7, Bar 5, beat 1 · Not sure")
        screenshot(app, "phrase-sections")
        part.tapWhenStill()
        let settings = element(app, "song-settings")
        XCTAssertTrue(settings.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(settings.label.hasPrefix("Bars 5 to 7, both hands"), settings.label)
        screenshot(app, "phrase-sections-practice")
        app.buttons["closeCover"].tapWhenStill()

        openPhraseStarts(app)
        element(app, "phrase-1").tapWhenStill()
        app.buttons["phrases-remove"].tapWhenStill()
        app.buttons["phrases-save"].tapWhenStill()
        XCTAssertTrue(app.staticTexts["Want a shorter part? Add a phrase start."].waitForExistence(timeout: uiTimeout))
        let first = app.buttons["path-song-part-0"]
        XCTAssertEqual(first.label, "Bars 1–7, Bar 1, beat 1")
        screenshot(app, "phrase-sections-two")
    }

    /// Getting stuck twice at a start brings an exercise only after the learner confirmed that start.
    @MainActor
    func testAConfirmedStartGetsAnExercise() {
        let app = launch(["-importedCopyOf", "au-clair-de-la-lune", "-teacher.showInspector", "YES"], song: "au-clair-de-la-lune", opensEditor: false)
        let bars9To12 = [62, 62, 62, 62, 57, 57, 62, 60, 59, 57, 55]
        let next = app.buttons["teacher-next"], settings = element(app, "song-settings")
        func play(_ notes: [Int]) {
            for note in notes { element(app, "key-\(note)").tap() }
        }
        func getStuckTwiceAndFinish() {
            for _ in 1...2 {
                play([65, 67])
                app.buttons["song-restart"].tapWhenStill()
            }
            play([65] + bars9To12)
        }
        func openPart() {
            let part = app.buttons["path-song-part-2"]
            XCTAssertTrue(element(app, "screen-path-song").waitForExistence(timeout: uiTimeout))
            for _ in 0..<12 where !(part.exists && part.isHittable) { app.swipeUp() }
            part.tapWhenStill()
            app.buttons["song-screenKeys"].tapWhenStill()
            XCTAssertTrue(settings.label.hasPrefix("Bars 9 to 12, both hands"), settings.label)
        }

        openPart()
        getStuckTwiceAndFinish()
        XCTAssertTrue(app.buttons["song-playAgain"].waitForExistence(timeout: uiTimeout))
        XCTAssertFalse(next.exists, "nobody confirmed the start")
        app.buttons["closeCover"].tapWhenStill()

        openPhraseStarts(app)
        element(app, "phrase-2").tapWhenStill()
        app.buttons["phrases-keep"].tapWhenStill()
        app.buttons["phrases-save"].tapWhenStill()
        openPart()
        play([65] + bars9To12)
        XCTAssertTrue(next.waitForExistence(timeout: uiTimeout), "the breaks from before count too")
        XCTAssertEqual(next.label, "Practise bars 9 through 10")
        XCTAssertEqual(app.staticTexts["teacher-message"].label, "Get ready for the first note. Keep going.")
        XCTAssertTrue(app.staticTexts["Bar 9, beat 1"].exists)
        screenshot(app, "phrase-offer")
        next.tapWhenStill()
        play(Array(bars9To12.prefix(6)))
        XCTAssertTrue(next.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(next.label, "Back to the piece")
        XCTAssertEqual(app.staticTexts["teacher-message"].label, "Try it in the piece.")
        next.tapWhenStill()
        XCTAssertTrue(settings.label.hasPrefix("Bars 9 to 12, both hands"), settings.label)

        getStuckTwiceAndFinish()
        XCTAssertTrue(app.buttons["teacher-decline"].waitForExistence(timeout: uiTimeout))
        app.buttons["teacher-decline"].tapWhenStill()
        XCTAssertTrue(app.buttons["song-playAgain"].waitForExistence(timeout: uiTimeout))
        XCTAssertFalse(next.exists)
        app.buttons["teacher-toggle"].tapWhenStill()
        XCTAssertTrue(app.buttons["teacher-take"].firstMatch.waitForExistence(timeout: uiTimeout))
        screenshot(app, "phrase-inspector")
    }

    /// A move or a new start that was only listened to is not dropped without asking.
    @MainActor
    func testAsksAboutAPreviewedStart() {
        let app = launch()
        let second = element(app, "phrase-1")
        second.tapWhenStill()
        app.buttons["phrases-later"].tapWhenStill()
        let moved = second.label.components(separatedBy: ", ").prefix(2)
        // Another row: use the moved start.
        element(app, "phrase-0").tapWhenStill()
        answer(app, "Use this start")
        XCTAssertTrue(second.label.contains("Yours"), second.label)
        XCTAssertEqual(second.label.components(separatedBy: ", ").prefix(2), moved)

        // Go to bar asks too, after its own question.
        app.buttons["phrases-add"].tapWhenStill()
        app.buttons["phrases-goToBar"].tapWhenStill()
        app.alerts.textFields.firstMatch.typeText("13")
        answer(app, "Go")
        answer(app, "Leave it out")

        // Save: leave the new start out.
        app.buttons["phrases-add"].tapWhenStill()
        screenshot(app, "phrase-starts-add")
        app.buttons["phrases-save"].tapWhenStill()
        screenshot(app, "phrase-starts-ask")
        answer(app, "Leave it out")
        openPhraseStarts(app)
        XCTAssertTrue(second.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(second.label.contains("Yours"), second.label)
        XCTAssertFalse(element(app, "phrase-3").exists, "the new start was left out")
    }

    /// At the largest text the music and the button that keeps a start are brought on screen.
    @MainActor
    func testLargestTextShowsTheMusicAndTheButton() {
        let app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let row = element(app, "phrase-1")
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
        row.tapWhenStill()
        let window = app.windows.firstMatch
        assertInside(element(app, "phrases-music"), window)
        screenshot(app, "phrase-starts-largest")
        let later = app.buttons["phrases-later"]
        for _ in 0..<4 where !later.isHittable { app.swipeUp() }
        later.tapWhenStill()
        assertInside(app.buttons["phrases-keep"], window)
        screenshot(app, "phrase-starts-largest-moved")
    }

    /// The imported copy of Ode to Joy: listen to a start, move it, save, and find it again.
    @MainActor
    func testListenMoveSaveAndReopen() {
        let app = launch()
        screenshot(app, "phrase-starts")

        let row = element(app, "phrase-1")
        XCTAssertTrue(row.waitForExistence(timeout: uiTimeout))
        let suggested = row.label
        XCTAssertTrue(suggested.hasPrefix("Bar ") && suggested.hasSuffix("Listen"), suggested)
        row.tapWhenStill()
        XCTAssertTrue(row.label.hasSuffix("Stop"), row.label)
        screenshot(app, "phrase-starts-listen")
        app.buttons["phrases-later"].tapWhenStill()
        let moved = row.label
        XCTAssertNotEqual(moved, suggested)
        screenshot(app, "phrase-starts-moved")
        app.buttons["phrases-keep"].tapWhenStill()
        XCTAssertTrue(row.label.contains("Yours"), row.label)
        screenshot(app, "phrase-starts-yours")
        app.buttons["phrases-save"].tapWhenStill()

        openPhraseStarts(app)
        XCTAssertTrue(row.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(row.label.contains("Yours"), row.label)
        XCTAssertEqual(row.label.components(separatedBy: ", ").prefix(2), moved.components(separatedBy: ", ").prefix(2))
    }

    /// Opens the page of the imported song, and its phrase starts.
    @MainActor
    private func launch(_ arguments: [String] = [], song: String = "ode-to-joy", opensEditor: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-withImportedSong", "-screen", "songs", "-AppleLanguages", "(en)"] + arguments
        app.launch()
        app.buttons["songs-startSearch"].tapWhenStill()
        app.buttons["songs-imports"].tapWhenStill()
        element(app, "song-imported-\(song)").tapWhenStill()
        if opensEditor { openPhraseStarts(app) }
        return app
    }

    @MainActor
    private func answer(_ app: XCUIApplication, _ button: String) {
        let answer = app.alerts.buttons[button]
        XCTAssertTrue(answer.waitForExistence(timeout: uiTimeout))
        answer.tapWhenStill()
    }

    /// The whole element is on screen, after the scrolling ends.
    @MainActor
    private func assertInside(_ element: XCUIElement, _ window: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let inside = NSPredicate { _, _ in element.exists && window.frame.contains(element.frame) }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: inside, object: nil)], timeout: uiTimeout), .completed,
                       "\(element.frame) is not inside \(window.frame)", file: file, line: line)
    }

    @MainActor
    private func openPhraseStarts(_ app: XCUIApplication) {
        let link = app.buttons["path-song-phraseStarts"]
        XCTAssertTrue(element(app, "screen-path-song").waitForExistence(timeout: uiTimeout))
        for _ in 0..<12 where !(link.exists && link.isHittable) { app.swipeUp() }
        link.tapWhenStill()
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    @MainActor
    private func screenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
