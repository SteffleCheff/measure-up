import SwiftUI

/// A titled grid to pick one option, as pills like the segmented pickers. The pick is in ink: brass is for the Start button. Every option gets the same width, so the choices line up whatever their labels.
struct ChoiceChips<Value: Hashable>: View {
    let title: String
    let options: [(value: Value, label: String)]
    let columns: Int
    @Binding var selection: Value
    /// The accessibility identifier of the chip for each value.
    let id: (Value) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: title)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
                ForEach(options, id: \.value) { option in
                    let isSelected = selection == option.value
                    Button { selection = option.value } label: {
                        Text(option.label)
                            .font(.subheadline.weight(isSelected ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.horizontal, 4)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(isSelected ? Color.textPrimary : .surface, in: Capsule())
                            .overlay(Capsule().strokeBorder(isSelected ? Color.clear : Color.divider))
                            .foregroundStyle(isSelected ? Color.appBackground : .textPrimary)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(id(option.value))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }
}
