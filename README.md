# MeasureUp

MeasureUp helps adults who learn the piano on their own. You practise real songs on sheet music, and short games train your ears, eyes and hands. You can connect a MIDI piano over Bluetooth. Without one, you play on the on-screen keys.

## How it works for the learner

- **Home** offers a first tune on three white keys. You can also go straight to Songbook. Only a piece you choose becomes your goal.
- **Songbook** lets you search, listen and choose **Learn this piece**. **Just play** leaves your goal alone. Star favourites to keep them near the top. The Games shelf offers short exercises. On the page of a song you imported, **Sections** lists the bars of each phrase to practise on their own, and **Edit phrase starts** lets you hear where the phrases begin and correct them.
- **Practice** starts at your saved phrase. **Play the whole piece** starts at bar one with both hands at your pace. When offered alongside Continue, this separate run keeps your place. Sheet music fits the bars to the available space. Use **Play on screen** for falling notes with piano keys. At your pace, the sheet rings each note you matched in green and shows every other key you played as a red cross.
- **Lessons** opens the learning path. **My progress** shows your practice history and lets you pick a phrase to revisit.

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
- `MeasureUp/Core/Path`: the skills, their pass rules, the technique exercises, the tuning table, and the recorded takes and passage rules of the teacher.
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
- The bundled songs are public-domain music. Each song file names its source in `source`, mostly an edition of the [Mutopia Project](https://www.mutopiaproject.org) that is free of rights (CC0). The songs in [SONG-LICENSES.md](MeasureUp/Resources/Content/SONG-LICENSES.md) keep the CC BY-SA 4.0 or CC BY 4.0 license of their edition.
