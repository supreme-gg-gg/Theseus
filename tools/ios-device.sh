#!/bin/bash
# Build the iPhone app, install it on an iPhone connected by cable and open it, without Xcode's window.
# It installs over the app already there: chats and the API key stay.
#
#   tools/ios-device.sh            build, install, open
#   tools/ios-device.sh --check    build and find the iPhone, but install nothing
#
# A free Apple account's signing lasts 7 days, so this gets a new profile when the saved one has under 3 days left, and it
# checks the signature and the profile before installing (tools/ios-signing.py).
#
# DEVELOPMENT_TEAM=<id> picks the signing team (default: the one of this Mac's Apple Development certificate).
# IPHONE=<UDID> picks the phone when several are connected (xcrun devicectl list devices).
set -euo pipefail
cd "$(dirname "$0")/.."
DD=build/ios-device
BUNDLE=app.theseus.phone

TEAM=$(tools/ios-signing.py team ${DEVELOPMENT_TEAM:-})

JSON=$(mktemp); trap 'rm -f "$JSON"' EXIT
if [ -z "${IPHONE:-}" ]; then
  xcrun devicectl list devices --json-output "$JSON" >/dev/null
  IPHONE=$(python3 - "$JSON" <<'PY'
import json, sys
found = []
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    hw, c = d.get("hardwareProperties", {}), d.get("connectionProperties", {})
    if hw.get("deviceType") == "iPhone" and hw.get("reality") == "physical" and c.get("transportType") == "wired":
        found.append((hw["udid"], d.get("deviceProperties", {}).get("name", "iPhone")))
if len(found) > 1:
    print("Several iPhones are connected; pick one with IPHONE=<UDID>:", *[f"  {u}  {n}" for u, n in found], sep="\n", file=sys.stderr)
elif found:
    print(found[0][0])
PY
)
fi
[ -n "$IPHONE" ] || { echo "No single iPhone found on a cable. Plug it in, unlock it, tap Trust if asked, and run this again."; exit 2; }

echo "Building for the iPhone (team $TEAM)…"
APP="$DD/Build/Products/Debug-iphoneos/Theseus.app"
build() {
  # Start from no app: when only the profile has changed, Xcode copies it in without signing the app again.
  rm -rf "$APP"
  xcodebuild -project iOS/Theseus.xcodeproj -scheme Theseus -destination 'generic/platform=iOS' -derivedDataPath "$DD" \
    DEVELOPMENT_TEAM="$TEAM" $(tools/build-label.sh xcode) build -quiet "$@"
}
FAILED="The build failed. If the errors above are about signing or your account: Xcode > Settings > Accounts, sign in again, then rerun."
# Signing needs the Apple account only when the saved profile is missing, has expired or is about to.
RENEWING=$(tools/ios-signing.py set-aside "$TEAM" "$BUNDLE")
if [ -n "$RENEWING" ]; then
  echo "$RENEWING"
  if ! build -allowProvisioningUpdates; then
    tools/ios-signing.py restore || { echo "$FAILED"; exit 1; }
    echo "Couldn't get a new profile, so this build uses the old one, which hasn't expired yet."
    build || { echo "$FAILED"; exit 1; }
  fi
elif ! build; then
  echo "Trying again with your Apple account, in case the signing needs renewing…"
  build -allowProvisioningUpdates || { echo "$FAILED"; exit 1; }
fi
UNTIL=$(tools/ios-signing.py check "$APP" "$TEAM" "$BUNDLE" "$IPHONE")
VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP/Info.plist") ($(plutil -extract CFBundleVersion raw "$APP/Info.plist"))"
[ "${1:-}" = "--check" ] && { echo "Ready: Theseus $VERSION in $APP, opens until $UNTIL. Nothing was installed."; exit 0; }

xcrun devicectl device install app --device "$IPHONE" "$APP"
echo "Installed Theseus $VERSION. It opens until $UNTIL. Run this again before then; your chats stay."
xcrun devicectl device process launch --device "$IPHONE" "$BUNDLE" \
  || echo "Installed, but it couldn't be opened: unlock the phone, or trust your Apple ID under Settings > General > VPN & Device Management."
