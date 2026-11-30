#!/bin/sh
# Tests für guard.sh (Totmannschalter der Ladegrenze). Läuft in der CI und auf dem Handy:
#   CI:     AKKU_DIR=module/files sh tests/guard_test.sh
#   Handy:  sh /data/local/tmp/akkuanzeige/guard_test.sh
SRC="${AKKU_DIR:-/data/local/tmp/akkuanzeige}"
T="${TMPDIR:-/data/local/tmp}/guardtest.$$"
mkdir -p "$T" && cp "$SRC/akku_lib.sh" "$SRC/guard.sh" "$T/" || { echo "FAIL Vorbereitung"; exit 1; }
pass=0; fail=0
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
N="$T/node"
run() { AKKU_DIR="$T" GUARD_INTERVAL=1 GUARD_MAX_AGE="$1" sh "$T/guard.sh" "$N" >/dev/null 2>&1 & }
waitfor() { i=0; while [ $i -lt 5 ] && [ "$(cat "$N")" != "$1" ]; do sleep 1; i=$((i+1)); done; }

# g1) Skript tot (kein Heartbeat), Laden angehalten -> Wächter gibt das Laden frei und notiert es
echo 0 > "$N"; rm -f "$T/heartbeat" "$T/akkuanzeige.out" "$T/guard.pid"
run 180; waitfor 1
[ "$(cat "$N")" = 1 ] && ok || bad "g1: Laden nicht freigegeben"
grep -q "guard: charging re-enabled (display not running)" "$T/akkuanzeige.out" 2>/dev/null && ok || bad "g1: keine Notiz"
sleep 1; [ -f "$T/guard.pid" ] && bad "g1: guard.pid nicht aufgeräumt" || ok

# g2) Skript lebt (frischer Heartbeat) -> Wächter lässt angehalten
echo 0 > "$N"; touch "$T/heartbeat"
run 100; G=$!; sleep 3
[ "$(cat "$N")" = 0 ] && ok || bad "g2: Laden trotz frischem Heartbeat freigegeben"
kill -0 $G 2>/dev/null && ok || bad "g2: Wächter läuft nicht mehr"

# g4) ein zweiter Wächter neben dem laufenden beendet sich sofort
run 100; G2=$!; sleep 2
kill -0 $G2 2>/dev/null && bad "g4: zweiter Wächter läuft" || ok
kill $G 2>/dev/null; sleep 1; rm -f "$T/guard.pid"

# g3) Laden schon frei -> Wächter endet sofort
echo 1 > "$N"; run 180; G3=$!; sleep 2
kill -0 $G3 2>/dev/null && { bad "g3: Wächter läuft trotz freiem Laden"; kill $G3; } || ok

rm -rf "$T"
if [ $fail -eq 0 ]; then echo "PASS $pass"; exit 0; else echo "FAILED $fail, PASS $pass"; exit 1; fi
