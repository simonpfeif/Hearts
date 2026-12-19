# Hint reports (testing only: remove before the App Store release)

The flag on a coach hint (Xcode and TestFlight builds) opens a pre-filled GitHub issue titled
"Hint report: …" with the exact position in a `hint-report` block.

To pull open reports into this folder (needs the GitHub CLI: `brew install gh`, then `gh auth login`):

    scripts/fetch-hint-reports.sh

`HintReportTests` replays every report here (`issue-N.md` from GitHub, or `.json`) and prints what the
coach said then and says now, so each position can become a puzzle in `CoachPuzzleTests`.
