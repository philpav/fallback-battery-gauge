#!/system/bin/sh
# Geht am echten Android jeden Weg aus dem Extrem-Modus durch, dazu den Energiesparmodus von Hand (Handy, root). Danach muss alles
# sein wie vorher, vor allem darf keine App pausiert bleiben. Nur die Akkuwerte sind nachgebaut; das Modul muss dafür nicht
# installiert sein.
#   AKKU_DIR=<ordner mit den skripten> sh real_test.sh
# ACHTUNG: pausiert rund vier Minuten lang immer wieder echte Apps. Deshalb nur von Hand: sh scripts/device-test.sh --real
# Ausnahmen von der Akku-Optimierung (v10): Zusätzlich zu denen des Nutzers nimmt der Test eine App X selbst aus und am Ende wieder weg.
D="${TMPDIR:-/data/local/tmp}/realtest.$$"; pass=0; fail=0; BG=""; LAST=0; X=""
mkdir -p "$D/conf" "$D/mod" "$D/bin" && cp "${AKKU_DIR:?}"/*.sh "$D/" || { echo "FAIL Vorbereitung"; exit 1; }
export AKKU_DIR="$D" AKKU_SETTINGS="$D/conf/settings.conf" AKKU_MODDIR="$D/mod" SAVER_STATE="$D/saver.state" AKKU_SERVICED="$D/service.d" GENTLE_DIR="$D/sanft" INTERVAL=1
export GUARD_INTERVAL=2 GUARD_CHECKS=15      # der Wächter prüft hier öfter, soll eine langsame Runde aber nicht für ein Hängen halten
. "$D/akku_lib.sh"; . "$D/saver_lib.sh"
F="$D/fake"; I="$F/bus/iio/devices/iio:device0"; PS="$F/class/power_supply"; C="$D/calls"; CPU=/sys/devices/system/cpu/cpufreq
mkdir -p "$I" "$PS/usb" "$PS/battery" "$F/class/qcom-battery" "$F/devices/system/cpu"; ln -s "$CPU" "$F/devices/system/cpu/cpufreq"
echo 4200000 > "$PS/battery/voltage_now"; : > "$C"
# Ersetzt werden nur: Benachrichtigungen, Vibration und das Herunterfahren
printf '#!/system/bin/sh\necho "$(date +%%T) $*" >> "%s"\n' "$C" > "$D/bin/am"; cp "$D/bin/am" "$D/bin/svc"
printf '#!/system/bin/sh\n[ "$1" = vibrator_manager ] || exec /system/bin/cmd "$@"\n' > "$D/bin/cmd"
chmod 755 "$D"/bin/*; PATH="$D/bin:$PATH"; export PATH
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
bis() { local e; e=$(( $(date +%s) + $1 )); shift; until "$@"; do [ "$(date +%s)" -ge $e ] && return 1; sleep 0.1; done; }
uhr() { sed 's/ .*//; s/\.//' /proc/uptime; }                                                    # Hundertstelsekunden
paused() { dumpsys package packages | grep -c 'suspended=true'; }
# Energiesparmodus, Prozessor, Abschaltzeit, WLAN- und Bluetooth-Suche (schaltet Googles App aus), Extrem läuft, Modus, pausierte Apps
zustand() {
  echo "$(settings get global low_power) $(cat "$CPU"/policy[037]/scaling_max_freq | tr '\n' '/') $(settings get system screen_off_timeout)" \
    "$(settings get global wifi_scan_always_enabled)$(settings get global ble_scan_always_enabled) $(fl_state) $(fl_mode) $(paused)"
}
ohne_x() { local l; l=$(exempt_list) && ! printf '%s\n' "$l" | grep -Fxq "$X"; }                   # ohne Antwort von Android: nein
alle_da() { # Jede frühere Ausnahme steht wieder da. Mehr dürfen es sein: Android trägt Uhren-Apps bei jeder Verbindung selbst nach
  local p l; l=" $(exempt_list | tr '\n' ' ')"
  for p in $LISTE; do case "$l" in *" $p "*) ;; *) Z="$Z, aber $p ist nicht mehr ausgenommen"; return 1 ;; esac; done
}
wie_vorher() {
  Z="Energiesparmodus noch an"; [ "$(lp_get)" = 0 ] || return 1
  Z=$(zustand); [ "$Z" = "$VORHER" ] && alle_da
}
normal() { # <name> – ist alles wieder wie vorher? Wenn nicht, aufräumen, damit der nächste Fall sauber beginnt
  if bis 12 wie_vorher; then ok; else bad "$1: nicht wie vorher [$Z] statt [$VORHER]"; wunsch 0; bis 15 wie_vorher; fi
}
voll() { # <name> – gilt Stufe 2 ganz, und läuft die eigene App weiter?
  local n z; n=$(paused); z="$(lp_get) $(settings get system screen_off_timeout) $(fl_state) $(fl_mode)"
  if [ "$n" -gt 20 ] && [ "$z" = "1 $TMO on 1" ]; then ok; else bad "$1: Stufe 2 unvollständig, $n Apps pausiert [$z]"; fi
  if app_paused; then bad "$1: die eigene App ist pausiert"; else ok; fi
  [ -n "$X" ] || return 0
  # Weggenommen wird die Ausnahme gleich nach der Bestätigung von Googles App, die Meldung an die App kommt erst danach
  if [ "$(pkg_state "$X")" = paused ] && ohne_x; then ok; else bad "$1: $X ist $(pkg_state "$X") und $(ohne_x && echo nicht || echo noch) ausgenommen"; fi
}
steht() { Z=$(zustand); [ "$Z" = "$SOLL" ]; }
nur1() { # <name> – gilt genau Stufe 1? Energiesparmodus an, Prozessor gebremst, kurze Abschaltzeit. Alles andere ist wie vorher.
  set -- "$1" $VORHER; SOLL="1 1555200/1651200/1708800/ $TMO $5 $6 $7 $8"
  if bis 12 steht; then ok; else bad "$1: nicht genau Stufe 1 [$Z] statt [$SOLL]"; fi
}
such_x() { # in Stufe 2: eine pausierte App, die auf keiner Liste steht und auch vorher auf keiner stand. Die Apps des Nutzers fehlen dort
  # jetzt nur vorübergehend: Eine davon verlöre ihre Ausnahme am Ende des Tests für immer.
  local p l; l=$(q cmd deviceidle whitelist) && [ -n "$l" ] || return 0
  l="$l$(printf ' ,%s,' $LISTE0)"
  for p in $(pm list packages -3 | sed -n 's/^package:\([A-Za-z0-9._]*\)$/\1/p'); do
    case "$l" in *",$p,"*) continue ;; esac
    if [ "$(pkg_state "$p")" = paused ]; then echo "$p"; return 0; fi
  done
}
meldet() { grep -- '--es kind status' "$C" | tail -1 | grep -q -- "--es saver $1 "; }
spart() { [ "$(lp_get)" = 1 ]; }
runden() { grep -c -- '--es kind status' "$C"; }
mind() { [ "$(runden)" -ge "$1" ]; }
noch() { bis 40 mind $(( $(runden) + $1 )); }                                                    # <n> weitere Runden abwarten
werte() { # <mV> <kabel 0|1> <eingang mA> <akku mA, negativ = lädt>
  echo "${1}000" > "$I/in_voltage_pm8550b_vbat_sns_qbg_input"; echo "${3}000" > "$I/in_current_pm8550b_iin_fb_input"
  echo "${4}000" > "$I/in_current_pm8550b_ichg_fb_input"; echo "$2" > "$PS/usb/online"
  if [ "$4" -lt 0 ]; then echo Charging; else echo Discharging; fi > "$PS/battery/status"
}
conf() { printf '%b' "saver_enabled=$1\nsaver_pct=20\nextreme_enabled=$1\nextreme_pct=10\n$2" > "$D/conf/neu"; mv "$D/conf/neu" "$AKKU_SETTINGS"; }
WX=0; WXN=0; WS=0; WSN=0
tipp() { # <spar|extrem> <0|1> – wie ein Tipp auf einen Schalter der App: In der Datei stehen immer beide Wünsche
  local n; n=$(date +%s); [ "$n" -gt "$LAST" ] || n=$(( LAST + 1 )); LAST=$n
  if [ "$1" = spar ]; then WS=$2; WSN=$n; else WX=$2; WXN=$n; fi
  conf "$AUTO" "extreme_request=$WX\nextreme_request_id=$WXN\nsaver_request=$WS\nsaver_request_id=$WSN\n"
}
wunsch() { tipp extrem "$1"; }                                                                   # <0|1> – auch die Kachel schreibt ihn so
an() { # <name> – Extrem von Hand ein; misst die Zeit bis zur Bestätigung
  local a; a=$(uhr); wunsch 1
  if bis 20 meldet extreme; then echo "  $1: an nach $(( $(uhr) - a ))0 ms"; voll "$1"; else bad "$1: Extrem geht nicht an"; fi
}
aus() { # <name> – Extrem von Hand aus; misst die Zeit bis zur Bestätigung
  local a; a=$(uhr); wunsch 0
  if bis 20 meldet off; then echo "  $1: aus nach $(( $(uhr) - a ))0 ms"; else bad "$1: Extrem geht nicht aus"; fi
  normal "$1"
}
basis() { # <modus 0|1|2> – so steht Googles App vor dem Versuch; ohne Energiesparmodus pausiert das nichts
  # "Jedes Mal fragen" (2) nimmt die App unter Android 17 zwar an, stellt aber sofort selbst auf "nie" (0) um
  local m=$1; fl_set_mode "$1"; [ "$1" = 2 ] && [ "$(fl_mode)" = 0 ] && m=0
  VORHER=$(zustand); case "$VORHER" in "0 "*" off $m 0") ;; *) bad "Vorbereitung Modus $1 [$VORHER]" ;; esac
}
start() { : > "$C"; INTERVAL=1 sh "$D/akkuanzeige.sh" --sysroot "$F" >> "$D/out" 2>&1 & BG=$!; bis 10 grep -q 'kind status' "$C"; }
schluss() {
  trap '' EXIT; trap : TERM INT                                 # läuft jetzt zu Ende. Nicht '': Das erbten die Befehle und liefen über ihr Zeitlimit
  AKKU_SYSROOT="$F" sh "$D/stop.sh" > /dev/null 2>&1; [ -f "$D/pid.guard" ] && kill "$(cat "$D/pid.guard")" 2>/dev/null
  i=0; while saver_reset; rc=$?; [ $rc != 0 ] && [ $i -lt 10 ]; do i=$((i+1)); sleep 1; done
  [ "$(fl_mode)" = "$MODUS" ] || fl_set_mode "$MODUS"; VORHER=$ALLES; LISTE=$LISTE0
  # X erst jetzt von der Liste nehmen: Solange sie gemerkt ist, trüge saver_reset sie wieder ein
  if [ -n "$X" ]; then cmd deviceidle whitelist "-$X" > /dev/null; bis 3 ohne_x || bad "ENDE: $X ist noch ausgenommen"; fi
  # War ein Energiesparmodus gemerkt, soll Android ihn nach dem Abstecken wieder einschalten, genau wie vor dem Test
  if [ "$STICKY" = 1 ]; then cmd battery unplug; cmd power set-mode 1 > /dev/null; fi
  cmd battery reset
  if ! bis 15 wie_vorher; then fl_set_mode "$MODUS"; bis 10 wie_vorher || bad "ENDE: nicht wie vorher [$Z] statt [$VORHER]"; fi
  # Hat das geprüfte Modul eine Ausnahme des Nutzers nicht zurückgegeben, tut es der Test: Er hat sich die Liste selbst gemerkt
  if ! alle_da; then
    for p in $LISTE0; do q cmd deviceidle whitelist "+$p" > /dev/null; done
    if bis 5 alle_da; then echo "  ENDE: die fehlenden Ausnahmen hat der Test selbst zurückgegeben"
    else bad "ENDE: Es fehlen Ausnahmen. Von Hand zurückgeben, vorher waren es: $LISTE0"; fi
  fi
  [ $rc = 0 ] || bad "ENDE: noch offen: $(tr '\n' ' ' < "$SAVER_STATE"). Die Notiz bleibt in $D liegen"
  [ $fail -eq 0 ] || { echo "--- Ausgabe der Anzeige"; tail -40 "$D/out"; echo "--- letzte Meldungen"; tail -15 "$C"; }
  [ $rc != 0 ] || rm -rf "$D"
  if [ $fail -eq 0 ]; then echo "PASS $pass"; exit 0; else echo "FAILED $fail, PASS $pass"; exit 1; fi
}

