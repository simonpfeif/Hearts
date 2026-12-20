#!/bin/bash
# Runs every test with code coverage, then prints a coverage summary:
#   engine tests (swift test) alongside the app unit + journey UI tests (xcodebuild).
# Usage: scripts/test.sh [unit|ui|all]   (default: all). SKIP_ENGINE=1 skips the engine tests (CI runs them on Linux).
# UI journeys run in parallel on copies of the simulator (UI_WORKERS, default 3; 1 runs them one at a time).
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

# Engine tests don't need the simulator: run them in the background while the app tests run.
ENGINE_PID=""
ENGINE_LOG=.build/engine-tests.log
mkdir -p .build
if [ "$WHAT" != "ui" ] && [ -z "${SKIP_ENGINE:-}" ]; then
  echo "== Engine tests (in the background, log: $ENGINE_LOG) =="
  # Optimized build: the coach tests run thousands of searches, ~10x faster than a debug build.
  (cd Packages/HeartsEngine && swift test -c release -Xswiftc -enable-testing) > "$ENGINE_LOG" 2>&1 &
  ENGINE_PID=$!
fi

ONLY=()
case "$WHAT" in
  unit) ONLY=(-only-testing:HeartsAppTests) ;;
  ui) ONLY=(-only-testing:HeartsAppUITests) ;;
esac
PARALLEL=()
if [ "$WHAT" != "unit" ] && [ "${UI_WORKERS:-3}" -gt 1 ]; then
  PARALLEL=(-parallel-testing-enabled YES -parallel-testing-worker-count "${UI_WORKERS:-3}")
fi

RESULT=.build/TestResults.xcresult
rm -rf "$RESULT"
APP_STATUS=0
xcodebuild test \
  -project Hearts.xcodeproj -scheme Hearts \
  -destination "platform=iOS Simulator,name=$DEVICE" \
  -derivedDataPath .build/DerivedData \
  -enableCodeCoverage YES -resultBundlePath "$RESULT" \
  ${PARALLEL[@]+"${PARALLEL[@]}"} \
  ${ONLY[@]+"${ONLY[@]}"} | (command -v xcbeautify >/dev/null && xcbeautify || cat) || APP_STATUS=$?

ENGINE_STATUS=0
if [ -n "$ENGINE_PID" ]; then
  wait "$ENGINE_PID" || ENGINE_STATUS=$?
  echo
  echo "== Engine tests =="
  grep -E "✘|Test run with|error:" "$ENGINE_LOG" || tail -20 "$ENGINE_LOG"
fi

echo
echo "Coverage:"
xcrun xccov view --report --only-targets "$RESULT" || true

# Parallel runs print results in a different format: always end with a plain summary.
echo
echo "== App tests =="
xcrun xcresulttool get test-results summary --path "$RESULT" > .build/app-summary.json 2>/dev/null || true
python3 - .build/app-summary.json <<'PY' || echo "(no result summary)"
import json, sys
d = json.load(open(sys.argv[1]))
print("%s: %s passed, %s failed of %s" % (d.get("result"), d.get("passedTests"), d.get("failedTests"), d.get("totalTestCount")))
for f in d.get("testFailures", []):
    print("  FAILED", f.get("testName"), "-", (f.get("failureText") or "")[:300])
PY

if [ "$APP_STATUS" -ne 0 ] || [ "$ENGINE_STATUS" -ne 0 ]; then
  echo "FAILED (app: $APP_STATUS, engine: $ENGINE_STATUS)"
  exit 1
fi
