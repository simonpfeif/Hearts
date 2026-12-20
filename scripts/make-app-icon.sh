#!/bin/bash
# Regenerates the app icon PNGs (light, dark, tinted) into the asset catalog.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=HeartsApp/Assets.xcassets/AppIcon.appiconset
BIN=$(mktemp -d)/make-app-icon
swiftc -O scripts/make-app-icon.swift -o "$BIN"
for v in light dark tinted; do "$BIN" fan "$v" "$OUT/AppIcon-$v.png"; done
