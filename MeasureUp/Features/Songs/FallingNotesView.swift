import SwiftUI

/// A passage as bars falling onto the keyboard below it, for learners who do not read music.
/// A bar's height is the note's length, and its lower edge reaches the keys when the note is due.
struct FallingNotesView: View {
    let score: Score
    let bars: ClosedRange<Int>
    /// Both hands are shown, so the learner sees the whole song; the hand they do not practise is dimmed.
    let focusHands: Hands
    /// The same keys as the keyboard below, so every bar falls onto its key.
    let range: ClosedRange<Int>
    var showsFingers: Bool
    var unfingeredBars: Set<Int> = []
    /// The beat at the keys while no music runs, e.g. the moment the learner is due to play. Changes to it animate.
    var position: Double
    /// While music runs: the beat at the keys at any time, so the notes fall smoothly on every screen refresh.
    var timing: ScorePlayer.Timing?

    @State private var cache = FallingNotesLayout.Cache()
    /// How far the learner dragged to look ahead or back while no music runs; cleared when the position moves on.
    @State private var scrolledBeats = 0.0
    @State private var scrolledBeatsAtDragStart: Double?

    var body: some View {
        let layout = cache.layout(score: score, bars: bars, focusHands: focusHands, range: range, showsFingers: showsFingers,
                                      unfingeredBars: unfingeredBars)
        TimelineView(.animation(paused: timing == nil)) { context in
            FallingNotesCanvas(layout: layout, position: timing?.beat(at: context.date) ?? position + scrolledBeats)
        }
        .clipped()
        .contentShape(Rectangle())
        // Dragging down pulls the notes still to come down to the keys, like scrolling the sheet music.
        .gesture(DragGesture(minimumDistance: 4)
            .onChanged { drag in
                let start = scrolledBeatsAtDragStart ?? scrolledBeats
                scrolledBeatsAtDragStart = start
                let wanted = position + start + Double(drag.translation.height / FallingNotesCanvas.pointsPerBeat)
                scrolledBeats = min(max(wanted, layout.barLines.first!), layout.barLines.last!) - position
            }
            .onEnded { _ in scrolledBeatsAtDragStart = nil },
            isEnabled: timing == nil)
        .onChange(of: position) { withAnimation(.easeOut(duration: 0.25)) { scrolledBeats = 0 } }
        .onChange(of: timing == nil) { scrolledBeats = 0 }
        .accessibilityElement()
        .accessibilityLabel("Falling notes")
        .accessibilityIdentifier("song-fallingNotes")
    }
}

/// Draws only what is on screen, from a layout made once per passage, so each frame is cheap.
private struct FallingNotesCanvas: View, Animatable {
    let layout: FallingNotesLayout
    var position: Double

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    // The same distance per beat on any screen, so short notes keep room for their name; a short screen shows fewer beats.
    static let pointsPerBeat: CGFloat = 56

    var body: some View {
        Canvas { context, size in
            let position = position
            let y = { (beat: Double) in size.height - CGFloat(beat - position) * Self.pointsPerBeat }
            let visibleBeats = Double(size.height / Self.pointsPerBeat)
            let keys = layout.keys(width: size.width)
            // Lanes like the keys below: a darker lane over each black key and a line left of each C, so a falling note shows its key.
            for midi in layout.range {
                guard let span = keys[midi] else { continue }
                if Note.isBlack(midi) {
                    context.fill(Path(CGRect(x: span.x, y: 0, width: span.width, height: size.height)), with: .color(.textPrimary.opacity(0.05)))
                } else if midi % 12 == 0 {
                    context.fill(Path(CGRect(x: span.x - 0.5, y: 0, width: 1, height: size.height)), with: .color(.textPrimary.opacity(0.14)))
                }
            }
            // A glow where the notes meet the keys.
            context.fill(Path(CGRect(x: 0, y: size.height - 28, width: size.width, height: 28)),
                         with: .linearGradient(Gradient(colors: [.accent.opacity(0), .accent.opacity(0.3)]),
                                               startPoint: CGPoint(x: 0, y: size.height - 28), endPoint: CGPoint(x: 0, y: size.height)))
            for line in layout.barLines where line >= position && line <= position + visibleBeats {
                context.fill(Path(CGRect(x: 0, y: y(line), width: size.width, height: 1)), with: .color(.divider))
            }
            var index = layout.firstNote(endingAfter: position)
            while index < layout.notes.count {
                let note = layout.notes[index]
                index += 1
                guard note.start <= position + visibleBeats else { break }
                guard note.end > position, let span = keys[note.midi] else { continue }
                let top = y(note.end), bottom = y(note.start)
                let rect = CGRect(x: span.x, y: top, width: span.width, height: bottom - top).insetBy(dx: 1, dy: 1)
                let opacity = note.isFocused ? 1 : 0.35
                context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color((note.isLeft ? Color.leftHand : .accent).opacity(opacity)))
                guard rect.width >= 14, rect.height >= 16 else { continue }
                // The finger is what to do, so it is big; the note name is small above it.
                let ink = Color.onAccent.opacity(opacity)
                var labelBottom = rect.maxY - 4
                if let finger = note.finger {
                    let size = min(rect.width * 0.6, 17)
                    context.draw(Text("\(finger)").font(.system(size: size, weight: .bold)).foregroundStyle(ink),
                                 at: CGPoint(x: rect.midX, y: labelBottom), anchor: .bottom)
                    labelBottom -= size + 2
                }
                if labelBottom - rect.minY >= 10 {
                    context.draw(Text(note.name).font(.system(size: min(rect.width * 0.32, 11), weight: .semibold)).foregroundStyle(ink.opacity(0.85)),
                                 at: CGPoint(x: rect.midX, y: labelBottom), anchor: .bottom)
                }
            }
        }
    }
}

