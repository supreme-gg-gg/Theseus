#!/bin/bash
# Builds build/Theseus.app. Needs Xcode or the Command Line Tools (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")"

CONFIG="${1:-release}"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Theseus"

APP="build/Theseus.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Theseus"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signature so macOS shows the microphone and speech-recognition prompts.
# macOS may ask again after each rebuild; that's expected for unsigned dev builds.
codesign --force --sign - "$APP" >/dev/null

echo "Built $APP  ->  open it with:  open $APP"
