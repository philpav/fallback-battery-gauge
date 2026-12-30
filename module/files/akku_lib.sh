# shellcheck shell=sh
# Rechenlogik der Akkuanzeige (mksh/toybox, nur Ganzzahlen).
# Spannungen in mV, Ströme in mA, Ladestand in %.

# Spannungstabelle mV:% (absteigend), dazwischen linear, außerhalb begrenzt.
# Aus dem Entladetest 29.11.: voll (00:09) bis 3,40 V (17:55) = 4556 mAh; 0 % = Abschaltgrenze.
AKKU_TABLE="${AKKU_TABLE:-4470:100 4300:90 4180:80 4075:70 3930:60 3870:50 3820:40 3780:30 3740:20 3685:10 3655:5 3590:2 3400:0}"
# Android fährt mit diesem Akku nie selbst herunter (Entladetest: hart aus bei ~2,8 V).
# Unter 3,40 V stecken nur noch ~2 % (~10 min).
SHUTDOWN_MV="${SHUTDOWN_MV:-3400}"
# Die App „Akkuanzeige“ zeigt die Schätzung (Zahl in der Statusleiste); sie ersetzt seit v5 Termux.
APP_PKG=io.github.philpav.fallbackbatterygauge
# Innenwiderstand in Milliohm: aus Lastsprüngen im Probelauf 28.11. (2,5-A-Sprünge: 43 mOhm, Anstecken: 51 mOhm).
R_MOHM="${R_MOHM:-45}"

app() {           # <extras...> – Nachricht an die App, blockiert höchstens 15 s
  timeout 15 am broadcast -f 0x20 -n "$APP_PKG/.UpdateReceiver" -a "$APP_PKG.UPDATE" "$@" >/dev/null 2>&1
}

is_num() {
  local n
  case "$1" in -*) n=${1#-} ;; *) n=$1 ;; esac
  case "$n" in ''|*[!0-9]*) return 1 ;; esac
  return 0
}

ocv_correct() {   # <mv> <ma> <laden 0|1>
  local drop=$(( $2 * R_MOHM / 1000 ))
  if [ "$3" = 1 ]; then echo $(( $1 - drop )); else echo $(( $1 + drop )); fi
}

