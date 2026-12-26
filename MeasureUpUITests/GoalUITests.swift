import XCTest

final class GoalUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testChooseGoalWithHistory() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-withHistory", "-AppleLanguages", "(en)"]
        app.launch()

        let elements = app.descendants(matching: .any)
        let choose = app.buttons["home-goal"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        XCTAssertEqual(choose.label, "Choose goal")
        choose.tap()
        let mary = app.buttons["home-goal-mary-had-a-little-lamb"]
        XCTAssertTrue(mary.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home-goal-'")).count, 5)
        if !mary.isHittable { app.swipeUp() }
        mary.tap()

        let title = elements["pilot-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Mary Had a Little Lamb")
        XCTAssertEqual(choose.label, "Change goal")
        choose.tap()
        XCTAssertTrue(mary.waitForExistence(timeout: 5))
        XCTAssertTrue(mary.isSelected)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(mary.waitForNonExistence(timeout: 5))

        let home = elements["screen-home"].firstMatch
        home.swipeRight()
        let yesterday = elements["day-song:au-clair-de-la-lune"].firstMatch
        XCTAssertTrue(yesterday.waitForExistence(timeout: 5))
        XCTAssertEqual(yesterday.value as? String, "75%, below the goal of 80%")
        home.swipeLeft()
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
        XCTAssertEqual(goal.label, "Make this my goal")
        goal.tap()
        XCTAssertTrue(app.staticTexts["Your goal on Home"].waitForExistence(timeout: 5))
    }
}
