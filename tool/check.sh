#!/usr/bin/env bash
# Analyze + test with a real exit code. Prints only the summary lines, but never masks a failure
# (piping `flutter test` into `tail` once let a red run through to a commit).
set -u
FLUTTER="${FLUTTER:-/c/src/flutter/bin/flutter}"
"$FLUTTER" analyze >/tmp/valo-analyze.log 2>&1; a=$?
tail -1 /tmp/valo-analyze.log
"$FLUTTER" test >/tmp/valo-test.log 2>&1; t=$?
grep -E "\[E\]$" /tmp/valo-test.log | head -10
tail -1 /tmp/valo-test.log
if [ $a -ne 0 ] || [ $t -ne 0 ]; then echo "CHECK FAILED (analyze=$a test=$t)"; exit 1; fi
echo "CHECK OK"
