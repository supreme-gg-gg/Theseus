#!/bin/bash
# Build the iPhone app, install it on an iPhone connected by cable and open it, without Xcode's window.
# It installs over the app already there: chats and the API key stay.
#
#   tools/ios-device.sh            build, install, open
#   tools/ios-device.sh --check    build and find the iPhone, but install nothing
#
# DEVELOPMENT_TEAM=<id> picks the signing team (default: the one of this Mac's Apple Development certificate).
# IPHONE=<UDID> picks the phone when several are connected (xcrun devicectl list devices).
set -euo pipefail
cd "$(dirname "$0")/.."
DD=build/ios-device
BUNDLE=app.theseus.phone

TEAM="${DEVELOPMENT_TEAM:-}"
if [ -z "$TEAM" ]; then
  NAME=$(security find-identity -v -p codesigning | sed -nE 's/.*"(Apple Development: .*)"$/\1/p' | head -1)
  [ -n "$NAME" ] || { echo "No signing certificate: open iOS/Theseus.xcodeproj in Xcode once and pick your team under Signing & Capabilities."; exit 2; }
  TEAM=$(security find-certificate -c "$NAME" -p | openssl x509 -noout -subject -nameopt multiline | sed -nE 's/^ *organizationalUnitName *= *//p' | head -1)
fi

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

echo "Building for $IPHONE (team $TEAM)…"
build() {
  xcodebuild -project iOS/Theseus.xcodeproj -scheme Theseus -destination 'generic/platform=iOS' -derivedDataPath "$DD" \
    DEVELOPMENT_TEAM="$TEAM" build -quiet "$@"
}
# Signing needs the Apple account only when the saved profile is missing or has expired.
if ! build; then
  echo "Trying again with your Apple account, in case the signing needs renewing…"
  build -allowProvisioningUpdates || { echo "The build failed. If the errors above are about signing or your account: Xcode > Settings > Accounts, sign in again, then rerun."; exit 1; }
fi
APP="$DD/Build/Products/Debug-iphoneos/Theseus.app"
UNTIL=$(security cms -D -i "$APP/embedded.mobileprovision" 2>/dev/null | plutil -extract ExpirationDate raw - || true)
[ "${1:-}" = "--check" ] && { echo "Ready: $APP (opens until $UNTIL). Nothing was installed."; exit 0; }

xcrun devicectl device install app --device "$IPHONE" "$APP"
echo "Installed. This build opens until $UNTIL; after that, run this again."
xcrun devicectl device process launch --device "$IPHONE" "$BUNDLE" \
  || echo "Installed, but it couldn't be opened: unlock the phone, or trust your Apple ID under Settings > General > VPN & Device Management."