soc_from_mv() {   # <mv>
  local mv=$1 e v p pv="" pp=""
  for e in $AKKU_TABLE; do
    v=${e%%:*}; p=${e##*:}
    if [ "$mv" -ge "$v" ]; then
      if [ -z "$pv" ]; then echo "$p"; else echo $(( p + (mv - v) * (pp - p) / (pv - v) )); fi
      return
    fi
    pv=$v; pp=$p
  done
  echo 0
}

round5() { echo $(( ($1 + 2) / 5 * 5 )); }

avg() {           # "<wert> <wert> ..."
  local s=0 n=0 x
  for x in $1; do s=$(( s + x )); n=$(( n + 1 )); done
  [ $n -gt 0 ] && echo $(( s / n ))
}

net_charging() {  # <usb_online> <iin_ma> <ichg_ma> – Exit 0 nur, wenn netto Strom in den Akku fließt (ichg negativ)
  # Befund 20.12.: Am 0,45-A-Anschluss galt das Handy als "lädt", brauchte aber mehr, als hereinkam. Das
  # Herunterfahren blieb deshalb aus, und der Akku fiel am Kabel bis auf 2,65 V.
  [ "$1" = 1 ] && [ "$2" -gt 100 ] && [ "$3" -le -50 ]
}

cable_state() {   # <usb_online> <status> <iin_ma> [ichg_ma] -> none | charging | idle (Kennung für Protokoll 2)
  # mit ichg_ma (v9): "charging" nur, wenn netto geladen wird
  if [ "$1" != 1 ]; then echo none
  elif [ "$2" = Charging ] && [ "$3" -gt 100 ] && { [ -z "${4:-}" ] || net_charging "$1" "$3" "$4"; }; then echo charging
  else echo idle; fi
}

fmt_volt() {      # <mv> -> "4.02 V" (nur für --once; die App formatiert selbst)
  local c=$(( ($1 + 5) / 10 ))
  echo "$(( c / 100 )).$(printf '%02d' $(( c % 100 ))) V"
}

pid_is() {        # <pid> <name> – Exit 0 nur, wenn die PID ein Prozess mit <name> in der Kommandozeile ist
  is_num "$1" || return 1
  if [ -r "/proc/$1/cmdline" ]; then grep -q "$2" "/proc/$1/cmdline" 2>/dev/null
  else ps -p "$1" -o command= 2>/dev/null | grep -q "$2"; fi
}

proc_is() {       # <pid-datei> <name> – dasselbe für die PID in einer Datei
  pid_is "$(cat "$1" 2>/dev/null)" "$2"
}

akku_running() {  # <pid-datei> – Exit 0 nur, wenn die PID darin wirklich die Akkuanzeige ist
  proc_is "$1" "akkuanzeige.sh"
}

plausible() {     # <mv> <ma> – physikalisch mögliche Messung? (sonst als Fehlmessung behandeln)
  [ "$1" -ge 2500 ] && [ "$1" -le 4700 ] && [ "$2" -lt 10000 ]
}

agrees() {        # <android voltage_now µV> <pmic mV> – meldet Android wieder echte Werte?
  is_num "$1" || return 1
  local d=$(( $1 / 1000 - $2 ))
  [ $d -lt 0 ] && d=$(( -d ))
  [ $d -lt 100 ]
}

really_readable() {  # <android voltage_now µV> <pmic mV> – Akku wieder lesbar: nicht der feste
  # Ersatzwert 4200 mV (in dessen Nähe die echte Spannung beim Entladen liegt) UND gleiche Spannung
  [ "$1" != 4200000 ] && agrees "$1" "$2"
}

low_count() {     # <bisher> <ocv mV, ungeglättet> <lädt netto 0|1> <grenze mV> -> Durchläufe in Folge an/unter der Grenze
  # Befund 30.11.: der 5-Minuten-Durchschnitt reagierte unter Last 2-3 Minuten zu spät. 1 = warnen, 2 = herunterfahren.
  if [ "$3" = 1 ] || [ "$2" -gt "$4" ]; then echo 0; else echo $(( $1 + 1 )); fi
}

# --- Einstellungen der App und Ladegrenze (v6) ---

# Bekommt den Inhalt der Datei, nicht die Datei: Wer mehrere Werte braucht, liest nur einmal. Sonst stammen sie aus zwei Fassungen,
# wenn die App gerade speichert (26.12.: Der Wunsch war noch der alte, seine Nummer schon die neue, aus "ein" wurde "aus").
settings_get() {  # <inhalt> <schlüssel> <standard> <min> <max> – Ungültiges oder Fehlendes gilt als Standard, die letzte Zeile zählt
  local nl v
  nl='
'
  case "$nl$1" in *"$nl$2="*) v="$nl$1"; v=${v##*"$nl$2="}; v=${v%%"$nl"*} ;; *) v="" ;; esac
  # nur kanonische Zahlen: "01"/"00" (Text-Vergleich) und "04300" (oktal in dash/bash) gelten als ungültig
  case "$v" in ''|*[!0-9]*|0?*) echo "$3"; return ;; esac
  if [ "$v" -lt "$4" ] || [ "$v" -gt "$5" ]; then echo "$3"; else echo "$v"; fi
}

charge_action() { # <an 0|1> <grenze mV> <ocv mV> <kabel 0|1> <angehalten 0|1> -> pause | resume | keep
  # Anhalten ab der Grenze, weiterladen 100 mV darunter. Kabel ab, Grenze aus oder OCV < 3700 geben immer frei.
  if [ "$5" = 1 ]; then
    if [ "$1" != 1 ] || [ "$4" != 1 ] || [ "$3" -lt 3700 ]; then echo resume; return; fi
    if [ "$3" -le $(( $2 - 100 )) ]; then echo resume; else echo keep; fi
  elif [ "$1" = 1 ] && [ "$4" = 1 ] && [ "$3" -ge 3700 ] && [ "$3" -ge "$2" ]; then echo pause
  else echo keep; fi
}

