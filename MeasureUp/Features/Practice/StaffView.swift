import SwiftUI

/// One clef with five lines and a single note, with ledger lines where needed. It sits on a paper-like card:
/// a `.surface` fill with ink in `.textPrimary`, so it reads the same in the light and the dark look.
struct StaffView: View {
    let question: StaffQuestion
    var color: Color = .textPrimary

    var body: some View {
        Canvas { context, size in
            let spacing = min(size.height / 14, size.width / 12)
            let bottomY = size.height / 2 + spacing * 2
            let y = { (step: Int) in bottomY - CGFloat(step) * spacing / 2 }
            let lineColor = GraphicsContext.Shading.color(color.opacity(0.8))

            for step in stride(from: 0, through: Staff.topLine, by: 2) {
                context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y(step))); $0.addLine(to: CGPoint(x: size.width, y: y(step))) },
                               with: lineColor, lineWidth: 1.5)
            }

            let isTreble = question.clef == .treble
            let clef = Text(isTreble ? "𝄞" : "𝄢").font(.system(size: spacing * (isTreble ? 6.4 : 3.6))).foregroundStyle(color)
            // The treble clef curls around the G line (step 2), the bass clef's dots sit around the F line (step 6).
            context.draw(clef, at: CGPoint(x: spacing * 2, y: isTreble ? y(3) : y(5)), anchor: .center)

            let noteX = size.width * 0.6
            let steps = [question.step] + (question.second.map { [Staff.step(of: $0, clef: question.clef)] } ?? [])
            for ledger in Set(steps.flatMap(Staff.ledgerSteps)) {
                context.stroke(Path { $0.move(to: CGPoint(x: noteX - spacing * 1.2, y: y(ledger))); $0.addLine(to: CGPoint(x: noteX + spacing * 1.2, y: y(ledger))) },
                               with: lineColor, lineWidth: 1.5)
            }
            for step in steps {
                var head = context
                head.translateBy(x: noteX, y: y(step))
                head.rotate(by: .degrees(-20))
                head.fill(Path(ellipseIn: CGRect(x: -spacing * 0.65, y: -spacing * 0.45, width: spacing * 1.3, height: spacing * 0.9)), with: .color(color))
            }
            if Note.isBlack(question.midi) {
                let sign = Text(question.isFlat ? "\u{266D}" : "\u{266F}").font(.system(size: spacing * 2.4)).foregroundStyle(color)
                context.draw(sign, at: CGPoint(x: noteX - spacing * 1.8, y: y(question.step) - (question.isFlat ? spacing * 0.4 : 0)), anchor: .center)
            }
            // One stem for both notes of an interval, on the side away from the middle line.
            let (low, high) = (steps.min()!, steps.max()!)
            let stemUp = low + high < 8
            let stemX = noteX + (stemUp ? spacing * 0.6 : -spacing * 0.6)
            let (from, to) = stemUp ? (y(low), y(high) - spacing * 3.5) : (y(high), y(low) + spacing * 3.5)
            context.stroke(Path { $0.move(to: CGPoint(x: stemX, y: from)); $0.addLine(to: CGPoint(x: stemX, y: to)) },
                           with: .color(color), lineWidth: 2)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
        .accessibilityElement()
        .accessibilityLabel("\(question.clef == .treble ? "Treble" : "Bass") clef \(question.second == nil ? "note" : "interval")")
        .accessibilityIdentifier("staff")
    }
}

#Preview {
    VStack {
        StaffView(question: StaffQuestion(clef: .treble, midi: 60))
        StaffView(question: StaffQuestion(clef: .bass, midi: 43))
        StaffView(question: StaffQuestion(clef: .treble, midi: 70, isFlat: true))
        StaffView(question: StaffQuestion(clef: .treble, midi: 60, second: 67))
    }
    .frame(height: 400)
    .padding()
    .background(Color.appBackground)
}
