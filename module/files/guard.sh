#!/system/bin/sh
# Wächter der Ladegrenze (Totmannschalter): Hat die Anzeige das Laden angehalten und läuft dann nicht mehr,
# gibt er das Laden wieder frei.
#   - Anzeige-Prozess weg (PID-Datei): bei der nächsten Prüfung.
#   - Anzeige hängt: Lebenszeichen bei drei Prüfungen in Folge älter als GUARD_MAX_AGE. Ein einzelnes veraltetes
#     Lebenszeichen reicht nicht: im Tiefschlaf läuft die Uhr weiter, während beide Prozesse schlafen (Review 30.11.).
# Aufruf (startet akkuanzeige.sh beim Anhalten):  setsid sh guard.sh <schalter> <pid-datei der anzeige>
# Lebenszeichen und Wächter-PID hängen an der PID-Datei der Anzeige (<pid>.hb, <pid>.guard): so stören sich
# die Live-Anzeige und Testläufe nicht.
DIR="${AKKU_DIR:-/data/local/tmp/akkuanzeige}"
. "$DIR/akku_lib.sh"
NODE="${1:-/sys/class/qcom-battery/charging_enabled}"
DPID="${2:-$DIR/pid}"
GPID="$DPID.guard"
LOGF="$DIR/guard.log"   # eigene Datei: akkuanzeige.out wird bei jedem Start überschrieben
guard_running "$GPID" && exit 0
echo $$ > "$GPID"
trap 'rm -f "$GPID"' EXIT
trap 'exit 0' TERM INT HUP

release() {  # <grund> – freigeben; misslingt das Schreiben, beim nächsten Durchlauf erneut versuchen
  if charge_set "$NODE" 1; then
    echo "$(date '+%Y-%m-%d %H:%M:%S') guard: charging re-enabled ($1)" >> "$LOGF"
    exit 0
  fi
  echo "$(date '+%Y-%m-%d %H:%M:%S') guard: could not re-enable charging ($1)" >> "$LOGF"
}

STALE=0
while :; do
  # nur ein ausdrückliches 1 beendet den Wächter; ein Lesefehler nicht
  [ "$(cat "$NODE" 2>/dev/null)" = 1 ] && exit 0
  if ! akku_running "$DPID"; then
    release "display not running"
  elif [ "$(heartbeat_age "$DPID.hb")" -gt "${GUARD_MAX_AGE:-180}" ]; then
    STALE=$(( STALE + 1 ))
    [ $STALE -ge 3 ] && release "display not responding"
  else
    STALE=0
  fi
  sleep "${GUARD_INTERVAL:-60}"
done
