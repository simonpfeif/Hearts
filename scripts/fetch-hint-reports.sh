#!/bin/bash
# TESTING ONLY: remove before the App Store release.
# Saves open "Hint report:" GitHub issues into the engine tests' HintReports folder as issue-N.md.
set -euo pipefail
command -v gh >/dev/null || { echo "Needs the GitHub CLI: brew install gh, then gh auth login"; exit 1; }
repo="simonpfeif/Hearts"
dir="$(cd "$(dirname "$0")/.." && pwd)/Packages/HeartsEngine/Tests/HeartsEngineTests/HintReports"
gh issue list --repo "$repo" --state open --search "in:title \"Hint report\"" --limit 200 --json number --jq '.[].number' |
while read -r n; do
  gh issue view "$n" --repo "$repo" --json body --jq .body > "$dir/issue-$n.md"
  echo "saved issue $n"
done
