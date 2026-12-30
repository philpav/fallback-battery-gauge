#!/system/bin/sh
# Akkuanzeige (Übergangslösung): schätzt den Ladestand aus der echten
# Akkuspannung des PMIC und zeigt ihn als Benachrichtigung. Es schreibt den Ladeschalter (nur für die Ladegrenze) und,
# wenn in der App eingeschaltet, die Sparstufen (saver_lib.sh). Androids Akkuwerte ändert es nie.
# Aufruf als root:  sh akkuanzeige.sh [--once] [--sysroot <pfad>]
DIR="${AKKU_DIR:-/data/local/tmp/akkuanzeige}"
. "$DIR/akku_lib.sh"
SAVER_STATE="${SAVER_STATE:-$DIR/saver.state}"; export SAVER_STATE   # auch für den Wächter
. "$DIR/saver_lib.sh"

INTERVAL="${INTERVAL:-60}"
LOG="${LOG:-$DIR/log.csv}"
PIDF="${PIDF:-$DIR/pid}"
SYS="${AKKU_SYSROOT:-/sys}"; ONCE=0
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
# Prozessor-Obergrenzen der Sparstufen ebenfalls unter dem gewählten /sys (Tests), auch für den Wächter
CPUFREQ="$SYS/devices/system/cpu/cpufreq"; export CPUFREQ
# Einstellungen schreibt die App in ihren gerätegeschützten Speicher (lesbar vor dem ersten Entsperren)
SETTINGS="${AKKU_SETTINGS:-/data/user_de/0/$APP_PKG/files/settings.conf}"
# Diagnose bei "Kabel steckt, aber kein Ladestrom" (v7); wird nur angehängt, übersteht Neustarts
CHLOG="${CHARGING_LOG:-$DIR/charging.log}"
# Benachrichtigungen über die App „Akkuanzeige“ (app in akku_lib.sh): Zahl im Statusleisten-Symbol, Text, Warnungen.
# Nur root darf ihr senden (Signatur-Berechtigung). Vibration und Herunterfahren hängen nicht von ihr ab.
# Protokoll 2: nur Zahlen und Kennungen, die App macht daraus Texte in der eingestellten Sprache.
# Status, Warnungen und Hinweise teilen sich eine Benachrichtigung, es bleibt die letzte. WARNT = in diesem Durchlauf ging schon
# eine Warnung oder ein Hinweis hinaus (siehe saver_update).
notify() {  # <pct, -1 = Fehlmessung> <mv, -1 = Fehlmessung> <cable none|charging|idle|limit> <limit ok|unsupported|failed>
  # still, nicht wegwischbar; limit (v8) sagt der App, ob die Ladegrenze auf diesem Gerät geht. v9: saver ist die geltende
  # Sparstufe, extreme sagt, ob Googles Extrem-Modus hier geht. v11: charger und gentle, nur wenn es dazu etwas zu sagen gibt.
  local st=off
  case $STAGE in 1) st=on ;; 2) st=extreme ;; esac
  GSENT=$GS
  app --es kind status --ei pct "$1" --ei mv "$2" --es cable "$3" --es limit "$4" --es saver $st --es extreme "$XST" \
    ${CHARGER:+--es charger "$CHARGER"} ${GS:+--es gentle "$GS"}
}
warn() {    # <reason low|empty|empty_weak|empty_noshutdown|no_input> <pct> <mv> – mit Ton (Kanal „Warnungen“) und Vibration
  WARNT=1
  app --es kind warn --es reason "$1" --ei pct "$2" --ei mv "$3" ${CHARGER:+--es charger "$CHARGER"} ${GS:+--es gentle "$GS"}
  cmd vibrator_manager synced oneshot 800 >/dev/null 2>&1
}
notice() {  # <reason limit_unsupported|limit_failed|extreme_app_missing> <pct> <mv> – Hinweis mit Ton aus dem Kanal "Warnungen" (v8)
  # Eine eigene Art: die App v7 ignoriert unbekannte Arten, einen unbekannten Grund für warn zeigt sie als "fast leer".
  # Ohne Vibration: mit der App v7 käme sonst eine Vibration ohne jede Meldung (Review 05.12.).
  WARNT=1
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
source_ma() {     # Stromgrenze der Quelle in mA; 0 = unbekannt, oder der Akku ist zu heiß oder zu kalt (dann hält der Ladechip selbst an)
  local v
  v=$(rd "$PS/usb/input_current_limit")
  if [ "$(rd "$PS/battery/health")" = Good ] && is_num "$v"; then echo $(( v / 1000 )); else echo 0; fi
}
start_guard() { setsid sh "$DIR/guard.sh" "$BACKEND" "$QB" "$PIDF" "$RCUR" </dev/null >/dev/null 2>&1 3>&- & }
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
  # Beim Ende (auch durch stop.sh/TERM) weder das Laden angehalten noch eine Sparstufe zurücklassen
  trap 'rm -f "$PIDF" "$PIDF.wake"; [ -n "$IPID" ] && kill "$IPID" 2>/dev/null; limit_reset "$BACKEND" "$QB" "$RCUR"; saver_reset' EXIT
  trap 'exit 0' TERM INT HUP
  limit_reset "$BACKEND" "$QB" || echo "charge limit: could not enable charging"
  saver_reset; [ $? != 1 ] || echo "saver: could not undo everything yet"      # 2: Android speichert die Ausnahmen noch
  [ -f "$LOG" ] || echo "zeit;v_mv;i_ma;iin_ma;online;status;ocv_mv;avg_mv;pct" > "$LOG"
  [ -n "$(pm path "$APP_PKG" 2>/dev/null)" ] || echo "app $APP_PKG missing: no notifications (vibration and shutdown still work)"
fi

HIST=""; RETIRE=0; WARNED20=0; N=0; LOWC=0; PAUSED=0; RFAIL=0; NOSUP=0; NIC=0
# Ladegrenze, v8: LFAIL = der Schalter wirkt nicht oder lässt sich nicht setzen (Grenze für diesen Lauf aus),
# INEFF/PFAIL = Zähler dafür, NOTED = der Hinweis an die App ist für dieses Einschalten schon geschickt
LFAIL=0; INEFF=0; PFAIL=0; NOTED=0
# v11, Schnellladegerät: FAST = es steckt eines, JUMP = die Spannung ist dort gesprungen (gilt bis zum Abstecken oder bis es zwei
# Messungen lang normal lädt, die zählt JC), JW = davor ist schon gewarnt, OLD/OLDON/OLDT = Spannung, Kabel und Zeit der vorigen
# Messung, NOWP = die Ladegrenze hat in dieser Runde angehalten.
# GS = Zustand des ruhigen Ladens (leer = nicht eingerichtet), GSENT = was die App davon weiß, GW = inotifyd beobachtet ihn.
# CHARGER = was die App zum Ladegerät sagen soll: gentle|trouble|alarm, leer = nichts Besonderes. RAWC = Kabelzustand ohne das.
FAST=0; JUMP=0; JC=0; JW=0; OLD=""; OLDON=0; OLDT=0; NOWP=0; GS=""; GSENT=""; GW=0; CHARGER=""; RAWC=none

# --- Sparstufen (v9). STAGE = geltende Stufe 0|1|2, XST = Extrem-Modus auf diesem Gerät ok|unsupported|app_missing.
# L1/L2 = Schwelle 1/2 unterschritten (mit Abstand beim Verlassen), LATCH = am Kabel spürbar geladen, CC/DISC/BAD = Zähler der
# Messrunden, MAN = Extrem von Hand ein. Über einen Neustart hinaus, bis wieder geladen wurde (gesehen oder am Stand erkannt, siehe
# pause_check): HOLD = Pause, der Nutzer hat den Energiesparmodus ausgeschaltet (1 = beide Automatiken warten, 2 = nur die des
# Energiesparmodus), XOFF = Extrem von Hand aus. LOW = tiefster Stand seither, SSET/XSET = Automatik beider Stufen, wie sie im
# letzten Durchlauf eingestellt war. XRUN = Extrem läuft (bestätigt), XBLK = es geht gerade
# nicht (1 Fehler, 2 die eigene App fehlt in Googles Liste). XSEEN = der Modus, den Googles App nach dem Einschalten nennt.
# XNOTE = der Hinweis auf die fehlende App steht an, XNOTED = er ging seit dem letzten Laden oder Wunsch schon hinaus.
# LPSEEN = Androids Energiesparmodus war in dieser Stufe ohne Kabel schon an.
# v10: SMAN = Energiesparmodus von Hand ein. Er gilt bis zum nächsten Laden und wie Androids eigener über einen Neustart hinaus;
# Extrem von Hand endet dagegen mit der Anzeige, weil es Apps pausiert. S1 = Stufe 1 ist gewünscht (Schwelle oder von Hand),
# AUTO = die Automatik verlangt gerade eine Stufe (AW = in diesem Durchlauf, ohne den davor), RL/SRL = Nummer des letzten Wunsches
# zu Extrem/zum Energiesparmodus.
STAGE=0; XST=ok; L1=0; L2=0; LATCH=0; CC=0; DISC=0; BAD=0; MAN=0; XRUN=0; XSEEN=""; XBLK=0; XFAIL=0; XNOTED=0; XN=0
LPSEEN=0; LASTON=0; SPCT=""; IPID=""; WAKE=0; XNOTE=0
HOLD=$(st_get hold); HOLD=${HOLD:-0}; XOFF=$(st_get xoff); XOFF=${XOFF:-0}; RL=$(st_get req); RL=${RL:-0}
S1=0; AUTO=0; AW=0; SRL=$(st_get sreq); SRL=${SRL:-0}; SMAN=0; [ "$(st_get hand)" = 1 ] && SMAN=1
LOW=$(st_get low); is_num "$LOW" || LOW=""; SSET=""; XSET=""

read_settings() {   # Einstellungen der App (jede Runde und nach jedem Weckruf neu, Ungültiges = Standard)
  local c
  c=$(cat "$SETTINGS" 2>/dev/null)      # nur einmal: Die App ersetzt die Datei in einem Schritt, so passen alle Werte zusammen
  CL_ON=$(settings_get "$c" charge_limit_enabled 0 0 1)
  CL_MV=$(settings_get "$c" charge_limit_mv 4300 4000 4400)
  SD_ON=$(settings_get "$c" shutdown_enabled 1 0 1)
  SD_MV=$(settings_get "$c" shutdown_mv "$SHUTDOWN_MV" 3200 3600)
  SV_ON=$(settings_get "$c" saver_enabled 0 0 1)
  SV_PCT=$(settings_get "$c" saver_pct 20 5 50)
  EX_ON=$(settings_get "$c" extreme_enabled 0 0 1)
  EX_PCT=$(settings_get "$c" extreme_pct 10 5 50)
  RQ=$(settings_get "$c" extreme_request 0 0 1)
  RQID=$(settings_get "$c" extreme_request_id 0 0 2147483647)
  SRQ=$(settings_get "$c" saver_request 0 0 1)
  SRQID=$(settings_get "$c" saver_request_id 0 0 2147483647)
  # Fehlt der Schlüssel (ältere App, Daten gelöscht), gilt an: Das schützt, und ausschalten könnte es dann niemand mehr
  GT_ON=$(settings_get "$c" gentle_enabled 1 0 1)
}

gentle_step() {     # Ruhiges Laden: den Schalter der App weitergeben und nachsehen, was das Hilfsskript dazu sagt
  gentle_switch "$GT_ON"; GS=$(gentle_state)
}

charger_now() {     # setzt CHARGER und CABLE: Was soll die App zum Ladegerät sagen?
  CHARGER=""; CABLE=$RAWC
  if [ "$GS" = alarm ]; then CHARGER=alarm
  elif [ $FAST = 1 ]; then
    case "$GS" in
      on|ending) CHARGER=gentle ;;
      *) if [ $NIC -ge 2 ] || { [ $JUMP = 1 ] && [ "$RAWC" != charging ]; }; then CHARGER=trouble; fi ;;
    esac
  fi
  # Angehalten hat die Anzeige dann zwar, "Ladegrenze erreicht" stimmt aber nicht: Geladen ist fast nichts
  case "$CHARGER" in trouble|alarm) [ "$CABLE" != limit ] || CABLE=idle ;; esac
}

