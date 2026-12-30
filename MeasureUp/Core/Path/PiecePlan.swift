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
    /// Set when `next` is an offered exercise, which Home only shows while the offer is still due.
    var offer: Place?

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
        offer = nil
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
    private let recorder: TakeRecorder
    private let revisit: Int?
    var phrase: PilotPhrase { piece.phrase(at: revisit.flatMap { settings.bars.contains($0) ? $0 : nil } ?? start) }
    var settings: PracticeSettings
    var title: String
    var cue: String
    var actionTitle: String
    /// Whether the last take is judged and an offer in the journal could be checked. The plan can still change before that.
    private(set) var isReady = true
    /// Set when this plan is the one visit on a later day after an exercise.
    private(set) var visit: Place?
    var start: Int { settings.bars.lowerBound }
    var hands: Hands { settings.hands }

    init(piece: PilotPiece, memory: PhraseMemory, selectedBar: Int? = nil,
         journal supplied: PieceJournal? = nil, recorder suppliedRecorder: TakeRecorder? = nil, now: Date = .now) {
        let score = piece.score
        let journal = supplied ?? PieceJournal.read(score.id)
        let bar = min(score.barCount, max(1, selectedBar ?? memory.start))
        let hand: Hands = piece.melodyFirst && !memory.melodyPlayed ? .right : .both
        let recorder = suppliedRecorder ?? TakeRecorder(score: score)
        // The bookmark does not point into bars declined today either.
        let declined = recorder.declinedBars(at: now)
        // A join into a bar practises the bar before it too.
        let bookmarked = memory.revisit.flatMap { PassageTeacher.isDeclined(max(1, $0 - 1)...$0, by: declined) ? nil : $0 }
        let line = piece.phrase(at: selectedBar ?? bookmarked ?? bar)
        self.piece = piece
        self.recorder = recorder
        revisit = selectedBar == nil && bookmarked.map({ $0 >= bar }) == true ? bookmarked : nil
        settings = .lesson(score, from: bar, hands: hand, inTime: false)
        title = line.title
        cue = line.cue
        actionTitle = bar == 1 ? "Play at my pace" : "Play from bar \(bar)"
        guard selectedBar == nil else { return }
        let returning = memory.lastVisit.map { !Calendar.current.isDate($0, inSameDayAs: now) } ?? false
        let fresh = (journal.savedAt ?? .distantPast) >= (memory.lastVisit ?? .distantPast)
        isReady = !recorder.isSaving && (journal.offer == nil || recorder.isJudged)
        // A later clean run, or deleting the recordings, withdraws an offer.
        let pending = fresh && journal.offer != nil && recorder.dueOffer(at: now) == journal.offer
        if !pending, let place = recorder.visit(at: now) {
            let bar = place.visitBar(in: score)
            let line = piece.phrase(at: bar)
            visit = place
            settings = .lesson(score, from: bar, hands: .both)
            title = line.title
            cue = line.cue
            actionTitle = bar == 1 ? "Play at my pace" : "Continue from bar \(bar)"
            return
        }
        if let revisit = bookmarked {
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
        guard fresh, journal.offer == nil || pending, let next = journal.next, journal.from >= 1, journal.last <= score.barCount,
              journal.from <= journal.last else { return }
        let original = Hands(rawValue: journal.hands ?? "") ?? hand
        switch next.action {
        case .focus(let bars, let pulse):
            guard bars.lowerBound >= 1, bars.upperBound <= score.barCount,
                  !PassageTeacher.isDeclined(bars, by: declined) else { return }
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
        // For an offer the button already says which bars, so the heading keeps the name of the phrase.
        title = journal.offer.map { piece.phrase(at: $0.bar).title } ?? next.title
        cue = next.message
        actionTitle = settings.inTime ? "Play with count-in" : "Start practice"
    }

    /// Practice started from this plan, so a visit on a later day is used up.
    func useVisit() {
        if let visit { recorder.returned(visit) }
    }
}

extension PiecePlan {
    /// A focused exercise may end before the end of its section.
    var previewBars: ClosedRange<Int> {
        if settings.returnBars != nil { return settings.bars }
        return start...min(settings.bars.upperBound, max(start, phrase.bars.upperBound))
    }
}
