#!/bin/sh
# Tests für guard.sh (Totmannschalter der Ladegrenze und, seit v9, der Sparstufen). Läuft in der CI und auf dem Handy:
#   AKKU_DIR=module/files sh tests/guard_test.sh
# Der Wächter macht beides rückgängig, wenn die Anzeige nicht mehr läuft (sofort) oder ihr Lebenszeichen sich bei fünf
# Prüfungen in Folge nicht erneuert hat. Wie alt es ist, zählt nicht: Im Standby läuft die Uhr weiter, während beide schlafen.
# Jeder Test hat einen eigenen Ordner, deshalb laufen alle gleichzeitig.
SRC="${AKKU_DIR:-/data/local/tmp/akkuanzeige}"
HERE="$(dirname "$0")"
B="${TMPDIR:-/data/local/tmp}/guardtest.$$"
mkdir -p "$B" || { echo "FAIL Vorbereitung"; exit 1; }
pass=0; fail=0
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL $1"; }

# Aufruf seit v8: guard.sh <variante> <Q> <pid-datei> [restrict_cur]. Q ist der Ordner mit den Ladeschaltern.
run() { AKKU_DIR="$T" GUARD_INTERVAL=1 GUARD_CHECKS="${1:-5}" sh "$T/guard.sh" lineage "$Q" "$DP" >/dev/null 2>&1 & }
# Variante restrict (Stock-Kernel): <gemerkter restrict_cur>
runr() { AKKU_DIR="$T" GUARD_INTERVAL=1 sh "$T/guard.sh" restrict "$Q" "$DP" "$1" >/dev/null 2>&1 & }
runn() { AKKU_DIR="$T" GUARD_INTERVAL=1 sh "$T/guard.sh" none "$Q" "$DP" >/dev/null 2>&1 & }
rstate() { echo "$(cat "$Q/restrict_chg" 2>/dev/null)/$(cat "$Q/restrict_cur" 2>/dev/null)"; }
waitr() { i=0; while [ $i -lt 10 ] && [ "$(rstate)" != "$1" ]; do sleep 1; i=$((i+1)); done; }
waitfor() { i=0; while [ $i -lt 10 ] && [ "$(cat "$N")" != "$1" ]; do sleep 1; i=$((i+1)); done; }
waitend() { i=0; while [ $i -lt 20 ] && kill -0 "$1" 2>/dev/null; do sleep 1; i=$((i+1)); done; }
# eine "laufende Anzeige": ein Prozess, dessen Kommandozeile akkuanzeige.sh enthält
display() { sh "$T/akkuanzeige.sh" & D=$!; echo $D > "$DP"; }
saver() { brakes_on 0; ex_on; }   # eine geltende Stufe 2: Bremsen und Extrem-Modus an, alles in der Zustandsdatei vermerkt
cancel() { grep -q -- '--es kind cancel' "$FA/calls"; }                 # hat er der App das Ende der Anzeige gemeldet?
sstate() { echo "$(sv global.low_power) $(cpu) $(sv system.screen_off_timeout) $(fl)"; }

