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
    private func launch(_ arguments: [String] = [], opensEditor: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-withImportedSong", "-screen", "songs", "-AppleLanguages", "(en)"] + arguments
        app.launch()
        app.buttons["songs-startSearch"].tapWhenStill()
        app.buttons["songs-imports"].tapWhenStill()
        element(app, "song-imported-ode-to-joy").tapWhenStill()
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
