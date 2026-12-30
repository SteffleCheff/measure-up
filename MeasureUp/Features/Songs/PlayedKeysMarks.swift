import SwiftUI

/// Over one line of music: a green ring on each written note the learner matched, and a red crossed head for each other key,
/// beside the nearest note that was due. Where the crosses would cover the music, their names stand in a free margin.
struct PlayedKeysMarks: View {
    let keys: PlayedKeys
    let layout: ScoreLayout
    let line: LineGeometry
    let height: CGFloat
    let showsChords: Bool

    struct Head {
        let midi: Int
        let hand: ScoreEvent.Hand
        let center: CGPoint
    }

    struct Cross: Equatable {
        let midi: Int
        let hand: ScoreEvent.Hand
        let step: Int
        let sign: ScoreNotation.Accidental?
        /// The middle of the head, and of the sign left of it.
        var x: CGFloat = 0
        var signX: CGFloat = 0
    }

    /// What to draw: the matched notes to ring, and the other keys as crosses or, where those would cover the music, as names.
    struct Placement {
        var rings: [Head] = []
        var crosses: [Cross] = []
        var names: [String] = []
    }

    private var score: Score { layout.score }
    private var beat: Double { keys.moment.start }
    private var bar: Int { score.bar(atBeat: beat) }
    private var s: CGFloat { line.spacing }

    var body: some View {
        Canvas { context, _ in
            let placement = placement
            // A dark edge under each ring keeps the green apart from the gold cursor. All edges first, so none cuts a ring.
            let width = max(s * 0.2, 1.5)
            for (color, lineWidth) in [(Color.keyBed, width + 2), (Color.onTime, width)] {
                for head in placement.rings {
                    // Slanted like the head and close around it, so the rings of a third stay apart.
                    var ring = context
                    ring.translateBy(x: head.center.x, y: head.center.y)
                    ring.rotate(by: .degrees(-20))
                    ring.stroke(Path(ellipseIn: CGRect(x: -s * 0.86, y: -s * 0.58, width: s * 1.72, height: s * 1.16)), with: .color(color), lineWidth: lineWidth)
                }
            }
            for cross in placement.crosses { draw(cross, in: context) }
            if !placement.names.isEmpty { draw(placement.names, in: context) }
        }
    }

    var placement: Placement {
        let heads = heads
        var placement = Placement(rings: heads.filter { keys.matched.contains($0.midi) })
        // Each extra goes to the staff of the note due that is nearest in pitch.
        let byStaff = Dictionary(grouping: keys.extras.sorted()) { midi in
            heads.min { abs($0.midi - midi) < abs($1.midi - midi) }?.hand ?? .right
        }
        for (hand, notes) in byStaff {
            guard let crosses = place(notes.map { cross($0, on: hand) }, on: hand) else {
                placement.crosses = []
                placement.names = byStaff.flatMap { hand, notes in notes.map { cross($0, on: hand) } }.sorted { $0.midi < $1.midi }.map(name)
                break
            }
            placement.crosses += crosses
        }
        return placement
    }

    /// The written heads of the notes due.
    private var heads: [Head] {
        [ScoreEvent.Hand.right, .left].flatMap { hand in
            layout.voices(bar: bar, staff: hand).flatMap { voice in
                voice.events.indices.filter { voice.events[$0].start == beat }.flatMap { index in
                    let offsets = voice.headOffsets(at: index)
                    return zip(voice.events[index].midi.sorted(), voice.written[index]).enumerated().compactMap { note, pair -> Head? in
                        // By hand and pitch: the layout may join or reshape events. The other hand may be printed but not due.
                        guard !voice.held[index][note], keys.moment.events.contains(where: { $0.hand == voice.events[index].hand && $0.midi.contains(pair.0) })
                        else { return nil }
                        return Head(midi: pair.0, hand: hand, center: CGPoint(x: line.x(beat) + s * CGFloat(voice.shifts[index] + offsets[note]),
                                                                              y: line.y(pair.1.step, hand)))
                    }
                }
            }
        }
    }

