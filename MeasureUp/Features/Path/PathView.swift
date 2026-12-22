import SwiftUI

/// The path as a book: every chapter with its lessons as notes on a staff, and the next lesson ready to start.
struct PathView: View {
    @Environment(ProgressStore.self) private var progress
    @State private var opened: LessonSession?
    @State private var placement: Placement?

    var body: some View {
        let book = progress.book
        let next = book.next
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your path").font(.screenTitle).foregroundStyle(Color.textPrimary)
                    Text("Chapter \(book.chapter.number) of \(Chapter.all.count). Each note is one lesson.").foregroundStyle(Color.textSecondary)
                }
                ForEach(Chapter.all) { chapter in
                    let isCurrent = chapter.number == book.chapter.number
                    NavigationLink(value: PathRoute.chapter(chapter.number)) {
                        ChapterRow(chapter: chapter, book: book, nextID: next?.entry.id, isCurrent: isCurrent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chapter \(chapter.number), \(chapter.title), \(book.doneCount(in: chapter)) of \(chapter.entries.count) lessons learned")
                    .accessibilityIdentifier("chapter-\(chapter.number)")
                    if isCurrent, let next { nextLesson(next.entry) }
                    if chapter.id != Chapter.all.last?.id { Divider() }
                }
            }
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Color.appBackground.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: PathRoute.self) { route in
            switch route {
            case .chapter(let number): ChapterView(chapter: Chapter.all[number - 1])
            case .skill(let id): if let skill = Skill.all.first(where: { $0.id == id }) { SkillView(skill: skill) }
            }
        }
        .fullScreenCover(item: $opened) { LessonView(session: $0) }
        .fullScreenCover(item: $placement) { PlacementView(placement: $0) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-path")
    }

    private func nextLesson(_ entry: Chapter.Entry) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Next lesson").font(.eyebrow).foregroundStyle(Color.accent)
                Text(entry.title).font(.cardTitle).foregroundStyle(Color.textPrimary)
                Text(entry.goal).font(.subheadline).foregroundStyle(Color.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            Group {
                switch entry {
                case .lesson(let lesson):
                    Button { opened = LessonSession(lesson: lesson) } label: { Text("Start").frame(maxWidth: .infinity) }
                case .skill(let skill):
                    NavigationLink(value: PathRoute.skill(skill.id)) { Text("Start").frame(maxWidth: .infinity) }
                }
            }
            .buttonStyle(.primary)
            .accessibilityIdentifier("path-start")
            if Placement.isUseful(states: progress.lessonStates) {
                Button { placement = Placement(states: progress.lessonStates) } label: { Text("I already play").frame(maxWidth: .infinity) }
                    .buttonStyle(.secondary)
                    .accessibilityHint("Finds the lesson to start with")
                    .accessibilityIdentifier("path-placement")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
    }
}

enum PathRoute: Hashable {
    case chapter(Int)
    case skill(Skill.ID)
}

/// A chapter in the book: its title, what it is about and its lessons on a staff.
private struct ChapterRow: View {
    let chapter: Chapter
    let book: BookProgress
    let nextID: String?
    let isCurrent: Bool

    var body: some View {
        let done = book.doneCount(in: chapter)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(chapter.number). \(chapter.title)")
                    .font(isCurrent ? .system(.title2, design: .serif).weight(.semibold) : .cardTitle)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(done == chapter.entries.count ? "Done" : "\(done) of \(chapter.entries.count)")
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(isCurrent ? Color.accent : Color.textSecondary)
            }
            Text(chapter.summary).font(.subheadline).foregroundStyle(Color.textSecondary).multilineTextAlignment(.leading)
            ChapterStaff(notes: chapter.entries.map { .init(id: $0.id, strand: $0.strand, state: book.state(of: $0), isNext: $0.id == nextID) },
                         lineGap: isCurrent ? 14 : 9)
        }
        .contentShape(Rectangle())
    }
}

/// The lessons of a chapter as notes, each on the line of its strand like on home. A double bar ends the chapter.
private struct ChapterStaff: View {
    struct Note: Identifiable {
        let id: String
        let strand: Strand
        let state: BookProgress.State
        let isNext: Bool

        /// Expression has no line of its own on five lines, so it shares the one of technique, like on home.
        var line: Int { Strand.allCases.firstIndex(of: strand == .expression ? .technique : strand) ?? 0 }
    }