saver_count() {     # Zähler, nur in der Messrunde: Ein Weckruf ist keine Messung (zwei schnelle Tipps wären sonst zwei Messungen)
  local was=$LATCH
  if [ $OK != 1 ]; then BAD=$(( BAD + 1 )); return; fi
  BAD=0; SPCT=$PCT
  CC=$(charge_count $CC "$ONLINE" "$ICHG_MA")
  if [ "$ONLINE" != 1 ]; then LATCH=0; DISC=0
  elif [ "$CC" = 2 ]; then LATCH=1; DISC=0
  elif [ $LATCH = 1 ] && [ "$ICHG_MA" -gt 0 ]; then
    DISC=$(( DISC + 1 )); if [ $DISC -ge 5 ]; then LATCH=0; DISC=0; fi
  else DISC=0; fi
  if [ $LATCH = 1 ] && [ $was = 0 ]; then
    # Es wird wieder geladen: alle Ausnahmen enden, und Android soll den Energiesparmodus nicht zurückholen
    MAN=0; XBLK=0; XFAIL=0; XNOTED=0; HOLD=0; XOFF=0; st_del hold; st_del xoff; hand_off
    if [ "$SV_ON" = 1 ] || [ "$EX_ON" = 1 ]; then sticky_clear 0; fi
  fi
}