    private func draw(_ cross: Cross, in context: GraphicsContext) {
        for ledger in ScoreNotation.ledgerSteps(for: cross.step) {
            stroke(from: CGPoint(x: cross.x - s * 0.85, y: line.y(ledger, cross.hand)), to: CGPoint(x: cross.x + s * 0.85, y: line.y(ledger, cross.hand)), width: 1.2, in: context)
        }
        let y = line.y(cross.step, cross.hand)
        for slope in [-1.0, 1.0] {
            stroke(from: CGPoint(x: cross.x - s * 0.45, y: y - s * 0.32 * slope), to: CGPoint(x: cross.x + s * 0.45, y: y + s * 0.32 * slope),
                   width: max(s * 0.22, 1.6), in: context)
        }
        if let sign = cross.sign {
            context.draw(Text(sign.rawValue).font(.system(size: s * 1.8)).foregroundStyle(Color.wrongNote),
                         at: CGPoint(x: cross.signX, y: y - (sign == .flat ? s * 0.35 : 0)))
        }
    }

    private func cross(_ midi: Int, on hand: ScoreEvent.Hand) -> Cross {
        let key = score.keySignature(ofBar: bar)
        let (diatonic, alteration) = ScoreNotation.spelling(of: midi, in: key)
        let step = ScoreNotation.step(of: midi, clef: score.clef(of: hand, atBeat: beat), in: key)
        // A natural is written where the key or an earlier note of the bar would change the letter.
        let isAltered = ScoreNotation.signature(of: key)[diatonic % 7] != 0
            || layout.voices(bar: bar, staff: hand).contains { $0.written.joined().contains { $0.step == step && $0.accidental != nil } }
        return Cross(midi: midi, hand: hand, step: step, sign: alteration != 0 || isAltered ? ScoreNotation.Accidental(alteration: alteration) : nil)
    }

    /// "F♯4".
    private func name(_ cross: Cross) -> String {
        let (diatonic, alteration) = ScoreNotation.spelling(of: cross.midi, in: score.keySignature(ofBar: bar))
        let sign = alteration != 0 ? ScoreNotation.Accidental(alteration: alteration).rawValue : ""
        return "\(Array("CDEFGAB")[diatonic % 7])\(sign)\(diatonic / 7 - 1)"
    }

    /// Where the crosses and their signs stand, right of the notes due, else left of them, or nil where both sides would cover
    /// music or leave the line. Neighbouring notes and signs stand in further columns.
    private func place(_ crosses: [Cross], on hand: ScoreEvent.Hand) -> [Cross]? {
        var columns: [[Cross]] = []
        for cross in crosses.sorted(by: { $0.step < $1.step }) {
            let free = columns.firstIndex { column in
                column.allSatisfy { cross.step - $0.step >= (cross.sign != nil && $0.sign != nil ? 6 : 2) }
            }
            if let free { columns[free].append(cross) } else { columns.append([cross]) }
        }
        for isLeft in [false, true] {
            var x = line.x(beat) + s * CGFloat(isLeft ? -leftEdge(on: hand) : rightEdge(at: beat, on: hand))
            var placed: [Cross] = []
            for column in columns {
                let signWidth = column.contains { $0.sign != nil } ? s * 1.1 : 0
                let width = signWidth + s * 1.5
                if isLeft { x -= width }
                for var cross in column {
                    (cross.x, cross.signX) = (x + signWidth + s * 0.8, x + s * 0.7)
                    placed.append(cross)
                }
                if !isLeft { x += width }
            }
            let fits = isLeft ? x >= leftLimit(on: hand) : x <= rightLimit(on: hand)
            if fits && placed.allSatisfy({ isClear($0, left: isLeft) }) { return placed }
        }
        return nil
    }

    /// How far the notes at `start` reach right of their column, with dots and flags, in staff spaces.
    private func rightEdge(at start: Double, on hand: ScoreEvent.Hand) -> Double {
        layout.voices(bar: bar, staff: hand).flatMap { voice in
            voice.events.indices.filter { voice.events[$0].start == start }.map { voice.sides(at: $0).right }
                + voice.rests.filter { $0.start == start }.map { _ in 0.9 }
        }.max() ?? 0.7
    }

    /// How far the notes due reach left of their column, with signs and ledger lines, in staff spaces.
    private func leftEdge(on hand: ScoreEvent.Hand) -> Double {
        layout.voices(bar: bar, staff: hand).flatMap { voice in
            voice.events.indices.filter { voice.events[$0].start == beat }.map { voice.sides(at: $0).left }
        }.max() ?? 0.7
    }

