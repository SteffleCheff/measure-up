import SwiftUI

struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
    }
}

/// The main action of a screen: accent fill, dark text.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PrimaryButtonLabel(configuration: configuration)
    }
}

/// A ButtonStyle cannot read `isEnabled` reliably itself, a View inside it can.
private struct PrimaryButtonLabel: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Color.onAccent)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color.accent, in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

/// A quiet second action next to a primary one: surface fill with a hairline border.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SecondaryButtonLabel(configuration: configuration)
    }
}

private struct SecondaryButtonLabel: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.textPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.divider))
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
    }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}

/// How far something is, as a thin brass ring. A full ring shows a check mark.
struct ProgressRing: View {
    /// From 0 to 1.
    var value: Double
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            Circle().stroke(Color.divider, lineWidth: size * 0.1)
            Circle().trim(from: 0, to: min(max(value, 0), 1))
                .stroke(Color.accent, style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if value >= 1 {
                Image(systemName: "checkmark").font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(Color.accent)
            }
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.3), value: value)
        .accessibilityHidden(true)
    }
}

/// A small grey label above a group, like "This week". Sentence case reads faster than spaced capitals.
struct Eyebrow: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.eyebrow)
            .foregroundStyle(Color.textSecondary)
    }
}
