import Foundation
import Observation

/// Runs a lesson, or its proof, step by step. The view feeds it every note and, in time, the clock.
/// After each phrase the coach either says it was right or names one spot and offers a drill of it.
@Observable
final class LessonSession: Identifiable {
    enum Phase: Equatable {
        case working
        /// The phrase was played, with something to fix.
        case advice(LessonCoach.Advice)
        case drilling
        case stepDone
        case finished
    }

    let lesson: Lesson
    /// The proof shows what stayed from a lesson: no lit keys, no drills between.
    private(set) var isProof: Bool
    private(set) var stepIndex = 0
    private(set) var phase = Phase.working
    /// The steps done right, or right enough. Going on past a mistake leaves a step out, so the end of the lesson can say so.
    private(set) var done: Set<Int> = []
    /// The learner goes back over the steps still open, and only those.
    private(set) var isClosingGaps = false
    /// The learner did the drill and plays the phrase again.
    private(set) var isAgain = false
    /// At the learner's pace.
    private(set) var follower: ScoreFollower?
    /// In time, while it runs and after it.
    private(set) var beat: BeatFollower?
    /// The click of the count-in heard last.
    private(set) var countIn: Int?
    /// In time: the moment to play now.
    private(set) var beatIndex: Int?
    /// The keys found so far in a step that asks to find keys.
    private(set) var found: Set<Int> = []
    /// The last wrong key, and a count that changes with every one, so the view can flash it.
    private(set) var wrongKey: Int?
    private(set) var wrongCount = 0
    /// Set when a proof is finished, with what to work on.
    private(set) var result: Double?
    private(set) var weakSpot: String?
    /// The proof was also a passed test of the skill it proves.
    private(set) var provesSkill = false

    @ObservationIgnored private var attempt = LessonCoach.Attempt(moments: [])
    @ObservationIgnored private var drill: (score: Score, pace: LessonStep.Pace)?
    /// The wrong keys since the last right one, at the learner's pace or while finding keys.
    private var wrongAtMoment = 0
    /// The share right of each finished step of a proof.
    @ObservationIgnored private var shares: [Double] = []

    init(lesson: Lesson, isProof: Bool = false) {
        self.lesson = lesson
        self.isProof = isProof
        prepare()
    }

    var steps: [LessonStep] { isProof ? lesson.proof : lesson.steps }
    var step: LessonStep { steps[stepIndex] }

    /// The steps of a lesson that still need work.
    var openSteps: [LessonStep] { isProof ? [] : steps.indices.filter { !done.contains($0) }.map { steps[$0] } }

    /// The share of the lesson's steps that are done, 1 for a lesson learned.
    var learnedShare: Double { Double(done.count) / Double(max(lesson.steps.count, 1)) }

    /// The phrase to play now: the drill's while drilling.
    var score: Score? { phase == .drilling ? drill?.score : step.score }

    var pace: LessonStep.Pace? {
        if phase == .drilling { return drill?.pace }
        if case .play(_, _, let pace) = step.task { return pace }
        return nil
    }

    /// A drill shows everything.
    var show: LessonStep.Show {
        guard case .play(_, let show, _) = step.task else { return .nothing }
        if phase == .drilling { return show.isStaff ? .staffAndKeys : .keys }
        return show
    }

    var moments: [ScoreMoment] { score.map { ScoreMoment.moments(in: $0, bars: 1...$0.barCount, hands: .both) } ?? [] }

    /// The moment to play now, nil before a run in time and after a phrase.
    var currentIndex: Int? {
        if let beat { return beat.isFinished ? nil : beatIndex }
        guard let follower, !follower.isFinished else { return nil }
        return follower.currentIndex
    }

    var isBeatRunning: Bool { beat.map { !$0.isFinished } ?? false }

    /// The keys to light. Without lit keys a note missed twice at the learner's pace (three times in a proof) lights up
    /// too, so nobody is stuck. It already counts as wrong by then.
    var targets: ScoreMoment? {
        guard let index = currentIndex, moments.indices.contains(index) else { return nil }
        if show.lightsKeys { return moments[index] }
        return pace == .waits && wrongAtMoment >= helpAfter ? moments[index] : nil
    }

    /// Finding keys: the learner is lost, so the view shows where they are.
    var showsWhere: Bool { wrongAtMoment >= helpAfter }

    private var helpAfter: Int { isProof ? 3 : 2 }

    // MARK: Notes

    func noteOn(_ note: Int, held: Set<Int> = [], at time: Date = .now) {
        guard phase == .working || phase == .drilling else { return }
        if case .find(let find) = step.task { return look(for: find, note) }
        if let beat {
            guard !beat.isFinished else { return }
            let before = beat.wrongNotesByMoment
            beat.noteOn(note, at: time)
            guard beat.lastWrongNote == note, let index = beat.wrongNotesByMoment.indices.first(where: { beat.wrongNotesByMoment[$0] > before[$0] }) else { return }
            wrong(note, at: index)
        } else if pace == .waits, let follower, !follower.isFinished {
            let index = follower.currentIndex
            follower.noteOn(note, held: held, at: time)
            if follower.currentIndex > index {
                attempt.times.append(time)
                wrongAtMoment = 0
                if follower.isFinished { finishPhrase() }
            } else if follower.lastWrongNote == note {
                wrongAtMoment += 1
                wrong(note, at: index)
            }
        }
    }

    /// Long notes must be held in a lesson about rhythm; the others teach one thing at a time. Leave out a source that cannot tell when a key is let go, like the microphone.
    func noteOff(_ note: Int, at time: Date) {
        guard lesson.strand == .rhythm, let beat, !beat.isFinished else { return }
        let before = beat.marks
        beat.noteOff(note, at: time)
        // A mark a release turned to missed: the key came in time, but did not stay down.
        attempt.letGo.formUnion(before.indices.filter { before[$0] != beat.marks[$0] })
    }

