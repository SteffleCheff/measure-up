import XCTest

/// Walks through the app and saves a picture of each screen to /tmp/review, for a design review.
final class ReviewTour: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        XCUIDevice.shared.appearance = .light
    }

    private var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone" }

    @MainActor private func launch(_ args: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + args
        app.launch()
        sleep(3)
        return app
    }

    @MainActor private func shot(_ app: XCUIApplication, _ name: String) {
        usleep(700_000)
        let folder = URL(filePath: "/tmp/review")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appending(path: "\(device)-\(name).png"))
    }

    @MainActor private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    @MainActor private func tap(_ app: XCUIApplication, _ id: String) {
        let e = el(app, id)
        guard e.waitForExistence(timeout: 5) else { print("TOUR missing \(id)"); return }
        for _ in 0..<12 where !e.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        }
        e.isHittable ? e.tap() : print("TOUR not hittable \(id)")
        sleep(1)
    }

    @MainActor func testHome() {
        var app = launch("-withHistory", "-withPassedRound")
        shot(app, "home-played")
        el(app, "screen-home").swipeRight(); sleep(1); shot(app, "home-yesterday")
        app = launch("-withPassedRound", "-screen", "path")
        shot(app, "path-passed")
        for id in ["skill-treble", "skill-five-finger-right", "skill-read-five-finger", "skill-hands-together", "skill-soft-loud"] {
            tap(app, id); shot(app, id); tap(app, "closeCover")
        }
        tap(app, "path-level-1"); shot(app, "path-building")
        tap(app, "path-level-2"); shot(app, "path-repertoire")
        tap(app, "home-today"); tap(app, "openSettings"); shot(app, "settings")
        XCUIDevice.shared.appearance = .dark
        app = launch("-withHistory", "-withPassedRound"); shot(app, "home-dark")
        app = launch("-withPassedRound", "-screen", "path"); shot(app, "path-dark")
        app = launch("-screen", "songs"); shot(app, "songs-dark")
        app = launch("-screen", "games"); shot(app, "games-dark")
        XCUIDevice.shared.appearance = .light
        app = launch(); XCUIDevice.shared.orientation = .landscapeLeft; sleep(2); shot(app, "home-landscape")
        app = launch("-screen", "path"); shot(app, "path-landscape")
    }

    @MainActor func testGames() {
        for (game, level) in [("chordSprint", 0), ("chordFamilies", 0), ("earTraining", 1), ("noteReading", 0), ("rhythmTap", 0), ("progression", 0), ("touch", 0)] {
            let app = launch("-screen", "games")
            tap(app, "game-\(game)"); tap(app, "level-\(level)"); shot(app, "setup-\(game)")
            guard game != "touch" else { continue }
            tap(app, "startGame"); sleep(1); shot(app, "game-\(game)")
            if game == "noteReading" {
                // Wrong keys until the hint, then the result of a full round.
                for midi in [60, 62, 64] { tap(app, "key-\(midi)") }
                shot(app, "game-noteReading-wrong")
                for _ in 0..<40 where !el(app, "doneGame").exists {
                    for midi in [60, 62, 64, 65, 67, 69, 71, 72, 74, 76, 77, 79] where !el(app, "doneGame").exists {
                        let key = el(app, "key-\(midi)")
                        if key.exists && key.isHittable { key.tap() }
                    }
                }
                shot(app, "game-result")
            }
            if game == "rhythmTap" { tap(app, "playRhythm"); sleep(9); shot(app, "game-rhythmTap-missed") }
        }
    }

    @MainActor private func firstBarRight(_ app: XCUIApplication, then more: () -> Void = {}) {
        tap(app, "song-settings")
        el(app, "bars-last").press(forDuration: 0.05, thenDragTo: el(app, "bars-first"))
        app.buttons["Right"].tap()
        more()
        shot(app, "practice-settings")
        tap(app, "songSettings-done")
    }

    @MainActor func testSongs() {
        var app = launch("-screen", "song-practice")
        firstBarRight(app)
        shot(app, "practice-bar1")
        tap(app, "key-66"); shot(app, "practice-wrong")
        for midi in [64, 64, 65, 67] { tap(app, "key-\(midi)") }
        shot(app, "practice-done")

        app = launch("-screen", "song-practice")
        firstBarRight(app) { app.buttons["In time"].tap() }
        shot(app, "practice-intime")
        tap(app, "song-beat"); shot(app, "practice-countin"); sleep(12); shot(app, "practice-summary")

        app = launch("-screen", "song-practice")
        tap(app, "song-settings")
        for _ in 0..<4 where !app.buttons["Falling notes"].isHittable { app.swipeUp() }
        app.buttons["Falling notes"].tap(); tap(app, "songSettings-done"); shot(app, "practice-falling")

        app = launch("-screen", "song-practice")
        XCUIDevice.shared.orientation = .landscapeLeft; sleep(2); shot(app, "practice-landscape")
        XCUIDevice.shared.orientation = .portrait

        app = launch("-screen", "songs")
        tap(app, "song-maple-leaf-rag"); shot(app, "practice-maple")
        app = launch("-screen", "songs")
        tap(app, "import-song"); shot(app, "songs-import")
        app = launch("-screen", "songs", "-withImportedSong"); shot(app, "songs-imported")
    }

    @MainActor func testLargeText() {
        let size = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        for screen in ["home", "path", "songs", "games", "song-practice"] {
            let app = launch(size[0], size[1], "-screen", screen)
            shot(app, "large-\(screen)")
        }
    }
}
