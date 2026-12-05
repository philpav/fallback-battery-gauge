#!/system/bin/sh
# Akkuanzeige (Übergangslösung): schätzt den Ladestand aus der echten
# Akkuspannung des PMIC und zeigt ihn als Benachrichtigung. Es schreibt nur den Ladeschalter, und nur für die Ladegrenze.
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
# Ladeschalter in zwei Varianten (siehe akku_lib.sh). Versuch am Gerät 30.11. mit der Variante lineage:
# Anhalten stoppt den Ladestrom, das Handy läuft über USB weiter.
QB="$SYS/class/qcom-battery"
BACKEND=$(limit_backend "$QB")
RCUR=""   # Variante restrict: Wert von restrict_cur vor dem Anhalten, wird beim Freigeben zurückgeschrieben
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
notify() {  # <pct, -1 = Fehlmessung> <mv, -1 = Fehlmessung> <cable none|charging|idle|limit> <limit ok|unsupported|failed>
  # still, nicht wegwischbar; limit (v8) sagt der App, ob die Ladegrenze auf diesem Gerät geht
  app --es kind status --ei pct "$1" --ei mv "$2" --es cable "$3" --es limit "$4"
}
warn() {    # <reason low|empty|empty_noshutdown|no_input> <pct> <mv> – mit Ton (Kanal „Warnungen“) und Vibration
  app --es kind warn --es reason "$1" --ei pct "$2" --ei mv "$3"
  cmd vibrator_manager synced oneshot 800 >/dev/null 2>&1
}
notice() {  # <reason limit_unsupported|limit_failed> <pct> <mv> – Hinweis mit Ton aus dem Kanal "Warnungen" (v8)
  # Eine eigene Art: die App v7 ignoriert unbekannte Arten, einen unbekannten Grund für warn zeigt sie als "fast leer".
  # Ohne Vibration: mit der App v7 käme sonst eine Vibration ohne jede Meldung (Review 05.12.).
  app --es kind notice --es reason "$1" --ei pct "$2" --ei mv "$3"
}
cancel() { app --es kind cancel; }
val() { local v; v=$(rd "$1" | tr ' ' '_'); echo "${v:-?}"; }        # Wert oder "?"
kilo() { local v; v=$(rd "$1"); if is_num "$v"; then echo $(( v / 1000 )); else echo "?"; fi; }
charge_diag() {   # eine Zeile mit allem, was zur Ursache passen könnte (Ladetyp, Eingang, Feuchtigkeit, Zustand)
  echo "usb_type=$(val "$PS/usb/type") real_type=$(val "$SYS/class/qcom-battery/usb_real_type")" \
    "usb_mv=$(kilo "$PS/usb/voltage_now") icl_ma=$(kilo "$PS/usb/input_current_limit")" \
    "moisture=$(val "$SYS/class/qcom-battery/moisture_detection_status") health=$(val "$PS/battery/health")" \
    "status=$(val "$PS/battery/status") switch=$(switch_diag)"
}
switch_diag() {   # Stand des Ladeschalters je Variante
  case "$BACKEND" in
    lineage) val "$QB/charging_enabled" ;;
    restrict) echo "restrict:$(val "$QB/restrict_chg")/$(val "$QB/restrict_cur")" ;;
    *) echo none ;;
  esac
}
start_guard() { setsid sh "$DIR/guard.sh" "$BACKEND" "$QB" "$PIDF" "$RCUR" </dev/null >/dev/null 2>&1 & }
rd() { cat "$1" 2>/dev/null; }

measure() {  # setzt OK, V_MV, I_MA (Betrag), ICHG_MA (mit Vorzeichen, negativ = lädt), IIN_MA, ONLINE, STATUS, AND_UV
  local v i iin
  v=$(rd "$IIO/in_voltage_pm8550b_vbat_sns_qbg_input")
  i=$(rd "$IIO/in_current_pm8550b_ichg_fb_input")
  iin=$(rd "$IIO/in_current_pm8550b_iin_fb_input")
  ONLINE=$(rd "$PS/usb/online"); STATUS=$(rd "$PS/battery/status"); AND_UV=$(rd "$PS/battery/voltage_now")
  OK=1
  for x in "$v" "$i" "$iin" "$ONLINE"; do is_num "$x" || OK=0; done
  [ $OK = 1 ] || return
  V_MV=$(( v / 1000 )); ICHG_MA=$(( i / 1000 )); I_MA=$ICHG_MA; [ $I_MA -lt 0 ] && I_MA=$(( -I_MA ))
  IIN_MA=$(( iin / 1000 ))
  plausible $V_MV $I_MA || OK=0
}

