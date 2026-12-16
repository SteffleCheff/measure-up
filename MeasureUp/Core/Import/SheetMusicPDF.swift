import CoreGraphics
import Foundation
import Synchronization

/// Turns a PDF that notation software exported into a `Score`. It reads the glyphs of the music font and the drawn
/// staff lines, bar lines, stems, beams and ties. A scan has none of these, so it fails like every PDF it cannot
/// read fully: a song with wrong notes is worse than no song.
///
/// The music fonts it knows: Opus (Finale songbooks) and the SMuFL fonts (MuseScore, Dorico).
/// shortcut: repeats, tuplets, grace notes and lyrics are not read. A tuplet fails the bar check, the rest is played as written once.
nonisolated enum SheetMusicPDF {
    struct ReadError: LocalizedError, Equatable {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    static let noMusic = ReadError("MeasureUp found no notes it can read in this PDF. It reads PDFs exported from notation programs like MuseScore or Finale, not scans or photos.")

    /// A song in the PDF that MeasureUp could not read, with the title found above its music.
    struct UnreadSong: Error {
        let title: String
        let error: ReadError
    }

    static func songs(from url: URL, id: String) throws -> [Result<Score, UnreadSong>] {
        guard let pageCount = CGPDFDocument(url as CFURL)?.numberOfPages else { throw ReadError("This file is not a PDF.") }
        // A song book has hundreds of pages, so each core reads its share. It opens the PDF itself, because two threads
        // must not use the same Quartz object at once: https://developer.apple.com/library/archive/qa/qa1238/_index.html
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let pages = Mutex([PDFPageContent?](repeating: nil, count: pageCount))
        DispatchQueue.concurrentPerform(iterations: cores) { core in
            guard let document = CGPDFDocument(url as CFURL) else { return }
            for number in stride(from: core + 1, through: pageCount, by: cores) {
                let content = document.page(at: number).map(PDFPageContent.read)
                pages.withLock { $0[number - 1] = content }
            }
        }
        return try songs(from: pages.withLock { $0.compactMap { $0 } }, id: id, source: "Imported from \(url.lastPathComponent)")
    }

    /// The songs in the PDF, in page order: one for a single song, several for a song book. Like in a song book, a
    /// new song starts at a line of music that opens with a time signature and has a new title above it. The first
    /// line of music always starts one. The songs get the ids `<id>-1`, `<id>-2` and so on.
    static func songs(from pages: [PDFPageContent], id: String, source: String) throws -> [Result<Score, UnreadSong>] {
        typealias System = (staves: [Staff], page: PDFPageContent, words: [Word], heading: [Word], title: String?, titleSize: CGFloat?, isFirstOnPage: Bool)
        typealias SongSystem = (staves: [Staff], page: PDFPageContent, words: [Word], tempos: [(x: CGFloat, tempo: Int)])
        // The pages do not depend on each other, so they are read at the same time on all cores.
        let pageSystems = Mutex([[System]](repeating: [], count: pages.count))
        DispatchQueue.concurrentPerform(iterations: pages.count) { index in
            let content = pages[index]
            let words = PageMusic.words(in: content)
            // Big text like a title is 1.4x the middle text size of the page, the lyrics.
            let bigSize = words.isEmpty ? 0 : words.map(\.size).sorted()[words.count / 2] * 1.4
            // Above the first system of a page, all its text is heading. Below it, the text since the system above.
            var bottomAbove = CGFloat.infinity
            var systems: [System] = []
            for staves in PageMusic(content).systems {
                let heading = words.filter { $0.y > staves[0].top && $0.y < bottomAbove }
                let title = title(in: heading, above: staves[0], bigSize: bigSize)
                // A song title is big, above a line that opens with a time signature.
                let titleSize = title.flatMap { opensWithTimeSignature(staves[0]) && $0.size >= bigSize ? $0.size : nil }
                systems.append((staves, content, words, heading, title?.text, titleSize, bottomAbove == .infinity))
                bottomAbove = staves.last!.bottom
            }
            pageSystems.withLock { $0[index] = systems }
        }
        var found: [(title: String?, heading: [Word], systems: [SongSystem])] = []
        var smallestTitle: CGFloat?
        for system in pageSystems.withLock({ $0.flatMap { $0 } }) {
            // Song titles are about as big as each other. A smaller label like "Refrain" above a time change is no title.
            // shortcut: a first song title much bigger than the others hides the songs after it, upgrade when a book does that.
            let hasTitle = system.titleSize.map { $0 >= (smallestTitle ?? 0) * 0.8 } ?? false
            // A running header repeats the title of the song that goes on at the top of a page.
            // shortcut: a new song at the top of a page with the same title as the song before is taken as a running header,
            // as both print clef, key and time, upgrade when a song book has such songs.
            let isRunningHeader = system.isFirstOnPage && system.title == found.last?.title
            if found.isEmpty || hasTitle && !isRunningHeader {
                found.append((system.title, system.heading, []))
                if hasTitle { smallestTitle = min(smallestTitle ?? .infinity, system.titleSize!) }
            }
            found[found.count - 1].systems.append((system.staves, system.page, system.words, tempoMarks(in: system.heading, aboveY: system.staves[0].top)))
        }
        guard !found.isEmpty else { throw noMusic }
        // The songs of a book do not depend on each other, so they are read at the same time on all cores.
        let songs = Mutex([Result<Score, UnreadSong>?](repeating: nil, count: found.count))
        DispatchQueue.concurrentPerform(iterations: found.count) { [found] index in
            let song = found[index]
            let title = song.title ?? (found.count > 1 ? "Song \(index + 1)" : "Imported song")
            let result = Result {
                try score(of: song.systems, title: title, heading: song.heading, id: "\(id)-\(index + 1)", source: source)
            }
            .mapError { error in
                UnreadSong(title: title, error: error as? ReadError ?? ReadError(error.localizedDescription))
            }
            songs.withLock { $0[index] = result }
        }
        return songs.withLock { $0.map { $0! } }
    }

    static func opensWithTimeSignature(_ staff: Staff) -> Bool {
        SystemMusic.timeSignature(staff.marks.filter { $0.x < staff.firstTimedX }) != nil
    }

    /// One song from its systems and the text above its first system.
    static func score(of songSystems: [(staves: [Staff], page: PDFPageContent, words: [Word], tempos: [(x: CGFloat, tempo: Int)])], title: String,
                      heading: [Word], id: String, source: String) throws -> Score {
        var clefs: [Int] = []
        let systems = try songSystems.map { try SystemMusic(staves: $0.staves, page: $0.page, words: $0.words, clefs: &clefs) }
        guard let first = systems.first else { throw noMusic }
        guard let timeSignature = first.timeSignature else { throw ReadError("MeasureUp found no time signature at the start of the music.") }
        let staffCount = first.staffCount
        guard systems.allSatisfy({ $0.staffCount == staffCount }) else {
            throw ReadError("The number of staves changes from line to line. MeasureUp imports a melody on one staff or piano music on two.")
        }

        var notes: [TimedNote] = [], chords: [ScoreChord] = [], changes: [ScoreChange] = []
        var time = timeSignature, barLength = Score.beats(in: time), fifths = first.fifths
        let printedTempo = tempo(in: heading, aboveY: first.top)
        var currentTempo = printedTempo ?? 90
        // Where the time signature in use starts, as a beat and a bar number.
        var meter = (start: 0.0, bar: 1)
        // Where the next bar as printed starts. A bar can be printed in two parts, before and after a line break.
        var position = 0.0
        var shortBar: (number: Int, length: Double, endsLine: Bool)?
        for (system, songSystem) in zip(systems, songSystems) {
            var columns: [(x: CGFloat, time: Double)] = []
            // A tempo mark stands above the first note of its bar.
            var barTempos: [Int: Int] = [:]
            for mark in songSystem.tempos {
                barTempos[system.bars.lastIndex { ($0.map(\.x).min() ?? .infinity) <= mark.x + system.gap * 2 } ?? 0] = mark.tempo
            }
            for (index, bar) in system.bars.enumerated() {
                var number = meter.bar + Int(((position - meter.start) / barLength).rounded(.down))
                let change = index == 0 ? (fifths: system.fifths, timeSignature: system.timeSignature) : system.changes[index]
                let newTime = change?.timeSignature.flatMap { $0 == time ? nil : $0 }, newFifths = change?.fifths.flatMap { $0 == fifths ? nil : $0 }
                let newTempo = barTempos[index].flatMap { $0 == currentTempo ? nil : $0 }
                if newTime != nil || newFifths != nil || newTempo != nil {
                    if let newTime { (time, barLength, meter) = (newTime, Score.beats(in: newTime), (position, number)) }
                    fifths = newFifths ?? fifths
                    currentTempo = newTempo ?? currentTempo
                    changes.append(ScoreChange(start: position, key: newFifths.map { majorKeys[$0 + 7] }, timeSignature: newTime, tempo: newTempo))
                    number = meter.bar + Int(((position - meter.start) / barLength).rounded(.down))
                }
                // Where voices crowd together, the notes of one beat can stand further apart than usual, and those of
                // two beats closer together. A bar that does not come out full is read again with other distances.
                let readings = { (items: [Item], byDistance: Bool) in
                    [(0.8, 1.9), (0.8, 2.8), (1.9, 1.9), (1.9, 2.8), (0.25, 1.9)].lazy.compactMap {
                        onsets(of: items, barLength: barLength, gap: system.gap, together: $0.0, voicesTogether: $0.1, byDistance: byDistance)
                    }
                }
                let isFull = { (reading: ([Double], Double)) in abs(reading.1 - barLength) < 0.001 }
                let strict = onsets(of: bar, barLength: barLength, gap: system.gap)
                var bar = bar, full = readings(bar, false).first(where: isFull)
                // A note can have its dot past the head of another voice drawn beside it.
                let dottedBeside = bar.map { Item(staff: $0.staff, x: $0.x, beats: $0.besideBeats ?? $0.beats, notes: $0.notes, isStemUp: $0.isStemUp) }
                if full == nil, let reading = readings(dottedBeside, false).first(where: isFull) { (bar, full) = (dottedBeside, reading) }
                // Where a voice hides its rests, no note ends where the next one starts. Then the spacing tells.
                if full == nil, let reading = readings(bar, true).first(where: isFull) { full = reading }
                guard let (times, readLength) = full ?? strict.flatMap({ $0.1 > barLength ? readings(bar, false).first { $0.1 < barLength } : nil }) ?? strict else {
                    throw ReadError("MeasureUp could not work out the rhythm of bar \(number).")
                }
                // A short first bar is a pickup: it ends where bar 1 ends.
                if position == 0, readLength < barLength { position = barLength - readLength }
                let filled = position - meter.start - Double(number - meter.bar) * barLength
                // A bar before a repeat sign leaves room for the pickup it repeats to. Played through once, that is a rest.
                let length = system.repeatEnds.contains(index) ? max(readLength, barLength - filled) : readLength
                if filled > 0.001, let shortBar, !shortBar.endsLine {
                    throw barError(shortBar.number, length: shortBar.length, timeSignature: time)
                }
                if filled + length > barLength + 0.001 { throw barError(number, length: filled + length, timeSignature: time) }
                shortBar = filled + length < barLength - 0.001 ? (number, filled + length, index == system.bars.count - 1) : nil
                for (item, time) in zip(bar, times) {
                    let start = position + time
                    if item.beats != nil { columns.append((item.x, start)) }
                    notes += item.notes.map { TimedNote(start: start, end: start + (item.beats ?? barLength), note: $0, staff: item.staff) }
                }
                position += length
            }
            for chord in system.chords ?? [] {
                if let column = columns.min(by: { abs($0.x - chord.x) < abs($1.x - chord.x) }) {
                    chords.append(ScoreChord(start: column.time, name: chord.name))
                }
            }
        }
        guard !notes.isEmpty else { throw noMusic }
        guard notes.allSatisfy({ isQuarterMultiple($0.start) && isQuarterMultiple($0.end) }) else {
            throw ReadError("This song has notes shorter than a sixteenth, which MeasureUp cannot play yet.")
        }
        tie(&notes)

        let bars = Score(id: id, title: title, composer: "", arranger: nil, source: source, key: majorKeys[first.fifths + 7], timeSignature: timeSignature,
                         tempo: printedTempo ?? 90, chords: chords.isEmpty || systems.contains(where: { $0.chords == nil }) ? nil : chords,
                         changes: changes.isEmpty ? nil : changes, events: [])
        var events: [ScoreEvent] = []
        for (hand, staff) in [(ScoreEvent.Hand.right, 0), (.left, 1)] {
            for event in oneVoice(notes.filter { $0.staff == staff }) {
                events += split(event, hand: hand, barEnd: { bars.startBeat(ofBar: bars.bar(atBeat: $0) + 1) })
            }
        }
        let writesLeftHand = staffCount == 1 && bars.chords != nil
        if writesLeftHand, let chords = bars.chords {
            for event in leftHand(for: chords, until: notes.map(\.end).max()!) {
                events += split(event, hand: .left, barEnd: { bars.startBeat(ofBar: bars.bar(atBeat: $0) + 1) })
            }
        }
        events.sort { ($0.start, $0.hand.rawValue) < ($1.start, $1.hand.rawValue) }
        return Score(id: bars.id, title: bars.title, composer: bars.composer, arranger: nil, source: bars.source, key: bars.key, timeSignature: bars.timeSignature,
                     tempo: bars.tempo, chords: bars.chords, changes: bars.changes, events: events,
                     guessedTempo: printedTempo == nil ? true : nil, generatedLeftHand: writesLeftHand ? true : nil)
    }

    /// A left hand for a melody with chord names: bass, fifth, octave and fifth in eighths, and the last chord held
    /// until `end`. A chord name MeasureUp cannot read gets no left hand.
    static func leftHand(for chords: [ScoreChord], until end: Double) -> [ScoreEvent] {
        zip(chords, chords.dropFirst().map(\.start) + [end]).flatMap { scoreChord, chordEnd -> [ScoreEvent] in
            guard let chord = Chord(name: scoreChord.name) else { return [] }
            let bass = chord.bass ?? chord.root, fifth = Note.pitchClass(chord.root + chord.quality.intervals[2])
            // From E2 to D#3, low enough to stay clear of the melody, high enough to not sound muddy.
            let low = 40 + Note.pitchClass(bass - 4)
            // The root instead of the fifth when the fifth is in the bass, like in C/G.
            let middle = low + Note.pitchClass((fifth == bass ? chord.root : fifth) - low)
            guard chordEnd < end else {
                return [ScoreEvent(start: scoreChord.start, beats: end - scoreChord.start, midi: [low, middle, low + 12], hand: .left, finger: nil)]
            }
            return stride(from: scoreChord.start, to: chordEnd - 0.001, by: 0.5).enumerated().map { index, start in
                ScoreEvent(start: start, beats: min(0.5, chordEnd - start), midi: [[low, middle, low + 12, middle][index % 4]], hand: .left, finger: nil)
            }
        }
    }

    static let majorKeys = "Cb Gb Db Ab Eb Bb F C G D A E B F# C#".split(separator: " ").map(String.init)

    static func barError(_ bar: Int, length: Double, timeSignature: [Int]) -> ReadError {
        let beats = length.formatted(.number.precision(.fractionLength(0...2)))
        return ReadError("The notes of bar \(bar) add up to \(beats) beats, which does not fit \(timeSignature[0])/\(timeSignature[1]). The bar may have triplets or symbols MeasureUp does not read yet.")
    }

    static func isQuarterMultiple(_ beat: Double) -> Bool { abs(beat * 4 - (beat * 4).rounded()) < 0.001 }

    /// The start of each item in its bar, and the length of the bar. Items that line up across the staves start
    /// together, and each new column starts when the first note or rest that sounds before it ends.
    /// Items less than `together` staff spaces apart start together, and so do two voices on one staff less than
    /// `voicesTogether` apart. `byDistance` lets a column start before the next note ends, where its distance from the column
    /// before, at the pace of the step before that, puts it.
    static func onsets(of items: [Item], barLength: Double, gap: CGFloat, together: CGFloat = 0.8, voicesTogether: CGFloat = 1.9,
                       byDistance: Bool = false) -> ([Double], Double)? {
        var times = [Double](repeating: 0, count: items.count)
        var ends: [Double] = items.filter { $0.beats == nil }.map { _ in barLength }
        var time = 0.0, column: [Item] = [], previous: (x: CGFloat, time: Double)?
        // Where the last note of each voice ends, by staff and stem direction.
        var voiceEnds: [[Int]: Double] = [:]
        let voice = { (item: Item) in item.isStemUp.map { [item.staff, $0 ? 1 : 0] } }
        for index in items.indices.sorted(by: { items[$0].x < items[$1].x }) {
            // A whole-bar rest sits in the middle of the bar, but it starts with the bar.
            guard let beats = items[index].beats else { continue }
            let item = items[index]
            // Two voices on one staff that cross or come within a second: one is drawn a head width (1.7 spaces for a
            // whole note) beside the other, but starts with it. Notes one after the other in one voice can stand as close.
            let isBeside = column.contains { other in
                guard item.x - other.x < gap * voicesTogether else { return false }
                guard other.staff == item.staff, other.isStemUp == nil || other.isStemUp != item.isStemUp,
                      let low = item.notes.map(\.diatonic).min(), let high = item.notes.map(\.diatonic).max(),
                      let otherLow = other.notes.map(\.diatonic).min(), let otherHigh = other.notes.map(\.diatonic).max() else { return false }
                return low <= otherHigh + 1 && otherLow <= high + 1
            }
            // A note right above or below another starts with it, also with one drawn beside its voice. On its own staff
            // it stands right above the notes of the beat.
            let isAligned = column.contains { item.x - $0.x <= gap * together }
                && column.allSatisfy { $0.staff != item.staff || item.x - $0.x <= gap * together }
            if !isAligned, !isBeside {
                if let columnX = column.first?.x {
                    guard var next = ends.filter({ $0 > time + 0.001 }).min() else { return nil }
                    if byDistance, let previous, let voice = voice(item) {
                        let estimate = ((time + Double((item.x - columnX) / (columnX - previous.x)) * (time - previous.time)) * 2).rounded() / 2
                        // A note starts after the one before it in its voice.
                        if estimate > time, estimate < next, voiceEnds[voice, default: 0] <= estimate + 0.001 { next = estimate }
                    }
                    previous = (columnX, time)
                    time = next
                }
                column = []
            }
            column.append(item)
            times[index] = time
            ends.append(time + beats)
            if let voice = voice(item) { voiceEnds[voice] = max(voiceEnds[voice, default: 0], time + beats) }
        }
        return (times, ends.max() ?? 0)
    }

    /// Marks the note that a tie curve leads to: the next note on the same line or space, right when the first one ends.
    static func tie(_ notes: inout [TimedNote]) {
        for index in notes.indices where notes[index].note.tieStart {
            let from = notes[index]
            if let next = notes.firstIndex(where: {
                $0.staff == from.staff && $0.note.diatonic == from.note.diatonic && abs($0.start - from.end) < 0.001
            }) {
                notes[next].tied = true
                // The accidental of the first note holds for the tied one, also over the bar line.
                notes[next].note.midi = from.note.midi
            }
        }
    }

    /// The notes of one hand as one voice: notes that start together are one chord, lasting until the next chord.
    static func oneVoice(_ notes: [TimedNote]) -> [ScoreEvent] {
        let onsets = Set(notes.map(\.start)).sorted()
        var events: [ScoreEvent] = []
        for (start, following) in zip(onsets, onsets.dropFirst().map(Optional.some) + [nil]) {
            let here = notes.filter { $0.start == start }
            let end = min(here.map(\.end).max()!, following ?? .infinity)
            let allTied = here.allSatisfy(\.tied)
            let midi = Set(here.filter { allTied || !$0.tied }.map(\.note.midi)).sorted()
            // A tie only holds when it continues the event right before it, else the note is played again.
            let before = events.last
            let tied = allTied && before?.midi == midi && before.map { $0.start + $0.beats } == start
            events.append(ScoreEvent(start: start, beats: end - start, midi: midi, hand: .right, finger: nil, tie: tied ? true : nil))
        }
        return events
    }

    /// Splits an event at bar lines and into the lengths the sheet music can draw, tied together.
    /// `barEnd` gives the end of the bar a beat is in.
    static func split(_ event: ScoreEvent, hand: ScoreEvent.Hand, barEnd: (Double) -> Double) -> [ScoreEvent] {
        var pieces: [ScoreEvent] = [], start = event.start
        let end = event.start + event.beats
        while start < end - 0.001 {
            let barEnd = barEnd(start)
            let length = [4, 3, 2, 1.5, 1, 0.75, 0.5, 0.25].first { $0 <= min(end, barEnd) - start + 0.001 } ?? 0.25
            let tied = event.tie == true || !pieces.isEmpty
            pieces.append(ScoreEvent(start: start, beats: length, midi: event.midi, hand: hand, finger: nil, tie: tied ? true : nil))
            start += length
        }
        return pieces
    }

    /// The biggest lines among the big lines above a system: a title over its subtitle, but no banner far above.
    /// Chord names and tempo words right above the staff are skipped, and so is a song number apart from the title.
    /// With no big text, the biggest text is the title.
    /// shortcut: a banner less than 2x the title size above it is taken as the title, upgrade when a book does that.
    /// shortcut: a chord name higher than one staff height, over notes on ledger lines, can be taken as the title, upgrade when a book does that.
    static func title(in heading: [Word], above staff: Staff, bigSize: CGFloat) -> (text: String, size: CGFloat)? {
        let letters = heading.filter { $0.text.contains(where: \.isLetter) && $0.y > staff.top + 4 * staff.gap }
        guard let biggest = letters.map(\.size).max() else { return nil }
        var block: [Word] = []
        for word in letters.filter({ $0.size >= min(bigSize, biggest) }).sorted(by: { $0.y < $1.y }) {
            if let below = block.last, word.y - below.y > below.size * 2 { break }
            block.append(word)
        }
        let size = block.map(\.size).max()!
        var lines: [[Word]] = []
        for word in block.filter({ $0.size == size }).sorted(by: { $0.y > $1.y }) {
            if let above = lines.last?.last, above.y - word.y < size / 2 {
                lines[lines.count - 1].append(word)
            } else {
                lines.append([word])
            }
        }
        let text = lines.map { line in
            var pieces: [[Word]] = []
            for word in line.sorted(by: { $0.x < $1.x }) {
                if let last = pieces.last?.last, word.x - last.endX < size * 2 {
                    pieces[pieces.count - 1].append(word)
                } else {
                    pieces.append([word])
                }
            }
            return pieces.max { $0.count < $1.count }!.map(\.text).joined(separator: " ")
        }
        return (text.joined(separator: " "), size)
    }

    /// A metronome mark like "♩ = 70" above the first staff.
    static func tempo(in words: [Word], aboveY top: CGFloat) -> Int? {
        tempoMarks(in: words, aboveY: top).first?.tempo
    }

    /// The metronome marks like "♩ = 120" in the text above `top`, with the x where each starts.
    /// shortcut: the note before "=" is taken as a quarter; a dotted quarter mark in 6/8 comes out too slow, upgrade when a song does that.
    static func tempoMarks(in words: [Word], aboveY top: CGFloat) -> [(x: CGFloat, tempo: Int)] {
        let lines = Dictionary(grouping: words.filter { $0.y > top }) { ($0.y / 2).rounded() }
        return lines.sorted { $0.key < $1.key }.flatMap { line in
            // "= 120", "=120" or "♩=120", with the x of the word that holds the "=".
            let words = line.value.sorted { $0.x < $1.x }
            return words.indices.compactMap { index -> (x: CGFloat, tempo: Int)? in
                guard let equals = words[index].text.firstIndex(of: "=") else { return nil }
                let text = ([String(words[index].text[equals...])] + words[(index + 1)...].prefix(1).map(\.text)).joined(separator: " ")
                return text.firstMatch(of: /^=\s*(\d{2,3})/).flatMap { Int($0.1) }.map { (words[index].x, $0) }
            }
        }
    }
}

// MARK: - Music symbols

extension SheetMusicPDF {
nonisolated enum Symbol: Equatable {
    /// Beats before beams, flags and dots.
    case head(Double)
    /// nil for a whole-bar rest.
    case rest(Double?)
    /// The diatonic number of the bottom staff line: 30 (E4) for treble, 18 (G2) for bass.
    case clef(Int)
    /// +1 sharp, -1 flat, 0 natural.
    case accidental(Int)
    case dot
    case flag(Int)
    case digit(Int)
    case commonTime
    case cutTime

    init?(_ glyph: PDFPageContent.Glyph) {
        guard !glyph.font.contains("Text"), !glyph.font.contains("Chord") else { return nil }
        let symbol = glyph.font.hasPrefix("Opus") ? Self.opus[glyph.text] : Self.smufl[glyph.text]
        guard let symbol else { return nil }
        // OpusSpecialStd has no rests. Sibelius draws a breath mark with its "≈", the text of a sixteenth rest in OpusStd.
        if case .rest = symbol, glyph.font.hasPrefix("OpusSpecial") { return nil }
        self = symbol
    }

    static let opus: [String: Symbol] = [
        "œ": .head(1), "˙": .head(2), "w": .head(4),
        // Diamond heads, for the notes of the instruments. "~" is the whole note of OpusSpecialStd.
        "‚": .head(1), "O": .head(2), "~": .head(4),
        "∑": .rest(nil), "Ó": .rest(2), "Œ": .rest(1), "‰": .rest(0.5), "≈": .rest(0.25),
        "&": .clef(30), "?": .clef(18), "#": .accidental(1), "b": .accidental(-1), "n": .accidental(0),
        "™": .dot, "j": .flag(1), "J": .flag(1), "r": .flag(2), "R": .flag(2), "c": .commonTime, "C": .cutTime,
    ].merging((0...9).map { (String($0), .digit($0)) }) { first, _ in first }

    /// Code points from the SMuFL specification, https://w3c.github.io/smufl/latest/
    static let smufl: [String: Symbol] = [
        "\u{E0A4}": .head(1), "\u{E0A3}": .head(2), "\u{E0A2}": .head(4),
        "\u{E4E3}": .rest(nil), "\u{E4E4}": .rest(2), "\u{E4E5}": .rest(1), "\u{E4E6}": .rest(0.5), "\u{E4E7}": .rest(0.25), "\u{E4E8}": .rest(0.125),
        "\u{E050}": .clef(30), "\u{E062}": .clef(18), "\u{E262}": .accidental(1), "\u{E260}": .accidental(-1), "\u{E261}": .accidental(0),
        "\u{E1E7}": .dot, "\u{E240}": .flag(1), "\u{E241}": .flag(1), "\u{E242}": .flag(2), "\u{E243}": .flag(2), "\u{E244}": .flag(3), "\u{E245}": .flag(3),
        "\u{E08A}": .commonTime, "\u{E08B}": .cutTime,
    ].merging((0...9).map { (String(UnicodeScalar(0xE080 + $0)!), .digit($0)) }) { first, _ in first }
}

nonisolated struct Mark {
    let symbol: Symbol
    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let size: CGFloat
}

nonisolated struct Staff {
    let bottom: CGFloat
    let gap: CGFloat
    let minX: CGFloat
    let maxX: CGFloat
    var marks: [Mark] = []

    var top: CGFloat { bottom + 4 * gap }
    /// Where the first note or rest stands. Clef, key and time signature come before it.
    var firstTimedX: CGFloat {
        marks.filter { switch $0.symbol { case .head, .rest: true; default: false } }.map(\.x).min() ?? maxX
    }

    func distance(toY y: CGFloat) -> CGFloat { y < bottom ? bottom - y : y > top ? y - top : 0 }

    /// Half staff spaces above the bottom line.
    func step(ofY y: CGFloat) -> Int { Int(((y - bottom) / (gap / 2)).rounded()) }
}

nonisolated struct Word {
    let text: String
    let x: CGFloat
    let endX: CGFloat
    let y: CGFloat
    let size: CGFloat
}

/// A note as read, before the bars are put in a row.
nonisolated struct ReadNote {
    var midi: Int
    let diatonic: Int
    var tieStart = false
}

/// Notes or a rest that start together on one staff: a chord on one stem, a whole note or a rest.
nonisolated struct Item {
    let staff: Int
    let x: CGFloat
    /// nil for a whole-bar rest.
    let beats: Double?
    var notes: [ReadNote] = []
    /// nil for a whole note or a rest.
    var isStemUp: Bool? = nil
    /// The beats with a dot that stands past the head of another voice drawn beside it, when that adds one.
    var besideBeats: Double? = nil
}

nonisolated struct TimedNote {
    let start: Double
    let end: Double
    var note: ReadNote
    let staff: Int
    var tied = false
}

    // MARK: - Pages and systems

/// The staves of one page, grouped into systems, with the music symbols on each staff.
nonisolated struct PageMusic {
    let systems: [[Staff]]

    init(_ content: PDFPageContent) {
        var staves = Self.staves(in: content.paths)
        guard !staves.isEmpty else { systems = []; return }
        var marks = content.glyphs.compactMap { glyph in
            Symbol(glyph).map { symbol in
                // The font advance of a notehead can be much wider than the head. SMuFL heads are 1.18 staff spaces wide, 1.69 for a whole note, and 1 em is 4 spaces.
                // Finale can give a rest an advance of 2 em. The widest Opus rest is 0.37 em.
                let width = switch symbol {
                case .head(4): glyph.size * 0.42
                case .head: glyph.size * 0.295
                case .rest: min(glyph.width, glyph.size * 0.37)
                default: glyph.width
                }
                return Mark(symbol: symbol, x: glyph.origin.x, y: glyph.origin.y, width: width, size: glyph.size)
            }
        }
        // Grace notes are smaller. Clef changes and some rests are smaller too, but they count.
        let sizes = marks.filter { if case .head = $0.symbol { true } else { false } }.map(\.size).sorted()
        if !sizes.isEmpty {
            marks.removeAll { mark in
                switch mark.symbol {
                case .clef, .rest: false
                default: mark.size < sizes[sizes.count / 2] * 0.85
                }
            }
        }
        let byDistance = { (y: CGFloat) in
            staves.indices.sorted { a, b in
                (staves[a].distance(toY: y), abs(y - staves[a].bottom)) < (staves[b].distance(toY: y), abs(y - staves[b].bottom))
            }
        }
        // A note far below one staff can be nearer to the staff under it. The ledger lines between the note and
        // its own staff show where it belongs.
        let ledgers = content.paths.map(\.bounds).filter { $0.height < 1 && $0.width < 30 }
        func hasLedgers(_ head: Mark, toward staff: Staff) -> Bool {
            let distance = staff.distance(toY: head.y)
            guard distance > staff.gap, distance < staff.gap * 6 else { return false }
            let towardStaff: CGFloat = head.y < staff.bottom ? 1 : -1
            return ledgers.contains { ledger in
                let offset = (ledger.midY - head.y) * towardStaff
                return ledger.minX < head.x + head.width / 2 && ledger.maxX > head.x + head.width / 2 && offset > staff.gap * 0.3 && offset < staff.gap * 1.2
            }
        }
        var heads: [(mark: Mark, staff: Int)] = []
        for mark in marks {
            guard case .head = mark.symbol else { continue }
            let candidates = byDistance(mark.y)
            let index = candidates.first { hasLedgers(mark, toward: staves[$0]) } ?? candidates[0]
            staves[index].marks.append(mark)
            heads.append((mark, index))
        }
        // Dots and signs outside the staves go with the nearest note.
        for mark in marks {
            if case .head = mark.symbol { continue }
            var index = byDistance(mark.y)[0]
            if staves[index].distance(toY: mark.y) > staves[index].gap,
               let head = heads.min(by: { hypot($0.mark.x - mark.x, $0.mark.y - mark.y) < hypot($1.mark.x - mark.x, $1.mark.y - mark.y) }) {
                index = head.staff
            }
            if staves[index].distance(toY: mark.y) < staves[index].gap * 8 { staves[index].marks.append(mark) }
        }
        var systems: [[Staff]] = []
        for staff in staves {
            // Staves of one system are joined by a line or brace across the space between them.
            if let upper = systems.last?.last, content.paths.contains(where: {
                $0.bounds.minY <= staff.top + 0.5 && $0.bounds.maxY >= upper.bottom - 0.5 && $0.bounds.width < upper.gap * 3
            }) {
                systems[systems.count - 1].append(staff)
            } else {
                systems.append([staff])
            }
        }
        self.systems = systems
    }

    /// Five long horizontal lines with even space between them, top to bottom.
    static func staves(in paths: [PDFPageContent.Path]) -> [Staff] {
        var rows: [CGRect] = []
        // MuseScore draws the staff lines bar by bar, so lines at the same height join into one.
        for line in paths.map(\.bounds).filter({ $0.height < 1 && $0.width > 30 }).sorted(by: { $0.midY > $1.midY }) {
            if let last = rows.last, abs(last.midY - line.midY) < 0.3 {
                rows[rows.count - 1] = last.union(line)
            } else {
                rows.append(line)
            }
        }
        var staves: [Staff] = [], index = 0
        while index + 4 < rows.count {
            let five = Array(rows[index..<index + 5])
            let gaps = zip(five, five.dropFirst()).map { $0.midY - $1.midY }
            let gap = (five[0].midY - five[4].midY) / 4
            if gap > 2, gaps.allSatisfy({ abs($0 - gap) < gap * 0.1 }) {
                staves.append(Staff(bottom: five[4].midY, gap: gap, minX: five.map(\.minX).min()!, maxX: five.map(\.maxX).max()!))
                index += 5
            } else {
                index += 1
            }
        }
        return staves
    }

    /// The text that is not music, joined into words. A glyph without a Unicode value becomes "\u{FFFD}".
    static func words(in content: PDFPageContent) -> [Word] {
        // A sign like a flat can sit a little higher and be bigger than the letters around it, so first find the lines.
        var lines: [[PDFPageContent.Glyph]] = []
        // OpusTextStd writes tempo marks like "♩ = 120": its letters are note symbols, its digits and signs text.
        let isText = { (glyph: PDFPageContent.Glyph) in
            !glyph.font.hasPrefix("Opus") || glyph.font.contains("Text") && !glyph.text.contains(where: \.isLetter)
        }
        for glyph in content.glyphs.filter({ Symbol($0) == nil && isText($0) }).sorted(by: { $0.origin.y > $1.origin.y }) {
            if let first = lines.last?.first, first.origin.y - glyph.origin.y < first.size / 2 {
                lines[lines.count - 1].append(glyph)
            } else {
                lines.append([glyph])
            }
        }
        var words: [Word] = []
        for line in lines {
            var last: Word?
            for glyph in line.sorted(by: { $0.origin.x < $1.origin.x }) {
                // Some Finale lead sheets draw the signs of a chord name with a symbol font: the sharp, like in "F♯m", as
                // an "L", the flat as two glyphs without text on top of each other.
                let isSign = glyph.font.contains("WtUtSerif")
                if isSign, glyph.text.isEmpty, last?.text.hasSuffix("♭") == true { continue }
                let text = isSign && glyph.text == "L" ? "♯" : isSign && glyph.text.isEmpty ? "♭" : glyph.text.isEmpty ? "\u{FFFD}" : glyph.text
                if text.allSatisfy(\.isWhitespace) {
                    last = nil
                } else if let word = last, glyph.origin.x - word.endX < word.size * 0.1 {
                    last = Word(text: word.text + text, x: word.x, endX: glyph.origin.x + glyph.width, y: word.y, size: word.size)
                    words[words.count - 1] = last!
                } else {
                    last = Word(text: text, x: glyph.origin.x, endX: glyph.origin.x + glyph.width, y: glyph.origin.y, size: glyph.size)
                    words.append(last!)
                }
            }
        }
        return words
    }
}

/// The music of one system: its bars with the notes and rests of all its staves, and what stands at its start.
nonisolated struct SystemMusic {
    let staffCount: Int
    let gap: CGFloat
    let top: CGFloat
    var bars: [[Item]] = []
    var timeSignature: [Int]?
    /// Sharps as a positive number, flats as a negative one.
    var fifths = 0
    /// A new key or time signature inside the line, by the index of the bar it starts.
    var changes: [Int: (fifths: Int?, timeSignature: [Int]?)] = [:]
    /// The indexes of the bars that end with a repeat sign.
    var repeatEnds: Set<Int> = []
    var chords: [(x: CGFloat, name: String)]? = []

    /// `words` are the words of the whole page, see `PageMusic.words(in:)`.
    init(staves: [Staff], page: PDFPageContent, words: [Word], clefs: inout [Int]) throws {
        guard staves.count <= 2 else {
            throw SheetMusicPDF.ReadError("This music has \(staves.count) staves played together. MeasureUp imports a melody on one staff or piano music on two.")
        }
        staffCount = staves.count
        gap = staves[0].gap
        top = staves[0].top
        let verticals = page.paths.filter { !$0.hasCurves && $0.bounds.width < gap && $0.bounds.height > gap * 1.5 }
        let barLines = Self.barLines(in: verticals, staff: staves[0])
        let boundaries = [staves[0].minX] + barLines + (barLines.last.map { $0 < staves[0].maxX - gap * 2 } ?? true ? [staves[0].maxX] : [])
        bars = Array(repeating: [], count: boundaries.count - 1)
        let stems = verticals.filter { path in path.bounds.width < gap * 0.3 && path.bounds.height < gap * 12 && !barLines.contains { abs($0 - path.bounds.midX) < 0.01 } }
        let beams = page.paths.filter { Self.beamThickness($0).map { (gap * 0.3...gap * 0.9).contains($0) } ?? false }
        let curves = page.paths.filter { $0.hasCurves && $0.bounds.width > gap && $0.bounds.height < gap * 3 }

        clefs += Array(repeating: 0, count: max(0, staves.count - clefs.count))
        var rawChanges: [(x: CGFloat, fifths: Int?, timeSignature: [Int]?)] = []
        for (staffIndex, staff) in staves.enumerated() {
            let heads = staff.marks.filter { if case .head = $0.symbol { true } else { false } }
            let rests = staff.marks.filter { if case .rest = $0.symbol { true } else { false } }
            let firstTimedX = staff.firstTimedX
            let clefMarks = staff.marks.compactMap { mark in if case .clef(let bottom) = mark.symbol { (x: mark.x, bottom: bottom) } else { nil } }.sorted { $0.x < $1.x }
            func clef(atX x: CGFloat) -> Int { clefMarks.last { $0.x < x }?.bottom ?? clefs[staffIndex] }
            guard let startClef = clefMarks.first?.bottom ?? (clefs[staffIndex] == 0 ? nil : clefs[staffIndex]) else {
                throw SheetMusicPDF.ReadError("MeasureUp found no clef at the start of the music.")
            }
            clefs[staffIndex] = clefMarks.last?.bottom ?? startClef

            // The key signature: accidentals between the clef and the first note, in the order of sharps or flats.
            let startAccidentals = staff.marks.filter { mark in
                if case .accidental = mark.symbol { mark.x > (clefMarks.first?.x ?? staff.minX) && mark.x < firstTimedX } else { false }
            }.sorted { $0.x < $1.x }
            func letter(of mark: Mark) -> Int { (clef(atX: mark.x) + staff.step(ofY: mark.y)) % 7 }
            func keySignature(_ marks: [Mark]) -> [Mark] {
                var keyMarks: [Mark] = []
                for mark in marks {
                    guard case .accidental(let sign) = mark.symbol, sign != 0 else { break }
                    let order = sign > 0 ? [3, 0, 4, 1, 5, 2, 6] : [6, 2, 5, 1, 4, 0, 3]
                    guard keyMarks.count < 7, order[keyMarks.count] == letter(of: mark), keyMarks.allSatisfy({ $0.symbol == mark.symbol }) else { break }
                    keyMarks.append(mark)
                }
                return keyMarks
            }
            let keyMarks = keySignature(startAccidentals)
            let keyFifths = Self.fifths(of: keyMarks)

            // A new key inside the line stands right after a bar line: naturals that cancel the old key, then the new sharps or flats.
            let allAccidentals = staff.marks.filter { if case .accidental = $0.symbol { true } else { false } }.sorted { $0.x < $1.x }
            var keyChanges: [(x: CGFloat, fifths: Int)] = [], changeMarks = keyMarks
            for line in barLines {
                var run: [Mark] = []
                for mark in allAccidentals where mark.x > line && mark.x - (run.last?.x ?? line) < gap * (run.isEmpty ? 3 : 1.5) { run.append(mark) }
                // Naturals cancel the signs of the old key, then the new sharps or flats follow. Signs after them belong to the notes.
                let old = Self.signature(fifths: keyChanges.last?.fifths ?? keyFifths), oldLetters = Set(old.indices.filter { old[$0] != 0 })
                let naturals = Array(run.prefix { $0.symbol == .accidental(0) }.prefix(oldLetters.count))
                let key = naturals + keySignature(Array(run.dropFirst(naturals.count)))
                // The signs of a key stand side by side. One sign before a note on its line or space belongs to the note.
                guard !key.isEmpty, naturals.isEmpty || Set(naturals.map(letter(of:))) == oldLetters,
                      zip(key, key.dropFirst()).allSatisfy({ $1.x - $0.x > gap * 0.5 }),
                      key.count > 1 || !heads.contains(where: { $0.x > key[0].x && $0.x < key[0].x + gap * 4 && abs($0.y - key[0].y) < gap * 0.35 })
                else { continue }
                keyChanges.append((line, Self.fifths(of: Array(key.dropFirst(naturals.count)))))
                changeMarks += key
            }
            if staffIndex == 0 {
                fifths = keyFifths
                timeSignature = Self.timeSignature(staff.marks.filter { $0.x < firstTimedX })
                chords = Self.chordNames(above: staff, in: words)
                let laterDigits = staff.marks.filter { mark in
                    switch mark.symbol { case .digit, .commonTime, .cutTime: mark.x > firstTimedX; default: false }
                }.sorted { $0.x < $1.x }
                let timeChanges = laterDigits.reduce(into: [[Mark]]()) { columns, mark in
                    if let last = columns.last?.last, mark.x - last.x < gap * 1.5 { columns[columns.count - 1].append(mark) } else { columns.append([mark]) }
                }.compactMap { column in Self.timeSignature(column).map { (x: column[0].x, timeSignature: $0) } }
                rawChanges = keyChanges.map { ($0.x, $0.fifths, nil) } + timeChanges.map { ($0.x, nil, $0.timeSignature) }
            }
            let accidentals = staff.marks.filter { mark in
                if case .accidental = mark.symbol { !changeMarks.contains { $0.x == mark.x && $0.y == mark.y } } else { false }
            }
            let dots = staff.marks.filter { $0.symbol == .dot }
            let flags = staff.marks.compactMap { mark in if case .flag(let count) = mark.symbol { (mark, count) } else { nil } }

            // Heads on one stem are one chord. Whole notes have no stem: they group when they stand above each other.
            // Two voices on one note draw its head twice, each on the stem of its voice.
            var groups: [Int: [Mark]] = [:], stemless: [[Mark]] = []
            for head in heads {
                if case .head(4) = head.symbol {
                    if let index = stemless.firstIndex(where: { abs($0[0].x - head.x) < gap * 0.5 }) { stemless[index].append(head) } else { stemless.append([head]) }
                } else if let stem = Self.stem(of: head, in: stems, gap: gap, excluding: Set(groups.filter { $0.value.contains { abs($0.x - head.x) < gap * 0.3 && abs($0.y - head.y) < gap * 0.3 } }.keys))
                            ?? Self.stem(of: head, in: stems, gap: gap) {
                    groups[stem, default: []].append(head)
                } else {
                    throw SheetMusicPDF.ReadError("MeasureUp found a note without a stem and cannot tell how long it is.")
                }
            }
            var items: [(x: CGFloat, beats: Double?, heads: [Mark], isStemUp: Bool?, besideBeats: Double?)] = stemless.map { group in
                (group.map(\.x).min()!, 4 * Self.dotFactor(group, dots: dots, gap: gap), group, nil, 4 * Self.dotFactor(group, dots: dots, gap: gap, others: heads))
            }
            for (stemIndex, group) in groups {
                guard case .head(let base) = group[0].symbol else { continue }
                var beats = base
                let stem = stems[stemIndex].bounds
                let headY = group.map(\.y).reduce(0, +) / CGFloat(group.count)
                let isStemUp = headY - stem.minY < stem.maxY - headY
                if base == 1 {
                    let farY = isStemUp ? stem.maxY : stem.minY
                    let beamCount = beams.filter { beam in
                        let bounds = beam.bounds
                        guard stem.midX > bounds.minX - gap * 0.3, stem.midX < bounds.maxX + gap * 0.3 else { return false }
                        let y = Self.beamCenter(beam, atX: stem.midX)
                        return y > stem.minY - gap * 0.6 && y < stem.maxY + gap * 0.6
                    }.count
                    let flagCount = flags.filter { abs($0.0.x - stem.midX) < gap * 0.8 && abs($0.0.y - farY) < gap * 2 }.map(\.1).reduce(0, +)
                    beats = 1 / pow(2, Double(beamCount + flagCount))
                }
                // A head a second from another is drawn on the other side of the stem. The heads on the usual side,
                // left of a stem that goes up and right of one that goes down, line up with the other notes of the beat.
                let usual = group.filter { isStemUp == ($0.x + $0.width / 2 < stem.midX) }
                items.append(((usual.isEmpty ? group : usual).map(\.x).min()!, beats * Self.dotFactor(group, dots: dots, gap: gap), group, isStemUp,
                              beats * Self.dotFactor(group, dots: dots, gap: gap, others: heads)))
            }
            // A rest under a notehead is left over from a voice the engraver hid.
            for rest in rests where !heads.contains(where: { abs($0.x - rest.x) < gap * 0.5 && abs($0.y - rest.y) < gap * 0.75 }) {
                guard case .rest(let beats) = rest.symbol else { continue }
                items.append((rest.x, beats.map { $0 * Self.dotFactor([rest], dots: dots, gap: gap, height: 1) }, [], nil, nil))
            }

            // Pitches, bar by bar from left to right: an accidental holds for the rest of the bar on its line or space.
            var barAlterations: [Int: [Int: Int]] = [:], usedAccidentals: [CGPoint] = []
            for item in items.sorted(by: { $0.x < $1.x }) {
                let bar = min(boundaries.lastIndex { $0 < item.x } ?? 0, bars.count - 1)
                var notes: [ReadNote] = []
                for head in item.heads.sorted(by: { $0.y < $1.y }) {
                    let diatonic = clef(atX: head.x) + staff.step(ofY: head.y)
                    let accidental = accidentals.filter { $0.x < head.x && $0.x > head.x - gap * 4 && abs($0.y - head.y) < gap * 0.35 }.max { $0.x < $1.x }
                    if let accidental, case .accidental(let alteration) = accidental.symbol {
                        barAlterations[bar, default: [:]][diatonic] = alteration
                        usedAccidentals.append(CGPoint(x: accidental.x, y: accidental.y))
                    }
                    let alteration = barAlterations[bar]?[diatonic] ?? Self.signature(fifths: keyChanges.last { $0.x < head.x }?.fifths ?? keyFifths)[diatonic % 7]
                    let midi = 12 * (diatonic / 7 + 1) + [0, 2, 4, 5, 7, 9, 11][diatonic % 7] + alteration
                    let tieStart = curves.contains { curve in
                        let start = curve.points.min { $0.x < $1.x }!
                        return start.x > head.x + head.width * 0.3 && start.x < head.x + head.width + gap * 1.2 && abs(start.y - head.y) < gap * 1.2
                            && !item.heads.contains { $0.y != head.y && abs(start.y - $0.y) < abs(start.y - head.y) }
                    }
                    notes.append(ReadNote(midi: midi, diatonic: diatonic, tieStart: tieStart))
                }
                bars[bar].append(Item(staff: staffIndex, x: item.x, beats: item.beats, notes: notes, isStemUp: item.isStemUp,
                                    besideBeats: item.besideBeats == item.beats ? nil : item.besideBeats))
            }
            if accidentals.contains(where: { $0.x > firstTimedX && $0.x < (barLines.last ?? staff.maxX) && !usedAccidentals.contains(CGPoint(x: $0.x, y: $0.y)) }) {
                throw SheetMusicPDF.ReadError("MeasureUp found a sharp or flat next to no note, and cannot tell what it changes.")
            }
        }
        // Space after the last bar line, like a new key signature at the end of a line, holds no bar.
        bars.removeAll { $0.isEmpty }
        // A change after the last bar line only shows what the next line starts with.
        for change in rawChanges {
            guard let bar = bars.firstIndex(where: { $0.allSatisfy { $0.x > change.x } }) else { continue }
            changes[bar] = (change.fifths ?? changes[bar]?.fifths, change.timeSignature ?? changes[bar]?.timeSignature)
        }
        // A repeat sign: two dots right before a bar line, in the spaces above and below the middle line.
        let middle = staves[0].bottom + 2 * gap
        let dots = staves[0].marks.filter { $0.symbol == .dot && abs(abs($0.y - middle) - gap / 2) < gap * 0.25 }
        for line in barLines {
            let repeatDots = dots.filter { line - $0.x > 0 && line - $0.x < gap * 1.5 }
            if Set(repeatDots.map { $0.y > middle }).count == 2, let bar = bars.lastIndex(where: { $0.allSatisfy { $0.x < line } }) {
                repeatEnds.insert(bar)
            }
        }
    }

    static func fifths(of keySignature: [Mark]) -> Int {
        keySignature.isEmpty ? 0 : (keySignature[0].symbol == .accidental(1) ? keySignature.count : -keySignature.count)
    }

    /// The alteration of each letter, C to B, in a key with these fifths.
    static func signature(fifths: Int) -> [Int] {
        var signature = [Int](repeating: 0, count: 7)
        for letter in (fifths > 0 ? [3, 0, 4, 1, 5, 2, 6] : [6, 2, 5, 1, 4, 0, 3]).prefix(abs(fifths)) { signature[letter] = fifths > 0 ? 1 : -1 }
        return signature
    }

    /// The x of each bar line, without the line at the start of the system.
    static func barLines(in verticals: [PDFPageContent.Path], staff: Staff) -> [CGFloat] {
        let heads = staff.marks.filter { if case .head = $0.symbol { true } else { false } }
        let xs = verticals.map(\.bounds).filter { line in
            line.minY <= staff.bottom + staff.gap * 0.5 && line.maxY >= staff.top - staff.gap * 0.5 && line.midX > staff.minX + staff.gap
                // A long stem can cross the whole staff too, but it has a note at one end.
                && !heads.contains { head in
                    (abs(line.midX - head.x) < staff.gap * 0.5 || abs(line.midX - head.x - head.width) < staff.gap * 0.5)
                        && min(abs(head.y - line.minY), abs(head.y - line.maxY)) < staff.gap
                }
        }.map(\.midX).sorted()
        // Double and final bar lines are two lines close together.
        return xs.reduce(into: []) { lines, x in if lines.last.map({ x - $0 > staff.gap * 1.5 }) ?? true { lines.append(x) } }
    }

    /// The stem a notehead sits on: a vertical line at its left or right edge that reaches past it.
    static func stem(of head: Mark, in stems: [PDFPageContent.Path], gap: CGFloat, excluding taken: Set<Int> = []) -> Int? {
        stems.indices.filter { index in
            let stem = stems[index].bounds
            guard !taken.contains(index) else { return false }
            return stem.midX > head.x - gap * 0.4 && stem.midX < head.x + head.width + gap * 0.4
                && head.y > stem.minY - gap * 0.6 && head.y < stem.maxY + gap * 0.6
                && max(stem.maxY - head.y, head.y - stem.minY) > gap * 1.5
        }.min { index, other in
            func distance(_ stem: CGRect) -> CGFloat { min(abs(stem.midX - head.x), abs(stem.midX - head.x - head.width)) }
            return distance(stems[index].bounds) < distance(stems[other].bounds)
        }
    }

    /// The thickness of a filled shape with straight vertical ends, like a beam. nil for other shapes.
    static func beamThickness(_ path: PDFPageContent.Path) -> CGFloat? {
        let bounds = path.bounds
        guard !path.hasCurves, path.points.count >= 4, bounds.width > 0 else { return nil }
        let left = path.points.filter { $0.x < bounds.minX + 0.3 }.map(\.y)
        let right = path.points.filter { $0.x > bounds.maxX - 0.3 }.map(\.y)
        guard left.count >= 2, right.count >= 2 else { return nil }
        let thickness = left.max()! - left.min()!
        return abs(thickness - (right.max()! - right.min()!)) < 0.3 ? thickness : nil
    }

    static func beamCenter(_ beam: PDFPageContent.Path, atX x: CGFloat) -> CGFloat {
        let bounds = beam.bounds
        func middle(_ ys: [CGFloat]) -> CGFloat { (ys.max()! + ys.min()!) / 2 }
        let left = middle(beam.points.filter { $0.x < bounds.minX + 0.3 }.map(\.y))
        let right = middle(beam.points.filter { $0.x > bounds.maxX - 0.3 }.map(\.y))
        return left + (right - left) * (x - bounds.minX) / bounds.width
    }

    /// 1.5 for one dot right of a head, 1.75 for two. Without dots right of the head, the dots can stand right of one
    /// of the `others` heads drawn beside it.
    static func dotFactor(_ heads: [Mark], dots: [Mark], gap: CGFloat, height: CGFloat = 0.7, others: [Mark] = []) -> Double {
        func count(rightOf right: CGFloat, _ head: Mark, height: CGFloat, nearerThan neighbours: [Mark] = []) -> Int {
            // A double dot is two dots side by side. The dots of the other heads of a chord stand above each other.
            dots.filter { dot in
                dot.x > right - head.width * 0.2 && dot.x < right + gap * 1.6 && abs(dot.y - head.y) < gap * height
                    && !neighbours.contains { abs($0.y - dot.y) < abs(head.y - dot.y) }
            }
                .map(\.x).sorted().reduce(into: [CGFloat]()) { columns, x in if columns.last.map({ x - $0 > gap * 0.3 }) ?? true { columns.append(x) } }
                .count
        }
        let count = heads.map { head in
            let beside = others.filter { $0.x > head.x + head.width * 0.5 && $0.x < head.x + head.width + gap }.map { $0.x + $0.width }.max()
            // Beside another voice, a dot is the head's own when no other head near it stands closer to the dot. A dot
            // moves to the space above or below a head on a line.
            let neighbours = others.filter { abs($0.x - head.x) < head.width + gap && ($0.x != head.x || $0.y != head.y) }
            return max(count(rightOf: head.x + head.width, head, height: height),
                       beside.map { count(rightOf: $0, head, height: height, nearerThan: neighbours) } ?? 0)
        }.max() ?? 0
        return 2 - pow(0.5, Double(min(count, 2)))
    }

    static func timeSignature(_ marks: [Mark]) -> [Int]? {
        if marks.contains(where: { $0.symbol == .commonTime }) { return [4, 4] }
        if marks.contains(where: { $0.symbol == .cutTime }) { return [2, 2] }
        let digits = marks.compactMap { mark in if case .digit(let value) = mark.symbol { (mark, value) } else { nil } }
        guard let middle = digits.map(\.0.y).max().map({ ($0 + digits.map(\.0.y).min()!) / 2 }) else { return nil }
        func number(_ part: [(Mark, Int)]) -> Int? { Int(part.sorted { $0.0.x < $1.0.x }.map { String($0.1) }.joined()) }
        guard let beats = number(digits.filter { $0.0.y > middle }), let unit = number(digits.filter { $0.0.y < middle }) else { return nil }
        return [beats, unit]
    }

    /// Words like "D7", "Am" or "C/G" just above the staff. With two rows, like guitar chords for a capo above
    /// the chords that sound, the row next to the staff. nil when a chord has a sign that cannot be read.
    /// Solfège names like "Fa♯m" or "Do/Mi" come back with letters: "F♯m", "C/E".
    static func chordNames(above staff: Staff, in words: [Word]) -> [(x: CGFloat, name: String)]? {
        let candidates = words.map { Word(text: letterNames($0.text), x: $0.x, endX: $0.endX, y: $0.y, size: $0.size) }.filter { word in
            word.y > staff.top + staff.gap * 0.5 && word.y < staff.top + staff.gap * 8 && word.x > staff.minX && word.x < staff.maxX
                && word.text.first.map { "ABCDEFG".contains($0) } == true
        }
        if candidates.contains(where: { $0.text.contains("\u{FFFD}") }) { return nil }
        let chords = candidates.filter { $0.text.wholeMatch(of: /[A-G][#b♯♭]?(m|maj|min|dim|aug|sus|add|M|°|ø|\+|\d)*(\/[A-G][#b♯♭]?)?/) != nil }
        guard let nearest = chords.map(\.y).min() else { return [] }
        return chords.filter { $0.y < nearest + staff.gap }.map { ($0.x, $0.text) }
    }

    /// Italian, French and Spanish sheet music names the notes Do, Re, Mi, Fa, Sol, La and Si.
    static func letterNames(_ text: String) -> String {
        let letters = ["Do": "C", "Re": "D", "Ré": "D", "Mi": "E", "Fa": "F", "Sol": "G", "La": "A", "Si": "B"]
        return text.split(separator: "/", omittingEmptySubsequences: false).map { part in
            letters.first { part.hasPrefix($0.key) }.map { $0.value + part.dropFirst($0.key.count) } ?? String(part)
        }.joined(separator: "/")
    }
}
}
