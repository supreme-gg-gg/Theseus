#!/bin/bash
# Names a Mac build after the code it came from, so several copies of Theseus can be told apart.
#
#   tools/build-label.sh name                    Theseus on a clean main, else e.g. Theseus (review-edits)
#   tools/build-label.sh path                    build/<name>.app, where `make app` puts it
#   tools/build-label.sh stamp <Info.plist> [--release]
#                                                write the name, branch, commit, uncommitted-changes flag and build
#                                                date into the plist; --release keeps the plain name (package-mac.sh)
#   tools/build-label.sh xcode                   the same details as xcodebuild settings, for the iPhone app
#
# The bundle identifier never changes: sessions, settings, the saved key and the microphone permission go with it.
set -euo pipefail
cd "$(dirname "$0")/.."

# Only this folder's own repository counts, not one that a copied source tree happens to sit in.
BRANCH="" COMMIT="" CHANGED=false
if [ "$(git rev-parse --show-toplevel 2>/dev/null)" = "$(pwd -P)" ]; then
  COMMIT=$(git rev-parse --short=7 HEAD 2>/dev/null || true)
  BRANCH=$(git symbolic-ref --quiet --short HEAD || true)   # empty on a detached HEAD
  # What goes into the app. Notes and docs lying around don't make it a different build.
  INPUTS="Sources Resources Package.swift Package.resolved"
  [ "${1:-}" = xcode ] && INPUTS="Sources iOS"
  [ -z "$(git status --porcelain -- $INPUTS)" ] || CHANGED=true
fi

# A branch name as part of a file name: letters, digits, dot, dash and underscore, 32 characters at most.
# A shortened or emptied name ends in a checksum of the full one, so two long branches stay apart.
safe() {
  local s sum
  s=$(printf %s "$1" | LC_ALL=C tr -c 'A-Za-z0-9._-' '-' | LC_ALL=C tr -s '-' | sed -E 's/^[-.]+//; s/[-.]+$//')
  if [ -z "$s" ] || [ ${#s} -gt 32 ]; then
    sum=$(printf %s "$1" | shasum | cut -c1-4)
    s="${s:0:27}"; s="${s:-branch}-$sum"
  fi
  printf %s "$s"
}

if [ "$BRANCH" = main ] && [ $CHANGED = false ]; then NAME="Theseus"
elif [ -n "$BRANCH" ]; then NAME="Theseus ($(safe "$BRANCH"))"
elif [ -n "$COMMIT" ]; then NAME="Theseus ($COMMIT)"
else NAME="Theseus (no git)"; fi

case "${1:-}" in
  name) echo "$NAME" ;;
  path) echo "build/$NAME.app" ;;
  stamp)
    PLIST="${2:?Usage: tools/build-label.sh stamp <Info.plist> [--release]}"
    [ "${3:-}" = --release ] && NAME="Theseus"
    plutil -replace CFBundleName -string "$NAME" "$PLIST"
    plutil -replace CFBundleDisplayName -string "$NAME" "$PLIST"
    plutil -replace TheseusBranch -string "$BRANCH" "$PLIST"
    plutil -replace TheseusCommit -string "$COMMIT" "$PLIST"
    plutil -replace TheseusUncommittedChanges -bool $CHANGED "$PLIST"
    plutil -replace TheseusBuildDate -string "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$PLIST" ;;
  xcode)      # one setting per word: none can hold a space. iOS/Info.plist picks them up.
    echo "CURRENT_PROJECT_VERSION=$(git rev-list --count HEAD 2>/dev/null || echo 1)"
    echo "THESEUS_BRANCH=$BRANCH"
    echo "THESEUS_COMMIT=$COMMIT"
    echo "THESEUS_UNCOMMITTED_CHANGES=$CHANGED"
    echo "THESEUS_BUILD_DATE=$(date -u +%Y-%m-%dT%H:%M:%SZ)" ;;
  *) sed -n '2,12p' "$0" | sed -E 's/^# ?//'; exit 2 ;;
esac