    private func wrong(_ note: Int, at index: Int) {
        if attempt.wrongKeys[index] == nil { attempt.wrongKeys[index] = note }
        flash(note)
    }

    private func flash(_ note: Int) {
        wrongKey = note
        wrongCount += 1
    }

    private func look(for find: LessonStep.Find, _ note: Int) {
        guard find.accepts(note) else {
            wrongAtMoment += 1
            return flash(note)
        }
        guard found.insert(note).inserted else { return }
        if wrongAtMoment > 0 { attempt.wrongKeys[found.count - 1] = note }
        wrongAtMoment = 0
        guard found.count == find.count else { return }
        shares.append(1 - Double(attempt.wrongKeys.count) / Double(find.count))
        if isProof { next() } else { phase = .stepDone }
    }

    // MARK: In time

    /// Starts the count-in now and returns the run, so the view can play its clicks.
    @discardableResult
    func startBeat(at time: Date = .now) -> BeatFollower? {
        guard let score, case .inTime(let share) = pace else { return nil }
        attempt = LessonCoach.Attempt(moments: moments)
        let beat = BeatFollower(moments: moments, tempo: score.tempoMap(share: share),
                                barLengths: (1...score.barCount).map(score.beatsPerBar(ofBar:)), firstBeat: 0)
        beat.start(at: time)
        self.beat = beat
        beatIndex = nil
        countIn = nil
        return beat
    }

    func stopBeat() {
        beat = nil
        beatIndex = nil
        countIn = nil
    }

    /// Call it many times a second while a run in time is on. Sets only what changed, because every set redraws the view.
    func tick(at time: Date) {
        guard let beat, !beat.isFinished, let now = beat.beat(at: time) else { return }
        beat.update(at: time)
        if beat.isFinished { return finishPhrase() }
        let clicks = now < 0 ? beat.clicks.filter { $0.at <= time }.count : 0
        let count = clicks > 0 ? clicks : nil
        if count != countIn { countIn = count }
        // A little before its beat, so the finger can get there.
        let index = beat.moments.lastIndex { $0.start <= now + 0.3 } ?? 0
        if index != beatIndex { beatIndex = index }
    }

    // MARK: Steps

    private func finishPhrase() {
        attempt.marks = beat?.marks
        countIn = nil
        beatIndex = nil
        if phase == .drilling {
            drill = nil
            isAgain = true
            phase = .working
            return prepare()
        }
        let advice = LessonCoach.advice(for: attempt)
        if isProof {
            shares.append(attempt.share)
            if advice != .clean, weakSpot == nil { weakSpot = LessonCoach.text(for: advice, in: attempt.moments) }
            if let beat, let score, let exercise = lesson.proves, score.id == exercise.score.id, case .inTime(let share) = pace {
                provesSkill = PathProgress.runPasses(score, bars: 1...score.barCount, hands: .both, cleanBars: beat.cleanBars(in: score), tempo: share)
            }
            next()
        } else {
            phase = advice == .clean ? .stepDone : .advice(advice)
        }
    }

    /// What the coach says about the phrase just played.
    func text(for advice: LessonCoach.Advice) -> String { LessonCoach.text(for: advice, in: attempt.moments) }

    func startDrill() {
        guard case .advice(let advice) = phase, let score = step.score, let pace,
              let drill = LessonCoach.drill(for: advice, of: score, moments: attempt.moments, pace: pace) else { return }
        self.drill = drill
        phase = .drilling
        prepare()
    }

    /// The same phrase once more, from its start.
    func again() {
        guard phase != .finished else { return }
        drill = nil
        phase = .working
        prepare()
    }

    func next() {
        guard phase != .finished else { return }
        if isProof || isStepRight { done.insert(stepIndex) }
        guard let following = steps.indices.first(where: { $0 > stepIndex && !(isClosingGaps && done.contains($0)) }) else {
            if isProof { result = shares.reduce(0, +) / Double(max(shares.count, 1)) }
            phase = .finished
            return
        }
        stepIndex = following
        isAgain = false
        phase = .working
        prepare()
    }

    /// One slip in a long phrase is fine, as in a proof. Most of a short phrase wrong is not.
    private var isStepRight: Bool {
        switch phase {
        case .stepDone: true
        case .advice: attempt.share >= LessonProgress.passShare
        case .working: if case .read = step.task { true } else { false }
        case .drilling, .finished: false
        }
    }

    /// After the end of a lesson: once more through the steps still open.
    func startOpenSteps() {
        guard phase == .finished, !isProof, let first = steps.indices.first(where: { !done.contains($0) }) else { return }
        isClosingGaps = true
        stepIndex = first
        isAgain = false
        phase = .working
        prepare()
    }

    /// Goes to the proof right away, for a learner who knows this already, or after a proof that did not pass yet.
    func startProof() { start(isProof: true) }

    func startLesson() { start(isProof: false) }

    private func start(isProof: Bool) {
        self.isProof = isProof
        stepIndex = 0
        done = []
        isClosingGaps = false
        isAgain = false
        shares = []
        result = nil
        weakSpot = nil
        provesSkill = false
        drill = nil
        phase = .working
        prepare()
    }

    private func prepare() {
        stopBeat()
        found = []
        wrongAtMoment = 0
        attempt = LessonCoach.Attempt(moments: moments)
        follower = pace == .waits ? score.map { ScoreFollower(score: $0, bars: 1...$0.barCount, hands: .both) } : nil
    }
}
