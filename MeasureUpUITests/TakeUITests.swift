import XCTest

@MainActor
final class TakeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// The practice screen hands every way of ending a take to the recorder.
    func testEveryWayOfEndingATakeSavesItOnce() throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-takesFile", file.path, "-withGoal", "au-clair-de-la-lune", "-AppleLanguages", "(en)"]
        app.launch()
        let start = app.buttons["pilot-start"]
        XCTAssertTrue(start.waitForExistence(timeout: uiTimeout))
        start.tapWhenStill()
        app.buttons["song-screenKeys"].tapWhenStill()
        let keys = app.descendants(matching: .any)
        XCTAssertTrue(keys["key-60"].firstMatch.waitForExistence(timeout: uiTimeout))
        func play(_ notes: [Int]) {
            for note in notes { keys["key-\(note)"].firstMatch.tap() }
        }

        // Two wrong keys, which the follower does not move on.
        play([62, 62])
        app.buttons["song-restart"].tapWhenStill()

        let opening = [60, 60, 60, 62, 64, 62, 60, 64, 62, 62, 60]
        play(Array(opening.prefix(4)))
        XCUIDevice.shared.press(.home)
        let inBackground = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (try? self.saved(file).map(\.ended)) == ["restarted", "background"]
        }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [inBackground], timeout: uiTimeout), .completed)
        app.activate()
        XCTAssertTrue(keys["key-60"].firstMatch.waitForExistence(timeout: uiTimeout))

        let middle = [62, 62, 62, 62, 57, 57, 62, 60, 59, 57, 55]
        play(Array(opening.dropFirst(4)) + opening + middle + opening)
        XCTAssertTrue(app.buttons["teacher-next"].waitForExistence(timeout: uiTimeout))
        XCTAssertFalse(app.buttons["teacher-toggle"].exists)
        app.buttons["song-playAgain"].tapWhenStill()
        play([60])
        app.buttons["closeCover"].tapWhenStill()
        XCTAssertTrue(start.waitForExistence(timeout: uiTimeout))

        let takes = try saved(file)
        XCTAssertEqual(takes.map(\.ended), ["restarted", "finished", "left"])
        XCTAssertEqual(takes.map(\.notes.count), [2, opening.count * 3 + middle.count, 1])
    }

    /// The inspector, on the report of the unguided "Play the whole piece".
    func testAFinishedTakeAppearsInTheInspector() {
        let app = playTheWholePiece(inspector: true)
        app.buttons["teacher-toggle"].tapWhenStill()
        let take = app.buttons.matching(identifier: "teacher-take").firstMatch
        XCTAssertTrue(take.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(take.label.hasSuffix("Bars 1–16 · Finished"), take.label)
        let passage = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Bar 9 · Join · Clean")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: uiTimeout))
        capture("inspector-take", app)

        let copy = app.buttons["teacher-copy"].firstMatch
        while !copy.isHittable { app.scrollViews.containing(.button, identifier: "teacher-copy").firstMatch.swipeUp() }
        copy.tapWhenStill()
        XCTAssertTrue(app.staticTexts["Copied"].waitForExistence(timeout: uiTimeout))
        let delete = app.buttons["teacher-delete"]
        while !delete.isHittable { app.scrollViews.containing(.button, identifier: "teacher-delete").firstMatch.swipeUp() }
        delete.tapWhenStill()
        app.alerts.buttons["Delete"].tapWhenStill()
        XCTAssertTrue(app.staticTexts["No recorded takes yet."].waitForExistence(timeout: uiTimeout))
        XCTAssertFalse(delete.exists)
    }

    func testNoInspectorWithTheSwitchOff() {
        let app = playTheWholePiece(inspector: false)
        XCTAssertFalse(app.buttons["teacher-toggle"].exists)
    }

    /// Leaves guided practice after the first line, so that Home offers "Play the whole piece", and plays it.
    private func playTheWholePiece(inspector: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-takesFile", URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json").path,
                               "-teacher.showInspector", inspector ? "YES" : "NO", "-withGoal", "au-clair-de-la-lune",
                               "-AppleLanguages", "(en)"]
        app.launch()
        let start = app.buttons["pilot-start"]
        XCTAssertTrue(start.waitForExistence(timeout: uiTimeout))
        start.tapWhenStill()
        app.buttons["song-screenKeys"].tapWhenStill()
        let opening = [60, 60, 60, 62, 64, 62, 60, 64, 62, 62, 60]
        let middle = [62, 62, 62, 62, 57, 57, 62, 60, 59, 57, 55]
        func play(_ notes: [Int]) {
            for note in notes { app.descendants(matching: .any)["key-\(note)"].firstMatch.tap() }
        }
        play(opening)
        app.buttons["closeCover"].tapWhenStill()
        let whole = app.buttons["play-whole"]
        XCTAssertTrue(whole.waitForExistence(timeout: uiTimeout))
        whole.tapWhenStill()
        if app.buttons["song-screenKeys"].waitForExistence(timeout: 3) { app.buttons["song-screenKeys"].tapWhenStill() }
        play(opening + opening + middle + opening)
        XCTAssertTrue(app.buttons["song-playAgain"].waitForExistence(timeout: uiTimeout))
        return app
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private struct SavedTake: Decodable {
        struct Take: Decodable { let ended: String }
        let take: Take
        let notes: [Int]
        var ended: String { take.ended }
    }

    private func saved(_ file: URL) throws -> [SavedTake] {
        try JSONDecoder().decode([SavedTake].self, from: NSData(contentsOf: file).decompressed(using: .lzfse) as Data)
    }
}
