# MeasureUp

An iOS and iPadOS piano practice app in SwiftUI (iOS 18+). See README.md for
what it does, how to build it and where things live.

## Checks

Run these before you open a pull request. All must pass.

- Content: `python3 -I tools/check-content.py MeasureUp/Resources/Content`
- Unit tests: `xcodebuild test -project MeasureUp.xcodeproj -scheme MeasureUp -destination "platform=iOS Simulator,name=<simulator>" -only-testing:MeasureUpTests`
- UI tests: the same with `-only-testing:MeasureUpUITests`

When several test runs can happen at once (for example in separate
worktrees), give each its own simulator, because they all install the same
app.

If a test fails and the fix is not obvious, stop and report it. Never skip,
weaken or delete a test to make it pass.

## Changes

- Every change goes to `main` through a pull request, merged with squash.
  Never push to `main`.
- Commits are small and tell the story, in simple English.
- Ask the maintainer before a bigger refactoring, a visible UI change, a
  SwiftData model change (or anything that could lose the learner's
  progress), or a new dependency, build setting or project setting.
- Signing settings belong in `Config/Local.xcconfig` (ignored by git), never in
  the project file.
- Read docs/CONTENT.md before you add or change a song.
