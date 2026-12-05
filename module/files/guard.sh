#!/system/bin/sh
# Wächter der Ladegrenze (Totmannschalter): Hat die Anzeige das Laden angehalten und läuft dann nicht mehr,
# gibt er das Laden wieder frei.
#   - Anzeige-Prozess weg (PID-Datei): bei der nächsten Prüfung.
#   - Anzeige hängt: Lebenszeichen bei drei Prüfungen in Folge älter als GUARD_MAX_AGE. Ein einzelnes veraltetes
#     Lebenszeichen reicht nicht: im Tiefschlaf läuft die Uhr weiter, während beide Prozesse schlafen (Review 30.11.).
# Aufruf (startet akkuanzeige.sh beim Anhalten):  setsid sh guard.sh <variante> <Q> <pid-datei der anzeige> [restrict_cur]
#   <variante> lineage | restrict, <Q> der Ordner mit den Ladeschaltern (siehe akku_lib.sh),
#   [restrict_cur] der Wert, den die Variante restrict beim Freigeben zurückschreibt (sonst der Standard des Treibers).
# Lebenszeichen und Wächter-PID hängen an der PID-Datei der Anzeige (<pid>.hb, <pid>.guard): so stören sich
# die Live-Anzeige und Testläufe nicht.
DIR="${AKKU_DIR:-/data/local/tmp/akkuanzeige}"
. "$DIR/akku_lib.sh"
case "${1:-}" in
  */*)  # Aufruf im Format von v7: guard.sh <schalter> <pid-datei>, etwa von einer noch laufenden v7-Anzeige
    Q="${1%/*}"; B=$(limit_backend "$Q"); DPID="${2:-$DIR/pid}"; RCUR="" ;;
  *)
    Q="${2:-/sys/class/qcom-battery}"; B="${1:-$(limit_backend "$Q")}"; DPID="${3:-$DIR/pid}"; RCUR="${4:-}" ;;
esac
# nur die bekannten Varianten; ohne Ladeschalter gibt es nichts zu bewachen
case "$B" in lineage|restrict) ;; *) exit 0 ;; esac
GPID="$DPID.guard"
LOGF="$DIR/guard.log"   # eigene Datei: akkuanzeige.out wird bei jedem Start überschrieben
guard_running "$GPID" && exit 0
echo $$ > "$GPID"
trap 'rm -f "$GPID"' EXIT
trap 'exit 0' TERM INT HUP

release() {  # <grund> – freigeben; misslingt das Schreiben, beim nächsten Durchlauf erneut versuchen
  if limit_release "$B" "$Q" "$RCUR"; then
    echo "$(date '+%Y-%m-%d %H:%M:%S') guard: charging re-enabled ($1)" >> "$LOGF"
    exit 0
  fi
  echo "$(date '+%Y-%m-%d %H:%M:%S') guard: could not re-enable charging ($1)" >> "$LOGF"
}

STALE=0
while :; do
  # nur lesbar freies Laden beendet den Wächter; ein Lesefehler nicht
  limit_enabled "$B" "$Q" && exit 0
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
