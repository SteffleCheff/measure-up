import SwiftUI

/// Sheet music on a grand staff: right hand on the treble staff, left hand on the bass staff.
/// Bars wrap into lines that fit the width, and the view scrolls to keep the cursor visible.
struct GrandStaffView: View {
    let score: Score
    /// Bars and hands of the current step. Notes outside are dimmed.
    var focusBars: ClosedRange<Int>?
    var hands: Hands = .both
    /// Start beat of the moment to play or hear now.
    var cursor: Double?
    /// A line before the notes at this beat, where a phrase starts. Without a cursor the view opens there.
    var startLine: Double?
    /// Focused notes that start before this beat are shown as played.
    var playedBefore: Double?
    /// A wrong key the learner just pressed, drawn as a red note head at the cursor.
    var wrongNote: Int?
    /// The keys of the last try: rings on the notes that matched, red crosses for the others.
    var playedKeys: PlayedKeys?
    /// Rhythm marks of the focused notes, by start beat.
    var marks: [Double: BeatFollower.Mark] = [:]
    /// Bars that went wrong most in the last run, circled like a teacher does with a pencil.
    var circledBars: Set<Int> = []
    var showsChords = false
    /// Off leaves the room for the numbers, so the music does not jump when they are switched.
    var showsFingers = true
    /// Bars without finger numbers while the others keep them.
    var unfingeredBars: Set<Int> = []
    /// The notes at this beat keep their finger numbers, also where they are off.
    var fingeredBeat: Double?
    /// Off for music that only needs one staff, like a rhythm.
    var showsBass = true
    /// Distance between two staff lines.
    var spacing: CGFloat = 9
    /// Upper bound for the practice page. Dense bars can still take more room.
    var barsPerLine: Int?

    /// Gives all lines the height of the highest and stops scrolling only between two lines, for a view as high as some whole lines.
    var showsWholeLines = false

    @State private var cache = LayoutCache()