/// The notes of a passage in beats, sorted by start, worked out once instead of on every frame.
final class FallingNotesLayout {
    struct Bar {
        let start: Double
        let end: Double
        let midi: Int
        let isLeft: Bool
        let isFocused: Bool
        let name: String
        let finger: Int?
    }

    let notes: [Bar]
    let barLines: [Double]
    let range: ClosedRange<Int>
    /// The longest note, so the search for notes on screen can start early enough to find long ones still falling.
    private let longest: Double
    private var keysWidth: CGFloat = -1
    private var keySpans: [Int: (x: CGFloat, width: CGFloat)] = [:]

    init(score: Score, bars: ClosedRange<Int>, focusHands: Hands, range: ClosedRange<Int>, showsFingers: Bool, unfingeredBars: Set<Int> = []) {
        self.range = range
        barLines = (bars.lowerBound...(bars.upperBound + 1)).map { score.startBeat(ofBar: $0) }
        var notes: [Bar] = []
        for event in score.events(inBars: bars, hands: .both) where !event.isTied {
            let finger = showsFingers && event.midi.count == 1 && !unfingeredBars.contains(score.bar(atBeat: event.start)) ? event.finger : nil
            for midi in event.midi where range.contains(midi) {
                notes.append(Bar(start: event.start, end: event.start + score.soundingBeats(of: midi, in: event), midi: midi, isLeft: event.hand == .left,
                                  isFocused: focusHands.includes(event.hand), name: Note.name(midi), finger: finger))
            }
        }
        self.notes = notes.sorted { $0.start < $1.start }
        longest = notes.map { $0.end - $0.start }.max() ?? 0
    }

    /// The index of the first note that may still be on screen at `position`.
    func firstNote(endingAfter position: Double) -> Int {
        let earliest = position - longest
        var low = 0, high = notes.count
        while low < high {
            let middle = (low + high) / 2
            if notes[middle].start < earliest { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// Where each key is, the same as on the keyboard below; worked out again only when the width changes.
    func keys(width: CGFloat) -> [Int: (x: CGFloat, width: CGFloat)] {
        if width != keysWidth {
            keysWidth = width
            keySpans = Dictionary(uniqueKeysWithValues: range.map { ($0, PianoKeyboardView.keySpan(of: $0, in: range, width: width)) })
        }
        return keySpans
    }

    /// Keeps the layout while the passage, hands and keys stay the same.
    final class Cache {
        private var key: [AnyHashable] = []
        private var layout: FallingNotesLayout?

        func layout(score: Score, bars: ClosedRange<Int>, focusHands: Hands, range: ClosedRange<Int>, showsFingers: Bool,
                    unfingeredBars: Set<Int>) -> FallingNotesLayout {
            let key: [AnyHashable] = [score.id, score.events.count, bars, focusHands.rawValue, range, showsFingers, unfingeredBars]
            if let layout, key == self.key { return layout }
            let layout = FallingNotesLayout(score: score, bars: bars, focusHands: focusHands, range: range, showsFingers: showsFingers,
                                            unfingeredBars: unfingeredBars)
            self.key = key
            self.layout = layout
            return layout
        }
    }
}
