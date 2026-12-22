# MeasureUp

MeasureUp helps adults who learn the piano on their own. You practise real songs on sheet music, and short games train your ears, eyes and hands. You can connect a MIDI piano over Bluetooth. Without one, you play on the on-screen keys.

## How it works for the learner

- **Songs tab:** the songs that ship with the app, with the settings each one opens with. On iPad they are cards with a strip of their first bars. A song opens straight away, full screen, with the choices of its last practice, or the whole song with both hands at your own pace the first time. The practice settings open over it at any time, also during a pause and when you finish: which bars, which hands, the pace, the tempo and the view. Listen beside the bars plays them, so you hear that you picked the right place.
- **Song practice:** the sheet music with a cursor. At my pace the music waits for each note. In time the music keeps going at the tempo you pick, and each note is marked on time, early, late or missed.
- **Games tab:** six short games: chord sprint, chord families, ear training, note reading, progression player and rhythm tap.
- **Path:** a book of eight chapters. Each has short lessons and ends with a piece. The lessons of the first two chapters, from finding the keys to reading with both hands, let the learner hear and see something, try it in small steps, and practise the one spot that went wrong. A right step moves on by itself, and a lesson with a step left out stays open. Another day the learner shows it again without help. The later lessons explain something and check it with a game, an exercise or a song. "I already play" finds the lesson to start with, and the first launch asks "Have you played before?" for the same reason.
- **How lessons are checked:** 49 tests in six strands (technique, reading, rhythm, chords and harmony, ear, and expression) stand behind the lessons. The app marks one as learned by itself when the learner passes it, also in normal practice, and asks to show it again after a few weeks. Nothing is locked. The pass rules and the song difficulty are tuned in `Core/Path/PathTuning.swift`.

## The look

MeasureUp uses ivory, ebony and brass colours, with serif titles. It follows the light or dark setting of the device.

## Build and run

You need a Mac with Xcode 26 or later. The app runs on iOS 18 or later, on iPhone and iPad.

1. Clone the repository and open `MeasureUp.xcodeproj`. The scheme is `MeasureUp`.
2. To run it in the simulator, pick an iPhone or iPad simulator and press Run. No setup is needed.
3. To run it on your own iPhone or iPad, set up signing once:

   ```sh
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```

   In `Config/Local.xcconfig`, set `DEVELOPMENT_TEAM` to your Apple team id and `MEASUREUP_BUNDLE_ID` to a bundle id of your own, like `com.yourname.measureup`. A free Apple account works, but apps signed with it stop opening after 7 days; build again to renew. Git ignores this file, so your settings stay on your Mac.

## Test

Content check (seconds):

```sh
python3 -I tools/check-content.py MeasureUp/Resources/Content
python3 -I tools/test-check-content.py  # tests the check itself
```

Unit tests (about 2 minutes) and UI tests (about 5 minutes) run on any iPhone simulator, for example:

```sh
xcodebuild test -project MeasureUp.xcodeproj -scheme MeasureUp \
  -destination "platform=iOS Simulator,name=iPhone 17 Pro" \
  -only-testing:MeasureUpTests
```

Use `-only-testing:MeasureUpUITests` for the UI tests. If you run several test runs at once, give each its own simulator (`xcrun simctl create`), because they install the same app.

GitHub runs the same checks, see [.github/workflows/checks.yml](.github/workflows/checks.yml).

The app icon and how to render it again are in `docs/app-icon/`.

## Where things live

- `MeasureUp/App`: app start, services, the Songs, Games and Path tabs.
- `MeasureUp/Core/Lessons`: the lessons, the session that runs one, and the coach that finds the spot to practise.
- `MeasureUp/Core/Path`: the skills, their pass rules, the technique exercises and the tuning table.
- `MeasureUp/Core/MIDI`: note input from MIDI and the on-screen keys.
- `MeasureUp/Core/Score`: sheet music model, song library, layout, notation, playback and following.
- `MeasureUp/Core/Progress`: best game scores and the days the learner practised (SwiftData).
- `MeasureUp/Features`: the Songs and the Games (Practice) screens.
- `MeasureUp/DesignSystem`: colours, fonts and shared views.
- `MeasureUp/Resources/Content`: the songs as JSON.
- `MeasureUpTests`, `MeasureUpUITests`: unit and UI tests.

## Content

The songs are JSON files. Read [docs/CONTENT.md](docs/CONTENT.md) before you add or change one.

## License

The code is under the [MIT License](LICENSE). Third-party parts keep their own licenses:

- `MeasureUp/Resources/BasicPitch`: the Basic Pitch model by Spotify, Apache License 2.0 (see the LICENSE and NOTICE files next to it).
- The bundled songs are public-domain music. Each song file names its source in `source` (often a [Mutopia Project](https://www.mutopiaproject.org) edition). The arrangements are part of this project.
