#!/system/bin/sh
# Tests für akkuanzeige.sh im Zusammenspiel mit Wächter und stop.sh. Laufen auf dem Handy als root:
#   AKKU_DIR=<ordner mit den skripten> sh akkuanzeige_test.sh [gruppe ...]
# Jede Gruppe hat einen eigenen Ordner mit eigenem /sys und nachgebautem Android (fake_android.sh). Deshalb laufen alle
# gleichzeitig, und die echte Anzeige läuft daneben weiter. Nur die Gruppe "app" hält sie kurz an: Sie prüft die echte
# Benachrichtigung. Ohne Angabe laufen alle Gruppen außer "app".
SRC="$(cd "${AKKU_DIR:-/data/local/tmp/akkuanzeige}" && pwd)"
LIVE=/data/local/tmp/akkuanzeige
# Die langen zuerst, dann ist am Ende keine allein übrig
ALL="ausnahme pause8 mitten1 sparen laden hand ende strom2 mitten2 pause9 jetzt3 jetzt4 mitten3 jetzt6 akku2 akku1 jetzt5 strom3 jetzt2 jetzt7 haengt \
  schalter aussen strom1 jetzt1 pause1 pause3 pause2 leer android pause4 pause10 melden akku3 strom4 pause6 weck warnung pause7 pause5 ordner \
  stock grenze sanft8 sanft9 sanft10 sanft4 sanft3 sanft6 sanft1 sanft7 sanft5 sanft2 akku4 uhr ohne start waechter lesen"

