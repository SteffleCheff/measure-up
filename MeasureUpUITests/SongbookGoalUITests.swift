import XCTest

final class SongbookGoalUITests: XCTestCase {
    @MainActor
    func testChooseABundledPieceOutsideTheFeaturedList() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(en)"]
        app.launch()

        let book = app.buttons["openSongbook"]
        XCTAssertTrue(book.waitForExistence(timeout: uiTimeout))
        book.tapWhenStill()
        let search = app.buttons["songs-startSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: uiTimeout))
        search.tapWhenStill()
        let field = app.textFields["songs-search"]
        XCTAssertTrue(field.waitForExistence(timeout: uiTimeout))
        field.typeText("elise")
        let piece = app.buttons["song-fur-elise"]
        XCTAssertTrue(piece.waitForExistence(timeout: uiTimeout))
        piece.tapWhenStill()

        let goal = app.buttons["path-song-goal"]
        XCTAssertTrue(goal.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(goal.label, "Learn this piece")
        goal.tapWhenStill()
        XCTAssertTrue(app.staticTexts["Your goal on Home"].waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(app.buttons["path-song-listen"].exists)
        let current = app.buttons["path-song-current"]
        for _ in 0..<3 where !current.exists { app.swipeUp() }
        XCTAssertTrue(current.exists)
        let home = app.buttons["path-song-home"]
        if !home.isHittable { app.swipeDown() }
        home.tapWhenStill()

        let title = app.descendants(matching: .any)["pilot-title"].firstMatch
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Für Elise"), object: title)
        XCTAssertEqual(XCTWaiter().wait(for: [match], timeout: uiTimeout), .completed)
    }

    @MainActor
    func testFavouriteReturnsToTheTopAndJustPlayKeepsTheGoal() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-withGoal", "au-clair-de-la-lune", "-AppleLanguages", "(en)"]
        app.launch()
        let book = app.buttons["openSongbook"]
        XCTAssertTrue(book.waitForExistence(timeout: uiTimeout))
        book.tapWhenStill()
        let song = app.buttons["song-ode-to-joy"]
        let search = app.buttons["songs-startSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: uiTimeout))
        search.tapWhenStill()
        let field = app.textFields["songs-search"]
        XCTAssertTrue(field.waitForExistence(timeout: uiTimeout))
        field.typeText("Ode to Joy")
        XCTAssertTrue(song.waitForExistence(timeout: uiTimeout))
        song.tapWhenStill()
        let star = app.buttons["path-song-favourite"]
        XCTAssertTrue(star.waitForExistence(timeout: uiTimeout))
        star.tapWhenStill()
        XCTAssertTrue(star.label.contains("Remove from favourites"))
        app.navigationBars.buttons.firstMatch.tapWhenStill()
        let done = app.buttons["songs-endSearch"]
        XCTAssertTrue(done.waitForExistence(timeout: uiTimeout))
        done.tapWhenStill()
        let heading = app.staticTexts["songs-favourites"]
        XCTAssertTrue(heading.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(app.buttons.matching(identifier: "song-ode-to-joy").count, 1)
        XCTAssertLessThan(song.frame.minY, app.buttons["song-au-clair-de-la-lune"].frame.minY)
        song.tapWhenStill()
        let play = app.buttons["path-song-play"]
        XCTAssertTrue(play.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(play.label, "Just play")
        play.tapWhenStill()
        let settings = app.buttons["song-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(settings.label, "Bars 1 to 16, both hands, at my pace")
        XCTAssertFalse(app.buttons["teacher-toggle"].exists)
        app.buttons["closeCover"].tapWhenStill()
        XCTAssertTrue(star.waitForExistence(timeout: uiTimeout))
        star.tapWhenStill()
        app.navigationBars.buttons.firstMatch.tapWhenStill()
        XCTAssertTrue(heading.waitForNonExistence(timeout: uiTimeout))
        app.buttons["closeSongbook"].tapWhenStill()
        let title = app.descendants(matching: .any)["pilot-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(title.label, "Au clair de la lune")
    }
}
