# MeasureUp

An iOS and iPadOS piano practice app in SwiftUI (iOS 18+). See README.md for
what it does, how to build it and where things live.

## Checks

Run these before you open a pull request. All must pass.

- Content: `python3 -I tools/check-content.py MeasureUp/Resources/Content`
- Tests of the content check: `python3 -I tools/test-check-content.py`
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
- Pull request titles and descriptions follow Conventional Commits
  (https://www.conventionalcommits.org). The title is
  `<type>(<optional scope>): <summary>`: type is one of feat, fix, docs,
  style, refactor, perf, test, build, ci, chore or revert; the summary starts
  lowercase, has no period at the end and stays under about 72 characters.
  Add `!` after the type or scope for a breaking change. The squash commit on
  `main` takes the title and the description, so `main` follows the same rule.
- The description is a short paragraph on what changed and why, then a blank
  line and a bullet list of the changes. Footers go at the end, one per line:
  `BREAKING CHANGE: ...`, `Refs: #12`.
- Commits are small and tell the story, in simple English.
- Name a branch after what it does, so a person understands it:
  `<type>/<short-description>` with the same types as the titles, in
  lowercase words joined by hyphens, like `fix/song-tempo-after-pause` or
  `docs/readme-signing`.
- Ask the maintainer before a bigger refactoring, a visible UI change, a
  SwiftData model change (or anything that could lose the learner's
  progress), or a new dependency, build setting or project setting.
- Signing settings belong in `Config/Local.xcconfig` (ignored by git), never in
  the project file.
- Read docs/CONTENT.md before you add or change a song.