hand_off() { [ $SMAN = 0 ] || { SMAN=0; st_del hand; }; }      # der Energiesparmodus gilt nicht mehr von Hand

pause_auto() {      # Der Nutzer hat ausgeschaltet: Verlangt die Automatik gerade eine Stufe, wartet sie bis zum nächsten Laden. Sonst
  # bleibt sie scharf: Wer bei 60 % ausschaltet, will bei 40 % trotzdem sparen.
  [ $AUTO = 1 ] || return 1
  HOLD=1; st_put hold 1
}

pause_check() {     # Ist die Pause vorbei, ohne dass Laden zu sehen war? Kabellos oder bei ausgeschaltetem Handy sieht es das Modul nicht, und
  # die Automatik bliebe sonst bis zum übernächsten Laden stumm. Es zählt der Stand: Ohne Kabel stieg er in 154 Stunden nie um mehr als
  # 5 Punkte über sein Tief (13.–29.12.). Von Hand Eingeschaltetes endet nicht so: Im Zweifel wird gespart.
  [ -n "$SPCT" ] || return
  if [ "$HOLD$XOFF" != 00 ]; then
    if [ -z "$LOW" ] || [ "$SPCT" -lt "$LOW" ]; then LOW=$SPCT; st_put low "$LOW"; fi
    if [ "$SPCT" -ge $(( LOW + 20 )) ]; then
      HOLD=0; XOFF=0; st_del hold; st_del xoff; echo "saver: charged from $LOW to $SPCT %, pause is over"
    elif [ "$HOLD" != 0 ] && ! auto_near; then
      HOLD=0; st_del hold; echo "saver: pause is over at $SPCT %"
    fi
  fi
  if [ "$HOLD$XOFF" = 00 ] && [ -n "$LOW" ]; then LOW=""; st_del low; fi
}
auto_near() {       # Exit 1 so weit über allen eingeschalteten Schwellen, dass auch eine laufende Stufe von selbst endet
  { [ "$SV_ON" = 1 ] && [ "$(hyst 1 "$SPCT" "$SV_PCT")" = 1 ]; } || { [ "$EX_ON" = 1 ] && [ "$(hyst 1 "$SPCT" "$EX_PCT")" = 1 ]; }
}

pause_saver_off() { # Die Pause endet für den Energiesparmodus. Galt sie auch dem Extrem-Modus, kommt der nicht ungefragt dazu.
  [ "$HOLD" != 0 ] || return
  [ "$HOLD" = 2 ] || [ $L2 = 0 ] || { XOFF=1; st_put xoff 1; }
  HOLD=0; st_del hold
}

