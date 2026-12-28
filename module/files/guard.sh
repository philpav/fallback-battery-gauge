#!/system/bin/sh
# Wächter (Totmannschalter) für die Ladegrenze und, seit v9, für die Sparstufen: Hat die Anzeige das Laden angehalten
# oder eine Sparstufe geschaltet und läuft dann nicht mehr, macht er beides rückgängig.
#   - Anzeige-Prozess weg (PID-Datei): bei der nächsten Prüfung.
#   - Anzeige hängt: Ihr Lebenszeichen hat sich bei fünf Prüfungen in Folge nicht erneuert. So lange braucht auch eine Runde
#     nicht, in der Android auf keinen Aufruf antwortet. Wie alt es nach der Uhr ist, zählt nicht: Sie läuft im Standby weiter,
#     während beide Prozesse schlafen (Durchsicht 25.12.: Eine gesunde Anzeige galt dort als hängend).
# Aufruf (startet akkuanzeige.sh):  setsid sh guard.sh <variante> <Q> <pid-datei der anzeige> [restrict_cur]
#   <variante> lineage | restrict | none, <Q> der Ordner mit den Ladeschaltern (siehe akku_lib.sh),
#   [restrict_cur] der Wert, den die Variante restrict beim Freigeben zurückschreibt (sonst der Standard des Treibers).
# Offene Sparstufen stehen in der Zustandsdatei SAVER_STATE (siehe saver_lib.sh), die Anzeige reicht sie als Umgebung weiter.
# Lebenszeichen und Wächter-PID hängen an der PID-Datei der Anzeige (<pid>.hb, <pid>.guard): so stören sich
# die Live-Anzeige und Testläufe nicht.
DIR="${AKKU_DIR:-/data/local/tmp/akkuanzeige}"
. "$DIR/akku_lib.sh"
SAVER_STATE="${SAVER_STATE:-$DIR/saver.state}"
. "$DIR/saver_lib.sh"
case "${1:-}" in
  */*)  # Aufruf im Format von v7: guard.sh <schalter> <pid-datei>, etwa von einer noch laufenden v7-Anzeige
    Q="${1%/*}"; B=$(limit_backend "$Q"); DPID="${2:-$DIR/pid}"; RCUR="" ;;
  *)
    Q="${2:-/sys/class/qcom-battery}"; B="${1:-$(limit_backend "$Q")}"; DPID="${3:-$DIR/pid}"; RCUR="${4:-}" ;;
esac
case "$B" in lineage|restrict|none) ;; *) exit 0 ;; esac
GPID="$DPID.guard"
LOGF="$DIR/guard.log"   # eigene Datei: akkuanzeige.out wird bei jedem Start überschrieben

# Gibt es etwas zu bewachen? Nur lesbar freies Laden zählt als frei; ein Lesefehler nicht.
limit_open() { [ "$B" != none ] && ! limit_enabled "$B" "$Q"; }
limit_open || saver_dirty || exit 0

guard_running "$GPID" && exit 0
echo $$ > "$GPID"
trap 'rm -f "$GPID"' EXIT
trap 'exit 0' TERM INT HUP

note() { echo "$(date '+%Y-%m-%d %H:%M:%S') guard: $1" >> "$LOGF"; }
release() {  # <grund> – Laden freigeben und Sparstufe zurücknehmen; was misslingt, beim nächsten Durchlauf erneut versuchen
  if limit_open; then
    if limit_release "$B" "$Q" "$RCUR"; then note "charging re-enabled ($1)"
    else note "could not re-enable charging ($1)"; fi
  fi
  if saver_dirty; then
    saver_reset
    case $? in
      0) note "power saving undone ($1)" ;;
      1) note "could not undo power saving yet ($1)" ;;
    esac                                 # 2: Android speichert die Ausnahmen der Apps noch, beim nächsten Durchlauf ist es fertig
  fi
  if limit_open || saver_dirty; then return; fi
  # Alles frei. Ohne Anzeige blieben in der App und auf der Kachel sonst die letzte Zahl und die letzte Stufe stehen.
  akku_running "$DPID" || app --es kind cancel
  exit 0
}

STALE=0; HB=""
while :; do
  limit_open || saver_dirty || exit 0
  if ! akku_running "$DPID"; then
    release "display not running"
  else
    H=$(heartbeat "$DPID.hb")
    if [ "$H" = "$HB" ]; then
      STALE=$(( STALE + 1 ))
      [ $STALE -ge "${GUARD_CHECKS:-5}" ] && release "display not responding"
    else STALE=0; HB=$H; fi
  fi
  sleep "${GUARD_INTERVAL:-60}"
done