    /// Where the printed things on the staff before the notes due end.
    private func leftLimit(on hand: ScoreEvent.Hand) -> CGFloat {
        let barStart = score.startBeat(ofBar: bar)
        let previous = layout.voices(bar: bar, staff: hand).flatMap { $0.events.map(\.start) + $0.rests.map(\.start) }.filter { $0 < beat }.max()
        // A new clef inside the bar stands small before its first note.
        if (score.clefs ?? []).contains(where: { $0.hand == hand && $0.start > previous ?? barStart && $0.start <= beat }) { return .infinity }
        if let previous { return line.x(previous) + s * CGFloat(rightEdge(at: previous, on: hand)) }
        // The first bar of a line has some room after the clef and the signatures, the others start at their bar line.
        return line.barX(bar) + s * (bar == line.bars.lowerBound ? -1 : 0.2)
    }

    /// Where the next printed thing on the staff begins.
    private func rightLimit(on hand: ScoreEvent.Hand) -> CGFloat {
        let next = layout.voices(bar: bar, staff: hand).flatMap { $0.events.map(\.start) + $0.rests.map(\.start) }.filter { $0 > beat }.min()
        let clef = (score.clefs ?? []).contains { $0.hand == hand && $0.start > beat && $0.start <= next ?? score.startBeat(ofBar: bar + 1) }
        let limit = next.map { line.x($0) - s * CGFloat(layout.lead(at: $0, staff: hand)) } ?? line.barX(bar + 1)
        return limit - s * (clef ? 2.2 : 0.1)
    }

    /// Whether a cross stays on the line, off the other staff, and off the beams and ties that pass beside the notes due.
    private func isClear(_ cross: Cross, left: Bool) -> Bool {
        let hand = cross.hand, y = line.y(cross.step, hand)
        guard y >= s * (showsChords ? 2.5 : 0.8), y <= height - s * 0.8 else { return false }
        if hand == .right ? y > line.y(ScoreNotation.topLine, .left) - s : y < line.y(0, .right) + s { return false }
        return layout.voices(bar: bar, staff: hand).allSatisfy { voice in
            // A tie passes through the room beside the notes due: into a later note on the right, from an earlier one on the left.
            let isUnderTie = voice.events.indices.contains { index in
                let end = voice.events[index].start
                return voice.ties[index].contains { note, tie in
                    (left ? tie.start < beat && end >= beat : tie.start <= beat && end > beat) && abs(voice.written[index][note].step - cross.step) < 4
                }
            }
            let isUnderBeam = voice.beams.contains { group in
                guard (left ? group.dropFirst() : group.dropLast()).contains(where: { voice.events[$0].start == beat }) else { return false }
                let steps = voice.written[group].joined().map(\.step)
                return voice.stemUp(at: group.lowerBound) ? cross.step > (steps.max() ?? 0) + 4 : cross.step < (steps.min() ?? 0) - 4
            }
            return !isUnderTie && !isUnderBeam
        }
    }

    /// "× F♯4  × A4" between the staves where they are free and the note due is on the upper one, else under the music.
    private func draw(_ names: [String], in context: GraphicsContext) {
        let text = context.resolve(Text(names.map { "× \($0)" }.joined(separator: "  "))
            .font(.system(size: max(s * 1.5, 12), weight: .semibold)).foregroundStyle(Color.wrongNote))
        let size = text.measure(in: CGSize(width: line.width, height: height))
        let steps = { (hand: ScoreEvent.Hand) in layout.voices(bar: bar, staff: hand).flatMap { $0.written.joined().map(\.step) } }
        // Only for a note due on the upper staff.
        let isBetweenFree = heads.allSatisfy { $0.hand == .right } && steps(.right).allSatisfy { $0 >= 0 } && steps(.left).allSatisfy { $0 <= ScoreNotation.topLine }
        let y = isBetweenFree ? (line.y(0, .right) + line.y(ScoreNotation.topLine, .left)) / 2 : height - size.height / 2
        let x = max(min(line.x(beat) - s, line.width - size.width - 4), 4)
        let box = CGRect(x: x - 3, y: y - size.height / 2, width: size.width + 6, height: size.height)
        context.fill(Path(roundedRect: box, cornerRadius: 4), with: .color(.surface))
        context.draw(text, at: CGPoint(x: x, y: y), anchor: .leading)
    }

    private func stroke(from start: CGPoint, to end: CGPoint, width: CGFloat, in context: GraphicsContext) {
        context.stroke(Path { $0.move(to: start); $0.addLine(to: end) }, with: .color(.wrongNote), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }
}
