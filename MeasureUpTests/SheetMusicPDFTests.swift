import CoreGraphics
import Foundation
import Testing
@testable import MeasureUp

struct SheetMusicPDFTests {
    let black = "\u{E0A4}", half = "\u{E0A3}", whole = "\u{E0A2}"

    /// The one song of a PDF. A test with one song fails if the importer splits it.
    func score(_ pages: String...) throws -> Score {
        let songs = try songs(pages)
        #expect(songs.count == 1)
        return try songs[0].mapError(\.error).get()
    }

    /// The songs of a PDF with one page per string.
    func songs(_ pages: [String]) throws -> [Result<Score, SheetMusicPDF.UnreadSong>] {
        let documents = pages.map { TestPDF.document($0) }
        return try SheetMusicPDF.songs(from: documents.map { PDFPageContent.read($0.page(at: 1)!) }, id: "test", source: "test")
    }

    /// Each song as "title" or "title: why it failed".
    func titles(_ pages: String...) throws -> [String] {
        try titles(songs(pages))
    }

    func titles(_ songs: [Result<Score, SheetMusicPDF.UnreadSong>]) -> [String] {
        songs.map { song in
            switch song {
            case .success(let score): score.title
            case .failure(let unread): "\(unread.title): \(unread.error.localizedDescription)"
            }
        }
    }

    /// A song of one 4/4 bar on a treble staff from `bottom` to `bottom + 20`, with its title above and lyrics below.
    /// Without a time signature it is the next line of the song above.
    func song(_ title: String, bottom: Double, titleSize: Double = 18, quarters: Int = 4, timeSignature: String? = "\u{E084}") -> String {
        TestPDF.text(title, 200, bottom + 50, size: titleSize) + TestPDF.text("la la la la", 110, bottom - 12)
            + TestPDF.staff(bottom: bottom) + TestPDF.glyph("\u{E050}", 55, bottom + 5)
            + (timeSignature.map { TestPDF.glyph($0, 90, bottom + 15) + TestPDF.glyph("\u{E084}", 90, bottom + 5) } ?? "")
            + (0..<quarters).map { TestPDF.note(black, 110 + Double($0) * 20, bottom + 5) }.joined()
            + TestPDF.line(110 + Double(quarters) * 20, bottom, 110 + Double(quarters) * 20, bottom + 20)
    }

    func events(_ score: Score, _ hand: ScoreEvent.Hand) -> [String] {
        score.events.filter { $0.hand == hand }.map { "\($0.start) \($0.beats) \($0.midi)" + ($0.isTied ? " tie" : "") }
    }

    /// G major, 4/4. A pickup, a full bar, and a last bar that completes the pickup. The staff runs from y 700 to 720.
    var leadSheet: String {
        TestPDF.text("Test Song", 200, 780, size: 18) + TestPDF.text("= 100", 60, 740)
            + TestPDF.staff(bottom: 700) + TestPDF.glyph("\u{E050}", 55, 705) + TestPDF.glyph("\u{E262}", 75, 720)
            + TestPDF.glyph("\u{E084}", 90, 715) + TestPDF.glyph("\u{E084}", 90, 705)
            // Pickup: D4.
            + TestPDF.note(black, 110, 697.5) + TestPDF.line(130, 700, 130, 720)
            // G4 G4 beamed, A4 dotted, B4 with a flag, a quarter rest.
            + TestPDF.text("G", 140, 730) + TestPDF.note(black, 140, 705, stemTo: 722) + TestPDF.note(black, 160, 705, stemTo: 722)
            + "145.9 719.5 m 165.9 719.5 l 165.9 722 l 145.9 722 l f\n"
            + TestPDF.note(black, 180, 707.5) + TestPDF.glyph("\u{E1E7}", 188, 707.5)
            + TestPDF.note(black, 205, 710, stemTo: 727.5) + TestPDF.glyph("\u{E240}", 210.9, 727.5)
            + TestPDF.glyph("\u{E4E5}", 225, 710) + TestPDF.line(245, 700, 245, 720)
            // Bb4 with its flat, B4 that keeps the flat, F#4 from the key, tied over the bar line.
            + TestPDF.text("D7", 255, 730) + TestPDF.glyph("\u{E260}", 252, 710) + TestPDF.note(black, 260, 710) + TestPDF.note(black, 280, 710)
            + TestPDF.note(half, 300, 702.5) + "308 700 m 315 696 335 696 352 700 c 335 697 315 697 308 700 c f\n"
            + TestPDF.line(340, 700, 340, 720)
            + TestPDF.note(black, 350, 702.5) + TestPDF.glyph("\u{E4E5}", 370, 710) + TestPDF.note(black, 390, 705)
            + TestPDF.line(420, 700, 420, 720)
    }

