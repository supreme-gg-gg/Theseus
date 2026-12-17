#!/usr/bin/env bash
# Fetch a slice of a public podcast episode as a mono 16 kHz WAV for live-audio tests.
#
#   tools/fetch-clip.sh <name> <start hh:mm:ss> <seconds> [url]
#
# Writes samples/external/audio/<name>.wav (gitignored: the audio belongs to its publisher).
# Only the requested range is downloaded. The default URL is the Lex Fridman episode with
# Ben Shapiro and Destiny, the debate the replay benchmarks use.
#   tools/fetch-clip.sh shapiro-6min 01:08:30 360      # short live test (the default clip)
#   tools/fetch-clip.sh shapiro-60min 00:20:00 3600    # long live test
set -euo pipefail
NAME=${1:?name}; START=${2:?start hh:mm:ss}; SECS=${3:?seconds}
URL=${4:-https://media.blubrry.com/takeituneasy/content.blubrry.com/takeituneasy/lex_ai_ben_shapiro_destiny_debate.mp3}
OUT="samples/external/audio/$NAME.wav"
command -v ffmpeg >/dev/null || { echo "Needs ffmpeg: brew install ffmpeg"; exit 2; }
mkdir -p "$(dirname "$OUT")"
if [ -s "$OUT" ]; then echo "$OUT already exists"; exit 0; fi
ffmpeg -nostdin -hide_banner -loglevel error -ss "$START" -t "$SECS" -i "$URL" -ac 1 -ar 16000 "$OUT"
echo "Wrote $OUT ($SECS s from $START)"
