import Foundation

/// The lessons of chapter 2, "Reading in one position": the staff as a map, steps and skips, five notes in each hand, and
/// the length of a note from its shape. Both hands stay on the five keys of chapter 1.
extension Lesson {
    static let readingNotes: [Lesson] = [landmarks, stepsAndSkips, trebleFive, bassFive, longAndShort, countingInThree, hearASkip, bothRead]

    private static let landmarks = Lesson(
        id: "landmarks", title: "Three notes to hold on to", goal: "Find middle C, G and F on the staff at once", strand: .reading,
        steps: [
            LessonStep(title: "The staff is a map", text: "Notes that sit high sound high, notes that sit low sound low. The upper five lines are for the right hand, the lower five for the left.",
                       task: .read(staff: both("landmarks-map", [(.right, [(60, 2), (67, 2)]), (.left, [(53, 4)])]))),
            LessonStep(title: "Middle C", text: "Middle C has a short line of its own, just under the upper staff. Your right thumb plays it.",
                       task: .play(right("landmarks-1", [(60, 2), (60, 2)]), show: .staffAndKeys, pace: .waits), playsFirst: true),
            LessonStep(title: "G, where the clef curls", text: "The sign at the start of the upper staff curls around the second line from the bottom. That line is G. Your right little finger plays it.",
                       task: .play(right("landmarks-2", [(67, 2), (67, 2)]), show: .staffAndKeys, pace: .waits), playsFirst: true),
            LessonStep(title: "F, between the dots", text: "The sign of the lower staff has two dots. The line between them is F. Finger 2 of your left hand plays it, below middle C.",
                       task: .play(left("landmarks-3", [(53, 2), (53, 2)]), show: .staffAndKeys, pace: .waits), playsFirst: true),
            LessonStep(title: "Now only from the staff", text: "Middle C or G? The keys do not light up any more.",
                       task: .play(right("landmarks-4", [(60, 1), (67, 1), (67, 1), (60, 1)]), show: .staff, pace: .waits)),
            LessonStep(title: "All three", text: "Look which staff the note is on, then which line.",
                       task: .play(both("landmarks-5", [(.right, [(67, 2), (60, 2)]), (.left, [(53, 4)]), (.right, [(60, 2), (67, 2)])]), show: .staff, pace: .waits)),
        ],
        proof: [
            LessonStep(title: "Three notes to hold on to", text: "Play what you see: middle C and G with the right hand, F with the left.",
                       task: .play(both("landmarks-proof", [(.right, [(67, 2), (67, 2)]), (.left, [(53, 4)]), (.right, [(60, 2), (67, 2)])]), show: .staff, pace: .waits)),
        ],
        knownFrom: ["treble", "bass"])

    private static let stepsAndSkips = Lesson(
        id: "steps-skips", title: "Steps and skips", goal: "Read how far the next note is, without naming it", strand: .reading,
        steps: [
            LessonStep(title: "From a line to a space", text: "When a note moves from a line to the space next to it, the next finger plays the next key. That is a step.",
                       task: .read(staff: right("steps-map", [(60, 1), (62, 1), (64, 1), (65, 1)]))),
            LessonStep(title: "Steps", text: "Up in steps, then one step back. Each note is one finger further.",
                       task: .play(right("steps-1", [(60, 1), (62, 1), (64, 1), (62, 1)]), show: .staffAndKeys, pace: .waits), playsFirst: true),
            LessonStep(title: "Skips", text: "From a line to the next line is a skip: one key and one finger stay out.",
                       task: .play(right("steps-2", [(60, 1), (64, 1), (67, 2)]), show: .staffAndKeys, pace: .waits), playsFirst: true),
            LessonStep(title: "Stay, step or skip?", text: "Start with your thumb on middle C. Then only look how far each note moves.",
                       task: .play(right("steps-3", [(60, 1), (60, 1), (62, 1), (64, 1), (67, 1), (64, 1), (60, 2)]), show: .staff, pace: .waits)),
        ],
        proof: [
            LessonStep(title: "Stay, step or skip?", text: "Right thumb on middle C. It starts on E, with finger 3.",
                       task: .play(right("steps-proof", [(64, 1), (65, 1), (67, 1), (64, 1), (60, 1), (62, 1), (60, 2)]), show: .staff, pace: .waits)),
        ],
        knownFrom: ["treble"])

