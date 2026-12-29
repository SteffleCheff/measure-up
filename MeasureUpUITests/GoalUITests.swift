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
        XCTAssertTrue(book.waitForExistence(timeout: uiTimeout))
        book.tapWhenStill()
        let guided = app.buttons["songs-guided"]
        XCTAssertTrue(guided.waitForExistence(timeout: uiTimeout))
        guided.tapWhenStill()
        let mary = app.buttons["song-mary-had-a-little-lamb"]
        XCTAssertTrue(mary.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'song-'")).count, 5)
        if !mary.isHittable { app.swipeUp() }
        mary.tapWhenStill()

        let goal = app.buttons["path-song-goal"]
        XCTAssertTrue(goal.waitForExistence(timeout: uiTimeout))
        goal.tapWhenStill()
        let home = app.buttons["path-song-home"]
        XCTAssertTrue(home.waitForExistence(timeout: uiTimeout))
        home.tapWhenStill()
        let title = elements["pilot-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(title.label, "Mary Had a Little Lamb")
        let progress = app.buttons["home-progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: uiTimeout))
        if !progress.isHittable { app.swipeUp() }
        progress.tapWhenStill()
        let yesterday = elements["day-song:au-clair-de-la-lune"].firstMatch
        XCTAssertTrue(yesterday.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(yesterday.value as? String, "75%, below the goal of 80%")
        app.buttons["Done"].tapWhenStill()
        XCTAssertTrue(title.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(title.label, "Mary Had a Little Lamb")
    }

    @MainActor
    func testGuidedSongsWithLearnedSkills() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-withLearned", "-screen", "songs", "-AppleLanguages", "(en)"]
        app.launch()
        let guided = app.buttons["songs-guided"]
        XCTAssertTrue(guided.waitForExistence(timeout: uiTimeout))
        guided.tapWhenStill()
        let song = app.buttons["song-beethoven-symphony-7-allegretto"]
        XCTAssertTrue(song.waitForExistence(timeout: uiTimeout))
        song.tapWhenStill()
        let goal = app.buttons["path-song-goal"]
        XCTAssertTrue(goal.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(goal.label, "Learn this piece")
        goal.tapWhenStill()
        XCTAssertTrue(app.staticTexts["Your goal on Home"].waitForExistence(timeout: uiTimeout))
    }
}
