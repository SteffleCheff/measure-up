import SwiftUI

/// The first songs of the songbook: the song being played and the next one on the path. The songbook's list starts
/// with them, so the closed card at the foot of home shows them too.
enum SongbookTop {
    struct Row: Identifiable {
        let score: Score
        let detail: String
        var id: String { score.id }
    }


    /// The song the learner plays now and the next song on the path when it is another. The songbook starts with the
    /// same rows, so the two read as one. When today's plan already has the song played now, home shows it as a note,
    /// so the next song on the path comes first. Analyses every song: call it when progress changes, not on every frame.
    static func rows(songs: [Score], lastSongID: String, progress: ProgressStore, todaySongID: String? = nil) -> [Row] {
        var rows: [Row] = []
        if let last = songs.first(where: { $0.id == lastSongID }) {
            let share = PathProgress.bestShare(last, bests: progress.songBests(for: last.id), bothHands: false)
            rows.append(Row(score: last, detail: share > 0 ? "Keep going, best \(share.formatted(.percent.precision(.fractionLength(0))))" : "Keep going"))
        }
        let piece = PathProgress.nextPiece(songs: PathProgress.analyse(songs), states: PathProgress.states(lastPassed: progress.skillsLastPassed),
                                           bests: { progress.songBests(for: $0.id) },
                                           finished: { PathProgress.isFinished($0, bests: progress.songBests(for: $0.id), plays: progress.plays) })
        if let piece, piece.score.id != lastSongID {
            let row = Row(score: piece.score, detail: "Next on your path")
            if rows.first?.id == todaySongID { rows.insert(row, at: 0) } else { rows.append(row) }
        }
        return rows
    }
}

extension EnvironmentValues {
    /// The songbook's first rows, worked out by home when progress changes and handed down to the songs list.
    @Entry var songbookTop: [SongbookTop.Row] = []
}

/// The first notes of a melody on a small treble staff, without stems: enough to recognise a song at a glance.
struct OpeningStaff: View {
    let notes: [Int]
    var lineGap: CGFloat = 4.5
    var ink: Color = .textPrimary

    var body: some View {
        Canvas { context, size in
            let bottom = size.height / 2 + 2 * lineGap
            var lines = Path()
            for line in 0..<5 {
                let y = bottom - CGFloat(line) * lineGap
                lines.move(to: CGPoint(x: 0, y: y))
                lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(lines, with: .color(Color.textPrimary.opacity(0.35)), lineWidth: 0.75)
            guard !notes.isEmpty else { return }
            // Melodies sit around the staff; move them by octaves so the middle note is near the middle line.
            let steps = notes.map(Self.step)
            let middle = steps.sorted()[steps.count / 2]
            // No clef, so only the shape counts: the middle note sits on the middle line.
            let shift = middle - 34
            let slot = (size.width - lineGap * 2) / CGFloat(max(notes.count, 1))
            for (index, step) in steps.enumerated() {
                let position = step - shift - 30
                let center = CGPoint(x: lineGap + slot * (CGFloat(index) + 0.5), y: bottom - CGFloat(position) * lineGap / 2)
                var ledgers = Path()
                for ledger in stride(from: -2, through: position, by: -2) {
                    let y = bottom - CGFloat(ledger) * lineGap / 2
                    ledgers.move(to: CGPoint(x: center.x - lineGap, y: y)); ledgers.addLine(to: CGPoint(x: center.x + lineGap, y: y))
                }
                for ledger in stride(from: 10, through: position, by: 2) {
                    let y = bottom - CGFloat(ledger) * lineGap / 2
                    ledgers.move(to: CGPoint(x: center.x - lineGap, y: y)); ledgers.addLine(to: CGPoint(x: center.x + lineGap, y: y))
                }
                context.stroke(ledgers, with: .color(Color.textPrimary.opacity(0.35)), lineWidth: 0.75)
                let head = Path(ellipseIn: CGRect(x: -lineGap * 0.62, y: -lineGap * 0.45, width: lineGap * 1.24, height: lineGap * 0.9))
                    .applying(CGAffineTransform(rotationAngle: -0.38).concatenating(CGAffineTransform(translationX: center.x, y: center.y)))
                context.fill(head, with: .color(ink))
            }
        }
    }

    /// Diatonic steps from C0, so the staff positions follow the white keys. A sharp sits on the note below.
    static func step(_ midi: Int) -> Int {
        let steps = [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6]
        return (midi / 12 - 1) * 7 + steps[midi % 12]
    }
}
