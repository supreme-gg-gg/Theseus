#!/bin/bash
# Gives a build its version, and names a Mac build after the code it came from, so several copies of Theseus can be
# told apart.
#
#   tools/build-label.sh name                    Theseus on a clean main, else e.g. Theseus (review-edits)
#   tools/build-label.sh path                    build/<name>.app, where `make app` puts it
#   tools/build-label.sh version                 the version, e.g. 1.2.0 or 1.2.0+dev.3 (see below)
#   tools/build-label.sh stamp <Info.plist> [--release | --iphone]
#                                                write the version, build number (the number of commits), name, branch,
#                                                commit, uncommitted-changes flag and build date into the plist.
#                                                --release keeps the plain name (package-mac.sh); so does --iphone
#                                                (the last build phase of iOS/Theseus.xcodeproj)
#
# The version comes from the release tags, never from a file:
#   1.2.0           exactly the code of release v1.2.0
#   1.2.0+dev.3     3 commits after it; 1.2.0+dev is that release with uncommitted changes
#   0.0.0+dev       no release tag to go by: a download without git, or a shallow clone
# THESEUS_VERSION=1.3.0 sets it instead: the Release workflow does that with the tag it builds.
#
# The bundle identifier never changes: sessions, settings, the saved key and the microphone permission go with it.
set -euo pipefail
cd "$(dirname "$0")/.."

# Only this folder's own repository counts, not one that a copied source tree happens to sit in.
BRANCH="" COMMIT="" CHANGED=false BUILD=1
if [ "$(git rev-parse --show-toplevel 2>/dev/null)" = "$(pwd -P)" ]; then
  COMMIT=$(git rev-parse --short=7 HEAD 2>/dev/null || true)
  BRANCH=$(git symbolic-ref --quiet --short HEAD || true)   # empty on a detached HEAD
  BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)
  # What goes into the app. Notes and docs lying around don't make it a different build.
  INPUTS="Sources Resources Package.swift Package.resolved"
  [ "${3:-}" = --iphone ] && INPUTS="Sources iOS"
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

# The release tag on a commit. A final release wins over a pre-release of the same commit.
tag_at() {
  git -c versionsort.suffix=- tag --points-at "$1" --list 'v[0-9]*' --sort=-version:refname | sed -n 1p
}

# Get the release tags this clone hasn't seen: a release made on GitHub leaves its tag there, and a pull can miss it.
# It gives up after 5 seconds, and a build without a network goes on with the tags it has.
refresh_tags() {
  [ "$(git rev-parse --is-shallow-repository)" = false ] || return 0
  (GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -oBatchMode=yes" perl -e 'alarm 5; exec @ARGV' \
    git fetch --quiet --no-tags --no-write-fetch-head origin 'refs/tags/v*:refs/tags/v*') >/dev/null 2>&1 || true
}

version() {
  local tag commits
  if [ -n "${THESEUS_VERSION:-}" ]; then echo "$THESEUS_VERSION"; return; fi
  if [ -z "$COMMIT" ]; then echo "0.0.0+dev"; return; fi
  tag=$(tag_at HEAD)
  if [ -z "$tag" ]; then
    refresh_tags 2>/dev/null      # and no word from bash when the 5 seconds are up
    tag=$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || true)
    if [ -z "$tag" ]; then echo "0.0.0+dev"; return; fi
    tag=$(tag_at "$tag^{commit}")
  fi
  commits=$(git rev-list --count "$tag..HEAD")
  if [ "$commits" != 0 ]; then echo "${tag#v}+dev.$commits"
  elif [ $CHANGED = true ]; then echo "${tag#v}+dev"
  else echo "${tag#v}"; fi
}

if [ "$BRANCH" = main ] && [ $CHANGED = false ]; then NAME="Theseus"
elif [ -n "$BRANCH" ]; then NAME="Theseus ($(safe "$BRANCH"))"
elif [ -n "$COMMIT" ]; then NAME="Theseus ($COMMIT)"
else NAME="Theseus (no git)"; fi

case "${1:-}" in
  name) echo "$NAME" ;;
  path) echo "build/$NAME.app" ;;
  version) version ;;
  stamp)
    PLIST="${2:?Usage: tools/build-label.sh stamp <Info.plist> [--release | --iphone]}"
    [ -n "${3:-}" ] && NAME="Theseus"
    VERSION=$(version)
    plutil -replace CFBundleShortVersionString -string "$VERSION" "$PLIST"
    plutil -replace CFBundleVersion -string "$BUILD" "$PLIST"
    plutil -replace CFBundleName -string "$NAME" "$PLIST"
    plutil -replace CFBundleDisplayName -string "$NAME" "$PLIST"
    plutil -replace TheseusBranch -string "$BRANCH" "$PLIST"
    plutil -replace TheseusCommit -string "$COMMIT" "$PLIST"
    plutil -replace TheseusUncommittedChanges -bool $CHANGED "$PLIST"
    plutil -replace TheseusBuildDate -string "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$PLIST" ;;
  *) sed -n '2,20p' "$0" | sed -E 's/^# ?//'; exit 2 ;;
esac
