#!/bin/sh
# Tests für guard.sh (Totmannschalter der Ladegrenze). Läuft in der CI und auf dem Handy:
#   CI:     AKKU_DIR=module/files sh tests/guard_test.sh
#   Handy:  sh /data/local/tmp/akkuanzeige/guard_test.sh
# Der Wächter gibt das Laden frei, wenn die Anzeige nicht mehr läuft (sofort) oder ihr Lebenszeichen
# bei drei Prüfungen in Folge veraltet ist. Ein einzelnes veraltetes Lebenszeichen (Tiefschlaf) reicht nicht.
SRC="${AKKU_DIR:-/data/local/tmp/akkuanzeige}"
T="${TMPDIR:-/data/local/tmp}/guardtest.$$"
mkdir -p "$T" && cp "$SRC/akku_lib.sh" "$SRC/guard.sh" "$T/" || { echo "FAIL Vorbereitung"; exit 1; }
pass=0; fail=0
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
# Aufruf seit v8: guard.sh <variante> <Q> <pid-datei> [restrict_cur]. Q ist der Ordner mit den Ladeschaltern.
Q="$T/qb"; mkdir -p "$Q"; N="$Q/charging_enabled"; DP="$T/display.pid"
run() { AKKU_DIR="$T" GUARD_INTERVAL="${2:-1}" GUARD_MAX_AGE="$1" sh "$T/guard.sh" lineage "$Q" "$DP" >/dev/null 2>&1 & }
# Variante restrict (Stock-Kernel): <max-alter> <gemerkter restrict_cur>
runr() { AKKU_DIR="$T" GUARD_INTERVAL=1 GUARD_MAX_AGE="$1" sh "$T/guard.sh" restrict "$Q" "$DP" "$2" >/dev/null 2>&1 & }
rstate() { echo "$(cat "$Q/restrict_chg" 2>/dev/null)/$(cat "$Q/restrict_cur" 2>/dev/null)"; }
waitr() { i=0; while [ $i -lt 6 ] && [ "$(rstate)" != "$1" ]; do sleep 1; i=$((i+1)); done; }
waitfor() { i=0; while [ $i -lt 6 ] && [ "$(cat "$N")" != "$1" ]; do sleep 1; i=$((i+1)); done; }
# eine "laufende Anzeige": ein Prozess, dessen Kommandozeile akkuanzeige.sh enthält
printf 'sleep 60\n' > "$T/akkuanzeige.sh"
display() { sh "$T/akkuanzeige.sh" & echo $! > "$DP"; }
stale() { touch -t 202601010000 "$DP.hb"; }
# kill -9: ein Wächter im sleep würde TERM erst nach dem sleep bearbeiten
reset() { pkill -9 -f "$T/guard.sh" 2>/dev/null; sleep 1; rm -f "$DP.guard"; }

# g1) Anzeige läuft nicht (keine PID), Laden angehalten -> Wächter gibt frei und notiert es
echo 0 > "$N"; rm -f "$DP" "$DP.hb" "$T/guard.log" "$DP.guard"
run 180; waitfor 1
[ "$(cat "$N")" = 1 ] && ok || bad "g1: Laden nicht freigegeben"
grep -q "guard: charging re-enabled (display not running)" "$T/guard.log" 2>/dev/null && ok || bad "g1: keine Notiz in guard.log"
sleep 1; [ -f "$DP.guard" ] && bad "g1: Wächter-PID nicht aufgeräumt" || ok

reset
# g7) Anzeige tot, Lebenszeichen aber frisch (z. B. kill -9 kurz nach einer Runde) -> trotzdem freigeben
echo 0 > "$N"; touch "$DP.hb"; rm -f "$DP"
run 180; waitfor 1
[ "$(cat "$N")" = 1 ] && ok || bad "g7: tote Anzeige mit frischem Lebenszeichen nicht erkannt"

reset
# g2) Anzeige läuft, Lebenszeichen frisch -> angehalten lassen
echo 0 > "$N"; touch "$DP.hb"; display; D=$(cat "$DP")
run 100; G=$!; sleep 3
[ "$(cat "$N")" = 0 ] && ok || bad "g2: Laden trotz laufender Anzeige freigegeben"
kill -0 $G 2>/dev/null && ok || bad "g2: Wächter läuft nicht mehr"

# g4) ein zweiter Wächter neben dem laufenden beendet sich sofort
run 100; G2=$!; sleep 2
kill -0 $G2 2>/dev/null && bad "g4: zweiter Wächter läuft" || ok
kill $G 2>/dev/null; sleep 1; rm -f "$DP.guard"