auto_changed() {    # Stellt der Nutzer eine Automatik um, ist für sie die Pause vorbei, und ihr Stand zählt von vorn. Für die andere gilt sie weiter.
  local s="$SV_ON $SV_PCT" x="$EX_ON $EX_PCT"
  if [ "$s" != "${SSET:-$s}" ] && [ "$HOLD" != 0 ]; then pause_saver_off; L1=0; fi
  if [ "$x" != "${XSET:-$x}" ] && [ "$HOLD$XOFF" != 00 ]; then
    XOFF=0; st_del xoff; L2=0
    [ "$HOLD" != 1 ] || { HOLD=2; st_put hold 2; }
  fi
  SSET=$s; XSET=$x
}

hand_request() {    # <usb_online> – ein neuer Wunsch zum Energiesparmodus aus der App
  local new=0
  [ -f "$SETTINGS" ] || hand_off        # App entfernt oder ihr Speicher geleert, siehe saver_request
  [ "$SRQID" != "$SRL" ] || return 0
  req_new "$SRQID" "$SRL" "$(date +%s)" && new=1
  SRL=$SRQID; st_put sreq "$SRL"
  [ $new = 1 ] || return 0
  if [ "$SRQ" = 1 ]; then
    [ "$1" = 1 ] && return 0          # am Kabel lässt Android ihn nicht zu
    SMAN=1; st_put hand 1; pause_saver_off; echo "saver: battery saver requested"
  else
    hand_off; pause_auto; echo "saver: battery saver turned off in the app"
  fi
  # Von nun an gehört Androids Energiesparmodus dem Modul, auch wenn ihn der Nutzer mit Androids Kachel eingeschaltet hatte: Aus
  # heißt aus, und nach dem Laden kommt er nicht zurück. Am Kabel ist er schon aus, aber Android hat ihn sich gemerkt.
  if [ "$(lp_get)" = 1 ] || [ "$(q settings get global low_power_sticky)" = 1 ]; then st_put low_power 1; fi
}

saver_request() {   # <usb_online> – ein neuer Wunsch zum Extrem-Modus aus der App oder der Kachel
  local new=0
  [ -f "$SETTINGS" ] || MAN=0           # App entfernt oder ihr Speicher geleert: Von Hand könnte Extrem niemand mehr beenden
  [ "$RQID" != "$RL" ] || return 0
  req_new "$RQID" "$RL" "$(date +%s)" && new=1
  RL=$RQID; st_put req "$RL"
  [ $new = 1 ] || return 0
  XBLK=0; XFAIL=0; XNOTED=0
  if [ "$RQ" = 1 ]; then
    [ "$1" = 1 ] && return 0          # am Kabel lässt Android den Energiesparmodus nicht zu
    MAN=1; HOLD=0; XOFF=0; st_del hold; st_del xoff
    echo "saver: extreme mode requested"
  else
    MAN=0; XOFF=1; st_put xoff 1; XRUN=0; ex_off 0
    echo "saver: extreme mode turned off by the user"
  fi
}

# Der Energiesparmodus war in dieser Stufe schon an und ist jetzt aus. Das kann mitten in einem Durchlauf geschehen (echtes Android
# 26.12.: zwischen zwei Abfragen ausgeschaltet, eine Runde später war er wieder an). Deshalb schaltet ihn dann niemand wieder ein,
# und auch der Extrem-Modus startet nicht neu, bis saver_user es am Anfang der nächsten Runde geklärt hat.
lp_gone() { [ $LPSEEN = 1 ] && [ "$(lp_get)" = 0 ]; }

saver_user() {      # <usb_online> – hat der Nutzer in Stufe 1 oder 2 selbst etwas umgestellt? Dann gilt das.
  local m
  if [ -z "$(st_get cpu)" ]; then
    # Die Notiz fehlt: Der Wächter hat nach langem Hängen alles zurückgenommen. Das ist kein Wunsch, die Stufe gilt gleich wieder.
    [ "$LPSEEN$XRUN" = 00 ] || echo "saver: undone from outside, applying again"
    LPSEEN=0; XRUN=0; return
  fi
  if [ "$1" = 0 ] && lp_gone; then
    # Android schaltet den Energiesparmodus auch selbst aus, wenn kurz ein Kabel steckte; das ist kein Wunsch des Nutzers
    if ! q dumpsys power | grep -q 'mLastChangedStrReason=Plugged in'; then
      MAN=0; hand_off
      if pause_auto; then echo "saver: battery saver turned off by the user, pausing until charged"
      else echo "saver: battery saver turned off by the user"; fi
    fi
    LPSEEN=0
  fi
  if [ $XRUN = 1 ]; then
    # Eine andere Auswahl in Googles App zählt erst, wenn dort vorher die eigene Umstellung (1) zu sehen war. Sonst hielte das
    # Skript eine veraltete Auskunft für einen Wunsch des Nutzers (25.12.: Extrem endete dadurch nach einer Runde von selbst).
    m=$(fl_mode)
    case "$XSEEN$m" in
      10|12) MAN=0; XOFF=1; st_put xoff 1; echo "saver: extreme mode changed by the user" ;;
      *1) XSEEN=1 ;;
    esac
  fi
}

saver_hint() { [ $XNOTED = 1 ] || { XNOTED=1; XNOTE=1; }; }   # die eigene App fehlt in Googles Liste: einmal darauf hinweisen

