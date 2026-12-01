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
# Ladeschalter (1 = laden, 0 = angehalten); Versuch am Gerät 30.11.: 0 stoppt den Ladestrom, das Handy läuft über USB weiter
NODE="$SYS/class/qcom-battery/charging_enabled"
# Einstellungen schreibt die App in ihren gerätegeschützten Speicher (lesbar vor dem ersten Entsperren)
SETTINGS="${AKKU_SETTINGS:-/data/user_de/0/$APP_PKG/files/settings.conf}"
# Diagnose bei "Kabel steckt, aber kein Ladestrom" (v7); wird nur angehängt, übersteht Neustarts
CHLOG="${CHARGING_LOG:-$DIR/charging.log}"
# Benachrichtigungen über die App „Akkuanzeige“: Zahl im Statusleisten-Symbol, Text, Warnungen.
# Nur root darf ihr senden (Signatur-Berechtigung). Vibration und Herunterfahren hängen nicht von ihr ab.
# Protokoll 2: nur Zahlen und Kennungen, die App macht daraus Texte in der eingestellten Sprache.
app() {     # <extras...> – blockiert höchstens 15 s
  timeout 15 am broadcast -f 0x20 -n "$APP_PKG/.UpdateReceiver" -a "$APP_PKG.UPDATE" "$@" >/dev/null 2>&1
}
notify() {  # <pct, -1 = Fehlmessung> <mv, -1 = Fehlmessung> <cable none|charging|idle|limit> – still, nicht wegwischbar
  app --es kind status --ei pct "$1" --ei mv "$2" --es cable "$3"
}
warn() {    # <reason low|empty|empty_noshutdown|no_input> <pct> <mv> – mit Ton (Kanal „Warnungen“) und Vibration
  app --es kind warn --es reason "$1" --ei pct "$2" --ei mv "$3"
  cmd vibrator_manager synced oneshot 800 >/dev/null 2>&1
}
cancel() { app --es kind cancel; }
val() { local v; v=$(rd "$1" | tr ' ' '_'); echo "${v:-?}"; }        # Wert oder "?"
kilo() { local v; v=$(rd "$1"); if is_num "$v"; then echo $(( v / 1000 )); else echo "?"; fi; }
charge_diag() {   # eine Zeile mit allem, was zur Ursache passen könnte (Ladetyp, Eingang, Feuchtigkeit, Zustand)
  echo "usb_type=$(val "$PS/usb/type") real_type=$(val "$SYS/class/qcom-battery/usb_real_type")" \
    "usb_mv=$(kilo "$PS/usb/voltage_now") icl_ma=$(kilo "$PS/usb/input_current_limit")" \
    "moisture=$(val "$SYS/class/qcom-battery/moisture_detection_status") health=$(val "$PS/battery/health")" \
    "status=$(val "$PS/battery/status") switch=$(val "$NODE")"
}
start_guard() { setsid sh "$DIR/guard.sh" "$NODE" "$PIDF" </dev/null >/dev/null 2>&1 & }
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
  if akku_running "$PIDF"; then echo "already running"; exit 1; fi
  echo $$ > "$PIDF"
  # Beim Ende (auch durch stop.sh/TERM) das Laden nie angehalten zurücklassen
  trap 'rm -f "$PIDF"; [ -e "$NODE" ] && charge_set "$NODE" 1' EXIT
  trap 'exit 0' TERM INT HUP
  if [ -e "$NODE" ]; then charge_set "$NODE" 1 || echo "charge limit: could not enable charging"; fi
  [ -f "$LOG" ] || echo "zeit;v_mv;i_ma;iin_ma;online;status;ocv_mv;avg_mv;pct" > "$LOG"
  [ -n "$(pm path "$APP_PKG" 2>/dev/null)" ] || echo "app $APP_PKG missing: no notifications (vibration and shutdown still work)"
fi

