#!/bin/bash
# Runs every test (engine via swift test, then app unit + journey UI tests via xcodebuild) with code coverage, then prints a coverage summary.
# Usage: scripts/test.sh [unit|ui|all]   (default: all). SKIP_ENGINE=1 skips the engine tests (CI runs them on Linux).
set -euo pipefail
cd "$(dirname "$0")/.."

WHAT="${1:-all}"
DEVICE="${TEST_DEVICE:-}"
if [ -z "$DEVICE" ]; then
  # Prefer an iPhone 17, otherwise the first available iPhone simulator.
  DEVICE=$(xcrun simctl list devices available | grep -oE 'iPhone 17 \(' | head -1 | sed 's/ ($//')
  [ -z "$DEVICE" ] && DEVICE=$(xcrun simctl list devices available | grep -oE 'iPhone [^(]+\(' | head -1 | sed 's/ ($//')
fi
echo "Testing on: $DEVICE"

if [ "$WHAT" != "ui" ] && [ -z "${SKIP_ENGINE:-}" ]; then
  echo "== Engine tests =="
  (cd Packages/HeartsEngine && swift test)
fi

ONLY=()
case "$WHAT" in
  unit) ONLY=(-only-testing:HeartsAppTests) ;;
  ui) ONLY=(-only-testing:HeartsAppUITests) ;;
esac

RESULT=.build/TestResults.xcresult
rm -rf "$RESULT"
xcodebuild test \
  -project Hearts.xcodeproj -scheme Hearts \
  -destination "platform=iOS Simulator,name=$DEVICE" \
  -derivedDataPath .build/DerivedData \
  -enableCodeCoverage YES -resultBundlePath "$RESULT" \
  ${ONLY[@]+"${ONLY[@]}"} | (command -v xcbeautify >/dev/null && xcbeautify || cat)

echo
echo "Coverage:"
xcrun xccov view --report --only-targets "$RESULT"
