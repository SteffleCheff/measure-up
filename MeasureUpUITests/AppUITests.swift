import XCTest

/// Runs without a MIDI piano, so every note comes from the on-screen keyboard.
@MainActor
final class AppUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Ode to Joy, bar 1 with the right hand at my pace: the music waits, so a wrong key changes nothing
    /// and the right notes finish the passage.
    func testPractiseASongThatWaitsForEachNote() {
        let app = launch()
        XCTAssertTrue(element(app, "screen-songs").waitForExistence(timeout: uiTimeout))
        screenshot(app, "songs")
        openSong(app, "ode-to-joy")
        let passage = element(app, "song-settings").label
        XCTAssertTrue(passage.hasPrefix("Bars 1 to ") && passage.hasSuffix("both hands, at my pace"),
                      "a new song opens whole, with both hands, at my pace: \(passage)")
        openSettings(app)
        practiseFirstBarOnly(app)
        XCTAssertTrue(app.buttons["Both"].isSelected, "a song starts with both hands")
        app.buttons["Right"].tapWhenStill()
        let listen = app.buttons["bars-listen"]
        listen.tapWhenStill()
        XCTAssertEqual(listen.label, "Stop", "Listen plays the picked bars")
        screenshot(app, "song-settings")
        closeSettings(app)

        screenshot(app, "song-practice")
        app.buttons["song-screenKeys"].tapWhenStill()
        let notes = [64, 64, 65, 67]
        for (index, midi) in notes.enumerated() {
            if index == 2 { element(app, "key-66").tap() }
            element(app, "key-\(midi)").tap()
        }
        XCTAssertTrue(element(app, "song-done").waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(element(app, "song-cleanBars").label, "0 of 1 bar clean", "the wrong key counts")
        XCTAssertEqual(element(app, "song-goal").label, "The goal is 80%")
        screenshot(app, "song-done")

        app.buttons["song-changeSettings"].tapWhenStill()
        XCTAssertTrue(element(app, "screen-songSettings").waitForExistence(timeout: uiTimeout), "the settings open on the finish")
        XCTAssertEqual(element(app, "bars-last").value as? String, "1", "the settings keep their choices")
        app.buttons["Left"].tapWhenStill()
        closeSettings(app)
        XCTAssertFalse(element(app, "song-done").exists, "new settings start the passage again")
        XCTAssertTrue(element(app, "song-settings").label.hasPrefix("Bar 1, left hand"))
    }

    /// Ode to Joy, bars 1 to 4: two wrong keys in bar 2 make it the bar to practise, and after that the passage comes back.
    func testPractiseTheWeakestBarOfARun() {
        let app = launch()
        openSong(app, "ode-to-joy")
        openSettings(app)
        let last = element(app, "bars-last"), first = element(app, "bars-first")
        let step = (last.frame.midX - first.frame.midX) / 15
        let handle = last.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        handle.press(forDuration: 0.05, thenDragTo: handle.withOffset(CGVector(dx: -12 * step, dy: 0)))
        XCTAssertEqual(last.value as? String, "4")
        app.buttons["Right"].tapWhenStill()
        closeSettings(app)

        app.buttons["song-screenKeys"].tapWhenStill()
        play(app, [64, 64, 65, 67, 67, 66, 66, 65, 64, 62, 60, 60, 62, 64, 64, 62, 62])
        XCTAssertTrue(element(app, "song-done").waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(element(app, "song-cleanBars").label, "3 of 4 bars clean")
        XCTAssertEqual(element(app, "song-mistakes").label, "Bar 2 went wrong most.")
        screenshot(app, "song-weak-bar")

        app.buttons["song-practiseBars"].tapWhenStill()
        XCTAssertFalse(element(app, "song-done").exists)
        XCTAssertTrue(element(app, "song-settings").label.hasPrefix("Bars 2 to 3, right hand"))
        play(app, [67, 65, 64, 62, 60, 60, 62, 64])
        XCTAssertTrue(element(app, "song-done").waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(element(app, "song-cleanBars").label, "2 of 2 bars clean")
        XCTAssertEqual(element(app, "song-goal").label, "Well played")
        screenshot(app, "song-goal-reached")

        app.buttons["song-backToPassage"].tapWhenStill()
        XCTAssertFalse(element(app, "song-done").exists)
        XCTAssertTrue(element(app, "song-settings").label.hasPrefix("Bars 1 to 4, right hand"))
    }

    /// The left hand of Au clair de la lune starts in bar 9.
    func testAHandWithoutNotesCannotBePicked() {
        let app = launch()
        openSong(app, "au-clair-de-la-lune")
        openSettings(app)
        XCTAssertTrue(app.buttons["Left"].isEnabled)
        app.buttons["Left"].tapWhenStill()
        XCTAssertTrue(app.buttons["Left"].isSelected)
        practiseFirstBarOnly(app)
        XCTAssertFalse(app.buttons["Left"].isEnabled, "no left hand in bar 1")
        XCTAssertTrue(app.buttons["Right"].isEnabled)
        XCTAssertTrue(app.buttons["Both"].isSelected, "both hands play what is there")
        screenshot(app, "hand-without-notes")
        app.buttons["bars-whole"].tapWhenStill()
        XCTAssertTrue(app.buttons["Left"].isSelected, "the picked hand comes back with its notes")
        practiseFirstBarOnly(app)
        closeSettings(app)
        XCTAssertTrue(element(app, "song-settings").label.hasPrefix("Bar 1, both hands"))
    }

    /// In time the passage counts in and runs on the beat. With no notes played every note is missed,
    /// and Slower starts a new run.
    func testPractiseASongInTime() {
        let app = launch()
        openSong(app, "ode-to-joy")
        openSettings(app)
        practiseFirstBarOnly(app)
        XCTAssertFalse(app.sliders["tempo"].exists, "at my pace has no tempo")
        app.buttons["In time"].tapWhenStill()
        app.sliders["tempo"].adjust(toNormalizedSliderPosition: 0.35) // A slow tempo: the count-in lasts long enough to be seen.
        closeSettings(app)

        app.buttons["song-beat"].tap()
        XCTAssertTrue(appearsNow(element(app, "song-countIn")))
        screenshot(app, "in-time-countIn")
        XCTAssertTrue(element(app, "song-beatSummary").waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(element(app, "song-cleanBars").label, "0 of 1 bar clean")
        XCTAssertEqual(element(app, "song-mistakes").label, "No notes were heard.")
        XCTAssertTrue(app.staticTexts["4 missed"].exists)
        screenshot(app, "in-time-summary")
        app.buttons["song-slower"].tapWhenStill()
        XCTAssertTrue(appearsNow(element(app, "song-countIn")))
        app.buttons["song-beat"].tap()
        XCTAssertFalse(element(app, "song-countIn").exists, "Stop ends the run")
        XCTAssertEqual(app.buttons["song-beat"].label, "Start with count-in")

        // The settings pause a run: it stops, and it does not go on behind them.
        app.buttons["song-beat"].tap()
        XCTAssertTrue(appearsNow(element(app, "song-countIn")))
        openSettings(app)
        closeSettings(app)
        XCTAssertFalse(element(app, "song-countIn").exists, "opening the settings stops the run")
        XCTAssertEqual(app.buttons["song-beat"].label, "Start with count-in")
    }

    /// A wrong chord keeps the question, the right one moves on. The finished round shows on the Games screen.
    func testPlayAChordSprintRound() {
        let app = launch()
        app.buttons["Games"].firstMatch.tapWhenStill()
        XCTAssertTrue(element(app, "game-chordSprint").waitForExistence(timeout: uiTimeout))
        screenshot(app, "practice")
        XCTAssertEqual(element(app, "game-chordSprint").label, "Chord Sprint, not played")
        element(app, "game-chordSprint").tapWhenStill()
        app.buttons["level-0"].tapWhenStill()
        app.buttons["startGame"].tapWhenStill()

        let prompt = app.staticTexts["prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: uiTimeout))
        let chordName = prompt.label
        func majorTriad(_ name: String) -> [Int] {
            let root = ["C": 60, "C#": 61, "Db": 61, "D": 62, "Eb": 63, "E": 64, "F": 65, "F#": 66, "Gb": 66, "G": 67, "Ab": 68, "A": 69, "Bb": 70, "B": 71][name]!
            return [root, root + 4, root + 7].map { 60 + $0 % 12 }
        }
        let chordNotes = majorTriad(chordName)

        for note in [chordNotes[0], chordNotes[1] - 1, chordNotes[2]] { element(app, "key-\(note)").tap() }
        XCTAssertTrue(app.staticTexts["Not quite. Try again!"].waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(prompt.label, chordName)
        screenshot(app, "game")

        for note in chordNotes { element(app, "key-\(note)").tap() }
        XCTAssertTrue(app.staticTexts["\(chordName)!"].waitForExistence(timeout: uiTimeout))
        XCTAssertNotEqual(prompt.label, chordName, "the next question comes after the right answer")

        // Only a first-try answer scores, and only a round with a score counts as played.
        for note in majorTriad(prompt.label) { element(app, "key-\(note)").tap() }
        element(app, "closeGame").tapWhenStill()
        XCTAssertTrue(element(app, "doneGame").waitForExistence(timeout: uiTimeout))
        // One wrong first answer and one right: an honest half, and no star for a round this short.
        XCTAssertEqual(element(app, "finalPercent").label, "50%")
        XCTAssertTrue(element(app, "goalResult").label.hasPrefix("Too short to count"), element(app, "goalResult").label)
        XCTAssertEqual(element(app, "roundMistakes").label, "You missed \(chordName).")
        screenshot(app, "game-report")
        element(app, "playAgain").tapWhenStill()
        XCTAssertTrue(prompt.waitForExistence(timeout: uiTimeout), "Play again starts a new round")
        XCTAssertEqual(element(app, "score").label, "0")
        for note in majorTriad(prompt.label) { element(app, "key-\(note)").tap() }
        element(app, "closeGame").tapWhenStill()
        XCTAssertTrue(element(app, "doneGame").waitForExistence(timeout: uiTimeout))
        element(app, "doneGame").tapWhenStill()
        app.navigationBars.buttons.firstMatch.tapWhenStill()
        XCTAssertTrue(element(app, "game-chordSprint").waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(element(app, "game-chordSprint").label.hasPrefix("Chord Sprint, best "))
        screenshot(app, "practice-played")
    }

    /// A rhythm counts in and runs on the beat. With no key tapped every note is missed, and the rhythm stays to try again.
    func testMissARhythmInRhythmTap() {
        let app = launch()
        app.buttons["Games"].firstMatch.tapWhenStill()
        let card = element(app, "game-rhythmTap")
        XCTAssertTrue(element(app, "screen-games").waitForExistence(timeout: uiTimeout))
        // The tiles below the screen do not exist until the list scrolls to them.
        for _ in 0..<5 where !card.exists || !card.isHittable { app.swipeUp() }
        card.tapWhenStill()
        app.buttons["level-0"].tapWhenStill()
        app.buttons["startGame"].tapWhenStill()

        let prompt = app.staticTexts["rhythmPrompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(prompt.label, "Read the rhythm")
        screenshot(app, "rhythm-tap")
        app.buttons["playRhythm"].tapWhenStill()
        XCTAssertTrue(prompt.label.hasPrefix("Get ready"))
        XCTAssertTrue(app.buttons["Try again"].waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(app.staticTexts["feedback"].label.contains("missed"))
        XCTAssertEqual(app.staticTexts["score"].label, "0")
        screenshot(app, "rhythm-tap-missed")
    }

    /// The gear on a main screen opens Settings, which says there is no piano and opens the pairing screen.
    /// The falling-notes view follows the same passage as the sheet music: at my pace the right notes finish it.
    func testPractiseASongWithFallingNotes() {
        let app = launch()
        openSong(app, "ode-to-joy")
        openSettings(app)
        practiseFirstBarOnly(app)
        app.buttons["Right"].tapWhenStill()
        // On a small phone the View choice is below the fold until the settings scroll up.
        let fallingNotes = app.buttons["Falling notes"]
        for _ in 0..<4 where !fallingNotes.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        }
        fallingNotes.tapWhenStill()
        XCTAssertTrue(fallingNotes.isSelected)
        closeSettings(app)

        XCTAssertTrue(element(app, "song-fallingNotes").waitForExistence(timeout: uiTimeout))
        screenshot(app, "falling-notes")
        for midi in [64, 64, 65, 67] { element(app, "key-\(midi)").tap() }
        XCTAssertTrue(element(app, "song-done").waitForExistence(timeout: uiTimeout))
    }

    /// In C major, I IV V: a wrong chord keeps the numeral, the right one names the chord and moves on.
    func testPlayAChordFamiliesRound() {
        let app = launch()
        startGame(app, "chordFamilies", level: 0)
        let prompt = app.staticTexts["prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: uiTimeout))
        let numeral = prompt.label
        // Keys from C4 to B4 only, so F and G major wrap around.
        let chord = ["I": [60, 64, 67], "IV": [65, 69, 60], "V": [67, 71, 62]][numeral]!
        screenshot(app, "chord-families")

        for note in [chord[0], chord[1] - 1, chord[2]] { element(app, "key-\(note)").tap() }
        XCTAssertTrue(app.staticTexts["Not quite. Try again!"].waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(prompt.label, numeral)

        for note in chord { element(app, "key-\(note)").tap() }
        XCTAssertTrue(waitForFeedback(app, { $0.hasPrefix("\(numeral) in C is ") }), feedback(app))
        XCTAssertNotEqual(prompt.label, numeral, "the next numeral comes after the right chord")
    }

    /// Major or minor: a wrong answer is greyed out, the other one is right and moves on.
    func testAnswerAnEarTrainingQuestion() {
        let app = launch()
        startGame(app, "earTraining", level: 1)
        let major = element(app, "choice-Major")
        XCTAssertTrue(major.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(element(app, "replay").exists)
        screenshot(app, "ear-training")

        major.tapWhenStill()
        XCTAssertTrue(waitForFeedback(app, { !$0.isEmpty }))
        if feedback(app) != "Major!" {
            XCTAssertEqual(feedback(app), "Not quite. Try again!")
            XCTAssertFalse(major.isEnabled, "a wrong answer cannot be picked again")
            element(app, "choice-Minor").tapWhenStill()
            XCTAssertTrue(waitForFeedback(app, { $0 == "Minor!" }))
        }
        XCTAssertTrue(major.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(major.isEnabled, "the next question starts with every answer")
    }

    /// After two wrong keys the game names the note. Playing it moves on.
    func testFindANoteInNoteReading() {
        let app = launch()
        startGame(app, "noteReading", level: 0)
        XCTAssertTrue(element(app, "staff").waitForExistence(timeout: uiTimeout))
        screenshot(app, "note-reading")

        // A first key may be right by chance, so try keys until the game gives the hint.
        for midi in 60...71 where !feedback(app).hasPrefix("It is ") { element(app, "key-\(midi)").tap() }
        let label = feedback(app)
        XCTAssertTrue(label.hasPrefix("It is "), label)
        let name = String(label.dropFirst("It is ".count))
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'key-' AND label == %@", name)).firstMatch.tapWhenStill()
        XCTAssertTrue(waitForFeedback(app, { $0 == "\(name)!" }), feedback(app))
    }

    /// I V vi IV in C counts in, then the first bar is C. A bar with no chord is missed.
    func testMissABarInProgressionPlayer() {
        let app = launch()
        startGame(app, "progression", level: 0)
        XCTAssertTrue(app.staticTexts["C"].waitForExistence(timeout: uiTimeout), "the count-in ends on the first chord")
        XCTAssertTrue(app.staticTexts["Next: G"].exists)
        screenshot(app, "progression")
        XCTAssertTrue(app.staticTexts["Missed C"].waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(app.staticTexts["score"].label, "0")
    }

    /// The first letter shows its key, lit, and does not count yet. A wrong key later says where the right one lies.
    func testFindAKeyInKeyFinder() {
        let app = launch()
        startGame(app, "keyFinder", level: 0)
        let prompt = app.staticTexts["prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: uiTimeout))
        let keys = ["C": 60, "D": 62, "E": 64, "F": 65, "G": 67, "A": 69, "B": 71]
        let letter = prompt.label
        XCTAssertTrue(feedback(app).hasPrefix("\(letter) is "), "it says where the key lies")
        element(app, "key-\(keys[letter]!)").tap()
        XCTAssertTrue(waitForFeedback(app, { !$0.hasPrefix("\(letter) is ") }), feedback(app))
        XCTAssertNotEqual(prompt.label, letter)
        XCTAssertEqual(app.staticTexts["score"].label, "0", "a key that was shown does not count")
        element(app, "closeGame").tapWhenStill()
    }

    /// Every new game opens, shows its question and closes again.
    func testOpenEachNewGame() {
        let app = launch()
        // In the order of the list, which only has to scroll down.
        let shown = [("sightReading", "lookFirst"), ("playByEar", "tune"), ("pulse", "pulseBars"), ("twoHandRhythm", "twoHandLanes"),
                     ("leadSheet", "chordNow"), ("transpose", "prompt"), ("improvise", "startBand")]
        for (game, id) in shown {
            startGame(app, game, level: 0)
            XCTAssertTrue(element(app, id).waitForExistence(timeout: uiTimeout), game)
            screenshot(app, "new-\(game)")
            element(app, "closeGame").tapWhenStill()
            XCTAssertTrue(app.buttons["startGame"].waitForExistence(timeout: uiTimeout), game)
            screenshot(app, "setup-\(game)")
            app.navigationBars.buttons.firstMatch.tapWhenStill()
        }
    }

    func testPairABluetoothPianoFromSettings() {
        let app = launch()
        XCTAssertTrue(element(app, "screen-songs").waitForExistence(timeout: uiTimeout))
        openSong(app, "ode-to-joy")
        // A song opens straight into practice, which keeps the gear beside its own practice settings, so a piano can be paired mid-song.
        XCTAssertTrue(app.navigationBars["Ode to Joy"].buttons["openSettings"].exists, "the practice shows the gear")
        XCTAssertTrue(app.navigationBars["Ode to Joy"].buttons["song-settings"].exists, "and its own practice settings")
        leaveSong(app)

        // The gear is home's, under the songbook.
        app.buttons["closeSongbook"].tapWhenStill()
        app.buttons["openSettings"].firstMatch.tapWhenStill()
        XCTAssertTrue(element(app, "settings-pianoStatus").waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(element(app, "settings-pianoStatus").label.hasPrefix("No piano connected"))
        screenshot(app, "settings")

        app.buttons["settings-pairBluetooth"].tapWhenStill()
        XCTAssertTrue(app.navigationBars["Bluetooth MIDI Devices"].waitForExistence(timeout: uiTimeout))
        screenshot(app, "bluetooth")
    }

    func testFindASongByTitleOrArtist() {
        let app = launch()
        XCTAssertTrue(element(app, "screen-songs").waitForExistence(timeout: uiTimeout))
        app.buttons["songs-startSearch"].tapWhenStill()
        let search = element(app, "songs-search")
        XCTAssertTrue(search.waitForExistence(timeout: uiTimeout))
        // The keyboard comes with the field.
        search.typeText("elise")
        XCTAssertTrue(element(app, "song-fur-elise").waitForExistence(timeout: uiTimeout))
        XCTAssertFalse(element(app, "song-ode-to-joy").exists)
        search.typeText("x")
        XCTAssertTrue(app.staticTexts["No Results for “elisex”"].waitForExistence(timeout: uiTimeout))
        screenshot(app, "songs-search")
        app.buttons["songs-endSearch"].tapWhenStill()
        XCTAssertTrue(app.buttons["songs-startSearch"].waitForExistence(timeout: uiTimeout))
    }

    func testRenameAndDeleteAnImportedSong() {
        let app = launch(withImportedSong: true)
        XCTAssertTrue(element(app, "screen-songs").waitForExistence(timeout: uiTimeout))
        showImports(app)
        let song = element(app, "song-imported-ode-to-joy")
        XCTAssertTrue(song.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(song.label.contains("Unknown artist"), song.label)
        screenshot(app, "songs-sections")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "song-imported-ode-to-joy").count, 1)

        song.press(forDuration: 1)
        app.buttons["Edit Details"].tapWhenStill()
        let artist = element(app, "songDetails-artist")
        XCTAssertTrue(artist.waitForExistence(timeout: uiTimeout))
        artist.tapWhenStill()
        artist.typeText("Beethoven")
        screenshot(app, "song-details")
        app.buttons["songDetails-save"].tapWhenStill()
        XCTAssertTrue(song.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(song.label.contains("Beethoven"), song.label)

        song.press(forDuration: 1)
        app.buttons["Delete"].tapWhenStill()
        app.buttons["Delete Song"].firstMatch.tapWhenStill()
        XCTAssertTrue(song.waitForNonExistence(timeout: uiTimeout))
    }

    func testSetArtistAndDeleteSelectedSongs() {
        let app = launch(withImportedSong: true)
        XCTAssertTrue(element(app, "screen-songs").waitForExistence(timeout: uiTimeout))
        showImports(app)
        let song = element(app, "song-imported-ode-to-joy")
        XCTAssertTrue(song.waitForExistence(timeout: uiTimeout))

        element(app, "mySongs-edit").tapWhenStill()
        element(app, "mySongs-selectAll").tapWhenStill()
        XCTAssertTrue(element(app, "select-imported-ode-to-joy").isSelected)
        screenshot(app, "songs-editing")
        element(app, "mySongs-setArtist").tapWhenStill()
        app.alerts.textFields.firstMatch.typeText("Bach")
        app.alerts.buttons["Save"].tapWhenStill()
        element(app, "mySongs-edit").tapWhenStill()
        XCTAssertTrue(song.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(song.label.contains("Bach"), song.label)

        element(app, "mySongs-edit").tapWhenStill()
        element(app, "select-imported-ode-to-joy").tapWhenStill()
        element(app, "mySongs-delete").tapWhenStill()
        element(app, "mySongs-confirmDelete").tapWhenStill()
        XCTAssertTrue(element(app, "select-imported-ode-to-joy").waitForNonExistence(timeout: uiTimeout))
        // With no imported song left, edit mode ends and the section goes away.
        XCTAssertTrue(element(app, "mySongs-edit").waitForNonExistence(timeout: uiTimeout))
    }

    /// `waitForExistence` first looks after a second, which is late for something that shows only briefly.
    private func appearsNow(_ element: XCUIElement) -> Bool {
        element.exists || element.waitForExistence(timeout: uiTimeout)
    }

    private func startGame(_ app: XCUIApplication, _ game: String, level: Int) {
        app.buttons["Games"].firstMatch.tapWhenStill()
        let card = element(app, "game-\(game)")
        XCTAssertTrue(element(app, "screen-games").waitForExistence(timeout: uiTimeout))
        // The tiles below the screen do not exist until the list scrolls to them.
        for _ in 0..<5 where !card.exists || !card.isHittable { app.swipeUp() }
        card.tapWhenStill()
        app.buttons["level-\(level)"].tapWhenStill()
        app.buttons["startGame"].tapWhenStill()
    }

    /// The feedback line, or "" before the first answer, when it has no text to show.
    private func feedback(_ app: XCUIApplication) -> String {
        let line = app.staticTexts["feedback"]
        return line.exists ? line.label : ""
    }

    private func waitForFeedback(_ app: XCUIApplication, _ isExpected: (String) -> Bool) -> Bool {
        let end = Date(timeIntervalSinceNow: uiTimeout)
        while Date() < end {
            if isExpected(feedback(app)) { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    func testFirstLessonAndWholeTune() {
        let app = launch(screen: nil)
        let start = app.buttons["start-lesson"]
        XCTAssertTrue(start.waitForExistence(timeout: uiTimeout))
        XCTAssertFalse(app.buttons["pilot-start"].exists)
        screenshot(app, "first-visit")
        start.tapWhenStill()
        app.buttons["I found C"].tapWhenStill()
        screenshot(app, "first-lesson")
        app.buttons["I played it"].tapWhenStill()
        app.buttons["learn-tune"].tapWhenStill()
        XCTAssertTrue(app.buttons["song-settings"].waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(app.buttons["song-settings"].label.contains("1 to 16"))
        app.buttons["closeCover"].tapWhenStill()
        XCTAssertTrue(app.buttons["pilot-start"].waitForExistence(timeout: uiTimeout))
        screenshot(app, "chosen-piece")
        app.buttons["openSongbook"].tapWhenStill()
        XCTAssertTrue(element(app, "screen-songs").waitForExistence(timeout: uiTimeout))
    }

    /// After playing, close with Home, a drag on the header or a pull on the list.
    /// The open Songbook has one header, with the first song just beneath it.
    func testCloseTheSongbookAfterASong() {
        let app = launch(screen: nil)
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        XCTAssertTrue(app.buttons["openSongbook"].waitForExistence(timeout: uiTimeout))
        XCTAssertFalse(app.buttons["closeSongbook"].exists)
        for way in ["button", "header", "list"] {
            app.buttons["openSongbook"].tapWhenStill()
            if way == "button" {
                // Before the list was scrolled.
                XCTAssertTrue(app.buttons["closeSongbook"].waitForExistence(timeout: uiTimeout))
                sleep(1)
                assertFirstSongUnderSwitch(app, "opened", allowsScrolled: false)
            }
            openSong(app, "ode-to-joy")
            leaveSong(app)
            XCTAssertTrue(app.buttons["closeSongbook"].waitForExistence(timeout: uiTimeout))
            sleep(1)
            app.buttons["Games"].firstMatch.tapWhenStill()
            sleep(1)
            app.buttons["Songs"].firstMatch.tapWhenStill()
            sleep(1)
            assertFirstSongUnderSwitch(app, "back and switched", allowsScrolled: true)
            switch way {
            case "button":
                app.buttons["closeSongbook"].tapWhenStill()
            case "header":
                app.buttons["closeSongbook"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: bottom)
            default:
                // Back to the top of the list, then pulled down past it.
                for _ in 0..<3 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))) }
            }
            XCTAssertTrue(app.buttons["openSongbook"].waitForExistence(timeout: uiTimeout))
            sleep(1)
            XCTAssertFalse(app.buttons["closeSongbook"].exists)
        }
    }

    /// A finger that rests on the songbook’s Home button before it lifts closes the songbook too, as a quick tap does.
    func testCloseTheSongbookWithALongPress() {
        let app = launch(screen: nil)
        XCTAssertTrue(app.buttons["openSongbook"].waitForExistence(timeout: uiTimeout))
        app.buttons["openSongbook"].tapWhenStill()
        XCTAssertTrue(app.buttons["closeSongbook"].waitForExistence(timeout: uiTimeout))
        app.buttons["closeSongbook"].press(forDuration: 1)
        XCTAssertTrue(app.buttons["openSongbook"].waitForExistence(timeout: uiTimeout))
    }

    /// The songs start right under the songbook's switch, and the first song right under its heading: no second header and
    /// no empty band between them, and not hidden under the switch. Only the line that says what most of the songs need
    /// ("All 3 need ...") may stand between the heading and the first song, and it touches both.
    private func assertFirstSongUnderSwitch(_ app: XCUIApplication, _ state: String, allowsScrolled: Bool) {
        let switchBottom = element(app, "songbook-shelf").frame.maxY
        let looks = element(app, "songs-looks").frame
        let anySong = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'song-'")).firstMatch
        XCTAssertTrue(anySong.waitForExistence(timeout: uiTimeout), "\(state): songs in the list")
        let firstSong = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'song-'")).allElementsBoundByIndex
            .map { $0.frame.minY }.min() ?? .infinity
        if allowsScrolled {
            XCTAssertLessThan(min(looks.minY, firstSong) - switchBottom, 24, "\(state): the songs right under the switch")
        } else {
            XCTAssertLessThan(looks.minY - switchBottom, 24, "\(state): the songs right under the switch")
            XCTAssertGreaterThan(looks.minY - switchBottom, -4, "\(state): the songs not under the switch")
            let tip = app.buttons["songs-tip"].firstMatch
            if tip.exists, tip.frame.minY < firstSong {
                XCTAssertLessThan(tip.frame.minY - looks.maxY, 72, "\(state): the tip right under the heading")
                XCTAssertLessThan(firstSong - tip.frame.maxY, 24, "\(state): the first song right under the tip")
            } else {
                XCTAssertLessThan(firstSong - looks.maxY, 72, "\(state): the first song right under its heading")
            }
            XCTAssertGreaterThan(firstSong - looks.maxY, 0, "\(state): the first song below its heading")
        }
    }

    /// The songbook opens on what the learner can play, says what the next songs need, and lists all songs by stage and
    /// by title.
    func testFindSongsByWhatICanPlay() {
        let app = launch(withLearned: true)
        XCTAssertTrue(app.staticTexts["Ready to play"].waitForExistence(timeout: uiTimeout))
        screenshot(app, "songbook-for-you")
        // A song that needs a few things first says which, before it opens.
        let near = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'song-' AND label CONTAINS 'To learn: '")).firstMatch
        for _ in 0..<6 where !(near.exists && near.isHittable) { app.swipeUp() }
        XCTAssertTrue(near.label.contains("bars ready"), near.label)
        screenshot(app, "songbook-near")
        near.tapWhenStill()
        XCTAssertTrue(element(app, "screen-path-song").waitForExistence(timeout: uiTimeout))
        screenshot(app, "songbook-song-needs")
        app.navigationBars.buttons.firstMatch.tapWhenStill()

        let later = app.buttons["songs-later"]
        for _ in 0..<6 where !(later.exists && later.isHittable) { app.swipeUp() }
        later.tapWhenStill()
        XCTAssertEqual(element(app, "songs-stage").label, "The hand moves", "the learner's own stage")
        screenshot(app, "songbook-stage")
        element(app, "stage-8").tapWhenStill()
        XCTAssertTrue(app.staticTexts["Professional"].waitForExistence(timeout: uiTimeout))
        screenshot(app, "songbook-stage-8")

        app.buttons["songs-look-A to Z"].tapWhenStill()
        XCTAssertTrue(element(app, "song-au-clair-de-la-lune").waitForExistence(timeout: uiTimeout))
        screenshot(app, "songbook-a-to-z")
    }

    /// A stage of the path opens the songbook at that stage, and the path is gone.
    func testOpenTheSongsOfAStageFromThePath() {
        let app = launch(screen: "path")
        XCTAssertTrue(element(app, "screen-path").waitForExistence(timeout: uiTimeout))
        element(app, "stage-3").tapWhenStill()
        let songs = app.buttons["path-songbook"]
        for _ in 0..<8 where !(songs.exists && songs.isHittable) { app.swipeUp() }
        songs.tapWhenStill()
        XCTAssertTrue(element(app, "songs-stage").waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(element(app, "songs-stage").label, "The hand moves")
        XCTAssertTrue(element(app, "screen-path").waitForNonExistence(timeout: uiTimeout))
        screenshot(app, "songbook-from-path")
        app.buttons["closeSongbook"].tapWhenStill()
        XCTAssertTrue(app.buttons["openSongbook"].waitForExistence(timeout: uiTimeout))
    }

    func testEarlierDaysInProgress() {
        let app = launch(screen: nil, withHistory: true)
        app.buttons["home-progress"].tapWhenStill()
        let yesterday = element(app, "day-song:au-clair-de-la-lune")
        XCTAssertTrue(yesterday.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(yesterday.value as? String, "75%, below the goal of 80%")
        XCTAssertTrue(element(app, "day-game:chordSprint:0").exists)
        screenshot(app, "recent-days")
        app.buttons["Done"].tapWhenStill()
        XCTAssertTrue(app.buttons["home-path"].waitForExistence(timeout: uiTimeout))
    }

    func testLessonsAndBack() {
        let app = launch(screen: nil)
        app.buttons["home-path"].tapWhenStill()
        XCTAssertTrue(element(app, "screen-path").waitForExistence(timeout: uiTimeout))
        app.buttons["closeCover"].tapWhenStill()
        XCTAssertTrue(app.buttons["home-path"].waitForExistence(timeout: uiTimeout))
    }

    /// The path is open at the learner's stage. A thing of it is seen, tried on the keys, and offers its practice.
    func testLearnAThingOfThePath() {
        let app = launch(screen: nil)
        XCTAssertTrue(element(app, "home-path").waitForExistence(timeout: uiTimeout))
        element(app, "home-path").tapWhenStill()
        XCTAssertTrue(element(app, "screen-path").waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(element(app, "stage-1").value as? String, "0 of 16 things learned")
        screenshot(app, "path")

        // Another stage is one tap away, and so is the way back.
        element(app, "stage-3").tapWhenStill()
        XCTAssertTrue(app.staticTexts["The hand moves"].waitForExistence(timeout: uiTimeout))
        screenshot(app, "path-ahead")
        app.buttons["path-back"].tapWhenStill()
        XCTAssertTrue(app.staticTexts["First tunes"].waitForExistence(timeout: uiTimeout))

        let rhythm = element(app, "area-rhythm")
        for _ in 0..<4 where !(rhythm.exists && rhythm.isHittable) { app.swipeUp() }
        rhythm.tapWhenStill()
        let thing = element(app, "thing-quarters")
        XCTAssertTrue(thing.waitForExistence(timeout: uiTimeout))
        for _ in 0..<6 where !thing.isHittable { app.swipeUp() }
        thing.tapWhenStill()
        XCTAssertTrue(element(app, "screen-thing").waitForExistence(timeout: uiTimeout))
        screenshot(app, "thing")

        app.buttons["thing-main"].tapWhenStill()
        let main = app.buttons["thing-main"]
        let canTry = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Try it'"), object: main)
        XCTAssertEqual(XCTWaiter().wait(for: [canTry], timeout: 30), .completed, "heard once, then it is the learner's turn")
        main.tapWhenStill()
        XCTAssertTrue(app.buttons["thing-stop"].waitForExistence(timeout: uiTimeout))
        screenshot(app, "thing-try")
        // E E F G, G E, C.
        for midi in [64, 64, 65, 67, 67, 64, 60] { element(app, "key-\(midi)").tap() }
        let canPractise = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Practise it'"), object: main)
        XCTAssertEqual(XCTWaiter().wait(for: [canPractise], timeout: uiTimeout), .completed, "tried, then practised")
    }

    /// A song of the path says how far away it is, which bars need something new, and opens to play.
    func testSeeHowFarASongIs() {
        let app = launch(screen: "path")
        XCTAssertTrue(element(app, "screen-path").waitForExistence(timeout: uiTimeout))
        let song = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'path-song-'")).firstMatch
        for _ in 0..<8 where !(song.exists && song.isHittable) { app.swipeUp() }
        song.tapWhenStill()
        XCTAssertTrue(element(app, "screen-path-song").waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(element(app, "path-song-distance").label.contains("to learn"))
        XCTAssertTrue(element(app, "path-song-bars").label.contains("need something new"))
        screenshot(app, "path-song")
        let play = app.buttons["path-song-play"]
        for _ in 0..<4 where !play.isHittable { app.swipeUp() }
        play.tapWhenStill()
        XCTAssertTrue(element(app, "screen-songPractice").waitForExistence(timeout: uiTimeout))
    }

    /// The first lesson offers setup. A silent piano gets help and another choice.
    func testOnboarding() {
        let app = launch(screen: nil, withOnboarding: true)
        app.buttons["start-lesson"].tapWhenStill()
        XCTAssertTrue(element(app, "instrument-usb").waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(app.buttons["start-lesson"].waitForNonExistence(timeout: uiTimeout))
        XCTAssertTrue(app.buttons["openSongbook"].waitForNonExistence(timeout: uiTimeout))
        screenshot(app, "onboarding-instrument")
        element(app, "instrument-usb").tapWhenStill()
        XCTAssertTrue(element(app, "soundCheck-help").waitForExistence(timeout: uiTimeout), "no key played, so it offers help")
        screenshot(app, "onboarding-help")
        app.buttons["soundCheck-change"].tapWhenStill()

        XCTAssertTrue(element(app, "instrument-screen").waitForExistence(timeout: uiTimeout))
        element(app, "instrument-screen").tapWhenStill()
        XCTAssertTrue(element(app, "key-64").waitForExistence(timeout: uiTimeout))
        XCTAssertFalse(app.buttons["soundCheck-continue"].exists)
        element(app, "key-64").tap()
        XCTAssertTrue(app.buttons["soundCheck-continue"].waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(element(app, "onboarding-title").label, "I hear you")
        XCTAssertTrue(element(app, "soundCheck-status").label.hasPrefix("That was E."))
        screenshot(app, "onboarding-heard")
        app.buttons["soundCheck-continue"].tapWhenStill()
        XCTAssertTrue(app.staticTexts["Find middle C"].waitForExistence(timeout: uiTimeout))
        app.buttons["closeCover"].tapWhenStill()
        XCTAssertTrue(app.buttons["start-lesson"].waitForExistence(timeout: uiTimeout))
    }

    func testSkipTheOnboarding() {
        let app = launch(screen: nil, withOnboarding: true)
        app.buttons["start-lesson"].tapWhenStill()
        XCTAssertTrue(app.buttons["onboarding-skip"].waitForExistence(timeout: uiTimeout))
        app.buttons["onboarding-skip"].tapWhenStill()
        XCTAssertTrue(app.staticTexts["Find middle C"].waitForExistence(timeout: uiTimeout))
        app.buttons["closeCover"].tapWhenStill()
        XCTAssertTrue(app.buttons["start-lesson"].waitForExistence(timeout: uiTimeout))
    }

    /// Most tests start in the songbook. `screen: nil` starts on home.
    private func launch(withImportedSong: Bool = false, screen: String? = "songs", withHistory: Bool = false, withOnboarding: Bool = false, withLearned: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + (withImportedSong ? ["-withImportedSong"] : []) + (withHistory ? ["-withHistory"] : [])
            + (withOnboarding ? ["-withOnboarding"] : []) + (withLearned ? ["-withLearned"] : [])
            + (screen.map { ["-screen", $0] } ?? [])
        app.launch()
        if screen == "songs" {
            // The songbook shows its frame first and the songs a moment later.
            let song = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'song-'")).firstMatch
            XCTAssertTrue(song.waitForExistence(timeout: uiTimeout))
        }
        return app
    }

    /// The warning from another song: shown before the first note, once, and gone when closed or when playing starts.
    func testWarnsAboutAWideLeftHand() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-withWideLeftHistory", "-screen", "songs", "-AppleLanguages", "(en)"]
        app.launch()
        openSong(app, "gymnopedie-3")
        let message = app.staticTexts["place-warning-message"]
        XCTAssertTrue(message.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(message.label, "Bar 1: the left hand travels far. This may be tricky, as in Gymnopédie No. 1.")
        screenshot(app, "song-warning")
        app.buttons["place-warning-close"].tapWhenStill()
        XCTAssertTrue(message.waitForNonExistence(timeout: uiTimeout))
        leaveSong(app)
        openSong(app, "gymnopedie-3")
        XCTAssertFalse(message.exists, "once for each song")

        // Fresh again: playing closes it.
        app.terminate()
        app.launch()
        openSong(app, "gymnopedie-3")
        XCTAssertTrue(message.waitForExistence(timeout: uiTimeout))
        app.buttons["song-screenKeys"].tapWhenStill()
        element(app, "key-60").tap()
        XCTAssertTrue(message.waitForNonExistence(timeout: uiTimeout))
    }

    /// Opens a song from the list of all songs and plays it, also when there are things to learn first.
    /// Right after launch on a freshly booted simulator, a first tap on a row was once lost.
    /// So wait until the row can be tapped, and tap once more if nothing opens.
    private func openSong(_ app: XCUIApplication, _ id: String) {
        XCTAssertTrue(element(app, "screen-songs").waitForExistence(timeout: uiTimeout))
        let titles = app.buttons["songs-look-A to Z"]
        if titles.exists, titles.isHittable { titles.tapWhenStill() }
        let row = element(app, "song-\(id)")
        // The list is by title, so the song may be below the fold.
        for _ in 0..<16 where !(row.exists && row.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        }
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [hittable], timeout: uiTimeout), .completed)
        row.tapWhenStill()
        if !element(app, "screen-path-song").waitForExistence(timeout: 5), row.isHittable {
            XCTContext.runActivity(named: "Nothing opened, tap \(id) again") { _ in row.tapWhenStill() }
        }
        let play = app.buttons["path-song-play"]
        XCTAssertTrue(element(app, "screen-path-song").waitForExistence(timeout: uiTimeout))
        for _ in 0..<8 where !(play.exists && play.isHittable) { app.swipeUp() }
        play.tapWhenStill()
        XCTAssertTrue(element(app, "screen-songPractice").waitForExistence(timeout: uiTimeout))
        waitUntilScreenIsStill()
    }

    /// From a song opened by `openSong` back to the list of songs.
    private func leaveSong(_ app: XCUIApplication) {
        app.buttons["closeCover"].tapWhenStill()
        XCTAssertTrue(element(app, "screen-songPractice").waitForNonExistence(timeout: uiTimeout))
        app.navigationBars.buttons.firstMatch.tapWhenStill()
        XCTAssertTrue(element(app, "screen-path-song").waitForNonExistence(timeout: uiTimeout))
    }

    private func showImports(_ app: XCUIApplication) {
        app.buttons["songs-startSearch"].tapWhenStill()
        XCTAssertTrue(app.buttons["songs-imports"].waitForExistence(timeout: uiTimeout))
        app.buttons["songs-imports"].tapWhenStill()
    }

    private func openSettings(_ app: XCUIApplication) {
        app.buttons["song-settings"].tap()
        XCTAssertTrue(element(app, "screen-songSettings").waitForExistence(timeout: uiTimeout))
        waitUntilScreenIsStill()
    }

    private func closeSettings(_ app: XCUIApplication) {
        app.buttons["songSettings-done"].tapWhenStill()
        XCTAssertTrue(element(app, "screen-songSettings").waitForNonExistence(timeout: uiTimeout))
        waitUntilScreenIsStill()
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