MODUS=$(fl_mode); TMO=$(settings get system screen_off_timeout); [ "$TMO" -le 30000 ] || TMO=30000
ALLES=$(zustand); VORHER=$ALLES; echo "  vorher: $VORHER"
# Startet das Handy mitten im Test neu, räumt niemand auf: Dann lassen sich die Ausnahmen mit dieser Zeile von Hand zurückgeben
LISTE0=$(exempt_list) || { echo "FAIL Ausgangslage: Android nennt die Liste der Ausnahmen nicht"; rm -rf "$D"; exit 1; }
[ -z "$LISTE0" ] || LISTE0=$(echo "$LISTE0" | tr '\n' ' '); LISTE=$LISTE0
echo "  ausgenommen: ${LISTE:-keine App} (zurück mit: cmd deviceidle whitelist +<paket>)"
STICKY=$(settings get global low_power_sticky)
case "$VORHER" in "0 "*" off "[012]" 0") ;; *) echo "FAIL Ausgangslage: Energiesparmodus oder Extrem-Modus ist schon an, oder Apps sind pausiert"; rm -rf "$D"; exit 1 ;; esac
# Bricht die Verbindung ab, läuft er zu Ende und räumt auf. Wird er abgebrochen, räumt er auch auf, gilt aber nicht als bestanden.
trap '' HUP PIPE; trap schluss EXIT; trap 'bad "abgebrochen"; exit 1' TERM INT
# Ein gemerkter Energiesparmodus käme mit dem Abstecken von selbst zurück und verfälschte jeden Vergleich
sticky_clear 1
cmd battery unplug                                              # am Kabel lehnt Android den Energiesparmodus ab

