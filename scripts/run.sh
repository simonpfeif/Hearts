#!/bin/zsh
# Build Hearts and launch it in the iPhone Simulator.
# Usage: scripts/run.sh ["iPhone 18 Pro"]
set -euo pipefail
cd "$(dirname "$0")/.."
DEVICE="${1:-iPhone 18 Pro}"
DERIVED=.build/DerivedData
BUNDLE_ID=com.example.hearts

echo "▶ Building for $DEVICE…"
xcodebuild -project Hearts.xcodeproj -scheme Hearts -configuration Debug \
  -destination "platform=iOS Simulator,name=$DEVICE" -derivedDataPath "$DERIVED" \
  -quiet build

UDID=$(xcrun simctl list devices available | grep -F "$DEVICE (" | head -1 | grep -oE '[0-9A-F-]{36}')
xcrun simctl boot "$UDID" 2>/dev/null || true
open -a Simulator --args -CurrentDeviceUDID "$UDID" 2>/dev/null || echo "(No Simulator app found: the device runs in the background; view it from Xcode)"
xcrun simctl install "$UDID" "$DERIVED/Build/Products/Debug-iphonesimulator/Hearts.app"
xcrun simctl launch --terminate-running-process "$UDID" "$BUNDLE_ID" >/dev/null
echo "✔ Hearts is running on $DEVICE"
