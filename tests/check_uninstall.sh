#!/bin/sh
# Prüfungen für module/uninstall.sh. Läuft am Ende von akku_test.sh mit (CI, Mac und Handy), geht auch allein:
#   sh tests/check_uninstall.sh
# uninstall.sh läuft beim Booten in post-fs-data, bevor Android bereit ist: Es darf dort weder settings noch cmd, content oder
# am aufrufen. Ist noch eine Sparstufe offen, hinterlässt es ein einmaliges Skript, das nach dem Start aufräumt.
M="${MODDIR_TEST:-$(cd "$(dirname "$0")/../module" 2>/dev/null && pwd)}"; HERE="$(cd "$(dirname "$0")" && pwd)"
T="${TMPDIR:-/data/local/tmp}/uninstalltest.$$"; pass=0; fail=0
[ -f "$M/uninstall.sh" ] || { echo "FAIL $M/uninstall.sh fehlt"; exit 1; }
mkdir -p "$T/d" "$T/sys/class/qcom-battery" && cp "$M"/files/*.sh "$T/d/" || { echo "FAIL Vorbereitung"; exit 1; }
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
AKKU_DIR="$T/d"; AKKU_SYSROOT="$T/sys"; AKKU_SERVICED="$T/service.d"; AKKU_MODDIR="$T/mod"; export AKKU_DIR AKKU_SYSROOT AKKU_SERVICED AKKU_MODDIR
GENTLE_DIR="$T/sanft"; export GENTLE_DIR     # nie das echte Hilfsskript für das ruhige Laden (v11)
. "$HERE/fake_android.sh"; fake_android "$T/fa"; fake_cpufreq "$T/sys/devices/system/cpu/cpufreq"
. "$T/d/akku_lib.sh"; SAVER_STATE="$T/d/saver.state"; . "$T/d/saver_lib.sh"
S="$AKKU_SERVICED/fallback-battery-gauge-cleanup.sh"; NODE="$T/sys/class/qcom-battery/charging_enabled"
zustand() { echo "$(sv global.low_power) $(cpu) $(sv system.screen_off_timeout) $(fl)"; }

# a) nichts offen (nur eine Ausnahme steht noch da) -> kein Skript, die Zustandsdatei ist weg, das Laden ist frei
echo 0 > "$NODE"; st_put xoff 1; : > "$FA/calls"; sh "$M/uninstall.sh"
[ -e "$S" ] && bad "a: Skript ohne Anlass angelegt" || ok
[ -e "$SAVER_STATE" ] && bad "a: Zustandsdatei bleibt liegen" || ok
[ "$(cat "$NODE")" = 1 ] && ok || bad "a: Laden nicht freigegeben"
[ -e "$GENTLE_DIR" ] && bad "a: Ordner für das ruhige Laden angelegt" || ok
# a2) ruhiges Laden war aus: Ohne die App könnte es niemand mehr einschalten -> der Schalter ist weg, das Hilfsskript bleibt
mkdir "$GENTLE_DIR"; echo 0 > "$GENTLE_DIR/schalter"; : > "$GENTLE_DIR/sanftladen.sh"; sh "$M/uninstall.sh"
[ "$(ls "$GENTLE_DIR")" = sanftladen.sh ] && ok || bad "a2: [$(ls "$GENTLE_DIR")]"
# b) eine Stufe ist noch offen -> uninstall.sh ruft selbst nichts auf, legt aber genau ein ausführbares Skript an
brakes_on 0; ex_on; [ "$(zustand)" = "1 $CPU_SAVE 30000 on" ] && ok || bad "b: Vorbedingung [$(zustand)]"
: > "$FA/calls"; sh "$M/uninstall.sh"
[ -s "$FA/calls" ] && bad "b: uninstall.sh hat Android-Dienste aufgerufen [$(cat "$FA/calls")]" || ok
[ "$(ls "$AKKU_SERVICED" | wc -l | tr -d ' ')" = 1 ] && [ -x "$S" ] && ok || bad "b: nicht genau ein ausführbares Skript [$(ls -l "$AKKU_SERVICED")]"
sh -n "$S" && ok || bad "b: Skript hat Syntaxfehler"
# c) das Skript geht sofort in den Hintergrund, wartet auf Android und räumt dann alles auf, auch sich selbst
printf '#!/bin/sh\ncat "%s/boot" 2>/dev/null\n' "$FA" > "$FA/bin/getprop"; chmod 755 "$FA/bin/getprop"
CLEANUP_PAUSE=1; export CLEANUP_PAUSE
A=$(date +%s); sh "$S"; [ $(( $(date +%s) - A )) -le 1 ] && ok || bad "c: das Skript hält den Start auf"
sleep 2; [ "$(fl)" = on ] && ok || bad "c: aufgeräumt, bevor Android bereit war"
echo 1 > "$FA/boot"; i=0; while [ $i -lt 10 ] && [ -e "$S" ]; do sleep 1; i=$((i+1)); done
[ "$(zustand)" = "0 $CPU_FREE 60000 off" ] && ok || bad "c: nicht zurückgesetzt [$(zustand)]"
[ -e "$S" ] || [ -e "$SAVER_STATE" ] && bad "c: Skript oder Zustandsdatei bleibt liegen" || ok
fort() { i=0; while [ $i -lt 20 ] && { [ -e "$S" ] || pgrep -f "$S" > /dev/null; }; do pgrep -f "$S" > /dev/null || return 0; sleep 1; i=$((i+1)); done; }
# d) Googles App antwortet nach dem Start nicht -> Notiz und Skript bleiben für den nächsten Start liegen, dann klappt es
CLEANUP_PAUSE=0; brakes_on 0; ex_on; sh "$M/uninstall.sh"; : > "$FA/fl_dead"; sh "$S"; fort
[ -x "$S" ] && [ "$(st_get extreme)" = 0 ] && ok || bad "d: aufgegeben, obwohl noch Apps pausiert sind [$(zustand)]"
rm -f "$FA/fl_dead"; [ -e "$S" ] && sh "$S"; fort; [ "$(zustand)" = "0 $CPU_FREE 60000 off" ] && [ ! -e "$S" ] && ok || bad "d: beim nächsten Start [$(zustand)]"
# e) das Modul ist beim Start wieder aktiv -> es räumt selbst auf, das Skript nimmt der laufenden Anzeige nichts weg und verschwindet
rm -f "$SAVER_STATE"; fake_reset; fake_cpufreq "$FC"; brakes_on 0; ex_on; sh "$M/uninstall.sh"; mkdir -p "$AKKU_MODDIR"; sh "$S"; fort
[ "$(zustand)" = "1 $CPU_SAVE 30000 on" ] && [ ! -e "$S" ] && ok || bad "e: Stufe der laufenden Anzeige zurückgenommen [$(zustand)]"
# f) das Modul ist nur abgeschaltet -> das Skript räumt auf
sh "$M/uninstall.sh"; : > "$AKKU_MODDIR/disable"; sh "$S"; fort
[ "$(zustand)" = "0 $CPU_FREE 60000 off" ] && [ ! -e "$S" ] && ok || bad "f: bei abgeschaltetem Modul [$(zustand)]"
# g) nur noch Ausnahmen von der Akku-Optimierung sind offen (v10), und Android speichert sie erst zwei Sekunden nach der Rückgabe
#    -> das Skript bleibt, bis sie gespeichert sind
fake_reset; fake_exempt com.foo com.foo.bar; echo 1 > "$FA/s/global.low_power"; ex_on; st_del extreme; rm -f "$FA/fl_on"
[ "$(cat "$FA/idle")$(sed 's/=.*//' "$SAVER_STATE")" = exempt ] && ok || bad "g: Vorbedingung [$(cat "$FA/idle")] [$(cat "$SAVER_STATE")]"
echo 2 > "$FA/idle_spaet"; CLEANUP_PAUSE=1; sh "$M/uninstall.sh"; [ -x "$S" ] && ok || bad "g: kein Skript für den nächsten Start"
sh "$S"; fort; [ "$(cat "$FA/idle")" = "com.foo
com.foo.bar" ] && ok || bad "g: Ausnahmen nicht zurückgegeben [$(cat "$FA/idle")]"
grep -q '"com.foo.bar"' "$IDLE_FILE" && [ ! -e "$S" ] && [ ! -e "$SAVER_STATE" ] && ok || bad "g: Skript weg, bevor Android gespeichert hat, oder es bleibt liegen"
rm -rf "$T"
if [ $fail -eq 0 ]; then echo "PASS $pass (uninstall)"; exit 0; else echo "FAILED $fail, PASS $pass"; exit 1; fi