charge_put() {    # <schalter> <0|1> – nur schreiben; Exit 0, wenn der Treiber es annimmt
  { echo "$2" > "$1"; } 2>/dev/null || return 1
}

charge_set() {    # <schalter> <0|1> – schreiben und zurücklesen; Exit 0 nur, wenn beides gelingt
  charge_put "$1" "$2" && [ "$(cat "$1" 2>/dev/null)" = "$2" ]
}

lineage_free() {  # <Q> – das Laden über LineageOS' Schalter freigeben
  # Zweimal: Der Treiber schickt den Strom an die Ladesoftware, bevor er seine eigene Sperre aufhebt. Die erste 1 nach einer 0
  # setzt dort deshalb noch einmal 0 A, obwohl der Schalter danach 1 liest. Erst die zweite 1 gibt wirklich frei
  # (Befund 27.12.: Nach der Pause bei 90 % kam am Mac kein Strom mehr im Akku an, auch nicht nach neuem Anstecken).
  # Danach zählt, ob Strom fließen darf, nicht der Schalter: Das Hilfsskript für das ruhige Laden begrenzt ihn womöglich gleich wieder.
  charge_put "$1/charging_enabled" 1 && charge_put "$1/charging_enabled" 1 && limit_enabled lineage "$1"
}

# --- Ladeschalter in zwei Varianten (v8). <Q> ist der Ordner .../class/qcom-battery ---
# lineage:  <Q>/charging_enabled, eine Ergänzung von LineageOS im Ladetreiber: 0 hält an, 1 gibt frei.
# restrict: <Q>/restrict_chg und <Q>/restrict_cur, die es auch in Motorolas Stock-Kernel gibt.
#           Angehalten = restrict_chg 1 und restrict_cur 0. Das ist dieselbe Firmware-Funktion (Ladestrom 0),
#           die der LineageOS-Schalter intern benutzt.
# none:     keiner von beiden, die Ladegrenze ist auf diesem Gerät nicht verfügbar.
RESTRICT_CUR_DEFAULT="${RESTRICT_CUR_DEFAULT:-1000000}"   # Standard des Treibers in µA (DEFAULT_RESTRICT_FCC_UA)

limit_backend() { # <Q> -> lineage | restrict | none
  if [ -e "$1/charging_enabled" ]; then echo lineage
  elif [ -e "$1/restrict_chg" ] && [ -e "$1/restrict_cur" ]; then echo restrict
  else echo none; fi
}

capped() {        # <Q> – Exit 0, wenn der Ladestrom begrenzt ist, aber fließen darf
  # Beide Varianten benutzen dieselbe Einschränkung. LineageOS' Schalter liest auch dabei 0, angehalten ist das Laden aber nur bei
  # 0 A (Test 30.12.: 2,9 A bei einer Grenze von 3 A, während der Schalter 0 zeigte).
  local c
  [ "$(cat "$1/restrict_chg" 2>/dev/null)" = 1 ] || return 1
  c=$(cat "$1/restrict_cur" 2>/dev/null)
  is_num "$c" && [ "$c" -gt 0 ]
}

limit_paused() {  # <variante> <Q> – Exit 0 nur, wenn der Schalter das Laden anhält (ein Lesefehler zählt nicht)
  case "$1" in
    lineage)  [ "$(cat "$2/charging_enabled" 2>/dev/null)" = 0 ] && ! capped "$2" ;;
    restrict) [ "$(cat "$2/restrict_chg" 2>/dev/null)" = 1 ] && [ "$(cat "$2/restrict_cur" 2>/dev/null)" = 0 ] ;;
    *) return 1 ;;
  esac
}

limit_enabled() { # <variante> <Q> – Exit 0 nur bei lesbar freiem Laden (ein Lesefehler zählt nicht), auch mit begrenztem Strom
  case "$1" in
    lineage)  [ "$(cat "$2/charging_enabled" 2>/dev/null)" = 1 ] || capped "$2" ;;
    restrict) [ "$(cat "$2/restrict_chg" 2>/dev/null)" = 0 ] || capped "$2" ;;
    *) return 1 ;;
  esac
}

