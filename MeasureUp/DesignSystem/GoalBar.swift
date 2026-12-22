import SwiftUI

/// How far a round or a run came, with a line where the goal is.
struct GoalBar: View {
    let value: Double
    let goal: Double
    let reachesGoal: Bool

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.divider).frame(height: 10)
                Capsule().fill(reachesGoal ? Color.accent : Color.playedNote)
                    .frame(width: geometry.size.width * min(max(value, 0), 1), height: 10)
                Rectangle().fill(Color.textPrimary)
                    .frame(width: 2, height: 22)
                    .offset(x: geometry.size.width * goal - 1)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 22)
        .accessibilityHidden(true)
    }
}
