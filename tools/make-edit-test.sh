#!/usr/bin/env bash
# Make the Suggest Edits test recording: samples/edit-test.txt read aloud by two of the Mac's voices.
#
#   tools/make-edit-test.sh [script.txt] [out.wav]
#
# Writes samples/external/audio/edit-test.wav (gitignored: it is made again in a few seconds). Free, and no network.
# Then: .build/debug/Theseus suggest-edits samples/external/audio/edit-test.wav
# and compare with samples/reference/edit-test.md.
set -euo pipefail
IN=${1:-samples/edit-test.txt}; OUT=${2:-samples/external/audio/edit-test.wav}
command -v sox >/dev/null || { echo "Needs sox: brew install sox"; exit 2; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
mkdir -p "$(dirname "$OUT")"
n=0
while IFS= read -r line; do
  case "$line" in
    A:*) voice=Samantha ;;
    B:*) voice=Daniel ;;
    *) continue ;;
  esac
  n=$((n + 1))
  part="$TMP/$(printf %03d "$n")"
  say -v "$voice" -o "$part.aiff" "${line#*: }"
  # A breath between turns, as in a conversation.
  sox "$part.aiff" -r 48000 -c 1 "$part.wav" pad 0.1 0.35
done < "$IN"
sox "$TMP"/*.wav "$OUT"
echo "Wrote $OUT ($n turns, $(sox --i -D "$OUT" | cut -d. -f1) s)"