    private static let trebleFive = Lesson(
        id: "treble-five", title: "The right hand reads", goal: "Read five notes of the upper staff and play them in time", strand: .reading,
        steps: [
            LessonStep(title: "Five notes, five fingers", text: "Middle C has its own short line, D hangs under the staff, E sits on the lowest line, F in the first space and G on the second line.",
                       task: .read(lit: [60: 1, 62: 2, 64: 3, 65: 4, 67: 5], staff: right("treble-map", [(60, 1), (62, 1), (64, 1), (65, 1), (67, 4)]))),
            LessonStep(title: "Up the five notes", text: "Look at the staff while you play, not at your hand.",
                       task: .play(right("treble-1", [(60, 1), (62, 1), (64, 1), (65, 1), (67, 4)]), show: .staffAndKeys, pace: .waits), playsFirst: true),
            LessonStep(title: "Not in order", text: "Use what you know: does the next note step or skip?",
                       task: .play(right("treble-2", [(64, 1), (62, 1), (65, 1), (64, 1), (67, 2), (60, 2)]), show: .staff, pace: .waits)),
            LessonStep(title: "Read ahead", text: "While one note sounds, your eyes are already on the next one.",
                       task: .play(right("treble-3", [(67, 1), (65, 1), (64, 1), (65, 1), (67, 1), (64, 1), (60, 2)]), show: .staff, pace: .waits)),
            LessonStep(title: "In time", text: "Four clicks, then play. If a note goes wrong, go on to the next one.",
                       task: .play(right("treble-4", [(60, 1), (64, 1), (62, 1), (65, 1), (64, 2), (60, 2)]), show: .staff, pace: .inTime(1))),
        ],
        proof: [
            LessonStep(title: "Read with the right hand", text: "Right thumb on middle C. Look at the notes first, then start. Four clicks come before you play.",
                       task: .play(right("treble-proof", [(65, 1), (64, 1), (67, 1), (65, 1), (62, 1), (64, 1), (60, 2)]), show: .staff, pace: .inTime(1))),
        ],
        knownFrom: ["treble"])

    private static let bassFive = Lesson(
        id: "bass-five", title: "The left hand reads", goal: "Read five notes of the lower staff and play them in time", strand: .reading,
        steps: [
            LessonStep(title: "The lower staff", text: "C sits in the second space, D on the middle line, E in the third space, F on the line between the dots and G in the top space.",
                       task: .read(lit: [48: 5, 50: 4, 52: 3, 53: 2, 55: 1], staff: left("bass-map", [(48, 1), (50, 1), (52, 1), (53, 1), (55, 4)]))),
            LessonStep(title: "Up the five notes", text: "Little finger on the C below middle C. Going up, your fingers count down: 5, 4, 3, 2, 1.",
                       task: .play(left("bass-1", [(48, 1), (50, 1), (52, 1), (53, 1), (55, 4)]), show: .staffAndKeys, pace: .waits), playsFirst: true),
            LessonStep(title: "Start from F", text: "You know F, the line between the dots. The other notes are steps away from it.",
                       task: .play(left("bass-2", [(53, 1), (52, 1), (53, 1), (55, 1), (53, 2), (50, 2)]), show: .staff, pace: .waits)),
            LessonStep(title: "Not in order", text: "Steps and skips look the same on both staves.",
                       task: .play(left("bass-3", [(48, 1), (52, 1), (55, 1), (52, 1), (50, 1), (53, 1), (48, 2)]), show: .staff, pace: .waits)),
            LessonStep(title: "In time", text: "Four clicks, then play. Keep your eyes one note ahead.",
                       task: .play(left("bass-4", [(55, 1), (53, 1), (52, 1), (50, 1), (52, 2), (48, 2)]), show: .staff, pace: .inTime(1))),
        ],
        proof: [
            LessonStep(title: "Read with the left hand", text: "Left little finger on the C below middle C. Look at the notes first, then start.",
                       task: .play(left("bass-proof", [(52, 1), (53, 1), (55, 1), (52, 1), (48, 1), (50, 1), (48, 2)]), show: .staff, pace: .inTime(1))),
        ],
        knownFrom: ["bass"])

