import SwiftUI

/// A tune drawn as it is found: heard and found notes at their height, the others as rings on one line, so the ear has to say
/// whether the next one goes up or down.
struct TuneQuestionView: View {
    let session: GameSession
    let tune: Tune
    var isShort = false

    var body: some View {
        VStack(spacing: isShort ? 8 : 20) {
            Text(tune.title).font(.system(isShort ? .title3 : .title, design: .serif).weight(.semibold)).foregroundStyle(Color.textPrimary).multilineTextAlignment(.center)
                .accessibilityIdentifier("prompt")
            contour
                .frame(maxWidth: 520)
                .frame(height: isShort ? 90 : 180)
                .accessibilityElement()
                .accessibilityLabel("\(session.tunePosition) of \(tune.notes.count) notes found")
                .accessibilityIdentifier("tune")
            Button { session.playQuestion() } label: {
                Label("Hear the start", systemImage: "speaker.wave.2.fill")
            }
            .buttonStyle(.secondary)
            .accessibilityIdentifier("replay")
        }
    }

    private var contour: some View {
        GeometryReader { geometry in
            let events = tune.events, notes = tune.notes, length = events.last?.end ?? 1
            // As far apart as the notes last, but the short ones keep room for their dot.
            let shortest = 0.5 * length / Double(max(events.count, 1)), rooms = events.map { max($0.beats, shortest) }
            let room = geometry.size.width / rooms.reduce(0, +), narrowest = room * (rooms.min() ?? 1)
            let low = notes.min() ?? 60, span = max((notes.max() ?? 72) - low, 1), size = min(isShort ? 16 : 24, narrowest * 0.85)
            ForEach(events.indices, id: \.self) { index in
                let isFound = index < session.tunePosition
                let height = isFound ? CGFloat(notes[index] - low) / CGFloat(span) : 0.5
                let color = index < tune.heard ? Color.accent : .onTime
                Circle().fill(isFound ? color : .clear)
                    .overlay(Circle().strokeBorder(isFound ? color : index == session.tunePosition ? Color.textPrimary : .textSecondary, lineWidth: 2))
                    .frame(width: size, height: size)
                    .scaleEffect(index == session.tunePosition ? 1.15 : 1)
                    .position(x: size / 2 + room * rooms[..<index].reduce(0, +), y: size / 2 + (geometry.size.height - size) * (1 - height))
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
            HStack(spacing: 4) {
                ForEach(question.numbers.indices, id: \.self) { index in
                    let isFound = index < session.tunePosition, shape = RoundedRectangle(cornerRadius: 10)
                    VStack(spacing: 0) {
                        Text("\(question.numbers[index])").font(.footnote.monospacedDigit()).foregroundStyle(Color.textSecondary)
                        // The space stays, so the boxes keep their size.
                        Text(Note.name(pitchClass: question.notes[index], flats: question.key.usesFlats)).font(.cardTitle)
                            .foregroundStyle(Color.onTime).opacity(isFound ? 1 : 0)
                            .accessibilityHidden(!isFound)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: 48, minHeight: isShort ? 44 : 62)
                    .overlay(shape.strokeBorder(isFound ? Color.onTime : index == session.tunePosition ? .textPrimary : .divider, lineWidth: 1.5))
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
        guard session.isBandPlaying else { return Improvisation.levels[band.level] }
        return session.countIn > 0 ? "Get ready… \(session.countIn)" : session.isLearnersTurn ? "Your turn" : "Listen"
    }

    var body: some View {
        VStack(spacing: isShort ? 8 : 16) {
            Text(prompt)
                .font(.system(isShort ? .title3 : .largeTitle, design: .serif).weight(.semibold))
                .foregroundStyle(session.isLearnersTurn ? Color.accent : .textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("prompt")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: isShort ? 8 : 4), spacing: 8) {
                ForEach(1...band.chords.count, id: \.self) { bar in
                    let isLearners = Improvisation.isLearnersTurn(bar: bar), isNow = bar == session.bar, shape = RoundedRectangle(cornerRadius: 10)
                    VStack(spacing: 3) {
                        Text(band.chord(atBar: bar).name).font(.cardTitle)
                            .foregroundStyle(isNow ? Color.onAccent : isLearners ? .textPrimary : .textSecondary)
                        // The answer so far: a dot for each note, green where it fitted. The last ones, if there are many.
                        HStack(spacing: 3) {
                            ForEach(Array((session.bandMarks[bar] ?? []).suffix(8).enumerated()), id: \.offset) { _, fits in
                                Circle().fill(isNow ? Color.onAccent.opacity(fits ? 1 : 0.4) : fits ? .onTime : .offBeat).frame(width: 6, height: 6)
                            }
                        }
                        .frame(height: 6)
                    }
                    .frame(maxWidth: .infinity, minHeight: isShort ? 40 : 60)
                    .background(isNow ? Color.accent : isLearners ? .surface : .clear, in: shape)
                    .overlay(shape.strokeBorder(isLearners ? Color.accent : .divider))
                }
            }
            .frame(maxWidth: 520)
            .accessibilityElement()
            .accessibilityLabel(session.bar > 0 ? "Bar \(session.bar) of \(band.chords.count), \(session.bandChord?.name ?? "")" : "\(band.chords.count) bars")
            if !isShort || isExample {
                Text("The band plays the dark bars. You answer in the bars with a brass edge. Every lit key fits.")
                    .font(.subheadline).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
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

/// The black keys in twos and threes, the landmarks of the keyboard.
struct BlackKeyGroups: View {
    var body: some View {
        HStack(alignment: .top, spacing: 60) {
            group(2, "two")
            group(3, "three")
        }
        .accessibilityHidden(true)
    }

    private func group(_ count: Int, _ name: String) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                ForEach(0..<count, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 4).fill(Color.surface)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.textSecondary))
                        .frame(width: 24, height: 52)
                }
            }
            Text(name).font(.footnote).foregroundStyle(Color.textSecondary)
        }
    }
}

/// How loud each note of the last answer was, and the line one of them has to pass.
struct LoudnessView: View {
    let picture: Touch.Picture
    var isShort = false

    var body: some View {
        let height: CGFloat = isShort ? 60 : 130
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(Array(picture.bars.enumerated()), id: \.offset) { index, bar in
                    RoundedRectangle(cornerRadius: 6)
                        .fill(picture.sings == nil || picture.sings == index ? Color.accent : Color.textPrimary.opacity(0.5))
                        .frame(height: height * CGFloat(bar.velocity) / 127)
                        .frame(maxWidth: 44)
                }
            }
            .frame(height: height, alignment: .bottom)
            .overlay(alignment: .bottom) {
                if let line = picture.line {
                    Rectangle().fill(Color.onTime).frame(height: 2)
                        .offset(y: -height * CGFloat(min(line, 127)) / 127)
                }
            }
            HStack(spacing: 12) {
                ForEach(Array(picture.bars.enumerated()), id: \.offset) { _, bar in
                    Text(bar.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.textPrimary).frame(maxWidth: 44)
                }
            }
            if picture.line != nil, !isShort {
                Text("Your last answer. The brass note has to pass the green line.").font(.footnote).foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(14)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
        .accessibilityElement()
        .accessibilityLabel("Loudness: " + picture.bars.map { "\($0.name) \($0.velocity)" }.joined(separator: ", "))
        .accessibilityIdentifier("loudness")
    }
}