HIST=""; RETIRE=0; WARNED20=0; N=0; LOWC=0; PAUSED=0; RFAIL=0; NOSUP=0; NIC=0
while :; do
  N=$(( N + 1 ))
  measure
  if [ $OK = 0 ]; then
    NPCT=-1; NMV=-1; CABLE=none; LINE="reading failed"
  else
    CABLE=$(cable_state "$ONLINE" "$STATUS" "$IIN_MA")
    CHG=0; [ "$CABLE" = charging ] && CHG=1
    OCV=$(ocv_correct $V_MV $I_MA $CHG)
    set -- $HIST $OCV; while [ $# -gt 5 ]; do shift; done; HIST="$*"
    AVG=$(avg "$HIST"); PCT=$(round5 "$(soc_from_mv "$AVG")"); NPCT=$PCT; NMV=$AVG
    LINE="approx. $PCT % · $(fmt_volt $AVG) · $CABLE"
    [ $ONCE = 0 ] && echo "$(date '+%Y-%m-%d %H:%M:%S');$V_MV;$I_MA;$IIN_MA;$ONLINE;$STATUS;$OCV;$AVG;$PCT" >> "$LOG"
  fi

  if [ $ONCE = 1 ]; then echo "$LINE"; exit 0; fi

  # Lebenszeichen für den Wächter, Einstellungen der App (jede Runde neu, Ungültiges = Standard)
  : > "$PIDF.hb" 2>/dev/null
  CL_ON=$(settings_get "$SETTINGS" charge_limit_enabled 0 0 1)
  CL_MV=$(settings_get "$SETTINGS" charge_limit_mv 4300 4000 4400)
  SD_ON=$(settings_get "$SETTINGS" shutdown_enabled 1 0 1)
  SD_MV=$(settings_get "$SETTINGS" shutdown_mv "$SHUTDOWN_MV" 3200 3600)

  # Ladegrenze: der Schalter wird nur angefasst, solange die Grenze an ist oder das Skript angehalten hat
  if [ -e "$NODE" ] && { [ "$CL_ON" = 1 ] || [ $PAUSED = 1 ]; }; then
    # Als angehalten gilt nur: das Skript hat angehalten UND der Schalter steht auf 0. Hat jemand anderes
    # (etwa der Wächter nach einem Tiefschlaf) freigegeben, gilt das; ein erneutes Anhalten startet wieder einen Wächter.
    if [ $PAUSED = 1 ] && [ $RFAIL = 0 ] && [ "$(rd "$NODE")" = 1 ]; then
      PAUSED=0; echo "charge limit: charging was re-enabled from outside"
    fi
    if [ $OK = 1 ]; then ACT=$(charge_action "$CL_ON" "$CL_MV" "$OCV" "$ONLINE" $PAUSED)
    elif [ $PAUSED = 1 ]; then ACT=resume   # Fehlmessung: lieber laden als blind angehalten bleiben
    else ACT=keep; fi
    case $ACT in
      pause)
        if charge_set "$NODE" 0; then
          PAUSED=1; RFAIL=0; echo "charge limit: paused at $OCV"
          start_guard
        fi ;;
      resume)
        if charge_set "$NODE" 1; then PAUSED=0; RFAIL=0; echo "charge limit: resumed at ${OCV:-?}"
        else RFAIL=1; echo "charge limit: could not re-enable charging"; fi ;;
      keep)
        # Solange angehalten ist, muss immer ein Wächter laufen
        [ $PAUSED = 1 ] && ! guard_running "$PIDF.guard" && start_guard
        WANT=1; [ $PAUSED = 1 ] && WANT=0
        if [ "$(rd "$NODE")" != $WANT ]; then charge_set "$NODE" $WANT; echo "charge limit: switch reset to $WANT"; fi ;;
    esac
  elif [ "$CL_ON" = 1 ] && [ $NOSUP = 0 ]; then
    NOSUP=1; echo "charge limit not supported on this device"
  fi
  [ $OK = 1 ] && [ $PAUSED = 1 ] && [ $RFAIL = 0 ] && [ "$(rd "$NODE")" = 0 ] && CABLE=limit

  notify "$NPCT" "$NMV" "$CABLE"

  # Kabel steckt, aber es fließt kein Strom (v7): ab 5 Messungen in Folge warnen, dann alle 30 erneut.
  # Diagnose einmal je Vorfall in charging.log, beim Ende eine Abschlusszeile. Fehlmessung: Zähler bleibt.
  if [ $OK = 1 ]; then
    NPREV=$NIC
    NIC=$(noinput_count $NIC "$ONLINE" "$IIN_MA" $PAUSED "$OCV")
    if [ $NIC -ge 5 ] && [ $(( (NIC - 5) % 30 )) = 0 ]; then
      [ $NIC = 5 ] && echo "$(date '+%Y-%m-%d %H:%M:%S') no input: $(charge_diag) ocv=$OCV" >> "$CHLOG"
      warn no_input "$PCT" "$AVG"
    fi
    if [ $NIC = 0 ] && [ $NPREV -ge 5 ]; then
      if [ "$ONLINE" != 1 ]; then WHY="cable unplugged"; else WHY="current flows again"; fi
      echo "$(date '+%Y-%m-%d %H:%M:%S') no input ended after $NPREV readings: $WHY" >> "$CHLOG"
    fi
  fi

  # Herunterfahren (Entladetest 29.11.: Android tut es mit diesem Akku nie, das Handy lief bis ~2,8 V).
  # Nach der ungeglätteten OCV (Befund 30.11.: der Durchschnitt kam unter Last zu spät):
  # 1. Durchlauf an/unter der Grenze warnen, 2. in Folge sauber herunterfahren – außer es lädt inzwischen.
  # Eine Fehlmessung dazwischen lässt den Zähler stehen.
  if [ $OK = 1 ]; then LOWC=$(low_count $LOWC $OCV $CHG "$SD_MV"); fi
  if [ $OK = 1 ] && [ $LOWC -ge 1 ] && [ "$SD_ON" != 1 ]; then
    # Herunterfahren in der App ausgeschaltet: nur warnen, einmal und dann alle 10 Durchläufe
    [ $(( LOWC % 10 )) = 1 ] && warn empty_noshutdown "$PCT" "$AVG"
  elif [ $OK = 1 ] && [ $LOWC -ge 2 ]; then
    echo "battery empty: shutting down"
    svc power shutdown >/dev/null 2>&1; exit 0
  elif [ $OK = 1 ] && [ $LOWC = 1 ]; then
    warn empty "$PCT" "$AVG"
  fi

  # Warnungen: einmal beim Unterschreiten von 20 %, unter 10 % alle 10 Durchläufe
  if [ $OK = 1 ] && [ $LOWC = 0 ]; then
    if [ $PCT -lt 20 ] && { [ $WARNED20 = 0 ] || { [ $PCT -lt 10 ] && [ $(( N % 10 )) = 0 ]; }; }; then
      warn low "$PCT" "$AVG"
      WARNED20=1
    fi
    [ $PCT -ge 25 ] && WARNED20=0
  fi

  # Selbstabschaltung: Android meldet wieder dieselbe Spannung wie der PMIC (echte Werte)
  if [ $OK = 1 ] && really_readable "$AND_UV" "$V_MV"; then RETIRE=$(( RETIRE + 1 )); else RETIRE=0; fi
  if [ $RETIRE -ge 3 ]; then
    cancel
    echo "battery readable again: display stopped"; exit 0
  fi
  sleep "$INTERVAL"
done
