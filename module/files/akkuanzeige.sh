#!/system/bin/sh
# Akkuanzeige (Übergangslösung): schätzt den Ladestand aus der echten
# Akkuspannung des PMIC und zeigt ihn als Benachrichtigung. Nur lesend.
# Aufruf als root:  sh akkuanzeige.sh [--once] [--sysroot <pfad>]
DIR="${AKKU_DIR:-/data/local/tmp/akkuanzeige}"
. "$DIR/akku_lib.sh"

INTERVAL="${INTERVAL:-60}"
LOG="${LOG:-$DIR/log.csv}"
PIDF="${PIDF:-$DIR/pid}"
SYS=/sys; ONCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --once) ONCE=1 ;;
    --sysroot) shift; SYS=$1 ;;
  esac
  shift
done
IIO="$SYS/bus/iio/devices/iio:device0"
PS="$SYS/class/power_supply"
TAG_STATUS=akku_status; TAG_WARN=akku_warn
# Benachrichtigungen über Termux (termux-api): Aktualisierungen mit --alert-once sind still.
# Der Shell-Kanal (cmd notification) piept bei jeder Aktualisierung und ist nicht stummschaltbar.
TP=/data/data/com.termux/files/usr
TUID=""
TENV="export PREFIX=$TP HOME=/data/data/com.termux/files/home PATH=$TP/bin TMPDIR=$TP/tmp LD_PRELOAD=$TP/lib/libtermux-exec.so;"
termux_up() {  # ohne laufenden Termux-Dienst hängt termux-api
  pidof com.termux >/dev/null 2>&1 && return
  am start-foreground-service -n com.termux/.app.TermuxService >/dev/null 2>&1; sleep 3
}
tx() {      # Termux-Befehl als Termux-App-UID; vor dem Entsperren oder ohne Termux: nichts tun
  termux_ready "$TUID" "$TP/bin" || TUID=$(termux_uid_from "$(pm list packages -U com.termux 2>/dev/null)")
  termux_ready "$TUID" "$TP/bin" || return 1
  termux_up; timeout 15 su "$TUID" -c "$TENV $1" >/dev/null 2>&1
}
notify() {  # <tag> <titel> <text>  – still aktualisierbar, nicht wegwischbar
  tx "termux-notification --id $1 --alert-once --ongoing --title \"$2\" --content \"$3\""
}
warn() {    # <titel> <text>  – neu posten, damit es jedes Mal Ton gibt
  tx "termux-notification-remove $TAG_WARN"
  tx "termux-notification --id $TAG_WARN --title \"$1\" --content \"$2\""
  cmd vibrator_manager synced oneshot 800 >/dev/null 2>&1
}
cancel() { tx "termux-notification-remove $1"; }
rd() { cat "$1" 2>/dev/null; }

measure() {  # setzt OK, V_MV, I_MA, IIN_MA, ONLINE, STATUS, AND_UV
  local v i iin
  v=$(rd "$IIO/in_voltage_pm8550b_vbat_sns_qbg_input")
  i=$(rd "$IIO/in_current_pm8550b_ichg_fb_input")
  iin=$(rd "$IIO/in_current_pm8550b_iin_fb_input")
  ONLINE=$(rd "$PS/usb/online"); STATUS=$(rd "$PS/battery/status"); AND_UV=$(rd "$PS/battery/voltage_now")
  OK=1
  for x in "$v" "$i" "$iin" "$ONLINE"; do is_num "$x" || OK=0; done
  [ $OK = 1 ] || return
  V_MV=$(( v / 1000 )); I_MA=$(( i / 1000 )); [ $I_MA -lt 0 ] && I_MA=$(( -I_MA ))
  IIN_MA=$(( iin / 1000 ))
  plausible $V_MV $I_MA || OK=0
}

if [ $ONCE = 0 ]; then
  if akku_running "$PIDF"; then echo "läuft bereits"; exit 1; fi
  echo $$ > "$PIDF"
  trap 'rm -f "$PIDF"' EXIT
  [ -f "$LOG" ] || echo "zeit;v_mv;i_ma;iin_ma;online;status;ocv_mv;avg_mv;pct" > "$LOG"
fi

HIST=""; RETIRE=0; WARNED20=0; N=0; LOWV=0
while :; do
  N=$(( N + 1 )); NOW=$(date +%H:%M)
  measure
  if [ $OK = 0 ]; then
    TITLE="Akku: Messung fehlgeschlagen"; TEXT="Sensor nicht lesbar · $NOW"
  else
    CABLE=$(cable_state "$ONLINE" "$STATUS" "$IIN_MA")
    CHG=0; [ "$CABLE" = "lädt" ] && CHG=1
    OCV=$(ocv_correct $V_MV $I_MA $CHG)
    set -- $HIST $OCV; while [ $# -gt 5 ]; do shift; done; HIST="$*"
    AVG=$(avg "$HIST"); PCT=$(round5 "$(soc_from_mv "$AVG")")
    TITLE="Akku ca. $PCT % · $(verdict $PCT)"
    TEXT="$(fmt_volt $AVG) · $CABLE · $NOW"
    [ $ONCE = 0 ] && echo "$(date '+%Y-%m-%d %H:%M:%S');$V_MV;$I_MA;$IIN_MA;$ONLINE;$STATUS;$OCV;$AVG;$PCT" >> "$LOG"
  fi

  if [ $ONCE = 1 ]; then echo "$TITLE"; echo "$TEXT"; exit 0; fi
  notify $TAG_STATUS "$TITLE" "$TEXT"

  # Herunterfahren (Entladetest 29.11.: Android tut es mit diesem Akku nie, das Handy lief bis ~2,8 V):
  # ab 3,40 V Warnung, einen Durchlauf später sauber herunterfahren – außer es lädt inzwischen
  if [ $OK = 1 ] && shutdown_due "$AVG" "$CHG"; then
    if [ $LOWV = 1 ]; then
      echo "Akku leer – Handy wird heruntergefahren"
      svc power shutdown >/dev/null 2>&1; exit 0
    fi
    LOWV=1
    warn "Akku leer: Handy fährt in 1 Minute herunter" "Zum Abbrechen Ladegerät anstecken · $(fmt_volt $AVG) · $NOW"
  else
    LOWV=0
  fi

  # Warnungen: einmal beim Unterschreiten von 20 %, unter 10 % alle 10 Durchläufe
  if [ $OK = 1 ] && [ $LOWV = 0 ]; then
    if [ $PCT -lt 20 ] && { [ $WARNED20 = 0 ] || { [ $PCT -lt 10 ] && [ $(( N % 10 )) = 0 ]; }; }; then
      warn "Akku fast leer: ca. $PCT %" "Jetzt laden · $(fmt_volt $AVG) · $NOW"
      WARNED20=1
    fi
    [ $PCT -ge 25 ] && WARNED20=0
  fi

  # Selbstabschaltung: Android meldet wieder dieselbe Spannung wie der PMIC (echte Werte)
  if [ $OK = 1 ] && really_readable "$AND_UV" "$V_MV"; then RETIRE=$(( RETIRE + 1 )); else RETIRE=0; fi
  if [ $RETIRE -ge 3 ]; then
    cancel $TAG_STATUS; cancel $TAG_WARN
    echo "Akku wieder lesbar – Anzeige beendet"; exit 0
  fi
  sleep "$INTERVAL"
done
