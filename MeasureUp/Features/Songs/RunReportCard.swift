import SwiftUI

/// The end of a run through a song, under the sheet music so its marks stay in view: the clean bars on a bar with the goal
/// marked, what went wrong most, and what to do next. The star is only for a run that reached the goal.
struct RunReportCard<Buttons: View>: View {
    enum Shape {
        /// Upright: everything under each other.
        case column
        /// Landscape on iPad: the buttons beside the text, to leave the music room.
        case row
        /// Landscape on iPhone: two lines, because the keys it covers are only 68 points high.
        case short
    }

    let report: RunReport
    let shape: Shape
    @ViewBuilder let buttons: Buttons

    var body: some View {
        Group {
            switch shape {
            case .column:
                Card {
                    VStack(spacing: 10) {
                        title
                        goalBar
                        goal
                        sentence
                        if let timing = report.timing { colours(timing) }
                        buttons.padding(.top, 4)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                }
            case .row:
                Card {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                title
                                goal
                            }
                            goalBar
                            sentence.font(.subheadline)
                            if let timing = report.timing { colours(timing) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        buttons.fixedSize()
                    }
                }
            case .short:
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            title
                            goal
                        }
                        sentence.font(.subheadline)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    buttons.fixedSize()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
                .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
            }
        }
        .frame(maxWidth: shape == .short ? .infinity : shape == .row ? 760 : 460)
        .padding(.horizontal, shape == .short ? 8 : 16)
        .padding(.bottom, shape == .short ? 4 : 12)
        .transition(.opacity)
        .accessibilityElement(children: .contain)
    }

    private var title: some View {
        Text(report.title)
            .font(.system(shape == .column ? .title2 : .title3, design: .serif).weight(.semibold).monospacedDigit())
            .foregroundStyle(Color.textPrimary)
            .accessibilityIdentifier("song-cleanBars")
    }

    private var goalBar: some View {
        GoalBar(value: report.share, goal: RunReport.goal, reachesGoal: report.reachesGoal)
    }

    @ViewBuilder private var goal: some View {
        Group {
            if report.reachesGoal {
                Label(report.goalText, systemImage: "star.fill").foregroundStyle(Color.accent)
                    // VoiceOver would read the star as "Favorite".
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(report.goalText)
            } else {
                Text(report.goalText).foregroundStyle(Color.textSecondary)
            }
        }
        .font(.subheadline.weight(.semibold))
        .accessibilityIdentifier("song-goal")
    }

    private var sentence: some View {
        Text(report.sentence)
            .foregroundStyle(Color.textPrimary)
            .accessibilityIdentifier("song-mistakes")
    }

    /// The colours of the marks on the music, with how many notes got each.
    private func colours(_ timing: BeatFollower.Summary) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { legend(timing) }
            VStack(alignment: .leading, spacing: 2) { legend(timing) }
        }
        .font(.footnote.monospacedDigit())
        .foregroundStyle(Color.textSecondary)
    }

    @ViewBuilder private func legend(_ timing: BeatFollower.Summary) -> some View {
        legendItem("\(timing.onTime) on time", .onTime)
        legendItem("\(timing.early + timing.late) early or late", .offBeat)
        legendItem("\(timing.missed) missed", .missedNote)
        if timing.wrongNotes > 0 {
            Text("\(timing.wrongNotes) wrong").foregroundStyle(Color.wrongNote).fixedSize()
        }
    }

    private func legendItem(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(title)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}
