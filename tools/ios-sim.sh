#!/bin/bash
# Run the iPhone app in the iOS Simulator, optionally replaying a transcript through the live screen,
# and save screenshots. The Simulator has no on-device speech recognition, so live listening needs a real
# iPhone; everything after transcription (map, cards, recap, library) can be checked here.
#
#   tools/ios-sim.sh                         build, install, launch Home, screenshot
#   tools/ios-sim.sh <transcript.txt> [out] [speed=2]
#                                            replay it, screenshot every 6 s, end the chat, then
#                                            screenshot the recap and the Map, Cards and Transcript tabs
#
# The API key comes from .env and is passed to the app's environment for this launch only (never saved).
# IOS_ARGS adds launch arguments, e.g. a session language: IOS_ARGS="-sessionLanguage zh-Hans".
set -euo pipefail
cd "$(dirname "$0")/.."
DEVICE="${IOS_DEVICE:-iPhone 18 Pro}"
DD=build/ios-dd
OUT="${2:-runs/ios-$(date +%Y%m%d-%H%M)}"
SPEED="${3:-2}"
BUNDLE=app.theseus.phone

xcodebuild -project iOS/Theseus.xcodeproj -scheme Theseus -destination "platform=iOS Simulator,name=$DEVICE" \
  -derivedDataPath "$DD" $(tools/build-label.sh xcode) build -quiet
APP="$DD/Build/Products/Debug-iphonesimulator/Theseus.app"
UDID=$(xcrun simctl list devices available | grep -F "$DEVICE (" | head -1 | grep -oE '[0-9A-F-]{36}')
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
xcrun simctl install "$UDID" "$APP"
xcrun simctl privacy "$UDID" grant microphone "$BUNDLE"
mkdir -p "$OUT"
shot() { xcrun simctl io "$UDID" screenshot "$OUT/$1.png" >/dev/null 2>&1; }

if [ $# -eq 0 ]; then
  xcrun simctl launch "$UDID" "$BUNDLE" >/dev/null; sleep 3; shot home
  echo "Screenshot: $OUT/home.png"; exit 0
fi

DATA=$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)
mkdir -p "$DATA/Documents/test"
cp "$1" "$DATA/Documents/test/replay.txt"
rm -f "$DATA/Documents/test/ended"
KEY=$(grep -E '^(export )?ANTHROPIC_API_KEY=' .env 2>/dev/null | head -1 | sed -E 's/^(export )?ANTHROPIC_API_KEY=//; s/^"//; s/"$//' || true)
[ -n "$KEY" ] || { echo "No ANTHROPIC_API_KEY in .env"; exit 2; }
SIMCTL_CHILD_ANTHROPIC_API_KEY="$KEY" xcrun simctl launch "$UDID" "$BUNDLE" \
  -replay "$DATA/Documents/test/replay.txt" -replaySpeed "$SPEED" -endAfterReplay ${IOS_ARGS:-} >/dev/null
unset KEY
SESSIONS="$DATA/Documents/Theseus Sessions"
n=0
# Screenshot every 6 s until the chat has ended (the app writes test/ended) or 40 minutes pass.
while [ $n -lt 400 ] && [ ! -f "$DATA/Documents/test/ended" ]; do
  sleep 6; n=$((n+1)); shot "$(printf 'live-%03d' $n)"
done
sleep 2; shot recap
for tab in recap map cards transcript; do
  xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$BUNDLE" -openLatest "$tab" ${IOS_ARGS:-} >/dev/null; sleep 3; shot "detail-$tab"
done
latest=$(ls -t "$SESSIONS" | head -1)
cp -R "$SESSIONS/$latest" "$OUT/session"
echo "Screenshots and the session folder: $OUT"