    private static let longAndShort = Lesson(
        id: "long-short", title: "Long and short notes", goal: "Read one, two and four beats and hold them that long", strand: .rhythm,
        steps: [
            LessonStep(title: "The shape says how long", text: "A black note with a stem lasts one beat. A hollow note with a stem lasts two. A hollow note without a stem lasts four.",
                       task: .read(staff: right("long-map", [(60, 1), (60, 1), (60, 1), (60, 1), (60, 2), (60, 2), (60, 4)]))),
            LessonStep(title: "One and two", text: "Two short, one long. Keep the hollow note down until its second beat is over.",
                       task: .play(right("long-1", [(64, 1), (64, 1), (64, 2), (62, 1), (62, 1), (62, 2)]), show: .staffAndKeys, pace: .inTime(1)), playsFirst: true),
            LessonStep(title: "Four beats long", text: "Count \"one, two, three, four\" while the last note sounds.",
                       task: .play(right("long-2", [(60, 2), (62, 2), (64, 4)]), show: .staffAndKeys, pace: .inTime(1)), playsFirst: true),
            LessonStep(title: "All three", text: "Nobody plays it for you this time. The shapes tell you everything.",
                       task: .play(right("long-3", [(60, 1), (62, 1), (64, 2), (65, 1), (64, 1), (62, 2), (60, 4)]), show: .staff, pace: .inTime(1))),
        ],
        proof: [
            LessonStep(title: "Long and short", text: "Right thumb on middle C. Hold every note for its whole length.",
                       task: .play(right("long-proof", [(67, 2), (65, 1), (64, 1), (62, 2), (64, 2), (60, 4)]), show: .staff, pace: .inTime(1))),
        ],
        knownFrom: ["quarters"])

    private static let countingInThree = Lesson(
        id: "counting-three", title: "Counting in three", goal: "Play a small waltz in 3/4 time", strand: .rhythm,
        steps: [
            LessonStep(title: "Three beats in a bar", text: "The upper number at the start says how many beats a bar has. In 3/4 you count \"one, two, three\". A hollow note with a dot lasts all three.",
                       task: .read(staff: right("three-map", [(60, 3), (64, 1), (64, 1), (64, 1)], time: [3, 4]))),
            LessonStep(title: "Lean on the one", text: "Three clicks, then play. The first beat of each bar is a little stronger, as in a waltz.",
                       task: .play(right("three-1", [(60, 1), (64, 1), (64, 1), (62, 1), (65, 1), (65, 1)], time: [3, 4]), show: .staffAndKeys, pace: .inTime(1)), playsFirst: true),
            LessonStep(title: "A small waltz", text: "Long, short, long, short. The last note lasts the whole bar.",
                       task: .play(right("three-2", waltz, time: [3, 4]), show: .staffAndKeys, pace: .inTime(1)), playsFirst: true),
            LessonStep(title: "The waltz from the staff", text: "The same waltz, without lit keys.",
                       task: .play(right("three-3", waltz, time: [3, 4]), show: .staff, pace: .inTime(1))),
        ],
        proof: [
            LessonStep(title: "A waltz you have not seen", text: "Right thumb on middle C. Three clicks, then play.",
                       task: .play(right("three-proof", [(64, 1), (65, 1), (67, 1), (67, 2), (64, 1), (62, 1), (64, 1), (62, 1), (60, 3)], time: [3, 4]), show: .staff, pace: .inTime(1))),
        ],
        knownFrom: ["three-four"])