# g1) Anzeige läuft nicht (keine PID), Laden angehalten -> Wächter gibt frei und notiert es
g1() {
  echo 0 > "$N"; run; G=$!; waitfor 1
  [ "$(cat "$N")" = 1 ] && ok || bad "g1: Laden nicht freigegeben"
  waitend $G
  grep -q "guard: charging re-enabled (display not running)" "$T/guard.log" 2>/dev/null && ok || bad "g1: keine Notiz in guard.log"
  [ -f "$DP.guard" ] && bad "g1: Wächter-PID nicht aufgeräumt" || ok
  cancel && ok || bad "g1: die letzte Zahl der abgestürzten Anzeige bleibt stehen"
}
# g2) Anzeige läuft, Lebenszeichen frisch -> angehalten lassen; g4) ein zweiter Wächter beendet sich sofort
g2() {
  echo 0 > "$N"; touch "$DP.hb"; display
  run 100; G=$!; sleep 3
  [ "$(cat "$N")" = 0 ] && ok || bad "g2: Laden trotz laufender Anzeige freigegeben"
  kill -0 $G 2>/dev/null && ok || bad "g2: Wächter läuft nicht mehr"
  run 100; G2=$!; sleep 2
  kill -0 $G2 2>/dev/null && bad "g4: zweiter Wächter läuft" || ok
}
# g3) Laden schon frei -> Wächter endet sofort
g3() { echo 1 > "$N"; run; G=$!; sleep 2; kill -0 $G 2>/dev/null && bad "g3: Wächter läuft trotz freiem Laden" || ok; }
# g5) Anzeige hängt: Das Lebenszeichen erneuert sich bei drei Prüfungen in Folge nicht -> freigeben (vorher nicht)
g5() {
  display; echo 0 > "$N"; touch "$DP.hb"; run 3; G=$!; sleep 2
  [ "$(cat "$N")" = 0 ] && ok || bad "g5: zu früh freigegeben"; waitfor 1
  [ "$(cat "$N")" = 1 ] && ok || bad "g5: hängende Anzeige nicht erkannt"
  waitend $G
  grep -q "guard: charging re-enabled (display not responding)" "$T/guard.log" 2>/dev/null && ok || bad "g5: keine Notiz"
  cancel && bad "g5: der App das Ende gemeldet, obwohl die Anzeige noch läuft" || ok
}
# g6) Standby: Nach der Uhr ist das Lebenszeichen bei jeder Prüfung uralt, es erneuert sich aber -> weder das Laden noch die
#     Sparstufe anfassen (Durchsicht 25.12.: Der Wächter nahm im Standby die Stufe zurück)
g6() {
  echo 0 > "$N"; saver; display; touch -t 202601010010 "$DP.hb"; run 3; G=$!
  for m in 11 12 13 14 15 16; do sleep 1; touch -t "2026010100$m" "$DP.hb"; done
  [ "$(cat "$N") $(sstate)" = "0 1 $CPU_SAVE 30000 on" ] && ok || bad "g6: im Standby zurückgenommen [$(cat "$N") $(sstate)]"
  kill -0 $G 2>/dev/null && ok || bad "g6: Wächter läuft nicht mehr"
}
# g7) Anzeige tot, Lebenszeichen aber frisch (z. B. kill -9 kurz nach einer Runde) -> trotzdem freigeben
g7() {
  echo 0 > "$N"; touch "$DP.hb"; run; waitfor 1
  [ "$(cat "$N")" = 1 ] && ok || bad "g7: tote Anzeige mit frischem Lebenszeichen nicht erkannt"
}
# g8) Lesefehler am Schalter beendet den Wächter nicht (Review-Befund 3)
g8() {
  rm -f "$N"; touch "$DP.hb"; display; run 100; G=$!; sleep 2
  kill -0 $G 2>/dev/null && ok || bad "g8: Wächter nach Lesefehler beendet"
}
# g9) Variante restrict: angehalten (restrict_chg 1, restrict_cur 0), Anzeige läuft nicht
#     -> freigeben und restrict_cur auf den übergebenen Wert zurückstellen
g9() {
  rm -f "$N"; echo 1 > "$Q/restrict_chg"; echo 0 > "$Q/restrict_cur"; runr 1500000; G=$!; waitr "0/1500000"
  [ "$(rstate)" = "0/1500000" ] && ok || bad "g9: restrict nicht freigegeben [$(rstate)]"
  waitend $G
  grep -q "guard: charging re-enabled (display not running)" "$T/guard.log" 2>/dev/null && ok || bad "g9: keine Notiz in guard.log"
}
# g10) restrict, Laden frei (auch mit fremder Einschränkung auf 0,5 A) -> Wächter endet sofort und ändert nichts
g10() {
  rm -f "$N"; echo 1 > "$Q/restrict_chg"; echo 500000 > "$Q/restrict_cur"; runr 1000000; G=$!; sleep 2
  kill -0 $G 2>/dev/null && bad "g10: Wächter läuft trotz freiem Laden" || ok
  [ "$(rstate)" = "1/500000" ] && ok || bad "g10: fremde Einschränkung verändert [$(rstate)]"
}
# g11) restrict ohne gemerkten Wert (Wächter von Hand oder nach einem Absturz) -> Standard des Treibers
g11() {
  rm -f "$N"; echo 1 > "$Q/restrict_chg"; echo 0 > "$Q/restrict_cur"; runr ""; waitr "0/1000000"
  [ "$(rstate)" = "0/1000000" ] && ok || bad "g11: Standard nicht gesetzt [$(rstate)]"
}
# g12) Review-Befund 4: ein Wächter-Aufruf im alten Format von v7 (guard.sh <schalter> <pid-datei>), etwa von einer
#      noch laufenden v7-Anzeige nach dem Austausch der Skripte -> trotzdem freigeben, keine Datei im Arbeitsordner anlegen
g12() {
  echo 0 > "$N"
  (cd "$T" && AKKU_DIR="$T" GUARD_INTERVAL=1 sh "$T/guard.sh" "$N" "$DP" >/dev/null 2>&1 &)
  waitfor 1
  [ "$(cat "$N")" = 1 ] && ok || bad "g12: Aufruf im v7-Format gibt nicht frei"
  { [ -e "$T/lineage" ] || [ -e "$T/restrict" ]; } && bad "g12: Datei im Arbeitsordner angelegt" || ok
}
# --- v9: Sparstufen ---
# g13) Stufe 2 gilt, die Anzeige ist hart beendet, das Laden ist frei -> der Wächter nimmt alles zurück und endet
g13() {
  echo 1 > "$N"; saver
  [ "$(sstate)" = "1 $CPU_SAVE 30000 on" ] && ok || bad "g13: Vorbedingung [$(sstate)]"
  run; G=$!; waitend $G
  [ "$(sstate)" = "0 $CPU_FREE 60000 off" ] && ok || bad "g13: nicht zurückgenommen [$(sstate)]"
  grep -q "guard: power saving undone (display not running)" "$T/guard.log" 2>/dev/null && ok || bad "g13: keine Notiz [$(cat "$T/guard.log" 2>/dev/null)]"
  kill -0 $G 2>/dev/null && bad "g13: Wächter läuft weiter" || ok
  cancel && ok || bad "g13: Zahl und Kachel zeigen weiter den Extrem-Modus"
}
# g14) dasselbe auf einem Gerät ohne Ladeschalter (Variante none); ohne offene Änderung endet er dort sofort
g14() {
  rm -f "$N"; runn; G=$!; sleep 1; kill -0 $G 2>/dev/null && bad "g14: Wächter läuft ohne Anlass" || ok
  saver; runn; G=$!; waitend $G
  [ "$(sstate)" = "0 $CPU_FREE 60000 off" ] && ok || bad "g14: nicht zurückgenommen [$(sstate)]"
}
# g15) Anzeige läuft und eine Stufe gilt -> der Wächter bleibt und ändert nichts
g15() {
  echo 1 > "$N"; saver; touch "$DP.hb"; display; run 100; G=$!; sleep 3
  kill -0 $G 2>/dev/null && ok || bad "g15: Wächter beendet, obwohl eine Stufe gilt"
  [ "$(sstate)" = "1 $CPU_SAVE 30000 on" ] && ok || bad "g15: Stufe verändert [$(sstate)]"
}
# g16) Googles App antwortet zuerst nicht -> die Bremsen sind gleich gelöst, der Extrem-Modus, sobald sie wieder antwortet
g16() {
  echo 1 > "$N"; saver; : > "$FA/fl_dead"; run; G=$!; i=0
  until [ "$(cpu) $(sv system.screen_off_timeout)" = "$CPU_FREE 60000" ] || [ $i -ge 30 ]; do sleep 0.3; i=$((i+1)); done
  [ $i -lt 30 ] && ok || bad "g16: Bremsen nicht gelöst [$(sstate)]"
  kill -0 $G 2>/dev/null && ok || bad "g16: Wächter hat aufgegeben"
  rm -f "$FA/fl_dead"; waitend $G
  [ "$(fl)" = off ] && ok || bad "g16: Apps bleiben pausiert"
}
# g17) eine pausierte App ist ohne ihre Ausnahme von der Akku-Optimierung (v10), die Anzeige ist tot. Android speichert die Rückgabe
#      erst nach zwei Sekunden -> der Wächter bleibt so lange und meldet das Ende genau einmal
g17() {
  echo 1 > "$N"; fake_exempt com.foo; saver; echo 2 > "$FA/idle_spaet"
  [ -s "$FA/idle" ] && bad "g17: Vorbedingung, noch ausgenommen" || ok
  run; G=$!; waitend $G; kill -0 $G 2>/dev/null && bad "g17: Wächter läuft weiter" || ok
  [ "$(cat "$FA/idle")" = com.foo ] && grep -q '"com.foo"' "$IDLE_FILE" && ok || bad "g17: beendet, bevor die Ausnahme gespeichert war [$(cat "$FA/idle")]"
  saver_dirty && bad "g17: noch gemerkt [$(cat "$SAVER_STATE")]" || ok
  [ "$(grep -c 'power saving undone' "$T/guard.log")" = 1 ] && ! grep -q 'could not undo' "$T/guard.log" && ok || bad "g17: Notizen [$(cat "$T/guard.log")]"
}

