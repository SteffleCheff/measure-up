import XCTest

/// Runs the moving parts of home slowly, for a screen recording to check the motion frame by frame. Skipped in the
/// normal test run; run it with `TEST_RUNNER_RECORD_MOTION=1` while `xcrun simctl io booted recordVideo` records.
final class MotionUITests: XCTestCase {
    @MainActor
    func testHomeMotion() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RECORD_MOTION"] == "1", "only for recording the motion")
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launch()
        let note = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "today-thing:")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        sleep(2)

        // 1. A note grows into its page and shrinks back.
        note.tap()
        XCTAssertTrue(app.buttons["closeCover"].waitForExistence(timeout: 5))
        sleep(2)
        app.buttons["closeCover"].tap()
        sleep(3)

        // 2. The card is pulled up slowly, then flung down.
        let open = app.buttons["openSongbook"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        let start = open.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        start.press(forDuration: 0.2, thenDragTo: top, withVelocity: 300, thenHoldForDuration: 0.3)
        sleep(2)
        XCTAssertTrue(app.buttons["closeSongbook"].isHittable, "the card opens all the way")
        XCTAssertLessThan(app.buttons["closeSongbook"].frame.minY, app.frame.height * 0.12, "the card reaches the status bar")

        // 3. Songs to games and back: only the content under the switch changes.
        app.buttons["Games"].firstMatch.tap()
        sleep(2)
        app.buttons["Songs"].firstMatch.tap()
        sleep(2)

        // 4. Pulled down by its header, beside the title.
        let grabber = app.buttons["closeSongbook"].frame
        let header = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width * 0.3, dy: grabber.maxY + 24))
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        header.press(forDuration: 0.2, thenDragTo: bottom, withVelocity: 600, thenHoldForDuration: 0.1)
        sleep(3)
        XCTAssertTrue(open.isHittable, "the card closes all the way")

        // 5. Opened again and pulled down by its list, slowly: the card follows the finger from the start, the list
        // does not stretch first.
        open.tap()
        XCTAssertTrue(app.buttons["closeSongbook"].waitForExistence(timeout: 5))
        sleep(2)
        let list = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.3))
        list.press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), withVelocity: 150, thenHoldForDuration: 0.5)
        sleep(2)
        XCTAssertTrue(app.buttons["closeSongbook"].isHittable, "a short pull lets the card go back up")
        // All songs, because the few a beginner sees first are too short to scroll.
        app.buttons["A to Z"].firstMatch.tap()
        sleep(1)
        // Scrolled down, then dragged back past the top in one go: the list scrolls up first, then the card follows.
        let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.6))
        let higher = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.35))
        lower.press(forDuration: 0.2, thenDragTo: higher, withVelocity: 300, thenHoldForDuration: 0.3)
        sleep(1)
        higher.press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)), withVelocity: 150, thenHoldForDuration: 0.5)
        sleep(2)
        XCTAssertTrue(app.buttons["closeSongbook"].isHittable, "the card goes back up after a scroll and a short pull")
        // The games grid pulls the card the same way.
        app.buttons["Games"].firstMatch.tap()
        sleep(1)
        list.press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), withVelocity: 150, thenHoldForDuration: 0.5)
        sleep(2)
        XCTAssertTrue(app.buttons["closeSongbook"].isHittable, "a short pull on the games lets the card go back up")
        app.buttons["Songs"].firstMatch.tap()
        sleep(1)
        list.press(forDuration: 0.2, thenDragTo: bottom, withVelocity: 300, thenHoldForDuration: 0.3)
        sleep(3)
        XCTAssertTrue(open.isHittable, "a long pull closes the card")

        // 6. Spread the fingers into the path, pinch back to today.
        let home = app.descendants(matching: .any)["screen-home"].firstMatch
        home.pinch(withScale: 2.5, velocity: 0.6)
        sleep(3)
        let path = app.descendants(matching: .any)["screen-path"].firstMatch
        XCTAssertTrue(path.waitForExistence(timeout: 3), "spreading opens the path")
        path.pinch(withScale: 0.3, velocity: -0.6)
        sleep(3)
        XCTAssertTrue(app.descendants(matching: .any)["home-next"].firstMatch.isHittable, "pinching brings back today")
    }

    /// A song and a game opened from the open songbook, and back: the header leaves and comes back with the list.
    @MainActor
    func testSongbookPushMotion() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RECORD_MOTION"] == "1", "only for recording the motion")
        let app = XCUIApplication()
        // With things learned, so the first song is ready and opens straight away.
        app.launchArguments = ["-uiTesting", "-screen", "songs", "-withLearned"]
        app.launch()
        let song = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'song-'")).firstMatch
        XCTAssertTrue(song.waitForExistence(timeout: 10))
        sleep(2)
        song.tap()
        XCTAssertTrue(app.buttons["song-settings"].waitForExistence(timeout: 5))
        sleep(2)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(2)

        app.buttons["Games"].firstMatch.tap()
        sleep(2)
        app.descendants(matching: .any)["game-noteReading"].firstMatch.tap()
        XCTAssertTrue(app.buttons["startGame"].firstMatch.waitForExistence(timeout: 5))
        sleep(2)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(2)
    }

    /// Back from learning something: the brass bars turn to ink, then the songs move up to the ones that are ready. Without ledger lines, three songs wait.
    @MainActor
    func testSongsMoveUpMotion() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RECORD_MOTION"] == "1", "only for recording the motion")
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-screen", "songs", "-withLearned", "-learnsWhenBack", "ledger-lines"]
        app.launch()
        let tip = app.buttons["songs-tip"]
        XCTAssertTrue(tip.waitForExistence(timeout: 10))
        for _ in 0..<4 where !tip.isHittable { app.swipeUp() }
        sleep(1)
        tip.tap()
        XCTAssertTrue(app.descendants(matching: .any)["screen-thing"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(5)

        // The three ways to look at the songs, and the search.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.35)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.6)))
        for look in ["By stage", "A to Z", "For you"] where app.buttons["songs-look-\(look)"].isHittable {
            app.buttons["songs-look-\(look)"].tap()
            sleep(1)
        }
        if app.buttons["songs-startSearch"].isHittable {
            app.buttons["songs-startSearch"].tap()
            sleep(2)
        }
    }
}
