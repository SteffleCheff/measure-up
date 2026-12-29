import Foundation
import Testing
@testable import MeasureUp

struct PhraseEditsTests {
    /// Four bars of invented quarter notes in 4/4. A chord on beat 4, and the note on beat 7 is tied over into bar 3.
    private func song(edits: [PhraseEdit]? = nil) -> Score {
        var events = (0..<16).filter { $0 != 4 && $0 != 8 }.map {
            ScoreEvent(start: Double($0), beats: 1, midi: [60 + $0 % 5], hand: .right, finger: nil)
        }
        events.append(ScoreEvent(start: 4, beats: 1, midi: [60, 64, 67], hand: .right, finger: nil))
        events.append(ScoreEvent(start: 4, beats: 1, midi: [48], hand: .left, finger: nil))
        events.append(ScoreEvent(start: 8, beats: 1, midi: [62], hand: .right, finger: nil, tie: true))
        var score = Score(id: "invented", title: "Invented", composer: "", arranger: nil, source: "", key: "C", timeSignature: [4, 4], tempo: 100,
                          events: events)
        score.phrases = [PhraseStart(beat: 0, isSure: true), PhraseStart(beat: 9, isSure: false)]
        score.phraseEdits = edits
        return score
    }

    private func beats(_ editor: PhraseEditor) -> [Double] { editor.starts.map(\.beat) }

    @Test func aChordIsOneStepAndTiedNotesAreSkipped() {
        let editor = PhraseEditor(score: song())
        #expect(editor.onsets == [0, 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 14, 15])
    }

    @Test func aStartMovesAcrossABarLine() {
        var editor = PhraseEditor(score: song())
        let start = editor.starts[1]
        let places = editor.places(moving: start)
        let earlier = places.last { $0 < start.beat }!
        #expect(earlier == 7)
        editor.set(start, to: earlier)
        #expect(beats(editor) == [0, 7])
        #expect(editor.starts[1] == PhraseEditor.Start(beat: 7, isSure: true, isYours: true, suggested: 9))
        #expect(song().location(ofBeat: earlier) == "Bar 2, beat 4")
    }

    @Test func confirmingMakesAStartYours() {
        var editor = PhraseEditor(score: song())
        editor.set(editor.starts[1], to: 9)
        #expect(editor.starts[1] == PhraseEditor.Start(beat: 9, isSure: true, isYours: true, suggested: 9))
    }

    @Test func addedAndRemovedStarts() {
        var editor = PhraseEditor(score: song())
        editor.add(at: 4)
        #expect(beats(editor) == [0, 4, 9])
        editor.remove(editor.starts[2])
        #expect(beats(editor) == [0, 4])
        editor.remove(editor.starts[1])
        #expect(beats(editor) == [0])
        // Added on a removed suggestion, it is that start again.
        editor.add(at: 9)
        #expect(editor.starts[1] == PhraseEditor.Start(beat: 9, isSure: true, isYours: true, suggested: 9))
        #expect(editor.edits.filter { $0.suggested == 9 } == [PhraseEdit(suggested: 9, beat: 9)])
    }

    @Test func noStartIsThereTwice() {
        var editor = PhraseEditor(score: song())
        editor.add(at: 9)
        editor.add(at: 0)
        #expect(beats(editor) == [0, 9])
        #expect(!editor.canUndo)
        #expect(!editor.places(moving: editor.starts[1]).contains(0))
    }

    @Test func theFirstNoteStaysAStart() {
        let editor = PhraseEditor(score: song())
        #expect(!editor.places().contains(0))
        #expect(!editor.places(moving: editor.starts[1]).contains(0))
    }

    @Test func restoreOneAndAll() {
        var editor = PhraseEditor(score: song())
        editor.set(editor.starts[1], to: 12)
        editor.add(at: 4)
        editor.restore(editor.starts[2])
        #expect(beats(editor) == [0, 4, 9])
        #expect(editor.starts[2].isYours == false)
        editor.remove(editor.starts[2])
        editor.restoreAll()
        #expect(beats(editor) == [0, 9])
        #expect(!editor.canRestoreAll)
    }

    @Test func noRestoreOntoAnotherStart() {
        var editor = PhraseEditor(score: song())
        editor.set(editor.starts[1], to: 12)
        editor.add(at: 9)
        #expect(!editor.canRestore(editor.starts[2]))
    }

    @Test func undoAlsoUndoesAReset() {
        var editor = PhraseEditor(score: song())
        editor.set(editor.starts[1], to: 12)
        editor.add(at: 4)
        let edited = beats(editor)
        editor.restoreAll()
        editor.undo()
        #expect(beats(editor) == edited)
        editor.undo()
        editor.undo()
        #expect(beats(editor) == [0, 9])
        #expect(!editor.canUndo)
    }

    @Test func ownEditsStayWhenTheSuggestionsChange() {
        var editor = PhraseEditor(score: song())
        editor.set(editor.starts[1], to: 10)
        editor.add(at: 4)
        var later = song(edits: editor.edits)
        later.phrases = [PhraseStart(beat: 0, isSure: true), PhraseStart(beat: 4, isSure: false), PhraseStart(beat: 13, isSure: false)]
        #expect(later.finalPhraseStarts() == [
            PhraseStart(beat: 0, isSure: true), PhraseStart(beat: 4, isSure: true), PhraseStart(beat: 10, isSure: true), PhraseStart(beat: 13, isSure: false)
        ])
    }

    @Test(arguments: [false, true])
    func aRemovedStartStaysRemovedWhenItIsSuggestedLater(moved: Bool) {
        var editor = PhraseEditor(score: song())
        if moved { editor.set(editor.starts[1], to: 4) } else { editor.add(at: 4) }
        editor.remove(editor.starts[1])
        var later = song(edits: editor.edits)
        later.phrases = [PhraseStart(beat: 0, isSure: true), PhraseStart(beat: 4, isSure: false), PhraseStart(beat: 13, isSure: false)]
        #expect(later.finalPhraseStarts().map(\.beat) == [0, 13])
    }

    @Test func savingReplacesTheFileInOneStep() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "invented.json")
        func fileNumber() throws -> Int? { try FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? Int }
        try AppEnvironment.write(song(), to: folder)
        let first = try fileNumber()
        // A write in place keeps the file, so an interrupted one would leave half of it.
        try AppEnvironment.write(song(edits: [PhraseEdit(suggested: nil, beat: 4)]), to: folder)
        #expect(try fileNumber() != first)
    }

    /// The edits are in the file of the song, so they come back after a restart and go when the file is removed.
    @Test func editsAreSavedWithTheSong() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let edited = song(edits: [PhraseEdit(suggested: 9, beat: nil), PhraseEdit(suggested: nil, beat: 4)])
        try JSONEncoder().encode(edited).write(to: folder.appending(path: "invented.json"))
        var library = SongLibrary()
        library.addImported(from: folder)
        #expect(library.songs.first?.finalPhraseStarts().map(\.beat) == [0, 4])
    }
}
