#!/bin/sh
# Runs the full test suite on a connected, rooted phone (adb + su), all suites at the same time (about 2 minutes).
# Everything runs in its own folder against a simulated /sys and Android: the live display keeps running and no setting of
# the phone is changed.
#   sh scripts/device-test.sh          scripts only
#   sh scripts/device-test.sh --app    also the real app: posts test notifications, opens its settings screen and pauses the
#                                      live display for about two minutes. Keep the phone unlocked.
#   sh scripts/device-test.sh --real   only power saving by hand and its ways out, against the real Android: keeps pausing real
#                                      apps for about four minutes and restores them. Needs no installed module.
set -eu
cd "$(dirname "$0")/.."
T=/data/local/tmp/akkuanzeige-test
R=$(mktemp -d)
trap 'rm -rf "$R"' EXIT
run() { printf '%s\n' "$1" | adb shell su; }
# Ends what an interrupted run has left behind and deletes its folder. real_test.sh must finish by itself: it brings paused
# apps back. If it could not, for example because the phone restarted, its note saver.state is the only record of what is
# still open. That is undone here first, and the folder stays until it is.
clean() {
  if [ -n "$(run 'pgrep -f real_test.sh')" ]; then echo "real_test.sh is still running on the phone: try again in a few minutes"; exit 1; fi
  left=$(run "for d in $T/realtest.*; do [ -f \$d/saver.state ] || continue
    ( SAVER_STATE=\$d/saver.state; . \$d/akku_lib.sh; . \$d/saver_lib.sh; i=0
      until saver_reset || [ \$i -ge 8 ]; do i=\$((i+1)); sleep 1; done
      if saver_dirty; then echo \"\$d/saver.state: \$(tr '\\n' ' ' < \$SAVER_STATE)\"; fi )
  done < /dev/null") || true
  if [ -n "$left" ]; then echo "FAIL: a former run is not undone yet, try again. Still noted on the phone: $left"; exit 1; fi
  run "for p in \$(pgrep -f $T/); do kill -9 \$p 2>/dev/null; done; rm -rf $T"
}
clean
run "mkdir -p $T/skripte $T/modul; chmod -R 777 $T"
adb push module/files/. tests/. "$T/skripte/" >/dev/null
adb push module/. "$T/modul/" >/dev/null
E="cd $T/skripte && export AKKU_DIR=$T/skripte TMPDIR=$T MODDIR_TEST=$T/modul"
suite() { run "$E; sh $1" > "$R/$(echo "$1" | tr ' /' '__')" 2>&1 || true; }
if [ "${1:-}" = --real ]; then
  suite real_test.sh
else
  for t in akku_test.sh guard_test.sh akkuanzeige_test.sh check_stop.sh check_module.sh; do suite "$t" & done
  wait
fi
if [ "${1:-}" = --app ]; then suite "akkuanzeige_test.sh app"; suite app_test.sh; fi
fail=0
for f in "$R"/*; do
  echo "== ${f##*/}"; grep FAIL "$f" || true      # all of them: they may name what has to be undone by hand
  grep -vE '^PASS|FAIL' "$f" | head -40 || true; grep '^PASS' "$f" || true
  if grep -q FAIL "$f" || ! grep -q '^PASS' "$f"; then fail=1; fi
done
clean
if [ "$fail" = 0 ]; then echo "ALL PASS"; else echo "FAILURES"; exit 1; fi