if [ "${1:-}" != --gruppe ]; then
  [ $# = 0 ] && set -- $ALL
  B="${TMPDIR:-/data/local/tmp}/anzeigetest.$$"; mkdir -p "$B" || { echo "FAIL Vorbereitung"; exit 1; }
  # Höchstens so viele gleichzeitig: Mit allen auf einmal war das Handy am 29.12. so langsam, dass Fristen platzten
  n=0; : > "$B/fertig"
  for g in "$@"; do
    while [ $(( n - $(grep -c '' "$B/fertig") )) -ge 24 ]; do sleep 0.2; done
    { AKKU_DIR="$SRC" sh "$0" --gruppe "$g" "$B/$g" > "$B/$g.out" 2>&1; echo "$g" >> "$B/fertig"; } & n=$(( n + 1 ))
  done
  wait
  pass=0; fail=0
  for g in "$@"; do
    grep -v '^ERG ' "$B/$g.out"
    r=$(sed -n 's/^ERG //p' "$B/$g.out")
    if [ -n "$r" ]; then pass=$(( pass + ${r% *} )); fail=$(( fail + ${r#* } )); else fail=$(( fail + 1 )); echo "FAIL Gruppe $g abgebrochen"; fi
  done
  rm -rf "$B"
  if [ $fail -eq 0 ]; then echo "PASS $pass"; exit 0; else echo "FAILED $fail, PASS $pass"; exit 1; fi
fi

# --- Eine Gruppe -----------------------------------------------------------------------------------------------------
GRP="$2"; DIR="$3"; pass=0; fail=0; BG=""
mkdir -p "$DIR/conf" "$DIR/mod" && cp "$SRC"/*.sh "$DIR/" || { echo "FAIL $GRP: Vorbereitung"; exit 1; }
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
export AKKU_DIR="$DIR" PIDF="$DIR/pid.test" LOG="$DIR/log.test.csv" CHARGING_LOG="$DIR/charging.test.log"
# Eigene Einstellungen und eigener Modulordner: die echten dürfen die Tests nicht beeinflussen (leer = Standard)
export AKKU_SETTINGS="$DIR/conf/settings.conf" AKKU_MODDIR="$DIR/mod"; : > "$AKKU_SETTINGS"
# Auch das Hilfsskript für das ruhige Laden (v11): Auf dem Testgerät ist es eingerichtet, und die Anzeige schriebe sonst seinen Schalter
export GENTLE_DIR="$DIR/sanft"; SP=""
export AKKU_SERVICED="$DIR/service.d"; CLEAN="$AKKU_SERVICED/fallback-battery-gauge-cleanup.sh"
F="$DIR/fake"; OUT="$DIR/out.test"; CL="$CHARGING_LOG"
NODE="$F/class/qcom-battery/charging_enabled"; QB="$F/class/qcom-battery"
I="$F/bus/iio/devices/iio:device0"
. "$DIR/akku_lib.sh"; . "$DIR/fake_android.sh"
fake_android "$DIR/fa"; C="$FA/calls"

mkfake() { # <vbat_uV> <android_voltage_now_uV> [usb_online status iin_uA ichg_uA] – ichg negativ = lädt
  rm -rf "$F"; mkdir -p "$I" "$F/class/power_supply/usb" "$F/class/power_supply/battery" "$QB"
  echo "$1" > "$I/in_voltage_pm8550b_vbat_sns_qbg_input"
  echo "${6:-300000}" > "$I/in_current_pm8550b_ichg_fb_input"
  echo "${5:--18000}" > "$I/in_current_pm8550b_iin_fb_input"
  echo "${3:-0}" > "$F/class/power_supply/usb/online"
  echo "${4:-Discharging}" > "$F/class/power_supply/battery/status"
  echo "$2" > "$F/class/power_supply/battery/voltage_now"
  echo 1 > "$NODE"
  fake_cpufreq "$F/devices/system/cpu/cpufreq"
  rm -f "$LOG" "$CL" "$OUT" "$DIR/saver.state"; fake_reset
}
volt() { echo "$1" > "$I/in_voltage_pm8550b_vbat_sns_qbg_input"; }
strom() { echo "$1" > "$I/in_current_pm8550b_iin_fb_input"; echo "$2" > "$I/in_current_pm8550b_ichg_fb_input"; }   # <eingang> <akku>
kabel() { # <eingang_uA> <akku_uA> – anstecken, auch für das nachgebaute Android
  strom "$1" "$2"; echo Charging > "$F/class/power_supply/battery/status"; echo 1 > "$F/class/power_supply/usb/online"; fake_plug
}
abstecken() { strom -18000 300000; echo Discharging > "$F/class/power_supply/battery/status"; echo 0 > "$F/class/power_supply/usb/online"; fake_unplug; }
quelle() { echo "$1" > "$F/class/power_supply/usb/input_current_limit"; echo "$2" > "$F/class/power_supply/battery/health"; }  # <grenze_uA> <health>
# Ab dem nächsten Start benimmt sich der Schalter wie LineageOS' Treiber (Befund 27.12., siehe akku_test.sh): Die erste 1 nach
# einer 0 schickt noch einmal 0 A. Der Strom, der in der Ladesoftware steht, liegt in $NODE.fcc.
treiber_an() {
  cat >> "$DIR/akku_lib.sh" <<'TREIBER'
charge_put() {
  if [ "$2" = 1 ] && [ "$(cat "$1")" = 1 ]; then echo 12400000 > "$1.fcc"; else echo 0 > "$1.fcc"; fi
  echo "$2" > "$1"; [ -e "${1%/*}/restrict_chg" ] || return 0
  if [ "$2" = 1 ]; then echo 0 > "${1%/*}/restrict_chg"; echo 7000000 > "${1%/*}/restrict_cur"
  else echo 0 > "${1%/*}/restrict_cur"; echo 1 > "${1%/*}/restrict_chg"; fi
}
TREIBER
}
fcc() { [ "$(cat "$NODE.fcc" 2>/dev/null)" = "$1" ]; }
# v8: Variante restrict (Stock-Kernel): statt charging_enabled die Schalter restrict_chg und restrict_cur
mkrestrict() { rm -rf "$NODE"; echo "${1:-0}" > "$QB/restrict_chg"; echo "${2:-1000000}" > "$QB/restrict_cur"; }
rst() { echo "$(cat "$QB/restrict_chg" 2>/dev/null)/$(cat "$QB/restrict_cur" 2>/dev/null)"; }
conf() { printf '%b' "$1" > "$AKKU_SETTINGS.tmp"; mv "$AKKU_SETTINGS.tmp" "$AKKU_SETTINGS"; }                       # wie die App: atomar
line() { grep -n -- "$1" "$C" | head -1 | cut -d: -f1; }                                                            # erste Zeile eines Aufrufs
cnt()  { grep -c -- "$1" "$2" 2>/dev/null; }

run() { INTERVAL="$2" timeout "$1" sh "$DIR/akkuanzeige.sh" --sysroot "$F" > "$OUT" 2>&1; }                          # <sekunden> <takt>
bg()  { INTERVAL="$1" sh "$DIR/akkuanzeige.sh" --sysroot "$F" > "$OUT" 2>&1 & BG=$!; }                               # <takt>
halt() {  # Anzeige und Wächter dieser Gruppe beenden
  [ -n "$BG" ] && { kill "$BG" 2>/dev/null; bis 20 weg "$BG" || kill -9 "$BG" 2>/dev/null; }
  BG=""; beende "$DIR/guard.sh"; rm -f "$PIDF" "$PIDF.guard" "$PIDF.hb"
}
# Bedingungen für bis(): warten, bis es so weit ist, statt fester Pausen (läuft auch unter Last zuverlässig)
bis() { local e; e=$(( $(date +%s) + $1 )); shift; until "$@"; do [ "$(date +%s)" -ge $e ] && return 1; sleep 0.2; done; }
weg() { ! kill -0 "$1" 2>/dev/null; }
hat() { grep -q -- "$1" "$C"; }
sagt() { grep -q -- "$1" "$OUT" 2>/dev/null; }
schalter() { [ "$(cat "$NODE" 2>/dev/null)" = "$1" ]; }
rstate() { [ "$(rst)" = "$1" ]; }
messungen() { [ "$(( $(grep -c '' "$LOG" 2>/dev/null) - 1 ))" -ge "$1" ]; }                                          # Zeilen in log.csv
mess() { echo $(( $(grep -c '' "$LOG") - 1 )); }
noch() { bis 30 messungen $(( $(mess) + $1 )); }                                                                    # <n> weitere Messungen abwarten
zustand() { echo "$(sv global.low_power) $(cpu) $(sv system.screen_off_timeout) $(fl)"; }
ist() { [ "$(zustand)" = "$1" ]; }
letzter() { grep -- '--es kind status' "$C" | tail -1 | sed 's/.*--es saver \([a-z]*\) --es extreme \([a-z_]*\).*/\1 \2/'; }  # zuletzt gemeldet
meldet() { [ "$(letzter)" = "$1" ]; }
letzte() { grep '^am broadcast' "$C" | tail -1; }                                   # Status, Warnung und Hinweis teilen sich eine
zeigt() { letzte | grep -q -- "$1"; }                                               # Benachrichtigung: Die letzte Nachricht steht da
fehlt() { [ ! -e "$1" ]; }
NORMAL="0 $CPU_FREE 60000 off"; STUFE1="1 $CPU_SAVE 30000 off"; STUFE2="1 $CPU_SAVE 30000 on"

t_lesen() {
  # a) --once mit echten Sensoren
  t=$(sh "$DIR/akkuanzeige.sh" --once 2>&1 | head -1)
  case "$t" in "approx. "[0-9]*" % · "*) ok ;; *) bad "a: Zeile [$t]" ;; esac
  echo "  a) $t"
  # b) kaputter Sensorwert, b2) numerisch, aber unmöglich (0 V)
  mkfake garbage 4200000; t=$(sh "$DIR/akkuanzeige.sh" --once --sysroot "$F" 2>&1 | head -1)
  [ "$t" = "reading failed" ] && ok || bad "b: Titel [$t]"
  mkfake 0 4200000; t=$(sh "$DIR/akkuanzeige.sh" --once --sysroot "$F" 2>&1 | head -1)
  [ "$t" = "reading failed" ] && ok || bad "b2: Titel [$t]"
}

t_android() {
  # d) Akku wieder lesbar -> Selbstabschaltung nach 3 Durchläufen
  mkfake 4300000 4290000; run 30 1
  [ "$(tail -1 "$OUT")" = "battery readable again: display stopped" ] && ok || bad "d: Ausgabe [$(cat "$OUT")]"
  # i) Android meldet einen anderen festen Unsinnswert (0) -> darf NICHT abschalten
  mkfake 4300000 0; bg 1; bis 30 messungen 6
  kill -0 $BG 2>/dev/null && ! sagt "display stopped" && ok || bad "i: hat bei Android-Wert 0 abgeschaltet"; halt
  # j) Fehler 28.11. 22:51: echte Spannung 4,25 V, Android fest 4200 mV -> darf NICHT abschalten
  mkfake 4250000 4200000; bg 1; bis 30 messungen 6
  kill -0 $BG 2>/dev/null && ! sagt "display stopped" && ok || bad "j: hat bei festen 4200 mV abgeschaltet"; halt
}

t_leer() {
  # k) Entladetest 29.11.: 3,35 V, lädt nicht -> erst Warnung mit Vibration, einen Durchlauf später sauber herunterfahren
  mkfake 3350000 4200000; run 20 1
  [ "$(tail -1 "$OUT")" = "battery empty: shutting down" ] && ok || bad "k: Ausgabe [$(cat "$OUT")]"
  v=$(line 'cmd vibrator'); s=$(line '^svc power shutdown$'); w=$(line '^am broadcast .*--es kind warn --es reason empty ')
  [ -n "$v" ] && [ -n "$s" ] && [ "$v" -lt "$s" ] && ok || bad "k: keine Vibration vor dem Herunterfahren [$(cat "$C")]"
  [ "$(cnt '^svc power shutdown$' "$C")" = 1 ] && ok || bad "k: kein/mehrfaches Herunterfahren [$(cat "$C")]"
  [ -n "$w" ] && [ -n "$s" ] && [ "$w" -lt "$s" ] && ok || bad "k: keine Warnung an die App vor dem Herunterfahren [$(cat "$C")]"
  # k2) wie k, aber die App fehlt (am schlägt fehl) -> Vibration und Herunterfahren trotzdem
  mkfake 3350000 4200000; mv "$FA/bin/am" "$FA/am.ok"
  printf '#!/system/bin/sh\necho "Error: am broadcast failed" >&2\nexit 1\n' > "$FA/bin/am"; chmod 755 "$FA/bin/am"; run 20 1
  [ "$(tail -1 "$OUT")" = "battery empty: shutting down" ] && ok || bad "k2: Ausgabe [$(cat "$OUT")]"
  v=$(line 'cmd vibrator'); s=$(line '^svc power shutdown$')
  [ -n "$v" ] && [ -n "$s" ] && [ "$v" -lt "$s" ] && ok || bad "k2: keine Vibration vor dem Herunterfahren [$(cat "$C")]"
  [ "$(cnt '^svc power shutdown$' "$C")" = 1 ] && ok || bad "k2: kein/mehrfaches Herunterfahren [$(cat "$C")]"
  mv "$FA/am.ok" "$FA/bin/am"
  # l) 3,35 V, aber es lädt (2 A herein, 1,5 A in den Akku) -> NICHT herunterfahren
  mkfake 3350000 4200000 1 Charging 2000000 -1500000; bg 1; bis 20 messungen 4
  hat '^svc power' && bad "l: beim Laden heruntergefahren" || ok
  hat '--es cable charging' && ok || bad "l: Status nicht charging [$(cat "$C")]"; halt
  # l2) v9, Befund 20.12.: das Kabel liefert 447 mA, das Handy braucht mehr, der Akku fällt trotz Kabel
  #     -> eigene Warnung und Herunterfahren wie ohne Kabel (3,375 V + 496 mA * 45 mOhm = 3397 mV)
  mkfake 3375000 4200000 1 Charging 447000 496000; run 20 1
  [ "$(cnt '^svc power shutdown$' "$C")" = 1 ] && ok || bad "l2: am schwachen Kabel nicht heruntergefahren [$(cat "$C")]"
  hat '--es kind warn --es reason empty_weak' && ok || bad "l2: keine Warnung empty_weak [$(cat "$C")]"
  hat '--es cable idle' && ok || bad "l2: Status behauptet, es lädt [$(cat "$C")]"
  # l3) dieselbe Spannung, aber 400 mA gehen in den Akku -> kein Herunterfahren
  mkfake 3375000 4200000 1 Charging 900000 -400000; bg 1; bis 20 messungen 4
  hat '^svc power' && bad "l3: beim langsamen Laden heruntergefahren" || ok; halt
}

t_melden() {
  # n) Protokoll 2: Status mit Zahlen und Kennungen statt Text (4,30 V, 300 mA -> OCV 4313, 90 %), seit v9 mit Sparstufe
  mkfake 4300000 4200000; bg 5; bis 10 hat '--es kind status'
  hat '--es kind status --ei pct 90 --ei mv 4313 --es cable none --es limit ok --es saver off --es extreme ok$' && ok || bad "n: Status [$(cat "$C")]"
  halt
  # n2) Fehlmessung: pct und mv -1
  mkfake garbage 4200000; bg 5; bis 10 hat '--es kind status'
  hat '--es kind status --ei pct -1 --ei mv -1 --es cable none' && ok || bad "n2: Fehlmessung [$(cat "$C")]"; halt
  # n3) v9: Googles Extrem-Modus fehlt -> der Status sagt es, und solange alles aus ist, wird nichts geschaltet oder abgefragt
  mkfake 4300000 4200000; : > "$FA/no_fl"; bg 1; bis 20 messungen 3
  hat '--es saver off --es extreme unsupported' && ok || bad "n3: Status [$(cat "$C")]"
  grep -q -E '^(put|delete|content|cmd power)' "$C" && bad "n3: trotz ausgeschalteter Funktion etwas geschaltet [$(cat "$C")]" || ok; halt
  # o) unter 20 %: Warnung mit Kennung low (3,70 V -> OCV 3713, 15 %)
  mkfake 3700000 4200000; bg 5; bis 10 hat '--es kind warn'
  hat '--es kind warn --es reason low --ei pct 15 --ei mv 3713' && ok || bad "o: Warnung [$(cat "$C")]"; halt
  # s2) Herunterfahren aus: kein svc, stattdessen Warnung empty_noshutdown
  mkfake 3350000 4200000; conf 'shutdown_enabled=0\n'; bg 1; bis 20 messungen 4
  hat '^svc power' && bad "s2: trotz Einstellung heruntergefahren" || ok
  hat '--es kind warn --es reason empty_noshutdown' && ok || bad "s2: keine Warnung empty_noshutdown [$(cat "$C")]"; halt
  # s3) Abschaltgrenze 3,30 V, Akku bei 3,35 V (OCV 3363) -> weder Warnung noch Herunterfahren
  mkfake 3350000 4200000; conf 'shutdown_mv=3300\n'; bg 1; bis 20 messungen 3
  grep -q -E '^svc power|reason empty' "$C" && bad "s3: Grenze 3300 nicht beachtet [$(cat "$C")]" || ok; halt
  # c4) Ladegrenze aus, Schalter steht noch auf 0 (z. B. nach Absturz) -> Start gibt das Laden frei
  mkfake 4000000 4200000; conf ''; echo 0 > "$NODE"; bg 5; bis 10 schalter 1 && ok || bad "c4: Start hat das Laden nicht freigegeben"; halt
}

LG='charge_limit_enabled=1\ncharge_limit_mv=4300\n'
t_grenze() {
  # c1/c2) Ladegrenze 4,30 V: anhalten (Status zeigt limit), bei Grenze - 100 mV weiterladen
  conf "$LG"; mkfake 4350000 4200000 1 Charging 2000000 -300000; bg 1
  bis 10 schalter 0 && ok || bad "c1: nicht angehalten"; strom 0 300000
  bis 10 hat '--es cable limit' && ok || bad "c1: Status ohne limit [$(cat "$C")]"
  volt 4150000; bis 10 schalter 1 && ok || bad "c2: nicht weitergeladen"
  bis 10 sagt "charge limit: resumed at" && sagt "charge limit: paused at" && ok || bad "c2: Notizen [$(cat "$OUT")]"; halt
  # c3) angehalten, dann Kabel ab -> Laden freigeben
  mkfake 4350000 4200000 1 Charging 2000000 -300000; bg 1; bis 10 schalter 0 && ok || bad "c3: Vorbedingung, nicht angehalten"
  abstecken; bis 10 schalter 1 && ok || bad "c3: nach Kabel ab nicht freigegeben"; halt
  # c4) dasselbe am nachgebauten Treiber: Die Freigabe muss auch in der Ladesoftware ankommen (Befund 27.12.)
  treiber_an; mkfake 4350000 4200000 1 Charging 2000000 -300000; bg 1
  bis 10 schalter 0 && fcc 0 && ok || bad "c4: Vorbedingung, nicht angehalten [$(cat "$NODE.fcc" 2>/dev/null)]"
  abstecken; bis 10 sagt "charge limit: resumed at" && fcc 12400000 && ok || bad "c4: in der Ladesoftware stehen noch 0 A"; halt
  # c5) stop.sh gibt das Laden frei (auch wenn die Anzeige schon steht), r4) auch die Stock-Schalter
  echo 0 > "$NODE"; AKKU_SYSROOT="$F" sh "$DIR/stop.sh" >/dev/null 2>&1
  schalter 1 && ok || bad "c5: stop.sh hat das Laden nicht freigegeben"
  mkrestrict 1 0; AKKU_SYSROOT="$F" sh "$DIR/stop.sh" >/dev/null 2>&1
  rstate "0/1000000" && ok || bad "r4: stop.sh hat die Stock-Schalter nicht freigegeben [$(rst)]"
}

t_waechter() {
  # c6) Review-Befund 1: das Laden wird von außen freigegeben (z. B. vom Wächter nach einem Tiefschlaf), während
  #     die Anzeige angehalten hat -> sie übernimmt das, hält bei Bedarf neu an und startet dabei wieder einen Wächter
  conf "$LG"; mkfake 4350000 4200000 1 Charging 2000000 -300000; export GUARD_INTERVAL=1; bg 2
  bis 10 schalter 0 && ok || bad "c6: Vorbedingung, nicht angehalten"; strom 0 300000
  echo 1 > "$NODE"; bis 10 schalter 0 && bis 10 guard_running "$PIDF.guard" && ok || bad "c6: nach Freigabe von außen kein Wächter [Schalter $(cat "$NODE")]"
  # c7) Ende zu Ende: Anzeige hart beendet (kill -9, kein trap) während angehalten -> der Wächter gibt das Laden frei
  kill -9 $BG 2>/dev/null; BG=""; bis 10 schalter 1 && ok || bad "c7: nach kill -9 bleibt das Laden angehalten"
  halt; unset GUARD_INTERVAL
}

t_stock() {
  # r1) Variante restrict (Stock-Kernel ohne charging_enabled): anhalten = restrict_cur 0 und restrict_chg 1,
  #     weiterladen = restrict_chg 0 und restrict_cur wie vor dem Anhalten (hier 1500000)
  conf "$LG"; mkfake 4350000 4200000 1 Charging 2000000 -300000; mkrestrict 0 1500000; bg 1
  bis 10 rstate "1/0" && ok || bad "r1: nicht angehalten [$(rst)]"; strom 0 300000
  bis 10 hat '--es cable limit --es limit ok' && ok || bad "r1: Status ohne limit [$(cat "$C")]"
  volt 4150000; bis 10 rstate "0/1500000" && ok || bad "r1: nicht weitergeladen [$(rst)]"; halt
  # r2) restrict, Ladegrenze aus, fremde Einschränkung auf 0,5 A -> das Skript fasst die Stock-Schalter nicht an
  conf ''; mkfake 4350000 4200000 1 Charging 2000000 -500000; mkrestrict 1 500000; bg 1; bis 20 messungen 3
  rstate "1/500000" && ok || bad "r2: fremde Einschränkung verändert [$(rst)]"; halt
  # r3) restrict, Ladegrenze aus, die Schalter stehen noch auf "angehalten" (z. B. nach Absturz) -> Start gibt frei
  mkfake 4000000 4200000; mkrestrict 1 0; bg 5; bis 10 rstate "0/1000000" && ok || bad "r3: Start hat das Laden nicht freigegeben [$(rst)]"; halt
  # r5) restrict, Ladegrenze an, unter der Grenze: restrict_cur steht noch auf 0 (ließ sich beim Freigeben nicht
  #     zurückstellen, weil der Treiber Werte über der Thermik-Grenze ablehnt) -> wird nachgeholt
  conf "$LG"; mkfake 4000000 4200000 1 Charging 2000000 -300000; mkrestrict 0 0; bg 5
  bis 10 rstate "0/1000000" && ok || bad "r5: restrict_cur nicht zurückgestellt [$(rst)]"; halt
}

t_schalter() {
  # w1) Wirkprüfung: der Schalter steht auf "angehalten", aber der Akku wird weiter mit 2 A geladen (Roh-Strom
  #     negativ) -> nach 2 Messungen freigeben, Grenze aus, ein Hinweis limit_failed, Status meldet limit failed
  conf "$LG"; mkfake 4450000 4200000 1 Charging 2000000 -2000000; bg 1; bis 20 messungen 6
  schalter 1 && ok || bad "w1: nicht freigegeben [$(cat "$NODE")]"
  sagt "charge limit: charging did not stop, limit disabled" && ok || bad "w1: Ausgabe [$(cat "$OUT")]"
  [ "$(cnt '--es kind notice --es reason limit_failed' "$C")" = 1 ] && ok || bad "w1: nicht genau ein Hinweis limit_failed"
  hat '--es limit failed' && ok || bad "w1: Status ohne limit failed"
  [ "$(cnt 'charge limit: paused at' "$OUT")" = 1 ] && ok || bad "w1: erneut angehalten [$(cat "$OUT")]"
  grep -q 'limit failed: charging did not stop' "$CL" 2>/dev/null && ok || bad "w1: keine Zeile in charging.log [$(cat "$CL" 2>/dev/null)]"
  # w1b) aus- und wieder einschalten -> neuer Versuch; diesmal wirkt der Schalter (Akkustrom positiv), es bleibt angehalten
  conf ''; noch 2; strom 2000000 300000; : > "$C"; conf "$LG"
  bis 10 schalter 0 && ok || bad "w1b: nach Aus und Ein kein neuer Versuch [$(cat "$OUT")]"
  bis 10 hat '--es cable limit --es limit ok' && ok || bad "w1b: Status nicht wieder ok"; halt
  # w2) der Schalter lässt sich weder setzen noch freigeben (hier: ein Ordner statt einer Datei) -> Review-Befund 5:
  #     sofort aufgeben, als angehalten führen, weiter freizugeben versuchen und einen Wächter starten
  mkfake 4350000 4200000 1 Charging 2000000 -300000; rm -f "$NODE"; mkdir "$NODE"; export GUARD_INTERVAL=1; bg 1; bis 20 messungen 4
  sagt "charge limit: switch cannot be set or released, limit disabled" && ok || bad "w2: Ausgabe [$(cat "$OUT")]"
  [ "$(cnt '--es kind notice --es reason limit_failed' "$C")" = 1 ] && ok || bad "w2: nicht genau ein Hinweis"
  guard_running "$PIDF.guard" && ok || bad "w2: kein Wächter, obwohl das Freigeben scheiterte"
  [ "$(cnt "charge limit: could not re-enable charging" "$OUT")" -ge 1 ] && ok || bad "w2: kein weiterer Freigabe-Versuch [$(cat "$OUT")]"
  halt; unset GUARD_INTERVAL; rm -rf "$NODE"
  # w3) Anhalten scheitert, Freigeben gelingt (restrict_cur lässt sich nicht schreiben) -> nach 2 Versuchen limit_failed,
  #     das Laden bleibt frei
  mkfake 4350000 4200000 1 Charging 2000000 -300000; mkrestrict 0 1000000; rm -f "$QB/restrict_cur"; mkdir "$QB/restrict_cur"; bg 1; bis 20 messungen 4
  sagt "charge limit: switch cannot be set, limit disabled" && ok || bad "w3: Ausgabe [$(cat "$OUT")]"
  [ "$(cat "$QB/restrict_chg")" = 0 ] && ok || bad "w3: restrict_chg nicht frei [$(cat "$QB/restrict_chg")]"; halt
}

# --- v11: Schnellladegerät und ruhiges Laden --------------------------------------------------------------------------
sanft() {   # <kennung> – so meldet das Hilfsskript seinen Zustand. Hier ist es ein schlafender Prozess mit demselben Namen.
  if [ -z "$SP" ]; then
    mkdir -p "$GENTLE_DIR"; echo 'while :; do sleep 1; done' > "$GENTLE_DIR/sanftladen.sh"; sh "$GENTLE_DIR/sanftladen.sh" & SP=$!
  fi
  echo "$SP $1" > "$GENTLE_DIR/zustand.neu"; mv "$GENTLE_DIR/zustand.neu" "$GENTLE_DIR/zustand"
}
ohne_sanft() { [ -z "$SP" ] || kill "$SP" 2>/dev/null; SP=""; rm -rf "$GENTLE_DIR"; }
wahl() { [ "$(cat "$GENTLE_DIR/schalter" 2>/dev/null)" = "$1" ]; }                  # <0|1> steht im Schalter für das Hilfsskript
netz() { echo "$1" > "$QB/usb_real_type"; echo "$2" > "$F/class/power_supply/usb/voltage_now"; }                    # <art> <kabel_uV>
strom_auf() { echo "$2" > "$QB/restrict_cur"; echo "$1" > "$QB/restrict_chg"; echo 0 > "$NODE"; }                   # <chg> <cur>, wie das Hilfsskript
ladung() { echo "$(cat "$NODE") $(rst)"; }
status() { grep -- '--es kind status' "$C" | tail -1; }
zuletzt() { status | grep -q -- "$1"; }
mal() { [ "$(cnt "$2" "$3")" -ge "$1" ]; }                                           # <n> <text> <datei> – für "bis": mindestens so oft

t_sanft1() {
  # g1) ohne Hilfsskript: derselbe Status wie in Version 10, und nichts wird angelegt
  mkfake 4000000 4200000; conf 'gentle_enabled=0\n'; bg 1; bis 20 messungen 2
  zuletzt '--es extreme ok$' && fehlt "$GENTLE_DIR" && ok || bad "g1: [$(status)]"; halt
  # g1b) Der Schalter der App geht sofort weiter, und was das Hilfsskript daraufhin meldet, geht sofort an die App (Takt 30 s)
  mkfake 4000000 4200000; conf ''; sanft start; bg 30; bis 10 zuletzt '--es extreme ok --es gentle start$' && ok || bad "g1b: Status [$(status)]"
  fehlt "$GENTLE_DIR/schalter" && ok || bad "g1b: Schalter ohne Anlass geschrieben"; sleep 1
  sanft on; bis 5 zuletzt '--es gentle on$' && ok || bad "g1b: neuer Zustand nicht gleich gemeldet [$(status)]"
  conf 'gentle_enabled=0\n'; bis 5 wahl 0 && ok || bad "g1b: Aus nicht weitergegeben"
  sanft off; bis 5 zuletzt '--es gentle off$' && ok || bad "g1b: Aus nicht gemeldet [$(status)]"
  conf 'gentle_enabled=1\n'; bis 5 wahl 1 && ok || bad "g1b: Ein nicht weitergegeben"
  sanft alarm; bis 5 zuletzt '--es charger alarm --es gentle alarm$' && ok || bad "g1b: Alarm nicht gleich gemeldet [$(status)]"
  sanft on; bis 5 zuletzt '--es extreme ok --es gentle on$' && ok || bad "g1b: Ende des Alarms nicht gemeldet [$(status)]"
  [ "$(mess)" = 1 ] && ok || bad "g1b: ein Weckruf hat gemessen [$(mess) Messungen]"; halt
  # g1c) Daten der App gelöscht: Niemand könnte es mehr einschalten, also gilt wieder an
  conf 'gentle_enabled=0\n'; bg 1; bis 10 wahl 0; rm -f "$AKKU_SETTINGS"; bis 10 wahl 1 && ok || bad "g1c: bleibt aus"
  # g1d) Das Hilfsskript ist beendet, dann ganz entfernt
  kill $SP; bis 10 zuletzt '--es gentle stopped$' && ok || bad "g1d: beendet [$(status)]"
  ohne_sanft; bis 10 zuletzt '--es extreme ok$' && ok || bad "g1d: entfernt [$(status)]"; halt
}

t_sanft2() {
  # g2) ruhiges Laden am Schnellladegerät, auch wenn es nach dem Abstecken enden soll
  mkfake 4000000 4200000 1 Charging 1600000 -2000000; netz PD_PPS 8800000; sanft on; bg 1
  bis 10 zuletzt '--es cable charging .*--es charger gentle --es gentle on$' && ok || bad "g2: [$(status)]"
  sanft ending; bis 10 zuletzt '--es charger gentle --es gentle ending$' && ok || bad "g2: endet [$(status)]"
  netz PD 5200000; bis 10 zuletzt '--es extreme ok --es gentle ending$' && ok || bad "g2: am einfachen Netzteil [$(status)]"; halt
  # g3) Das Hilfsskript begrenzt auf 3 A, der Schalter liest dabei 0: Das ist keine Pause. Die Anzeige hebt die Grenze nicht auf.
  treiber_an; conf "$LG"; mkfake 4000000 4200000 1 Charging 1600000 -2900000; netz PD_PPS 8800000; mkdir -p "$QB"; strom_auf 0 7000000; echo 1 > "$NODE"
  sanft on; bg 1; bis 10 messungen 1; strom_auf 1 3000000; noch 4
  [ "$(ladung)" = "0 1/3000000" ] && ! sagt "switch reset" && ok || bad "g3: Grenze aufgehoben [$(ladung)] [$(cat "$OUT")]"
  # ... ab der Ladegrenze hält sie trotzdem an
  volt 4450000; bis 10 sagt "paused at" && [ "$(ladung)" = "0 1/0" ] && ok || bad "g3: nicht angehalten [$(ladung)]"
  strom 300000 300000; bis 10 zuletzt '--es cable limit .*--es charger gentle' && ok || bad "g3: Status [$(status)]"
  # ... und gibt jemand frei, während die 3 A gleich wieder greifen, merkt sie das und hält neu an
  strom_auf 1 3000000; bis 10 sagt "re-enabled from outside" && ok || bad "g3: Freigabe von außen nicht bemerkt [$(cat "$OUT")]"
  bis 10 mal 2 "paused at" "$OUT"; noch 1; [ "$(ladung)" = "0 1/0" ] && ok || bad "g3: nicht neu angehalten [$(ladung)]"
  sagt "limit disabled" && bad "g3: Ladegrenze für kaputt gehalten [$(cat "$OUT")]" || ok; halt; ohne_sanft
}

t_sanft3() {
  # g4) Alarm: Das Hilfsskript hält den Strom auf 0. Die Anzeige fasst den Schalter nicht an, warnt nicht und sagt, was zu tun ist.
  treiber_an; conf "$LG"; mkfake 4000000 4200000 1 Charging -17000 300000; netz PD_PPS 17600000; strom_auf 0 7000000; echo 1 > "$NODE"
  sanft alarm; bg 1; bis 10 messungen 1; strom_auf 1 0; noch 7
  [ "$(ladung)" = "0 1/0" ] && ok || bad "g4: im Alarm freigegeben [$(ladung)] [$(cat "$OUT")]"
  zuletzt '--es cable idle .*--es charger alarm --es gentle alarm$' && ok || bad "g4: Status [$(status)]"
  hat no_input && bad "g4: Warnung im Alarm" || ok; [ -s "$CL" ] && bad "g4: Notiz im Alarm [$(cat "$CL")]" || ok; halt
  # g4b) Vorher hatte sie selbst angehalten, und die Spannung fällt im Alarm unter die Schwelle zum Weiterladen: weiter nichts tun
  mkfake 4350000 4200000 1 Charging 300000 -300000; netz PD_PPS 8800000; strom_auf 0 7000000; echo 1 > "$NODE"; sanft on; bg 1
  bis 10 sagt "paused at"; strom 300000 300000; noch 1; sanft alarm; volt 4100000; noch 4
  [ "$(ladung)" = "0 1/0" ] && ! sagt "resumed at" && ok || bad "g4b: im Alarm freigegeben [$(ladung)] [$(cat "$OUT")]"
  zuletzt '--es cable idle .*--es charger alarm' && ok || bad "g4b: Status [$(status)]"
  sanft on; abstecken; bis 10 sagt "resumed at" && [ "$(ladung)" = "1 0/7000000" ] && ok || bad "g4b: nach dem Abstecken nicht frei [$(ladung)]"; halt; ohne_sanft
}

pumpe() { netz PD_PPS 17600000; kabel -18000 0; volt 4540000; }                      # Befund 30.12. 09:23: 3990 mV, nach dem Anstecken 4538
t_sanft4() {
  # g5) ohne Hilfsskript: Die Spannung springt, die Anzeige hält an. Sie sagt aber nicht "Ladegrenze erreicht", sondern was los ist.
  conf "$LG"; mkfake 3990000 4200000 0 Discharging -18000 0; bg 1; bis 10 messungen 2; pumpe
  bis 10 zuletzt '--es cable idle --es limit ok .*--es charger trouble$' && ok || bad "g5: Status [$(status)]"; noch 7
  schalter 0 && ok || bad "g5: nicht angehalten"
  hat '--es cable limit' && bad "g5: meldet trotzdem die Ladegrenze" || ok
  [ "$(cnt '--es kind warn --es reason no_input .*--es charger trouble$' "$C")" = 1 ] && ok || bad "g5: nicht genau eine Warnung [$(cnt no_input "$C")]"
  hat 'cmd vibrator' && ok || bad "g5: Warnung ohne Vibration"
  [ "$(cnt 'fast charger: voltage jumped from 3990 to 4540, .*real_type=PD_PPS' "$CL")" = 1 ] && ok || bad "g5: Notiz [$(cat "$CL" 2>/dev/null)]"
  # ... nach dem Abstecken ist alles wie sonst, beim nächsten Mal warnt sie wieder
  abstecken; volt 3990000; netz Unknown 0; noch 2; zuletzt '--es cable none .*--es extreme ok$' && ok || bad "g5: nach dem Abstecken [$(status)]"
  pumpe; bis 10 mal 2 'reason no_input' "$C"; noch 2; [ "$(cnt 'reason no_input' "$C")" = 2 ] && ok || bad "g5: beim zweiten Mal [$(cnt no_input "$C")]"
  # ... und schnell umgesteckt auf ein einfaches Netzteil, ohne dass sie das Abstecken gesehen hat
  netz PD 5200000; volt 4350000; bis 10 zuletzt '--es cable limit .*--es extreme ok$' && ok || bad "g5: umgesteckt [$(status)]"; halt
  # g5b) Das Hilfsskript ist da, aber aus: Die App soll sagen, dass man es einschalten kann
  mkfake 3990000 4200000 0 Discharging -18000 0; sanft off; bg 1; bis 10 messungen 2; pumpe
  bis 10 hat '--es reason no_input .*--es charger trouble --es gentle off$' && ok || bad "g5b: [$(letzte)]"; halt
  # g5c) Ist es an, gilt derselbe Sprung nicht als Störung (die Pumpe läuft dann nicht)
  mkfake 3990000 4200000 0 Discharging -18000 0; sanft on; bg 1; bis 10 messungen 2; pumpe; bis 10 zuletzt '--es cable limit .*--es charger gentle' && ok || bad "g5c: [$(status)]"
  noch 2; hat no_input && bad "g5c: Warnung" || ok; halt; ohne_sanft
}

t_sanft5() {
  # g6) Schnellladegerät ohne Strom (Nacht zum 16.12.): schon ab der zweiten Messung, die Warnung kommt wie sonst nach fünf
  mkfake 3800000 4200000 1 Charging -17000 300000; netz PD_PPS 17700000; bg 1; bis 20 zuletzt '--es cable idle .*--es charger trouble$' && ok || bad "g6: [$(status)]"
  [ "$(grep -- '--es kind status' "$C" | head -1 | grep -c charger)" = 0 ] && ok || bad "g6: gleich bei der ersten Messung"
  bis 20 hat 'reason no_input'; [ "$(mess)" -ge 5 ] && hat '--es reason no_input .*--es charger trouble$' && ok || bad "g6: Warnung [$(letzte)]"
  strom 2000000 -1500000; bis 10 zuletzt '--es cable charging .*--es extreme ok$' && ok || bad "g6: lädt wieder [$(status)]"; halt
  # g7) derselbe Sprung wie in g5 an einem einfachen Netzteil: wie bisher
  conf "$LG"; mkfake 3990000 4200000 0 Discharging -18000 0; bg 1; bis 10 messungen 2; netz PD 5200000; kabel -18000 0; volt 4540000
  bis 10 zuletzt '--es cable limit .*--es extreme ok$' && ok || bad "g7: [$(status)]"; noch 2; hat no_input && bad "g7: Warnung" || ok; halt
  # g8) Das ruhige Laden ist an, aber es kommt kein Strom: die übliche Warnung
  conf ''; mkfake 3800000 4200000 1 Charging -17000 300000; netz PD_PPS 8800000; sanft on; bg 1; bis 20 hat '--es reason no_input .*--es charger gentle' && ok || bad "g8: [$(letzte)]"
  hat trouble && bad "g8: nennt es eine Störung des Ladegeräts" || ok; halt; ohne_sanft
}

t_sanft6() {
  # g9) gesprungen, angehalten, abgesteckt: Am nächsten Schnellladegerät zählt das alte nicht mehr
  conf "$LG"; mkfake 3990000 4200000 0 Discharging -18000 0; bg 1; bis 10 messungen 2; pumpe; bis 10 hat 'reason no_input' && sagt "paused at" && ok || bad "g9: Vorbedingung"
  abstecken; volt 3990000; netz Unknown 0; noch 2; : > "$C"; netz PD_PPS 8800000; kabel 300000 0; bis 10 hat '--es cable idle'; noch 2
  hat trouble || hat no_input && bad "g9: alter Sprung gilt weiter [$(status)]" || ok
  [ "$(cnt 'voltage jumped' "$CL")" = 1 ] && ok || bad "g9: Notiz ohne neuen Sprung [$(cat "$CL")]"; halt
  # g10) Nach dem Sprung kommt einmal Strom an: keine Störung. Gleich danach nicht mehr: wieder eine, ohne zweite Warnung.
  conf ''; mkfake 3990000 4200000 0 Discharging -18000 0; bg 2; bis 10 messungen 2; pumpe; bis 10 zuletzt '--es charger trouble$' && ok || bad "g10: Vorbedingung [$(status)]"
  noch 1; strom 2000000 -1500000; volt 4600000; bis 10 zuletzt '--es cable charging .*--es extreme ok$' && ok || bad "g10: Störung, obwohl es lädt [$(status)]"
  strom -18000 0; volt 4540000; bis 10 zuletzt '--es cable idle .*--es charger trouble$' && ok || bad "g10: kein Strom mehr [$(status)]"
  # ... und noch einmal nur in einer Messung: Erst zwei hintereinander heben die Störung auf
  noch 1; strom 2000000 -1500000; volt 4600000; bis 10 zuletzt '--es cable charging .*--es extreme ok$'; strom -18000 0; volt 4540000
  bis 10 zuletzt '--es cable idle .*--es charger trouble$' && ok || bad "g10: zwei einzelne Messungen mit Strom heben die Störung auf [$(status)]"
  [ "$(cnt 'reason no_input' "$C")" = 1 ] && ok || bad "g10: nicht genau eine Warnung [$(cnt no_input "$C")]"; halt
}

t_sanft7() {
  # g11) Sprung, während das Kabel schon steckte (Befund 14.12. 00:15)
  conf "$LG"; mkfake 4265000 4200000 1 Charging 300000 0; netz PD_PPS 17600000; bg 1; bis 10 messungen 2; volt 4530000
  bis 10 zuletzt '--es cable idle .*--es charger trouble$' && mal 1 'voltage jumped from 4265 to 4530' "$CL" && ok || bad "g11: [$(status)] [$(cat "$CL" 2>/dev/null)]"; halt
  # g12) Das Hilfsskript kommt dazu, während die Anzeige läuft: Ab der nächsten Messung (Takt 6 s) meldet sie auch dessen Zustände sofort
  conf ''; mkfake 4000000 4200000; bg 6; bis 10 messungen 1; sanft start; bis 15 zuletzt '--es gentle start$' && ok || bad "g12: nicht bemerkt [$(status)]"
  sleep 1; M=$(mess); sanft on; bis 3 zuletzt '--es gentle on$' && [ "$(mess)" = "$M" ] && ok || bad "g12: neuer Zustand nicht gleich gemeldet [$(status)]"; halt; ohne_sanft
  # g13) Beim Öffnen schreibt die App ihre Einstellungen unverändert neu. Mit Hilfsskript kommt sofort eine Antwort, ohne bleibt es still wie bisher.
  conf ''; mkfake 4000000 4200000; bg 30; bis 10 messungen 1; sleep 2; M=$(cnt '--es kind status' "$C"); conf ''; sleep 2
  [ "$(cnt '--es kind status' "$C")" = "$M" ] && ok || bad "g13: Antwort ohne Hilfsskript"; halt
  mkfake 4000000 4200000; sanft on; bg 30; bis 10 zuletzt '--es gentle on$'; sleep 2; M=$(( $(cnt '--es kind status' "$C") + 1 )); conf ''
  bis 4 mal $M '--es kind status' "$C" && [ "$(mess)" = 1 ] && zuletzt '--es gentle on$' && ok || bad "g13: keine Antwort [$(cnt '--es kind status' "$C") von $M]"; halt; ohne_sanft
}

rauf() { local x; for x in "$@"; do volt "$x"; noch 1; done; }                        # die Spannung steigt langsam, je Messung ein Schritt
ruhe() { strom 300000 300000; }                                                       # angehalten: Das Kabel versorgt nur das Handy
t_sanft8() {
  # g14) gesprungen und angehalten, danach lädt es dort doch normal: Ab der Grenze heißt es wieder "Ladegrenze erreicht"
  conf "$LG"; mkfake 3990000 4200000 0 Discharging -18000 0; bg 1; bis 10 messungen 2; pumpe; bis 10 zuletzt '--es cable idle .*--es charger trouble$' && ok || bad "g14: Vorbedingung [$(status)]"
  netz PD_PPS 8800000; ruhe; volt 4100000; bis 10 sagt "resumed at"; strom 1600000 -1500000; bis 10 zuletzt '--es cable charging .*--es extreme ok$'; rauf 4200000 4280000 4350000
  volt 4420000; bis 10 mal 2 "paused at" "$OUT"; ruhe; volt 4330000; noch 2
  zuletzt '--es cable limit .*--es extreme ok$' && ok || bad "g14: [$(status)]"; [ "$(cnt 'reason no_input' "$C")" = 1 ] && ok || bad "g14: noch eine Warnung"
  # ... springt es dann noch einmal, steht die Störung wieder da, ohne zweite Warnung
  volt 4100000; bis 10 mal 2 "resumed at" "$OUT"; noch 1; strom -18000 0; volt 4540000; bis 10 zuletzt '--es cable idle .*--es charger trouble$' && ok || bad "g14: zweiter Sprung [$(status)]"
  noch 2; [ "$(cnt 'reason no_input' "$C")" = 1 ] && ok || bad "g14: zweite Warnung beim selben Anstecken"; halt
  # g15) Ein Schnellladegerät, das auch ohne Hilfsskript gesund lädt: bis zur Grenze, Pause, weiter, abstecken, nie eine Störung
  mkfake 4000000 4200000 1 Charging 1600000 -1500000; netz PD_PPS 8800000; bg 1; bis 10 messungen 1; rauf 4100000 4200000 4280000 4350000; volt 4420000; bis 10 sagt "paused at"
  ruhe; volt 4330000; noch 2; zuletzt '--es cable limit .*--es extreme ok$' && ok || bad "g15: Pause [$(status)]"
  volt 4180000; bis 10 sagt "resumed at"; strom 1600000 -1500000; noch 2; abstecken; netz Unknown 0; noch 2
  hat '--es charger' || hat no_input && bad "g15: Störung am gesunden Ladegerät [$(grep -- 'charger\|no_input' "$C" | head -2)]" || ok; halt
}

t_sanft9() {
  # g16) Zuletzt ohne Kabel gemessen, dann lange am Schnellladegerät geschlafen: Es fließt Strom, also ist der Anstieg kein Sprung
  conf "$LG"; mkfake 3950000 4200000 0 Discharging -18000 0; bg 2; bis 10 messungen 1; noch 1; netz PD_PPS 8800000; volt 4450000; kabel 2500000 -2500000
  bis 10 sagt "paused at" && [ "$(cut -d';' -f7 "$LOG" | tail -n +2 | sort -n | uniq | grep -c '')" = 2 ] && ok || bad "g16: Vorbedingung [$(cat "$OUT")] [$(tail -3 "$LOG")]"
  ruhe; noch 1; zuletzt '--es cable limit .*--es extreme ok$' && ! hat no_input && ok || bad "g16: [$(status)]"; halt
  # g17) Fehlt die Art des Netzteils zwischendurch, gilt es weiter als dasselbe: Die Störung bleibt, keine zweite Warnung
  mkfake 3990000 4200000 0 Discharging -18000 0; bg 1; bis 10 messungen 2; pumpe; bis 10 hat 'reason no_input'; noch 1; : > "$C"; netz Unknown 5000000; noch 2; netz PD_PPS 17600000; noch 3
  hat '--es cable limit' && bad "g17: nennt es zwischendurch Ladegrenze" || ok; zuletzt '--es cable idle .*--es charger trouble$' && ! hat no_input && ok || bad "g17: [$(letzte)]"; halt
  # g18) Stirbt das Hilfsskript nach einem Sprung und misslingt gerade die Messung: Die Warnung kommt erst mit richtigen Werten
  mkfake 3990000 4200000 0 Discharging -18000 0; sanft on; bg 1; bis 10 messungen 2; pumpe; bis 10 zuletzt '--es charger gentle'; volt kaputt; bis 10 hat '--ei pct -1'; kill $SP; bis 10 zuletzt '--es gentle stopped$'; sleep 3
  hat '--es kind warn' && bad "g18: Warnung ohne Messwert [$(letzte)]" || ok
  volt 4540000; bis 10 hat '--es kind warn --es reason no_input --ei pct [1-9].*--es charger trouble' && ok || bad "g18: keine Warnung [$(letzte)]"; halt; ohne_sanft
}

frei() { [ "$(ladung)" = "$1" ]; }
t_sanft10() {
  # g19) dasselbe mit den Schaltern des Stock-Kernels: Sprung, dann lädt es normal bis zur Grenze
  conf "$LG"; mkfake 3990000 4200000 0 Discharging -18000 0; mkrestrict 0 3000000; bg 1; bis 10 messungen 2; pumpe
  bis 10 zuletzt '--es cable idle .*--es charger trouble$' && rstate 1/0 && ok || bad "g19: Sprung [$(status)] [$(rst)]"
  netz PD_PPS 8800000; ruhe; volt 4100000; bis 10 rstate 0/3000000; strom 1600000 -1500000; bis 10 zuletzt '--es cable charging .*--es extreme ok$'; rauf 4200000 4280000 4350000; volt 4420000; bis 10 rstate 1/0
  ruhe; volt 4330000; noch 2; zuletzt '--es cable limit .*--es extreme ok$' && ok || bad "g19: Grenze [$(status)]"; halt
  # g20) Sprung, und das Hilfsskript hat nichts eingestellt: Störung, mit seinem Grund. Beendet: ebenso.
  mkfake 3990000 4200000 0 Discharging -18000 0; sanft rom; bg 1; bis 10 messungen 2; pumpe
  for x in rom crash silent; do sanft $x; bis 10 zuletzt "--es cable idle .*--es charger trouble --es gentle $x\$" && ok || bad "g20: $x [$(status)]"; done
  kill $SP; bis 10 zuletzt '--es charger trouble --es gentle stopped$' && ok || bad "g20: beendet [$(status)]"; halt; ohne_sanft
  # g21) Das Hilfsskript stirbt im Alarm, und die Ladegrenze ist aus: Nach dem Abstecken gibt die Anzeige das Laden frei. Sonst lüde
  #      das Handy bis zum Neustart nirgends mehr.
  treiber_an; conf ''; mkfake 4000000 4200000 1 Charging -17000 300000; netz PD_PPS 17600000; strom_auf 0 7000000; echo 1 > "$NODE"; sanft alarm; bg 1; bis 10 messungen 1; strom_auf 1 0
  noch 1; kill $SP; bis 10 zuletzt '--es gentle stopped$'; noch 2; frei "0 1/0" && ok || bad "g21: am Schnellladegerät freigegeben [$(ladung)]"
  abstecken; netz Unknown 0; bis 10 frei "1 0/7000000" && ok || bad "g21: nach dem Abstecken nicht frei [$(ladung)]"; halt; ohne_sanft
  # ... ohne Hilfsskript bleibt eine fremde Sperre bei ausgeschalteter Ladegrenze, wie sie ist (so war es bisher)
  mkfake 4000000 4200000; bg 1; bis 10 messungen 1; strom_auf 1 0; noch 3; frei "0 1/0" && ok || bad "g21: fremde Sperre aufgehoben [$(ladung)]"; halt
}

t_ohne() {
  # u1) kein Ladeschalter (weder LineageOS noch Stock), Ladegrenze an -> genau ein Hinweis limit_unsupported,
  #     der Status meldet limit unsupported
  conf "$LG"; mkfake 4350000 4200000 1 Charging 2000000 -300000; rm -f "$NODE"; bg 1; bis 20 messungen 4
  [ "$(cnt '--es kind notice --es reason limit_unsupported' "$C")" = 1 ] && ok || bad "u1: nicht genau ein Hinweis"
  hat '--es cable charging --es limit unsupported' && ok || bad "u1: Status ohne limit unsupported [$(cat "$C")]"
  sagt "charge limit not supported on this device" && ok || bad "u1: Ausgabe [$(cat "$OUT")]"
  # Review-Befund 8: ein Hinweis vibriert nicht (mit der App v7 käme sonst eine Vibration ohne Meldung)
  hat '^cmd vibrator' && bad "u1: Hinweis hat vibriert" || ok; halt
  # u2) kein Ladeschalter, Ladegrenze aus -> kein Hinweis; der Status meldet trotzdem limit unsupported
  conf ''; mkfake 4000000 4200000; rm -f "$NODE"; bg 1; bis 20 messungen 2
  hat '--es kind notice' && bad "u2: Hinweis trotz ausgeschalteter Grenze" || ok
  hat '--es limit unsupported' && ok || bad "u2: Status ohne limit unsupported [$(cat "$C")]"; halt
}

t_strom1() {
  # q1) v7: Kabel erkannt, kein Eingangsstrom (Befund 01.12.) -> nach 5 Messungen genau eine Warnung no_input
  #     und genau eine Diagnosezeile in charging.log
  mkfake 4000000 4200000 1 Charging -17000; bg 1; bis 30 messungen 8
  [ "$(cnt '--es reason no_input' "$C")" = 1 ] && ok || bad "q1: nicht genau eine Warnung no_input [$(cnt no_input "$C")]"
  [ "$(cnt 'no input: usb_type=.*moisture=' "$CL")" = 1 ] && ok || bad "q1: Diagnosezeile [$(cat "$CL" 2>/dev/null)]"; halt
  # q2) nur 3 Messungen ohne Eingang, dann fließt Strom -> keine Warnung, keine Notiz
  mkfake 4000000 4200000 1 Charging -17000; bg 1; bis 20 messungen 3; strom 2000000 -1500000; noch 5
  hat no_input && bad "q2: Warnung trotz kurzem Einbruch" || ok
  [ -s "$CL" ] && bad "q2: Notiz trotz kurzem Einbruch [$(cat "$CL")]" || ok; halt
}
t_strom2() {
  # q3) Ladegrenze hat angehalten (4,35 V, Grenze 4,30 V), Eingang bei 0 -> keine Warnung no_input
  conf "$LG"; mkfake 4350000 4200000 1 Charging -17000; bg 1; bis 30 messungen 7
  hat no_input && bad "q3: Warnung während die Ladegrenze angehalten hat" || ok; halt
  # q4) wie q1, danach Kabel ab -> Abschlusszeile "cable unplugged"
  conf ''; mkfake 4000000 4200000 1 Charging -17000; bg 1; bis 30 hat no_input; abstecken; noch 2
  grep -q 'no input ended after [0-9]* readings: cable unplugged' "$CL" 2>/dev/null && ok || bad "q4: Abschlusszeile [$(cat "$CL" 2>/dev/null)]"; halt
  # q5) Review-Befund: fast voller Akku, Ladechip verweigert ("Not charging", Eingang 0, wie 28.11. 20:08) -> keine Warnung
  mkfake 4386000 4200000 1 "Not charging" -17000; bg 1; bis 30 messungen 7
  hat no_input && bad "q5: Fehlalarm bei fast vollem Akku" || ok
  [ -s "$CL" ] && bad "q5: Notiz bei fast vollem Akku [$(cat "$CL")]" || ok; halt
}

# --- v9: Sparstufen ---------------------------------------------------------------------------------------------------
klemmt() { echo 0 > "$NODE.fcc"; strom 255000 0; }   # In der Ladesoftware stehen 0 A: Das Kabel versorgt nur das Handy
t_strom3() {
  # q6) v9, Befund 27.12.: Im Akku kommt nichts an -> nach 2 Messungen die Freigabe noch einmal schicken; danach lädt es: keine Warnung
  treiber_an; conf "$LG"; mkfake 3950000 4200000 1 Charging 2817000 -2700000; quelle 3000000 Good; bg 1; bis 10 messungen 1
  klemmt; bis 10 fcc 12400000 && ok || bad "q6: Freigabe nicht noch einmal geschickt"
  strom 2817000 -2700000; noch 5
  hat no_input && bad "q6: Warnung, obwohl es wieder lädt" || ok
  [ "$(cnt 'no current into the battery: release sent again, usb_type=.*icl_ma=3000' "$CL")" = 1 ] && ok || bad "q6: Notiz [$(cat "$CL" 2>/dev/null)]"
  # q7) die Freigabe hilft nicht -> nach 5 Messungen genau eine Warnung; geschickt wird in dieser Zeit nur einmal
  klemmt; bis 30 hat no_input && ok || bad "q7: keine Warnung, obwohl im Akku nichts ankommt"; noch 3
  [ "$(cnt '--es reason no_input' "$C")" = 1 ] && [ "$(cnt 'release sent again' "$CL")" = 2 ] && ok || bad "q7: [$(cnt no_input "$C")] [$(cat "$CL")]"
  # Die Abschlusszeile nennt denselben Vorfall wie die erste Zeile
  abstecken; noch 2; grep -q ' no current into the battery ended after [0-9]* readings: cable unplugged' "$CL" && ok || bad "q7: Abschlusszeile [$(tail -1 "$CL")]"; halt
}
t_strom4() {
  # q8) Ladegrenze aus: Der Schalter gehört dann nicht der Anzeige. Sie warnt, schickt aber nichts.
  treiber_an; mkfake 3950000 4200000 1 Charging 2817000 -2700000; quelle 3000000 Good; bg 1; bis 10 messungen 1
  klemmt; bis 30 hat no_input && fcc 0 && ok || bad "q8: [$(cnt no_input "$C")] [$(cat "$NODE.fcc")]"; halt
  # q9) zu heiß zum Laden: Der Ladechip hält selbst an, neu anstecken hilft da nicht -> weder Freigabe noch Warnung
  conf "$LG"; mkfake 3950000 4200000 1 Charging 2817000 -2700000; quelle 3000000 Overheat; bg 1; bis 10 messungen 1
  klemmt; noch 7; hat no_input && bad "q9: Warnung bei Überhitzung" || ok; fcc 0 && ok || bad "q9: Freigabe bei Überhitzung"; halt
}
t_sparen() {
  # v1) Automatik an ab 20 %, Messwert 3,72 V (OCV 3733, Anzeige 20 %) -> Stufe 1
  mkfake 3720000 4200000; conf 'saver_enabled=1\nsaver_pct=20\n'; bg 1
  bis 10 ist "$STUFE1" && ok || bad "v1: Stufe 1 nicht vollständig [$(zustand)]"
  bis 10 meldet "on ok" && ok || bad "v1: Status [$(letzter)]"
  bis 10 guard_running "$PIDF.guard" && ok || bad "v1: kein Wächter"
  # v2) die Anzeige steigt ohne Laden (Erholung nach Last): erst ab 30 % ist Schluss
  volt 3750000; noch 6; ist "$STUFE1" && ok || bad "v2: bei 25 % schon aufgehört [$(zustand)]"
  volt 3900000; bis 20 ist "$NORMAL" && ok || bad "v2: nicht zurück [$(zustand)]"
  bis 10 meldet "off ok" && ok || bad "v2: Status [$(letzter)]"; halt
  # v3) Extrem ab 10 %, Sparen aus: 3,68 V (OCV 3693, Anzeige 10 %) -> Stufe 2. Dann lädt es mit 2 A -> nach einer Runde Schluss
  mkfake 3680000 4200000; conf 'extreme_enabled=1\nextreme_pct=10\n'; bg 1
  bis 10 ist "$STUFE2" && ok || bad "v3: Stufe 2 nicht vollständig [$(zustand)]"
  bis 10 meldet "extreme ok" && ok || bad "v3: Status [$(letzter)]"
  noch 4; ist "$STUFE2" && ok || bad "v3: Extrem hält keine vier Runden [$(zustand)] [$(cat "$OUT")]"
  kabel 2500000 -2000000; bis 10 ist "$NORMAL" && ok || bad "v3: beim Laden nicht aufgehört [$(zustand)]"
  bis 10 meldet "off ok" && ok || bad "v3: Status beim Laden [$(letzter)]"
  abstecken; noch 1; sv global.low_power | grep -q 0 && ok || bad "v3: Android hat den Energiesparmodus nach dem Abstecken zurückgeholt"
  bis 10 ist "$STUFE2" && ok || bad "v3: nach dem Abstecken unter der Schwelle nicht wieder Stufe 2 [$(zustand)]"; halt
  # v3b) beide Schwellen: bei 15 % Stufe 1, bei 10 % Stufe 2
  mkfake 3700000 4200000; conf 'saver_enabled=1\nsaver_pct=20\nextreme_enabled=1\nextreme_pct=10\n'; bg 1
  bis 10 ist "$STUFE1" && ok || bad "v3b: bei 15 % nicht Stufe 1 [$(zustand)]"
  volt 3660000; bis 20 ist "$STUFE2" && ok || bad "v3b: bei 10 % nicht Stufe 2 [$(zustand)]"; halt
}

t_weck() {
  # v4) Stufe 1 gilt, in der App ausschalten -> sofort alles zurück, nicht erst mit der nächsten Messung (Takt 30 s)
  mkfake 3720000 4200000; conf 'saver_enabled=1\nsaver_pct=20\n'; bg 30; bis 10 ist "$STUFE1" && ok || bad "v4: Vorbedingung [$(zustand)]"; sleep 1
  conf 'saver_enabled=0\n'; bis 10 ist "$NORMAL" && ok || bad "v4: nach dem Ausschalten nicht gleich zurück [$(zustand)]"
  # v4b) und wieder ein, mit höherer Schwelle
  conf 'saver_enabled=1\nsaver_pct=50\n'; bis 10 ist "$STUFE1" && ok || bad "v4b: nach dem Einschalten nicht gleich gespart [$(zustand)]"
  [ "$(mess)" = 1 ] && ok || bad "v4: ein Weckruf hat gemessen [$(mess) Messungen]"; halt
  # v5) fast leer (3,35 V), zehn schnelle Tipps: Ein Weckruf ist keine Messung -> kein Herunterfahren, eine Zeile in log.csv
  # Die ersten fünf fasst die Anzeige zusammen, die anderen kommen einzeln an: "aus" muss auch gelten, während "ein" noch schaltet
  mkfake 3350000 4200000; bg 30; bis 10 hat 'reason empty'; T0=$(date +%s); i=1
  while [ $i -le 10 ]; do conf "extreme_request=$(( i % 2 ))\nextreme_request_id=$(( T0 + i ))\n"; [ $i -le 5 ] && sleep 0.1 || sleep 0.4; i=$((i+1)); done
  bis 10 bearbeitet $(( T0 + 10 )) && ok || bad "v5: letzter Tipp nicht bearbeitet"; bis 8 ist "$NORMAL"; sleep 1
  hat '^svc power' && bad "v5: Tippen hat das Handy heruntergefahren" || ok
  [ "$(mess)" = 1 ] && ok || bad "v5: $(mess) statt 1 Messung in log.csv"
  ist "$NORMAL" && ok || bad "v5: letzter Wunsch (aus) gilt nicht [$(zustand)]"; halt
  # v5b) andere Dateien im selben Ordner wecken nicht
  mkfake 4000000 4200000; conf ''; bg 30; bis 10 messungen 1; sleep 1; n=$(cnt '' "$C"); : > "$DIR/conf/limit.state"; sleep 1
  [ "$(cnt '' "$C")" = "$n" ] && ok || bad "v5b: fremde Datei hat geweckt"; halt
}

bearbeitet() { grep -q "^req=$1\$" "$DIR/saver.state" 2>/dev/null; }                   # <nummer> – diesen Wunsch hat die Anzeige gelesen
wunsch() { conf "${2:-}extreme_request=$1\nextreme_request_id=$(date +%s)\n"; }       # <1 ein | 0 aus> [weitere einstellungen]
t_hand() {
  # v6) von Hand ein bei 80 %, ohne Automatik -> Stufe 2 innerhalb weniger Sekunden, von Hand aus -> normal
  mkfake 4180000 4200000; bg 30; bis 10 messungen 1; sleep 1
  wunsch 1; bis 10 ist "$STUFE2" && ok || bad "v6: von Hand ein [$(zustand)]"; bis 10 meldet "extreme ok" && ok || bad "v6: Status [$(letzter)]"
  sleep 1; wunsch 0; bis 10 ist "$NORMAL" && ok || bad "v6: von Hand aus [$(zustand)]"; bis 10 meldet "off ok" && ok || bad "v6: Status aus [$(letzter)]"; halt
  # v6b) ein alter Wunsch in der Datei (Neustart, wiederhergestellte App) schaltet nichts
  mkfake 4180000 4200000; conf "extreme_request=1\nextreme_request_id=$(( $(date +%s) - 600 ))\n"; bg 1; bis 20 messungen 2
  ist "$NORMAL" && ok || bad "v6b: alter Wunsch hat geschaltet [$(zustand)]"; halt
  # v6c) am Kabel lässt Android den Energiesparmodus nicht zu -> "ein" wird beantwortet, ändert aber nichts
  mkfake 4000000 4200000 1 Charging 500000 100000; fake_plug; bg 30; bis 10 messungen 1; sleep 1; : > "$C"
  wunsch 1; bis 10 meldet "off ok" && ok || bad "v6c: keine Antwort am Kabel [$(cat "$C")]"; ist "$NORMAL" && ok || bad "v6c: am Kabel geschaltet [$(zustand)]"; halt
  # v6d) gerade geladen, abgesteckt und sofort "ein" getippt, noch vor der nächsten Messung -> gilt
  mkfake 4000000 4200000 1 Charging 2500000 -2000000; fake_plug; conf ''; bg 30; bis 10 messungen 1; sleep 1; abstecken
  wunsch 1; bis 10 ist "$STUFE2" && ok || bad "v6d: Tipp gleich nach dem Abstecken verpufft [$(zustand)]"; halt
  # v6e) eigene App fehlt in Googles Liste -> nicht einschalten, genau ein Hinweis, Status app_missing; danach ergänzt -> geht
  mkfake 4000000 4200000; echo '<map></map>' > "$FL_PREFS"; conf ''; bg 1; bis 10 messungen 1
  wunsch 1; bis 10 hat 'reason extreme_app_missing' && ok || bad "v6e: kein Hinweis [$(cat "$C")]"; noch 2
  [ "$(cnt 'reason extreme_app_missing' "$C")" = 1 ] && ok || bad "v6e: nicht genau ein Hinweis"
  ist "$NORMAL" && meldet "off app_missing" && ok || bad "v6e: [$(zustand)] [$(letzter)]"
  hat 'update_flipendo_mode:i:1' && bad "v6e: trotzdem eingeschaltet" || ok
  echo '<map><boolean name="io.github.philpav.fallbackbatterygauge" value="true" /></map>' > "$FL_PREFS"
  sleep 1; wunsch 1; bis 10 ist "$STUFE2" && ok || bad "v6e: nach dem Ergänzen der Liste [$(zustand)]"; halt
  # v6f) die App wird entfernt oder ihr Speicher geleert, während Extrem von Hand läuft -> niemand könnte es mehr ausschalten: beenden
  mkfake 4000000 4200000; conf ''; bg 1; bis 10 messungen 1; wunsch 1; bis 10 ist "$STUFE2"; rm -f "$AKKU_SETTINGS"
  bis 10 ist "$NORMAL" && ok || bad "v6f: Extrem läuft ohne App weiter [$(zustand)]"; halt
}

t_laden() {
  # v12) schwaches Kabel: 200 mA netto zählen nicht -> die Stufe bleibt; zweimal 400 mA in Folge -> normal
  mkfake 3680000 4200000; conf 'saver_enabled=1\nsaver_pct=20\n'; bg 1; bis 10 ist "$STUFE1"; kabel 900000 -200000; noch 4
  [ "$(cpu) $(sv system.screen_off_timeout)" = "$CPU_SAVE 30000" ] && ok || bad "v12: schwaches Kabel hat die Stufe beendet [$(zustand)]"
  strom 1100000 -400000; bis 20 ist "$NORMAL" && ok || bad "v12: 400 mA netto beenden die Stufe nicht [$(zustand)]"
  [ "$(sv global.low_power_sticky)" = 0 ] && [ "$(sv global.low_power_sticky_auto_disable_level)" = null ] && ok || bad "v12: Android merkt sich den Energiesparmodus noch"
  # v12b) danach entlädt es am Kabel wieder: nach 5 Messungen gilt die Schwelle erneut, vorher nicht
  strom 300000 500000; noch 3; ist "$NORMAL" && ok || bad "v12b: zu früh wieder gespart [$(zustand)]"
  noch 5; [ "$(cpu)" = "$CPU_SAVE" ] && ok || bad "v12b: am entladenden Kabel nicht wieder gespart [$(zustand)]"; halt
  # v13) nur ein Kabel ohne Strom (25.12., weißes Anker-Kabel): Stufe 2 bleibt, danach ohne Kabel wieder vollständig
  mkfake 3680000 4200000; conf 'extreme_enabled=1\nextreme_pct=10\n'; bg 1; bis 10 ist "$STUFE2"; kabel -17000 400000; noch 3
  [ "$(fl) $(cpu)" = "on $CPU_SAVE" ] && ok || bad "v13: totes Kabel hat den Extrem-Modus beendet [$(zustand)]"
  abstecken; noch 2; ist "$STUFE2" && ok || bad "v13: nach dem Abstecken unvollständig [$(zustand)]"
  grep -q 'by the user' "$OUT" && bad "v13: das Kabel wurde als Wunsch des Nutzers gedeutet [$(cat "$OUT")]" || ok; halt
}

t_ausnahme() {
  # v7) der Nutzer schaltet Androids Energiesparmodus in Stufe 1 aus -> alles zurück, Pause bis zum nächsten Laden
  mkfake 3700000 4200000; conf 'saver_enabled=1\nsaver_pct=20\n'; bg 1; bis 10 ist "$STUFE1"; noch 1
  cmd power set-mode 0; bis 10 ist "$NORMAL" && ok || bad "v7: Bremsen bleiben [$(zustand)]"; noch 3
  ist "$NORMAL" && ok || bad "v7: trotz Pause wieder gespart [$(zustand)]"
  # ... auch über einen Neustart der Anzeige hinaus
  halt; bg 1; noch 3; ist "$NORMAL" && ok || bad "v7: Pause nach Neustart vergessen [$(zustand)]"
  # ... und spürbares Laden beendet sie
  kabel 2500000 -2000000; noch 2; abstecken; bis 10 ist "$STUFE1" && ok || bad "v7: Pause endet nicht mit dem Laden [$(zustand)]"; halt
  # v7b) von Hand aus schlägt die Automatik; Stufe 1 läuft weiter
  mkfake 3680000 4200000; conf 'saver_enabled=1\nsaver_pct=20\nextreme_enabled=1\nextreme_pct=10\n'; bg 1; bis 10 ist "$STUFE2"; noch 1
  wunsch 0 'saver_enabled=1\nsaver_pct=20\nextreme_enabled=1\nextreme_pct=10\n'; bis 10 ist "$STUFE1" && ok || bad "v7b: von Hand aus [$(zustand)]"
  noch 3; ist "$STUFE1" && ok || bad "v7b: Automatik hat wieder eingeschaltet [$(zustand)]"; halt
  # v7c) jemand stellt Googles eigene Auswahl während Stufe 2 um -> gilt wie "von Hand aus", der neue Wert bleibt
  mkfake 3680000 4200000; conf 'extreme_enabled=1\nextreme_pct=10\n'; bg 1; bis 10 ist "$STUFE2"; noch 1
  fl_select ask; bis 10 ist "$NORMAL" && ok || bad "v7c: [$(zustand)]"
  noch 2; [ "$(fl_sel) $(fl)" = "ask off" ] && ok || bad "v7c: neue Auswahl überschrieben [$(fl_sel) $(fl)]"; halt
  # v7d) die Datei mit der Auswahl fehlt, und die Einstellung dazu ist veraltet -> kein Grund, den Extrem-Modus zu beenden
  mkfake 3680000 4200000; conf 'extreme_enabled=1\nextreme_pct=10\n'; export FL_MODES="$FA/fehlt.xml"; bg 1; bis 10 ist "$STUFE2"; noch 4
  ist "$STUFE2" && ok || bad "v7d: veraltete Auskunft für einen Wunsch des Nutzers gehalten [$(zustand)]"; halt; export FL_MODES="$FA/modes.xml"
}

t_ende() {
  # v8) Modul im Root-Manager entfernt oder abgeschaltet -> sofort alles zurück, danach keine Stufe mehr
  mkfake 3680000 4200000; conf 'extreme_enabled=1\nextreme_pct=10\n'; bg 30; bis 10 ist "$STUFE2" && ok || bad "v8: Vorbedingung [$(zustand)]"; sleep 1
  : > "$AKKU_MODDIR/remove"; bis 10 ist "$NORMAL" && ok || bad "v8: nach dem Entfernen bleibt etwas verstellt [$(zustand)]"
  wunsch 1; sleep 2; ist "$NORMAL" && ok || bad "v8: trotz Entfernen wieder geschaltet [$(zustand)]"; halt; rm -f "$AKKU_MODDIR/remove"
  fehlt "$CLEAN" && ok || bad "v8: Aufräumskript bleibt liegen, obwohl alles zurückgenommen ist"
  # v8b) abgeschaltet, aber Googles App antwortet nicht -> sofort ein Skript für den nächsten Start; klappt es doch noch, ist es weg
  mkfake 3680000 4200000; conf 'extreme_enabled=1\nextreme_pct=10\n'; bg 2; bis 10 ist "$STUFE2"; : > "$FA/fl_dead"; : > "$AKKU_MODDIR/disable"
  bis 10 test -x "$CLEAN" && ok || bad "v8b: kein Skript für den nächsten Start"
  rm -f "$FA/fl_dead"; bis 10 ist "$NORMAL" && ok || bad "v8b: nicht zurückgenommen [$(zustand)]"
  bis 10 fehlt "$CLEAN" && ok || bad "v8b: Skript bleibt liegen"; halt; rm -f "$AKKU_MODDIR/disable"
  # v9) fünf Fehlmessungen in Folge -> alles zurück (vier nicht)
  mkfake 3700000 4200000; conf 'saver_enabled=1\nsaver_pct=20\n'; bg 1; bis 10 ist "$STUFE1"; volt garbage; sleep 2
  ist "$STUFE1" && ok || bad "v9: eine einzelne Fehlmessung beendet die Stufe [$(zustand)]"
  bis 30 ist "$NORMAL" && ok || bad "v9: nach fünf Fehlmessungen nicht zurück [$(zustand)]"; halt
  # v14) sauber beendet (TERM) -> alles zurück; hart beendet (kill -9) -> der Wächter räumt auf
  mkfake 3680000 4200000; conf 'extreme_enabled=1\nextreme_pct=10\n'; bg 30; bis 10 ist "$STUFE2"; sleep 1; P=$BG; kill $P
  bis 10 weg $P && ok || bad "v14: TERM wirkt nicht während des Wartens"; ist "$NORMAL" && ok || bad "v14: nach TERM [$(zustand)]"; halt
  export GUARD_INTERVAL=1; mkfake 3680000 4200000; bg 30; bis 10 ist "$STUFE2"; bis 10 guard_running "$PIDF.guard"; kill -9 $BG; BG=""
  bis 10 ist "$NORMAL" && ok || bad "v14: nach kill -9 hat der Wächter nicht aufgeräumt [$(zustand)]"; halt; unset GUARD_INTERVAL
}

t_haengt() {
  # v10) Googles App hängt -> keine App pausiert, Stufe 1 läuft, die Messungen gehen weiter, nach drei Versuchen ist Ruhe
  mkfake 3680000 4200000; : > "$FA/fl_hang"; conf 'saver_enabled=1\nsaver_pct=20\nextreme_enabled=1\nextreme_pct=10\n'; export SAVER_LIMIT=1; bg 1
  bis 15 sagt "extreme mode did not start" && ok || bad "v10: Fehler nicht bemerkt [$(cat "$OUT")]"
  bis 40 messungen 8 && ok || bad "v10: Messungen stocken [$(mess)]"
  [ "$(cnt "extreme mode did not start" "$OUT")" = 3 ] && ok || bad "v10: $(cnt "extreme mode did not start" "$OUT") statt 3 Versuche"
  # sie antwortet wieder: die nächste Runde bestätigt "aus"
  rm -f "$FA/fl_hang"; bis 15 meldet "on ok" && ok || bad "v10: Status [$(letzter)]"; ist "$STUFE1" && ok || bad "v10: Stufe 1 [$(zustand)]"; halt
  unset SAVER_LIMIT
}

t_uhr() {
  # v19) der Akku ist leer, und die Uhr wird eine Stunde zurückgestellt -> die zweite Messung kommt trotzdem, das Handy fährt herunter
  mkdir -p "$DIR/uhr"; echo 0 > "$DIR/uhr/zurueck"
  printf '#!/system/bin/sh\n[ "$*" = +%%s ] || exec /system/bin/date "$@"\necho $(( $(/system/bin/date +%%s) - $(cat "%s") ))\n' "$DIR/uhr/zurueck" > "$DIR/uhr/date"
  chmod 755 "$DIR/uhr/date"; mkfake 3350000 4200000; P=$PATH; PATH="$DIR/uhr:$PATH"; bg 4; PATH=$P
  bis 10 hat 'reason empty '; sleep 1; echo 3600 > "$DIR/uhr/zurueck"
  bis 15 hat '^svc power shutdown$' && ok || bad "v19: nach dem Zurückstellen der Uhr wird nicht mehr gemessen"; halt
}

t_ordner() {
  # v18) die Daten der App wurden gelöscht: Der beobachtete Ordner ist ein neuer -> ab der nächsten Messung weckt ein Tipp wieder
  mkfake 4000000 4200000; conf ''; bg 15; bis 10 messungen 1; sleep 1; rm -rf "$DIR/conf"; mkdir "$DIR/conf"; noch 1; sleep 1
  wunsch 1; bis 10 ist "$STUFE2" && ok || bad "v18: Tipp weckt nicht mehr [$(zustand)]"; halt
}

t_aussen() {
  # v15) der Wächter hat nach langem Hängen alles zurückgenommen, die Anzeige läuft aber wieder -> kein Wunsch des Nutzers, die Stufe
  #      gilt wieder (Durchsicht 25.12.: Danach wurde bis zum nächsten Laden nicht mehr gespart)
  mkfake 3680000 4200000; conf 'extreme_enabled=1\nextreme_pct=10\n'; bg 5; bis 10 ist "$STUFE2"; noch 1; sleep 1
  ( export SAVER_STATE="$DIR/saver.state" CPUFREQ="$F/devices/system/cpu/cpufreq"; . "$DIR/saver_lib.sh"; saver_reset )
  ist "$NORMAL" && ok || bad "v15: Vorbedingung [$(zustand)]"
  bis 15 ist "$STUFE2" && ok || bad "v15: Stufe nicht wieder da [$(zustand)]"
  sagt 'by the user' && bad "v15: dem Nutzer zugeschrieben [$(cat "$OUT")]" || ok; halt
  # v17) in Stufe 2 wird die eigene App aus Googles Liste genommen -> Extrem endet, sonst wären Zahl und Warnungen weg; ein Hinweis
  mkfake 3680000 4200000; bg 1; bis 10 ist "$STUFE2"; noch 1; echo '<map></map>' > "$FL_PREFS"
  bis 10 ist "$NORMAL" && ok || bad "v17: Extrem läuft weiter [$(zustand)]"; noch 2
  meldet "off app_missing" && [ "$(cnt 'reason extreme_app_missing' "$C")" = 1 ] && ok || bad "v17: Status [$(letzter)], $(cnt 'reason extreme_app_missing' "$C") Hinweise"; halt
}

t_warnung() {
  # v16) Warnung und neue Stufe in derselben Runde -> die Warnung bleibt bis zur nächsten Messung stehen; ein Weckruf meldet sofort
  mkfake 3700000 4200000; conf 'saver_enabled=1\nsaver_pct=15\n'; bg 30; bis 10 ist "$STUFE1"; sleep 1
  zeigt 'kind warn --es reason low' && ok || bad "v16: Warnung sofort ersetzt [$(letzte)]"
  conf 'saver_enabled=0\n'; bis 10 zeigt '--es saver off' && ok || bad "v16: Änderung in der App nicht gemeldet [$(letzte)]"; halt
  # v16b) Wunsch, aber die eigene App fehlt in Googles Liste -> erst die Antwort (Status), dann der Hinweis, und der bleibt stehen
  mkfake 4000000 4200000; echo '<map></map>' > "$FL_PREFS"; conf ''; bg 30; bis 10 messungen 1; sleep 1; : > "$C"
  wunsch 1; bis 10 hat 'reason extreme_app_missing'; sleep 1
  hat 'kind status' && zeigt 'kind notice --es reason extreme_app_missing' && ok || bad "v16b: Hinweis sofort ersetzt [$(cat "$C")]"; halt
  # v16c) Änderung, während die erste Runde noch läuft (die Meldung an die App dauert 2 s) -> gilt gleich danach, nicht erst nach 30 s
  mkfake 3700000 4200000; conf ''; mv "$FA/bin/am" "$FA/am.ok"; printf '#!/system/bin/sh\n"%s" "$@"\nsleep 2\n' "$FA/am.ok" > "$FA/bin/am"
  chmod 755 "$FA/bin/am"; bg 30; bis 10 hat 'kind status'; conf 'saver_enabled=1\nsaver_pct=20\n'
  bis 12 ist "$STUFE1" && ok || bad "v16c: Änderung in der ersten Runde verloren [$(zustand)]"; halt; mv "$FA/am.ok" "$FA/bin/am"
}

getan() { fehlt "$FA/lp_user" && fehlt "$FA/lp_armed" && fehlt "$FA/fl_user" && fehlt "$FA/lp_fl"; }      # der nachgestellte Nutzer hat gehandelt
mitten() { # <n> <stufe> – v21) der Nutzer schaltet Androids Energiesparmodus mitten in einem Durchlauf aus, vor der n-ten Abfrage
  # -> das gilt immer (echtes Android 26.12.: Zwischen zwei Abfragen fiel es nicht auf, die nächste Runde schaltete ihn wieder ein)
  mkfake 3700000 4200000; if [ "$2" = 1 ]; then conf 'saver_enabled=1\nsaver_pct=20\n'; else conf ''; fi
  bg 1; bis 10 messungen 1; if [ "$2" = 1 ]; then bis 10 ist "$STUFE1"; else wunsch 1; bis 10 ist "$STUFE2"; fi
  noch 1; echo "$1" > "$FA/lp_user"; bis 15 getan && ok || bad "v21 ($1): Vorbedingung"; noch 3
  ist "$NORMAL" && ok || bad "v21: vor Abfrage $1 ausgeschaltet, Stufe $2 gilt wieder [$(zustand)]"
  sagt 'battery saver turned off by the user' && ok || bad "v21: vor Abfrage $1 nicht als Wunsch erkannt [$(cat "$OUT")]"; halt
}
t_mitten1() {
  mitten 1 1; mitten 2 1
  # v25) die App speichert "ein", genau während die Anzeige die Einstellungen liest (vor dem 10. Zugriff auf die Datei) -> "ein"
  # (26.12.: Wunsch und Nummer stammten aus zwei Fassungen der Datei, aus "ein" wurde "aus")
  mkfake 4000000 4200000; conf ''; fake_conf "$AKKU_SETTINGS"; P=$PATH; PATH="$FA/lesen:$PATH"; bg 1; PATH=$P; bis 10 messungen 1
  printf 'extreme_request=1\nextreme_request_id=%s\n' "$(( $(date +%s) + 20 ))" > "$FA/conf_neu"; echo 10 > "$FA/conf_user"
  bis 30 fehlt "$FA/conf_neu" && ok || bad "v25: Vorbedingung"
  bis 20 ist "$STUFE2" && ok || bad "v25: aus dem Tipp auf ein wurde etwas anderes [$(zustand)] [$(cat "$OUT")]"; halt
}
t_mitten2() {
  mitten 3 2
  # v22) er stellt Googles Auswahl um, genau während die Anzeige nachfragt -> der Extrem-Modus endet und bleibt aus
  mkfake 3680000 4200000; conf 'extreme_enabled=1\nextreme_pct=10\n'; bg 1; bis 10 ist "$STUFE2"; noch 1; : > "$FA/fl_user"
  bis 20 getan && ok || bad "v22: Vorbedingung"; noch 2
  ist "$NORMAL" && [ "$(fl_sel)" = mild ] && ok || bad "v22: Umstellung überschrieben [$(zustand)] [$(fl_sel)]"; halt
}
t_mitten3() {
  # v23) er schaltet den Energiesparmodus aus, während der Extrem-Modus an der Schwelle gerade startet -> Pause, kein neuer Versuch
  mkfake 3680000 4200000; conf 'extreme_enabled=1\nextreme_pct=10\n'; : > "$FA/lp_fl"; bg 1; bis 15 getan && ok || bad "v23: Vorbedingung"; noch 3
  ist "$NORMAL" && sagt 'battery saver turned off by the user' && ok || bad "v23: gilt wieder [$(zustand)] [$(cat "$OUT")]"; halt
  # v24) ... oder während die Anzeige beim laufenden Extrem-Modus nachfragt
  mkfake 3680000 4200000; bg 1; bis 10 ist "$STUFE2"; noch 1; : > "$FA/lp_fl"; bis 20 getan && ok || bad "v24: Vorbedingung"; noch 3
  ist "$NORMAL" && sagt 'battery saver turned off by the user' && ok || bad "v24: gilt wieder [$(zustand)] [$(cat "$OUT")]"; halt
}

spart() { [ "$(cpu)" = "$CPU_SAVE" ]; }
t_start() {
  # v20) Googles App hängt beim Einschalten, und genau dann stirbt die Anzeige -> der Wächter läuft schon und räumt auf
  export GUARD_INTERVAL=1; mkfake 3680000 4200000; : > "$FA/fl_hang"; conf 'extreme_enabled=1\nextreme_pct=10\n'; bg 30; bis 10 spart
  bis 3 guard_running "$PIDF.guard" && ok || bad "v20: kein Wächter, solange der Extrem-Modus startet"
  kill -9 $BG; BG=""; rm -f "$FA/fl_hang"; bis 15 ist "$NORMAL" && ok || bad "v20: nicht aufgeräumt [$(zustand)]"; halt; unset GUARD_INTERVAL
}

# Ausnahmen von der Akku-Optimierung (v10): U und S sind ausgenommen, S wird später eine wichtige App
U=com.foo; S=com.foo.bar
liste() { LC_ALL=C sort "$FA/idle" | tr '\n' ' ' | sed 's/ $//'; }
ausgenommen() { [ "$(liste)" = "$1" ]; }                                             # <pakete> – genau diese
gemerkt() { sed -n 's/^exempt=//p' "$DIR/saver.state" 2>/dev/null; }
vergessen() { [ -z "$(gemerkt)" ]; }
stand() { [ "$(liste)|$(gemerkt)" = "$1" ]; }                                        # <ausgenommen>|<gemerkt>
stufe2() { conf "${1:-}"; bg 1; bis 10 messungen 1; [ -n "${1:-}" ] || wunsch 1; bis 10 ist "$STUFE2"; bis 3 ausgenommen ""; }   # [einstellungen]
t_akku1() {
  # v30) Extrem von Hand -> die pausierte App ist nicht mehr ausgenommen, auch wenn Android sie neu aufnimmt (Uhren-Apps bei jeder
  #      Verbindung). Von Hand aus -> alles wie vorher
  mkfake 4000000 4200000; fake_exempt $U; stufe2 && ok || bad "v30: noch ausgenommen [$(liste)] [$(zustand)]"
  noch 1; fake_exempt $U; noch 2; bis 10 ausgenommen "" && ok || bad "v30: neu aufgenommen und nicht wieder weggenommen [$(liste)]"
  ist "$STUFE2" && ok || bad "v30: Extrem läuft nicht weiter [$(zustand)]"
  wunsch 0; bis 10 ist "$NORMAL"; ausgenommen "$U" && ok || bad "v30: Ausnahme nicht zurückgegeben [$(liste)]"
  bis 10 vergessen && ok || bad "v30: noch gemerkt [$(gemerkt)]"; halt
  # v30b) S kommt während Stufe 2 in Googles Liste der wichtigen Apps -> nach höchstens fünf Runden wieder ausgenommen, U nicht
  mkfake 4000000 4200000; fake_exempt $U $S; stufe2; fake_wichtig $S; noch 5
  bis 10 stand "$S|$U" && ok || bad "v30b: [$(liste)] gemerkt [$(gemerkt)]"; halt
}
t_akku2() {
  # v30c) Extrem endet, Stufe 1 gilt weiter, und Android nimmt die Rückgabe gerade nicht an -> in einer der nächsten Runden nachgeholt
  C2='saver_enabled=1\nsaver_pct=20\nextreme_enabled=1\nextreme_pct=10\n'
  mkfake 3680000 4200000; fake_exempt $U; stufe2 "$C2"; noch 1; : > "$FA/idle_dead"; wunsch 0 "$C2"; bis 10 ist "$STUFE1"; noch 1
  [ "$(liste)$(gemerkt)" = $U ] && ok || bad "v30c: Vorbedingung [$(liste)] gemerkt [$(gemerkt)]"
  rm -f "$FA/idle_dead"; noch 1; bis 10 ausgenommen "$U" && ok || bad "v30c: nicht nachgeholt [$(liste)]"
  bis 10 vergessen && ist "$STUFE1" && ok || bad "v30c: gemerkt [$(gemerkt)] [$(zustand)]"; halt
  # v30e) am Kabel ohne Strom beendet Googles App Extrem selbst -> die Ausnahmen kommen zurück; nach dem Abstecken gilt Stufe 2 wieder
  mkfake 3680000 4200000; fake_exempt $U; stufe2 'extreme_enabled=1\nextreme_pct=10\n'; kabel -17000 400000; noch 1; rm -f "$FA/fl_on"; noch 5
  bis 10 ausgenommen "$U" && ok || bad "v30e: am Kabel nicht zurückgegeben [$(liste)] [$(zustand)]"
  abstecken; bis 10 ist "$STUFE2"; bis 10 ausgenommen "" && ok || bad "v30e: nach dem Abstecken noch ausgenommen [$(liste)] [$(zustand)]"; halt
}
t_akku3() {
  # v30d) Android speichert die zurückgegebene Ausnahme erst später -> die Kachel wartet nicht darauf, gemerkt bleibt sie aber so lange
  mkfake 4000000 4200000; fake_exempt $U; stufe2; noch 1; echo nie > "$FA/idle_spaet"; wunsch 0
  bis 20 meldet "off ok" && ok || bad "v30d: Status [$(letzter)]"; noch 2
  stand "$U|$U" && ok || bad "v30d: vor dem Speichern vergessen [$(liste)] gemerkt [$(gemerkt)]"
  sagt 'back to normal' || sagt 'could not undo' && bad "v30d: vor dem Speichern gemeldet [$(cat "$OUT")]" || ok
  fake_idle_save; noch 1; bis 10 vergessen && ok || bad "v30d: noch gemerkt [$(gemerkt)]"; noch 1
  [ "$(cnt 'back to normal' "$OUT")" = 1 ] && ! sagt 'could not undo' && ok || bad "v30d: Meldungen [$(cat "$OUT")]"; halt
  # v30f) vor dem Start ist noch eine Ausnahme offen (Neustart mitten in Stufe 2) -> die Anzeige gibt sie zurück; noch nicht gespeichert ist kein Fehler
  mkfake 4000000 4200000; fake_exempt $U; : > "$FA/idle"; fake_idle_save; echo "exempt=$U" > "$DIR/saver.state"; echo nie > "$FA/idle_spaet"
  conf ''; bg 1; bis 10 messungen 2; stand "$U|$U" && ! sagt 'could not undo' && ok || bad "v30f: [$(liste)] gemerkt [$(gemerkt)] [$(cat "$OUT")]"
  fake_idle_save; noch 1; bis 10 vergessen && ok || bad "v30f: noch gemerkt [$(gemerkt)]"; halt
}
t_akku4() {
  # v30g) das Modul wird in Stufe 2 abgeschaltet, und Android hat die Ausnahme noch nicht gespeichert -> so lange bleibt das Skript für den
  #       nächsten Start liegen: Startet das Handy vorher neu, gibt es sie noch einmal zurück
  mkfake 4000000 4200000; fake_exempt $U; stufe2; noch 1; echo nie > "$FA/idle_spaet"; : > "$AKKU_MODDIR/disable"
  bis 20 ist "$NORMAL"; noch 1; [ -x "$CLEAN" ] && stand "$U|$U" && ok || bad "v30g: [$(ls "$AKKU_SERVICED")] [$(liste)] gemerkt [$(gemerkt)]"
  fake_idle_save; noch 1; bis 10 fehlt "$CLEAN" && vergessen && ok || bad "v30g: Skript bleibt liegen, gemerkt [$(gemerkt)]"; halt; rm -f "$AKKU_MODDIR/disable"
}

# Energiesparmodus von Hand (v10). Wie die App: In der Datei stehen immer beide Wünsche, ihre Nummern wachsen.
WN=0; WS=0; WSN=0; WX=0; WXN=0
tipp() { # <spar|extrem> <1 ein | 0 aus> [weitere einstellungen]
  local n; n=$(date +%s); [ "$n" -gt $WN ] || n=$(( WN + 1 )); WN=$n
  if [ "$1" = spar ]; then WS=$2; WSN=$n; else WX=$2; WXN=$n; fi
  stelle "${3:-}"
}
stelle() { conf "$1saver_request=$WS\nsaver_request_id=$WSN\nextreme_request=$WX\nextreme_request_id=$WXN\n"; }   # <einstellungen>, die Wünsche bleiben
frisch() { mkfake "$1" 4200000; WS=0; WSN=0; WX=0; WXN=0; conf "$2"; }                                                # <vbat_uV> <einstellungen>
an() { # <name> <takt> [einstellungen] – Anzeige starten und den Energiesparmodus von Hand einschalten: Er muss gleich gelten
  WX=0; WXN=0; bg "$2"; bis 10 messungen 1; sleep 1; tipp spar 1 "${3:-}"; bis 10 ist "$STUFE1" && ok || bad "$1: von Hand ein [$(zustand)]"
}
A1='saver_enabled=1\nsaver_pct=20\n'; A2="${A1}extreme_enabled=1\nextreme_pct=10\n"
t_jetzt1() {
  # v31) 80 %, keine Automatik: ein und aus gelten sofort, nicht erst mit der nächsten Messung (Takt 30 s)
  mkfake 4180000 4200000; conf ''; an v31 30; bis 10 meldet "on ok" && ok || bad "v31: Status [$(letzter)]"
  bis 10 guard_running "$PIDF.guard" && ok || bad "v31: kein Wächter"
  sleep 1; tipp spar 0; bis 10 ist "$NORMAL" && ok || bad "v31: von Hand aus [$(zustand)]"; bis 10 meldet "off ok" && ok || bad "v31: Status aus [$(letzter)]"; halt
  # v31b) am Kabel lässt Android ihn nicht zu -> „ein“ wird beantwortet, ändert aber nichts. Läuft er schon, und das Kabel liefert zu
  #       wenig: aus geht auch dort, und nach dem Abstecken bleibt es dabei
  mkfake 4000000 4200000 1 Charging 500000 100000; fake_plug; conf ''; bg 30; bis 10 messungen 1; sleep 1; : > "$C"
  tipp spar 1; bis 10 meldet "off ok" && ok || bad "v31b: keine Antwort am Kabel [$(cat "$C")]"; ist "$NORMAL" && ok || bad "v31b: am Kabel geschaltet [$(zustand)]"; halt
  mkfake 4000000 4200000; conf ''; an v31b 1; kabel 900000 -200000; noch 3
  [ "$(cpu)" = "$CPU_SAVE" ] && ok || bad "v31b: ein schwaches Kabel hat ihn beendet [$(zustand)]"
  tipp spar 0; bis 10 ist "$NORMAL" && ok || bad "v31b: am Kabel nicht aus [$(zustand)]"; abstecken; noch 2
  ist "$NORMAL" && ok || bad "v31b: nach dem Abstecken wieder an [$(zustand)]"; halt
}
t_jetzt2() {
  # v31c) ein alter Wunsch in der Datei (wiederhergestellte App) schaltet nichts
  mkfake 4180000 4200000; conf "saver_request=1\nsaver_request_id=$(( $(date +%s) - 600 ))\n"; bg 1; bis 20 messungen 2
  ist "$NORMAL" && ok || bad "v31c: alter Wunsch hat geschaltet [$(zustand)]"; halt
  # v31d) Neustart: Er gilt weiter, auch weit über der Schwelle der Automatik. Laden beendet ihn, danach bringt ihn auch ein Neustart nicht zurück.
  mkfake 4180000 4200000; conf "$A1"; an v31d 1 "$A1"; halt; ist "$NORMAL" && ok || bad "v31d: beim Beenden nicht zurückgenommen [$(zustand)]"
  bg 1; bis 10 ist "$STUFE1" && ok || bad "v31d: nach dem Neustart vergessen [$(zustand)]"; noch 3; ist "$STUFE1" && ok || bad "v31d: hält nicht [$(zustand)]"
  kabel 2500000 -2000000; bis 10 ist "$NORMAL" && ok || bad "v31d: Laden beendet ihn nicht [$(zustand)]"
  noch 1; abstecken; noch 2; ist "$NORMAL" && ok || bad "v31d: nach dem Abstecken wieder an [$(zustand)]"
  halt; bg 1; noch 2; ist "$NORMAL" && ok || bad "v31d: nach dem Laden und einem Neustart wieder an [$(zustand)]"; halt
}
t_jetzt3() {
  # v31e) der Extrem-Modus darüber und wieder weg -> der Energiesparmodus läuft weiter, bis auch er ausgeschaltet wird
  mkfake 4180000 4200000; conf ''; an v31e 1; tipp extrem 1; bis 10 ist "$STUFE2" && ok || bad "v31e: Extrem darüber [$(zustand)]"; noch 2
  tipp extrem 0; bis 10 ist "$STUFE1" && ok || bad "v31e: nach dem Extrem-Modus [$(zustand)]"; noch 3; ist "$STUFE1" && ok || bad "v31e: hält nicht [$(zustand)]"
  tipp spar 0; bis 10 ist "$NORMAL" && ok || bad "v31e: nicht aus [$(zustand)]"; halt
  # v31f) die Automatik spart schon -> aus gilt bis zum nächsten Laden
  mkfake 3700000 4200000; conf "$A1"; bg 1; bis 10 ist "$STUFE1"; noch 1; tipp spar 0 "$A1"; bis 10 ist "$NORMAL" && ok || bad "v31f: nicht aus [$(zustand)]"
  noch 3; ist "$NORMAL" && ok || bad "v31f: die Automatik hat ihn wieder eingeschaltet [$(zustand)]"
  kabel 2500000 -2000000; noch 2; abstecken; bis 10 ist "$STUFE1" && ok || bad "v31f: die Pause endet nicht mit dem Laden [$(zustand)]"; halt
}
t_jetzt4() {
  # v31g) über der Schwelle ausgeschaltet -> die Automatik bleibt scharf und spart später von selbst; ebenso nach Androids eigenem Schalter
  mkfake 4180000 4200000; conf "$A1"; an v31g 1 "$A1"; tipp spar 0 "$A1"; bis 10 ist "$NORMAL"; noch 1
  volt 3700000; bis 20 ist "$STUFE1" && ok || bad "v31g: die Automatik bleibt nach dem Ausschalten stumm [$(zustand)]"; halt
  mkfake 4180000 4200000; conf "$A1"; an v31g 1 "$A1"; noch 1; cmd power set-mode 0; bis 10 ist "$NORMAL" && ok || bad "v31g: Androids Schalter [$(zustand)]"
  noch 2; ist "$NORMAL" && ok || bad "v31g: nach Androids Schalter wieder an [$(zustand)]"
  volt 3700000; bis 20 ist "$STUFE1" && ok || bad "v31g: die Automatik bleibt nach Androids Schalter stumm [$(zustand)]"; halt
}
t_jetzt5() {
  # v31h) Androids Energiesparmodus ist schon an (seine Kachel) -> das Modul bremst nicht von selbst mit. Ein bremst, aus heißt ganz aus.
  mkfake 4180000 4200000; conf ''; cmd power set-mode 1; bg 1; bis 10 messungen 2; ist "1 $CPU_FREE 60000 off" && ok || bad "v31h: eingemischt [$(zustand)]"
  tipp spar 1; bis 10 ist "$STUFE1" && ok || bad "v31h: ein [$(zustand)]"; tipp spar 0; bis 10 ist "$NORMAL" && ok || bad "v31h: aus heißt nicht aus [$(zustand)]"
  # ... und nach dem Laden kommt er nicht zurück
  cmd power set-mode 1; tipp spar 1; bis 10 ist "$STUFE1"; noch 1; kabel 2500000 -2000000; bis 10 ist "$NORMAL"; noch 1; abstecken; noch 2
  ist "$NORMAL" && ok || bad "v31h: kommt nach dem Laden wieder [$(zustand)]"; halt
  # v31i) beide Automatiken bei 10 %, mit Androids Schalter ausgeschaltet -> „Energiesparmodus jetzt“ bringt nur ihn zurück, nicht den Extrem-Modus
  mkfake 3680000 4200000; conf "$A2"; bg 1; bis 10 ist "$STUFE2"; noch 1; cmd power set-mode 0; bis 10 ist "$NORMAL" && ok || bad "v31i: Vorbedingung [$(zustand)]"
  tipp spar 1 "$A2"; bis 10 ist "$STUFE1" && ok || bad "v31i: ein [$(zustand)]"; noch 3; ist "$STUFE1" && ok || bad "v31i: der Extrem-Modus kam ungefragt dazu [$(zustand)]"; halt
}
t_jetzt6() {
  # v31j) der Extrem-Modus geht nicht, weil die eigene App in Googles Liste fehlt -> der Energiesparmodus läuft weiter
  mkfake 4000000 4200000; echo '<map></map>' > "$FL_PREFS"; conf ''; an v31j 1; noch 1; : > "$C"; tipp extrem 1
  bis 10 hat 'reason extreme_app_missing'; noch 2; ist "$STUFE1" && meldet "on app_missing" && ok || bad "v31j: [$(zustand)] [$(letzter)]"
  hat '^cmd power set-mode 0' && bad "v31j: dazwischen kurz ausgeschaltet" || ok; halt
  # v31l) Googles Extrem-Modus fehlt, seine Automatik steht aber noch in den Einstellungen und verlangt ihn -> der Energiesparmodus gilt
  mkfake 3680000 4200000; : > "$FA/no_fl"; conf 'extreme_enabled=1\n'; an v31l 1 'extreme_enabled=1\n'; noch 2
  ist "$STUFE1" && meldet "on unsupported" && ok || bad "v31l: [$(zustand)] [$(letzter)]"; halt
  # v31k) die App wird entfernt, oder das Modul wird abgeschaltet -> Schluss, auch wenn das Modul gleich wieder eingeschaltet wird
  mkfake 4000000 4200000; conf ''; an v31k 1; rm -f "$AKKU_SETTINGS"; bis 10 ist "$NORMAL" && ok || bad "v31k: läuft ohne App weiter [$(zustand)]"; halt
  mkfake 4000000 4200000; conf ''; an v31k 1; : > "$AKKU_MODDIR/disable"; bis 10 ist "$NORMAL" && ok || bad "v31k: Modul abgeschaltet [$(zustand)]"
  rm -f "$AKKU_MODDIR/disable"; noch 3; ist "$NORMAL" && ok || bad "v31k: von selbst wieder an [$(zustand)]"; halt
}

t_jetzt7() {
  # v31m) Androids Kachel war zuerst an, die Automatik kam dazu, dann ein Kabel ohne Strom: aus gilt auch nach dem Abstecken
  mkfake 3740000 4200000; conf "$A1"; cmd power set-mode 1; bg 1; bis 10 messungen 2; volt 3700000; bis 30 ist "$STUFE1" && ok || bad "v31m: Vorbedingung [$(zustand)]"
  kabel -17000 300000; noch 3; tipp spar 0 "$A1"; bis 10 ist "$NORMAL" && ok || bad "v31m: am Kabel nicht aus [$(zustand)]"; abstecken; noch 2
  ist "$NORMAL" && ok || bad "v31m: Androids Energiesparmodus kommt nach dem Abstecken zurück [$(zustand)]"; halt
  # v31n) von Hand ein, dann kommt ein Akku hinein, den Android lesen kann -> das Modul beendet sich und schaltet ihn auch beim nächsten Start nicht ein
  mkfake 4180000 4200000; conf ''; an v31n 1; halt; echo 4170000 > "$F/class/power_supply/battery/voltage_now"; run 30 1
  sagt 'battery readable again' && ist "$NORMAL" && ok || bad "v31n: [$(cat "$OUT")] [$(zustand)]"
  : > "$C"; run 30 1; sagt 'battery readable again' && ! hat '^cmd power set-mode 1' && ok || bad "v31n: schaltet ihn bei jedem Start kurz ein [$(cat "$OUT")]"
}

# Wann endet eine Pause (v10)? Nach dem Ausschalten durch den Nutzer wartet die Automatik. Sie darf aber nicht über das nächste Laden
# hinaus stumm bleiben, auch wenn das Modul es nicht gesehen hat. Bei 300 mA zeigt das Handy hier:
P10=3680000; P15=3700000; P20=3720000; P25=3740000; P35=3787000; P40=3806000; P80=4180000
A3='saver_enabled=1\nsaver_pct=20\nextreme_enabled=1\nextreme_pct=50\n'
prozent() { bis 30 zeigt "--ei pct $1 "; }
pause_bei() { # <name> <vbat_uV> <einstellungen> – Die Automatik spart, der Nutzer schaltet mit Androids Schalter alles aus
  frisch "$2" "$3"; bg 1; bis 15 sagt 'saver: stage'; noch 2; cmd power set-mode 0; bis 10 ist "$NORMAL"; noch 2
  ist "$NORMAL" && sagt 'pausing until charged' && ok || bad "$1: Vorbedingung [$(zustand)] [$(cat "$OUT")]"
}
extrem_aus_bei_10() { # <name> – beide Automatiken sparen, der Nutzer schaltet nur den Extrem-Modus aus
  frisch $P10 "$A2"; bg 1; bis 15 ist "$STUFE2"; noch 1; tipp extrem 0 "$A2"; bis 10 ist "$STUFE1" && ok || bad "$1: Vorbedingung [$(zustand)]"; noch 1
}
t_pause1() {
  # v32) bei ausgeschaltetem Handy geladen -> die Automatik spart beim nächsten Mal wieder
  pause_bei v32 $P15 "$A1"; halt; volt $P80; bg 1; noch 2; ist "$NORMAL" && ok || bad "v32: bei 80 % [$(zustand)]"
  volt $P15; bis 30 ist "$STUFE1" && ok || bad "v32: nach dem Laden bei ausgeschaltetem Handy stumm [$(zustand)]"; halt
}
t_pause2() {
  # v32b) kabellos geladen, ohne Neustart und nur um 15 Punkte: Bei 35 % wäre auch die Stufe selbst zu Ende, also ist es die Pause
  pause_bei v32b $P20 "$A1"; volt $P35; prozent 35 && ok || bad "v32b: Anzeige [$(letzte)]"
  volt $P15; bis 30 ist "$STUFE1" && ok || bad "v32b: nach dem kabellosen Laden stumm [$(zustand)]"; halt
}
t_pause3() {
  # v32c) Schwelle 50 %, bei 40 % ausgeschaltet, auf 15 % gefallen, dann nur auf 40 % geladen -> sie spart gleich weiter, wie nach dem
  #       Abstecken. Eine neue Pause danach gilt wieder: Der alte Tiefststand zählt nicht mehr.
  A5='saver_enabled=1\nsaver_pct=50\n'
  pause_bei v32c $P40 "$A5"; volt $P15; prozent 15; halt; volt $P40; bg 1; bis 20 ist "$STUFE1" && ok || bad "v32c: von 15 auf 40 % geladen, trotzdem stumm [$(zustand)]"
  noch 1; cmd power set-mode 0; bis 10 ist "$NORMAL"; noch 3; ist "$NORMAL" && ok || bad "v32c: die nächste Pause hält nicht [$(zustand)] [$(cat "$OUT")]"; halt
}
t_pause4() {
  # v32d) nicht geladen, nur erholt (15 -> 25 %, die Schwelle ist 20) und neu gestartet -> die Pause gilt weiter
  pause_bei v32d $P15 "$A1"; halt; volt $P25; bg 1; prozent 25 && ok || bad "v32d: Anzeige [$(letzte)]"; noch 2
  volt $P15; prozent 15; noch 2; ist "$NORMAL" && ok || bad "v32d: die Pause endete ohne Laden [$(zustand)]"; halt
}
t_pause5() {
  # v33) in der Pause einen niedrigeren Stand gewählt -> nicht sofort, aber dort spart er
  pause_bei v33 $P15 "$A1"; stelle 'saver_enabled=1\nsaver_pct=10\n'; noch 3; ist "$NORMAL" && ok || bad "v33: spart über dem neuen Stand [$(zustand)]"
  volt $P10; bis 30 ist "$STUFE1" && ok || bad "v33: am neu gewählten Stand stumm [$(zustand)]"; halt
}
t_pause6() {
  # v33b) beide Automatiken. Die eine auszuschalten bringt nicht die andere in Gang. Wieder ein: Für sie ist die Pause vorbei, für die andere nicht.
  pause_bei v33b $P10 "$A2"; stelle 'saver_enabled=0\nsaver_pct=20\nextreme_enabled=1\nextreme_pct=10\n'; noch 3
  ist "$NORMAL" && ok || bad "v33b: Energiesparmodus-Automatik aus, und der Extrem-Modus springt an [$(zustand)]"
  stelle "$A2"; bis 10 ist "$STUFE1" && ok || bad "v33b: wieder eingeschaltet, trotzdem stumm [$(zustand)]"; noch 3
  ist "$STUFE1" && ok || bad "v33b: der Extrem-Modus kam ungefragt dazu [$(zustand)]"; halt
}
t_pause7() {
  # v33c) dasselbe umgekehrt
  pause_bei v33c $P10 "$A2"; stelle "${A1}extreme_enabled=1\nextreme_pct=5\n"; noch 3
  ist "$NORMAL" && ok || bad "v33c: spart über dem neuen Stand [$(zustand)]"
  stelle "${A1}extreme_enabled=0\nextreme_pct=10\n"; noch 2; ist "$NORMAL" && ok || bad "v33c: Extrem-Automatik aus, und der Energiesparmodus springt an [$(zustand)]"
  stelle "$A2"; bis 10 ist "$STUFE2" && ok || bad "v33c: neu gewählt, trotzdem stumm [$(zustand)]"; halt
}
t_pause8() {
  # v34) Extrem von Hand aus und gleich danach das Handy ausgeschaltet und geladen -> die Extrem-Automatik gilt beim nächsten Mal wieder
  extrem_aus_bei_10 v34; halt; volt $P80; bg 1; noch 2; volt $P10
  bis 30 ist "$STUFE2" && ok || bad "v34: nach dem Laden bei ausgeschaltetem Handy stumm [$(zustand)]"; halt
  # v34b) nur erholt (10 -> 25 %) -> Extrem bleibt aus. Neu eingeschaltet, gilt seine Automatik wieder.
  extrem_aus_bei_10 v34b; volt $P25; prozent 25; noch 1; volt $P10; prozent 10; noch 2; ist "$STUFE1" && ok || bad "v34b: Extrem kam ohne Laden zurück [$(zustand)]"
  stelle "${A1}extreme_enabled=0\nextreme_pct=10\n"; noch 2; stelle "$A2"; bis 10 ist "$STUFE2" && ok || bad "v34b: neu eingeschaltet, trotzdem stumm [$(zustand)]"; halt
}
t_pause9() {
  # v35) Extrem ginge ab 50 % von selbst, ist aber von Hand aus oder fehlt auf dem Gerät. Bei 40 % den Energiesparmodus ein und wieder aus:
  #      Dafür war keine Automatik an der Reihe, also spart sie bei 20 % trotzdem.
  frisch $P40 "$A3"; bg 1; bis 15 ist "$STUFE2"; noch 1; tipp extrem 0 "$A3"; bis 10 ist "$NORMAL" && ok || bad "v35: Vorbedingung [$(zustand)]"; noch 2
  tipp spar 1 "$A3"; bis 10 ist "$STUFE1"; noch 2; tipp spar 0 "$A3"; bis 10 ist "$NORMAL"; noch 1
  volt $P15; bis 30 ist "$STUFE1" && ok || bad "v35: die Automatik ist stumm, Extrem war von Hand aus [$(zustand)]"; halt
  frisch $P40 "$A3"; : > "$FA/no_fl"; bg 1; bis 10 messungen 3; tipp spar 1 "$A3"; bis 10 ist "$STUFE1"; noch 2; tipp spar 0 "$A3"; bis 10 ist "$NORMAL"; noch 1
  volt $P15; bis 30 ist "$STUFE1" && ok || bad "v35: die Automatik ist stumm, Extrem gibt es hier nicht [$(zustand)]"; halt
}

t_pause10() {
  # v32e) Die Automatik spart seit 20 %, der Stand ist auf 25 % gestiegen. Dort läuft sie noch, also pausiert Ausschalten sie auch dort.
  frisch $P15 "$A1"; bg 1; bis 15 ist "$STUFE1"; volt $P25; prozent 25; noch 1; ist "$STUFE1" && ok || bad "v32e: Vorbedingung [$(zustand)]"
  tipp spar 0 "$A1"; bis 10 ist "$NORMAL" && ok || bad "v32e: nicht aus [$(zustand)]"; noch 3; ist "$NORMAL" && ok || bad "v32e: kommt gleich wieder [$(zustand)]"
  volt $P15; prozent 15; noch 2; ist "$NORMAL" && ok || bad "v32e: die Pause hält nicht [$(zustand)]"; halt
}

t_app() {
  # e) Status-Benachrichtigung kommt von der echten App (Zahl in der Statusleiste). Vorher die echte Anzeige stoppen und
  #    aufräumen, dann einen Wert prüfen, den nur dieser Lauf erzeugt (4,31 V · kein Kabel).
  AP=io.github.philpav.fallbackbatterygauge; PATH=${PATH#"$FA/bin:"}
  WAS=0; akku_running $LIVE/pid && WAS=1; AKKU_DIR=$LIVE sh $LIVE/stop.sh >/dev/null 2>&1
  am broadcast -f 0x20 -n $AP/.UpdateReceiver -a $AP.UPDATE --es kind cancel >/dev/null 2>&1; sleep 2
  cmd notification list 2>/dev/null | grep -q "|$AP|1|" && bad "e: Vorbedingung, alte Status-Benachrichtigung noch da" || ok
  mkfake 4300000 4200000; bg 3
  da() { dumpsys notification --noredact 2>/dev/null | grep -A40 "pkg=$AP " | grep -q -E "4[.,]31 V"; }
  bis 15 da && ok || bad "e: keine Status-Benachrichtigung der App mit den Werten dieses Laufs"; halt
  am broadcast -f 0x20 -n $AP/.UpdateReceiver -a $AP.UPDATE --es kind cancel >/dev/null 2>&1
  # ohne die Test-Einstellungen neu starten (die exportierten Variablen würden sonst vererbt)
  [ $WAS = 1 ] && env -u AKKU_DIR -u PIDF -u LOG -u CHARGING_LOG -u AKKU_SETTINGS -u AKKU_MODDIR -u AKKU_SERVICED -u FL_PREFS -u FL_MODES -u IDLE_FILE -u SAVER_BUSYBOX -u SAVER_PAUSE \
    -u GENTLE_DIR sh $LIVE/start.sh >/dev/null 2>&1
}

"t_$GRP"; halt
echo "ERG $pass $fail"
