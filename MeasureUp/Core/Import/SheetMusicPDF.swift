import CoreGraphics
import Foundation
import Synchronization

/// Turns a PDF that notation software exported into a `Score`. It reads the glyphs of the music font and the drawn
/// staff lines, bar lines, stems, beams and ties. A scan has none of these, so it fails like every PDF it cannot
/// read fully: a song with wrong notes is worse than no song.
///
/// The music fonts it knows: Opus (Sibelius, Finale songbooks), Maestro (older Finale versions) and the SMuFL fonts (MuseScore, Dorico).
/// shortcut: repeats, grace notes and lyrics are not read. The music is played once as written.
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
        var staffClefs: [Int] = []
        let systems = try songSystems.map { try SystemMusic(staves: $0.staves, page: $0.page, words: $0.words, clefs: &staffClefs) }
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
        var clefs: [ScoreClef] = [], signs: [ScoreMark] = []
        // The groups like triplets seen so far. Many scores print their number only at the start.
        var knowsTriplets = false
        // Where the next bar as printed starts. A bar can be printed in two parts, before and after a line break.
        var position = 0.0
        var shortBar: (number: Int, length: Double, endsLine: Bool)?
        for (system, songSystem) in zip(systems, songSystems) {
            var columns: [(x: CGFloat, time: Double, end: Double, staff: Int)] = []
            let systemStart = position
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
                    [(0.8, 1.9), (0.8, 2.8), (1.9, 1.9), (1.9, 2.8), (0.25, 1.9), (1.5, 1.9), (0.8, 1.3)].lazy.compactMap {
                        onsets(of: items, barLength: barLength, gap: system.gap, together: $0.0, voicesTogether: $0.1, byDistance: byDistance)
                    }
                }
                let isFull = { (reading: ([Double], Double)) in abs(reading.1 - barLength) < 0.001 }
                // The numbers of triplets are in italics, or in the music font. Other numbers can be fingering, and a number
                // can be left out where the triplets go on. They count only where the bar does not come out full without them.
                let printedBar = bar
                var bar = printedBar.map { $0.inGroup($0.printed()) }
                let strict = onsets(of: bar, barLength: barLength, gap: system.gap)
                var full: ([Double], Double)?
                if printedBar.contains(where: { $0.printedGroup != nil || $0.possibleGroup != nil || $0.unmarkedGroup != nil }) {
                    let shared = Array(Set(printedBar.compactMap(\.sharedNumber?.place)).sorted { $0.x < $1.x }.prefix(4))
                    var others = (0..<1 << shared.count).map { choice in
                        let flipped = Set(shared.indices.filter { choice & 1 << $0 != 0 }.map { shared[$0] })
                        return printedBar.map { $0.inGroup($0.printed(flipped: flipped)) }
                    }
                    others += [printedBar.map { $0.inGroup($0.printed() ?? $0.possibleGroup) }]
                    if knowsTriplets || printedBar.contains(where: { $0.printed()?.first == 3 }) { others.append(printedBar.map { $0.inGroup($0.printed() ?? $0.unmarkedGroup) }) }
                    others.append(printedBar)
                    // The best reading makes the bar full on each staff.
                    let isFullOnEachStaff = { (bar: [Item], reading: ([Double], Double)) in
                        isFull(reading) && Set(bar.map(\.staff)).allSatisfy { staff in
                            zip(bar, reading.0).contains { $0.staff == staff && abs($1 + ($0.beats ?? barLength) - barLength) < 0.001 }
                        }
                    }
                    let best = others.lazy.compactMap { other in readings(other, false).first { isFullOnEachStaff(other, $0) }.map { (other, $0) } }.first
                        ?? others.lazy.compactMap { other in readings(other, false).first(where: isFull).map { (other, $0) } }.first
                    if let best { (bar, full) = best }
                } else {
                    full = readings(bar, false).first(where: isFull)
                }
                // A note can have its dot past the head of another voice drawn beside it.
                let dottedBeside = bar.map { Item(staff: $0.staff, x: $0.x, beats: $0.besideBeats ?? $0.beats, notes: $0.notes, isStemUp: $0.isStemUp, tuplet: $0.tuplet) }
                // Another voice can make the bar full without it, so the voice of the note has to come out full too.
                let voicesAreFull = { (items: [Item], times: [Double]) in
                    bar.indices.filter { bar[$0].besideBeats != nil }.allSatisfy { index in
                        items.indices.contains {
                            items[$0].staff == items[index].staff && items[$0].isStemUp == items[index].isStemUp
                                && abs(times[$0] + (items[$0].beats ?? barLength) - barLength) < 0.001
                        }
                    }
                }
                if full.map({ !voicesAreFull(bar, $0.0) }) ?? true,
                   let reading = readings(dottedBeside, false).first(where: { isFull($0) && (full == nil || voicesAreFull(dottedBeside, $0.0)) }) {
                    (bar, full) = (dottedBeside, reading)
                }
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
                // Two parts of one bar, like before and after a repeat sign, make it full.
                if filled > 0.001, abs(filled + length - barLength) > 0.001, let shortBar, !shortBar.endsLine {
                    throw barError(shortBar.number, length: shortBar.length, timeSignature: time)
                }
                if filled + length > barLength + 0.001 { throw barError(number, length: filled + length, timeSignature: time) }
                shortBar = filled + length < barLength - 0.001 ? (number, filled + length, index == system.bars.count - 1) : nil
                if bar.contains(where: { $0.tuplet?.first == 3 }) { knowsTriplets = true }
                for (item, time) in zip(bar, times) {
                    // A dot past the head of another voice counts where the voice goes on right after the longer note.
                    let next = zip(bar, times).filter { $0.staff == item.staff && $0.isStemUp == item.isStemUp && $1 > time + 0.001 }.map(\.1).min()
                    let isDottedBeside = next.flatMap { next in item.besideBeats.map { abs(next - time - $0) < 0.001 } } ?? false
                    let beats = isDottedBeside ? item.besideBeats : item.beats
                    let start = BeatGrid.snap(position + time), end = BeatGrid.snap(start + (beats ?? barLength))
                    if item.beats != nil { columns.append((item.x, start, end, item.staff)) }
                    notes += item.notes.map { TimedNote(start: start, end: end, note: $0, staff: item.staff, isStemUp: item.isStemUp, tuplet: item.tuplet) }
                }
                position += length
            }
            for chord in system.chords ?? [] {
                if let column = columns.min(by: { abs($0.x - chord.x) < abs($1.x - chord.x) }) {
                    chords.append(ScoreChord(start: column.time, name: chord.name))
                }
            }
            for (staff, hand) in [ScoreEvent.Hand.right, .left].prefix(staffCount).enumerated() {
                for change in system.clefs[staff] {
                    // A clef at the end of a line only shows what the next line starts with.
                    guard let start = change.x.map({ x in columns.filter { $0.x > x }.map(\.time).min() }) ?? systemStart else { continue }
                    let clef: Clef = (change.bottom - 30) % 7 == 0 ? .treble : .bass
                    if (clefs.last { $0.hand == hand }?.clef ?? Clef(hand)) != clef { clefs.append(ScoreClef(start: start, hand: hand, clef: clef)) }
                }
            }
            for sign in system.signs {
                let own = columns.filter { $0.staff == sign.staff }
                guard let first = (own.isEmpty ? columns : own).min(by: { abs($0.x - sign.x) < abs($1.x - sign.x) }) else { continue }
                let last = sign.endX.flatMap { endX in own.min { abs($0.x - endX) < abs($1.x - endX) } }
                if sign.endX != nil, last.map({ $0.time <= first.time }) ?? true { continue }
                let end = last.map { sign.kind == .slur ? $0.end : $0.time }
                signs.append(ScoreMark(kind: sign.kind, start: first.time, end: end, hand: sign.kind.isDynamic || sign.endX != nil && sign.kind != .slur ? nil : sign.staff == 0 ? .right : .left))
            }
        }
        guard !notes.isEmpty else { throw noMusic }
        tie(&notes)

        let bars = Score(id: id, title: title, composer: "", arranger: nil, source: source, key: majorKeys[first.fifths + 7], timeSignature: timeSignature,
                         tempo: printedTempo ?? 90, chords: chords.isEmpty || systems.contains(where: { $0.chords == nil }) ? nil : chords,
                         changes: changes.isEmpty ? nil : changes, events: [])
        var events: [ScoreEvent] = []
        for (hand, staff) in [(ScoreEvent.Hand.right, 0), (.left, 1)] {
            var read: [ScoreEvent] = []
            let byBar = Dictionary(grouping: notes.filter { $0.staff == staff }) { bars.bar(atBeat: $0.start) }
            for bar in byBar.keys.sorted() {
                let key = bars.keySignature(ofBar: bar)
                for (voice, notes) in voices(byBar[bar]!) { read += oneVoice(notes, voice: voice, after: read, key: key) }
            }
            for event in read { events += split(event, hand: hand, barEnd: { bars.startBeat(ofBar: bars.bar(atBeat: $0) + 1) }) }
        }
        let writesLeftHand = staffCount == 1 && bars.chords != nil
        if writesLeftHand, let chords = bars.chords {
            for event in leftHand(for: chords, until: notes.map(\.end).max()!) {
                events += split(event, hand: .left, barEnd: { bars.startBeat(ofBar: bars.bar(atBeat: $0) + 1) })
            }
        }
        events.sort { ($0.start, $0.hand.rawValue, $0.voiceNumber) < ($1.start, $1.hand.rawValue, $1.voiceNumber) }
        signs = Set(signs).sorted { ($0.start, $0.kind.rawValue, $0.hand?.rawValue ?? "") < ($1.start, $1.kind.rawValue, $1.hand?.rawValue ?? "") }
        return Score(id: bars.id, title: bars.title, composer: bars.composer, arranger: nil, source: bars.source, key: bars.key, timeSignature: bars.timeSignature,
                     tempo: bars.tempo, chords: bars.chords, changes: bars.changes, events: events,
                     guessedTempo: printedTempo == nil ? true : nil, generatedLeftHand: writesLeftHand ? true : nil,
                     clefs: clefs.isEmpty ? nil : clefs.sorted { $0.start < $1.start }, marks: signs.isEmpty ? nil : signs)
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
        return ReadError("The notes of bar \(bar) add up to \(beats) beats, which does not fit \(timeSignature[0])/\(timeSignature[1]). The bar may have symbols MeasureUp does not read yet.")
    }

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
            } && !column.contains { other in
                // The voice of the note already has one in this beat, so this is its next one.
                other.staff == item.staff && other.isStemUp != nil && other.isStemUp == item.isStemUp && item.x - other.x > gap * voicesTogether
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

    /// The notes of one staff in one bar by voice: one voice where each chord ends before the next one starts, else the notes
    /// with stems up as the upper voice and the others as the lower one.
    static func voices(_ notes: [TimedNote]) -> [(voice: Int?, notes: [TimedNote])] {
        let overlap = { (a: TimedNote, b: TimedNote) in a.start < b.end - BeatGrid.tolerance && b.start < a.end - BeatGrid.tolerance }
        // A tied note that starts with a new one of the other voice goes on in its own voice.
        let isSplitByTie = { (a: TimedNote, b: TimedNote) in a.start == b.start && a.tied && !b.tied && a.isStemUp != nil && b.isStemUp != nil && a.isStemUp != b.isStemUp }
        guard notes.contains(where: { note in notes.contains { $0.start > note.start && overlap($0, note) || isSplitByTie($0, note) } }) else { return [(nil, notes)] }
        var upper = notes.filter { $0.isStemUp == true }, lower = notes.filter { $0.isStemUp == false }
        // Some scores draw the stems of both voices the same way. Then a note held while others move is a voice of its own.
        if upper.count == notes.count || lower.count == notes.count {
            let isHeld = { (note: TimedNote) in notes.contains { $0.start > note.start && overlap($0, note) } }
            let held = notes.filter(isHeld), moving = notes.filter { !isHeld($0) }
            let isOneChord = Set(held.map(\.start)).count == 1 && Set(held.map(\.end)).count == 1
            if isOneChord, let lowest = held.map(\.note.midi).min(), let highest = moving.map(\.note.midi).max(), lowest > highest {
                return [(nil, held), (2, moving)]
            }
            if isOneChord, let highest = held.map(\.note.midi).max(), let lowest = moving.map(\.note.midi).min(), highest < lowest {
                return [(nil, moving), (2, held)]
            }
            return [(nil, notes)]
        }
        // A whole note has no stem. It goes to the voice it does not overlap, the lower one when both are taken.
        for note in notes where note.isStemUp == nil {
            if upper.contains(where: { overlap($0, note) }) { lower.append(note) } else { upper.append(note) }
        }
        return upper.isEmpty || lower.isEmpty ? [(nil, notes)] : [(nil, upper), (2, lower)]
    }

    /// Notes of one voice in one bar: notes that start together are one chord, lasting until the next chord.
    /// `earlier` are the events of the same staff read before, which a tie can continue.
    static func oneVoice(_ notes: [TimedNote], voice: Int? = nil, after earlier: [ScoreEvent] = [], key: Key = Key(tonic: 0, mode: .major)) -> [ScoreEvent] {
        let onsets = Set(notes.map(\.start)).sorted()
        var events: [ScoreEvent] = []
        for (start, following) in zip(onsets, onsets.dropFirst().map(Optional.some) + [nil]) {
            let here = notes.filter { $0.start == start }
            let longest = here.max { $0.end < $1.end }!, end = min(longest.end, following ?? .infinity)
            let allTied = here.allSatisfy(\.tied)
            // A tie only holds when it continues notes that end right here, else the notes are played again.
            let before = Set((events + earlier.suffix(200)).filter { abs($0.end - start) < BeatGrid.tolerance }.flatMap(\.midi))
            let append = { (notes: [TimedNote], tied: Bool, voice: Int?) in
                let sounding = Dictionary(notes.map { ($0.note.midi, $0.note) }) { first, _ in first }
                let midi = sounding.keys.sorted()
                let names = midi.map { sounding[$0]!.name }
                // The app spells the notes of the key by itself.
                let needsNames = zip(midi, names).contains { midi, name in
                    let own = ScoreNotation.spelling(of: midi, in: key), read = ScoreNotation.spelling(of: midi, named: name)
                    return read.map { $0 != own || $0.alteration != ScoreNotation.signature(of: key)[$0.diatonic % 7] } ?? false
                }
                events.append(ScoreEvent(start: start, beats: end - start, midi: midi, hand: .right, finger: nil, tie: tied && before.isSuperset(of: midi) ? true : nil, voice: voice,
                                         tuplet: end == longest.end ? longest.tuplet : nil, names: needsNames ? names : nil))
            }
            let struck = here.filter { allTied || !$0.tied }
            append(struck, allTied, voice)
            // The held keys of a chord with new ones are an event of their own, so they are not asked for again later.
            let held = here.filter { note in !allTied && note.tied && before.contains(note.note.midi) && !struck.contains { $0.note.midi == note.note.midi } }
            if !held.isEmpty { append(held, true, 3) }
        }
        return events
    }

    /// Splits an event at bar lines and into the lengths the sheet music can draw, tied together.
    /// `barEnd` gives the end of the bar a beat is in.
    static func split(_ event: ScoreEvent, hand: ScoreEvent.Hand, barEnd: (Double) -> Double) -> [ScoreEvent] {
        var pieces: [ScoreEvent] = [], start = event.start
        while start < event.end - BeatGrid.tolerance {
            let end = min(event.end, barEnd(start))
            let isWhole = pieces.isEmpty && end == event.end
            let length = pieceLength(from: start, to: end, tuplet: isWhole ? event.tuplet : nil)
            pieces.append(ScoreEvent(start: start, beats: length, midi: event.midi, hand: hand, finger: nil, tie: event.isTied || !pieces.isEmpty ? true : nil,
                                     voice: event.voice, tuplet: isWhole && length == event.beats ? event.tuplet : nil, names: event.names))
            start = BeatGrid.snap(start + length)
        }
        return pieces
    }

    /// The longest note from `start` that ends by `end`: all of it when one note can show it.
    private static func pieceLength(from start: Double, to end: Double, tuplet: [Int]?) -> Double {
        let length = BeatGrid.snap(end - start), written = WrittenLength(beats: length, tuplet: tuplet)
        let ratio = written.tuplet.map { Double($0[0]) / Double($0[1]) } ?? 1
        if abs(written.beats / ratio - length) < BeatGrid.tolerance { return length }
        // Part of a triplet: first up to the next beat.
        let nextBeat = (start + BeatGrid.tolerance).rounded(.down) + 1
        if abs(length * 16 - (length * 16).rounded()) > 0.01, nextBeat < end - BeatGrid.tolerance { return BeatGrid.snap(nextBeat - start) }
        return written.beats <= length ? written.beats : length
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
    /// The diatonic number of the bottom staff line: 30 (E4) for treble, 18 (G2) for bass, 7 more or less for a clef with an 8.
    case clef(Int)
    /// +1 sharp, -1 flat, 0 natural.
    case accidental(Int)
    case dot
    case flag(Int)
    case digit(Int)
    case commonTime
    case cutTime
    /// A sign on a note, or a loudness.
    case sign(ScoreMark.Kind)
    case pedalUp

    init?(_ glyph: PDFPageContent.Glyph) {
        guard !glyph.font.contains("Text"), !glyph.font.contains("Chord") else { return nil }
        let symbol = glyph.font.hasPrefix("Opus") ? Self.opus[glyph.text] : glyph.font.hasPrefix("Maestro") ? Self.maestro[glyph.text] : Self.smufl[glyph.text]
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
        "&": .clef(30), "?": .clef(18), "#": .accidental(1), "b": .accidental(-1), "n": .accidental(0), "‹": .accidental(2), "∫": .accidental(-2),
        "™": .dot, "j": .flag(1), "J": .flag(1), "r": .flag(2), "R": .flag(2), "c": .commonTime, "C": .cutTime,
        "p": .sign(.p), "P": .sign(.mp), "π": .sign(.pp), "f": .sign(.f), "F": .sign(.mf), "ƒ": .sign(.ff),
        ">": .sign(.accent), ".": .sign(.staccato), "-": .sign(.tenuto), "U": .sign(.fermata), "u": .sign(.fermata),
        "Ÿ": .sign(.trill), "T": .sign(.turn), "m": .sign(.mordent), "M": .sign(.mordent), "°": .sign(.pedal), "*": .pedalUp,
    ].merging((0...9).map { (String($0), .digit($0)) }) { first, _ in first }

    /// Maestro has the letters of Opus, but no diamond heads there: its "~" is a piece of the wavy line of a trill. Its "." is
    /// the dot of a longer note and a staccato alike, see `PageMusic.withStaccatos`.
    static let maestro = opus.filter { !["‚", "O", "~", "™"].contains($0.key) }.merging([".": .dot]) { _, own in own }

    /// Code points from the SMuFL specification, https://w3c.github.io/smufl/latest/
    static let smufl: [String: Symbol] = [
        "\u{E0A4}": .head(1), "\u{E0A3}": .head(2), "\u{E0A2}": .head(4),
        "\u{E4E3}": .rest(nil), "\u{E4E4}": .rest(2), "\u{E4E5}": .rest(1), "\u{E4E6}": .rest(0.5), "\u{E4E7}": .rest(0.25), "\u{E4E8}": .rest(0.125), "\u{E4E9}": .rest(0.0625),
        "\u{E050}": .clef(30), "\u{E052}": .clef(23), "\u{E053}": .clef(37), "\u{E064}": .clef(11), "\u{E065}": .clef(25), "\u{E062}": .clef(18), "\u{E262}": .accidental(1), "\u{E260}": .accidental(-1), "\u{E261}": .accidental(0),
        "\u{E263}": .accidental(2), "\u{E264}": .accidental(-2),
        "\u{E1E7}": .dot, "\u{E240}": .flag(1), "\u{E241}": .flag(1), "\u{E242}": .flag(2), "\u{E243}": .flag(2), "\u{E244}": .flag(3), "\u{E245}": .flag(3), "\u{E246}": .flag(4), "\u{E247}": .flag(4),
        "\u{E08A}": .commonTime, "\u{E08B}": .cutTime,
        "\u{E4A0}": .sign(.accent), "\u{E4A1}": .sign(.accent), "\u{E4AC}": .sign(.accent), "\u{E4AD}": .sign(.accent),
        "\u{E4A2}": .sign(.staccato), "\u{E4A3}": .sign(.staccato), "\u{E4A6}": .sign(.staccato), "\u{E4A7}": .sign(.staccato),
        "\u{E4A4}": .sign(.tenuto), "\u{E4A5}": .sign(.tenuto), "\u{E4C0}": .sign(.fermata), "\u{E4C1}": .sign(.fermata),
        "\u{E566}": .sign(.trill), "\u{E567}": .sign(.turn), "\u{E568}": .sign(.turn), "\u{E56C}": .sign(.mordent), "\u{E56D}": .sign(.mordent),
        "\u{E650}": .sign(.pedal), "\u{E655}": .pedalUp,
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
    /// Of the first letter.
    var isItalic = false
}

/// A note as read, before the bars are put in a row.
nonisolated struct ReadNote {
    var midi: Int
    let diatonic: Int
    var tieStart = false

    /// Like "Eb" or "F##".
    var name: String {
        let letter = diatonic % 7, alteration = Note.pitchClass(midi - [0, 2, 4, 5, 7, 9, 11][letter] + 6) - 6
        return String(Array("CDEFGAB")[letter]) + String(repeating: alteration > 0 ? "#" : "b", count: abs(alteration))
    }
}

/// Notes or a rest that start together on one staff: a chord on one stem, a whole note or a rest.
nonisolated struct Item {
    let staff: Int
    let x: CGFloat
    /// nil for a whole-bar rest.
    var beats: Double?
    var notes: [ReadNote] = []
    /// nil for a whole note or a rest.
    var isStemUp: Bool? = nil
    /// The beats with a dot that stands past the head of another voice drawn beside it, when that adds one.
    var besideBeats: Double? = nil
    /// The group the item is read in, like [3, 2] for a triplet. `beats` is the time it takes in the group.
    var tuplet: [Int]? = nil
    /// The group of a number that is surely one, of any number that fits, and of three notes under one beam without a number.
    var printedGroup: [Int]? = nil
    var possibleGroup: [Int]? = nil
    var unmarkedGroup: [Int]? = nil
    /// The number of its group when notes on both staves fit it, and whether these are the nearer ones.
    var sharedNumber: (place: CGPoint, isNearer: Bool)? = nil

    /// The printed group. A number that fits both staves counts for the nearer notes, but for the others when it is in `flipped`.
    func printed(flipped: Set<CGPoint> = []) -> [Int]? {
        sharedNumber.map { $0.isNearer != flipped.contains($0.place) } ?? true ? printedGroup : nil
    }

    func inGroup(_ tuplet: [Int]?) -> Item {
        guard let tuplet else { return self }
        var item = self
        let ratio = Double(tuplet[1]) / Double(tuplet[0])
        item.tuplet = tuplet
        item.beats = beats.map { $0 * ratio }
        item.besideBeats = besideBeats.map { $0 * ratio }
        return item
    }
}

nonisolated struct TimedNote {
    let start: Double
    let end: Double
    var note: ReadNote
    let staff: Int
    var isStemUp: Bool? = nil
    var tuplet: [Int]? = nil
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
        if content.glyphs.contains(where: { $0.font.hasPrefix("Maestro") }) { marks = Self.withStaccatos(marks, gap: staves[0].gap) }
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
        func hasLedgers(_ head: Mark, toward staff: Staff, all: Bool) -> Bool {
            let distance = staff.distance(toY: head.y)
            guard distance > staff.gap, distance < staff.gap * 10 else { return false }
            let towardStaff: CGFloat = head.y < staff.bottom ? 1 : -1
            let offsets = ledgers.filter { $0.minX < head.x + head.width / 2 && $0.maxX > head.x + head.width / 2 }.map { ($0.midY - head.y) * towardStaff }
            guard offsets.contains(where: { $0 > staff.gap * 0.3 && $0 < staff.gap * 1.2 }) else { return false }
            let between = Set(offsets.filter { $0 > staff.gap * 0.3 && $0 < distance - staff.gap * 0.5 }.map { Int(($0 / staff.gap * 2).rounded()) })
            return !all && distance < staff.gap * 6 || between.count >= Int(distance / staff.gap - 0.3)
        }
        var heads: [(mark: Mark, staff: Int)] = []
        for mark in marks {
            guard case .head = mark.symbol else { continue }
            let candidates = byDistance(mark.y)
            // The first ledger line of a staff goes through the note itself.
            let isNear = staves[candidates[0]].distance(toY: mark.y) < staves[candidates[0]].gap * 1.2
            // Between two staves, a note can have a ledger line of a chord on either side. All the lines up to its own staff are there.
            let index = isNear ? candidates[0] : candidates.first { hasLedgers(mark, toward: staves[$0], all: true) }
                ?? candidates.first { hasLedgers(mark, toward: staves[$0], all: false) } ?? candidates[0]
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

    /// The marks of a font with one sign for the dot of a longer note and for a staccato. A dot right of a head or a rest at
    /// its height makes it longer. Every other dot is a staccato, over or under a head or at the end of its stem.
    static func withStaccatos(_ marks: [Mark], gap: CGFloat) -> [Mark] {
        let heads = marks.filter { if case .head = $0.symbol { true } else { false } }
        let rests = marks.filter { if case .rest = $0.symbol { true } else { false } }
        return marks.map { mark in
            guard mark.symbol == .dot else { return mark }
            /// How far the dot stands right of the nearest head or rest at its height, or of the head of another voice drawn beside it.
            func distance(from owners: [Mark], height: CGFloat) -> CGFloat? {
                var distances: [CGFloat] = []
                for owner in owners where abs(owner.y - mark.y) < gap * height {
                    let right = owner.x + owner.width
                    distances.append(mark.x - right)
                    for head in heads where head.x > owner.x + owner.width * 0.5 && head.x < right + gap && abs(head.y - owner.y) < gap * 4 {
                        distances.append(mark.x - head.x - head.width)
                    }
                }
                return distances.filter { $0 > -gap * 0.2 && $0 < gap * 1.6 }.min()
            }
            let isInLine = heads.contains { head in
                let offset: CGFloat = mark.x + mark.width / 2 - head.x - head.width / 2
                return abs(offset) < gap * 0.35 && (gap * 0.7..<gap * 2.5).contains(abs(mark.y - head.y))
            }
            // Where notes stand close together, a staccato can be right of the head before it too, but further away than its own dot.
            if let distance = distance(from: heads, height: 0.7) ?? distance(from: rests, height: 1.2), !isInLine || distance < gap * 0.7 { return mark }
            return Mark(symbol: .sign(.staccato), x: mark.x, y: mark.y, width: mark.width, size: mark.size)
        }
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
                    last = Word(text: word.text + text, x: word.x, endX: glyph.origin.x + glyph.width, y: word.y, size: word.size, isItalic: word.isItalic)
                    words[words.count - 1] = last!
                } else {
                    last = Word(text: text, x: glyph.origin.x, endX: glyph.origin.x + glyph.width, y: glyph.origin.y, size: glyph.size,
                                isItalic: glyph.font.contains("Ital") || glyph.font.contains("Oblique"))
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
    /// For each staff its clef at the start of the line, with no x, and the clefs inside the line.
    var clefs: [[(x: CGFloat?, bottom: Int)]] = []
    /// Signs like loudness, dots and slurs. Slurs, pedal and hairpins have an end.
    var signs: [(kind: ScoreMark.Kind, x: CGFloat, endX: CGFloat?, staff: Int)] = []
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
        // The half of a tie at the end of a line can be shorter than a staff space.
        let curves = page.paths.filter { $0.hasCurves && $0.bounds.width > gap * 0.7 && $0.bounds.height < gap * 3 }

        let octaveLines = Self.octaveLines(in: words, paths: page.paths, staves: staves)

        clefs += Array(repeating: 0, count: max(0, staves.count - clefs.count))
        // The numbers of groups like triplets that found their notes: how far away these are, and where they are in `bars`.
        var numbersRead: [CGPoint: (distance: CGFloat, items: [(bar: Int, index: Int)])] = [:]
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
            self.clefs.append([(nil, startClef)] + clefMarks.filter { $0.x > firstTimedX }.map { ($0.x, $0.bottom) })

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
                // At a repeat sign the new key can stand before the line, after the last note of the old key.
                if run.isEmpty {
                    let lastTimedX = (heads + rests).map(\.x).filter { $0 < line }.max() ?? staff.minX
                    run = allAccidentals.filter { $0.x > max(lastTimedX, firstTimedX) && $0.x < line }
                }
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
            // The flag of a long stem can come nearer to the other staff.
            let flags = staves.flatMap(\.marks).compactMap { mark in if case .flag(let count) = mark.symbol { (mark, count) } else { nil } }

            // Heads on one stem are one chord. Whole notes have no stem: they group when they stand above each other.
            // Two voices on one note draw its head twice, each on the stem of its voice.
            var groups: [Int: [Mark]] = [:], stemless: [[Mark]] = []
            for head in heads {
                if case .head(4) = head.symbol {
                    if let index = stemless.firstIndex(where: { abs($0[0].x - head.x) < gap * 0.5 }) { stemless[index].append(head) } else { stemless.append([head]) }
                } else if let stem = Self.stem(of: head, in: stems, heads: heads, gap: gap, excluding: Set(groups.filter { $0.value.contains { abs($0.x - head.x) < gap * 0.3 && abs($0.y - head.y) < gap * 0.3 } }.keys))
                            ?? Self.stem(of: head, in: stems, heads: heads, gap: gap) {
                    groups[stem, default: []].append(head)
                } else {
                    throw SheetMusicPDF.ReadError("MeasureUp found a note without a stem and cannot tell how long it is.")
                }
            }
            var items: [(x: CGFloat, beats: Double?, heads: [Mark], isStemUp: Bool?, besideBeats: Double?, beam: Int?, ys: ClosedRange<CGFloat>)] = stemless.map { group in
                (group.map(\.x).min()!, 4 * Self.dotFactor(group, dots: dots, gap: gap), group, nil, 4 * Self.dotFactor(group, dots: dots, gap: gap, others: heads),
                 nil, Self.ys(of: group))
            }
            for (stemIndex, group) in groups {
                guard case .head(let base) = group[0].symbol else { continue }
                var beats = base
                let stem = stems[stemIndex].bounds
                let headY = group.map(\.y).reduce(0, +) / CGFloat(group.count)
                let isStemUp = headY - stem.minY < stem.maxY - headY
                var mainBeam: Int?
                if base == 1 {
                    let farY = isStemUp ? stem.maxY : stem.minY
                    let ownBeams = beams.indices.filter { index in
                        let beam = beams[index], bounds = beam.bounds
                        guard stem.midX > bounds.minX - gap * 0.3, stem.midX < bounds.maxX + gap * 0.3 else { return false }
                        let y = Self.beamCenter(beam, atX: stem.midX)
                        return y > stem.minY - gap * 0.6 && y < stem.maxY + gap * 0.6
                    }
                    mainBeam = ownBeams.max { beams[$0].bounds.width < beams[$1].bounds.width }
                    let flagCount = flags.filter { abs($0.0.x - stem.midX) < gap * 0.8 && abs($0.0.y - farY) < gap * 2 }.map(\.1).reduce(0, +)
                    beats = 1 / pow(2, Double(ownBeams.count + flagCount))
                }
                // A head a second from another is drawn on the other side of the stem. The heads on the usual side,
                // left of a stem that goes up and right of one that goes down, line up with the other notes of the beat.
                let usual = group.filter { isStemUp == ($0.x + $0.width / 2 < stem.midX) }
                items.append(((usual.isEmpty ? group : usual).map(\.x).min()!, beats * Self.dotFactor(group, dots: dots, gap: gap), group, isStemUp,
                              beats * Self.dotFactor(group, dots: dots, gap: gap, others: heads), mainBeam, stem.minY...stem.maxY))
            }
            // A rest under a notehead is left over from a voice the engraver hid.
            for rest in rests where !heads.contains(where: { abs($0.x - rest.x) < gap * 0.5 && abs($0.y - rest.y) < gap * 0.75 }) {
                guard case .rest(let beats) = rest.symbol else { continue }
                items.append((rest.x, beats.map { $0 * Self.dotFactor([rest], dots: dots, gap: gap, height: 1) }, [], nil, nil, nil, Self.ys(of: [rest])))
            }
            items.sort { ($0.x, $0.ys.lowerBound) < ($1.x, $1.ys.lowerBound) }
            let barOf = { (x: CGFloat) in boundaries.lastIndex { $0 < x } ?? 0 }
            let members = items.map { GroupMember(x: $0.x, beats: $0.beats, isStemUp: $0.isStemUp, ys: $0.ys, bar: barOf($0.x), isRest: $0.heads.isEmpty) }
            var numberOf: [Int: (place: CGPoint, isNearer: Bool?)] = [:]
            var printedGroups: [Int: [Int]] = [:], possibleGroups: [Int: [Int]] = [:], unmarkedGroups: [Int: [Int]] = [:]
            for number in Self.groupNumbers(in: words, near: staff) {
                guard let group = Self.members(of: number, in: members, gap: gap) else { continue }
                // Between two staves, the number can belong to either of them. The nearer notes go first, the bar decides.
                let place = CGPoint(x: number.x, y: number.y), other = numbersRead[place]
                let isNearer = other.map { group.distance < $0.distance } ?? true
                for (bar, index) in other?.items ?? [] { bars[bar][index].sharedNumber = (place, !isNearer) }
                numbersRead[place] = (group.distance, [])
                for index in group.indices { numberOf[index] = (place, other == nil ? nil : isNearer) }
                for index in group.indices { if number.isSure { printedGroups[index] = group.tuplet } else { possibleGroups[index] = group.tuplet } }
            }
            for (beam, group) in Dictionary(grouping: items.indices, by: { items[$0].beam }) where beam != nil && (group.count == 3 || group.count == 6) {
                if Set(group.map { items[$0].beats }).count == 1 { for index in group { unmarkedGroups[index] = [3, 2] } }
            }

            // Pitches, bar by bar from left to right: an accidental holds for the rest of the bar on its line or space.
            var barAlterations: [Int: [Int: Int]] = [:], usedAccidentals: [CGPoint] = []
            for (index, item) in items.enumerated() {
                let bar = min(boundaries.lastIndex { $0 < item.x } ?? 0, bars.count - 1)
                var notes: [ReadNote] = []
                for head in item.heads.sorted(by: { $0.y < $1.y }) {
                    let diatonic = clef(atX: head.x) + staff.step(ofY: head.y)
                    // In a full chord the signs stand in several columns, the first far from the notes.
                    let accidental = accidentals.filter { sign in
                        sign.x < head.x && abs(sign.y - head.y) < gap * 0.35 && (sign.x > head.x - gap * 4 || sign.x > head.x - gap * 7
                            && !heads.contains { $0.x > sign.x && $0.x < head.x - gap * 1.5 } && !rests.contains { $0.x > sign.x && $0.x < head.x })
                    }.max { $0.x < $1.x }
                    if let accidental, case .accidental(let alteration) = accidental.symbol {
                        barAlterations[bar, default: [:]][diatonic] = alteration
                        usedAccidentals.append(CGPoint(x: accidental.x, y: accidental.y))
                        // Old scores write a natural before the flat that takes one of two flats away.
                        usedAccidentals += accidentals.filter { $0.x < accidental.x && $0.x > accidental.x - gap * 2 && abs($0.y - accidental.y) < gap * 0.35 }
                            .map { CGPoint(x: $0.x, y: $0.y) }
                    }
                    let alteration = barAlterations[bar]?[diatonic] ?? Self.signature(fifths: keyChanges.last { $0.x < head.x }?.fifths ?? keyFifths)[diatonic % 7]
                    let midi = 12 * (diatonic / 7 + 1) + [0, 2, 4, 5, 7, 9, 11][diatonic % 7] + alteration
                    let tieStart = curves.contains { curve in
                        let start = curve.points.min { $0.x < $1.x }!
                        // The tie of an inner note of a chord can start after its dot.
                        // The dot can also stand past a head drawn beside it, of its chord or of another voice.
                        let beside = [head] + heads.filter { $0.x > head.x + head.width * 0.5 && $0.x < head.x + head.width + gap && abs($0.y - head.y) < gap * 4 }
                        let end = dots.filter { dot in
                            abs(dot.y - head.y) < gap * 0.7 && beside.contains { dot.x > $0.x + $0.width && dot.x < $0.x + $0.width + gap }
                        }.map { $0.x + $0.width }.max() ?? head.x + head.width
                        return start.x > head.x + head.width * 0.3 && start.x < end + gap * 1.2 && abs(start.y - head.y) < gap * 1.2
                            && !item.heads.contains { $0.y != head.y && abs(start.y - $0.y) < abs(start.y - head.y) }
                    }
                    let octaves = octaveLines.first { $0.staff == staffIndex && $0.xs.contains(head.x) }?.octaves ?? 0
                    notes.append(ReadNote(midi: midi + 12 * octaves, diatonic: diatonic + 7 * octaves, tieStart: tieStart))
                }
                bars[bar].append(Item(staff: staffIndex, x: item.x, beats: item.beats, notes: notes, isStemUp: item.isStemUp,
                                    besideBeats: item.besideBeats == item.beats ? nil : item.besideBeats,
                                    printedGroup: printedGroups[index], possibleGroup: possibleGroups[index], unmarkedGroup: unmarkedGroups[index]))
                if let number = numberOf[index] {
                    numbersRead[number.place]?.items.append((bar, bars[bar].count - 1))
                    if let isNearer = number.isNearer { bars[bar][bars[bar].count - 1].sharedNumber = (number.place, isNearer) }
                }
            }
            readSigns(on: staff, index: staffIndex, words: words, curves: curves, items: items.filter { !$0.heads.isEmpty }.map { ($0.x, $0.heads.map(\.y)) })
            if accidentals.contains(where: { $0.x > firstTimedX && $0.x < (barLines.last ?? staff.maxX) && !usedAccidentals.contains(CGPoint(x: $0.x, y: $0.y)) }) {
                throw SheetMusicPDF.ReadError("MeasureUp found a sharp or flat next to no note, and cannot tell what it changes.")
            }
        }
        readHairpins(in: page, staves: staves)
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

    private static func ys(of marks: [Mark]) -> ClosedRange<CGFloat> { marks.map(\.y).min()!...marks.map(\.y).max()! }

    /// A number over or under a group of notes, like the 3 of a triplet.
    struct GroupNumber {
        let count: Int
        /// The middle of the number.
        let x: CGFloat
        let y: CGFloat
        /// In italics or in the music font. Another number can be fingering.
        let isSure: Bool
    }

    struct GroupMember {
        let x: CGFloat
        let beats: Double?
        let isStemUp: Bool?
        let ys: ClosedRange<CGFloat>
        let bar: Int
        let isRest: Bool
    }

    static func groupNumbers(in words: [Word], near staff: Staff) -> [GroupNumber] {
        words.compactMap { word in
            // SMuFL has its own digits for groups, from E880 on.
            let digits = word.text.unicodeScalars.map { (0xE880...0xE889).contains($0.value) ? Int($0.value) - 0xE880 : Int(String($0)) }
            guard !digits.contains(nil), digits.count <= 2, staff.distance(toY: word.y) < staff.gap * 12 else { return nil }
            let count = digits.reduce(0) { $0 * 10 + $1! }
            guard count > 1 else { return nil }
            return GroupNumber(count: count, x: (word.x + word.endX) / 2, y: word.y + word.size * 0.3, isSure: word.isItalic || word.text.unicodeScalars.first!.value >= 0xE880)
        }
    }

    /// The notes and rests a number stands over: they follow each other in one bar, with the number in their middle, and add up
    /// to as many equal parts as the number says. `members` are sorted by x.
    /// `distance` tells how far the number is from them: with two staves, it belongs to the nearer notes.
    static func members(of number: GroupNumber, in members: [GroupMember], gap: CGFloat) -> (indices: [Int], tuplet: [Int], distance: CGFloat)? {
        let time = [2: 3, 4: 3, 3: 2, 5: 4, 6: 4, 7: 4][number.count] ?? (number.count < 16 ? 8 : 16)
        let near = members.indices.filter { index in
            let ys = members[index].ys
            // A rest stands in the middle of its staff, also in a group of low or high notes.
            let reach = gap * (members[index].isRest ? 10 : 5)
            return members[index].beats != nil && number.y > ys.lowerBound - reach && number.y < ys.upperBound + reach
        }
        // The notes of one voice first, then those with stems both ways.
        var best: (distance: CGFloat, indices: [Int])?
        for voice in [near.filter { members[$0].isStemUp != false }, near.filter { members[$0].isStemUp != true }, near] {
            if voice.count == near.count, best != nil { break }
            for first in voice.indices {
                var beats = 0.0, shortest = Double.infinity
                for last in voice[first...].indices {
                    guard members[voice[last]].bar == members[voice[first]].bar else { break }
                    beats += members[voice[last]].beats!
                    shortest = min(shortest, members[voice[last]].beats!)
                    let part = beats / Double(number.count), exponent = log2(part)
                    guard last > first, abs(exponent - exponent.rounded()) < 0.001, part > shortest - 0.001 else { continue }
                    // A head is a little wider than a space, so the middle of the group is right of the middle of its x.
                    let distance = abs((members[voice[first]].x + members[voice[last]].x) / 2 + gap * 0.6 - number.x)
                    guard distance < gap * 1.5 else { continue }
                    let group = Array(voice[first...last])
                    let heights = group.filter { !members[$0].isRest }.map { max(members[$0].ys.lowerBound - number.y, number.y - members[$0].ys.upperBound, 0) }
                    // Further away it belongs to the notes of another line.
                    let height = heights.reduce(0, +) / CGFloat(max(heights.count, 1)), total = distance + height
                    if height < gap * 4.5, total < best?.distance ?? .infinity { best = (total, group) }
                }
            }
        }
        return best.map { ($0.indices, [number.count, time], $0.distance) }
    }

    /// The loudness, the signs on notes, the pedal and the slurs of one staff. `items` are its notes, sorted by x.
    private mutating func readSigns(on staff: Staff, index: Int, words: [Word], curves: [PDFPageContent.Path], items: [(x: CGFloat, ys: [CGFloat])]) {
        for mark in staff.marks {
            if case .sign(let kind) = mark.symbol, kind != .pedal { signs.append((kind, mark.x, nil, index)) }
        }
        let pedals = staff.marks.filter { $0.symbol == .sign(.pedal) || $0.symbol == .pedalUp }.sorted { $0.x < $1.x }
        for (index_, pedal) in pedals.enumerated() where pedal.symbol != .pedalUp {
            signs.append((.pedal, pedal.x, index_ + 1 < pedals.count ? pedals[index_ + 1].x : staff.maxX, index))
        }
        // MuseScore writes a loudness with the letters of its text font.
        let letters: [Unicode.Scalar: String] = ["\u{E520}": "p", "\u{E521}": "m", "\u{E522}": "f", "\u{E524}": "s", "\u{E525}": "z", "\u{E52B}": "pp", "\u{E52C}": "mp",
                                                 "\u{E52D}": "mf", "\u{E52F}": "ff", "\u{E52A}": "ppp", "\u{E530}": "fff", "\u{E534}": "fp", "\u{E536}": "sf", "\u{E539}": "sf"]
        for word in words where staff.distance(toY: word.y) < staff.gap * 4.5 {
            let text = word.text.unicodeScalars.map { letters[$0] ?? "?" }.joined()
            let kind = ["fz", "sfz"].contains(text) ? .sf : ScoreMark.Kind(rawValue: text)
            // The loudness between the staves is read once, with the upper one.
            if let kind, kind.isDynamic, index == 0 || word.y < staff.bottom { signs.append((kind, word.x, nil, index)) }
        }
        for curve in curves where curve.bounds.width > gap * 2.5 {
            let nearest = { (x: CGFloat) in items.indices.min { abs(items[$0].x + staff.gap * 0.6 - x) < abs(items[$1].x + staff.gap * 0.6 - x) } }
            guard let first = nearest(curve.bounds.minX), let last = nearest(curve.bounds.maxX), last > first, staff.distance(toY: curve.bounds.midY) < gap * 5,
                  let distance = items[first].ys.map({ abs($0 - curve.bounds.midY) }).min(), distance < gap * 6 else { continue }
            // A curve between two notes of the same height is a tie.
            let isTie = last == first + 1 && items[first].ys.contains { y in items[last].ys.contains { abs($0 - y) < gap * 0.2 } }
            if !isTie { signs.append((.slur, items[first].x, items[last].x, index)) }
        }
    }

    /// Two slanted lines that meet at one end: they open while the music grows louder.
    private mutating func readHairpins(in page: PDFPageContent, staves: [Staff]) {
        let gap = gap
        let isSlanted = { (path: PDFPageContent.Path) -> Bool in
            let size = path.bounds.size
            return !path.hasCurves && path.points.count <= 3 && size.width > gap * 2 && size.height > gap * 0.25 && size.height < gap * 1.5
        }
        let highest = staves[0].top + gap * 5, lowest = staves[staves.count - 1].bottom - gap * 6
        var lines: [(CGPoint, CGPoint)] = []
        for path in page.paths where isSlanted(path) && path.bounds.maxY < highest && path.bounds.minY > lowest {
            for (from, to) in zip(path.points, path.points.dropFirst()) { lines.append(from.x < to.x ? (from, to) : (to, from)) }
        }
        for (index, line) in lines.enumerated() {
            for other in lines[(index + 1)...] where abs(line.0.x - other.0.x) < gap * 0.3 && abs(line.1.x - other.1.x) < gap * 0.3 {
                let left = abs(line.0.y - other.0.y), right = abs(line.1.y - other.1.y)
                guard max(left, right) > gap * 0.5, max(left, right) < gap * 3, min(left, right) < max(left, right) * 0.7 else { continue }
                signs.append((left < right ? .crescendo : .diminuendo, line.0.x, line.1.x, 0))
            }
        }
    }

    /// The dashed lines that start with "8va" or "8vb": the notes under or over them sound one octave away from where they stand.
    static func octaveLines(in words: [Word], paths: [PDFPageContent.Path], staves: [Staff]) -> [(staff: Int, xs: ClosedRange<CGFloat>, octaves: Int)] {
        words.compactMap { word in
            // SMuFL has whole signs for these words, from E510 on.
            // Maestro has one for "8va".
            let signs: [Character: String] = ["√": "8va", "\u{E510}": "8", "\u{E511}": "8va", "\u{E512}": "8va", "\u{E513}": "8vb", "\u{E51C}": "8vb",
                                              "\u{E514}": "15", "\u{E515}": "15ma", "\u{E516}": "15ma", "\u{E517}": "15mb", "\u{E51D}": "15mb"]
            let text = word.text.filter { !"()\u{E51A}\u{E51B}".contains($0) }.map { signs[$0] ?? String($0) }.joined().lowercased()
            guard ["8", "8va", "8vb", "8ba", "15", "15ma", "15mb"].contains(text) else { return nil }
            let isBelow = text.last == "b" || text == "8ba", gap = staves[0].gap
            // "8va" stands over its staff and "8vb" under it. A bare "8" belongs to the nearest staff.
            let candidates = staves.indices.filter { index in
                let staff = staves[index], above = word.y > staff.top, below = word.y < staff.bottom
                return staff.distance(toY: word.y) < gap * 12 && (text.last!.isNumber ? above || below : isBelow ? below : above)
            }
            guard let staff = candidates.min(by: { staves[$0].distance(toY: word.y) < staves[$1].distance(toY: word.y) }) else { return nil }
            // The dashes that follow the word, one after the other.
            var end = word.endX
            let dashes = paths.map(\.bounds).filter { $0.height < gap * 0.2 && $0.width > 0.5 && $0.maxX > word.x && $0.midY > word.y - gap && $0.midY < word.y + word.size }
            for dash in dashes.sorted(by: { $0.minX < $1.minX }) where dash.minX < end + gap * 2.5 { end = max(end, dash.maxX) }
            guard end > word.endX + gap else { return nil }
            let octaves = (text.hasPrefix("15") ? 2 : 1) * (text.last!.isNumber ? (word.y > staves[staff].top ? 1 : -1) : isBelow ? -1 : 1)
            return (staff, (word.x - gap)...max(end, word.x), octaves)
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
        // A long stem can cross the whole staff too, but it has a note at one end.
        func isStem(_ line: CGRect) -> Bool {
            heads.contains { head in
                let isBeside = abs(line.midX - head.x) < staff.gap * 0.5 || abs(line.midX - head.x - head.width) < staff.gap * 0.5
                return isBeside && min(abs(head.y - line.minY), abs(head.y - line.maxY)) < staff.gap
            }
        }
        let xs = verticals.map(\.bounds).filter { line in
            line.minY <= staff.bottom + staff.gap * 0.5 && line.maxY >= staff.top - staff.gap * 0.5 && line.midX > staff.minX + staff.gap && !isStem(line)
        }.map(\.midX).sorted()
        // Double and final bar lines are two lines close together.
        return xs.reduce(into: []) { lines, x in if lines.last.map({ x - $0 > staff.gap * 1.5 }) ?? true { lines.append(x) } }
    }

    /// The stem a notehead sits on: a vertical line at its left or right edge that reaches past it.
    static func stem(of head: Mark, in stems: [PDFPageContent.Path], heads: [Mark], gap: CGFloat, excluding taken: Set<Int> = []) -> Int? {
        stems.indices.filter { index in
            let stem = stems[index].bounds
            guard !taken.contains(index) else { return false }
            return stem.midX > head.x - gap * 0.4 && stem.midX < head.x + head.width + gap * 0.4
                && head.y > stem.minY - gap * 0.6 && head.y < stem.maxY + gap * 0.6
                && max(stem.maxY - head.y, head.y - stem.minY) > gap * 1.5
        }.min { index, other in
            // Where two voices stand side by side, the stems of both can touch the head. Its own goes up from its right
            // edge or down from its left edge.
            func distance(_ stem: CGRect) -> CGFloat {
                let left = abs(stem.midX - head.x), right = abs(stem.midX - head.x - head.width)
                // The top head of a wide chord is past the middle of its stem. Such a stem goes on above the head, and
                // starts at a head on its left.
                let isStemUp = head.y - stem.minY < stem.maxY - head.y || stem.maxY - head.y > gap * 1.5
                    && heads.contains { abs(stem.midX - $0.x - $0.width) < gap * 0.4 && abs($0.y - stem.minY) < gap * 0.5 }
                return min(left, right) + (isStemUp == (right < left) ? 0 : gap * 0.3)
            }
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
