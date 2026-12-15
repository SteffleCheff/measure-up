# Contributing to MeasureUp

Thank you for helping. MeasureUp is a small project, so keep changes small and
easy to review.

## How a change gets in

1. Fork the repository, or make a branch if you have write access.
2. Make the change with commits that tell the story.
3. Run the checks from the README: the content check, the unit tests and the
   UI tests. They must all pass.
4. Open a pull request against `main`. Say what changed and why, and how you
   tested it. For a visible change, add a screenshot.
5. The same checks run on the pull request. A maintainer merges it with
   "Squash and merge" once they pass.

Nobody pushes to `main` directly.

## Talk first about bigger changes

Open an issue before you start on:

- a bigger refactoring, or a change across many files
- a visible UI change: a new screen, a new layout or a new look
- a change to the data model (SwiftData), or anything that could lose a
  learner's progress
- a new dependency, build setting or project setting

## Rules

- Never skip, weaken or delete a test to make it pass.
- Songs must be public domain, see [docs/CONTENT.md](docs/CONTENT.md).
- Write texts in the app in simple English with short sentences.
- Keep your signing settings in `Config/Local.xcconfig`, never in the project
  file.
- Questions are welcome in the issues.
