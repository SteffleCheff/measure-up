import SwiftUI

/// The eight stages as one row of numbers: tap one to show it. The line under each number fills with the share of the stage
/// that is learned, and the learner's own stage is brass. The path and the songbook use the same strip.
struct StageStrip: View {
    @Binding var stage: Int
    @Environment(PathModel.self) private var path
    @State private var width: CGFloat = 0

    /// From this width each number has the title of its stage under it.
    private static let titlesWidth: CGFloat = 560

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(path.map.stages) { item in
                Button { stage = item.number } label: { label(item) }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Stage \(item.number), \(item.title)")
                    .accessibilityValue(value(item))
                    .accessibilityAddTraits(item.number == stage ? [.isButton, .isSelected] : .isButton)
                    .accessibilityIdentifier("stage-\(item.number)")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        // Eight numbers side by side have no room for the largest text. The title of the open stage is below, at full size.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func label(_ item: LearningMap.Stage) -> some View {
        let isShown = item.number == stage
        return VStack(spacing: 2) {
            Text("\(item.number)")
                .font(.system(isShown ? .title : .title3, design: .serif).weight(isShown ? .semibold : .regular))
                .foregroundStyle(item.number == path.stage ? Color.accent : isShown ? Color.textPrimary : Color.textSecondary)
                .frame(height: 34)
            if width >= Self.titlesWidth {
                Text(item.title)
                    .font(.caption.weight(isShown ? .semibold : .regular))
                    .foregroundStyle(isShown ? Color.textPrimary : Color.textSecondary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            Capsule().fill(Color.divider)
                .frame(height: 3)
                .overlay(alignment: .leading) {
                    GeometryReader { Capsule().fill(Color.textPrimary).frame(width: $0.size.width * share(item)) }
                }
        }
        .padding(.top, 6)
        .padding(.bottom, 7)
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background {
            if isShown {
                // The edge shows the tab in the dark, where paper and page are close.
                let tab = UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12)
                tab.fill(Color.surface)
                tab.strokeBorder(Color.divider)
            }
        }
        .contentShape(Rectangle())
    }

    private func share(_ item: LearningMap.Stage) -> Double {
        let count = path.map.things(inStage: item.number).count
        return count == 0 ? 0 : Double(path.learnedCount(inStage: item.number)) / Double(count)
    }

    private func value(_ item: LearningMap.Stage) -> String {
        let count = path.map.things(inStage: item.number).count
        return count == 0 ? item.summary : "\(path.learnedCount(inStage: item.number)) of \(count) things learned"
    }
}
