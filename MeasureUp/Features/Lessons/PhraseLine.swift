import SwiftUI

/// A phrase without a staff, as the first pages of a method book write it: each note is a bar, as long as it sounds and
/// as high as it is, with its name or its finger. The staff comes later.
struct PhraseLine: View {
    let score: Score
    var show = LessonStep.Show.keys
    var currentIndex: Int?
    /// At the learner's pace: the notes already played.
    var played = 0
    var marks: [BeatFollower.Mark?] = []
    /// iPhone in landscape: the notes rise less, so the whole phrase fits above the keys.
    var isShort = false

    @ScaledMetric(relativeTo: .body) private var barHeight: CGFloat = 30
    @State private var width: CGFloat = 0

    /// How far a note sits above the lowest one, in white keys.
    private static func step(_ note: Int) -> Int { note / 12 * 7 + [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6][note % 12] }

    var body: some View {
        let beatsPerLine = width < 520 ? 8.0 : 16
        let end = Double(score.barCount) * score.beatsPerBar
        let events = score.events
        let steps = events.map { show == .nothing ? 0 : Self.step($0.midi[0]) }
        let low = steps.min() ?? 0, high = steps.max() ?? 0
        let rise = barHeight * (isShort ? 0.3 : 0.42)
        let lineHeight = barHeight + CGFloat(high - low) * rise
        let beatWidth = width / min(beatsPerLine, max(end, 4))
        VStack(alignment: .leading, spacing: 18) {
            ForEach(0..<max(1, Int((end / beatsPerLine).rounded(.up))), id: \.self) { line in
                let from = Double(line) * beatsPerLine
                ZStack(alignment: .topLeading) {
                    Color.clear.frame(height: lineHeight)
                    ForEach(events.indices.filter { (from..<from + beatsPerLine).contains(events[$0].start) }, id: \.self) { index in
                        let event = events[index]
                        bar(event, index: index)
                            .frame(width: max(beatWidth * event.beats - 4, 8), height: barHeight)
                            .offset(x: beatWidth * (event.start - from), y: CGFloat(high - steps[index]) * rise)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityIdentifier("lesson-phrase")
    }

    private func bar(_ event: ScoreEvent, index: Int) -> some View {
        let isCurrent = index == currentIndex
        let mark = marks.indices.contains(index) ? marks[index] : nil
        let isPlayed = index < played || mark != nil
        let fill: Color = isCurrent ? .accent : color(of: mark, isPlayed: isPlayed)
        return RoundedRectangle(cornerRadius: 7)
            .fill(fill)
            .strokeBorder(isCurrent || isPlayed ? .clear : Color.divider)
            .overlay(alignment: .leading) {
                Text(text(event))
                    .font(.system(.callout, design: .serif).weight(.semibold).monospacedDigit())
                    .foregroundStyle(isCurrent || (isPlayed && mark != .missed) ? Color.onAccent : Color.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 6)
            }
            .animation(.easeOut(duration: 0.15), value: fill)
    }

    private func color(of mark: BeatFollower.Mark?, isPlayed: Bool) -> Color {
        switch mark {
        case .onTime: .onTime
        case .early, .late: .offBeat
        case .missed: .missedNote
        case nil: isPlayed ? .playedNote : .surface
        }
    }

    private func text(_ event: ScoreEvent) -> String {
        switch show {
        case .keys, .names, .staff, .staffAndKeys: LessonCoach.name(event.midi[0])
        case .fingers: event.finger.map(String.init) ?? ""
        case .nothing: ""
        }
    }

    private var label: String {
        let count = score.events.count
        switch show {
        case .nothing: return "\(count) notes, by ear"
        case .fingers: return "Fingers " + score.events.map(text).joined(separator: ", ")
        case .keys, .names, .staff, .staffAndKeys: return "Notes " + score.events.map(text).joined(separator: ", ")
        }
    }
}
