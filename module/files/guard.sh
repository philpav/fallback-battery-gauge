#!/system/bin/sh
# Wächter der Ladegrenze (Totmannschalter): Stirbt die Anzeige, während sie das Laden angehalten hat,
# gibt er das Laden nach höchstens GUARD_MAX_AGE Sekunden ohne Lebenszeichen wieder frei.
# Aufruf (startet akkuanzeige.sh beim Anhalten):  setsid sh guard.sh <schalter>
DIR="${AKKU_DIR:-/data/local/tmp/akkuanzeige}"
. "$DIR/akku_lib.sh"
NODE="${1:-/sys/class/qcom-battery/charging_enabled}"
GPID="$DIR/guard.pid"
guard_running "$GPID" && exit 0
echo $$ > "$GPID"
trap 'rm -f "$GPID"' EXIT
trap 'exit 0' TERM INT HUP
while :; do
  [ "$(cat "$NODE" 2>/dev/null)" = 0 ] || exit 0
  if [ "$(heartbeat_age "$DIR/heartbeat")" -gt "${GUARD_MAX_AGE:-180}" ]; then
    charge_set "$NODE" 1
    echo "guard: charging re-enabled (display not running)" >> "$DIR/akkuanzeige.out"
    exit 0
  fi
  sleep "${GUARD_INTERVAL:-60}"
done
