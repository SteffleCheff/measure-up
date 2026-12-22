import XCTest

/// Runs without a MIDI piano, so every note comes from the on-screen keyboard.
final class AppUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Ode to Joy, bar 1 with the right hand at my pace: the music waits, so a wrong key changes nothing
    /// and the right notes finish the passage.
    @MainActor
    func testPractiseASongThatWaitsForEachNote() {
        let app = launch()
        XCTAssertTrue(element(app, "screen-songs").waitForExistence(timeout: 5))
        screenshot(app, "songs")
        openSong(app, "ode-to-joy")
        let passage = element(app, "song-settings").label
        XCTAssertTrue(passage.hasPrefix("Bars 1 to ") && passage.hasSuffix("both hands, at my pace"),
                      "a new song opens whole, with both hands, at my pace: \(passage)")
        openSettings(app)
        practiseFirstBarOnly(app)
        XCTAssertTrue(app.buttons["Both"].isSelected, "a song starts with both hands")
        app.buttons["Right"].tap()
        let listen = app.buttons["bars-listen"]
        listen.tap()
        XCTAssertEqual(listen.label, "Stop", "Listen plays the picked bars")
        screenshot(app, "song-settings")
        closeSettings(app)

        screenshot(app, "song-practice")
        let notes = [64, 64, 65, 67]
        for (index, midi) in notes.enumerated() {
            if index == 2 { element(app, "key-66").tap() }
            element(app, "key-\(midi)").tap()
        }
        XCTAssertTrue(element(app, "song-done").waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "song-cleanBars").label, "0 of 1 bar clean", "the wrong key counts")
        XCTAssertEqual(element(app, "song-goal").label, "The goal is 80%")
        screenshot(app, "song-done")

        app.buttons["song-changeSettings"].tap()
        XCTAssertTrue(element(app, "screen-songSettings").waitForExistence(timeout: 5), "the settings open on the finish")
        XCTAssertEqual(element(app, "bars-last").value as? String, "1", "the settings keep their choices")
        app.buttons["Left"].tap()
        closeSettings(app)
        XCTAssertFalse(element(app, "song-done").exists, "new settings start the passage again")
        XCTAssertTrue(element(app, "song-settings").label.hasPrefix("Bar 1, left hand"))
    }

    /// Ode to Joy, bars 1 to 4: two wrong keys in bar 2 make it the bar to practise, and after that the passage comes back.
    @MainActor
    func testPractiseTheWeakestBarOfARun() {
        let app = launch()
        openSong(app, "ode-to-joy")
        openSettings(app)
        let last = element(app, "bars-last"), first = element(app, "bars-first")
        let step = (last.frame.midX - first.frame.midX) / 15
        let handle = last.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        handle.press(forDuration: 0.05, thenDragTo: handle.withOffset(CGVector(dx: -12 * step, dy: 0)))
        XCTAssertEqual(last.value as? String, "4")
        app.buttons["Right"].tap()
        closeSettings(app)

        play(app, [64, 64, 65, 67, 67, 66, 66, 65, 64, 62, 60, 60, 62, 64, 64, 62, 62])
        XCTAssertTrue(element(app, "song-done").waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "song-cleanBars").label, "3 of 4 bars clean")
        XCTAssertEqual(element(app, "song-mistakes").label, "Bar 2 went wrong most.")
        screenshot(app, "song-weak-bar")

        app.buttons["song-practiseBars"].tap()
        XCTAssertFalse(element(app, "song-done").exists)
        XCTAssertTrue(element(app, "song-settings").label.hasPrefix("Bars 2 to 3, right hand"))
        play(app, [67, 65, 64, 62, 60, 60, 62, 64])
        XCTAssertTrue(element(app, "song-done").waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "song-cleanBars").label, "2 of 2 bars clean")
        XCTAssertEqual(element(app, "song-goal").label, "Well played")
        screenshot(app, "song-goal-reached")

        app.buttons["song-backToPassage"].tap()
        XCTAssertFalse(element(app, "song-done").exists)
        XCTAssertTrue(element(app, "song-settings").label.hasPrefix("Bars 1 to 4, right hand"))
    }

    /// The left hand of Au clair de la lune starts in bar 9.
    @MainActor
    func testAHandWithoutNotesCannotBePicked() {
        let app = launch()
        openSong(app, "au-clair-de-la-lune")
        openSettings(app)
        XCTAssertTrue(app.buttons["Left"].isEnabled)
        app.buttons["Left"].tap()
        XCTAssertTrue(app.buttons["Left"].isSelected)
        practiseFirstBarOnly(app)
        XCTAssertFalse(app.buttons["Left"].isEnabled, "no left hand in bar 1")
        XCTAssertTrue(app.buttons["Right"].isEnabled)
        XCTAssertTrue(app.buttons["Both"].isSelected, "both hands play what is there")
        screenshot(app, "hand-without-notes")
        app.buttons["bars-whole"].tap()
        XCTAssertTrue(app.buttons["Left"].isSelected, "the picked hand comes back with its notes")
        practiseFirstBarOnly(app)
        closeSettings(app)
        XCTAssertTrue(element(app, "song-settings").label.hasPrefix("Bar 1, both hands"))
    }

    /// In time the passage counts in and runs on the beat. With no notes played every note is missed,
    /// and Slower starts a new run.
    @MainActor
    func testPractiseASongInTime() {
        let app = launch()
        openSong(app, "ode-to-joy")
        openSettings(app)
        practiseFirstBarOnly(app)
        XCTAssertFalse(app.sliders["tempo"].exists, "at my pace has no tempo")
        app.buttons["In time"].tap()
        app.sliders["tempo"].adjust(toNormalizedSliderPosition: 1)
        closeSettings(app)

        app.buttons["song-beat"].tap()
        XCTAssertTrue(element(app, "song-countIn").waitForExistence(timeout: 3))
        screenshot(app, "in-time-countIn")
        XCTAssertTrue(element(app, "song-beatSummary").waitForExistence(timeout: 15))
        XCTAssertEqual(element(app, "song-cleanBars").label, "0 of 1 bar clean")
        XCTAssertEqual(element(app, "song-mistakes").label, "No notes were heard.")
        XCTAssertTrue(app.staticTexts["4 missed"].exists)
        screenshot(app, "in-time-summary")
        app.buttons["song-slower"].tap()
        XCTAssertTrue(element(app, "song-countIn").waitForExistence(timeout: 3))
        app.buttons["song-beat"].tap()
        XCTAssertFalse(element(app, "song-countIn").exists, "Stop ends the run")
        XCTAssertEqual(app.buttons["song-beat"].label, "Start with count-in")

        // The settings pause a run: it stops, and it does not go on behind them.
        app.buttons["song-beat"].tap()
        XCTAssertTrue(element(app, "song-countIn").waitForExistence(timeout: 3))
        openSettings(app)
        closeSettings(app)
        XCTAssertFalse(element(app, "song-countIn").exists, "opening the settings stops the run")
        XCTAssertEqual(app.buttons["song-beat"].label, "Start with count-in")
    }

    /// A wrong chord keeps the question, the right one moves on. The finished round shows on the Games screen.
    @MainActor
    func testPlayAChordSprintRound() {
        let app = launch()
        app.buttons["Games"].firstMatch.tap()
        XCTAssertTrue(element(app, "game-chordSprint").waitForExistence(timeout: 5))
        screenshot(app, "practice")
        XCTAssertEqual(element(app, "game-chordSprint").label, "Chord Sprint, not played")
        element(app, "game-chordSprint").tap()
        app.buttons["level-0"].tap()
        app.buttons["startGame"].tap()

        let prompt = app.staticTexts["prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        let chordName = prompt.label
        func majorTriad(_ name: String) -> [Int] {
            let root = ["C": 60, "C#": 61, "Db": 61, "D": 62, "Eb": 63, "E": 64, "F": 65, "F#": 66, "Gb": 66, "G": 67, "Ab": 68, "A": 69, "Bb": 70, "B": 71][name]!
            return [root, root + 4, root + 7].map { 60 + $0 % 12 }
        }
        let chordNotes = majorTriad(chordName)

        for note in [chordNotes[0], chordNotes[1] - 1, chordNotes[2]] { element(app, "key-\(note)").tap() }
        XCTAssertTrue(app.staticTexts["Not quite. Try again!"].waitForExistence(timeout: 3))
        XCTAssertEqual(prompt.label, chordName)
        screenshot(app, "game")

        for note in chordNotes { element(app, "key-\(note)").tap() }
        XCTAssertTrue(app.staticTexts["\(chordName)!"].waitForExistence(timeout: 3))
        XCTAssertNotEqual(prompt.label, chordName, "the next question comes after the right answer")

        // Only a first-try answer scores, and only a round with a score counts as played.
        for note in majorTriad(prompt.label) { element(app, "key-\(note)").tap() }
        element(app, "closeGame").tap()
        XCTAssertTrue(element(app, "doneGame").waitForExistence(timeout: 5))
        // One wrong first answer and one right: an honest half, and no star for a round this short.
        XCTAssertEqual(element(app, "finalPercent").label, "50%")
        XCTAssertTrue(element(app, "goalResult").label.hasPrefix("Too short to count"), element(app, "goalResult").label)
        XCTAssertEqual(element(app, "roundMistakes").label, "You missed \(chordName).")
        screenshot(app, "game-report")
        element(app, "playAgain").tap()
        XCTAssertTrue(prompt.waitForExistence(timeout: 5), "Play again starts a new round")
        XCTAssertEqual(element(app, "score").label, "0")
        for note in majorTriad(prompt.label) { element(app, "key-\(note)").tap() }
        element(app, "closeGame").tap()
        XCTAssertTrue(element(app, "doneGame").waitForExistence(timeout: 5))
        element(app, "doneGame").tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element(app, "game-chordSprint").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "game-chordSprint").label.hasPrefix("Chord Sprint, best "))
        screenshot(app, "practice-played")
    }

    /// A rhythm counts in and runs on the beat. With no key tapped every note is missed, and the rhythm stays to try again.
    @MainActor
    func testMissARhythmInRhythmTap() {
        let app = launch()
        app.buttons["Games"].firstMatch.tap()
        let card = element(app, "game-rhythmTap")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        while !card.isHittable { app.swipeUp() }
        card.tap()
        app.buttons["level-0"].tap()
        app.buttons["startGame"].tap()

        let prompt = app.staticTexts["rhythmPrompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertEqual(prompt.label, "Read the rhythm")
        screenshot(app, "rhythm-tap")
        app.buttons["playRhythm"].tap()
        XCTAssertTrue(prompt.label.hasPrefix("Get ready"))
        XCTAssertTrue(app.buttons["Try again"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["feedback"].label.contains("missed"))
        XCTAssertEqual(app.staticTexts["score"].label, "0")
        screenshot(app, "rhythm-tap-missed")
    }

    /// The gear on a main screen opens Settings, which says there is no piano and opens the pairing screen.
    /// The falling-notes view follows the same passage as the sheet music: at my pace the right notes finish it.
    @MainActor
    func testPractiseASongWithFallingNotes() {
        let app = launch()
        openSong(app, "ode-to-joy")
        openSettings(app)
        practiseFirstBarOnly(app)
        app.buttons["Right"].tap()
        // On a small phone the View choice is below the fold until the settings scroll up.
        let fallingNotes = app.buttons["Falling notes"]
        for _ in 0..<4 where !fallingNotes.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        }
        fallingNotes.tap()
        XCTAssertTrue(fallingNotes.isSelected)
        closeSettings(app)

        XCTAssertTrue(element(app, "song-fallingNotes").waitForExistence(timeout: 5))
        screenshot(app, "falling-notes")
        for midi in [64, 64, 65, 67] { element(app, "key-\(midi)").tap() }
        XCTAssertTrue(element(app, "song-done").waitForExistence(timeout: 5))
    }

    /// In C major, I IV V: a wrong chord keeps the numeral, the right one names the chord and moves on.
    @MainActor
    func testPlayAChordFamiliesRound() {
        let app = launch()
        startGame(app, "chordFamilies", level: 0)
        let prompt = app.staticTexts["prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        let numeral = prompt.label
        // Keys from C4 to B4 only, so F and G major wrap around.
        let chord = ["I": [60, 64, 67], "IV": [65, 69, 60], "V": [67, 71, 62]][numeral]!
        screenshot(app, "chord-families")

        for note in [chord[0], chord[1] - 1, chord[2]] { element(app, "key-\(note)").tap() }
        XCTAssertTrue(app.staticTexts["Not quite. Try again!"].waitForExistence(timeout: 3))
        XCTAssertEqual(prompt.label, numeral)

        for note in chord { element(app, "key-\(note)").tap() }
        XCTAssertTrue(waitForFeedback(app, { $0.hasPrefix("\(numeral) in C is ") }), feedback(app))
        XCTAssertNotEqual(prompt.label, numeral, "the next numeral comes after the right chord")
    }

    /// Major or minor: a wrong answer is greyed out, the other one is right and moves on.
    @MainActor
    func testAnswerAnEarTrainingQuestion() {
        let app = launch()
        startGame(app, "earTraining", level: 1)
        let major = element(app, "choice-Major")
        XCTAssertTrue(major.waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "replay").exists)
        screenshot(app, "ear-training")

        major.tap()
        XCTAssertTrue(waitForFeedback(app, { !$0.isEmpty }))
        if feedback(app) != "Major!" {
            XCTAssertEqual(feedback(app), "Not quite. Try again!")
            XCTAssertFalse(major.isEnabled, "a wrong answer cannot be picked again")
            element(app, "choice-Minor").tap()
            XCTAssertTrue(waitForFeedback(app, { $0 == "Minor!" }))
        }
        XCTAssertTrue(major.waitForExistence(timeout: 3))
        XCTAssertTrue(major.isEnabled, "the next question starts with every answer")
    }

    /// After two wrong keys the game names the note. Playing it moves on.
    @MainActor
    func testFindANoteInNoteReading() {
        let app = launch()
        startGame(app, "noteReading", level: 0)
        XCTAssertTrue(element(app, "staff").waitForExistence(timeout: 5))
        screenshot(app, "note-reading")

        // A first key may be right by chance, so try keys until the game gives the hint.
        for midi in 60...71 where !feedback(app).hasPrefix("It is ") { element(app, "key-\(midi)").tap() }
        let label = feedback(app)
        XCTAssertTrue(label.hasPrefix("It is "), label)
        let name = String(label.dropFirst("It is ".count))
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'key-' AND label == %@", name)).firstMatch.tap()
        XCTAssertTrue(waitForFeedback(app, { $0 == "\(name)!" }), feedback(app))
    }

    /// I V vi IV in C counts in, then the first bar is C. A bar with no chord is missed.
    @MainActor
    func testMissABarInProgressionPlayer() {
        let app = launch()
        startGame(app, "progression", level: 0)
        XCTAssertTrue(app.staticTexts["C"].waitForExistence(timeout: 8), "the count-in ends on the first chord")
        XCTAssertTrue(app.staticTexts["Next: G"].exists)
        screenshot(app, "progression")
        XCTAssertTrue(app.staticTexts["Missed C"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["score"].label, "0")
    }

    @MainActor
    func testPairABluetoothPianoFromSettings() {
        let app = launch()
        XCTAssertTrue(element(app, "screen-songs").waitForExistence(timeout: 5))
        openSong(app, "ode-to-joy")
        // A song opens straight into practice, which keeps the gear beside its own practice settings, so a piano can be paired mid-song.
        XCTAssertTrue(app.navigationBars["Ode to Joy"].buttons["openSettings"].exists, "the practice shows the gear")
        XCTAssertTrue(app.navigationBars["Ode to Joy"].buttons["song-settings"].exists, "and its own practice settings")
        app.navigationBars.buttons.firstMatch.tap()

        // The gear is home's, under the songbook.
        app.buttons["closeSongbook"].tap()
        app.buttons["openSettings"].firstMatch.tap()
        XCTAssertTrue(element(app, "settings-pianoStatus").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "settings-pianoStatus").label.hasPrefix("No piano connected"))
        screenshot(app, "settings")

        app.buttons["settings-pairBluetooth"].tap()
        XCTAssertTrue(app.navigationBars["Bluetooth MIDI Devices"].waitForExistence(timeout: 5))
        screenshot(app, "bluetooth")
    }

    @MainActor
    func testFindASongByTitleOrArtist() {
        let app = launch()
        XCTAssertTrue(element(app, "screen-songs").waitForExistence(timeout: 5))
        let search = element(app, "songs-search")
        XCTAssertTrue(search.waitForExistence(timeout: 2))
        search.tap()
        search.typeText("elise")
        XCTAssertTrue(element(app, "song-fur-elise").waitForExistence(timeout: 3))
        XCTAssertFalse(element(app, "song-ode-to-joy").exists)
        search.typeText("x")
        XCTAssertTrue(app.staticTexts["No Results for “elisex”"].waitForExistence(timeout: 3))
        screenshot(app, "songs-search")
    }

    @MainActor
    func testRenameAndDeleteAnImportedSong() {
        let app = launch(withImportedSong: true)
        XCTAssertTrue(element(app, "screen-songs").waitForExistence(timeout: 5))
        let song = element(app, "song-imported-ode-to-joy")
        XCTAssertTrue(song.label.contains("Unknown artist"), song.label)
        screenshot(app, "songs-sections")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "song-imported-ode-to-joy").count, 1)

        song.press(forDuration: 1)
        app.buttons["Edit Details"].tap()
        let artist = element(app, "songDetails-artist")
        XCTAssertTrue(artist.waitForExistence(timeout: 3))
        artist.tap()
        artist.typeText("Beethoven")
        screenshot(app, "song-details")
        app.buttons["songDetails-save"].tap()
        XCTAssertTrue(song.waitForExistence(timeout: 3))
        XCTAssertTrue(song.label.contains("Beethoven"), song.label)

        song.press(forDuration: 1)
        app.buttons["Delete"].tap()
        app.buttons["Delete Song"].firstMatch.tap()
        XCTAssertTrue(song.waitForNonExistence(timeout: 3))
    }

    @MainActor
    func testSetArtistAndDeleteSelectedSongs() {
        let app = launch(withImportedSong: true)
        XCTAssertTrue(element(app, "screen-songs").waitForExistence(timeout: 5))
        let song = element(app, "song-imported-ode-to-joy")
        XCTAssertTrue(song.waitForExistence(timeout: 3))

        element(app, "mySongs-edit").tap()
        element(app, "mySongs-selectAll").tap()
        XCTAssertTrue(element(app, "select-imported-ode-to-joy").isSelected)
        screenshot(app, "songs-editing")
        element(app, "mySongs-setArtist").tap()
        app.alerts.textFields.firstMatch.typeText("Bach")
        app.alerts.buttons["Save"].tap()
        element(app, "mySongs-edit").tap()
        XCTAssertTrue(song.waitForExistence(timeout: 3))
        XCTAssertTrue(song.label.contains("Bach"), song.label)

        element(app, "mySongs-edit").tap()
        element(app, "select-imported-ode-to-joy").tap()
        element(app, "mySongs-delete").tap()
        element(app, "mySongs-confirmDelete").tap()
        XCTAssertTrue(element(app, "select-imported-ode-to-joy").waitForNonExistence(timeout: 3))
        // With no imported song left, edit mode ends and the section goes away.
        XCTAssertTrue(element(app, "mySongs-edit").waitForNonExistence(timeout: 3))
    }

    private func startGame(_ app: XCUIApplication, _ game: String, level: Int) {
        app.buttons["Games"].firstMatch.tap()
        let card = element(app, "game-\(game)")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        while !card.isHittable { app.swipeUp() }
        card.tap()
        app.buttons["level-\(level)"].tap()
        app.buttons["startGame"].tap()
    }

    /// The feedback line, or "" before the first answer, when it has no text to show.
    private func feedback(_ app: XCUIApplication) -> String {
        let line = app.staticTexts["feedback"]
        return line.exists ? line.label : ""
    }

    /// Waits up to 3 seconds.
    private func waitForFeedback(_ app: XCUIApplication, _ isExpected: (String) -> Bool) -> Bool {
        for _ in 0..<30 {
            if isExpected(feedback(app)) { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    /// A new learner starts with a lesson, not a test: read, find the keys, and the lesson inks in on home.
    @MainActor
    func testLearnTheFirstLesson() {
        let app = launch(screen: nil)
        let note = element(app, "today-lesson:keys")
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "home-next").label, "Find your way on the keys")
        screenshot(app, "home-lessons")
        note.tap()
        XCTAssertTrue(element(app, "screen-lesson").waitForExistence(timeout: 5))
        let title = element(app, "lesson-title")
        screenshot(app, "lesson-sit")
        app.buttons["lesson-next"].tap()
        screenshot(app, "lesson-black-keys")
        app.buttons["lesson-next"].tap()
        XCTAssertEqual(title.label, "Find C")
        element(app, "key-62").tap()
        for key in [48, 60, 72] { element(app, "key-\(key)").tap() }
        // Each right step moves on by itself.
        for (step, keys) in [("Find F", [53, 65]), ("Find D", [50, 62]), ("Middle C", [60])] {
            XCTAssertTrue(waitForLabel(title, step), "\(step), not \(title.label)")
            for key in keys { element(app, "key-\(key)").tap() }
        }
        XCTAssertTrue(element(app, "lesson-result").waitForExistence(timeout: 8))
        XCTAssertEqual(element(app, "lesson-result").label, "You learned it")
        screenshot(app, "lesson-learned")
        // The day goes on with its next lesson. Closing that one early leads home.
        app.buttons["lesson-done"].tap()
        XCTAssertTrue(waitForLabel(title, "Every finger has a number"), title.label)
        app.buttons["closeLesson"].tap()
        XCTAssertTrue(element(app, "home-path").waitForExistence(timeout: 5))
        element(app, "home-path").tap()
        XCTAssertTrue(app.buttons["Chapter 1, First notes, 1 of 8 lessons learned"].waitForExistence(timeout: 5))
    }

    /// A wrong key: the coach names the spot, the drill plays only that spot, then the whole phrase comes again.
    @MainActor
    func testPractiseTheSpotTheCoachNames() {
        let app = launch(screen: nil)
        XCTAssertTrue(element(app, "home-path").waitForExistence(timeout: 5))
        element(app, "home-path").tap()
        XCTAssertTrue(element(app, "chapter-1").waitForExistence(timeout: 5))
        element(app, "chapter-1").tap()
        XCTAssertTrue(element(app, "screen-chapter").waitForExistence(timeout: 5))
        screenshot(app, "chapter")
        element(app, "lesson-right-five").tap()
        XCTAssertTrue(element(app, "screen-lesson").waitForExistence(timeout: 5))
        for key in [60, 65, 62, 64] { element(app, "key-\(key)").tap() }
        XCTAssertTrue(app.buttons["lesson-drill"].waitForExistence(timeout: 3))
        XCTAssertTrue(element(app, "lesson-text").label.contains("F in place of D"), element(app, "lesson-text").label)
        screenshot(app, "lesson-advice")
        app.buttons["lesson-drill"].tap()
        screenshot(app, "lesson-drill")
        for _ in 0..<3 { for key in [60, 62] { element(app, "key-\(key)").tap() } }
        XCTAssertEqual(element(app, "lesson-title").label, "The whole phrase again")
        for key in [60, 62, 64] { element(app, "key-\(key)").tap() }
        XCTAssertTrue(waitForLabel(element(app, "lesson-title"), "On to the weak fingers"), element(app, "lesson-title").label)
        app.buttons["closeLesson"].tap()
        XCTAssertTrue(element(app, "screen-chapter").waitForExistence(timeout: 5))
    }

    /// A learner who already plays shows it. The first round that does not work is where the lessons start.
    @MainActor
    func testFindWhereToStart() {
        let app = launch(screen: nil)
        XCTAssertTrue(element(app, "home-path").waitForExistence(timeout: 5))
        element(app, "home-path").tap()
        XCTAssertTrue(app.buttons["path-placement"].waitForExistence(timeout: 5))
        app.buttons["path-placement"].tap()
        XCTAssertTrue(element(app, "screen-placement").waitForExistence(timeout: 5))
        screenshot(app, "placement")
        app.buttons["page-main"].tap()
        XCTAssertTrue(waitForLabel(element(app, "lesson-title"), "Up and down, by heart"))
        // Nothing is played, so the round does not pass.
        app.buttons["lesson-start"].tap()
        XCTAssertTrue(app.buttons["page-other"].waitForExistence(timeout: 60))
        XCTAssertEqual(element(app, "page-title").label, "Not quite yet")
        screenshot(app, "placement-missed")
        app.buttons["page-other"].tap()
        XCTAssertTrue(waitForLabel(element(app, "page-title"), "Your lessons start here"))
        app.buttons["page-main"].tap()
        XCTAssertTrue(element(app, "screen-path").waitForExistence(timeout: 5))
    }

    /// Waits up to 8 seconds.
    private func waitForLabel(_ element: XCUIElement, _ label: String) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label == %@", label), object: element)
        return XCTWaiter.wait(for: [expectation], timeout: 8) == .completed
    }

    /// Home suggests a warm-up first and its note opens it. A round left before its end does not count as done.
    @MainActor
    func testTapTodaysNoteToStartIt() {
        let app = launch(screen: nil, withLessonsDone: true)
        XCTAssertTrue(element(app, "home-next").waitForExistence(timeout: 5))
        // The warm-up game follows the next piece, so which game it is depends on the songs.
        let warmUp = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'today-game:'")).firstMatch
        XCTAssertTrue(warmUp.exists)
        let title = element(app, "home-next").label
        XCTAssertTrue(warmUp.label.hasPrefix(title), "the warm-up comes first: \(title)")
        screenshot(app, "home")
        warmUp.tap()
        XCTAssertTrue(element(app, "screen-game").waitForExistence(timeout: 5))
        app.buttons["closeGame"].tap()
        XCTAssertTrue(element(app, "screen-game").waitForNonExistence(timeout: 5))
        XCTAssertEqual(element(app, "home-next").label, title, "a round left early is not done")

        app.buttons["openSongbook"].tap()
        XCTAssertTrue(element(app, "screen-songs").waitForExistence(timeout: 5))
    }

    /// Back from a song, the songbook closes by its grabber, by its header pulled down and by its list pulled down. Open
    /// or closed, the card shows its header once, with the first song right under it.
    @MainActor
    func testCloseTheSongbookAfterASong() {
        let app = launch(screen: nil)
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        XCTAssertTrue(app.buttons["openSongbook"].waitForExistence(timeout: 5))
        assertFirstSongUnderSwitch(app, "at start", allowsScrolled: false)
        for way in ["grabber", "header", "list"] {
            app.buttons["openSongbook"].tap()
            if way == "grabber" {
                // Before the list was scrolled.
                XCTAssertTrue(app.buttons["closeSongbook"].waitForExistence(timeout: 5))
                sleep(1)
                assertFirstSongUnderSwitch(app, "opened", allowsScrolled: false)
            }
            openSong(app, "ode-to-joy")
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.buttons["closeSongbook"].waitForExistence(timeout: 5))
            sleep(1)
            app.buttons["Games"].firstMatch.tap()
            sleep(1)
            app.buttons["Songs"].firstMatch.tap()
            sleep(1)
            assertFirstSongUnderSwitch(app, "back and switched", allowsScrolled: true)
            switch way {
            case "grabber":
                app.buttons["closeSongbook"].tap()
            case "header":
                app.buttons["closeSongbook"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 2)).press(forDuration: 0.1, thenDragTo: bottom)
            default:
                // Back to the top of the list, then pulled down past it.
                for _ in 0..<3 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))) }
            }
            XCTAssertTrue(app.buttons["openSongbook"].waitForExistence(timeout: 5))
            sleep(1)
            assertFirstSongUnderSwitch(app, "closed", allowsScrolled: true)
        }
    }

    /// A finger that rests on the songbook's grabber before it lifts closes the songbook too, as a quick tap does.
    @MainActor
    func testCloseTheSongbookWithALongPress() {
        let app = launch(screen: nil)
        XCTAssertTrue(app.buttons["openSongbook"].waitForExistence(timeout: 5))
        app.buttons["openSongbook"].tap()
        XCTAssertTrue(app.buttons["closeSongbook"].waitForExistence(timeout: 5))
        app.buttons["closeSongbook"].press(forDuration: 1)
        XCTAssertTrue(app.buttons["openSongbook"].waitForExistence(timeout: 5))
    }

    /// The first song row starts right under the songbook's switch: no second header and no empty band between them,
    /// and not hidden under the switch.
    private func assertFirstSongUnderSwitch(_ app: XCUIApplication, _ state: String, allowsScrolled: Bool) {
        let switchBottom = element(app, "songbook-shelf").frame.maxY
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'song-' OR identifier BEGINSWITH 'top-'")).allElementsBoundByIndex
        let gap = (rows.map { $0.frame.minY }.min() ?? .infinity) - switchBottom
        XCTAssertLessThan(gap, 24, "\(state): the first song right under the switch")
        if !allowsScrolled { XCTAssertGreaterThan(gap, -4, "\(state): the first song not under the switch") }
    }

    /// Swipe right for the days before, with what was played on them, and left back to today.
    @MainActor
    func testSwipeToEarlierDays() {
        let app = launch(screen: nil, withHistory: true)
        XCTAssertTrue(element(app, "home-next").waitForExistence(timeout: 5))
        element(app, "screen-home").swipeRight()
        XCTAssertTrue(element(app, "day-song:au-clair-de-la-lune").waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "day-song:au-clair-de-la-lune").value as? String, "75%, below the goal of 80%")
        screenshot(app, "home-yesterday")
        element(app, "screen-home").swipeRight()
        XCTAssertTrue(element(app, "day-game:chordSprint:0").waitForExistence(timeout: 5))

        element(app, "screen-home").swipeLeft()
        element(app, "screen-home").swipeLeft()
        XCTAssertTrue(element(app, "home-next").waitForExistence(timeout: 5))
    }

    /// Spreading the fingers opens the path, and closing it leads back to today.
    @MainActor
    func testSpreadToThePathAndBack() {
        let app = launch(screen: nil)
        XCTAssertTrue(element(app, "home-next").waitForExistence(timeout: 5))
        element(app, "screen-home").pinch(withScale: 2, velocity: 2)
        XCTAssertTrue(element(app, "screen-path").waitForExistence(timeout: 5))
        app.buttons["closeCover"].tap()
        let today = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: element(app, "home-next"))
        XCTAssertEqual(XCTWaiter().wait(for: [today], timeout: 5), .completed, "back on today")
    }

    /// The path is a book of chapters. A lesson that a game checks says how it works and when it is learned, and Start
    /// opens the game at its level. One that needs a song lists the songs for it.
    @MainActor
    func testOpenALessonOfALaterChapter() {
        let app = launch(screen: nil)
        XCTAssertTrue(element(app, "home-path").waitForExistence(timeout: 5))
        element(app, "home-path").tap()
        XCTAssertTrue(element(app, "screen-path").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["path-start"].exists)
        screenshot(app, "path")

        openChapter(app, 3)
        element(app, "skill-treble").tap()
        XCTAssertTrue(element(app, "screen-skill").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["90% right first time"].exists)
        screenshot(app, "skill")
        app.buttons["startTest"].tap()
        XCTAssertTrue(element(app, "screen-game").waitForExistence(timeout: 5))
        app.buttons["closeGame"].tap()
        XCTAssertTrue(element(app, "screen-game").waitForNonExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element(app, "screen-chapter").waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        openChapter(app, 4)
        scroll(app, to: element(app, "skill-three-four"))
        element(app, "skill-three-four").tap()
        XCTAssertTrue(app.staticTexts["Songs to practise it with"].waitForExistence(timeout: 5))
        screenshot(app, "skill-songs")
    }

    /// Reading lessons show the staff in place of the bars.
    @MainActor
    func testReadALessonFromTheStaff() {
        let app = launch(screen: nil)
        XCTAssertTrue(element(app, "home-path").waitForExistence(timeout: 5))
        element(app, "home-path").tap()
        openChapter(app, 2)
        element(app, "lesson-landmarks").tap()
        XCTAssertTrue(element(app, "screen-lesson").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "grandStaff").exists)
        screenshot(app, "lesson-staff")
        app.buttons["lesson-next"].tap()
        XCTAssertTrue(waitForLabel(element(app, "lesson-title"), "Middle C"))
        for _ in 0..<2 { element(app, "key-60").tap() }
        XCTAssertTrue(waitForLabel(element(app, "lesson-title"), "G, where the clef curls"))
        screenshot(app, "lesson-staff-play")
    }

    private func openChapter(_ app: XCUIApplication, _ number: Int) {
        let row = element(app, "chapter-\(number)")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        scroll(app, to: row)
        row.tap()
        XCTAssertTrue(element(app, "screen-chapter").waitForExistence(timeout: 5))
    }

    private func scroll(_ app: XCUIApplication, to element: XCUIElement) {
        for _ in 0..<8 where !element.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        }
    }

    /// The first launch asks what the learner plays on, hears a key, asks whether they played before and ends on home. A silent piano gets help and another choice.
    @MainActor
    func testOnboarding() {
        let app = launch(screen: nil, withOnboarding: true)
        XCTAssertTrue(element(app, "instrument-usb").waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "screen-home").exists)
        screenshot(app, "onboarding-instrument")
        element(app, "instrument-usb").tap()
        XCTAssertTrue(element(app, "soundCheck-help").waitForExistence(timeout: 15), "no key played, so it offers help")
        screenshot(app, "onboarding-help")
        app.buttons["soundCheck-change"].tap()

        XCTAssertTrue(element(app, "instrument-screen").waitForExistence(timeout: 5))
        element(app, "instrument-screen").tap()
        XCTAssertTrue(element(app, "key-64").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["soundCheck-continue"].exists)
        element(app, "key-64").tap()
        XCTAssertTrue(app.buttons["soundCheck-continue"].waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "onboarding-title").label, "I hear you")
        XCTAssertTrue(element(app, "soundCheck-status").label.hasPrefix("That was E."))
        screenshot(app, "onboarding-heard")
        app.buttons["soundCheck-continue"].tap()

        XCTAssertTrue(element(app, "played-yes").waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "onboarding-title").label, "Have you played before?")
        screenshot(app, "onboarding-played")
        element(app, "played-yes").tap()
        XCTAssertTrue(waitForLabel(element(app, "page-title"), "Show me what you play"))
        app.buttons["page-other"].tap()
        XCTAssertTrue(element(app, "home-next").waitForExistence(timeout: 5))
    }

    @MainActor
    func testSkipTheOnboarding() {
        let app = launch(screen: nil, withOnboarding: true)
        XCTAssertTrue(app.buttons["onboarding-skip"].waitForExistence(timeout: 5))
        app.buttons["onboarding-skip"].tap()
        XCTAssertTrue(element(app, "played-no").waitForExistence(timeout: 5), "no instrument, so no sound check")
        app.buttons["onboarding-skip"].tap()
        XCTAssertTrue(element(app, "home-next").waitForExistence(timeout: 5))
    }

    /// Most tests start in the songbook. `screen: nil` starts on home.
    private func launch(withImportedSong: Bool = false, screen: String? = "songs", withHistory: Bool = false, withLessonsDone: Bool = false,
                        withOnboarding: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + (withImportedSong ? ["-withImportedSong"] : []) + (withHistory ? ["-withHistory"] : [])
            + (withLessonsDone ? ["-withLessonsDone"] : []) + (withOnboarding ? ["-withOnboarding"] : [])
            + (screen.map { ["-screen", $0] } ?? [])
        app.launch()
        return app
    }

    /// Right after launch on a freshly booted simulator, a first tap on a row was once lost.
    /// So wait until the row can be tapped, and tap once more if the practice does not open.
    private func openSong(_ app: XCUIApplication, _ id: String) {
        let row = element(app, "song-\(id)")
        XCTAssertTrue(element(app, "screen-songs").waitForExistence(timeout: 5))
        // The list is by title, so the song may be below the fold.
        for _ in 0..<12 where !(row.exists && row.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        }
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [hittable], timeout: 10), .completed)
        row.tap()
        if !element(app, "screen-songPractice").waitForExistence(timeout: 5), row.isHittable {
            XCTContext.runActivity(named: "The practice did not open, tap \(id) again") { _ in row.tap() }
        }
        XCTAssertTrue(element(app, "screen-songPractice").waitForExistence(timeout: 5))
    }

    private func openSettings(_ app: XCUIApplication) {
        app.buttons["song-settings"].tap()
        XCTAssertTrue(element(app, "screen-songSettings").waitForExistence(timeout: 5))
    }

    private func closeSettings(_ app: XCUIApplication) {
        app.buttons["songSettings-done"].tap()
        XCTAssertTrue(element(app, "screen-songSettings").waitForNonExistence(timeout: 5))
    }

    /// Drags the last bar handle onto the first one.
    private func practiseFirstBarOnly(_ app: XCUIApplication) {
        let last = element(app, "bars-last")
        last.press(forDuration: 0.05, thenDragTo: element(app, "bars-first"))
        XCTAssertEqual(last.value as? String, "1")
    }

    private func play(_ app: XCUIApplication, _ notes: [Int]) {
        for midi in notes { element(app, "key-\(midi)").tap() }
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func screenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