saver_extreme() {   # <usb_online> <messrunde 0|1> – Stufe 2 ein- oder weiterführen; setzt STAGE. Am Kabel lässt sie sich nicht einschalten.
  local rc
  if [ $XRUN = 1 ]; then
    XN=$(( XN + 1 ))
    if [ "$1" = $LASTON ] && [ $(( XN % 5 )) != 0 ]; then
      STAGE=2; [ "$2" = 0 ] || exempt_sync                   # Hat Android eine Ausnahme inzwischen neu gesetzt?
      return
    fi
    # Nach einem Kabelwechsel und alle 5 Runden nachsehen, dann auch bei allen Ausnahmen
    if [ "$(fl_state)" = on ]; then STAGE=2; exempt_sync alle; return; fi
    # Gerade eben ausgeschaltet oder in Googles App umgestellt? Das nicht überschreiben, saver_user sieht es in der nächsten Runde
    if lp_gone; then STAGE=2; return; fi
    case "$XSEEN$(fl_mode)" in 10|12) STAGE=2; return ;; esac
    XRUN=0
  fi
  if [ "$1" != 0 ]; then exempt_back; return; fi             # Googles App hat Extrem am Kabel selbst beendet
  ex_on; rc=$?
  if [ $rc = 1 ] && lp_gone; then return; fi                 # währenddessen ausgeschaltet: kein Fehler, ebenfalls saver_user
  case $rc in
    0) STAGE=2; XRUN=1; XN=0; XFAIL=0; XSEEN=$(fl_mode); return ;;
    2) MAN=0
       # Steht die App in der Liste und wurde trotzdem pausiert, hilft auch ein neuer Versuch nicht
       if [ -r "$FL_PREFS" ] && fl_app_listed; then XBLK=1; else XBLK=2; fi
       saver_hint ;;
    *) XFAIL=$(( XFAIL + 1 )); MAN=0; [ $XFAIL -ge 3 ] && XBLK=1; echo "saver: extreme mode did not start" ;;
  esac
  [ $S1 = 1 ] || { brakes_off; STAGE=0; }                    # ohne Extrem gilt Stufe 1 oder gar keine
}

saver_step() {      # <messrunde 0|1> – Einstellungen, Wunsch und Stufe anwenden; setzt STAGE und XST
  local on want auto
  on=$(rd "$PS/usb/online"); [ "$on" = 1 ] || on=0
  [ "$1" = 1 ] && saver_count
  # Abgesteckt: sofort wieder schaltbar. Sonst liefe ein Tipp gleich nach dem Abstecken bis zur nächsten Messung ins Leere.
  [ $on = 1 ] || LATCH=0
  if [ -e "$AKKU_MODDIR/disable" ] || [ -e "$AKKU_MODDIR/remove" ]; then
    MAN=0; hand_off; want=0            # Modul abgeschaltet oder zum Entfernen vorgemerkt: bis zum Neustart keine Stufe mehr
    # Bestätigt Googles App das Ende nicht mehr vor dem Neustart, räumt danach ein Skript auf (hier wieder gelöscht, wenn alles frei ist)
    if saver_dirty && [ ! -e "$SAVER_CLEAN" ]; then cleanup_write "$DIR"; fi
  else
    # Der Paketdienst antwortet kurz nach dem Booten manchmal noch nicht: nach einer Minute und dann alle 30 nachsehen
    if [ $XST = unsupported ] && [ "$1" = 1 ] && [ $(( N % 30 )) = 2 ] && fl_installed; then XST=ok; fi
    if [ $XST != unsupported ]; then
      if fl_app_listed; then
        XST=ok; if [ $XBLK = 2 ] && [ -r "$FL_PREFS" ]; then XBLK=0; XNOTED=0; fi
      else
        XST=app_missing
        if [ $XRUN = 1 ]; then XBLK=2; saver_hint; fi        # in Stufe 2 aus der Liste genommen: Extrem endet in diesem Schritt
      fi
      [ $XBLK = 2 ] && XST=app_missing
    fi
    # Zuerst die Schwellen: Was ein „aus“ des Nutzers bedeutet, hängt davon ab, ob die Automatik gerade etwas verlangt
    auto_changed; auto=$AW
    if [ "$SV_ON" = 1 ] && [ -n "$SPCT" ]; then L1=$(hyst $L1 "$SPCT" "$SV_PCT"); else L1=0; fi
    if [ "$EX_ON" = 1 ] && [ -n "$SPCT" ]; then L2=$(hyst $L2 "$SPCT" "$EX_PCT"); else L2=0; fi
    [ $LATCH = 0 ] || { L1=0; L2=0; auto=0; }
    # Extrem zählt nur mit, wenn es auch liefe
    AW=$L1; if [ $L2 = 1 ] && [ $XST = ok ] && [ $XBLK = 0 ] && [ "$XOFF" != 1 ]; then AW=1; fi
    AUTO=$(( auto | AW ))
    if [ $STAGE = 0 ]; then LPSEEN=0; else saver_user $on; fi
    hand_request $on; saver_request $on
    pause_check                        # auch gleich nach dem Ausschalten: Geht das Handy sofort danach aus, muss der Stand schon notiert sein
    S1=$SMAN; if [ $L1 = 1 ] && [ "$HOLD" = 0 ]; then S1=1; fi
    want=$(saver_want $LATCH $MAN "$HOLD" "$XOFF" $S1 $L2)
    if [ "$want" = 2 ] && { [ $XST = unsupported ] || [ $XBLK != 0 ]; }; then MAN=0; want=$S1; fi
    [ $BAD -ge 5 ] && want=0           # keine Messwerte mehr: weder Laden noch Schwelle erkennbar
  fi
  [ "$want" = 2 ] || XRUN=0
  # In Stufe 1 beendet jede Runde, was von Extrem noch offen ist, auch die Ausnahmen der Apps. In Stufe 0 macht das saver_reset.
  if [ "$want" = 1 ]; then ex_off; fi
  if [ "$want" -ge 1 ]; then
    [ $STAGE = 0 ] && echo "saver: stage $want at ${SPCT:-?} %"
    brakes_on $on $LPSEEN
    STAGE=1
    # Der Wächter läuft, bevor Googles App an der Reihe ist: Sie kann hängen, und dann darf auch ein Absturz nichts offen lassen
    if saver_dirty && ! guard_running "$PIDF.guard"; then start_guard; fi
    if [ $on = 1 ]; then LPSEEN=0; elif [ $LPSEEN = 0 ] && [ "$(lp_get)" = 1 ]; then LPSEEN=1; fi
    [ "$want" = 2 ] && saver_extreme $on "$1"
  elif [ $STAGE != 0 ] || saver_dirty; then
    saver_reset
    case $? in
      0) rm -f "$SAVER_CLEAN"; echo "saver: back to normal at ${SPCT:-?} %" ;;
      1) echo "saver: could not undo everything yet" ;;
    esac                               # 2: Android speichert die Ausnahmen noch, die nächste Runde sieht nach
    STAGE=0; LPSEEN=0
  fi
  # Gemeldet wird, was gilt: Extrem auch dann, wenn das Beenden noch nicht bestätigt ist oder Googles App auf "immer" steht
  if [ "$want" -lt 2 ] && [ -n "$(st_get extreme)" ]; then STAGE=2
  elif [ "$want" = 1 ] && [ $XST != unsupported ] && [ "$(fl_mode)" = 1 ] && [ "$(fl_state)" = on ]; then STAGE=2; fi
  LASTON=$on
}

