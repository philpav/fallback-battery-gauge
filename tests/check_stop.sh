#!/system/bin/sh
# Prüfungen für stop.sh: beendet nur die Akkuanzeige (nie einen fremden Prozess), wartet, bis sie weg ist, und lässt weder
# das Laden angehalten noch eine Sparstufe zurück. Läuft auf dem Handy als root in einem eigenen Ordner:
#   AKKU_DIR=<ordner mit den skripten> sh check_stop.sh
SRC="$(cd "${AKKU_DIR:-/data/local/tmp/akkuanzeige}" && pwd)"
DIR="${TMPDIR:-/data/local/tmp}/stoptest.$$"; pass=0; fail=0
mkdir -p "$DIR/conf" "$DIR/mod" && cp "$SRC"/*.sh "$DIR/" || { echo "FAIL Vorbereitung"; exit 1; }
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
export AKKU_DIR="$DIR" AKKU_SYSROOT="$DIR/fake" AKKU_SETTINGS="$DIR/conf/settings.conf" AKKU_MODDIR="$DIR/mod" AKKU_SERVICED="$DIR/service.d"
I="$AKKU_SYSROOT/bus/iio/devices/iio:device0"; mkdir -p "$I" "$AKKU_SYSROOT/class/power_supply/usb" "$AKKU_SYSROOT/class/power_supply/battery" "$AKKU_SYSROOT/class/qcom-battery"
echo 3680000 > "$I/in_voltage_pm8550b_vbat_sns_qbg_input"; echo 300000 > "$I/in_current_pm8550b_ichg_fb_input"; echo -18000 > "$I/in_current_pm8550b_iin_fb_input"
echo 0 > "$AKKU_SYSROOT/class/power_supply/usb/online"; echo Discharging > "$AKKU_SYSROOT/class/power_supply/battery/status"
echo 4200000 > "$AKKU_SYSROOT/class/power_supply/battery/voltage_now"; echo 1 > "$AKKU_SYSROOT/class/qcom-battery/charging_enabled"
. "$DIR/fake_android.sh"; fake_android "$DIR/fa"; fake_cpufreq "$AKKU_SYSROOT/devices/system/cpu/cpufreq"
# shellcheck disable=SC2034  # gelesen in saver_lib.sh
SAVER_STATE="$DIR/saver.state"
. "$DIR/akku_lib.sh"; . "$DIR/saver_lib.sh"
zustand() { echo "$(sv global.low_power) $(cpu) $(sv system.screen_off_timeout) $(fl)"; }
NORMAL="0 $CPU_FREE 60000 off"; STUFE2="1 $CPU_SAVE 30000 on"

# f) fremde PID in der PID-Datei darf nicht beendet werden
sleep 60 & D=$!; echo $D > "$DIR/pid"
sh "$DIR/stop.sh" >/dev/null 2>&1
kill -0 $D 2>/dev/null && ok || bad "f: stop.sh hat fremden Prozess $D beendet"; kill $D 2>/dev/null
# g) echte Anzeige (Takt 60 s) ist nach stop.sh weg, ohne die laufende Minute abzuwarten; h) eine Sparstufe ist zurückgenommen
printf 'extreme_enabled=1\nextreme_pct=10\n' > "$AKKU_SETTINGS"
sh "$DIR/start.sh" >/dev/null 2>&1; P=$(cat "$DIR/pid"); i=0
while [ $i -lt 50 ] && [ "$(zustand)" != "$STUFE2" ]; do sleep 0.2; i=$((i+1)); done
[ "$(zustand)" = "$STUFE2" ] && ok || bad "h: Vorbedingung, Stufe 2 gilt nicht [$(zustand)]"
W=$(pgrep -P "$P" 2>/dev/null | tr '\n' ' ')
T0=$(date +%s); sh "$DIR/stop.sh" >/dev/null 2>&1; T1=$(date +%s)
kill -0 "$P" 2>/dev/null && { bad "g: Anzeige $P läuft nach stop.sh noch"; kill -9 "$P"; } || ok
[ $(( T1 - T0 )) -le 12 ] && ok || bad "g: stop.sh brauchte $(( T1 - T0 )) s"
[ "$(zustand)" = "$NORMAL" ] && ok || bad "h: Sparstufe nach stop.sh nicht zurückgenommen [$(zustand)]"
# Nur der Wächter darf die Anzeige überleben: Er endet bei seiner nächsten Prüfung, weil nichts mehr offen ist
sleep 0.5; L=""
for x in $W; do c=$(cat "/proc/$x/cmdline" 2>/dev/null | tr '\0' ' '); case "$c" in ''|*guard.sh*) ;; *) L="$L$c; " ;; esac; done
[ -z "$L" ] && ok || bad "g: Kindprozesse übrig: $L"
# h2) die Anzeige steht schon (abgestürzt), in der Zustandsdatei ist noch eine Stufe offen -> stop.sh räumt auf
brakes_on 0; ex_on; [ "$(zustand)" = "$STUFE2" ] && ok || bad "h2: Vorbedingung [$(zustand)]"
sh "$DIR/stop.sh" >/dev/null 2>&1; [ "$(zustand)" = "$NORMAL" ] && ok || bad "h2: nicht zurückgenommen [$(zustand)]"
beende "$DIR/"; rm -rf "$DIR"
if [ $fail -eq 0 ]; then echo "PASS $pass"; else echo "FAILED $fail, PASS $pass"; exit 1; fi
