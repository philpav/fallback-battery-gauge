#!/system/bin/sh
# Prüfungen a, b, d für akkuanzeige.sh (Task 3) – läuft auf dem Handy als root.
DIR=/data/local/tmp/akkuanzeige; F=$DIR/fake; pass=0; fail=0
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
mkfake() { # <vbat_uV> <android_voltage_now_uV> [usb_online status iin_uA]
  rm -rf $F; mkdir -p "$F/bus/iio/devices/iio:device0" $F/class/power_supply/usb $F/class/power_supply/battery
  I="$F/bus/iio/devices/iio:device0"
  echo "$1" > $I/in_voltage_pm8550b_vbat_sns_qbg_input
  echo 300000 > $I/in_current_pm8550b_ichg_fb_input
  echo "${5:--18000}" > $I/in_current_pm8550b_iin_fb_input
  echo "${3:-0}" > $F/class/power_supply/usb/online
  echo "${4:-Discharging}" > $F/class/power_supply/battery/status
  echo "$2" > $F/class/power_supply/battery/voltage_now
}
# Ersatz für svc/cmd/am/pm: protokolliert Aufrufe statt das Handy herunterzufahren, zu vibrieren
# oder Benachrichtigungen zu posten. mkfakebin fail: am meldet einen Fehler (App fehlt).
FB=$DIR/fakebin
mkfakebin() {
  rm -rf $FB; mkdir -p $FB
  for c in svc cmd am; do printf '#!/system/bin/sh\necho "%s $*" >> %s/calls\n' $c $FB > $FB/$c; done
  [ "$1" = fail ] && printf '#!/system/bin/sh\necho "Error: am broadcast failed" >&2\nexit 1\n' > $FB/am
  printf '#!/system/bin/sh\n' > $FB/pm
  chmod 755 $FB/svc $FB/cmd $FB/am $FB/pm; : > $FB/calls
}
line() { grep -n -- "$1" $FB/calls | head -1 | cut -d: -f1; }   # erste Zeilennummer eines Aufrufs
# a) --once mit echten Sensoren
out=$(sh $DIR/akkuanzeige.sh --once 2>&1); t=$(echo "$out" | head -1)
case "$t" in "approx. "[0-9]*" % · "*) ok ;; *) bad "a: Zeile [$t]" ;; esac
echo "  a) $t"
# b) kaputter Sensorwert
mkfake garbage 4200000
t=$(sh $DIR/akkuanzeige.sh --once --sysroot $F 2>&1 | head -1)
[ "$t" = "reading failed" ] && ok || bad "b: Titel [$t]"
# b2) numerisch, aber unmöglich (0 V)
mkfake 0 4200000
t=$(sh $DIR/akkuanzeige.sh --once --sysroot $F 2>&1 | head -1)
[ "$t" = "reading failed" ] && ok || bad "b2: Titel [$t]"
# d) Akku wieder lesbar -> Selbstabschaltung nach 3 Durchläufen
mkfake 4300000 4290000
out=$(INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 30 sh $DIR/akkuanzeige.sh --sysroot $F 2>&1 | tail -1)
[ "$out" = "battery readable again: display stopped" ] && ok || bad "d: Ausgabe [$out]"
# i) Android meldet einen anderen festen Unsinnswert (0) -> darf NICHT abschalten
mkfake 4300000 0
out=$(INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 8 sh $DIR/akkuanzeige.sh --sysroot $F 2>&1 | tail -1)
[ "$out" != "battery readable again: display stopped" ] && ok || bad "i: hat bei Android-Wert 0 abgeschaltet"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
# j) Fehler 28.11. 22:51: echte Spannung 4,25 V, Android fest 4200 mV -> darf NICHT abschalten
mkfake 4250000 4200000
out=$(INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 8 sh $DIR/akkuanzeige.sh --sysroot $F 2>&1 | tail -1)
[ "$out" != "battery readable again: display stopped" ] && ok || bad "j: hat bei festen 4200 mV abgeschaltet"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
# k) Entladetest 29.11.: 3,35 V, lädt nicht -> erst Warnung mit Vibration, einen Durchlauf später sauber herunterfahren
mkfake 3350000 4200000; mkfakebin
out=$(PATH=$FB:$PATH INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 15 sh $DIR/akkuanzeige.sh --sysroot $F 2>&1 | tail -1)
[ "$out" = "battery empty: shutting down" ] && ok || bad "k: Ausgabe [$out]"
v=$(line 'cmd vibrator'); s=$(line '^svc power shutdown$'); w=$(line '^am broadcast .*--es kind warn --es reason empty')
[ -n "$v" ] && [ -n "$s" ] && [ "$v" -lt "$s" ] && ok || bad "k: keine Vibration vor dem Herunterfahren [$(cat $FB/calls)]"
[ "$(grep -c '^svc power shutdown$' $FB/calls)" = 1 ] && ok || bad "k: kein/mehrfaches Herunterfahren [$(cat $FB/calls)]"
[ -n "$w" ] && [ -n "$s" ] && [ "$w" -lt "$s" ] && ok || bad "k: keine Warnung an die App vor dem Herunterfahren [$(cat $FB/calls)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
# k2) wie k, aber die App fehlt (am schlägt fehl) -> Vibration und Herunterfahren trotzdem
mkfake 3350000 4200000; mkfakebin fail
out=$(PATH=$FB:$PATH INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 15 sh $DIR/akkuanzeige.sh --sysroot $F 2>&1 | tail -1)
[ "$out" = "battery empty: shutting down" ] && ok || bad "k2: Ausgabe [$out]"
v=$(line 'cmd vibrator'); s=$(line '^svc power shutdown$')
[ -n "$v" ] && [ -n "$s" ] && [ "$v" -lt "$s" ] && ok || bad "k2: keine Vibration vor dem Herunterfahren [$(cat $FB/calls)]"
[ "$(grep -c '^svc power shutdown$' $FB/calls)" = 1 ] && ok || bad "k2: kein/mehrfaches Herunterfahren [$(cat $FB/calls)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
# l) 3,35 V, aber es lädt (Kabel, 2 A Eingang) -> NICHT herunterfahren
mkfake 3350000 4200000 1 Charging 2000000; mkfakebin
PATH=$FB:$PATH INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 6 sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1
grep -q '^svc power' $FB/calls && bad "l: beim Laden heruntergefahren" || ok
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
# n) Protokoll 2: Status mit Zahlen und Kennungen statt Text (4,30 V, 300 mA -> OCV 4313, 90 %)
mkfake 4300000 4200000; mkfakebin
PATH=$FB:$PATH INTERVAL=5 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 3 sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1
grep -q -- '--es kind status --ei pct 90 --ei mv 4313 --es cable none' $FB/calls && ok || bad "n: Status [$(cat $FB/calls)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
# n2) Fehlmessung: pct und mv -1
mkfake garbage 4200000; mkfakebin
PATH=$FB:$PATH INTERVAL=5 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 3 sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1
grep -q -- '--es kind status --ei pct -1 --ei mv -1 --es cable none' $FB/calls && ok || bad "n2: Fehlmessung [$(cat $FB/calls)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
# o) unter 20 %: Warnung mit Kennung low (3,70 V -> OCV 3713, 15 %)
mkfake 3700000 4200000; mkfakebin
PATH=$FB:$PATH INTERVAL=5 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 3 sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1
grep -q -- '--es kind warn --es reason low --ei pct 15 --ei mv 3713' $FB/calls && ok || bad "o: Warnung [$(cat $FB/calls)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
rm -rf $FB
# e) Status-Benachrichtigung kommt von der App (Zahl in der Statusleiste), nicht von Termux.
#    Review I2: vorher Live-Anzeige stoppen und aufräumen (i/j posten über die echte App), dann einen
#    Wert prüfen, den nur dieser Lauf erzeugt (4,31 V · kein Kabel).
AP=io.github.philpav.fallbackbatterygauge
. $DIR/akku_lib.sh
WAS=0; akku_running $DIR/pid && WAS=1; sh $DIR/stop.sh >/dev/null 2>&1
am broadcast -f 0x20 -n $AP/.UpdateReceiver -a $AP.UPDATE --es kind cancel >/dev/null 2>&1; sleep 2
cmd notification list 2>/dev/null | grep -q "|$AP|1|" && bad "e: Vorbedingung, alte Status-Benachrichtigung noch da" || ok
mkfake 4300000 4200000
INTERVAL=3 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1 &
sleep 8
dumpsys notification --noredact 2>/dev/null | grep -A40 "pkg=$AP " | grep -q -E "4[.,]31 V" && ok || bad "e: keine Status-Benachrichtigung der App mit den Werten dieses Laufs"
kill "$(cat $DIR/pid.test 2>/dev/null)" 2>/dev/null; sleep 1
am broadcast -f 0x20 -n $AP/.UpdateReceiver -a $AP.UPDATE --es kind cancel >/dev/null 2>&1
rm -rf $F $DIR/pid.test $DIR/log.test.csv
[ $WAS = 1 ] && sh $DIR/start.sh >/dev/null 2>&1
if [ $fail -eq 0 ]; then echo "PASS $pass"; else echo "FAILED $fail, PASS $pass"; fi
