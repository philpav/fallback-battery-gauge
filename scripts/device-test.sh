#!/bin/sh
# Runs the full test suite on a connected, rooted phone (adb + su).
# Note: pushes the scripts into the live directory /data/local/tmp/akkuanzeige,
# stops and restarts the display and briefly posts test notifications.
set -eu
cd "$(dirname "$0")/.."
D=/data/local/tmp/akkuanzeige
M=/data/local/tmp/akkuanzeige-modultest
adb push module/files/. tests/. "$D/" >/dev/null
adb push module/. "$M/" >/dev/null
run() { printf '%s\n' "$1" | adb shell su; }
fail=0
for t in "cd $D && sh akku_test.sh" \
         "sh $D/guard_test.sh" \
         "sh $D/app_test.sh" \
         "cd $D && sh akkuanzeige_test.sh" \
         "sh $D/check_stop.sh" \
         "MODDIR_TEST=$M sh $D/check_module.sh"; do
  echo "== $t"
  out=$(run "$t" 2>&1) || true
  printf '%s\n' "$out" | tail -3
  case "$out" in *FAIL*) fail=1 ;; esac
done
run "rm -rf $M"
if [ "$fail" = 0 ]; then echo "ALL PASS"; else echo "FAILURES"; exit 1; fi