# 1) die eigene App fehlt in der Liste: nichts wird pausiert, der Hinweis kommt
AUTO=0; conf 0 ""; werte 4200 0 -18 300; grep -v "\"$APP_PKG\"" "$FL_PREFS" > "$D/liste"
FL_PREFS="$D/liste"; export FL_PREFS; start; wunsch 1
bis 15 grep -q 'extreme_app_missing' "$C" && ok || bad "1: Hinweis fehlt"; normal "1 eigene App fehlt"
kill $BG; wait $BG 2>/dev/null; unset FL_PREFS; . "$D/saver_lib.sh"; start
# 2) von Hand ein: hält über mehrere Runden (alle fünf fragt die Anzeige bei Googles App nach), dann von Hand aus
an "2 von Hand"; noch 7; voll "2 nach sieben Runden"; X0=$(such_x); aus "2 von Hand"
X=$X0                                                           # schon vorher: Bricht der Test genau hier ab, nimmt schluss sie wieder weg
if [ -n "$X" ] && cmd deviceidle whitelist "+$X" | grep -q '^Added'; then LISTE="$LISTE$X "; echo "  ab hier zusätzlich ausgenommen: $X"
else bad "2: keine App für die Prüfung der Ausnahmen gefunden"; fi
# 2b) Android nimmt die pausierte App wieder aus (bei Uhren-Apps geschieht das bei jeder Verbindung) -> nach zwei Runden wieder weg
an "2b neu ausgenommen"; [ -z "$X" ] || cmd deviceidle whitelist "+$X" > /dev/null; noch 2
if [ -n "$X" ]; then bis 3 ohne_x && ok || bad "2b: $X ist nach zwei Runden noch ausgenommen"; fi; aus "2b neu ausgenommen"
# 3) Androids Schalter für den Energiesparmodus
an "3 Androids Schalter"; cmd power set-mode 0 > /dev/null; bis 20 meldet off; normal "3 Androids Schalter"; noch 2; normal "3 bleibt aus"
# 3b) derselbe Schalter, während der Extrem-Modus gerade startet
wunsch 1; bis 10 spart; sleep 1; cmd power set-mode 0 > /dev/null; : > "$C"; bis 40 meldet off; normal "3b beim Einschalten"; noch 2; normal "3b bleibt aus"
[ "$(grep -c 'battery saver turned off by the user' "$D/out")" = 2 ] && ok || bad "3: nicht beide Male als Wunsch des Nutzers erkannt"
# 4) die Auswahl in Googles App
an "4 Googles Auswahl"; fl_set_mode 0; bis 20 meldet off; normal "4 Googles Auswahl"
# 5) Kabel ohne Strom: läuft weiter, geht dort aber von Hand aus
an "5 Kabel ohne Strom"; werte 4200 1 -17 300; cmd battery reset; noch 4
meldet extreme && [ "$(paused)" -gt 20 ] && ok || bad "5: ein Kabel ohne Strom hat den Extrem-Modus beendet"; aus "5 am Kabel"
werte 4200 0 -18 300; cmd battery unplug; noch 2; normal "5 nach dem Abstecken"
# 6) Laden beendet alles, und nach dem Abstecken kommt der Energiesparmodus nicht zurück
an "6 Laden"; werte 4200 1 2100 -2000; cmd battery reset; bis 20 meldet off; normal "6 Laden"
werte 4200 0 -18 300; cmd battery unplug; noch 3; normal "6 nach dem Abstecken"
# 7) von selbst an der Schwelle, und 10 Punkte darüber wieder aus. Googles App steht dabei vorher auf "jedes Mal fragen", wenn sie das noch kennt.
basis 2; AUTO=1; conf 1 ""; werte 3600 0 -18 20
if bis 30 meldet extreme; then voll "7 an der Schwelle"; else bad "7: geht an der Schwelle nicht an"; fi
werte 3900 0 -18 20; bis 30 meldet off; normal "7 über der Schwelle"
# 8) stop.sh. Googles App steht dabei vorher auf "immer".
basis 1; AUTO=0; conf 0 ""; an "8 stop.sh"; AKKU_SYSROOT="$F" sh "$D/stop.sh" > /dev/null 2>&1; normal "8 stop.sh"
# 9) Absturz: der Wächter räumt auf
basis "$MODUS"; start; an "9 Absturz"; kill -9 $BG; normal "9 Absturz"
bis 12 grep -q 'power saving undone' "$D/guard.log" && ok || bad "9: nicht der Wächter hat aufgeräumt"     # erst nach dem Speichern
# 10) v10: Energiesparmodus von Hand, der Extrem-Modus darüber und wieder weg, dann aus
start; a=$(uhr); tipp spar 1; bis 15 meldet on && echo "  10 von Hand: an nach $(( $(uhr) - a ))0 ms"; nur1 "10 von Hand"
an "10 Extrem darüber"; wunsch 0; bis 20 meldet on; nur1 "10 nach Extrem"; noch 2; nur1 "10 hält"
a=$(uhr); tipp spar 0; bis 15 meldet off && echo "  10 von Hand: aus nach $(( $(uhr) - a ))0 ms"; normal "10 von Hand aus"
# 10b) Laden beendet ihn, und nach dem Abstecken kommt er nicht zurück. 10c) Mit Androids Kachel ein-, mit dem Schalter ausgeschaltet.
tipp spar 1; bis 15 meldet on; nur1 "10b"; werte 4200 1 2100 -2000; cmd battery reset; bis 20 meldet off; normal "10b Laden"
werte 4200 0 -18 300; cmd battery unplug; noch 3; normal "10b nach dem Abstecken"
cmd power set-mode 1 > /dev/null; tipp spar 1; bis 15 meldet on; nur1 "10c"; tipp spar 0; bis 15 meldet off; normal "10c aus heißt aus"
[ "$(grep -c 'changed by the user' "$D/out")" = 1 ] && ok || bad "eine Umstellung in Googles App wurde nicht genau einmal erkannt (nur in 4)"
exit 0
