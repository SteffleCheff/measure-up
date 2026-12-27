import XCTest

final class SongbookGoalUITests: XCTestCase {
    @MainActor
    func testChooseABundledPieceOutsideTheFeaturedList() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(en)"]
        app.launch()

        let book = app.buttons["openSongbook"]
        XCTAssertTrue(book.waitForExistence(timeout: 5))
        book.tap()
        let search = app.buttons["songs-startSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        let field = app.textFields["songs-search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("elise")
        let piece = app.buttons["song-fur-elise"]
        XCTAssertTrue(piece.waitForExistence(timeout: 5))
        piece.tap()

        let goal = app.buttons["path-song-goal"]
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        XCTAssertEqual(goal.label, "Learn this piece")
        goal.tap()
        XCTAssertTrue(app.staticTexts["Your goal on Home"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["path-song-listen"].exists)
        let current = app.buttons["path-song-current"]
        for _ in 0..<3 where !current.exists { app.swipeUp() }
        XCTAssertTrue(current.exists)
        let home = app.buttons["path-song-home"]
        if !home.isHittable { app.swipeDown() }
        home.tap()

        let title = app.descendants(matching: .any)["pilot-title"].firstMatch
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Für Elise"), object: title)
        XCTAssertEqual(XCTWaiter().wait(for: [match], timeout: 5), .completed)
    }

    @MainActor
    func testFavouriteReturnsToTheTopAndJustPlayKeepsTheGoal() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-withGoal", "au-clair-de-la-lune", "-AppleLanguages", "(en)"]
        app.launch()
        let book = app.buttons["openSongbook"]
        XCTAssertTrue(book.waitForExistence(timeout: 5))
        book.tap()
        let song = app.buttons["song-ode-to-joy"]
        let search = app.buttons["songs-startSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        let field = app.textFields["songs-search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("Ode to Joy")
        XCTAssertTrue(song.waitForExistence(timeout: 5))
        song.tap()
        let star = app.buttons["path-song-favourite"]
        XCTAssertTrue(star.waitForExistence(timeout: 5))
        star.tap()
        XCTAssertTrue(star.label.contains("Remove from favourites"))
        app.navigationBars.buttons.firstMatch.tap()
        let done = app.buttons["songs-endSearch"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        let heading = app.staticTexts["songs-favourites"]
        XCTAssertTrue(heading.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "song-ode-to-joy").count, 1)
        XCTAssertLessThan(song.frame.minY, app.buttons["song-au-clair-de-la-lune"].frame.minY)
        song.tap()
        let play = app.buttons["path-song-play"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertEqual(play.label, "Just play")
        play.tap()
        let settings = app.buttons["song-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        XCTAssertEqual(settings.label, "Bars 1 to 16, both hands, at my pace")
        XCTAssertFalse(app.buttons["teacher-toggle"].exists)
        app.buttons["closeCover"].tap()
        XCTAssertTrue(star.waitForExistence(timeout: 5))
        star.tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(heading.waitForNonExistence(timeout: 5))
        app.buttons["closeSongbook"].tap()
        let title = app.descendants(matching: .any)["pilot-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Au clair de la lune")
    }
}
