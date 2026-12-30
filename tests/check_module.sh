#!/system/bin/sh
# Prüfungen für service.sh (Start nach dem Booten). Läuft auf dem Handy als root in einem eigenen Ordner:
#   MODDIR_TEST=<ordner des moduls> sh check_module.sh
M=${MODDIR_TEST:-/data/adb/modules/akkuanzeige}; HERE="$(cd "$(dirname "$0")" && pwd)"
DIR="${TMPDIR:-/data/local/tmp}/modultest.$$"; pass=0; fail=0
[ -f "$M/service.sh" ] || { echo "FAIL: $M/service.sh fehlt"; exit 1; }
mkdir -p "$DIR/conf" "$DIR/mod" || { echo "FAIL Vorbereitung"; exit 1; }
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
export AKKU_DIR="$DIR" AKKU_SYSROOT="$DIR/fake" AKKU_SETTINGS="$DIR/conf/settings.conf" AKKU_MODDIR="$DIR/mod" AKKU_SERVICED="$DIR/service.d" GENTLE_DIR="$DIR/sanft" BOOT_DELAY=0
I="$AKKU_SYSROOT/bus/iio/devices/iio:device0"; mkdir -p "$I" "$AKKU_SYSROOT/class/power_supply/usb" "$AKKU_SYSROOT/class/power_supply/battery" "$AKKU_SYSROOT/class/qcom-battery"
echo 4000000 > "$I/in_voltage_pm8550b_vbat_sns_qbg_input"; echo 300000 > "$I/in_current_pm8550b_ichg_fb_input"; echo -18000 > "$I/in_current_pm8550b_iin_fb_input"
echo 0 > "$AKKU_SYSROOT/class/power_supply/usb/online"; echo Discharging > "$AKKU_SYSROOT/class/power_supply/battery/status"
echo 4200000 > "$AKKU_SYSROOT/class/power_supply/battery/voltage_now"; echo 0 > "$AKKU_SYSROOT/class/qcom-battery/charging_enabled"
. "$HERE/fake_android.sh"; fake_android "$DIR/fa"; fake_cpufreq "$AKKU_SYSROOT/devices/system/cpu/cpufreq"
# Rest von vor dem Neustart: Bremsen und Extrem-Modus noch vermerkt (der Prozessor ist nach dem Booten schon wieder frei)
# shellcheck disable=SC2034  # gelesen in saver_lib.sh
SAVER_STATE="$DIR/saver.state"
. "$M/files/akku_lib.sh"; . "$M/files/saver_lib.sh"; brakes_on 0; ex_on; st_put xoff 1; cpu_set 0
# a) Eine veraltete PID-Datei (PID gehört einem fremden Prozess, hier init) darf den Start nicht verhindern
echo 1 > "$DIR/pid"
sh "$M/service.sh"
# Zweige der Anzeige selbst ($(...)) sehen für pgrep kurz wie eigene Anzeigen aus: nachsehen, bis nur noch eine übrig ist
out=$(cat "$DIR/service.out"); i=0
while n=$(pgrep -f "^sh $DIR/akkuanzeige.sh" | wc -l); [ "$n" != 1 ] && [ $i -lt 30 ]; do sleep 0.3; i=$((i+1)); done
case "$out" in started*) ok ;; *) bad "a: service.out [$out]" ;; esac
[ "$n" = 1 ] && ok || bad "a: $n Anzeigen statt 1"
# b) alle Skripte kommen aus dem Modul, auch die neue Bibliothek
for f in "$M"/files/*.sh; do cmp -s "$f" "$DIR/${f##*/}" && ok || bad "b: ${f##*/} fehlt oder ist veraltet"; done
# c) das Laden ist frei, die Sparstufe zurückgenommen, die Ausnahme „Extrem aus“ gilt weiter
[ "$(cat "$AKKU_SYSROOT/class/qcom-battery/charging_enabled")" = 1 ] && ok || bad "c: Laden nicht freigegeben"
[ "$(sv global.low_power) $(cpu) $(sv system.screen_off_timeout) $(fl)" = "0 $CPU_FREE 60000 off" ] && ok || bad "c: Sparstufe nicht zurückgenommen [$(sv global.low_power) $(cpu) $(sv system.screen_off_timeout) $(fl)]"
[ "$(st_get xoff)" = 1 ] && ok || bad "c: Ausnahme vergessen"
sh "$DIR/stop.sh" >/dev/null 2>&1; beende "$DIR/"; rm -rf "$DIR"
if [ $fail -eq 0 ]; then echo "PASS $pass"; else echo "FAILED $fail, PASS $pass"; exit 1; fi
