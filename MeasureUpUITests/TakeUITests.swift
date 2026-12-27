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
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        app.buttons["song-screenKeys"].tap()
        let keys = app.descendants(matching: .any)
        XCTAssertTrue(keys["key-60"].firstMatch.waitForExistence(timeout: 5))
        func play(_ notes: [Int]) {
            for note in notes { keys["key-\(note)"].firstMatch.tap() }
        }

        // Two wrong keys, which the follower does not move on.
        play([62, 62])
        app.buttons["song-restart"].tap()

        let opening = [60, 60, 60, 62, 64, 62, 60, 64, 62, 62, 60]
        play(Array(opening.prefix(4)))
        XCUIDevice.shared.press(.home)
        let inBackground = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (try? self.saved(file).map(\.ended)) == ["restarted", "background"]
        }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [inBackground], timeout: 10), .completed)
        app.activate()
        XCTAssertTrue(keys["key-60"].firstMatch.waitForExistence(timeout: 5))

        let middle = [62, 62, 62, 62, 57, 57, 62, 60, 59, 57, 55]
        play(Array(opening.dropFirst(4)) + opening + middle + opening)
        XCTAssertTrue(app.buttons["teacher-next"].waitForExistence(timeout: 5))
        app.buttons["song-playAgain"].tap()
        play([60])
        app.buttons["closeCover"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))

        let takes = try saved(file)
        XCTAssertEqual(takes.map(\.ended), ["restarted", "finished", "left"])
        XCTAssertEqual(takes.map(\.presses.count), [2, opening.count * 3 + middle.count, 1])
    }

    private struct SavedTake: Decodable {
        struct Press: Decodable {}
        let ended: String
        let presses: [Press]
    }

    private func saved(_ file: URL) throws -> [SavedTake] {
        try JSONDecoder().decode([SavedTake].self, from: Data(contentsOf: file))
    }
}
