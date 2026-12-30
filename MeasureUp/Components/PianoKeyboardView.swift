import SwiftUI

/// An on-screen piano. It shows pressed notes from `NoteInput` (MIDI or touch) and target notes,
/// and touches feed the same `NoteInput`, so it is a full input when no piano is connected.
/// The keys keep their real colours in both looks and sit in a dark bed with a brass line along the top, like a piano.
struct PianoKeyboardView: View {
    @Environment(NoteInput.self) private var input

    var range: ClosedRange<Int> = 48...72
    var targetNotes: Set<Int> = []
    /// Changes with each new moment, so a key due again right away lets go briefly and the repeat shows.
    var targetID: Double?
    /// Target notes for the left hand, shown blue instead of brass.
    var leftHandNotes: Set<Int> = []
    /// The finger to use, shown on a target key.
    var fingers: [Int: Int] = [:]
    /// Shown red, above pressed and target notes, e.g. a wrong answer.
    var wrongNotes: Set<Int> = []
    /// Outlined in green: keys that matched the notes just played.
    var matchedNotes: Set<Int> = []
    /// Keys below this note are tinted for the left hand, the others for the right.
    var splitsHandsAt: Int?
    var showLabels = false
    var isInteractive = true

    @State private var touchedNotes: [ObjectIdentifier: Int] = [:]
    @State private var isReleasingTargets = false
    @State private var hasAppeared = false

    /// The smallest range from a C that holds `notes` and is at least ten white keys wide, so keys stay big on a phone.
    static func compactRange(covering notes: [Int]) -> ClosedRange<Int> {
        guard let lowest = notes.min(), let highest = notes.max() else { return 60...76 }
        let low = lowest - lowest % 12
        let high = max(highest, low + 16)
        return low...(Note.isBlack(high) ? high + 1 : high)
    }

    /// At least C3 to C5, widened to hold `notes`, starting and ending on a white key. Fits both hands of a song.
    static func wideRange(covering notes: [Int]) -> ClosedRange<Int> {
        let low = min(notes.min() ?? 48, 48), high = max(notes.max() ?? 72, 72)
        return (Note.isBlack(low) ? low - 1 : low)...(Note.isBlack(high) ? high + 1 : high)
    }

    private var whiteKeys: [Int] { range.filter { !Note.isBlack($0) } }