reset
# g6) Tiefschlaf: Lebenszeichen einmal veraltet, dann wieder frisch -> NICHT freigeben (Review-Befund 1)
echo 0 > "$N"; stale
run 2 2; G=$!; sleep 1; touch "$DP.hb"; sleep 4
[ "$(cat "$N")" = 0 ] && ok || bad "g6: einmal veraltetes Lebenszeichen hat das Laden freigegeben"
kill $G 2>/dev/null; sleep 1; rm -f "$DP.guard"

reset
# g5) Anzeige hängt: Lebenszeichen bei drei Prüfungen in Folge veraltet -> freigeben
echo 0 > "$N"; stale
run 2 1; waitfor 1
[ "$(cat "$N")" = 1 ] && ok || bad "g5: hängende Anzeige nicht erkannt"
grep -q "guard: charging re-enabled (display not responding)" "$T/guard.log" 2>/dev/null && ok || bad "g5: keine Notiz"
kill "$D" 2>/dev/null

reset
# g3) Laden schon frei -> Wächter endet sofort
echo 1 > "$N"; run 180; G3=$!; sleep 2
kill -0 $G3 2>/dev/null && { bad "g3: Wächter läuft trotz freiem Laden"; kill $G3; } || ok

reset
# g8) Lesefehler am Schalter beendet den Wächter nicht (Review-Befund 3)
rm -f "$N"; touch "$DP.hb"; display; D=$(cat "$DP")
run 100; G=$!; sleep 2
kill -0 $G 2>/dev/null && ok || bad "g8: Wächter nach Lesefehler beendet"
kill $G "$D" 2>/dev/null; sleep 1

reset
# g9) Variante restrict: angehalten (restrict_chg 1, restrict_cur 0), Anzeige läuft nicht
#     -> freigeben und restrict_cur auf den übergebenen Wert zurückstellen
rm -f "$N" "$DP" "$DP.hb" "$T/guard.log"; echo 1 > "$Q/restrict_chg"; echo 0 > "$Q/restrict_cur"
runr 180 1500000; waitr "0/1500000"
[ "$(rstate)" = "0/1500000" ] && ok || bad "g9: restrict nicht freigegeben [$(rstate)]"
grep -q "guard: charging re-enabled (display not running)" "$T/guard.log" 2>/dev/null && ok || bad "g9: keine Notiz in guard.log"

reset
# g10) restrict, Laden frei (auch mit fremder Einschränkung auf 0,5 A) -> Wächter endet sofort und ändert nichts
echo 1 > "$Q/restrict_chg"; echo 500000 > "$Q/restrict_cur"
runr 180 1000000; G10=$!; sleep 2
kill -0 $G10 2>/dev/null && { bad "g10: Wächter läuft trotz freiem Laden"; kill $G10; } || ok
[ "$(rstate)" = "1/500000" ] && ok || bad "g10: fremde Einschränkung verändert [$(rstate)]"

reset
# g11) restrict ohne gemerkten Wert (Wächter von Hand oder nach einem Absturz) -> Standard des Treibers
echo 1 > "$Q/restrict_chg"; echo 0 > "$Q/restrict_cur"; rm -f "$DP" "$DP.hb"
AKKU_DIR="$T" GUARD_INTERVAL=1 sh "$T/guard.sh" restrict "$Q" "$DP" >/dev/null 2>&1 &
waitr "0/1000000"
[ "$(rstate)" = "0/1000000" ] && ok || bad "g11: Standard nicht gesetzt [$(rstate)]"

reset
# g12) Review-Befund 4: ein Wächter-Aufruf im alten Format von v7 (guard.sh <schalter> <pid-datei>), etwa von einer
#      noch laufenden v7-Anzeige nach dem Austausch der Skripte -> trotzdem freigeben, keine Datei im Arbeitsordner anlegen
echo 0 > "$N"; rm -f "$Q/restrict_chg" "$Q/restrict_cur" "$DP" "$DP.hb" "$T/guard.log"
(cd "$T" && AKKU_DIR="$T" GUARD_INTERVAL=1 sh "$T/guard.sh" "$N" "$DP" >/dev/null 2>&1 &)
waitfor 1
[ "$(cat "$N")" = 1 ] && ok || bad "g12: Aufruf im v7-Format gibt nicht frei"
ls "$T" | grep -q -x -E "lineage|restrict|qb.*charging_enabled" && bad "g12: Datei im Arbeitsordner angelegt [$(ls "$T")]" || ok
reset

rm -rf "$T"
if [ $fail -eq 0 ]; then echo "PASS $pass"; exit 0; else echo "FAILED $fail, PASS $pass"; exit 1; fi
