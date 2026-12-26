#!/usr/bin/env bash
# Live-audio test: plays a clip into the app's real microphone path and records the window.
#
#   tools/live-test.sh <clip.wav> <out dir> [speed] [tail seconds]
#
# Needs: the app in build/ (make app), BlackHole 2ch, sox, ffmpeg, an API key in .env, and the
# app's microphone permission granted once (the first run asks). The clip is sped up (default 1.5x:
# recognition holds up at 1.5x and garbles at 2x), played into BlackHole, and the app listens to
# BlackHole as if it were a mic. The window is saved as PNGs twice a second (no Screen Recording
# permission needed). After the clip, the app runs [tail] more seconds (default 60) so the last
# cards land, then is quit. Output in <out dir>:
#   library/<session>/   the session the app saved (transcript, cards, map, summary.json)
#   frames/              window snapshots;  video.mp4  frames plus the audio, in sync
#   clip.wav             the sped-up audio;  REPORT.md  written by tools/test-report.py
#   frames/perf.csv      the app's processor time and memory every 5 s, logged by the app itself; perf-window.json
#                        says which frames the clip played over. The report checks them; this adds no time and no calls.
set -euo pipefail
CLIP=${1:?clip.wav}; OUT=${2:?out dir}; SPEED=${3:-1.5}; TAIL=${4:-60}
APP=$(tools/build-label.sh path)
DEVICE="BlackHole 2ch"

for t in sox ffmpeg python3; do command -v $t >/dev/null || { echo "Needs $t (brew install $t)"; exit 2; }; done
[ -d "$APP" ] || { echo "Build the app first: make app"; exit 2; }
[ -f .env ] || { echo "Needs .env with ANTHROPIC_API_KEY in the repo root"; exit 2; }
system_profiler SPAudioDataType 2>/dev/null | grep -q "BlackHole 2ch" \
    || { echo "Needs the BlackHole 2ch loopback: brew install blackhole-2ch"; exit 2; }
pgrep -f 'Theseus( \([^/]*\))?\.app/Contents/MacOS/Theseus' >/dev/null \
    && { echo "Theseus is already running; quit it first so the test owns the mic and window"; exit 2; }

rm -rf "$OUT"; mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
# The app works in a temp folder, not in the repo: a dev build re-signed after a rebuild would
# otherwise wait on a macOS "access files in Documents" prompt before opening its window.
WORK=$(mktemp -d "${TMPDIR:-/tmp}/theseus-live.XXXXXX")
mkdir -p "$WORK/library"
install -m 600 .env "$WORK/.env"
ffmpeg -nostdin -hide_banner -loglevel error -i "$CLIP" -ac 1 -filter:a "atempo=$SPEED" "$OUT/clip.wav"
CLIPSECS=$(sox --i -D "$OUT/clip.wav")
echo "Clip: $(printf %.0f "$CLIPSECS") s at ${SPEED}x; app keeps running ${TAIL} s after it"

# --listen goes last: macOS reads launch arguments in pairs, so a flag without a value anywhere else
# swallows the next one, the left-over path is taken for a file to open, and no window appears.
open -n "$APP" --args --env-file "$WORK/.env" --library "$WORK/library" \
    --input-device "$DEVICE" --record-frames "$WORK/frames" ${PROFILE:+--profile "$PROFILE"} --listen
# The frames folder is unique to this run, so it identifies the process we started.
PID=""
for _ in $(seq 1 30); do PID=$(pgrep -f -- "--record-frames $WORK/frames" || true); [ -n "$PID" ] && break; sleep 1; done
[ -n "$PID" ] || { echo "The app did not start"; exit 1; }
# SIGTERM asks the app to quit; it forces itself out after 5 s, so this never leaves a crash report.
quit() { kill "$PID" 2>/dev/null || true; rm -f "$WORK/.env"; }
trap quit EXIT
# Wait for the first window snapshot, then give the speech model a few seconds to start listening
# (--listen starts it about 1 s after launch).
for _ in $(seq 1 60); do [ -n "$(ls "$WORK/frames" 2>/dev/null | grep '^f[0-9]' | head -1)" ] && break; sleep 1; done
# The folder is made at launch, window or not: only a snapshot in it shows there is a window.
[ -n "$(ls "$WORK/frames" 2>/dev/null | grep '^f[0-9]' | head -1)" ] || { echo "The app opened no window in 60 s. A macOS permission prompt may be waiting on screen (Microphone): allow it, then run again."; exit 1; }
sleep 8
frames() { ls "$WORK/frames" | grep -c '^f[0-9]' || true; }
FROM=$(frames)
OFFSET=$(python3 -c "print($FROM * 0.5)")
echo "Playing into $DEVICE (audio starts ${OFFSET} s into the recording)"
sox -q "$OUT/clip.wav" -t coreaudio "$DEVICE"
# The performance check looks only at the frames the clip played over, not at the launch or the quiet tail.
echo "{\"clip_from_frame\": $FROM, \"clip_to_frame\": $(frames)}" > "$OUT/perf-window.json"
kill -0 "$PID" 2>/dev/null || { echo "The app quit during the clip"; cat "$WORK/frames/crash.txt" 2>/dev/null; exit 1; }
sleep "$TAIL"
quit; trap - EXIT
sleep 2
mv "$WORK/library" "$WORK/frames" "$OUT/"
rmdir "$WORK" 2>/dev/null || true

FRAMES=$(ls "$OUT/frames" | grep -c '^f[0-9]' || true)
echo "Recorded $FRAMES frames"
ffmpeg -nostdin -hide_banner -loglevel error -y -framerate 2 -i "$OUT/frames/f%05d.png" \
    -itsoffset "$OFFSET" -i "$OUT/clip.wav" -map 0:v -map 1:a \
    -vf "scale=1600:-2,format=yuv420p" -c:v libx264 -crf 26 -c:a aac "$OUT/video.mp4"
python3 tools/test-report.py "$OUT" --live --speed "$SPEED"