# g18) v11: Die Anzeige ist tot, das Laden aber nur auf 3 A begrenzt (Hilfsskript für das ruhige Laden, LineageOS' Schalter liest
#      dabei 0) -> Da ist nichts freizugeben: Der Wächter endet sofort und lässt die Grenze stehen
g18() {
  echo 0 > "$N"; echo 1 > "$Q/restrict_chg"; echo 3000000 > "$Q/restrict_cur"; run; G=$!; sleep 2
  kill -0 $G 2>/dev/null && bad "g18: Wächter läuft, obwohl nur begrenzt ist" || ok
  [ "$(cat "$N") $(rstate)" = "0 1/3000000" ] && ok || bad "g18: Grenze verändert [$(cat "$N") $(rstate)]"
}

TESTS="g1 g2 g3 g5 g6 g7 g8 g9 g10 g11 g12 g13 g14 g15 g16 g17 g18"
for g in $TESTS; do
  (
    T="$B/$g"; Q="$T/qb"; N="$Q/charging_enabled"; DP="$T/display.pid"; D=""
    mkdir -p "$Q" && cp "$SRC/akku_lib.sh" "$SRC/saver_lib.sh" "$SRC/guard.sh" "$T/" || bad "$g: Vorbereitung"
    printf 'sleep 60\n' > "$T/akkuanzeige.sh"
    # Auch ohne Sparstufe nie das echte Android: Der Wächter meldet der App das Ende einer abgestürzten Anzeige
    . "$HERE/fake_android.sh"; fake_android "$T/fa"; SAVER_STATE="$T/saver.state"; CPUFREQ="$T/cpufreq"; export SAVER_STATE CPUFREQ
    fake_cpufreq "$CPUFREQ"; . "$T/akku_lib.sh"; . "$T/saver_lib.sh"
    $g
    beende "$T/guard.sh"         # hart: ein Wächter im sleep würde TERM erst nach dem sleep bearbeiten
    [ -n "$D" ] && { pkill -P "$D" 2>/dev/null; kill -9 "$D" 2>/dev/null; }
    echo "$pass $fail" > "$B/$g.res"
  ) > "$B/$g.out" 2>/dev/null &
done
wait
for g in $TESTS; do
  cat "$B/$g.out"
  if [ -f "$B/$g.res" ]; then read -r p f < "$B/$g.res"; pass=$((pass+p)); fail=$((fail+f)); else bad "$g: abgebrochen"; fi
done
rm -rf "$B"
if [ $fail -eq 0 ]; then echo "PASS $pass"; exit 0; else echo "FAILED $fail, PASS $pass"; exit 1; fi
