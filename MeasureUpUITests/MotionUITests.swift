import XCTest

/// Runs the moving parts of home slowly, for a screen recording to check the motion frame by frame. Skipped in the
/// normal test run; run it with `TEST_RUNNER_RECORD_MOTION=1` while `xcrun simctl io booted recordVideo` records.
final class MotionUITests: XCTestCase {
    @MainActor
    func testHomeMotion() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RECORD_MOTION"] == "1", "only for recording the motion")
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-withGoal", "au-clair-de-la-lune", "-AppleLanguages", "(en)"]
        app.launch()
        let start = app.buttons["pilot-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        sleep(2)

        start.tap()
        XCTAssertTrue(app.buttons["closeCover"].waitForExistence(timeout: 5))
        sleep(2)
        app.buttons["closeCover"].tap()
        sleep(3)

        let open = app.buttons["openSongbook"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        XCTAssertTrue(app.buttons["closeSongbook"].waitForExistence(timeout: 5))
        sleep(2)

        // The switch stays in place as the two shelves change.
        app.buttons["Games"].firstMatch.tap()
        sleep(2)
        app.buttons["Songs"].firstMatch.tap()
        sleep(2)
        app.buttons["songs-look-A to Z"].tap()
        sleep(1)
        app.swipeUp()
        sleep(1)
        app.buttons["closeSongbook"].tap()
        sleep(2)
        XCTAssertTrue(open.isHittable)

        app.buttons["home-path"].tap()
        let path = app.descendants(matching: .any)["screen-path"].firstMatch
        XCTAssertTrue(path.waitForExistence(timeout: 5))
        sleep(3)
        app.buttons["closeCover"].tap()
        sleep(3)

        let progress = app.buttons["home-progress"]
        if !progress.isHittable { app.swipeUp() }
        progress.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        sleep(2)
        app.buttons["Done"].tap()
        sleep(2)
        XCTAssertTrue(start.exists)
    }

    /// A song and a game opened from the open songbook, and back: the header leaves and comes back with the list.
    @MainActor
    func testSongbookPushMotion() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RECORD_MOTION"] == "1", "only for recording the motion")
        let app = XCUIApplication()
        // With things learned, the first song is ready to play.
        app.launchArguments = ["-uiTesting", "-screen", "songs", "-withLearned"]
        app.launch()
        let song = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'song-'")).firstMatch
        XCTAssertTrue(song.waitForExistence(timeout: 10))
        sleep(2)
        song.tap()
        let play = app.buttons["path-song-play"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        sleep(2)
        play.tap()
        XCTAssertTrue(app.buttons["song-settings"].waitForExistence(timeout: 5))
        sleep(2)
        app.buttons["closeCover"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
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
