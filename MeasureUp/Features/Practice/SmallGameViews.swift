import SwiftUI

/// A tune drawn as it is found: heard and found notes at their height, the others as rings on one line, so the ear has to say
/// whether the next one goes up or down.
struct TuneQuestionView: View {
    let session: GameSession
    let tune: Tune
    var isShort = false

    var body: some View {
        VStack(spacing: isShort ? 8 : 20) {
            Text(tune.title).font(.cardTitle).foregroundStyle(Color.textPrimary).multilineTextAlignment(.center)
                .accessibilityIdentifier("prompt")
            contour
                .frame(maxWidth: 520)
                .frame(height: isShort ? 90 : 150)
                .accessibilityElement()
                .accessibilityLabel("\(session.tunePosition) of \(tune.notes.count) notes found")
                .accessibilityIdentifier("tune")
            Button { session.playQuestion() } label: {
                Label("Play again", systemImage: "speaker.wave.2.fill")
            }
            .buttonStyle(.secondary)
            .accessibilityIdentifier("replay")
        }
    }

    private var contour: some View {
        GeometryReader { geometry in
            let events = tune.events, notes = tune.notes, length = events.last?.end ?? 1
            let low = notes.min() ?? 60, span = max((notes.max() ?? 72) - low, 1), size: CGFloat = 16
            ForEach(Array(events.enumerated()), id: \.offset) { index, event in
                let isFound = index < session.tunePosition
                let height = isFound ? CGFloat(notes[index] - low) / CGFloat(span) : 0.5
                let color = index < tune.heard ? Color.accent : .onTime
                Circle().fill(isFound ? color : .clear)
                    .overlay(Circle().strokeBorder(isFound ? color : index == session.tunePosition ? Color.textPrimary : .textSecondary, lineWidth: 2))
                    .frame(width: size, height: size)
                    .position(x: size / 2 + (geometry.size.width - size) * event.start / length, y: size / 2 + (geometry.size.height - size) * (1 - height))
                    .animation(.easeOut(duration: 0.25), value: isFound)
            }
        }
    }
}

/// A tune in C with the number of each note in the scale, and the same numbers to fill in the new key.
struct TransposeQuestionView: View {
    let session: GameSession
    let question: Transpose.Question
    var isShort = false

    var body: some View {
        VStack(spacing: isShort ? 8 : 16) {
            Eyebrow(text: "\(question.title), written in C")
            let spaces = 10.5 + ScoreLayout(score: question.score).weights.reduce(0, +)
            GeometryReader { geometry in
                GrandStaffView(score: question.score, hands: .right, showsFingers: false, showsBass: false, spacing: geometry.size.width / spaces)
            }
            .aspectRatio(spaces / 10.5, contentMode: .fit)
            .frame(maxWidth: (isShort ? 8 : 12) * spaces)
            .padding(12)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
            Text("Play it in \(question.key.name)")
                .font(.system(.title, design: .serif).weight(.semibold)).foregroundStyle(Color.textPrimary)
                .accessibilityIdentifier("prompt")
            HStack(spacing: 6) {
                ForEach(question.numbers.indices, id: \.self) { index in
                    let isFound = index < session.tunePosition
                    VStack(spacing: 2) {
                        Text("\(question.numbers[index])").font(.cardTitle.monospacedDigit())
                            .foregroundStyle(index == session.tunePosition ? Color.accent : .textPrimary)
                        // The space stays, so the row does not jump.
                        Text(Note.name(pitchClass: question.notes[index], flats: question.key.usesFlats)).font(.footnote)
                            .foregroundStyle(Color.onTime).opacity(isFound ? 1 : 0)
                    }
                    .frame(maxWidth: 40)
                }
            }
            .accessibilityElement(children: .combine)
            Button { session.playQuestion() } label: {
                Label("Hear it in C", systemImage: "speaker.wave.2.fill")
            }
            .buttonStyle(.secondary)
            .accessibilityIdentifier("replay")
        }
    }
}

/// The chords of the band, one for each bar, with whose turn it is.
struct ImproviseQuestionView: View {
    let session: GameSession
    let band: Improvisation
    var isShort = false
    var isExample = false

    private var prompt: String {
        if session.isBandPlaying { return session.countIn > 0 ? "Get ready… \(session.countIn)" : session.isLearnersTurn ? "Your turn" : "Listen" }
        return "Answer in the bars with a brass line, on the lit keys"
    }

    var body: some View {
        VStack(spacing: isShort ? 8 : 16) {
            Text(prompt)
                .font(.system(isShort ? .title3 : .title, design: .serif).weight(.semibold))
                .foregroundStyle(session.isLearnersTurn ? Color.accent : .textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("prompt")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: isShort ? 8 : 4), spacing: 8) {
                ForEach(1...band.chords.count, id: \.self) { bar in
                    let isLearners = Improvisation.isLearnersTurn(bar: bar)
                    Text(band.chord(atBar: bar).name).font(.cardTitle)
                        .foregroundStyle(isLearners ? Color.textPrimary : .textSecondary)
                        .frame(maxWidth: .infinity, minHeight: isShort ? 36 : 52)
                        .background(bar == session.bar ? Color.accentSoft : .surface, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isLearners ? Color.accent : .divider))
                }
            }
            .frame(maxWidth: 520)
            .accessibilityElement()
            .accessibilityLabel(session.bar > 0 ? "Bar \(session.bar) of \(band.chords.count), \(session.bandChord?.name ?? "")" : "\(band.chords.count) bars")
            if !isExample {
                Button { session.playBand() } label: {
                    Label("Start the band", systemImage: "play.fill")
                }
                .buttonStyle(.primary)
                .disabled(session.isBandPlaying)
                .accessibilityIdentifier("startBand")
            }
        }
    }
}
