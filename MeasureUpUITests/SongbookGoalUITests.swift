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
        XCTAssertEqual(goal.label, "Make this my goal")
        goal.tap()
        XCTAssertTrue(app.staticTexts["Your goal on Home"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["path-song-listen"].exists)
        let current = app.buttons["path-song-current"]
        for _ in 0..<3 where !current.exists { app.swipeUp() }
        XCTAssertTrue(current.exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(goal.waitForNonExistence(timeout: 5))
        app.buttons["closeSongbook"].tap()

        let title = app.descendants(matching: .any)["pilot-title"].firstMatch
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Für Elise"), object: title)
        XCTAssertEqual(XCTWaiter().wait(for: [match], timeout: 5), .completed)
    }
}