if [ $ONCE = 0 ]; then
  if akku_running "$PIDF"; then echo "already running"; exit 1; fi
  echo $$ > "$PIDF"
  # Beim Ende (auch durch stop.sh/TERM) das Laden nie angehalten zurücklassen
  trap 'rm -f "$PIDF"; limit_reset "$BACKEND" "$QB" "$RCUR"' EXIT
  trap 'exit 0' TERM INT HUP
  limit_reset "$BACKEND" "$QB" || echo "charge limit: could not enable charging"
  [ -f "$LOG" ] || echo "zeit;v_mv;i_ma;iin_ma;online;status;ocv_mv;avg_mv;pct" > "$LOG"
  [ -n "$(pm path "$APP_PKG" 2>/dev/null)" ] || echo "app $APP_PKG missing: no notifications (vibration and shutdown still work)"
fi

HIST=""; RETIRE=0; WARNED20=0; N=0; LOWC=0; PAUSED=0; RFAIL=0; NOSUP=0; NIC=0
# Ladegrenze, v8: LFAIL = der Schalter wirkt nicht oder lässt sich nicht setzen (Grenze für diesen Lauf aus),
# INEFF/PFAIL = Zähler dafür, NOTED = der Hinweis an die App ist für dieses Einschalten schon geschickt
LFAIL=0; INEFF=0; PFAIL=0; NOTED=0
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

  # Ladegrenze aus: ein gescheiterter Versuch ist vergessen. Beim nächsten Einschalten wird neu versucht und neu hingewiesen.
  if [ "$CL_ON" != 1 ]; then LFAIL=0; PFAIL=0; NOTED=0; NOSUP=0; fi

  # Ladegrenze: der Schalter wird nur angefasst, solange die Grenze an ist oder das Skript angehalten hat
  if [ "$BACKEND" != none ] && { { [ "$CL_ON" = 1 ] && [ $LFAIL = 0 ]; } || [ $PAUSED = 1 ]; }; then
    # Als angehalten gilt nur: das Skript hat angehalten UND der Schalter hält an. Hat jemand anderes
    # (etwa der Wächter nach einem Tiefschlaf) freigegeben, gilt das; ein erneutes Anhalten startet wieder einen Wächter.
    if [ $PAUSED = 1 ] && [ $RFAIL = 0 ] && limit_enabled "$BACKEND" "$QB"; then
      PAUSED=0; echo "charge limit: charging was re-enabled from outside"
    fi
    if [ $LFAIL = 1 ]; then ACT=resume        # gescheitert und noch angehalten: nur noch freigeben
    elif [ $OK = 1 ]; then ACT=$(charge_action "$CL_ON" "$CL_MV" "$OCV" "$ONLINE" $PAUSED)
    elif [ $PAUSED = 1 ]; then ACT=resume     # Fehlmessung: lieber laden als blind angehalten bleiben
    else ACT=keep; fi
    case $ACT in
      pause)
        [ "$BACKEND" = restrict ] && RCUR=$(restrict_cur_prev "$QB")
        if limit_pause "$BACKEND" "$QB"; then
          PAUSED=1; RFAIL=0; PFAIL=0; INEFF=0; echo "charge limit: paused at $OCV"
          start_guard
        elif limit_release "$BACKEND" "$QB" "$RCUR"; then
          # nichts halb Gesetztes zurückgelassen; nach 2 Versuchen in Folge gilt der Schalter als unbrauchbar
          PFAIL=$(( PFAIL + 1 ))
          if [ $PFAIL -ge 2 ]; then
            LFAIL=1; echo "charge limit: switch cannot be set, limit disabled"
            echo "$(date '+%Y-%m-%d %H:%M:%S') limit failed: switch cannot be set, $(charge_diag) ocv=$OCV" >> "$CHLOG"
          fi
        else
          # Weder Anhalten noch Freigeben gelingt: der Zustand ist unklar. Sofort aufgeben, als angehalten führen,
          # damit jede Runde weiter freizugeben versucht, und einen Wächter starten (Review 05.12.).
          LFAIL=1; PAUSED=1; RFAIL=1; echo "charge limit: switch cannot be set or released, limit disabled"
          echo "$(date '+%Y-%m-%d %H:%M:%S') limit failed: switch cannot be set or released, $(charge_diag) ocv=$OCV" >> "$CHLOG"
          start_guard
        fi ;;
      resume)
        if limit_release "$BACKEND" "$QB" "$RCUR"; then PAUSED=0; RFAIL=0; echo "charge limit: resumed at ${OCV:-?}"
        else RFAIL=1; echo "charge limit: could not re-enable charging"; fi ;;
      keep)
        # Solange angehalten ist, muss immer ein Wächter laufen
        [ $PAUSED = 1 ] && ! guard_running "$PIDF.guard" && start_guard
        if [ $PAUSED = 1 ]; then
          if ! limit_paused "$BACKEND" "$QB"; then limit_pause "$BACKEND" "$QB"; echo "charge limit: switch reset to 0"; fi
        elif ! limit_enabled "$BACKEND" "$QB"; then
          limit_release "$BACKEND" "$QB" "$RCUR"; echo "charge limit: switch reset to 1"
        elif [ "$BACKEND" = restrict ] && [ "$(rd "$QB/restrict_cur")" = 0 ]; then
          # restrict_cur ließ sich beim Freigeben nicht zurückstellen (der Treiber lehnt Werte über der
          # Thermik-Grenze ab): nachholen, sonst bekäme eine spätere fremde Einschränkung 0 A
          { echo "${RCUR:-$RESTRICT_CUR_DEFAULT}" > "$QB/restrict_cur"; } 2>/dev/null
        fi ;;
    esac
    # Wirkprüfung (v8): angehalten, aber der Akku wird weiter geladen -> der Schalter wirkt auf diesem Gerät nicht.
    # Nur in Durchläufen ohne Schaltvorgang: die Messung im Durchlauf des Anhaltens stammt von davor.
    if [ $OK = 1 ] && [ $PAUSED = 1 ] && [ $ACT = keep ]; then
      INEFF=$(ineffective_count $INEFF "$ICHG_MA")
      if [ $INEFF -ge 2 ]; then
        LFAIL=1; INEFF=0; echo "charge limit: charging did not stop, limit disabled"
        echo "$(date '+%Y-%m-%d %H:%M:%S') limit failed: charging did not stop, ichg_ma=$ICHG_MA $(charge_diag) ocv=$OCV" >> "$CHLOG"
        if limit_release "$BACKEND" "$QB" "$RCUR"; then PAUSED=0; else RFAIL=1; echo "charge limit: could not re-enable charging"; fi
      fi
    fi
  elif [ "$CL_ON" = 1 ] && [ "$BACKEND" = none ] && [ $NOSUP = 0 ]; then
    NOSUP=1; echo "charge limit not supported on this device"
  fi
  [ $OK = 1 ] && [ $PAUSED = 1 ] && [ $RFAIL = 0 ] && limit_paused "$BACKEND" "$QB" && CABLE=limit

  LIM=$(limit_state "$BACKEND" $LFAIL)
  notify "$NPCT" "$NMV" "$CABLE" "$LIM"

  # Hinweis (v8): die Ladegrenze ist eingeschaltet, geht auf diesem Gerät aber nicht. Einmal je Einschalten.
  if [ "$CL_ON" = 1 ] && [ "$LIM" != ok ] && [ $NOTED = 0 ]; then
    NOTED=1; notice "limit_$LIM" "$NPCT" "$NMV"
  fi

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
