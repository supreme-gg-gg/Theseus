#!/bin/bash
# Build Theseus.app for release and pack it into a DMG in dist/. Used by .github/workflows/release.yml and `make dmg`.
#
#   tools/package-mac.sh 0.6.0            version shown in About and Finder
#
# Signing depends on what is set:
#   SIGN_IDENTITY="Developer ID Application: Name (TEAMID)"   sign with the hardened runtime (needed to notarize)
#   (unset)                                                    ad-hoc signature: opens after "Open Anyway" in System Settings
# Notarizing needs SIGN_IDENTITY and an App Store Connect API key:
#   NOTARY_KEY_PATH=/path/AuthKey_XXXX.p8  NOTARY_KEY_ID=XXXX  NOTARY_ISSUER=<issuer uuid>
# BUILD_NUMBER sets CFBundleVersion (default: the number of commits).
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?Usage: tools/package-mac.sh <version, e.g. 0.6.0>}"
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
APP=build/release/Theseus.app
DIST=dist
DMG="$DIST/Theseus-$VERSION-mac.dmg"

echo "==> Building Theseus $VERSION ($BUILD_NUMBER), Apple silicon"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/Theseus"

rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$DIST"
cp "$BIN" "$APP/Contents/MacOS/Theseus"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Same layout as `make app`. FluidAudio's resource bundles (text-to-speech) aren't used by Theseus, so they stay out.
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP/Contents/Info.plist"
tools/build-label.sh stamp "$APP/Contents/Info.plist" --release

if [ -n "${SIGN_IDENTITY:-}" ]; then
  echo "==> Signing with $SIGN_IDENTITY (hardened runtime)"
  codesign --force --timestamp --options runtime --entitlements Resources/Theseus.entitlements \
    --sign "$SIGN_IDENTITY" "$APP"
else
  echo "==> No SIGN_IDENTITY: ad-hoc signature (not notarized)"
  codesign --force --sign - "$APP"
fi
codesign --verify --strict --verbose=2 "$APP"

echo "==> Making $DMG"
STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "Theseus $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
if [ -n "${SIGN_IDENTITY:-}" ]; then codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"; fi

if [ -n "${SIGN_IDENTITY:-}" ] && [ -n "${NOTARY_KEY_PATH:-}" ]; then
  echo "==> Notarizing (usually a few minutes)"
  xcrun notarytool submit "$DMG" --key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" \
    --wait --timeout 30m
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
fi

(cd "$DIST" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
echo "Built $DMG"
