import Foundation

/// A learner can leave on the result screen. Keep the proposed exercise along with
/// the actual passage, so the next visit can restore either one.
struct PieceJournal: Codable, Equatable {
    var covered: Set<Int> = []
    var clean: Set<Int> = []
    var playedWithoutHints = false
    var bestPulse: Int?
    var recalled = false
    var next: TeachingDecision?
    var hands: String?
    var tempo: Double?
    var from = 1
    var last = 1
    var restoreOriginal: Bool?
    var savedAt: Date?

    static func read(_ id: String, in defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: "teacher.journal." + id),
              let result = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return result
    }

    func save(_ id: String, in defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: "teacher.journal." + id) }
    }

    mutating func record(_ settings: PracticeSettings, score: Score, run: TeacherRun,
                         decision: TeachingDecision, cleanBars: Set<Int>, now: Date = .now) {
        guard !run.uncertain else { return }
        if run.sufficient {
            let full = settings.bars == 1...score.barCount && settings.hands == .both
            if settings.hands == .both {
                covered.formUnion(settings.bars)
                clean.formUnion(cleanBars)
            }
            if full && run.issues.isEmpty {
                if !settings.inTime && !run.usedHints {
                    playedWithoutHints = true
                    if settings.recall { recalled = true }
                }
                if let share = run.tempo { bestPulse = max(bestPulse ?? 0, share) }
            }
        }
        next = decision
        restoreOriginal = false
        hands = settings.hands.rawValue
        tempo = settings.inTime ? settings.tempo : nil
        from = settings.bars.lowerBound
        last = settings.bars.upperBound
        savedAt = now
    }
}

/// One recommendation shared by Today and the songbook. Explicit section choices
/// take priority, and never write progress until the learner plays.
struct PiecePlan {
    private let piece: PilotPiece
    private let revisit: Int?
    var phrase: PilotPhrase { piece.phrase(at: revisit.flatMap { settings.bars.contains($0) ? $0 : nil } ?? start) }
    var settings: PracticeSettings
    var title: String
    var cue: String
    var actionTitle: String
    var start: Int { settings.bars.lowerBound }
    var hands: Hands { settings.hands }

    init(piece: PilotPiece, memory: PhraseMemory, selectedBar: Int? = nil,
         journal supplied: PieceJournal? = nil, now: Date = .now) {
        let score = piece.score
        let journal = supplied ?? PieceJournal.read(score.id)
        let bar = min(score.barCount, max(1, selectedBar ?? memory.start))
        let hand: Hands = piece.melodyFirst && !memory.melodyPlayed ? .right : .both
        let line = piece.phrase(at: selectedBar ?? memory.revisit ?? bar)
        self.piece = piece
        revisit = selectedBar == nil && memory.revisit.map({ $0 >= bar }) == true ? memory.revisit : nil
        settings = .lesson(score, from: bar, hands: hand, inTime: false)
        title = line.title
        cue = line.cue
        actionTitle = bar == 1 ? "Play at my pace" : "Play from bar \(bar)"
        guard selectedBar == nil else { return }
        let returning = memory.lastVisit.map { !Calendar.current.isDate($0, inSameDayAs: now) } ?? false
        let fresh = (journal.savedAt ?? .distantPast) >= (memory.lastVisit ?? .distantPast)
        if let revisit = memory.revisit {
            title = "Join into bar \(revisit)"
            cue = bar == revisit ? "Start slowly, then carry the pulse into the next bar." :
                "Start in bar \(bar) and carry the beat through the change into bar \(revisit)."
        } else if returning && memory.completed && bar == 1 {
            title = "What comes back today?"
            cue = "Try the opening before you listen. The score stays visible. Bring the hints back whenever you like."
            actionTitle = "Try from memory"
            settings.recall = true
            settings.view = .sheetMusic
            return
        } else if bar == 1 && memory.completed {
            title = "Play the whole piece"
            cue = "Keep the melody moving, even if a note slips."
        } else if bar == 1 && piece.melodyFirst && memory.melodyPlayed {
            title = "Add the left hand"
            cue = piece.addHandCue
        } else if returning {
            cue = "Try the opening of this section before you listen. " + line.cue
        }
        guard fresh, let next = journal.next, journal.from >= 1, journal.last <= score.barCount,
              journal.from <= journal.last else { return }
        let original = Hands(rawValue: journal.hands ?? "") ?? hand
        switch next.action {
        case .focus(let bars, let pulse):
            guard bars.lowerBound >= 1, bars.upperBound <= score.barCount else { return }
            settings = .lesson(score, from: bars.lowerBound, hands: original, inTime: pulse)
            settings.bars = bars
            settings.returnBars = journal.from...journal.last
            settings.returnTempo = journal.tempo
            if pulse {
                settings.tempo = PracticeSettings.slower(than: journal.tempo ?? settings.tempo)
                settings.click = true
            }
        case .removeHints:
            settings = .lesson(score, from: 1, hands: original)
            settings.withoutHints = true
            settings.view = .sheetMusic
        case .timed:
            settings = .lesson(score, from: 1, hands: original, inTime: true)
            settings.click = true
        case .addHand:
            settings = .lesson(score, from: 1, hands: .both)
        case .slower, .repeatTake:
            guard journal.tempo != nil || next.action == .repeatTake else { return }
            let timed = journal.tempo.map { next.action == .repeatTake || $0 > PracticeSettings.slowestTempo } ?? false
            settings = .lesson(score, from: journal.from, hands: original, inTime: timed)
            settings.bars = journal.from...journal.last
            if let tempo = journal.tempo { settings.tempo = next.action == .slower ? PracticeSettings.slower(than: tempo) : tempo }
        case .continueFrom(let start):
            guard (1...score.barCount).contains(start) else { return }
            settings = .lesson(score, from: start, hands: original)
        case .connect:
            if journal.restoreOriginal == true {
                settings = .lesson(score, from: journal.from, hands: original, inTime: journal.tempo != nil)
                settings.bars = journal.from...journal.last
                if let share = journal.tempo { settings.tempo = share }
            } else {
                settings = .lesson(score, from: 1, hands: original)
            }
        case .finish:
            title = "A complete take"
            cue = "Play it again for pleasure, or choose another piece in the Songbook."
            return
        }
        title = next.title
        cue = next.message
        actionTitle = settings.inTime ? "Play with count-in" : "Start practice"
    }
}

extension PiecePlan {
    /// A focused exercise may end before the end of its section.
    var previewBars: ClosedRange<Int> {
        if settings.returnBars != nil { return settings.bars }
        return start...min(settings.bars.upperBound, max(start, phrase.bars.upperBound))
    }
}