    let notes: [Note]
    let lineGap: CGFloat

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, top = lineGap
            let step = (width - lineGap * 4) / CGFloat(max(notes.count - 1, 1))
            Path { path in
                for line in 0..<5 {
                    path.move(to: CGPoint(x: 0, y: top + CGFloat(line) * lineGap))
                    path.addLine(to: CGPoint(x: width, y: top + CGFloat(line) * lineGap))
                }
            }
            .stroke(Color.textPrimary.opacity(0.28), lineWidth: 1)
            Rectangle().fill(Color.textPrimary).frame(width: 1.5, height: lineGap * 4).position(x: width - 6, y: top + lineGap * 2)
            Rectangle().fill(Color.textPrimary).frame(width: 3, height: lineGap * 4).position(x: width - 1.5, y: top + lineGap * 2)
            ForEach(Array(notes.enumerated()), id: \.element.id) { index, note in
                EntryNote(state: note.state, isNext: note.isNext, height: lineGap * 0.92)
                    .position(x: lineGap * 1.2 + CGFloat(index) * step, y: top + CGFloat(note.line) * lineGap)
            }
        }
        .frame(height: lineGap * 6)
        .accessibilityHidden(true)
    }
}

/// A lesson as a note head: hollow while new, with a dot when it asks to be shown again, black when done, brass when next.
struct EntryNote: View {
    let state: BookProgress.State
    let isNext: Bool
    var height: CGFloat = 13

    var body: some View {
        let isFilled = isNext || state == .done
        Ellipse()
            .fill(isNext ? Color.accent : isFilled ? Color.textPrimary : Color.appBackground)
            .strokeBorder(isNext ? Color.accent : state == .new ? Color.textSecondary : Color.textPrimary, lineWidth: 1.6)
            .overlay { if state == .again, !isNext { Circle().fill(Color.textPrimary).frame(width: height * 0.34) } }
            .frame(width: height * 1.4, height: height)
            .rotationEffect(.degrees(-20))
            .accessibilityHidden(true)
    }
}

/// One chapter opened: its lessons in order and the piece at its end. Any of them opens, also one already learned.
struct ChapterView: View {
    let chapter: Chapter
    @Environment(\.library) private var library
    @Environment(ProgressStore.self) private var progress
    @State private var opened: LessonSession?

    var body: some View {
        let book = progress.book
        let nextID = book.next?.entry.id
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Chapter \(chapter.number)").font(.eyebrow).foregroundStyle(Color.textSecondary)
                    Text(chapter.title).font(.screenTitle).foregroundStyle(Color.textPrimary)
                }
                Text("^[\(chapter.entries.count) short lesson](inflect: true), then a piece to play. Another day you show again what you learned.")
                    .foregroundStyle(Color.textSecondary)
                VStack(spacing: 0) {
                    ForEach(Array(chapter.entries.enumerated()), id: \.element.id) { index, entry in
                        let state = book.state(of: entry)
                        Group {
                            switch entry {
                            case .lesson(let lesson):
                                Button { opened = LessonSession(lesson: lesson, isProof: state == .again) } label: {
                                    row(entry, number: index + 1, state: state, isNext: entry.id == nextID)
                                }
                            case .skill(let skill):
                                NavigationLink(value: PathRoute.skill(skill.id)) {
                                    row(entry, number: index + 1, state: state, isNext: entry.id == nextID)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(entry.id)
                        Divider()
                    }
                }
                if let song = library.songs.first(where: { $0.id == chapter.pieceID }) { piece(song) }
            }
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Color.appBackground.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $opened) { LessonView(session: $0) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-chapter")
    }

    private func row(_ entry: Chapter.Entry, number: Int, state: BookProgress.State, isNext: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            EntryNote(state: state, isNext: isNext).alignmentGuide(.firstTextBaseline) { $0[.bottom] }
            VStack(alignment: .leading, spacing: 3) {
                Text("\(number). \(entry.title)").font(.cardTitle).foregroundStyle(isNext ? Color.accent : Color.textPrimary)
                    .multilineTextAlignment(.leading)
                Text(entry.goal).font(.subheadline).foregroundStyle(Color.textSecondary).multilineTextAlignment(.leading)
                if let words = words(state, isNext: isNext) {
                    Text(words).font(.footnote.weight(.semibold)).foregroundStyle(state == .done ? Color.onTime : Color.textPrimary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }

    private func words(_ state: BookProgress.State, isNext: Bool) -> String? {
        switch state {
        case .new: isNext ? "Next" : nil
        case .started: "Not finished yet"
        case .done: "Learned"
        case .again: "Show it again without help"
        }
    }

    private func piece(_ song: Score) -> some View {
        let isFinished = PathProgress.isFinished(song, bests: progress.songBests(for: song.id), plays: progress.plays)
        return NavigationLink { SongPracticeView(score: song) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text("The piece of this chapter").font(.eyebrow).foregroundStyle(Color.textSecondary)
                HStack(alignment: .firstTextBaseline) {
                    Text(song.title).font(.cardTitle).foregroundStyle(Color.textPrimary).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: isFinished ? "checkmark" : "chevron.right").font(.body.weight(.semibold))
                        .foregroundStyle(isFinished ? Color.onTime : Color.textSecondary)
                }
                Text(isFinished ? "Finished" : "Learn it bar by bar, then play it from start to end.").font(.subheadline).foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("chapter-piece")
    }
}