    /// The left edge and width of a key on a keyboard `width` points wide, inside its 4-point bed. Falling notes line up with it.
    static func keySpan(of note: Int, in range: ClosedRange<Int>, width: CGFloat) -> (x: CGFloat, width: CGFloat) {
        let whiteKeys = range.filter { !Note.isBlack($0) }
        let whiteWidth = width / CGFloat(whiteKeys.count)
        guard Note.isBlack(note) else { return (CGFloat(whiteKeys.firstIndex(of: note) ?? 0) * whiteWidth, whiteWidth - 1.5) }
        let whiteIndex = whiteKeys.firstIndex(of: note - 1) ?? 0
        return (CGFloat(whiteIndex + 1) * whiteWidth - whiteWidth * 0.31, whiteWidth * 0.62)
    }

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack(alignment: .topLeading) {
                ForEach(whiteKeys + range.filter(Note.isBlack), id: \.self) { note in
                    let span = Self.keySpan(of: note, in: range, width: geometry.size.width)
                    key(note, width: span.width, height: Note.isBlack(note) ? height * 0.62 : height)
                        .offset(x: span.x)
                }
            }
            .frame(width: geometry.size.width, height: height, alignment: .topLeading)
            .background(Color.keyBed)
            .overlay {
                if isInteractive {
                    MultiTouchSurface { points in
                        updateTouches(points.mapValues { note(at: $0, whiteWidth: geometry.size.width / CGFloat(whiteKeys.count), height: height) })
                    }
                    .accessibilityHidden(true)
                }
            }
        }
        .padding(.top, 5)
        .padding([.horizontal, .bottom], 4)
        .background(Color.keyBed, in: UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.accent.opacity(0.8)).frame(height: 2).accessibilityHidden(true)
        }
        .task(id: targetID) {
            // Only a new moment lets go of the keys, not appearing, so the targets show from the start.
            guard hasAppeared else { hasAppeared = true; return }
            isReleasingTargets = true
            try? await Task.sleep(for: .milliseconds(90))
            isReleasingTargets = false
        }
        // The task runs again each time the keyboard appears, like when switching back to its tab.
        .onDisappear { hasAppeared = false }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pianoKeyboard")
    }

    private enum KeyState { case idle, target, played, wrong }

    private func key(_ note: Int, width: CGFloat, height: CGFloat) -> some View {
        let isBlack = Note.isBlack(note)
        let state: KeyState = wrongNotes.contains(note) ? .wrong
            : input.pressedNotes.contains(note) ? .played
            : targetNotes.contains(note) && !isReleasingTargets ? .target
            : .idle
        let fill: Color = switch state {
        case .wrong: .wrongNote
        case .played: .playedNote
        case .target: leftHandNotes.contains(note) ? .leftHand : .accent
        case .idle: isBlack ? .keyBlack : .keyWhite
        }
        let label: Color = switch state {
        case .wrong, .target: .onAccent
        case .played: Color.keyBlack.opacity(0.8)
        case .idle: Color.keyBlack.opacity(0.6)
        }
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: isBlack ? 3 : 5, bottomTrailingRadius: isBlack ? 3 : 5)
        return shape
            .fill(fill)
            .overlay {
                if let split = splitsHandsAt, state == .idle, !isBlack {
                    shape.fill((note < split ? Color.leftHand : .accent).opacity(0.35))
                }
            }
            .overlay {
                // A faint edge and front lip keep the ebony keys apart from the dark bed.
                if isBlack {
                    shape.strokeBorder(Color.keyWhite.opacity(0.16), lineWidth: 0.75)
                    if state == .idle {
                        Rectangle().fill(Color.keyWhite.opacity(0.1)).frame(height: max(3, height * 0.06))
                            .padding(.horizontal, 2).padding(.bottom, 2)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
            }
            .overlay {
                if matchedNotes.contains(note) {
                    // The keys keep their colours in both looks, so the green follows the key: dark on ivory, light on ebony.
                    // A dark edge inside keeps it apart from a gold pressed key.
                    shape.strokeBorder(Color.keyBed, lineWidth: 4.5)
                    shape.strokeBorder(isBlack ? Color(light: 0x86B37F, dark: 0x86B37F) : Color(light: 0x3F7A4A, dark: 0x3F7A4A), lineWidth: 3)
                }
            }
            .overlay(alignment: .bottom) {
                if state == .target, let finger = fingers[note] {
                    Text("\(finger)")
                        .font(.system(size: min(width * 0.5, 18), weight: .bold))
                        .foregroundStyle(Color.onAccent)
                        .padding(.bottom, isBlack || !showLabels ? 6 : 26)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottom) {
                if showLabels && !isBlack {
                    Text(Note.name(note))
                        .font(.system(size: min(width * 0.34, 15), weight: .medium))
                        .foregroundStyle(label)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.bottom, 6)
                }
            }
            .frame(width: width, height: height)
            .animation(.easeOut(duration: 0.08), value: state)
            .accessibilityElement()
            .accessibilityLabel(Note.name(note))
            .accessibilityIdentifier("key-\(note)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { tapForAccessibility(note) }
    }

    private func note(at point: CGPoint, whiteWidth: CGFloat, height: CGFloat) -> Int? {
        let whiteIndex = Int(point.x / whiteWidth)
        guard point.x >= 0, whiteKeys.indices.contains(whiteIndex) else { return nil }
        let white = whiteKeys[whiteIndex]
        if point.y < height * 0.62 {
            let offsetInKey = point.x - CGFloat(whiteIndex) * whiteWidth
            if offsetInKey > whiteWidth * 0.69, range.contains(white + 1), Note.isBlack(white + 1) { return white + 1 }
            if offsetInKey < whiteWidth * 0.31, range.contains(white - 1), Note.isBlack(white - 1) { return white - 1 }
        }
        return white
    }

    /// Sliding a finger to another key releases the old note and plays the new one.
    private func updateTouches(_ notesByTouch: [ObjectIdentifier: Int?]) {
        let next = notesByTouch.compactMapValues { $0 }
        let before = Set(touchedNotes.values)
        let after = Set(next.values)
        touchedNotes = next
        before.subtracting(after).forEach { input.noteOff($0) }
        after.subtracting(before).forEach { input.noteOn($0) }
    }

    private func tapForAccessibility(_ note: Int) {
        input.noteOn(note)
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            input.noteOff(note)
        }
    }
}

#Preview {
    PianoKeyboardView(targetNotes: [60, 64, 67], showLabels: true)
        .frame(height: 160)
        .padding()
        .environment(NoteInput())
}

/// Reports every finger on the keyboard, so chords can be played by touch.
private struct MultiTouchSurface: UIViewRepresentable {
    let onChange: ([ObjectIdentifier: CGPoint]) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.isMultipleTouchEnabled = true
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.onChange = onChange
    }

    final class TouchView: UIView {
        var onChange: ([ObjectIdentifier: CGPoint]) -> Void = { _ in }
        private var points: [ObjectIdentifier: CGPoint] = [:]

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { track(touches) }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { track(touches) }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { release(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { release(touches) }

        private func track(_ touches: Set<UITouch>) {
            touches.forEach { points[ObjectIdentifier($0)] = $0.location(in: self) }
            onChange(points)
        }

        private func release(_ touches: Set<UITouch>) {
            touches.forEach { points[ObjectIdentifier($0)] = nil }
            onChange(points)
        }
    }
}