limit_pause() {   # <variante> <Q> – Exit 0 nur, wenn das Laden danach angehalten ist
  case "$1" in
    lineage)  charge_set "$2/charging_enabled" 0 ;;
    restrict)
      { echo 0 > "$2/restrict_cur"; } 2>/dev/null
      { echo 1 > "$2/restrict_chg"; } 2>/dev/null
      limit_paused restrict "$2" ;;
    *) return 1 ;;
  esac
}

limit_release() { # <variante> <Q> [restrict_cur µA] – Exit 0 nur, wenn das Laden danach frei ist
  case "$1" in
    lineage)  lineage_free "$2" ;;
    restrict)
      { echo 0 > "$2/restrict_chg"; } 2>/dev/null
      # Der Treiber lehnt Werte über der Thermik-Grenze ab; dann bleibt restrict_cur stehen, das Laden ist trotzdem frei.
      { echo "${3:-$RESTRICT_CUR_DEFAULT}" > "$2/restrict_cur"; } 2>/dev/null
      limit_enabled restrict "$2" ;;
    *) return 1 ;;
  esac
}

limit_reset() {   # <variante> <Q> [restrict_cur µA] – beim Start, am Ende, in stop.sh und beim Booten
  case "$1" in
    lineage)  lineage_free "$2" ;;
    # Die Stock-Schalter gehören dem ROM: nur anfassen, wenn der Zustand "angehalten" wirklich vorliegt
    restrict) if limit_paused restrict "$2"; then limit_release restrict "$2" "$3"; fi ;;
    *) return 0 ;;
  esac
}

restrict_cur_prev() { # <Q> -> Wert von restrict_cur vor dem Anhalten, wenn er über 0 liegt, sonst der Standard
  local v
  v=$(cat "$1/restrict_cur" 2>/dev/null)
  if is_num "$v" && [ "$v" -gt 0 ]; then echo "$v"; else echo "$RESTRICT_CUR_DEFAULT"; fi
}

ineffective_count() { # <bisher> <akkustrom mA, negativ = lädt> -> Messungen in Folge mit mehr als 200 mA Ladestrom
  # Wirkprüfung (v8): Hat das Skript angehalten und der Akku wird trotzdem weiter geladen, wirkt der Schalter nicht.
  if [ "$2" -lt -200 ]; then echo $(( $1 + 1 )); else echo 0; fi
}

limit_state() {   # <variante> <fehlgeschlagen 0|1> -> ok | unsupported | failed (Gerätezustand für die App)
  if [ "$1" = none ]; then echo unsupported
  elif [ "$2" = 1 ]; then echo failed
  else echo ok; fi
}

guard_running() { # <pid-datei> – Exit 0 nur, wenn die PID darin wirklich der Wächter ist
  proc_is "$1" "guard.sh"
}

heartbeat() {     # <datei> -> Zeitpunkt der letzten Änderung, "none", wenn sie fehlt. Nur mit dem vorigen vergleichen, nie das
  # Alter ausrechnen: Im Standby läuft die Uhr weiter, während alle Skripte schlafen.
  stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo none
}

noinput_count() { # <bisher> <kabel 0|1> <eingang mA> <angehalten 0|1> <ocv mV> [<akkustrom mA> <grenze der quelle mA>]
  #                  -> Messungen in Folge, in denen trotz Kabel nichts im Akku ankommt
  # v7, Befund 01.12.: Kabel erkannt, Android meldete "Charging", aber 72 min floss kein Strom (bei 3,73 V).
  # v9, Befund 27.12.: Das Kabel versorgt das Handy, der Akku (negativ = lädt) bekommt nichts, obwohl die Quelle mehr als das
  # Doppelte liefern dürfte. Ab der Hälfte braucht das Handy den Strom selbst. Grenze 0 = unbekannt, zählt nicht.
  # Zählt nicht: Ladegrenze hat angehalten, oder Akku ab 4,20 V – dann verweigert der Ladechip mit diesem Akku
  # oft selbst ("Over voltage", 28.11.), das ist normal und kein Fall für "Kabel neu anstecken".
  local leer=0
  if [ "$3" -lt 50 ]; then leer=1
  elif [ "${7:-0}" -gt 0 ] && [ "$3" -lt $(( ${7:-0} / 2 )) ] && [ "$6" -gt -50 ]; then leer=1; fi
  if [ "$2" = 1 ] && [ $leer = 1 ] && [ "$4" != 1 ] && [ "$5" -lt 4200 ]; then echo $(( $1 + 1 )); else echo 0; fi
}

