import SwiftUI

/// One track with two handles to pick a range of whole numbers, like bars 3 to 8.
/// Each handle can also be moved with VoiceOver, by swiping up or down.
struct RangeSlider: View {
    @Binding var range: ClosedRange<Int>
    let bounds: ClosedRange<Int>
    /// What VoiceOver reads for the first and the last handle, like "From bar".
    let labels: (first: String, last: String)
    /// The handles get the accessibility identifiers "<id>-first" and "<id>-last".
    let id: String
    /// Set while a drag moves the first handle, so the handles do not swap when they meet.
    @State private var dragsFirst: Bool?

    private let handle: CGFloat = 28

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width - handle
            let steps = CGFloat(max(bounds.count - 1, 1))
            let x = { (value: Int) in CGFloat(value - bounds.lowerBound) / steps * width }
            let value = { (x: CGFloat) in min(max(bounds.lowerBound + Int(((x - handle / 2) / width * steps).rounded()), bounds.lowerBound), bounds.upperBound) }
            ZStack(alignment: .leading) {
                Capsule().fill(Color.divider).frame(height: 4).padding(.horizontal, handle / 2)
                Capsule().fill(Color.accent).frame(width: x(range.upperBound) - x(range.lowerBound), height: 4).offset(x: x(range.lowerBound) + handle / 2)
                handleView(labels.first, value: range.lowerBound, id: "\(id)-first") { range = min($0, range.upperBound)...range.upperBound }
                    .offset(x: x(range.lowerBound))
                handleView(labels.last, value: range.upperBound, id: "\(id)-last") { range = range.lowerBound...max($0, range.lowerBound) }
                    .offset(x: x(range.upperBound))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2).onChanged { drag in
                let target = value(drag.location.x)
                if dragsFirst == nil {
                    let start = value(drag.startLocation.x)
                    // Handles on the same bar: the direction of the drag picks one.
                    dragsFirst = range.lowerBound == range.upperBound ? drag.translation.width < 0
                                                                      : abs(start - range.lowerBound) < abs(start - range.upperBound)
                }
                range = dragsFirst == true ? min(target, range.upperBound)...range.upperBound : range.lowerBound...max(target, range.lowerBound)
            }.onEnded { _ in dragsFirst = nil })
        }
        .frame(height: 44)
    }

    private func handleView(_ label: String, value: Int, id: String, set: @escaping (Int) -> Void) -> some View {
        Circle()
            // White in both looks, like the handle of a system slider.
            .fill(.white)
            .overlay(Circle().strokeBorder(Color.divider))
            .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
            .frame(width: handle, height: handle)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue("\(value)")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: set(min(value + 1, bounds.upperBound))
                case .decrement: set(max(value - 1, bounds.lowerBound))
                @unknown default: break
                }
            }
            .accessibilityIdentifier(id)
    }
}