saver_update() {    # <messrunde 0|1> – Sparschritt; meldet der App sofort, wenn sich etwas geändert hat oder ein Wunsch kam
  local old="$STAGE $XST" rl="$RL $SRL"
  XNOTE=0; saver_step "$1"
  # Eine Warnung aus diesem Durchlauf bleibt bis zur nächsten Messung stehen, außer die App wartet auf die Antwort zu einem Wunsch
  # oder auf den Zustand des ruhigen Ladens
  if [ "$RL $SRL" != "$rl" ] || [ "$GS" != "$GSENT" ] || { [ "$STAGE $XST" != "$old" ] && [ $WARNT = 0 ]; }; then notify "$NPCT" "$NMV" "$CABLE" "$LIM"; fi
  [ $XNOTE = 0 ] || notice extreme_app_missing "$NPCT" "$NMV"
}

wake_start() {      # inotifyd weckt die Schleife, sobald die App die Einstellungen speichert, das Modul abgeschaltet wird oder das
  # Hilfsskript für das ruhige Laden einen neuen Zustand meldet
  local d m="" g=""
  d=${SETTINGS%/*}
  command -v inotifyd >/dev/null 2>&1 && [ -d "$d" ] || return 0
  [ -d "$AKKU_MODDIR" ] && m="$AKKU_MODDIR:n"
  GW=0; if gentle_here; then GW=1; g="$GENTLE_DIR:y"; fi
  rm -f "$PIDF.wake"; mkfifo "$PIDF.wake" 2>/dev/null || return 0
  exec 3<>"$PIDF.wake"
  # shellcheck disable=SC2086  # $m und $g sind leer oder genau ein Pfad ohne Leerzeichen
  inotifyd - "$d:yw" $m $g > "$PIDF.wake" 2>/dev/null 3>&- &
  IPID=$!; WAKE=1
}

wait_round() {      # <sekunden> – bis zur nächsten Messrunde. Ein Weckruf wendet nur Einstellungen, Wunsch und Stufe an.
  local end rest L t n=0
  end=$(( $(date +%s) + $1 ))
  while :; do
    rest=$(( end - $(date +%s) ))
    [ $rest -gt 0 ] || return 0
    [ $rest -gt "$1" ] && { rest=$1; end=$(( $(date +%s) + $1 )); }      # die Uhr wurde zurückgestellt
    if [ $WAKE != 1 ]; then sleep $rest; return 0; fi
    L=""; t=$(date +%s)
    # shellcheck disable=SC3045  # read -t: das Gerät hat mksh
    if read -t $rest L <&3 2>/dev/null; then
      case "$L" in
        # Ein beobachteter Ordner ist weg (Daten der App gelöscht, App neu installiert). Den neuen bemerkt nur ein neues
        # inotifyd, das startet die nächste Runde.
        x*) kill "$IPID" 2>/dev/null; WAKE=0; continue ;;
        *"${SETTINGS##*/}"*|*disable|*remove|*zustand) ;;
        *) continue ;;
      esac
      # shellcheck disable=SC3045
      while read -t 0.3 L <&3 2>/dev/null; do :; done        # ein Speichern löst drei Ereignisse aus
      WARNT=0; read_settings; gentle_step; charger_now
      # Mit Hilfsskript antwortet die Anzeige auf jeden Weckruf: So merkt die App beim Öffnen, ob noch jemand da ist
      [ -z "$GS" ] || GSENT=""
      saver_update 0
    elif [ $(( $(date +%s) - t )) -lt 1 ] && [ $rest -gt 1 ]; then
      n=$(( n + 1 )); [ $n -ge 3 ] && WAKE=2                 # read kehrt sofort zurück: lieber schlafen als im Kreis laufen
    fi
  done
}