# --- Schnellladegerät und ruhiges Laden (v11) ---

fast_charger() {  # <usb_real_type> <kabelspannung mV> – Exit 0 an einem Schnellladegerät
  case "$1" in PD_PPS|HVDCP*) return 0 ;; esac
  is_num "$2" && [ "$2" -gt 6000 ]
}

voltage_jump() {  # <ocv vorher, leer = keine> <kabel vorher 0|1> <sekunden seither> <ocv> <gerade angehalten 0|1> <grenze mV> [<akkustrom mA>]
  # Exit 0, wenn die Spannung an einem Schnellladegerät gesprungen ist, statt langsam zu steigen. Kann das Handy den Akku nicht
  # auslesen, rechnet die Ladesoftware mit festen 4,2 V. Ihre Ladepumpe drückt ihn dann kurz auf bis zu 4,54 V, geladen ist fast nichts
  # (14.12. +265 mV, 30.12. +548 mV, die Anzeige hielt bei rund 70 % an). Normales Laden schafft in einer Messrunde keine 100 mV.
  # Unter 4,20 V zählt ein Sprung nicht: Ein fast leerer Akku erholt sich beim Anstecken um bis zu 200 mV. Hat das Handy am Kabel
  # geschlafen, sagt der Vergleich nichts. Und kommt in derselben Messung Strom im Akku an (negativ), lädt es wirklich: Den Strom der
  # Pumpe sieht diese Messstelle nicht, bei allen aufgezeichneten Sprüngen gab der Akku dort ab.
  [ -n "$1" ] || return 1
  [ "${7:-0}" -gt -50 ] || return 1
  [ "$2" != 1 ] || [ "$3" -le 180 ] || return 1
  { [ "$4" -ge 4200 ] && [ $(( $4 - $1 )) -ge 200 ]; } || { [ "$5" = 1 ] && [ "$1" -le $(( $6 - 100 )) ]; }
}

# Ruhiges Laden: Dafür sorgt ein eigenes Hilfsskript. Es passt nur zu einem bestimmten Kernel und einer bestimmten Ladesoftware und
# ist deshalb nicht Teil des Moduls. Das Modul gibt ihm nur den Schalter aus der App weiter und meldet ihr, was es dazu sagt.
#   sanftladen.sh  das Hilfsskript. Fehlt es oder seine Zustandsdatei, gibt es die Funktion auf diesem Gerät nicht.
#   zustand        "<pid> <kennung>", schreibt nur das Hilfsskript
#   schalter       0 = aus, alles andere oder keine Datei = an. Schreibt nur das Modul.
GENTLE_DIR="${GENTLE_DIR:-/data/adb/sanftladen}"

gentle_here() { [ -e "$GENTLE_DIR/sanftladen.sh" ] && [ -e "$GENTLE_DIR/zustand" ]; }

gentle_state() {  # -> Kennung für die App, "stopped" = das Hilfsskript läuft nicht, leer = nicht eingerichtet
  local p="" z=""
  gentle_here || return 0
  { read -r p z < "$GENTLE_DIR/zustand"; } 2>/dev/null
  case "$z" in
    start|on|off|ending|rom|crash|silent|alarm) if pid_is "$p" sanftladen; then echo "$z"; else echo stopped; fi ;;
    *) echo stopped ;;
  esac
}

gentle_switch() { # <0|1> – den Schalter weitergeben, nur bei einer Änderung und in einem Schritt
  local w=""
  gentle_here || return 0
  { read -r w < "$GENTLE_DIR/schalter"; } 2>/dev/null
  [ "$w" = 0 ] || w=1
  [ "$w" != "$1" ] || return 0
  { echo "$1" > "$GENTLE_DIR/schalter.neu" && mv -f "$GENTLE_DIR/schalter.neu" "$GENTLE_DIR/schalter"; } 2>/dev/null
}
