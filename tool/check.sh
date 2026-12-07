#!/usr/bin/env bash
# Analyze + test with a real exit code. Prints only the summary lines, but never masks a failure
# (piping `flutter test` into `tail` once let a red run through to a commit).
set -u
FLUTTER="${FLUTTER:-$(command -v flutter 2>/dev/null || echo /c/src/flutter/bin/flutter)}"
# One log dir per run, so checks in other worktrees can't overwrite this run's logs.
LOGS=$(mktemp -d "${TMPDIR:-/tmp}/valo-check.XXXXXX")
"$FLUTTER" analyze >"$LOGS/analyze.log" 2>&1; a=$?
tail -1 "$LOGS/analyze.log"
"$FLUTTER" test >"$LOGS/test.log" 2>&1; t=$?
grep -E "\[E\]$" "$LOGS/test.log" | head -10
tail -1 "$LOGS/test.log"
if [ $a -ne 0 ] || [ $t -ne 0 ]; then echo "CHECK FAILED (analyze=$a test=$t), logs in $LOGS"; exit 1; fi
rm -rf "$LOGS"
echo "CHECK OK"