    var body: some View {
        GeometryReader { geometry in
            let layout = cache.layout(for: score)
            let lines = cache.systems(for: layout, width: geometry.size.width, spacing: spacing, barsPerLine: barsPerLine)
            let ranges = lines.map(\.bars)
            let evenHeight = showsWholeLines ? lines.map { lineHeight(of: $0.bars, layout: layout, spacing: $0.spacing) }.max() : nil
            // Only measure the lines around the offer. During play the cursor leads.
            let phrase = cursor == nil ? startLine.flatMap {
                Self.topLine(toShow: score.bar(atBeat: $0), lines: ranges, in: geometry.size.height) { index in
                    evenHeight ?? lineHeight(of: lines[index].bars, layout: layout, spacing: lines[index].spacing)
                }
            } : nil
            ScrollViewReader { proxy in
                ScrollView {
                    // Lazy: each song card on iPad shows the first bars only, and drawing every line of every song froze the app.
                    LazyVStack(spacing: 0) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                            let bars = line.bars, spacing = line.spacing
                            let extra = layout.extraSpaces(bars: bars), between = showsBass ? layout.extraSpaceBetween(bars: bars) : 0
                            let music = SystemCanvas(staff: self, layout: layout, bars: bars, spacing: spacing, extraAbove: extra.above, extraBetween: between)
                            music
                                .equatable()
                                .frame(height: evenHeight ?? lineHeight(of: bars, layout: layout, spacing: spacing))
                                .overlay { marks(of: playedKeys.flatMap { bars.contains(score.bar(atBeat: $0.moment.start)) ? $0 : nil }, on: music) }
                                .id(index)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(LineSnap(lineHeight: evenHeight))
                .onAppear { scroll(proxy, lines: ranges, phrase: phrase, animated: false) }
                .onChange(of: ranges) { scroll(proxy, lines: ranges, phrase: phrase, animated: false) }
                .onChange(of: scrollTarget) { scroll(proxy, lines: ranges, phrase: phrase, animated: true) }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(focusBars.map { "Sheet music, bars \($0.lowerBound) to \($0.upperBound)" } ?? "Sheet music")
        .accessibilityIdentifier("grandStaff")
    }

    /// The played keys over one line. Their own layer, so a key does not draw the music again and the marks can fade.
    private func marks(of keys: PlayedKeys?, on music: SystemCanvas) -> some View {
        GeometryReader { proxy in
            ZStack {
                if let keys {
                    PlayedKeysMarks(keys: keys, layout: music.layout, line: music.geometry(width: proxy.size.width), height: proxy.size.height,
                                    showsChords: showsChords)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: keys == nil)
        }
        .allowsHitTesting(false)
    }

    private func lineHeight(of bars: ClosedRange<Int>, layout: ScoreLayout, spacing: CGFloat) -> CGFloat {
        let extra = layout.extraSpaces(bars: bars), between = showsBass ? layout.extraSpaceBetween(bars: bars) : 0
        return spacing * (SystemCanvas.heightInSpaces - (showsBass ? 0 : 8.5) + (showsChords ? SystemCanvas.chordSpaces : 0)
            + CGFloat(extra.above + extra.below + between))
    }

    /// The height that shows every line at this width, for a short phrase on a page that scrolls itself.
    func fullHeight(width: CGFloat) -> CGFloat { lineHeights(width: width).reduce(0, +) }

    /// The height of each line at this width.
    func lineHeights(width: CGFloat) -> [CGFloat] {
        let layout = ScoreLayout(score: score)
        return layout.systems(width: width, spacing: spacing, barsPerLine: barsPerLine).map { lineHeight(of: $0.bars, layout: layout, spacing: $0.spacing) }
    }

    /// The largest distance between two staff lines, from 6 to `spacing`, that needs no more lines of music than 6 does.
    func fittingSpacing(width: CGFloat) -> CGFloat {
        let layout = ScoreLayout(score: score)
        func lines(at spacing: CGFloat) -> Int {
            layout.systems(width: width, spacing: spacing, barsPerLine: barsPerLine).count
        }
        let fewest = lines(at: 6)
        return stride(from: spacing, to: 6, by: -0.5).first { lines(at: $0) == fewest } ?? 6
    }

    private var scrollTarget: Int {
        cursor.map(score.bar(atBeat:)) ?? circledBars.min() ?? focusBars?.lowerBound ?? 1
    }

    /// The line to scroll to the top so that a bar shows with the bar before and after it, or the line of the bar itself where
    /// the view is too low for that.
    static func topLine(toShow bar: Int, lines: [ClosedRange<Int>], in height: CGFloat, lineHeight: (Int) -> CGFloat) -> Int? {
        guard let line = lines.firstIndex(where: { $0.contains(bar) }) else { return nil }
        let before = lines.firstIndex { $0.contains(bar - 1) } ?? line, after = lines.firstIndex { $0.contains(bar + 1) } ?? line
        return (before...after).map(lineHeight).reduce(0, +) <= height ? before : line
    }

    private func scroll(_ proxy: ScrollViewProxy, lines: [ClosedRange<Int>], phrase: Int?, animated: Bool) {
        guard let line = phrase ?? lines.firstIndex(where: { $0.contains(scrollTarget) }) else { return }
        // The line to play at the top, so the lines after it are in view to read ahead.
        withAnimation(animated ? .easeInOut(duration: 0.3) : nil) { proxy.scrollTo(line, anchor: .top) }
    }
}

/// Ends a swipe at the top of a line. Without a line height the music scrolls freely.
private nonisolated struct LineSnap: ScrollTargetBehavior {
    let lineHeight: CGFloat?

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard let lineHeight, lineHeight > 0 else { return }
        target.rect.origin.y = (target.rect.origin.y / lineHeight).rounded() * lineHeight
    }
}

/// Keeps the prepared layout of the score on screen, so it is built once and not on every redraw.
private final class LayoutCache {
    private var layout: ScoreLayout?
    private var arrangement: (width: CGFloat, spacing: CGFloat, barsPerLine: Int?, lines: [ScoreLayout.System])?

    func layout(for score: Score) -> ScoreLayout {
        if let layout, layout.score.id == score.id, layout.score.events.count == score.events.count { return layout }
        let fresh = ScoreLayout(score: score)
        layout = fresh
        arrangement = nil
        return fresh
    }

    func systems(for layout: ScoreLayout, width: CGFloat, spacing: CGFloat, barsPerLine: Int?) -> [ScoreLayout.System] {
        if let arrangement, arrangement.width == width, arrangement.spacing == spacing, arrangement.barsPerLine == barsPerLine {
            return arrangement.lines
        }
        let lines = layout.systems(width: width, spacing: spacing, barsPerLine: barsPerLine)
        arrangement = (width, spacing, barsPerLine, lines)
        return lines
    }
}

/// One line of music: both staves, a header with brace and clefs, then the bars.
private struct SystemCanvas: View {
    static let heightInSpaces: CGFloat = 19.4
    /// Extra room above the treble staff for chord names.
    static let chordSpaces: CGFloat = 2.5

    let staff: GrandStaffView
    let layout: ScoreLayout
    let bars: ClosedRange<Int>
    /// Distance between two staff lines, see `ScoreLayout.systems`.
    let spacing: CGFloat
    /// Room above the treble staff for high notes, in spaces.
    let extraAbove: Double
    /// Room between the staves for low notes of the upper and high notes of the lower one, in spaces.
    let extraBetween: Double

    private var score: Score { staff.score }
    /// A line breaks where the key changes, so one key holds for the whole line.
    private var key: Key { score.keySignature(ofBar: bars.lowerBound) }
    private var showsTime: Bool { layout.showsTime(before: bars.lowerBound) }

    var body: some View {
        Canvas { context, size in
            let s = spacing
            let page = geometry(width: size.width)
            let (y, barX, x, barsLeft) = (page.y, page.barX, page.x, page.barX(bars.lowerBound))
            let left = s * 1.5
            let ink = GraphicsContext.Shading.color(.textPrimary.opacity(0.6))
            let staves: [ScoreEvent.Hand] = staff.showsBass ? [.right, .left] : [.right]
            let bottom = y(0, staves.last!)

            // The whole song needs no mark, and the tint would only lower the contrast of the notes.
            if let focus = staff.focusBars, focus != 1...score.barCount, focus.overlaps(bars) {
                let first = max(focus.lowerBound, bars.lowerBound), last = min(focus.upperBound, bars.upperBound)
                // Reaches the extra height of a taller line, so fingering below the bass staff stays inside.
                let top = y(Self.topLine + 4, .right) - s * CGFloat(extraAbove)
                let rect = CGRect(x: barX(first), y: top, width: barX(last + 1) - barX(first), height: size.height - s - top)
                context.fill(Path(roundedRect: rect, cornerRadius: s), with: .color(.accent.opacity(0.1)))
            }
            if let cursor = staff.cursor, bars.contains(score.bar(atBeat: cursor)) {
                let rect = CGRect(x: x(cursor) - s * 1.3, y: y(Self.topLine + 3, .right), width: s * 2.6, height: bottom + s * 1.5 - y(Self.topLine + 3, .right))
                context.fill(Path(roundedRect: rect, cornerRadius: s * 1.3), with: .color(.accent.opacity(0.3)))
            }

            for hand in staves {
                for step in stride(from: 0, through: Self.topLine, by: 2) {
                    context.stroke(line(from: CGPoint(x: left, y: y(step, hand)), to: CGPoint(x: size.width - 1, y: y(step, hand))), with: ink, lineWidth: 1)
                }
            }
            context.stroke(line(from: CGPoint(x: left, y: y(Self.topLine, .right)), to: CGPoint(x: left, y: bottom)), with: ink, lineWidth: 1.5)
            let clefColor = Color.textPrimary.opacity(0.85)
            if staff.showsBass {
                context.fill(brace(x: left - s * 0.4, top: y(Self.topLine, .right), bottom: bottom, width: s * 1.1), with: .color(.textPrimary.opacity(0.8)))
            }
            let lineStart = score.startBeat(ofBar: bars.lowerBound)
            for hand in staves { drawClef(score.clef(of: hand, atBeat: lineStart), at: left + s * 2.4, y: { y($0, hand) }, color: clefColor, in: context) }
            let signatureSteps = staves.map { ScoreNotation.signatureSteps(of: key, clef: score.clef(of: $0, atBeat: lineStart)) }
            for (hand, steps) in zip(staves, signatureSteps) {
                for (index, step) in steps.enumerated() {
                    drawAccidental(ScoreNotation.signatureCount(of: key) > 0 ? .sharp : .flat, at: CGPoint(x: left + s * (4.6 + CGFloat(index)), y: y(step, hand)),
                                   color: clefColor, in: context)
                }
            }
            if showsTime {
                let timeX = left + s * (6.3 + CGFloat(signatureSteps[0].count))
                for hand in staves {
                    for (digit, step) in zip(score.timeSignature(ofBar: bars.lowerBound), [6, 2]) {
                        context.draw(Text(verbatim: "\(digit)").font(.system(size: s * 2.5, weight: .black, design: .serif)).foregroundStyle(clefColor),
                                     at: CGPoint(x: timeX, y: y(step, hand)))
                    }
                }
            }
            if staff.showsChords {
                for chord in score.chords ?? [] where bars.contains(score.bar(atBeat: chord.start)) {
                    context.draw(Text(chord.name).font(.system(size: s * 1.5, weight: .medium)).foregroundStyle(Color.textPrimary),
                                 at: CGPoint(x: x(chord.start) - s * 0.6, y: s * 0.2), anchor: .topLeading)
                }
            }

            for bar in bars {
                let endX = barX(bar + 1)
                context.stroke(line(from: CGPoint(x: endX, y: y(Self.topLine, .right)), to: CGPoint(x: endX, y: bottom)), with: ink, lineWidth: bar == score.barCount ? 3 : 1)
                // The first number stands over the brace, clear of the clef and the notes, the others over the first notes of their bar.
                let isFirst = bar == bars.lowerBound
                let numberY = y(0, .right) - s * CGFloat(isFirst ? 12.2 : layout.numberStep(ofBar: bar)) / 2
                context.draw(Text(verbatim: "\(bar)").font(.system(size: s * 1.1, weight: .medium)).foregroundStyle(Color.textSecondary),
                             at: CGPoint(x: isFirst ? s * 0.3 : barX(bar) + s * 0.15, y: numberY), anchor: .bottomLeading)

                if let wrong = staff.wrongNote, let cursor = staff.cursor, score.bar(atBeat: cursor) == bar {
                    let hand: ScoreEvent.Hand = staff.hands == .left || (staff.hands == .both && wrong < 60) ? .left : .right
                    drawWrongNote(wrong, at: x(cursor) + s * 1.6, y: { y($0, hand) }, clef: score.clef(of: hand, atBeat: cursor), in: context)
                }
                for hand in staves {
                    for voice in layout.voices(bar: bar, staff: hand) {
                        draw(voice, on: hand, bar: bar, x: x, y: { y($0, hand) }, lineEnds: (barsLeft, size.width), barMiddle: (barX(bar) + endX) / 2, in: context)
                    }
                }
            }
            for clef in score.clefs ?? [] where clef.start > lineStart && staves.contains(clef.hand) && bars.contains(score.bar(atBeat: clef.start)) {
                // A new clef stands small before its first note, or before the bar line.
                let bar = score.bar(atBeat: clef.start)
                let clefX = score.startBeat(ofBar: bar) == clef.start ? barX(bar) - s * 1.1 : x(clef.start) - s * CGFloat(layout.lead(at: clef.start, staff: clef.hand) + 1.6)
                drawClef(clef.clef, at: clefX, size: 0.7, y: { y($0, clef.hand) }, color: clefColor, in: context)
            }

            if let start = staff.startLine, bars.contains(score.bar(atBeat: start)) {
                // Left of the signs of the first notes, on both staves.
                let lead = staves.map { layout.lead(at: start, staff: $0) }.max() ?? 0
                let lineX = x(start) - s * CGFloat(lead + 0.9)
                context.stroke(line(from: CGPoint(x: lineX, y: y(Self.topLine + 3, .right)), to: CGPoint(x: lineX, y: bottom + s * 1.5)),
                               with: .color(.accent), style: StrokeStyle(lineWidth: max(s * 0.3, 2), lineCap: .round))
            }

            for bar in bars where staff.circledBars.contains(bar) {
                // Over the finger numbers, and with its corner under the number of the bar.
                let top = y(Self.topLine + 4, .right) - s * (0.7 + CGFloat(extraAbove))
                let right = min(barX(bar + 1) + s * 0.4, size.width - s * 0.2)
                let rect = CGRect(x: barX(bar) - s * 0.4, y: top, width: right - barX(bar) + s * 0.4, height: size.height - s * 0.5 - top)
                context.stroke(pencilLoop(in: rect), with: .color(.wrongNote), style: StrokeStyle(lineWidth: max(s * 0.26, 2), lineCap: .round, lineJoin: .round))
            }
        }
    }

    func geometry(width: CGFloat) -> LineGeometry {
        let s = spacing
        let trebleBottom = s * (7.5 + (staff.showsChords ? Self.chordSpaces : 0) + CGFloat(extraAbove))
        let barsLeft = s * CGFloat(layout.headerSpaces(before: bars.lowerBound))
        // Bars share the line by their weights, so a bar full of sixteenths is wider than one with a whole note.
        let lineWeights = bars.map { layout.weights[$0 - 1] }
        let scale = (width - barsLeft - 1) / CGFloat(lineWeights.reduce(0, +))
        var edges = [barsLeft]
        for weight in lineWeights { edges.append(edges.last! + CGFloat(weight) * scale) }
        return LineGeometry(spacing: s, width: width, bars: bars, trebleBottom: trebleBottom,
                            bassBottom: trebleBottom + s * (8.5 + CGFloat(extraBetween)), edges: edges, layout: layout)
    }

    private static let topLine = ScoreNotation.topLine

    private func isActive(bar: Int, hand: ScoreEvent.Hand) -> Bool {
        (staff.focusBars?.contains(bar) ?? true) && staff.hands.includes(hand)
    }

    private func color(of event: ScoreEvent) -> Color {
        guard isActive(bar: score.bar(atBeat: event.start), hand: event.hand) else { return .textPrimary.opacity(0.3) }
        switch staff.marks[event.start] {
        case .onTime: return .onTime
        case .early, .late: return .offBeat
        case .missed: return .missedNote
        case nil: break
        }
        if event.start == staff.cursor { return .accent }
        if let played = staff.playedBefore, event.start < played { return .playedNote }
        return .textPrimary
    }

    private func drawClef(_ clef: Clef, at x: CGFloat, size: CGFloat = 1, y: (Int) -> CGFloat, color: Color, in context: GraphicsContext) {
        let text = clef == .treble ? Text(verbatim: "𝄞").font(.system(size: spacing * 8.6 * size)) : Text(verbatim: "𝄢").font(.system(size: spacing * 3.6 * size))
        // The treble clef curls around the G line, the dots of the bass clef sit around the F line, also when it is small.
        let step = clef == .treble ? y(4) - spacing * 0.35 * size : y(6) + spacing * 0.5 * size
        context.draw(text.foregroundStyle(color), at: CGPoint(x: x, y: step))
    }

    /// One voice on one staff in one bar: notes with their beams and ties, group numbers and rests.
    private func draw(_ voice: ScoreLayout.Voice, on hand: ScoreEvent.Hand, bar: Int, x columnX: (Double) -> CGFloat, y: (Int) -> CGFloat,
                      lineEnds: (left: CGFloat, right: CGFloat), barMiddle: CGFloat, in context: GraphicsContext) {
        let s = spacing
        let xs = zip(voice.events, voice.shifts).map { columnX($0.start) + CGFloat($1) * s }
        var beams: [Int: Beam] = [:]
        for group in voice.beams {
            let beam = Beam(events: Array(voice.events[group]), notes: Array(voice.written[group]), xs: Array(xs[group]), y: y, spacing: s, stemUp: voice.stemUp(at: group.lowerBound))
            for (offset, index) in group.enumerated() { beams[index] = beam.with(index: offset) }
            beam.draw(in: context, color: { color(of: voice.events[group.lowerBound + $0]) })
        }
        for (index, (event, notes)) in zip(voice.events, voice.written).enumerated() {
            let color = color(of: event), offsets = voice.headOffsets(at: index)
            draw(event, notes: notes, at: xs[index], y: y, color: color, stemUp: voice.stemUp(at: index), beam: beams[index], voiceStemUp: voice.stemUp, in: context)
            let headX = { (note: Int) in xs[index] + s * CGFloat(offsets[note]) }
            for (note, tie) in voice.ties[index] {
                // From an earlier line the tie comes in after the key signature.
                let isOnLine = bars.contains(score.bar(atBeat: tie.start))
                let from = isOnLine ? columnX(tie.start) + s * CGFloat(tie.offset + 0.7) : lineEnds.left - s * 0.6
                drawTie(at: y(notes[note].step), from: from, to: headX(note) - s * 0.7, above: tie.above, color: color, in: context)
            }
            for (note, above) in voice.tiedOnward[index] where bar == bars.upperBound {
                drawTie(at: y(notes[note].step), from: headX(note) + s * 0.7, to: lineEnds.right - s * 0.3, above: above, color: color, in: context)
            }
            if voice.ringing.contains(index) {
                for note in notes.indices {
                    drawTie(at: y(notes[note].step), from: headX(note) + s * 0.5, to: headX(note) + s * 2, above: false, color: color, in: context)
                }
            }
        }
        for tuplet in voice.tuplets {
            drawTuplet(tuplet, of: voice, from: columnX(tuplet.start), to: columnX(tuplet.lastStart), y: y, beams: beams, in: context)
        }
        for rest in voice.rests {
            let isWholeBar = rest.beats >= score.beatsPerBar(ofBar: bar)
            drawRest(beats: isWholeBar ? 4 : rest.written.beats, at: isWholeBar ? barMiddle : columnX(rest.start), y: y,
                     color: isActive(bar: bar, hand: hand) ? .textPrimary.opacity(0.8) : .textPrimary.opacity(0.3), in: context)
        }
    }

    /// The number of a triplet or another group at its beam, with a bracket where no beam joins the notes.
    private func drawTuplet(_ tuplet: ScoreLayout.Tuplet, of voice: ScoreLayout.Voice, from startX: CGFloat, to endX: CGFloat, y: (Int) -> CGFloat,
                            beams: [Int: Beam], in context: GraphicsContext) {
        let s = spacing
        let color = color(of: voice.events[tuplet.events.lowerBound])
        let steps = tuplet.events.flatMap { voice.written[$0].map(\.step) }
        guard let low = steps.min(), let high = steps.max() else { return }
        let isAbove = voice.stemUp(at: tuplet.events.lowerBound)
        // Past the ends of the stems.
        let ends = tuplet.events.map { index in
            beams[index]?.tip ?? (isAbove ? y(voice.written[index].last?.step ?? high) - s * 3.4 : y(voice.written[index].first?.step ?? low) + s * 3.4)
        }
        let place = isAbove ? ends.min()! - s * 0.9 : ends.max()! + s * 0.9
        let middle = tuplet.isBeamed ? ((ends.first ?? place) + (ends.last ?? place)) / 2 + s * (isAbove ? -0.9 : 0.9) : place
        let stemX = s * (isAbove ? 0.58 : -0.58)
        let centre = CGPoint(x: (startX + endX) / 2 + (tuplet.isBeamed ? stemX : 0), y: middle)
        context.draw(Text(verbatim: "\(tuplet.number)").font(.system(size: s * 1.25, weight: .semibold, design: .serif).italic()).foregroundStyle(color), at: centre)
        guard !tuplet.isBeamed else { return }
        let left = startX - s * 0.8, right = endX + s * 0.8, hook = s * (isAbove ? 0.6 : -0.6)
        let numberWidth = s * (tuplet.number > 9 ? 1 : 0.7)
        context.stroke(Path {
            $0.move(to: CGPoint(x: left, y: place + hook))
            $0.addLine(to: CGPoint(x: left, y: place))
            $0.addLine(to: CGPoint(x: max(centre.x - numberWidth, left), y: place))
            $0.move(to: CGPoint(x: min(centre.x + numberWidth, right), y: place))
            $0.addLine(to: CGPoint(x: right, y: place))
            $0.addLine(to: CGPoint(x: right, y: place + hook))
        }, with: .color(color), lineWidth: s * 0.12)
    }

    /// `voiceStemUp` is set where the staff has two voices.
    private func draw(_ event: ScoreEvent, notes: [ScoreNotation.WrittenNote], at x: CGFloat, y: (Int) -> CGFloat, color: Color, stemUp: Bool, beam: Beam?, voiceStemUp: Bool?,
                      in context: GraphicsContext) {
        let s = spacing
        let shape = ScoreNotation.shape(forBeats: event.written.beats)
        let steps = notes.map(\.step)
        guard let low = steps.first, let high = steps.last else { return }
        let fill = GraphicsContext.Shading.color(color)
        // With the stem down a shifted head sits left of the column, so the signs of the chord move out of its way.
        let offsets = ScoreNotation.headOffsets(steps: steps, stemUp: stemUp), signColumns = ScoreNotation.signColumns(of: notes)
        let dotSteps = shape.isDotted ? Set(ScoreNotation.dotSteps(of: steps, isLowerVoice: voiceStemUp == false)) : []

        for ledger in Set(ScoreNotation.ledgerSteps(for: low) + ScoreNotation.ledgerSteps(for: high)) {
            context.stroke(line(from: CGPoint(x: x - s * 1.1, y: y(ledger)), to: CGPoint(x: x + s * 1.1, y: y(ledger))), with: fill, lineWidth: 1.2)
        }
        for (index, step) in steps.enumerated() {
            var head = context
            head.translateBy(x: x + s * CGFloat(offsets[index]), y: y(step))
            head.rotate(by: .degrees(-20))
            let oval = Path(ellipseIn: CGRect(x: -s * 0.62, y: -s * 0.43, width: s * 1.24, height: s * 0.86))
            if shape.isFilled { head.fill(oval, with: fill) } else { head.stroke(oval, with: fill, lineWidth: s * 0.2) }
            if let accidental = notes[index].accidental, let column = signColumns[index] {
                drawAccidental(accidental, at: CGPoint(x: x - s * CGFloat(1.6 + (offsets.contains { $0 < 0 } ? 1.5 : 0) + Double(column) * 1.1), y: y(step)), color: color, in: context)
            }
        }
        for step in dotSteps {
            // Past every head of the chord, so no dot sits on one.
            let dotX = x + s * CGFloat(1 + max(offsets.max() ?? 0, 0))
            for dot in 0..<(shape.isDoubleDotted ? 2 : 1) {
                context.fill(Path(ellipseIn: CGRect(x: dotX + s * CGFloat(dot) * 0.55, y: y(step) - s * 0.17, width: s * 0.34, height: s * 0.34)), with: fill)
            }
        }
        // Longer for the flags of short notes, and at least up to the middle line for notes on ledger lines.
        let stem = s * (3.4 + 0.8 * CGFloat(max(shape.flags - 2, 0)))
        let tip = beam?.tip ?? (stemUp ? min(y(high) - stem, y(Self.topLine / 2)) : max(y(low) + stem, y(Self.topLine / 2)))
        if shape.hasStem {
            let stemX = x + s * 0.58 * (stemUp ? 1 : -1)
            context.stroke(line(from: CGPoint(x: stemX, y: stemUp ? y(low) : y(high)), to: CGPoint(x: stemX, y: tip)), with: fill, lineWidth: s * 0.13)
            for flag in 0..<(beam == nil ? shape.flags : 0) {
                let start = tip + CGFloat(flag) * s * 0.8 * (stemUp ? 1 : -1)
                let direction: CGFloat = stemUp ? 1 : -1
                context.stroke(Path {
                    $0.move(to: CGPoint(x: stemX, y: start))
                    $0.addCurve(to: CGPoint(x: stemX + s * 0.9, y: start + direction * s * 2.4),
                                control1: CGPoint(x: stemX + s * 0.2, y: start + direction * s * 0.9),
                                control2: CGPoint(x: stemX + s * 1.3, y: start + direction * s * 1.3))
                }, with: fill, lineWidth: s * 0.18)
            }
        }
        if event.start == staff.fingeredBeat || staff.showsFingers && !staff.unfingeredBars.contains(staff.score.bar(atBeat: event.start)),
           let finger = event.finger {
            // A little over one space past the stem tip or the head, and never inside the staff. Beamed stems can be longer than usual.
            let fingerY = voiceStemUp ?? (event.writtenStaff == .right)
                ? min(y(Self.topLine + 2), (stemUp && shape.hasStem ? tip : y(high)) - s * 1.25)
                : max(y(-2), (!stemUp && shape.hasStem ? tip : y(low)) + s * 1.25)
            context.draw(Text(verbatim: "\(finger)").font(.system(size: s * 1.15, weight: .medium)).foregroundStyle(color.opacity(0.8)),
                         at: CGPoint(x: x, y: fingerY))
        }
    }

    /// A red note head with its sign and ledger lines, beside the cursor so the target note stays visible.
    private func drawWrongNote(_ midi: Int, at x: CGFloat, y: (Int) -> CGFloat, clef: Clef, in context: GraphicsContext) {
        let s = spacing
        let step = ScoreNotation.step(of: midi, clef: clef, in: key)
        for ledger in ScoreNotation.ledgerSteps(for: step) {
            context.stroke(line(from: CGPoint(x: x - s * 1.1, y: y(ledger)), to: CGPoint(x: x + s * 1.1, y: y(ledger))), with: .color(.wrongNote), lineWidth: 1.2)
        }
        var head = context
        head.translateBy(x: x, y: y(step))
        head.rotate(by: .degrees(-20))
        head.fill(Path(ellipseIn: CGRect(x: -s * 0.62, y: -s * 0.43, width: s * 1.24, height: s * 0.86)), with: .color(.wrongNote))
        if Note.isBlack(midi) {
            drawAccidental(ScoreNotation.spelling(of: midi, in: key).alteration > 0 ? .sharp : .flat, at: CGPoint(x: x - s * 1.6, y: y(step)), color: .wrongNote, in: context)
        }
    }

    /// A flat's bowl, not the middle of the glyph, sits on its line.
    private func drawAccidental(_ accidental: ScoreNotation.Accidental, at point: CGPoint, color: Color, in context: GraphicsContext) {
        let s = spacing
        context.draw(Text(accidental.rawValue).font(.system(size: s * 1.8)).foregroundStyle(color),
                     at: CGPoint(x: point.x, y: point.y - (accidental == .flat ? s * 0.35 : 0)))
    }

    /// The curve between two heads at the same height.
    private func drawTie(at noteY: CGFloat, from startX: CGFloat, to endX: CGFloat, above: Bool, color: Color, in context: GraphicsContext) {
        let s = spacing, direction: CGFloat = above ? -1 : 1
        let base = noteY + direction * s * 0.7
        // Never shorter than a head, so it still reads as a curve between close notes.
        let startX = min(startX, endX - s * 0.9)
        context.stroke(Path {
            $0.move(to: CGPoint(x: startX, y: base))
            $0.addQuadCurve(to: CGPoint(x: endX, y: base), control: CGPoint(x: (startX + endX) / 2, y: base + direction * s * 1.1))
        }, with: .color(color), lineWidth: s * 0.15)
    }

    private func drawRest(beats: Double, at x: CGFloat, y: (Int) -> CGFloat, color: Color, in context: GraphicsContext) {
        let s = spacing
        switch beats {
        case 2...:
            // A whole rest hangs from the fourth line, a half rest sits on the middle line.
            let isWhole = beats >= 4
            let top = isWhole ? y(6) : y(4) - s * 0.5
            context.fill(Path(CGRect(x: x - s * 0.6, y: top, width: s * 1.2, height: s * 0.5)), with: .color(color))
            context.stroke(line(from: CGPoint(x: x - s * 1, y: isWhole ? top : top + s * 0.5), to: CGPoint(x: x + s * 1, y: isWhole ? top : top + s * 0.5)), with: .color(color), lineWidth: 1)
        default:
            // Drawn as paths: the system font has no rest glyphs. Centred on the middle line.
            let centre = CGPoint(x: x, y: y(4))
            let ink = GraphicsContext.Shading.color(color)
            let style = StrokeStyle(lineWidth: s * 0.42, lineCap: .round, lineJoin: .round)
            if beats >= 1 {
                context.stroke(quarterRest(at: centre, spacing: s), with: ink, style: style)
            } else {
                let rest = flaggedRest(dots: ScoreNotation.shape(forBeats: beats).flags, at: centre, spacing: s)
                context.stroke(rest.stem, with: ink, style: StrokeStyle(lineWidth: s * 0.22, lineCap: .round))
                context.stroke(rest.flags, with: ink, style: StrokeStyle(lineWidth: s * 0.3, lineCap: .round))
                context.fill(rest.dots, with: ink)
            }
            if ScoreNotation.shape(forBeats: beats).isDotted {
                context.fill(Path(ellipseIn: CGRect(x: x + s * 0.9, y: y(5) - s * 0.17, width: s * 0.34, height: s * 0.34)), with: .color(color))
            }
        }
    }

    /// A zigzag down to the right with a hook at the bottom, three spaces tall.
    private func quarterRest(at c: CGPoint, spacing s: CGFloat) -> Path {
        Path {
            $0.move(to: CGPoint(x: c.x - s * 0.25, y: c.y - s * 1.5))
            $0.addLine(to: CGPoint(x: c.x + s * 0.35, y: c.y - s * 0.7))
            $0.addLine(to: CGPoint(x: c.x - s * 0.3, y: c.y + s * 0.1))
            $0.addLine(to: CGPoint(x: c.x + s * 0.3, y: c.y + s * 0.8))
            $0.addCurve(to: CGPoint(x: c.x - s * 0.1, y: c.y + s * 1.5),
                        control1: CGPoint(x: c.x - s * 0.4, y: c.y + s * 0.7),
                        control2: CGPoint(x: c.x - s * 0.55, y: c.y + s * 1.3))
        }
    }

    /// An eighth rest has one dot, a sixteenth rest two, and so on, one space apart, all hooked to a slanted stem.
    private func flaggedRest(dots: Int, at c: CGPoint, spacing s: CGFloat) -> (stem: Path, flags: Path, dots: Path) {
        let half = s * (0.5 + CGFloat(dots) * 0.5), top = c.y - half, bottom = c.y + half
        let stemX = { (y: CGFloat) in c.x + s * 0.45 - (y - top) / (bottom - top) * s * 0.9 }
        var stem = Path(), flags = Path(), dotPath = Path()
        stem.move(to: CGPoint(x: stemX(top), y: top))
        stem.addLine(to: CGPoint(x: stemX(bottom), y: bottom))
        for index in 0..<dots {
            let dotY = top + s * (0.55 + CGFloat(index))
            let dot = CGPoint(x: stemX(dotY) - s * 0.75, y: dotY)
            dotPath.addEllipse(in: CGRect(x: dot.x - s * 0.28, y: dot.y - s * 0.28, width: s * 0.56, height: s * 0.56))
            flags.move(to: dot)
            flags.addQuadCurve(to: CGPoint(x: stemX(dotY - s * 0.45), y: dotY - s * 0.45), control: CGPoint(x: dot.x + s * 0.5, y: dot.y + s * 0.15))
        }
        return (stem, flags, dotPath)
    }

    /// A loop drawn by hand: it leans inwards on its way round, so its end passes inside its start.
    private func pencilLoop(in rect: CGRect) -> Path {
        // Nearly a rectangle, so it goes around the notes and finger numbers in the corners of the bar.
        let bend = { (value: Double) in (value < 0 ? -1 : 1) * pow(abs(value), 1.0 / 3) }
        return Path { path in
            for step in 0...90 {
                let turn = Double(step) / 84
                let angle = (turn * 360 - 115) * .pi / 180
                let point = CGPoint(x: rect.midX + rect.width / 2 * (1 - 0.05 * turn) * bend(cos(angle)),
                                    y: rect.midY + rect.height / 2 * (1 - 0.015 * turn) * bend(sin(angle)))
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
    }

    private func line(from start: CGPoint, to end: CGPoint) -> Path {
        Path { $0.move(to: start); $0.addLine(to: end) }
    }

    /// A curly brace, thick in the middle of each half and pointed at the ends.
    private func brace(x: CGFloat, top: CGFloat, bottom: CGFloat, width: CGFloat) -> Path {
        let middle = (top + bottom) / 2
        let half = (bottom - top) / 2
        return Path { path in
            path.move(to: CGPoint(x: x, y: top))
            path.addCurve(to: CGPoint(x: x - width, y: middle), control1: CGPoint(x: x - width * 1.4, y: top + half * 0.25), control2: CGPoint(x: x + width * 0.3, y: middle - half * 0.3))
            path.addCurve(to: CGPoint(x: x, y: bottom), control1: CGPoint(x: x + width * 0.3, y: middle + half * 0.3), control2: CGPoint(x: x - width * 1.4, y: bottom - half * 0.25))
            path.addCurve(to: CGPoint(x: x - width * 0.75, y: middle), control1: CGPoint(x: x - width * 0.9, y: bottom - half * 0.3), control2: CGPoint(x: x + width * 0.1, y: middle + half * 0.4))
            path.addCurve(to: CGPoint(x: x, y: top), control1: CGPoint(x: x + width * 0.1, y: middle - half * 0.4), control2: CGPoint(x: x - width * 0.9, y: top + half * 0.3))
            path.closeSubpath()
        }
    }
}

extension SystemCanvas: Equatable {
    static func == (a: Self, b: Self) -> Bool {
        a.bars == b.bars && a.spacing == b.spacing && a.extraAbove == b.extraAbove && a.extraBetween == b.extraBetween && a.shown == b.shown
    }

    /// What this line shows of the staff, so a note played on another line does not draw this one again.
    private var shown: [AnyHashable] {
        let start = score.startBeat(ofBar: bars.lowerBound), end = score.startBeat(ofBar: bars.upperBound + 1)
        let cursor = staff.cursor.flatMap { (start..<end).contains($0) ? $0 : nil }
        return [score, staff.focusBars, staff.hands, cursor, cursor == nil ? nil : staff.wrongNote, staff.marks.filter { (start..<end).contains($0.key) },
                staff.playedBefore.map { min(max($0, start), end) }, staff.circledBars.filter(bars.contains),
                staff.showsChords, staff.showsFingers, staff.unfingeredBars.filter(bars.contains), staff.fingeredBeat, staff.showsBass, staff.spacing, staff.startLine]
    }
}

/// Where things stand on one line of music.
struct LineGeometry {
    let spacing: CGFloat
    let width: CGFloat
    let bars: ClosedRange<Int>
    /// The bottom line of each staff.
    let trebleBottom: CGFloat
    let bassBottom: CGFloat
    /// The left edge of each bar, and the right edge of the last one.
    let edges: [CGFloat]
    let layout: ScoreLayout

    func y(_ step: Int, _ hand: ScoreEvent.Hand) -> CGFloat { (hand == .right ? trebleBottom : bassBottom) - CGFloat(step) * spacing / 2 }

    func barX(_ bar: Int) -> CGFloat { edges[min(max(bar - bars.lowerBound, 0), edges.count - 1)] }

    /// The column of the notes that start at `beat`.
    func x(_ beat: Double) -> CGFloat {
        let score = layout.score
        let bar = min(max(score.bar(atBeat: beat), bars.lowerBound), bars.upperBound)
        let offset = layout.columns[bar - 1][beat] ?? (beat - score.startBeat(ofBar: bar)) / score.beatsPerBar(ofBar: bar)
        return barX(bar) + spacing * 2 + CGFloat(offset) * (barX(bar + 1) - barX(bar) - spacing * 2.5)
    }
}

/// The beam of one group of eighths or shorter notes: one stem direction, and a straight line that all stems reach.
private struct Beam {
    let stemUp: Bool
    /// Where the stem of the note at `index` ends.
    var tip: CGFloat = 0
    private var stemXs: [CGFloat] = []
    private var tips: [CGFloat] = []
    private var flags: [Int] = []
    private var spacing: CGFloat = 0

    init(events: [ScoreEvent], notes: [[ScoreNotation.WrittenNote]], xs: [CGFloat], y: (Int) -> CGFloat, spacing s: CGFloat, stemUp: Bool) {
        let lows = notes.map { $0.first?.step ?? 0 }, highs = notes.map { $0.last?.step ?? 0 }
        self.stemUp = stemUp
        spacing = s
        flags = events.map { ScoreNotation.shape(forBeats: $0.written.beats).flags }
        // Each beam past the second makes the stems a little longer, so the beams stay clear of the heads.
        let extra = s * 0.8 * CGFloat(max((flags.max() ?? 0) - 2, 0))
        stemXs = xs.map { $0 + s * 0.58 * (stemUp ? 1 : -1) }
        // The head each stem grows away from, and the slant of the beam, then the beam goes as close to the heads
        // as the stems allow: the outer stems keep their natural length, inner ones a fair one.
        let headSteps = stemUp ? highs : lows
        let heads = headSteps.map(y)
        let span = max(stemXs[stemXs.count - 1] - stemXs[0], 1)
        let rise = -s * ScoreNotation.beamRise(steps: headSteps, width: span / s)
        let line = stemXs.map { rise * ($0 - stemXs[0]) / span }
        let minStems = notes.indices.map { index in
            // A sign left of its head sits under the beam coming from the stem before, so that stem grows past it.
            let hasSignUnderBeam = index > 0 && (stemUp ? notes[index].last : notes[index].first)?.accidental != nil
            return s * ((index == 0 || index == notes.count - 1 ? 3.4 : 2.8) + (hasSignUnderBeam ? 1.2 : 0)) + extra
        }
        let offsets = notes.indices.map { stemUp ? heads[$0] - minStems[$0] - line[$0] : heads[$0] + minStems[$0] - line[$0] }
        // Like single stems, the ones of notes on ledger lines reach the middle line, so the beam stays off those lines.
        let middle = y(ScoreNotation.topLine / 2)
        let reaching = line.map { middle - $0 }
        let offset = (stemUp ? (offsets + reaching).min() : (offsets + reaching).max()) ?? 0
        tips = line.map { $0 + offset }
    }

    func with(index: Int) -> Beam {
        var beam = self
        beam.tip = tips[index]
        return beam
    }

    /// The main beam over the whole group, one more between sixteenths, 32nds and 64ths, and a short stub for a single one.
    func draw(in context: GraphicsContext, color: (Int) -> Color) {
        let s = spacing, inward: CGFloat = stemUp ? 1 : -1
        let bar = { (from: CGPoint, to: CGPoint, level: CGFloat) in
            Path {
                $0.move(to: CGPoint(x: from.x, y: from.y + inward * level))
                $0.addLine(to: CGPoint(x: to.x, y: to.y + inward * level))
                $0.addLine(to: CGPoint(x: to.x, y: to.y + inward * (level + s * 0.5)))
                $0.addLine(to: CGPoint(x: from.x, y: from.y + inward * (level + s * 0.5)))
                $0.closeSubpath()
            }
        }
        let point = { (index: Int) in CGPoint(x: stemXs[index], y: tips[index]) }
        let slope = (tips[tips.count - 1] - tips[0]) / max(stemXs[stemXs.count - 1] - stemXs[0], 1)
        for index in 0..<stemXs.count - 1 {
            let shading = GraphicsContext.Shading.color(color(index))
            context.fill(bar(point(index), point(index + 1), 0), with: shading)
            for level in 1..<max(min(flags[index], flags[index + 1]), 1) {
                context.fill(bar(point(index), point(index + 1), s * 0.8 * CGFloat(level)), with: shading)
            }
        }
        for index in stemXs.indices where flags[index] >= 2 {
            let before = index > 0 ? flags[index - 1] : 0, after = index < flags.count - 1 ? flags[index + 1] : 0
            let length = s * 1.1 * (index > 0 ? -1 : 1)
            let end = CGPoint(x: stemXs[index] + length, y: tips[index] + slope * length)
            for level in 1..<flags[index] where max(before, after) <= level {
                context.fill(bar(point(index), end, s * 0.8 * CGFloat(level)), with: .color(color(index)))
            }
        }
    }
}

#Preview {
    if let score = SongLibrary.loadBundled().songs.first {
        GrandStaffView(score: score, focusBars: 1...4, hands: .right, cursor: 2, playedBefore: 2)
            .padding()
            .background(Color.appBackground)
    }
}

/// A single, non-scrolling line from the actual score on the music stand.
struct PhraseStaff: View {
    let score: Score
    let bars: ClosedRange<Int>
    let hands: Hands
    let cursor: Double?
    /// A line before the notes at this beat.
    var startLine: Double? = nil
    @State private var cache = LayoutCache()

    var body: some View {
        let layout = cache.layout(for: score)
        let bass = hands != .right && score.hasNotes(inBars: bars, hands: .left)
        let extra = layout.extraSpaces(bars: bars)
        let between = bass ? layout.extraSpaceBetween(bars: bars) : 0
        let height = SystemCanvas.heightInSpaces - (bass ? 0 : 8.5) + CGFloat(extra.above + between + extra.below)
        GeometryReader { geo in
            let header = CGFloat(layout.headerSpaces(before: bars.lowerBound))
            let weight = bars.reduce(0.0) { $0 + layout.weights[$1 - 1] }
            let spacing = min(geo.size.height / height, (geo.size.width - 1) / (header + CGFloat(weight) + 0.5))
            let staff = GrandStaffView(score: score, hands: hands, cursor: cursor, startLine: startLine, showsBass: bass)
            SystemCanvas(staff: staff, layout: layout, bars: bars, spacing: spacing, extraAbove: extra.above, extraBetween: between)
                .frame(height: spacing * height)
                .frame(maxHeight: .infinity)
        }
        .accessibilityLabel("Bars \(bars.lowerBound) to \(bars.upperBound)")
    }
}
