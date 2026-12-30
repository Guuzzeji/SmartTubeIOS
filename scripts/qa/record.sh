#!/usr/bin/env bash
# Records simulator video while a driver test runs, then cuts frames for
# animation review and scans the video for flicker (flicker.py).
#
#   scripts/qa/record.sh <TestClass[/testMethod]> <sim-udid> [fps=10]
#
# Output: $QA_OUT/<class>/recording.mp4 and frames/f-%04d.png (Read them with the Read tool),
# flicker/flash-NN-{a-before,b-flash,c-after}.png for each suspected flicker.
# Transitions run at quarter speed (QA_SLOW in drive.sh; leave it on here).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TEST="${1:?test class}"; SIM="${2:?sim udid}"; FPS="${3:-10}"
CLASS="${TEST%%/*}"
OUT="${QA_OUT:-/tmp/qa-out/$CLASS}"
mkdir -p "$OUT/frames"
rm -f "$OUT/frames/"*.png "$OUT/recording.mp4"

xcrun simctl io "$SIM" recordVideo --codec h264 --force "$OUT/recording.mp4" >"$OUT/record.log" 2>&1 &
REC=$!
sleep 1
set +e
QA_OUT="$OUT" "$ROOT/scripts/qa/drive.sh" "$TEST" "$SIM" "$OUT"
STATUS=$?
set -e
kill -INT "$REC" 2>/dev/null || true
wait "$REC" 2>/dev/null || true
# Give simctl a moment to finalize the container.
for _ in 1 2 3 4 5; do [[ -s "$OUT/recording.mp4" ]] && break; sleep 1; done
ffmpeg -loglevel error -y -i "$OUT/recording.mp4" -vf "fps=$FPS,scale=402:-1" "$OUT/frames/f-%04d.png"
echo "[record] video: $OUT/recording.mp4 frames: $(ls "$OUT/frames" | wc -l | tr -d ' ') at ${FPS}fps"
"$ROOT/scripts/qa/flicker.py" "$OUT/recording.mp4" "$OUT/flicker" || echo "[record] flicker scan failed"
exit $STATUS
