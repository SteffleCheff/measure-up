import SwiftData
import SwiftUI

@main
struct MeasureUpApp: App {
    @State private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(environment.noteInput)
                .environment(environment.midi)
                .environment(environment.microphone)
                .environment(environment.sound)
                .environment(environment.progress)
                .environment(environment)
                .environment(\.library, environment.library)
                .modelContainer(environment.container)
                .task {
                    environment.midi.start()
                    if UserDefaults.standard.bool(forKey: MicrophoneListener.isWantedKey) { await environment.microphone.start() }
                }
        }
    }
}

/// Builds the shared services once. The launch argument `-uiTesting` starts with empty settings, an in-memory store,
/// no imported songs and no sound. Add `-withImportedSong` for one imported song, a copy of Ode to Joy
/// or of the song after `-importedCopyOf`, and
/// `-withHistory` for two earlier days of practice, and `-withPassedRound` for a round today that passed the treble clef.
/// `-withWideLeftHistory` has two broken tries at a wide left hand in Gymnopédie No. 1 yesterday.
/// `-withLearned` has learned stages 1 and 2 and seven things of stage 3. It skips the onboarding; `-withOnboarding` shows it.
@MainActor @Observable
final class AppEnvironment {
    static let isUITesting = CommandLine.arguments.contains("-uiTesting")
    /// With `-uiTesting`, the launch argument `-screen games|path|thing-<id>|song-setup|song-practice` opens that screen, for screenshots.
    /// The view that shows it sets it back to nil, so it opens only once.
    static var startScreen = isUITesting ? UserDefaults.standard.string(forKey: "screen") : nil
    /// With `-uiTesting`, `-learnsWhenBack <thing>` counts the thing as learned when the learner comes back to the songbook.
    static var learnsWhenBack = isUITesting ? UserDefaults.standard.string(forKey: "learnsWhenBack") : nil
    static let importedSongs = (isUITesting ? URL.temporaryDirectory : URL.applicationSupportDirectory).appending(path: "Imported Songs")

    private(set) var library = SongLibrary.loadBundled()
    let container: ModelContainer
    let noteInput = NoteInput()
    let sound = PianoSound(isEnabled: !isUITesting)
    let midi: MIDIManager
    let microphone: MicrophoneListener
    let progress: ProgressStore
    /// Whether to offer instrument setup at the first lesson or practice session: until it is finished once, and never for a learner who already practised.
    private(set) var showsOnboarding = false
    private static let onboardingDoneKey = "onboarding.done"

    init() {
        if Self.isUITesting { UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier!) }
        do {
            container = try ProgressSchema.makeContainer(inMemory: Self.isUITesting)
        } catch {
            fatalError("Could not open the progress store: \(error)")
        }
        midi = MIDIManager(input: noteInput)
        microphone = MicrophoneListener(input: noteInput, sound: sound)
        progress = ProgressStore(context: container.mainContext)
        noteInput.sound = sound
        if Self.isUITesting {
            try? FileManager.default.removeItem(at: Self.importedSongs)
            try? FileManager.default.removeItem(at: TakeRecorder.folder)
            try? FileManager.default.removeItem(at: TakeRecorder.folder.appendingPathExtension("memory.json"))
        }
        library.addImported(from: Self.importedSongs)
        // After the songs are loaded, because saving adds the song to the library.
        if Self.isUITesting, CommandLine.arguments.contains("-withImportedSong"),
           var song = library.songs.first(where: { $0.id == UserDefaults.standard.string(forKey: "importedCopyOf") ?? "ode-to-joy" }) {
            song.id = "imported-\(song.id)"
            song.composer = ""
            song.importedAt = .now
            try? saveImportedSong(song)
        }
        if Self.isUITesting, CommandLine.arguments.contains("-withWideLeftHistory"),
           let song = library.songs.first(where: { $0.id == "gymnopedie-1" }) {
            TeacherMemory.update(TakeRecorder(score: song).memoryFile) {
                let broken = [5, 22].map { Attempt(bar: $0, entry: .start, result: .broken, reason: .stopped, leftSlip: true) }
                $0.add(broken, at: .now.addingTimeInterval(-86_400), in: song, hands: .both)
            }
        }
        if Self.isUITesting, CommandLine.arguments.contains("-withHistory") {
            for (daysBack, item, result) in [(1, "game:noteReading:0", 0.92), (1, "song:au-clair-de-la-lune", 0.75), (3, "game:chordSprint:0", 0.6)] {
                progress.logPlay(item, result: result, at: .now.addingTimeInterval(-86_400 * Double(daysBack)))
            }
        }
        if Self.isUITesting, CommandLine.arguments.contains("-withPassedRound") {
            progress.logPlay("game:noteReading:0", result: 0.95)
            progress.recordSkillPasses(Skill.all.filter { $0.id == "treble" })
        }
        if Self.isUITesting, CommandLine.arguments.contains("-withLearned") {
            let map = LearningMap.bundled
            progress.recordLearned((map.things(inStage: 1) + map.things(inStage: 2) + map.things(inStage: 3).prefix(7)).map(\.id),
                                   at: .now.addingTimeInterval(-86_400 * 3))
        }
        showsOnboarding = Self.isUITesting ? CommandLine.arguments.contains("-withOnboarding")
            : !UserDefaults.standard.bool(forKey: Self.onboardingDoneKey) && !progress.hasPractised
        if Self.isUITesting, let goal = UserDefaults.standard.string(forKey: "withGoal") {
            UserDefaults.standard.set(goal, forKey: "practice.goal")
        }
        Theme.applyNavigationFonts()
    }

    func finishOnboarding() {
        UserDefaults.standard.set(true, forKey: Self.onboardingDoneKey)
        showsOnboarding = false
    }

    /// Reads the songs of a sheet music PDF as new songs. `saveImportedSong` keeps one.
    nonisolated static func readSongs(from pdf: URL) throws -> [Result<Score, SheetMusicPDF.UnreadSong>] {
        try SheetMusicPDF.songs(from: pdf, id: "imported-\(UUID().uuidString.lowercased())").map { song in
            song.map { score in
                var score = score
                score.importedAt = .now
                return score
            }
        }
    }

    /// Saves a new or changed imported song and shows it in the library.
    func saveImportedSong(_ score: Score) throws {
        try Self.write(score, to: Self.importedSongs)
        library.removeImported(score)
        library.addImported(score)
    }

    /// In one step, so an interrupted save leaves the old file whole.
    static func write(_ score: Score, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(score).write(to: folder.appending(path: "\(score.id).json"), options: .atomic)
    }

    func deleteImportedSong(_ score: Score) throws {
        try FileManager.default.removeItem(at: Self.importedSongs.appending(path: "\(score.id).json"))
        TakeRecorder(score: score).deleteAll()
        library.removeImported(score)
    }
}

extension EnvironmentValues {
    @Entry var library = SongLibrary()
}