    private static let hearASkip = Lesson(
        id: "hear-skip", title: "Hear a step or a skip", goal: "Play back a short tune of steps and skips", strand: .ear,
        steps: [
            LessonStep(title: "Hear the difference", text: "First a step, then a skip. The skip leaves a gap you can hear.",
                       task: .play(right("hear-1", [(60, 1), (62, 1), (60, 1), (64, 1)]), show: .staffAndKeys, pace: .waits), playsFirst: true),
            LessonStep(title: "Only your ear", text: "It starts on D, with finger 2. One step and one skip. Which comes first?",
                       task: .play(right("hear-2", [(62, 1), (64, 1), (67, 2)]), show: .nothing, pace: .waits), playsFirst: true),
            LessonStep(title: "Going down", text: "It starts on G, with your little finger.",
                       task: .play(right("hear-3", [(67, 1), (64, 1), (62, 1), (60, 1)]), show: .nothing, pace: .waits), playsFirst: true),
            LessonStep(title: "Five notes", text: "It starts on C. Sing it inside before you play it.",
                       task: .play(right("hear-4", [(60, 1), (62, 1), (64, 1), (62, 1), (60, 2)]), show: .nothing, pace: .waits), playsFirst: true),
        ],
        proof: [
            LessonStep(title: "Play it back", text: "It starts on E.",
                       task: .play(right("hear-proof-1", [(64, 1), (67, 1), (65, 2)]), show: .nothing, pace: .waits), playsFirst: true),
            LessonStep(title: "One more", text: "It starts on C.",
                       task: .play(right("hear-proof-2", [(60, 1), (64, 1), (65, 1), (64, 1)]), show: .nothing, pace: .waits), playsFirst: true),
        ],
        knownFrom: ["intervals"])

    private static let bothRead = Lesson(
        id: "both-read", title: "Both hands read", goal: "Read from both staves, one hand after the other", strand: .reading,
        steps: [
            LessonStep(title: "Two staves, two hands", text: "Right thumb on middle C, left little finger on the C below it. The staff a note is on tells you which hand plays.",
                       task: .read(lit: [48: 5, 50: 4, 52: 3, 53: 2, 55: 1, 60: 1, 62: 2, 64: 3, 65: 4, 67: 5],
                                   staff: both("both-map", [(.right, [(60, 1), (62, 1), (64, 2)]), (.left, [(48, 1), (50, 1), (52, 2)])]))),
            LessonStep(title: "Right, then left", text: "The left hand answers with the same tune, lower.",
                       task: .play(both("both-1", [(.right, [(60, 1), (62, 1), (64, 2)]), (.left, [(48, 1), (50, 1), (52, 2)])]), show: .staffAndKeys, pace: .waits), playsFirst: true),
            LessonStep(title: "Question and answer", text: "Keep both hands on their keys, also the one that waits.",
                       task: .play(conversation, show: .staff, pace: .waits)),
            LessonStep(title: "In time", text: "The same again with the click. Look at the next staff before the hand has to play.",
                       task: .play(conversation, show: .staff, pace: .inTime(1))),
        ],
        proof: [
            LessonStep(title: "Both hands, one after the other", text: "Both hands on their five keys. Four clicks, then play.",
                       task: .play(both("both-proof", [(.right, [(64, 1), (67, 1), (65, 2)]), (.left, [(52, 1), (50, 1), (48, 2)]),
                                                       (.right, [(62, 1), (64, 1), (60, 2)]), (.left, [(55, 2), (48, 2)])]), show: .staff, pace: .inTime(1))),
        ],
        knownFrom: ["both-clefs"])

    // MARK: Phrases

    private static let waltz: Phrase = [(67, 2), (65, 1), (64, 2), (62, 1), (60, 1), (62, 1), (64, 1), (60, 3)]

    private static let conversation = both("both-2", [(.right, [(67, 1), (65, 1), (64, 2)]), (.left, [(55, 1), (53, 1), (52, 2)]),
                                                      (.right, [(64, 1), (62, 1), (60, 2)]), (.left, [(48, 4)])])
}
