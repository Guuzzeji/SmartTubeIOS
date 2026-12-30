#!/usr/bin/env bash
# QA driver: runs one XCUITest class from scripts/qa/driver/Tests against the
# SmartTube build installed on a simulator. Prints only `[qa]` lines, assertion
# failures and the pass/fail verdict.
#
#   scripts/qa/drive.sh <TestClass[/testMethod]> [sim-udid-or-name] [out-dir]
#
# Env: QA_SIM (default sim), QA_OUT (screenshot dir, default /tmp/qa-out/<class>),
#      QA_SLOW=0 (normal-speed animations; the default is quarter speed, use 0 to measure time).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DRIVER="$ROOT/scripts/qa/driver"
TEST="${1:?test class required, e.g. SmokeDriver or SmokeDriver/testTabs}"
SIM="${2:-${QA_SIM:-iPhone 17 Pro}}"
CLASS="${TEST%%/*}"
OUT="${3:-${QA_OUT:-/tmp/qa-out/$CLASS}}"
# One derived-data dir per simulator so parallel agents never share a build lock.
SIMKEY="$(echo "$SIM" | tr -c 'A-Za-z0-9' '_' | cut -c1-12)"
DD="$HOME/DevTemp/smarttube/derived-data/qadriver-$SIMKEY"
LOG="$OUT/xcodebuild.log"
mkdir -p "$OUT"

if [[ "$SIM" =~ ^[0-9A-F-]{36}$ ]]; then DEST="platform=iOS Simulator,id=$SIM"; else DEST="platform=iOS Simulator,name=$SIM"; fi

# Per-simulator working copy so concurrent agents never race on the generated
# project or the out-dir constant.
WORK="$HOME/DevTemp/smarttube/qadriver-$SIMKEY"
mkdir -p "$WORK"
rsync -a --delete --exclude QADriver.xcodeproj --exclude 'QAOut.generated.swift' --exclude 'Tests/' "$DRIVER/" "$WORK/"
# Compile only the requested class's file when it exists (Tests/<Class>.swift), so a
# broken file from another agent cannot break this run.
mkdir -p "$WORK/Tests"
if [[ -f "$DRIVER/Tests/$CLASS.swift" ]]; then cp "$DRIVER/Tests/$CLASS.swift" "$WORK/Tests/"; else cp "$DRIVER"/Tests/*.swift "$WORK/Tests/"; fi
if [[ "${QA_SLOW:-1}" == 0 ]]; then SLOW=false; else SLOW=true; fi
printf 'let qaOutDir = "%s"\nlet qaSlow = %s\n' "$OUT" "$SLOW" > "$WORK/Support/QAOut.generated.swift"
( cd "$WORK" && xcodegen generate --quiet >/dev/null )
set +e
xcodebuild test -project "$WORK/QADriver.xcodeproj" -scheme QADriver \
  -destination "$DEST" -derivedDataPath "$DD" \
  -only-testing:"QADriver/$TEST" -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO \
  >"$LOG" 2>&1
STATUS=$?
set -e
grep -E "^\[qa\]|error:|XCTAssert|failed -|Test Case .* (passed|failed)|TEST (SUCCEEDED|FAILED)|\*\* TEST" "$LOG" \
  | grep -v "^error: -1" | sed 's/^.*\[qa\]/[qa]/' | tail -200
echo "[drive] log: $LOG  out: $OUT  status: $STATUS"
exit $STATUS
