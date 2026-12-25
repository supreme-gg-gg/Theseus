#!/usr/bin/env bash
# Read a two-person transcript aloud with two of the Mac's voices, to test listening without a room or people.
#
#   tools/read-aloud.sh <script.txt> <out.wav> [voice 1] [voice 2]
#
# The script has "Name: text" lines (a full-width colon works too); the first name heard gets voice 1 and the
# other voice 2. An "[ask]" mark at the start of a line is left out. Free, and no network.
# The defaults read Mandarin: `say -v '?'` lists the voices this Mac has.
#
#   tools/read-aloud.sh samples/sample-discussion-zh.txt samples/external/audio/sample-zh.wav
#   .build/debug/Theseus transcribe samples/external/audio/sample-zh.wav --language zh --speakers
#
# Read-aloud speech is cleaner than talk in a room: it shows that the pipeline works, not how well it hears people.
set -euo pipefail
IN=${1:?script}; OUT=${2:?out.wav}; V1=${3:-Tingting}; V2=${4:-Meijia}
command -v sox >/dev/null || { echo "Needs sox: brew install sox"; exit 2; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
mkdir -p "$(dirname "$OUT")"
n=0; first=""
while IFS= read -r line; do
  line=${line#"[ask]"}; line=${line#" "}
  case "$line" in
    *：*) name=${line%%：*}; text=${line#*：} ;;
    *:*) name=${line%%:*}; text=${line#*: } ;;
    *) continue ;;
  esac
  [ -n "$first" ] || first=$name
  if [ "$name" = "$first" ]; then voice=$V1; else voice=$V2; fi
  n=$((n + 1))
  part="$TMP/$(printf %03d "$n")"
  say -v "$voice" -o "$part.aiff" "$text"
  # A breath between turns, as in a conversation.
  sox "$part.aiff" -r 48000 -c 1 "$part.wav" pad 0.1 0.35
done < "$IN"
sox "$TMP"/*.wav "$OUT"
echo "Wrote $OUT ($n turns, $(sox --i -D "$OUT" | cut -d. -f1) s)"
