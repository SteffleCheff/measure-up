import SwiftUI
import UIKit

/// The look of MeasureUp: the colours of a piano. Ivory paper and ebony ink in the light look, the same two swapped
/// in the dark look, and brass for the one accent. The app follows the system's light or dark setting.
nonisolated extension Color {
    /// The paper of the songbook and the screens over home. At night one step lighter than home, so the songbook card
    /// reads as lying on top of home, not sunk into it.
    static let appBackground = Color(light: 0xF5F0E6, dark: 0x262420)
    /// Home's paper. At night a deep graphite, still lighter than the stage, so home and a game read as two places.
    static let homePaper = Color(light: 0xF5F0E6, dark: 0x1C1A17)
    /// Cards and rows, one step lighter than the background.
    static let surface = Color(light: 0xFFFCF5, dark: 0x302D28)
    static let textPrimary = Color(light: 0x1E1C19, dark: 0xEFE8D8)
    static let textSecondary = textPrimary.opacity(0.62)
    static let divider = textPrimary.opacity(0.12)
    /// Brass. Dark enough on ivory and bright enough on ebony to carry text.
    static let accent = Color(light: 0x8A6A22, dark: 0xD0B06A)
    /// Text and icons on an accent fill.
    static let onAccent = Color(light: 0xFFFCF5, dark: 0x1A1815)
    /// A soft accent fill for highlights and selected rows.
    static let accentSoft = accent.opacity(0.14)
    /// A note or key that was played.
    static let playedNote = Color(light: 0xB79C5E, dark: 0x8C7743)
    static let wrongNote = Color(light: 0xB3412F, dark: 0xD9705F)
    /// Rhythm marks: on the beat, early or late, and not played in time. Green, not brass, so it reads next to amber.
    static let onTime = Color(light: 0x3F7A4A, dark: 0x86B37F)
    static let offBeat = Color(light: 0xC2741A, dark: 0xE0A050)
    static let missedNote = wrongNote.opacity(0.55)
    /// Left-hand notes, so two hands read apart on the keys. The right hand keeps the accent.
    static let leftHand = Color(light: 0x3D5E8C, dark: 0x8FA8D6)
    /// The on-screen piano keeps its real colours in both looks: ivory keys, ebony keys, in a dark bed.
    static let keyWhite = Color(light: 0xFBF7EC, dark: 0xEFE8D8)
    static let keyBlack = Color(light: 0x1E1C19, dark: 0x1A1815)
    static let keyBed = Color(light: 0x12110F, dark: 0x0A0908)

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

nonisolated extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

nonisolated extension CGFloat {
    /// One corner radius for cards, tiles and highlights.
    static let cornerRadius: CGFloat = 14
}

/// Titles are set in a serif face, like the title of a piece on sheet music. Body text stays in the system face.
extension Font {
    static let screenTitle = Font.system(.largeTitle, design: .serif).weight(.semibold)
    static let cardTitle = Font.system(.title3, design: .serif).weight(.semibold)
    /// A small label above a group, like "This week".
    static let eyebrow = Font.subheadline.weight(.semibold)
}

extension View {
    /// Playing a song or a game happens on a stage: the dark bed of the keyboard fills the screen, so the keys melt into it
    /// and the music sits on it in ivory. Choosing what to play stays on paper.
    func stage() -> some View {
        background(Color.keyBed.ignoresSafeArea()).preferredColorScheme(.dark)
            // Tells the songbook card it holds a stage, so it runs the stage on under the status bar.
            .preference(key: SongbookStageKey.self, value: true)
    }

    /// Paper for a screen on home's cover that opens a stage. SwiftUI leaves such a screen dark when the stage closes, unless
    /// it names its own light or dark.
    func paper(isUnderStage: Bool) -> some View { modifier(Paper(isUnderStage: isUnderStage)) }
}

private struct Paper: ViewModifier {
    let isUnderStage: Bool
    @Environment(\.paperScheme) private var scheme
    @State private var isNamed = false

    func body(content: Content) -> some View {
        content.background(Color.appBackground.ignoresSafeArea()).preferredColorScheme(isNamed ? scheme : nil)
            // Runs again when a song pushed on top goes back here.
            .task(id: isUnderStage) {
                isNamed = true
                guard !isUnderStage else { return }
                // Only until the stage is gone: a name would also hold for a song pushed on top, which is a stage too.
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { isNamed = false }
            }
            .onDisappear { isNamed = false }
    }
}

extension EnvironmentValues {
    /// Light or dark as on home, which never sits on a stage.
    @Entry var paperScheme: ColorScheme?
}

enum Theme {
    /// Navigation titles use the serif face too. Call once at app start.
    static func applyNavigationFonts() {
        let appearance = UINavigationBar.appearance()
        appearance.largeTitleTextAttributes = [.font: serif(.largeTitle), .foregroundColor: UIColor(Color.textPrimary)]
        appearance.titleTextAttributes = [.font: serif(.headline), .foregroundColor: UIColor(Color.textPrimary)]
    }

    private static func serif(_ style: UIFont.TextStyle) -> UIFont {
        let base = UIFontDescriptor.preferredFontDescriptor(withTextStyle: style)
        let descriptor = base.withDesign(.serif)?.withSymbolicTraits(.traitBold) ?? base
        return UIFont(descriptor: descriptor, size: 0)
    }
}
