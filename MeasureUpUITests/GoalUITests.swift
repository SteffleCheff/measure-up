import XCTest

final class GoalUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testChooseGoalWithHistory() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-withHistory", "-AppleLanguages", "(en)"]
        app.launch()

        let elements = app.descendants(matching: .any)
        let book = app.buttons["openSongbook"]
        XCTAssertTrue(book.waitForExistence(timeout: 5))
        book.tap()
        let guided = app.buttons["songs-guided"]
        XCTAssertTrue(guided.waitForExistence(timeout: 5))
        guided.tap()
        let mary = app.buttons["song-mary-had-a-little-lamb"]
        XCTAssertTrue(mary.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'song-'")).count, 5)
        if !mary.isHittable { app.swipeUp() }
        mary.tap()

        let goal = app.buttons["path-song-goal"]
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        goal.tap()
        let home = app.buttons["path-song-home"]
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        home.tap()
        let title = elements["pilot-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Mary Had a Little Lamb")
        let progress = app.buttons["home-progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        if !progress.isHittable { app.swipeUp() }
        progress.tap()
        let yesterday = elements["day-song:au-clair-de-la-lune"].firstMatch
        XCTAssertTrue(yesterday.waitForExistence(timeout: 5))
        XCTAssertEqual(yesterday.value as? String, "75%, below the goal of 80%")
        app.buttons["Done"].tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Mary Had a Little Lamb")
    }

    @MainActor
    func testGuidedSongsWithLearnedSkills() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-withLearned", "-screen", "songs", "-AppleLanguages", "(en)"]
        app.launch()
        let guided = app.buttons["songs-guided"]
        XCTAssertTrue(guided.waitForExistence(timeout: 10))
        guided.tap()
        let song = app.buttons["song-beethoven-symphony-7-allegretto"]
        XCTAssertTrue(song.waitForExistence(timeout: 5))
        song.tap()
        let goal = app.buttons["path-song-goal"]
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        XCTAssertEqual(goal.label, "Learn this piece")
        goal.tap()
        XCTAssertTrue(app.staticTexts["Your goal on Home"].waitForExistence(timeout: 5))
    }
}