    @Test func readsALeadSheet() throws {
        let score = try score(leadSheet)
        #expect(score.title == "Test Song")
        #expect(score.key == "G")
        #expect(score.timeSignature == [4, 4])
        #expect(score.tempo == 100)
        #expect(score.guessedTempo == nil, "the tempo is printed")
        #expect(score.generatedLeftHand == true)
        #expect(!SongAnalysis(score: score).handsTogether, "the left hand the app wrote does not count")
        #expect(score.chords == [ScoreChord(start: 4, name: "G"), ScoreChord(start: 8, name: "D7")])
        #expect(events(score, .right) == [
            "3.0 1.0 [62]",
            "4.0 0.5 [67]", "4.5 0.5 [67]", "5.0 1.5 [69]", "6.5 0.5 [71]",
            "8.0 1.0 [70]", "9.0 1.0 [70]", "10.0 2.0 [66]",
            "12.0 1.0 [66] tie", "14.0 1.0 [67]",
        ])
        #expect(events(score, .left) == [
            "4.0 0.5 [43]", "4.5 0.5 [50]", "5.0 0.5 [55]", "5.5 0.5 [50]", "6.0 0.5 [43]", "6.5 0.5 [50]", "7.0 0.5 [55]", "7.5 0.5 [50]",
            "8.0 4.0 [50, 57, 62]", "12.0 3.0 [50, 57, 62] tie",
        ])
    }

    /// A treble staff in 4/4 with its bar line at x 240.
    var fourFour: String {
        TestPDF.staff(bottom: 700) + TestPDF.glyph("\u{E050}", 55, 705)
            + TestPDF.glyph("\u{E084}", 90, 715) + TestPDF.glyph("\u{E084}", 90, 705) + TestPDF.line(240, 700, 240, 720)
    }

    /// A tie curve under the heads at height `y`.
    func tieCurve(from x1: Double, to x2: Double, _ y: Double) -> String {
        "\(x1) \(y - 2) m \(x1 + 1) \(y - 5) \(x2 - 1) \(y - 5) \(x2) \(y - 2) c f\n"
    }

    @Test func theTopHeadOfAWideChordKeepsItsStemWhenTheNextNoteIsClose() throws {
        // Two octaves E4 E5 close together, then a half note.
        let chord = { (x: Double, stem: Double) in
            TestPDF.glyph(black, x, 700) + TestPDF.glyph(black, x, 717.5) + TestPDF.line(stem, 700, stem, 732.5)
        }
        let score = try score(fourFour + chord(110, 116.3) + chord(117.8, 124.1) + TestPDF.note(half, 170, 705))
        #expect(events(score, .right) == ["0.0 1.0 [64, 76]", "1.0 1.0 [64, 76]", "2.0 2.0 [67]"])
    }

    @Test func aHeldNoteInAChordWithANewOneIsNotAskedForAgain() throws {
        // A half note F4 tied to a chord F4 C5.
        let chord = TestPDF.note(half, 170, 702.5) + TestPDF.glyph(half, 170, 712.5)
        let score = try score(fourFour + TestPDF.note(half, 110, 702.5) + tieCurve(from: 117, to: 168, 702.5) + chord)
        #expect(events(score, .right) == ["0.0 2.0 [65]", "2.0 2.0 [72]", "2.0 2.0 [65] tie"])
    }

    @Test func aTieShorterThanAStaffSpaceHolds() throws {
        // Only the start of the tie is drawn, as at the end of a line.
        let score = try score(fourFour + TestPDF.note(half, 110, 702.5) + tieCurve(from: 117, to: 121, 702.5) + TestPDF.note(half, 170, 702.5))
        #expect(events(score, .right) == ["0.0 2.0 [65]", "2.0 2.0 [65] tie"])
    }

    @Test func aChordWithASecondTiesBothNotesFromAfterTheDots() throws {
        // A dotted half A4 B4, the B4 drawn beside the stem with the dots after it, tied to a quarter.
        let chord = { (head: String, x: Double) in
            TestPDF.note(head, x, 707.5) + TestPDF.glyph(head, x + 5.9, 710)
        }
        let dots = TestPDF.glyph("\u{E1E7}", 123, 707.5) + TestPDF.glyph("\u{E1E7}", 123, 712.5)
        let ties = tieCurve(from: 126, to: 168, 707.5) + tieCurve(from: 126, to: 168, 716)
        let score = try score(fourFour + chord(half, 110) + dots + ties + chord(black, 170))
        #expect(events(score, .right) == ["0.0 3.0 [69, 71]", "3.0 1.0 [69, 71] tie"])
    }

    @Test func aDotPastTheOtherVoiceCountsWhereTheVoiceGoesOnAfterIt() throws {
        // Above, a dotted half B4 and a quarter. Below, beside the half note: two dotted quarters A4 and two eighths. The
        // eighths of the bass make the bar full, with or without the dot.
        let down = { (head: String, x: Double) in TestPDF.glyph(head, x, 707.5) + TestPDF.line(x, 707.5, x, 690) }
        let dots = TestPDF.glyph("\u{E1E7}", 124, 712.5) + TestPDF.glyph("\u{E1E7}", 124, 707.5) + TestPDF.glyph("\u{E1E7}", 163, 707.5)
        let lower = down(black, 115.5) + down(black, 155) + down(black, 205.5) + down(black, 220) + TestPDF.beams(1, from: 205.5, to: 220, y: 692.5)
        let bass = TestPDF.staff(bottom: 640) + TestPDF.line(50, 640, 50, 720) + TestPDF.glyph("\u{E062}", 55, 655)
            + TestPDF.glyph("\u{E084}", 90, 655) + TestPDF.glyph("\u{E084}", 90, 645) + TestPDF.line(240, 640, 240, 660)
            + stride(from: 110.0, to: 230, by: 15).map { TestPDF.note(black, $0, 645) + TestPDF.beams(1, from: $0 + 5.4, to: $0 + 6.4, y: 662.5) }.joined()
        let score = try score(fourFour + bass + TestPDF.note(half, 110, 710) + TestPDF.note(black, 200, 710) + lower + dots)
        #expect(events(score, .right).filter { $0.hasSuffix("[71]") } == ["0.0 3.0 [71]", "3.0 1.0 [71]"])
    }

    @Test func aDotPastTheOtherVoiceStaysThereWhenTheVoiceGoesOnEarlier() throws {
        // Above, a half note C5 tied to an eighth, an eighth and a quarter. Below, beside the half note, a dotted half B4
        // with its dot in the space above, and a quarter. The quarter above starts where the dot would end.
        let up = { (x: Double) in TestPDF.note(black, x, 712.5) + TestPDF.beams(1, from: x + 5.4, to: x + 6.4, y: 730) }
        let lower = TestPDF.glyph(half, 115.5, 710) + TestPDF.line(115.5, 710, 115.5, 692.5) + TestPDF.glyph("\u{E1E7}", 124, 712.5)
            + TestPDF.glyph(black, 205.5, 710) + TestPDF.line(205.5, 710, 205.5, 692.5)
        let score = try score(fourFour + TestPDF.note(half, 110, 712.5) + up(170) + up(185) + TestPDF.note(black, 200, 712.5)
            + lower + tieCurve(from: 117, to: 168, 712.5))
        #expect(events(score, .right).filter { $0.contains("[72]") }
            == ["0.0 2.0 [72]", "2.0 0.5 [72] tie", "2.5 0.5 [72]", "3.0 1.0 [72]"])
    }

    @Test func aDotPastAQuarterStaysWithTheOtherVoice() throws {
        // Above, a quarter C5 tied to an eighth, an eighth and a half note. Below, beside the quarter, a dotted quarter
        // B4, an eighth and a half note.
        let up = { (x: Double) in TestPDF.note(black, x, 712.5) + TestPDF.beams(1, from: x + 5.4, to: x + 6.4, y: 730) }
        let lower = TestPDF.glyph(black, 115.5, 710) + TestPDF.line(115.5, 710, 115.5, 692.5) + TestPDF.glyph("\u{E1E7}", 124, 712.5)
            + TestPDF.glyph(black, 176, 710) + TestPDF.line(176, 710, 176, 692.5) + TestPDF.beams(1, from: 175.5, to: 176.5, y: 692.5)
            + TestPDF.glyph(half, 203, 710) + TestPDF.line(203, 710, 203, 692.5)
        let score = try score(fourFour + TestPDF.note(black, 110, 712.5) + up(150) + up(170) + TestPDF.note(half, 197, 712.5)
            + lower + tieCurve(from: 117, to: 149, 712.5))
        #expect(events(score, .right).filter { $0.contains("[72]") }
            == ["0.0 1.0 [72]", "1.0 0.5 [72] tie", "1.5 0.5 [72]", "2.0 2.0 [72]"])
    }

    @Test func readsTwoStavesAsTwoHands() throws {
        // Treble from 700 to 720, bass from 640 to 660, joined by the line at the start of the system.
        let grandStaff = TestPDF.staff(bottom: 700) + TestPDF.staff(bottom: 640) + TestPDF.line(50, 640, 50, 720)
            + TestPDF.glyph("\u{E050}", 55, 705) + TestPDF.glyph("\u{E062}", 55, 655)
            + TestPDF.glyph("\u{E084}", 90, 715) + TestPDF.glyph("\u{E084}", 90, 705)
            + TestPDF.glyph("\u{E084}", 90, 655) + TestPDF.glyph("\u{E084}", 90, 645)
            + TestPDF.glyph(whole, 110, 712.5) + TestPDF.note(half, 110, 647.5) + TestPDF.note(half, 140, 640)
            + TestPDF.line(200, 640, 200, 720)
        let score = try score(grandStaff)
        #expect(score.title == "Imported song")
        #expect(events(score, .right) == ["0.0 4.0 [72]"])
        #expect(events(score, .left) == ["0.0 2.0 [48]", "2.0 2.0 [43]"])
        #expect(score.guessedTempo == true, "no tempo is printed")
        #expect(score.generatedLeftHand == nil)
        #expect(SongAnalysis(score: score).handsTogether)
    }

    @Test func aChordWithASecondOnAStemDownLinesUpWithTheOtherStaff() throws {
        // The bass chord B2 C3 has its stem going down from x 150: B2 right of it, C3 a head width left of it.
        let grandStaff = TestPDF.staff(bottom: 700) + TestPDF.staff(bottom: 640) + TestPDF.line(50, 640, 50, 720)
            + TestPDF.glyph("\u{E050}", 55, 705) + TestPDF.glyph("\u{E062}", 55, 655)
            + TestPDF.glyph("\u{E084}", 90, 715) + TestPDF.glyph("\u{E084}", 90, 705)
            + TestPDF.glyph("\u{E084}", 90, 655) + TestPDF.glyph("\u{E084}", 90, 645)
            + [110, 150, 190, 230].map { TestPDF.note(black, $0, 705) }.joined()
            + [110, 190, 230].map { TestPDF.note(black, $0, 640) }.joined()
            + TestPDF.glyph(black, 150, 645) + TestPDF.glyph(black, 144.1, 647.5) + TestPDF.line(150, 647.5, 150, 627.5)
            + TestPDF.line(270, 640, 270, 720)
        let score = try score(grandStaff)
        #expect(events(score, .right) == ["0.0 1.0 [67]", "1.0 1.0 [67]", "2.0 1.0 [67]", "3.0 1.0 [67]"])
        #expect(events(score, .left) == ["0.0 1.0 [43]", "1.0 1.0 [47, 48]", "2.0 1.0 [43]", "3.0 1.0 [43]"])
    }

    @Test func twoVoicesASecondApartOrCrossingStartTogether() throws {
        let note = { (x: CGFloat, beats: Double, diatonics: [Int], isStemUp: Bool) in
            SheetMusicPDF.Item(staff: 0, x: x, beats: beats, notes: diatonics.map { .init(midi: 0, diatonic: $0) }, isStemUp: isStemUp)
        }
        // An eighth E4 and, drawn a head width to its right, a quarter D4 in the other voice.
        let second = [note(100, 0.5, [30], true), note(105.3, 1, [29], false), note(125, 0.5, [31], true)]
        #expect(try #require(SheetMusicPDF.onsets(of: second, barLength: 4, gap: 4.25)).0 == [0, 0, 0.5])
        // A D4 that crosses the chord G3 G4 of the other voice, drawn left of it.
        let crossing = [note(100, 0.5, [29], false), note(105, 1.5, [25, 32], true)]
        #expect(try #require(SheetMusicPDF.onsets(of: crossing, barLength: 4, gap: 4.25)).0 == [0, 0])
        // Eighths of one voice can stand as close.
        let oneVoice = [note(100, 0.5, [29], true), note(107, 0.5, [30], true)]
        #expect(try #require(SheetMusicPDF.onsets(of: oneVoice, barLength: 4, gap: 4.25)).0 == [0, 0.5])
    }

    @Test func spacingPlacesANoteAfterARestTheEngraverHid() throws {
        let item = { (staff: Int, x: CGFloat, beats: Double, diatonics: [Int], isStemUp: Bool?) in
            SheetMusicPDF.Item(staff: staff, x: x, beats: beats, notes: diatonics.map { .init(midi: 0, diatonic: $0) }, isStemUp: isStemUp)
        }
        // A treble voice of two eighths and a quarter starts on beat 2 without a rest before it, and ends without one on beat 4.
        let bar = [
            item(0, 103, 3, [31], true), item(1, 103, 0.5, [], nil), item(1, 103, 3, [18], false),
            item(1, 114, 1.5, [24], true),
            item(0, 124, 0.5, [28], false), item(0, 136, 0.5, [25, 28], false),
            item(0, 152, 1, [25, 28], false), item(1, 152, 2, [24], true),
            item(0, 166, 1, [28], true), item(1, 166, 1, [18], false),
        ]
        #expect(try #require(SheetMusicPDF.onsets(of: bar, barLength: 4, gap: 4.25)).1 == 5)
        let reading = try #require(SheetMusicPDF.onsets(of: bar, barLength: 4, gap: 4.25, byDistance: true))
        #expect(reading.0 == [0, 0, 0, 0.5, 1, 1.5, 2, 2, 3, 3])
        #expect(reading.1 == 4)
    }

    /// A treble staff from 700 to 720 with a clef and 4/4.
    var trebleIn4: String {
        TestPDF.staff(bottom: 700) + TestPDF.glyph("\u{E050}", 55, 705) + TestPDF.glyph("\u{E084}", 90, 715) + TestPDF.glyph("\u{E084}", 90, 705)
    }

    @Test func readsABarAgainWhenCrowdedNotesMakeItTooLong() throws {
        // The first treble note stands 1.4 spaces right of the bass note it starts with.
        let grandStaff = trebleIn4 + TestPDF.staff(bottom: 640) + TestPDF.line(50, 640, 50, 720)
            + TestPDF.glyph("\u{E062}", 55, 655) + TestPDF.glyph("\u{E084}", 90, 655) + TestPDF.glyph("\u{E084}", 90, 645)
            + [117, 150, 190, 230].map { TestPDF.note(black, $0, 705) }.joined()
            + [110, 150, 190, 230].map { TestPDF.note(black, $0, 640) }.joined()
            + TestPDF.line(270, 640, 270, 720)
        let score = try score(grandStaff)
        #expect(events(score, .right) == ["0.0 1.0 [67]", "1.0 1.0 [67]", "2.0 1.0 [67]", "3.0 1.0 [67]"])
    }

    @Test func aRestUnderANoteheadIsNoRest() throws {
        let music = trebleIn4 + TestPDF.note(black, 110, 705) + TestPDF.note(half, 130, 705) + TestPDF.glyph("\u{E4E5}", 130, 706)
            + TestPDF.note(black, 170, 705) + TestPDF.line(190, 700, 190, 720)
        #expect(events(try score(music), .right) == ["0.0 1.0 [67]", "1.0 2.0 [67]", "3.0 1.0 [67]"])
    }

    @Test func aHeadOfTwoVoicesGoesOnTheStemOfEach() throws {
        // G4 drawn twice: an eighth with its stem up and a flag, and a quarter with its stem down.
        let music = trebleIn4 + TestPDF.glyph(black, 110, 705) + TestPDF.glyph(black, 110, 705)
            + TestPDF.line(115.9, 705, 115.9, 722.5) + TestPDF.glyph("\u{E240}", 115.9, 722.5) + TestPDF.line(110, 705, 110, 687.5)
            + TestPDF.line(190, 700, 190, 720)
        let content = PDFPageContent.read(TestPDF.document(music).page(at: 1)!)
        var clefs: [Int] = []
        let system = try SheetMusicPDF.SystemMusic(staves: SheetMusicPDF.PageMusic(content).systems[0], page: content,
                                                     words: SheetMusicPDF.PageMusic.words(in: content), clefs: &clefs)
        #expect(system.bars[0].map { "\($0.beats!) \($0.notes.map(\.midi))" }.sorted() == ["0.5 [67]", "1.0 [67]"])
    }

    /// The start of a 4/4 staff with its clef.
    func opening(bottom: Double, bass: Bool = false) -> String {
        TestPDF.staff(bottom: bottom) + TestPDF.glyph(bass ? "\u{E062}" : "\u{E050}", 55, bottom + (bass ? 15 : 5))
            + TestPDF.glyph("\u{E084}", 90, bottom + 15) + TestPDF.glyph("\u{E084}", 90, bottom + 5) + TestPDF.line(300, bottom, 300, bottom + 20)
    }

    /// Notes G4 from `x` on under one beam or more, with a number over the beam.
    func group(_ xs: [Double], bottom: Double = 700, beams: Int = 1, number: String? = nil, italic: Bool = true) -> String {
        let middle = (xs.first! + xs.last!) / 2 + 3
        return xs.map { TestPDF.note(black, $0, bottom + 5, stemTo: bottom + 28) }.joined()
            + TestPDF.beams(beams, from: xs.first! + 5.9, to: xs.last! + 5.9, y: bottom + 28)
            + (number.map { TestPDF.text($0, middle - 3, bottom + 32, italic: italic) } ?? "")
    }

    @Test(arguments: [true, false]) func readsATripletByItsNumber(italic: Bool) throws {
        let score = try score(opening(bottom: 700) + group([110, 125, 140], number: "3", italic: italic)
            + [160, 190, 220].map { TestPDF.note(black, $0, 705) }.joined())
        #expect(score.events.map(\.start) == [0, 1.0 / 3, 2.0 / 3, 1, 2, 3].map(BeatGrid.snap))
        #expect(score.events.map { $0.written.tuplet?.first } == [3, 3, 3, nil, nil, nil])
    }

    @Test func aFingerNumberOverAFullBarIsNoTriplet() throws {
        let score = try score(opening(bottom: 700) + group([110, 125, 140, 155], number: nil) + TestPDF.text("3", 125, 732)
            + [175, 205].map { TestPDF.note(black, $0, 705) }.joined())
        #expect(score.events.map(\.beats) == [0.5, 0.5, 0.5, 0.5, 1, 1])
    }

    @Test func tripletsGoOnWithoutTheirNumber() throws {
        let score = try score(opening(bottom: 700) + group([110, 125, 140], number: "3") + group([155, 170, 185]) + group([200, 215, 230]) + group([245, 260, 275]))
        #expect(score.events.map(\.start) == (0..<12).map { BeatGrid.snap(Double($0) / 3) })
    }

    @Test func aNumberBetweenTheStavesBelongsToTheNotesItMakesFit() throws {
        // The number stands nearer to the eighths of the left hand, but only the right hand is a beat too long with it left out.
        let staves = TestPDF.line(48, 600, 48, 720) + opening(bottom: 700) + opening(bottom: 600, bass: true)
        let triplet = [110.0, 122.5, 140].map { TestPDF.glyph(black, $0, 715) + TestPDF.line($0, 715, $0, 680) }.joined()
        let right = triplet + "110 680 30 2.5 re f\n" + TestPDF.text("3", 122, 665, italic: true) + [170.0, 200, 230].map { TestPDF.note(black, $0, 705) }.joined()
        let left = group([110, 125, 140, 155], bottom: 625) + group([170, 200, 230, 260], bottom: 625)
        let score = try score(staves + right + left)
        #expect(events(score, .right).count == 6)
        #expect(score.events.filter { $0.hand == .left }.allSatisfy { $0.written.tuplet == nil })
    }

    @Test func readsThirtySecondNotes() throws {
        let score = try score(opening(bottom: 700) + group((0..<8).map { 110 + Double($0) * 10 }, beams: 3)
            + [200, 230, 260].map { TestPDF.note(black, $0, 705) }.joined())
        #expect(score.events.map(\.beats) == Array(repeating: 0.125, count: 8) + [1, 1, 1])
    }

    @Test func keepsTwoVoicesOnOneStaffApart() throws {
        // Two half notes with stems down under four quarters with stems up.
        let score = try score(opening(bottom: 700) + [110.0, 150, 190, 230].map { TestPDF.note(black, $0, 715) }.joined()
            + [110.0, 190].map { TestPDF.glyph(half, $0, 700) + TestPDF.line($0, 700, $0, 682.5) }.joined())
        #expect(score.events.filter { $0.voice == nil }.map(\.beats) == [1, 1, 1, 1])
        #expect(score.events.filter { $0.voice == 2 }.map(\.beats) == [2, 2])
    }

    /// The page as an older Finale version writes it, with the signs of Maestro. It has one "." for the dot of a longer note and a staccato.
    func maestro(_ stream: String) -> PDFPageContent {
        let signs = [black: "œ", half: "˙", whole: "w", "\u{E050}": "&", "\u{E062}": "?", "\u{E262}": "#", "\u{E260}": "b", "\u{E084}": "4", "\u{E083}": "3",
                     "\u{E1E7}": ".", "\u{E240}": "j", "\u{E4E5}": "Œ"]
        var content = PDFPageContent.read(TestPDF.document(stream).page(at: 1)!)
        content.glyphs = content.glyphs.map { glyph in
            signs[glyph.text].map { .init(font: "Maestro", size: glyph.size, text: $0, origin: glyph.origin, width: glyph.width) } ?? glyph
        }
        return content
    }

    func score(maestro stream: String) throws -> Score {
        try #require(SheetMusicPDF.songs(from: [maestro(stream)], id: "test", source: "test").first).mapError(\.error).get()
    }

    @Test func readsMaestroWithItsTwoKindsOfDots() throws {
        // A dotted half G4, then a quarter G4 with a staccato under it.
        let dots = TestPDF.glyph("\u{E1E7}", 118, 707.5) + TestPDF.glyph("\u{E1E7}", 191.5, 697.5)
        let score = try score(maestro: opening(bottom: 700) + TestPDF.note(half, 110, 705) + TestPDF.note(black, 190, 705) + dots)
        #expect(events(score, .right) == ["0.0 3.0 [67]", "3.0 1.0 [67]"])
        #expect(score.marks?.map(\.kind) == [.staccato])
        #expect(score.marks?.map(\.start) == [3])
    }

    @Test func aStaccatoCloseToTheNoteBeforeIsNoDot() {
        func mark(_ symbol: SheetMusicPDF.Symbol, _ x: CGFloat, _ y: CGFloat) -> SheetMusicPDF.Mark {
            SheetMusicPDF.Mark(symbol: symbol, x: x, y: y, width: symbol == .dot ? 3 : 5.9, size: 20)
        }
        let kinds = { (marks: [SheetMusicPDF.Mark]) in SheetMusicPDF.PageMusic.withStaccatos(marks, gap: 5).map(\.symbol) }
        // The dot under the second note is right of the first note at its height too, but far from it.
        #expect(kinds([mark(.head(1), 100, 700), mark(.head(1), 111, 707), mark(.dot, 112.5, 700)]).last == .sign(.staccato))
        // The dot of a half note right over the head of the next note.
        #expect(kinds([mark(.head(2), 100, 700), mark(.head(1), 106.7, 705), mark(.dot, 108, 700)]).last == .dot)
        // The dot of the upper voice, past the head of the lower one drawn beside it.
        #expect(kinds([mark(.head(2), 100, 710), mark(.head(2), 105, 700), mark(.dot, 114, 710)]).last == .dot)
    }

    @Test func theWavyLineOfAMaestroTrillIsNoWholeNote() {
        let symbol = { (font: String, text: String) in SheetMusicPDF.Symbol(PDFPageContent.Glyph(font: font, size: 20, text: text, origin: .zero, width: 5)) }
        #expect(symbol("Maestro", "~") == nil)
        #expect(symbol("OpusSpecialStd", "~") == .head(4))
        #expect(symbol("Maestro", "&") == .clef(30))
    }

    @Test func theMaestroSignFor8vaMovesItsNotesAnOctaveUp() throws {
        let dashes = stride(from: 162.0, to: 200, by: 4).map { TestPDF.line($0, 745, $0 + 2, 745) }.joined()
        var content = maestro(opening(bottom: 700) + [110.0, 150, 190, 230].map { TestPDF.note(black, $0, 705) }.joined() + dashes)
        content.glyphs.append(.init(font: "Maestro", size: 20, text: "√", origin: CGPoint(x: 148, y: 742), width: 12))
        let score = try #require(SheetMusicPDF.songs(from: [content], id: "test", source: "test").first).get()
        #expect(score.events.map(\.midi) == [[67], [79], [79], [67]])
    }

    /// A head with its stem going down from its left edge.
    func noteDown(_ head: String, _ x: Double, _ y: Double) -> String { TestPDF.glyph(head, x, y) + TestPDF.line(x, y, x, y - 17.5) }

    @Test func aHalfNoteBesideTheEighthsOfTheOtherVoiceKeepsItsOwnStem() throws {
        // The stem of the half note goes up from its right edge, right where the stem of the first eighth goes down.
        let eighths = stride(from: 116.0, to: 270, by: 20).map { noteDown(black, $0, 707.5) }.joined()
        let beams = stride(from: 116.0, to: 270, by: 40).map { "\($0) 690 20 2.5 re f\n" }.joined()
        let score = try score(opening(bottom: 700) + TestPDF.note(half, 110, 705) + TestPDF.note(half, 190, 705) + eighths + beams)
        #expect(score.events.filter { $0.voice == nil }.map(\.beats) == [2, 2])
        #expect(score.events.filter { $0.voice == 2 }.map(\.beats) == Array(repeating: 0.5, count: 8))
    }

    @Test func aHeldNoteIsAVoiceOfItsOwnWhenAllStemsGoUp() {
        let note = { (start: Double, end: Double, midi: Int) in
            SheetMusicPDF.TimedNote(start: start, end: end, note: .init(midi: midi, diatonic: 0), staff: 0, isStemUp: true)
        }
        let voices = SheetMusicPDF.voices([note(0, 3, 81), note(1, 2, 69), note(2, 3, 70)])
        #expect(voices.map(\.voice) == [nil, 2])
        #expect(voices.map { $0.notes.map(\.note.midi) } == [[81], [69, 70]])
        let low = SheetMusicPDF.voices([note(0, 3, 48), note(1, 2, 69), note(2, 3, 70)])
        #expect(low.map { $0.notes.map(\.note.midi) } == [[69, 70], [48]])
    }

    @Test func aTiedNoteGoesOnUnderANewNoteOfTheOtherVoice() {
        let note = { (midi: Int, isStemUp: Bool, tied: Bool) in
            SheetMusicPDF.TimedNote(start: 0, end: 3, note: .init(midi: midi, diatonic: 0), staff: 0, isStemUp: isStemUp, tied: tied)
        }
        #expect(SheetMusicPDF.voices([note(76, true, true), note(64, false, false)]).map { $0.notes.map(\.note.midi) } == [[76], [64]])
        #expect(SheetMusicPDF.voices([note(76, true, false), note(64, false, false)]).count == 1)
    }

    @Test func theDotPastTheHeadOfAnotherVoiceCountsWhenItsVoiceIsShort() throws {
        // A quarter C5 with the dot of its beat past the half note B4 beside it, which alone would make the bar full.
        let score = try score(opening(bottom: 700) + TestPDF.note(black, 110, 712.5) + TestPDF.glyph(whole, 116, 710)
            + TestPDF.glyph("\u{E1E7}", 126, 715) + TestPDF.note(black, 150, 712.5) + TestPDF.glyph("\u{E240}", 155.9, 730)
            + [190.0, 230].map { TestPDF.note(black, $0, 712.5) }.joined())
        #expect(score.events.filter { $0.midi == [72] }.map(\.beats) == [1.5, 0.5, 1, 1])
    }

    @Test func theTieOfADottedNoteCanStartAfterItsDot() throws {
        // A dotted half G4 with its tie from right of the dot to the quarter G4.
        let score = try score(opening(bottom: 700) + TestPDF.note(half, 110, 705) + TestPDF.glyph("\u{E1E7}", 119, 707.5) + TestPDF.note(black, 190, 705)
            + "124 703 m 140 698 175 698 189 703 c 175 699 140 699 124 703 c f\n")
        #expect(events(score, .right) == ["0.0 3.0 [67]", "3.0 1.0 [67] tie"])
    }

    @Test func notesOfTwoBeatsCanStandAsCloseAsTwoVoices() throws {
        // Eighths with stems up, then eighths with stems down that start 1.7 spaces after the last one, with a quarter in the bass.
        let note = { (x: CGFloat, beats: Double, isStemUp: Bool) in
            SheetMusicPDF.Item(staff: 0, x: x, beats: beats, notes: [.init(midi: 76, diatonic: 37)], isStemUp: isStemUp)
        }
        let items = [note(100, 0.75, true), note(113, 0.25, true), note(121.3, 0.5, false), note(131, 0.5, false), note(141, 1, false)]
        #expect(try #require(SheetMusicPDF.onsets(of: items, barLength: 3, gap: 4.5, voicesTogether: 1.3)).0 == [0, 0.75, 1, 1.5, 2])
        // The next eighth of a voice does not start with the note of the other voice that began a beat with the first.
        let held = [note(121.9, 0.5, true), note(127.4, 3, false), note(134.2, 0.5, true), note(148, 0.5, true)]
        #expect(try #require(SheetMusicPDF.onsets(of: held, barLength: 3, gap: 4.5)).0 == [0, 0, 0.5, 1])
    }

    @Test func readsAClefChangeInsideALine() throws {
        let score = try score(opening(bottom: 700) + [110.0, 150].map { TestPDF.note(black, $0, 705) }.joined()
            + TestPDF.glyph("\u{E062}", 175, 715, size: 14) + [190.0, 230].map { TestPDF.note(black, $0, 705) }.joined())
        #expect(score.events.map(\.midi) == [[67], [67], [47], [47]])
        #expect(score.clefs == [ScoreClef(start: 2, hand: .right, clef: .bass)])
    }

    @Test func aDashedLineWith8vaMovesItsNotesAnOctaveUp() throws {
        let dashes = stride(from: 162.0, to: 200, by: 4).map { TestPDF.line($0, 745, $0 + 2, 745) }.joined()
        let score = try score(opening(bottom: 700) + [110.0, 150, 190, 230].map { TestPDF.note(black, $0, 705) }.joined()
            + TestPDF.text("8va", 148, 742, size: 8, italic: true) + dashes)
        #expect(score.events.map(\.midi) == [[67], [79], [79], [67]])
    }

    @Test func aNewKeyCanStandBeforeARepeatSign() throws {
        let bar = { (x: Double) in (0..<4).map { TestPDF.note(self.black, x + Double($0) * 30, 717.5) }.joined() }
        let score = try score(opening(bottom: 700) + bar(110) + TestPDF.glyph("\u{E262}", 288, 720) + bar(320) + TestPDF.line(550, 700, 550, 720))
        #expect(score.changes?.map(\.key) == ["G"])
        #expect(score.events.map(\.midi) == Array(repeating: [76], count: 8))
    }

    @Test func dotsAboveEachOtherInAChordAreOneDot() {
        let mark = { (symbol: SheetMusicPDF.Symbol, x: CGFloat, y: CGFloat) in SheetMusicPDF.Mark(symbol: symbol, x: x, y: y, width: 5, size: 20) }
        let chord = [mark(.head(2), 100, 700), mark(.head(2), 100, 705)]
        let dots = [mark(.dot, 108, 702.5), mark(.dot, 108, 706)]
        #expect(SheetMusicPDF.SystemMusic.dotFactor(chord, dots: dots, gap: 5) == 1.5)
        #expect(SheetMusicPDF.SystemMusic.dotFactor([chord[0]], dots: [mark(.dot, 108, 700), mark(.dot, 111, 700)], gap: 5) == 1.75)
    }

    @Test func aDotBesideAnotherVoiceCanStandInTheSpaceBelowItsHead() {
        let mark = { (symbol: SheetMusicPDF.Symbol, x: CGFloat, y: CGFloat) in SheetMusicPDF.Mark(symbol: symbol, x: x, y: y, width: 5, size: 20) }
        // A half note on a line, with the other voice a third and a fourth above, the fourth drawn beside it. The dots of
        // the other voice stand in the spaces of its heads, the dot of the half note in the space below.
        let low = mark(.head(2), 100, 700), third = mark(.head(2), 100, 705), fourth = mark(.head(2), 106.5, 707.5)
        let dots = [mark(.dot, 117, 705), mark(.dot, 117, 710), mark(.dot, 117, 697.5)]
        let others = [low, third, fourth]
        #expect(SheetMusicPDF.SystemMusic.dotFactor([low], dots: dots, gap: 5, others: others) == 1.5)
        // The dot of a head a second above, drawn beside it, is not its own.
        let second = mark(.head(2), 106.5, 702.5)
        #expect(SheetMusicPDF.SystemMusic.dotFactor([low], dots: [mark(.dot, 117, 702.5)], gap: 5, others: [low, second]) == 1)
    }

    @Test func aBreathMarkOfOpusSpecialIsNoRest() {
        let glyph = { (font: String) in PDFPageContent.Glyph(font: font, size: 20, text: "≈", origin: .zero, width: 5) }
        #expect(SheetMusicPDF.Symbol(glyph("OpusStd")) == .rest(0.25))
        #expect(SheetMusicPDF.Symbol(glyph("OpusSpecialStd")) == nil)
    }

    @Test func failsWithoutMusic() {
        #expect(throws: SheetMusicPDF.noMusic) { try score(TestPDF.text("Just words, like a scan with text", 50, 700)) }
    }

    @Test func failsWhenABarDoesNotAddUp() {
        let quarters = { (xs: [Double]) in xs.map { TestPDF.note(self.black, $0, 705) }.joined() }
        let music = TestPDF.staff(bottom: 700) + TestPDF.glyph("\u{E050}", 55, 705)
            + TestPDF.glyph("\u{E084}", 90, 715) + TestPDF.glyph("\u{E084}", 90, 705)
            + quarters([110, 130, 150, 170]) + TestPDF.line(190, 700, 190, 720)
            + quarters([200, 220, 240]) + TestPDF.line(260, 700, 260, 720)
            + quarters([270, 290, 310, 330]) + TestPDF.line(350, 700, 350, 720)
        #expect(throws: SheetMusicPDF.barError(2, length: 3, timeSignature: [4, 4])) { try score(music) }
    }

    @Test func aWideRestDoesNotTakeTheDotOfTheNextNote() throws {
        // Character spacing gives the quarter rest an advance of 2 em, like Finale does.
        let music = TestPDF.staff(bottom: 700) + TestPDF.glyph("\u{E050}", 55, 705)
            + TestPDF.glyph("\u{E084}", 90, 715) + TestPDF.glyph("\u{E084}", 90, 705)
            + "BT /M 20 Tf 40 Tc 1 0 0 1 110 710 Tm <000B> Tj ET\n"
            + TestPDF.note(half, 145, 705) + TestPDF.glyph("\u{E1E7}", 153, 707.5) + TestPDF.line(180, 700, 180, 720)
        #expect(events(try score(music), .right) == ["1.0 3.0 [67]"])
    }

    @Test func aShortBarBeforeARepeatSignEndsWithARest() throws {
        let quarters = { (xs: [Double]) in xs.map { TestPDF.note(self.black, $0, 705) }.joined() }
        let music = TestPDF.staff(bottom: 700) + TestPDF.glyph("\u{E050}", 55, 705)
            + TestPDF.glyph("\u{E084}", 90, 715) + TestPDF.glyph("\u{E084}", 90, 705)
            + quarters([110, 130, 150, 170]) + TestPDF.line(190, 700, 190, 720)
            + quarters([200, 220, 240]) + TestPDF.glyph("\u{E1E7}", 256, 712.5) + TestPDF.glyph("\u{E1E7}", 256, 707.5)
            + TestPDF.line(260, 700, 260, 720)
            + quarters([270, 290, 310, 330]) + TestPDF.line(350, 700, 350, 720)
        #expect(try score(music).events.map(\.start) == [0, 1, 2, 3, 4, 5, 6, 8, 9, 10, 11])
    }

    @Test func readsEachSongOfASongBook() throws {
        let book = try songs([song("First Song", bottom: 700), song("Second Song", bottom: 700)])
        #expect(titles(book) == ["First Song", "Second Song"])
        #expect(book.map { try? $0.get().id } == ["test-1", "test-2"])
    }

    @Test func readsTwoSongsOnOnePage() throws {
        #expect(try titles(song("First Song", bottom: 700) + song("Second Song", bottom: 500)) == ["First Song", "Second Song"])
    }

    @Test func readsOneSongOverTwoPages() throws {
        let score = try score(song("Long Song", bottom: 700), song("", bottom: 700, timeSignature: nil))
        #expect(score.title == "Long Song")
        #expect(events(score, .right).count == 8)
    }

    @Test func aTimeChangeUnderTheRunningHeaderIsNoNewSong() throws {
        // Page 2 repeats the title at the top, as big as on page 1, and changes to 3/4.
        let music = [song("Long Song", bottom: 700), song("Long Song", bottom: 700, quarters: 3, timeSignature: "\u{E083}")]
        let songs = try songs(music)
        #expect(titles(songs) == ["Long Song"])
        #expect(try songs[0].get().changes == [ScoreChange(start: 4, timeSignature: [3, 4])])
    }

    @Test func readsANewTimeSignatureInsideALine() throws {
        let line = TestPDF.text("Changing Song", 200, 750, size: 18) + TestPDF.staff(bottom: 700) + TestPDF.glyph("\u{E050}", 55, 705)
            + TestPDF.glyph("\u{E084}", 90, 715) + TestPDF.glyph("\u{E084}", 90, 705)
            + (0..<4).map { TestPDF.note(black, 110 + Double($0) * 20, 705) }.joined() + TestPDF.line(190, 700, 190, 720)
            + TestPDF.glyph("\u{E083}", 200, 715) + TestPDF.glyph("\u{E084}", 200, 705)
            + (0..<3).map { TestPDF.note(black, 220 + Double($0) * 20, 705) }.joined() + TestPDF.line(290, 700, 290, 720)
        let score = try score(line)
        #expect(score.timeSignature == [4, 4])
        #expect(score.changes == [ScoreChange(start: 4, timeSignature: [3, 4])])
        #expect(events(score, .right).map { $0.split(separator: " ")[0] } == ["0.0", "1.0", "2.0", "3.0", "4.0", "5.0", "6.0"])
    }

    @Test func readsANewKeyInsideALine() throws {
        // C major, then G major after the bar line: its sharp on the top line makes the F4 notes after it F#4.
        let line = TestPDF.text("Changing Song", 200, 750, size: 18) + TestPDF.staff(bottom: 700) + TestPDF.glyph("\u{E050}", 55, 705)
            + TestPDF.glyph("\u{E084}", 90, 715) + TestPDF.glyph("\u{E084}", 90, 705)
            + (0..<4).map { TestPDF.note(black, 110 + Double($0) * 20, 702.5) }.joined() + TestPDF.line(190, 700, 190, 720)
            + TestPDF.glyph("\u{E262}", 197, 720)
            + (0..<4).map { TestPDF.note(black, 215 + Double($0) * 20, 702.5) }.joined() + TestPDF.line(295, 700, 295, 720)
        let score = try score(line)
        #expect(score.key == "C")
        #expect(score.changes == [ScoreChange(start: 4, key: "G")])
        #expect(score.events.map(\.midi) == Array(repeating: [65], count: 4) + Array(repeating: [66], count: 4))
    }

    @Test func aBigBannerDoesNotHideTheSongsAfterIt() throws {
        let banner = TestPDF.text("Songbook", 150, 820, size: 40)
        let titles = try titles(banner + song("First Song", bottom: 700), song("Second Song", bottom: 700), song("Third Song", bottom: 700))
        #expect(titles == ["First Song", "Second Song", "Third Song"])
    }

    @Test func aSubtitleIsNoTitle() throws {
        let score = try score(TestPDF.text("Subtitle", 200, 730, size: 16) + song("Main Title", bottom: 700, titleSize: 22))
        #expect(score.title == "Main Title")
    }

    @Test func readsATitleOnTwoLines() throws {
        let title = TestPDF.text("The Lord Is", 150, 790, size: 18) + TestPDF.text("My Shepherd", 170, 770, size: 18)
        #expect(try score(title + song("", bottom: 700)).title == "The Lord Is My Shepherd")
    }

    @Test func readsTheSharpOfAJWOrgChordName() {
        let glyph = { (font: String, text: String, x: CGFloat, width: CGFloat) in
            PDFPageContent.Glyph(font: font, size: 7.5, text: text, origin: CGPoint(x: x, y: 614), width: width)
        }
        let page = PDFPageContent(glyphs: [glyph("WtTimesBook", "F", 123.2, 4.6), glyph("WtUtSerifBook", "L", 128.3, 4.4), glyph("WtTimesBook", "m", 132.6, 5.8)])
        #expect(SheetMusicPDF.PageMusic.words(in: page).map(\.text) == ["F♯m"])
    }

    @Test func readsTheFlatOfAJWOrgChordName() {
        let glyph = { (font: String, text: String, x: CGFloat, width: CGFloat) in
            PDFPageContent.Glyph(font: font, size: 7.5, text: text, origin: CGPoint(x: x, y: 153), width: width)
        }
        let page = PDFPageContent(glyphs: [glyph("WtTimesBook", "L", 370, 4.6), glyph("WtTimesBook", "a", 374.6, 4.4),
                                           glyph("WtUtSerifBook", "", 379, 1.9), glyph("WtUtSerifBook", "", 379.3, 2.6)])
        #expect(SheetMusicPDF.PageMusic.words(in: page).map(\.text) == ["La♭"])
    }

    @Test func readsSolfegeChordNamesAsLetters() {
        let names = ["Fa♯m", "La", "Sol7", "Do/Mi", "Rém", "Sibmaj7", "F♯m", "Dm"].map { SheetMusicPDF.SystemMusic.letterNames($0) }
        #expect(names == ["F♯m", "A", "G7", "C/E", "Dm", "Bbmaj7", "F♯m", "Dm"])
    }

    @Test func chordNamesAreNoTitle() throws {
        let chord = TestPDF.text("G", 110, 730, size: 14)
        #expect(try score(TestPDF.text("Real Title", 200, 790, size: 18) + chord + song("", bottom: 700)).title == "Real Title")
    }

    @Test func aBigSongTitleDoesNotHideTheSongsAfterIt() throws {
        let titles = try titles(song("First Song", bottom: 700), song("Big Song", bottom: 700, titleSize: 40), song("Third Song", bottom: 700))
        #expect(titles == ["First Song", "Big Song", "Third Song"])
    }

    @Test func readsTwoSongsWithTheSameTitleOnOnePage() throws {
        #expect(try titles(song("Same Words", bottom: 700) + song("Same Words", bottom: 500)) == ["Same Words", "Same Words"])
    }

    @Test func findsTheNextSongWhenTheFirstHasNoTitle() throws {
        #expect(try titles(song("", bottom: 700), song("Second Song", bottom: 700)) == ["Song 1", "Second Song"])
    }

    @Test func keepsTheOtherSongsWhenOneCannotBeRead() throws {
        let book = try songs([song("First Song", bottom: 700), song("Too Long", bottom: 700, quarters: 5), song("Third Song", bottom: 700)])
        #expect(titles(book) == [
            "First Song",
            "Too Long: \(SheetMusicPDF.barError(1, length: 5, timeSignature: [4, 4]).localizedDescription)",
            "Third Song",
        ])
    }

    @Test func readsEachTempoMark() throws {
        // "= 60" above the first line, "= 120" above the first note of the second line.
        let music = song("Tempo Song", bottom: 700) + TestPDF.text("= 60", 60, 730)
            + TestPDF.staff(bottom: 600) + TestPDF.glyph("\u{E050}", 55, 605) + TestPDF.text("= 120", 105, 630)
            + [110, 130, 150, 170].map { TestPDF.note(black, $0, 605) }.joined() + TestPDF.line(190, 600, 190, 620)
        let score = try score(music)
        #expect(score.tempo == 60)
        #expect(score.changes == [ScoreChange(start: 4, tempo: 120)])
        #expect(score.tempo(atBeat: 4) == 120)
    }

    @Test func readsATempoMarkInTheOpusTextFont() {
        // Sibelius can write the whole "♩ = 120" in OpusTextStd, where "q" draws the quarter note.
        let content = PDFPageContent.read(TestPDF.document("BT /OT 10 Tf 1 0 0 1 100 700 Tm (q = 120) Tj ET").page(at: 1)!)
        #expect(SheetMusicPDF.tempoMarks(in: SheetMusicPDF.PageMusic.words(in: content), aboveY: 600).map(\.tempo) == [120])
    }

    @Test func aTimeChangeUnderALabelIsNoNewSong() throws {
        // A "Refrain" label bigger than the lyrics but smaller than the title, and 3/4 at the start of the second line.
        let music = song("Waltz Later", bottom: 700, titleSize: 24) + song("Refrain", bottom: 600, titleSize: 16, quarters: 3, timeSignature: "\u{E083}")
        #expect(try titles(music) == ["Waltz Later"])
    }

    @Test func twoLabelsAreNoNewSongs() throws {
        let music = song("Waltz Later", bottom: 700, titleSize: 24) + song("Refrain", bottom: 600, titleSize: 16, quarters: 3, timeSignature: "\u{E083}")
            + song("Refrain", bottom: 500, titleSize: 16)
        #expect(try titles(music) == ["Waltz Later"])
    }

    @Test func oneVoiceHoldsAChordUntilTheNextOne() {
        let note = { (start: Double, end: Double, midi: Int) in
            SheetMusicPDF.TimedNote(start: start, end: end, note: .init(midi: midi, diatonic: 0), staff: 1)
        }
        let events = SheetMusicPDF.oneVoice([note(0, 4, 53), note(0, 1, 57), note(1, 2, 60)])
        #expect(events.map { "\($0.start) \($0.beats) \($0.midi)" } == ["0.0 1.0 [53, 57]", "1.0 1.0 [60]"])
    }

    @Test func aLeftHandSkipsUnknownChordsAndKeepsTheSlashBass() {
        let chords = [ScoreChord(start: 0, name: "Calt"), ScoreChord(start: 4, name: "C/G"), ScoreChord(start: 5, name: "C")]
        let events = SheetMusicPDF.leftHand(for: chords, until: 6)
        #expect(events.map { "\($0.start) \($0.beats) \($0.midi)" } == ["4.0 0.5 [43]", "4.5 0.5 [48]", "5.0 1.0 [48, 55, 60]"])
    }

    @Test func splitsANoteAtTheBarLineIntoTiedPieces() {
        let event = ScoreEvent(start: 3, beats: 2.5, midi: [60], hand: .right, finger: nil)
        let pieces = SheetMusicPDF.split(event, hand: .left) { ($0 / 4).rounded(.down) * 4 + 4 }
        #expect(pieces.map { "\($0.start) \($0.beats) \($0.isTied) \($0.hand)" } == ["3.0 1.0 false left", "4.0 1.5 true left"])
    }
}
