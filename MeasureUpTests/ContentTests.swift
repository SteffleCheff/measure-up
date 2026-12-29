import Foundation
import Testing
@testable import MeasureUp

struct ContentTests {
    @Test func bundledSongsHaveNoErrors() throws {
        let library = SongLibrary.loadBundled(bundle: Bundle(for: AppEnvironment.self))
        #expect(library.errors.isEmpty, "\(library.errors)")
        #expect(!library.songs.isEmpty)
        #expect(Set(library.songs.map(\.id)).count == library.songs.count, "song ids are unique")
        for song in library.songs {
            #expect(!ScoreMoment.moments(in: song, bars: 1...song.barCount, hands: .both).isEmpty, "\(song.id) has nothing to play")
            for chord in song.chords ?? [] { #expect(Chord(name: chord.name) != nil, "\(song.id) chord \(chord.name)") }
        }
    }

    @Test func inGymnopedie1TheLeftHandPlaysTheChordsAfterTheBass() throws {
        let library = SongLibrary.loadBundled(bundle: Bundle(for: AppEnvironment.self))
        let score = try #require(library.songs.first { $0.id == "gymnopedie-1" })
        // The piece is played twice, so the chords of bars 1 to 36 come again in bars 40 to 75.
        let chords = [1...36, 40...75].flatMap { score.events(inBars: $0, hands: .both) }.filter { $0.midi.count > 1 }
        #expect(score.barCount == 78)
        #expect(chords.count == 72)
        #expect(chords.allSatisfy { $0.hand == .left })
    }

    @Test func inGymnopedie3TheLeftHandPlaysTheChordsAfterTheBass() throws {
        let library = SongLibrary.loadBundled(bundle: Bundle(for: AppEnvironment.self))
        let score = try #require(library.songs.first { $0.id == "gymnopedie-3" })
        let chords = score.events(inBars: 1...58, hands: .both).filter { $0.midi.count == 3 }
        #expect(chords.count == 58)
        #expect(chords.allSatisfy { $0.hand == .left })
    }

    @Test func decodesAScore() throws {
        let scoreJSON = #"""
        {"id": "s", "title": "S", "composer": "C", "arranger": "MeasureUp", "source": "PD", "key": "F", "timeSignature": [6, 8], "tempo": 90,
         "chords": [{"start": 0, "name": "F"}],
         "events": [{"start": 2, "beats": 1, "midi": [64], "hand": "R"}, {"start": 3, "beats": 1, "midi": [64], "hand": "R", "tie": true}]}
        """#
        let score = try JSONDecoder().decode(Score.self, from: Data(scoreJSON.utf8))
        #expect(score.chords == [ScoreChord(start: 0, name: "F")])
        #expect(score.events.map(\.isTied) == [false, true])
        #expect(score.beatsPerBar == 3)
    }

    @Test func barsFollowKeyAndTimeChanges() throws {
        let scoreJSON = #"""
        {"id": "s", "title": "S", "composer": "C", "arranger": null, "source": "PD", "key": "C", "timeSignature": [4, 4], "tempo": 90,
         "changes": [{"start": 8, "timeSignature": [2, 4]}, {"start": 10, "key": "G", "timeSignature": [4, 4]}],
         "events": [{"start": 14, "beats": 4, "midi": [67], "hand": "R"}]}
        """#
        let score = try JSONDecoder().decode(Score.self, from: Data(scoreJSON.utf8))
        #expect([7.5, 8, 9.5, 10, 14].map(score.bar(atBeat:)) == [2, 3, 3, 4, 5])
        #expect((1...5).map(score.startBeat(ofBar:)) == [0, 4, 8, 10, 14])
        #expect((1...5).map(score.beatsPerBar(ofBar:)) == [4, 4, 2, 4, 4])
        #expect((1...5).map(score.key(ofBar:)) == ["C", "C", "C", "G", "G"])
        #expect(score.changeBars == [3, 4])
        #expect(score.barCount == 5)
    }

    @Test func tiedNotesAreHeldNotPlayedAgain() {
        let score = Score(id: "s", title: "S", composer: "C", arranger: nil, source: "s", key: "C", timeSignature: [4, 4], tempo: 100, events: [
            ScoreEvent(start: 3, beats: 1, midi: [64], hand: .right, finger: nil),
            ScoreEvent(start: 4, beats: 2, midi: [64], hand: .right, finger: nil, tie: true),
            ScoreEvent(start: 6, beats: 2, midi: [62], hand: .right, finger: nil),
        ])
        #expect(ScoreMoment.moments(in: score, bars: 1...2, hands: .right).map(\.start) == [3, 6])
        #expect(score.soundingBeats(of: score.events[0]) == 3)
        #expect(score.soundingBeats(of: score.events[2]) == 2)
    }

    @Test func badFileIsReported() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        try Data(#"{"id": "x"}"#.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let library = SongLibrary.load(urls: [url])
        #expect(library.songs.isEmpty)
        #expect(library.errors.count == 1)
        #expect(library.errors[0].hasPrefix(url.lastPathComponent))
    }
}
