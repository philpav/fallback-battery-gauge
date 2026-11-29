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
# Benachrichtigungen über die App „Akkuanzeige“: Zahl im Statusleisten-Symbol, Text, Warnungen.
# Nur root darf ihr senden (Signatur-Berechtigung). Vibration und Herunterfahren hängen nicht von ihr ab.
app() {     # <kind status|warn|cancel> <pct, -1 = unbekannt> <titel> <text> – blockiert höchstens 15 s
  timeout 15 am broadcast -f 0x20 -n "$APP_PKG/.UpdateReceiver" -a "$APP_PKG.UPDATE" \
    --es kind "$1" --ei pct "$2" --es title "$3" --es text "$4" >/dev/null 2>&1
}
notify() { app status "$1" "$2" "$3"; }   # <pct> <titel> <text> – still, nicht wegwischbar
warn() {    # <pct> <titel> <text> – mit Ton (Kanal „Warnungen“) und Vibration
  app warn "$1" "$2" "$3"
  cmd vibrator_manager synced oneshot 800 >/dev/null 2>&1
}
cancel() { app cancel -1 "" ""; }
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
  [ -n "$(pm path "$APP_PKG" 2>/dev/null)" ] || echo "App $APP_PKG fehlt – keine Benachrichtigungen (Vibration und Herunterfahren laufen weiter)"
fi

HIST=""; RETIRE=0; WARNED20=0; N=0; LOWV=0
while :; do
  N=$(( N + 1 )); NOW=$(date +%H:%M)
  measure
  if [ $OK = 0 ]; then
    NPCT=-1; TITLE="Akku: Messung fehlgeschlagen"; TEXT="Sensor nicht lesbar · $NOW"
  else
    CABLE=$(cable_state "$ONLINE" "$STATUS" "$IIN_MA")
    CHG=0; [ "$CABLE" = "lädt" ] && CHG=1
    OCV=$(ocv_correct $V_MV $I_MA $CHG)
    set -- $HIST $OCV; while [ $# -gt 5 ]; do shift; done; HIST="$*"
    AVG=$(avg "$HIST"); PCT=$(round5 "$(soc_from_mv "$AVG")"); NPCT=$PCT
    TITLE="Akku ca. $PCT % · $(verdict $PCT)"
    TEXT="$(fmt_volt $AVG) · $CABLE · $NOW"
    [ $ONCE = 0 ] && echo "$(date '+%Y-%m-%d %H:%M:%S');$V_MV;$I_MA;$IIN_MA;$ONLINE;$STATUS;$OCV;$AVG;$PCT" >> "$LOG"
  fi

  if [ $ONCE = 1 ]; then echo "$TITLE"; echo "$TEXT"; exit 0; fi
  notify "$NPCT" "$TITLE" "$TEXT"

  # Herunterfahren (Entladetest 29.11.: Android tut es mit diesem Akku nie, das Handy lief bis ~2,8 V):
  # ab 3,40 V Warnung, einen Durchlauf später sauber herunterfahren – außer es lädt inzwischen
  if [ $OK = 1 ] && shutdown_due "$AVG" "$CHG"; then
    if [ $LOWV = 1 ]; then
      echo "Akku leer – Handy wird heruntergefahren"
      svc power shutdown >/dev/null 2>&1; exit 0
    fi
    LOWV=1
    warn "$PCT" "Akku leer: Handy fährt in 1 Minute herunter" "Zum Abbrechen Ladegerät anstecken · $(fmt_volt $AVG) · $NOW"
  else
    LOWV=0
  fi

  # Warnungen: einmal beim Unterschreiten von 20 %, unter 10 % alle 10 Durchläufe
  if [ $OK = 1 ] && [ $LOWV = 0 ]; then
    if [ $PCT -lt 20 ] && { [ $WARNED20 = 0 ] || { [ $PCT -lt 10 ] && [ $(( N % 10 )) = 0 ]; }; }; then
      warn "$PCT" "Akku fast leer: ca. $PCT %" "Jetzt laden · $(fmt_volt $AVG) · $NOW"
      WARNED20=1
    fi
    [ $PCT -ge 25 ] && WARNED20=0
  fi

  # Selbstabschaltung: Android meldet wieder dieselbe Spannung wie der PMIC (echte Werte)
  if [ $OK = 1 ] && really_readable "$AND_UV" "$V_MV"; then RETIRE=$(( RETIRE + 1 )); else RETIRE=0; fi
  if [ $RETIRE -ge 3 ]; then
    cancel
    echo "Akku wieder lesbar – Anzeige beendet"; exit 0
  fi
  sleep "$INTERVAL"
done