if [ $ONCE = 0 ]; then fl_installed || XST=unsupported; fi

while :; do
  N=$(( N + 1 )); WARNT=0
  measure
  if [ $OK = 0 ]; then
    NPCT=-1; NMV=-1; CABLE=none; LINE="reading failed"
  else
    CABLE=$(cable_state "$ONLINE" "$STATUS" "$IIN_MA" "$ICHG_MA")
    # v9: "lädt" nur bei Strom in den Akku; die Lastkorrektur folgt der echten Richtung des Akkustroms
    CHG=0; net_charging "$ONLINE" "$IIN_MA" "$ICHG_MA" && CHG=1
    INTO=0; [ "$ICHG_MA" -lt 0 ] && INTO=1
    OCV=$(ocv_correct $V_MV $I_MA $INTO)
    set -- $HIST $OCV; while [ $# -gt 5 ]; do shift; done; HIST="$*"
    AVG=$(avg "$HIST"); PCT=$(round5 "$(soc_from_mv "$AVG")"); NPCT=$PCT; NMV=$AVG
    LINE="approx. $PCT % · $(fmt_volt $AVG) · $CABLE"
    [ $ONCE = 0 ] && echo "$(date '+%Y-%m-%d %H:%M:%S');$V_MV;$I_MA;$IIN_MA;$ONLINE;$STATUS;$OCV;$AVG;$PCT" >> "$LOG"
  fi

  if [ $ONCE = 1 ]; then echo "$LINE"; exit 0; fi

  # Lebenszeichen für den Wächter, Einstellungen der App (jede Runde neu, Ungültiges = Standard). Der Horcher startet vor dem Lesen:
  # Sonst ginge eine Änderung während der ersten Runde bis zur nächsten Messung verloren.
  : > "$PIDF.hb" 2>/dev/null
  # Das Hilfsskript für das ruhige Laden kann später dazukommen, dann beobachtet ein neues inotifyd auch dessen Ordner.
  if [ $WAKE = 1 ] && [ $GW = 0 ] && gentle_here; then kill "$IPID" 2>/dev/null; WAKE=0; fi
  if [ $WAKE = 0 ] || { [ $WAKE = 1 ] && ! kill -0 "$IPID" 2>/dev/null; }; then WAKE=0; wake_start; fi
  read_settings; gentle_step; NOWP=0

  # Ladegrenze aus: ein gescheiterter Versuch ist vergessen. Beim nächsten Einschalten wird neu versucht und neu hingewiesen.
  if [ "$CL_ON" != 1 ]; then LFAIL=0; PFAIL=0; NOTED=0; NOSUP=0; fi

  # Ladegrenze: der Schalter wird nur angefasst, solange die Grenze an ist oder das Skript angehalten hat. Im Alarm des ruhigen Ladens
  # gehört er dem Hilfsskript: Es hält den Strom auf 0, bis abgesteckt ist (v11).
  if [ "$GS" = alarm ]; then :
  elif [ "$BACKEND" != none ] && { { [ "$CL_ON" = 1 ] && [ $LFAIL = 0 ]; } || [ $PAUSED = 1 ]; }; then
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
          PAUSED=1; NOWP=1; RFAIL=0; PFAIL=0; INEFF=0; echo "charge limit: paused at $OCV"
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
  elif [ "$GS" = stopped ] && [ $OK = 1 ] && [ "$ONLINE" != 1 ] && [ "$BACKEND" != none ] && ! limit_enabled "$BACKEND" "$QB"; then
    # Ladegrenze aus, und das Hilfsskript ist in einem Alarm gestorben: Seine 0 A hebt sonst bis zum Neustart niemand mehr auf (v11)
    limit_release "$BACKEND" "$QB" "$RCUR"; echo "charge limit: switch reset to 1"
  fi
  [ $OK = 1 ] && [ $PAUSED = 1 ] && [ $RFAIL = 0 ] && limit_paused "$BACKEND" "$QB" && CABLE=limit

  # Schnellladegerät (v11): Ist die Spannung dort gesprungen, statt langsam zu steigen (voltage_jump)? Und kommt am Kabel überhaupt etwas
  # im Akku an? Im Alarm zählt das nicht, dann hält das Hilfsskript den Strom an. Fehlmessung: Alles bleibt, wie es war.
  RAWC=$CABLE; NPREV=$NIC
  if [ $OK = 1 ]; then
    T=$(date +%s); X=$(rd "$QB/usb_real_type")
    if [ "$ONLINE" != 1 ]; then FAST=0
    elif fast_charger "$X" "$(kilo "$PS/usb/voltage_now")"; then FAST=1
    else case "$X" in ''|Unknown) ;; *) FAST=0 ;; esac; fi      # fehlt nur die Art, steckt noch dasselbe Netzteil
    if [ $FAST = 0 ]; then JUMP=0; JW=0
    elif [ $JUMP = 1 ]; then
      if [ $CHG = 1 ]; then JC=$(( JC + 1 )); else JC=0; fi
      if [ $JC -ge 2 ]; then JUMP=0; fi
    elif voltage_jump "$OLD" "$OLDON" $(( T - OLDT )) "$OCV" $NOWP "$CL_MV" "$ICHG_MA"; then
      JUMP=1; JC=0; echo "$(date '+%Y-%m-%d %H:%M:%S') fast charger: voltage jumped from $OLD to $OCV, $(charge_diag) gentle=${GS:-none}" >> "$CHLOG"
    fi
    OLD=$OCV; OLDON=$ONLINE; OLDT=$T
    [ "$GS" = alarm ] || NIC=$(noinput_count $NIC "$ONLINE" "$IIN_MA" $PAUSED "$OCV" "$ICHG_MA" "$(source_ma)")
  fi
  charger_now

  LIM=$(limit_state "$BACKEND" $LFAIL)
  notify "$NPCT" "$NMV" "$CABLE" "$LIM"

  # Hinweis (v8): die Ladegrenze ist eingeschaltet, geht auf diesem Gerät aber nicht. Einmal je Einschalten.
  if [ "$CL_ON" = 1 ] && [ "$LIM" != ok ] && [ $NOTED = 0 ]; then
    NOTED=1; notice "limit_$LIM" "$NPCT" "$NMV"
  fi

  # Kabel steckt, aber im Akku kommt nichts an (v7: kein Eingang, v9: auch wenn das Kabel nur das Handy versorgt).
  # Nach 2 Messungen in Folge die Freigabe noch einmal schicken: In der Ladesoftware können noch die 0 A einer Pause stehen,
  # siehe lineage_free. Ab 5 warnen. Beides alle 30 Messungen erneut. Diagnose in charging.log, beim Ende eines gemeldeten
  # Vorfalls eine Abschlusszeile. Nach einem Sprung am Schnellladegerät (v11) sofort warnen, einmal bis zum Abstecken.
  if [ $OK = 1 ] && [ "$CHARGER" = trouble ] && [ $JUMP = 1 ] && [ $JW = 0 ]; then JW=1; warn no_input "$NPCT" "$NMV"; fi
  if [ $OK = 1 ] && [ "$GS" != alarm ]; then
    NWHAT="no input"; [ "$IIN_MA" -ge 50 ] && NWHAT="no current into the battery"
    if [ $(( NIC % 30 )) = 2 ] && [ "$BACKEND" = lineage ] && [ "$CL_ON" = 1 ] && [ $LFAIL = 0 ]; then
      limit_release "$BACKEND" "$QB"
      echo "$(date '+%Y-%m-%d %H:%M:%S') $NWHAT: release sent again, $(charge_diag) ocv=$OCV" >> "$CHLOG"
    fi
    if [ $NIC -ge 5 ] && [ $(( (NIC - 5) % 30 )) = 0 ]; then
      if [ $NIC = 5 ]; then NCASE=$NWHAT; echo "$(date '+%Y-%m-%d %H:%M:%S') $NCASE: $(charge_diag) ocv=$OCV" >> "$CHLOG"; fi
      warn no_input "$PCT" "$AVG"
    fi
    if [ $NIC = 0 ] && [ $NPREV -ge 5 ]; then
      if [ "$ONLINE" != 1 ]; then WHY="cable unplugged"; else WHY="current flows again"; fi
      echo "$(date '+%Y-%m-%d %H:%M:%S') $NCASE ended after $NPREV readings: $WHY" >> "$CHLOG"
    fi
  fi

  # Herunterfahren (Entladetest 29.11.: Android tut es mit diesem Akku nie, das Handy lief bis ~2,8 V).
  # Nach der ungeglätteten OCV (Befund 30.11.: der Durchschnitt kam unter Last zu spät):
  # 1. Durchlauf an/unter der Grenze warnen, 2. in Folge sauber herunterfahren – außer es lädt inzwischen.
  # Ein steckendes Kabel allein zählt nicht als Laden (v9): Liefert es zu wenig, wird gewarnt und heruntergefahren.
  # Eine Fehlmessung dazwischen lässt den Zähler stehen.
  if [ $OK = 1 ]; then LOWC=$(low_count $LOWC $OCV $CHG "$SD_MV"); fi
  if [ $OK = 1 ] && [ $LOWC -ge 1 ] && [ "$SD_ON" != 1 ]; then
    # Herunterfahren in der App ausgeschaltet: nur warnen, einmal und dann alle 10 Durchläufe
    [ $(( LOWC % 10 )) = 1 ] && warn empty_noshutdown "$PCT" "$AVG"
  elif [ $OK = 1 ] && [ $LOWC -ge 2 ]; then
    echo "battery empty: shutting down"
    svc power shutdown >/dev/null 2>&1; exit 0
  elif [ $OK = 1 ] && [ $LOWC = 1 ]; then
    if [ "$ONLINE" = 1 ]; then warn empty_weak "$PCT" "$AVG"; else warn empty "$PCT" "$AVG"; fi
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
    hand_off                           # sonst schaltete ihn jeder spätere Start wieder für ein paar Messungen ein
    cancel
    echo "battery readable again: display stopped"; exit 0
  fi

  # Sparstufen zuletzt: Keiner dieser Systemaufrufe darf das Herunterfahren bei leerem Akku aufhalten
  saver_update 1
  wait_round "$INTERVAL"
done
