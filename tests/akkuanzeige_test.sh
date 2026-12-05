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
  mkdir -p $F/class/qcom-battery; echo 1 > $F/class/qcom-battery/charging_enabled
}
NODE=$F/class/qcom-battery/charging_enabled
QB=$F/class/qcom-battery
# v8: Variante restrict (Stock-Kernel): statt charging_enabled die Schalter restrict_chg und restrict_cur
mkrestrict() { rm -rf $NODE; echo "${1:-0}" > $QB/restrict_chg; echo "${2:-1000000}" > $QB/restrict_cur; }
rst() { echo "$(cat $QB/restrict_chg 2>/dev/null)/$(cat $QB/restrict_cur 2>/dev/null)"; }
ICHG="$F/bus/iio/devices/iio:device0/in_current_pm8550b_ichg_fb_input"
. $DIR/akku_lib.sh
# Wächter der Testläufe beenden: ein übrig gebliebener (60-s-Takt) würde den nächsten Test blockieren
# (kill -9: ein Wächter im sleep bearbeitet TERM erst nach dem sleep; nur Wächter des Test-Schalters)
stopguards() { pkill -9 -f "guard.sh .*$QB" 2>/dev/null; sleep 1; rm -f $DIR/pid.test.guard $DIR/pid.test.hb; }
# Eigene Einstellungsdatei: die echten Einstellungen der App dürfen die Tests nicht beeinflussen (leer = Standard)
export AKKU_SETTINGS=$DIR/settings.test; : > $AKKU_SETTINGS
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
grep -q -- '--es kind status --ei pct 90 --ei mv 4313 --es cable none --es limit ok' $FB/calls && ok || bad "n: Status [$(cat $FB/calls)]"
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
# c1/c2) Ladegrenze 4,30 V: anhalten (Status zeigt limit), bei Grenze - 100 mV weiterladen
printf 'charge_limit_enabled=1\ncharge_limit_mv=4300\n' > $AKKU_SETTINGS
mkfake 4350000 4200000 1 Charging 2000000; mkfakebin
PATH=$FB:$PATH INTERVAL=3 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv sh $DIR/akkuanzeige.sh --sysroot $F > $DIR/out.test 2>&1 &
sleep 2
[ "$(cat $NODE)" = 0 ] && ok || bad "c1: nicht angehalten"
grep -q -- '--es cable limit' $FB/calls && ok || bad "c1: Status ohne limit [$(cat $FB/calls)]"
echo 4150000 > "$F/bus/iio/devices/iio:device0/in_voltage_pm8550b_vbat_sns_qbg_input"
sleep 4
[ "$(cat $NODE)" = 1 ] && ok || bad "c2: nicht weitergeladen"
grep -q "charge limit: paused at" $DIR/out.test && grep -q "charge limit: resumed at" $DIR/out.test && ok || bad "c2: Notizen [$(cat $DIR/out.test)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; sleep 1; rm -f $DIR/pid.test; stopguards
# c3) angehalten, dann Kabel ab -> Laden freigeben
mkfake 4350000 4200000 1 Charging 2000000; mkfakebin
PATH=$FB:$PATH INTERVAL=3 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1 &
sleep 2; [ "$(cat $NODE)" = 0 ] && ok || bad "c3: Vorbedingung, nicht angehalten"
echo 0 > $F/class/power_supply/usb/online; sleep 4
[ "$(cat $NODE)" = 1 ] && ok || bad "c3: nach Kabel ab nicht freigegeben"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; sleep 1; rm -f $DIR/pid.test; stopguards
# c6) Review-Befund 1: das Laden wird von außen freigegeben (z. B. vom Wächter nach einem Tiefschlaf), während
#     die Anzeige angehalten hat -> sie übernimmt das, hält bei Bedarf neu an und startet dabei wieder einen Wächter
printf 'charge_limit_enabled=1\ncharge_limit_mv=4300\n' > $AKKU_SETTINGS
mkfake 4350000 4200000 1 Charging 2000000; mkfakebin
PATH=$FB:$PATH GUARD_INTERVAL=1 INTERVAL=3 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1 &
sleep 2; [ "$(cat $NODE)" = 0 ] && ok || bad "c6: Vorbedingung, nicht angehalten"
echo 1 > $NODE; sleep 5
[ "$(cat $NODE)" = 0 ] && guard_running $DIR/pid.test.guard && ok || bad "c6: nach Freigabe von außen kein Wächter [Schalter $(cat $NODE)]"
# c7) Ende zu Ende: Anzeige hart beendet (kill -9, kein trap) während angehalten -> der Wächter gibt das Laden frei
kill -9 "$(cat $DIR/pid.test)" 2>/dev/null; sleep 4
[ "$(cat $NODE)" = 1 ] && ok || bad "c7: nach kill -9 bleibt das Laden angehalten"
rm -f $DIR/pid.test; stopguards
# q1) v7: Kabel erkannt, kein Eingangsstrom (Befund 01.12.) -> nach 5 Messungen genau eine Warnung no_input
#     und genau eine Diagnosezeile in charging.log
: > $AKKU_SETTINGS; CL=$DIR/charging.test.log; rm -f $CL
mkfake 4000000 4200000 1 Charging -17000; mkfakebin
CHARGING_LOG=$CL PATH=$FB:$PATH INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 8 sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1
[ "$(grep -c -- '--es reason no_input' $FB/calls)" = 1 ] && ok || bad "q1: nicht genau eine Warnung no_input [$(grep -c -- 'no_input' $FB/calls)]"
[ "$(grep -c 'no input: usb_type=.*moisture=' $CL 2>/dev/null)" = 1 ] && ok || bad "q1: Diagnosezeile [$(cat $CL 2>/dev/null)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
# q2) nur 3 Messungen ohne Eingang, dann fließt Strom -> keine Warnung, keine Notiz
rm -f $CL; mkfake 4000000 4200000 1 Charging -17000; mkfakebin
CHARGING_LOG=$CL PATH=$FB:$PATH INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1 &
sleep 2.5; echo 2000000 > "$F/bus/iio/devices/iio:device0/in_current_pm8550b_iin_fb_input"; sleep 5
grep -q -- 'no_input' $FB/calls && bad "q2: Warnung trotz kurzem Einbruch" || ok
[ -s $CL ] && bad "q2: Notiz trotz kurzem Einbruch [$(cat $CL)]" || ok
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; sleep 1; rm -f $DIR/pid.test
# q3) Ladegrenze hat angehalten (4,35 V, Grenze 4,30 V), Eingang bei 0 -> keine Warnung no_input
printf 'charge_limit_enabled=1\ncharge_limit_mv=4300\n' > $AKKU_SETTINGS; rm -f $CL
mkfake 4350000 4200000 1 Charging -17000; mkfakebin
CHARGING_LOG=$CL PATH=$FB:$PATH INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 8 sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1
grep -q -- 'no_input' $FB/calls && bad "q3: Warnung während die Ladegrenze angehalten hat" || ok
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test; stopguards
# q4) wie q1, danach Kabel ab -> Abschlusszeile "cable unplugged"
: > $AKKU_SETTINGS; rm -f $CL; mkfake 4000000 4200000 1 Charging -17000; mkfakebin
CHARGING_LOG=$CL PATH=$FB:$PATH INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1 &
sleep 7; echo 0 > $F/class/power_supply/usb/online; sleep 3
grep -q 'no input ended after [0-9]* readings: cable unplugged' $CL 2>/dev/null && ok || bad "q4: Abschlusszeile [$(cat $CL 2>/dev/null)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; sleep 1; rm -f $DIR/pid.test $CL
# q5) Review-Befund: fast voller Akku, Ladechip verweigert ("Not charging", Eingang 0, wie 28.11. 20:08) -> keine Warnung
: > $AKKU_SETTINGS; rm -f $CL; mkfake 4386000 4200000 1 "Not charging" -17000; mkfakebin
CHARGING_LOG=$CL PATH=$FB:$PATH INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 8 sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1
grep -q -- 'no_input' $FB/calls && bad "q5: Fehlalarm bei fast vollem Akku" || ok
[ -s $CL ] && bad "q5: Notiz bei fast vollem Akku [$(cat $CL)]" || ok
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test $CL
# >>> v8
# r1) Variante restrict (Stock-Kernel ohne charging_enabled): anhalten = restrict_cur 0 und restrict_chg 1,
#     weiterladen = restrict_chg 0 und restrict_cur wie vor dem Anhalten (hier 1500000)
printf 'charge_limit_enabled=1\ncharge_limit_mv=4300\n' > $AKKU_SETTINGS
mkfake 4350000 4200000 1 Charging 2000000; mkrestrict 0 1500000; mkfakebin
PATH=$FB:$PATH INTERVAL=3 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv sh $DIR/akkuanzeige.sh --sysroot $F > $DIR/out.test 2>&1 &
sleep 2
[ "$(rst)" = "1/0" ] && ok || bad "r1: nicht angehalten [$(rst)]"
grep -q -- '--es cable limit --es limit ok' $FB/calls && ok || bad "r1: Status ohne limit [$(cat $FB/calls)]"
echo 4150000 > "$F/bus/iio/devices/iio:device0/in_voltage_pm8550b_vbat_sns_qbg_input"
sleep 4
[ "$(rst)" = "0/1500000" ] && ok || bad "r1: nicht weitergeladen [$(rst)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; sleep 1; rm -f $DIR/pid.test; stopguards
# r2) restrict, Ladegrenze aus, fremde Einschränkung auf 0,5 A -> das Skript fasst die Stock-Schalter nicht an
: > $AKKU_SETTINGS; mkfake 4350000 4200000 1 Charging 2000000; mkrestrict 1 500000; mkfakebin
PATH=$FB:$PATH INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 4 sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1
[ "$(rst)" = "1/500000" ] && ok || bad "r2: fremde Einschränkung verändert [$(rst)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
# r3) restrict, Ladegrenze aus, die Schalter stehen noch auf "angehalten" (z. B. nach Absturz) -> Start gibt frei
: > $AKKU_SETTINGS; mkfake 4000000 4200000; mkrestrict 1 0; mkfakebin
PATH=$FB:$PATH INTERVAL=5 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 3 sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1
[ "$(rst)" = "0/1000000" ] && ok || bad "r3: Start hat das Laden nicht freigegeben [$(rst)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
# r5) restrict, Ladegrenze an, unter der Grenze: restrict_cur steht noch auf 0 (ließ sich beim Freigeben nicht
#     zurückstellen, weil der Treiber Werte über der Thermik-Grenze ablehnt) -> wird nachgeholt
printf 'charge_limit_enabled=1\ncharge_limit_mv=4300\n' > $AKKU_SETTINGS
mkfake 4000000 4200000 1 Charging 2000000; mkrestrict 0 0; mkfakebin
PATH=$FB:$PATH INTERVAL=5 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 3 sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1
[ "$(rst)" = "0/1000000" ] && ok || bad "r5: restrict_cur nicht zurückgestellt [$(rst)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
# w1) Wirkprüfung: der Schalter steht auf "angehalten", aber der Akku wird weiter mit 2 A geladen (Roh-Strom
#     negativ) -> nach 2 Messungen freigeben, Grenze aus, ein Hinweis limit_failed, Status meldet limit failed
printf 'charge_limit_enabled=1\ncharge_limit_mv=4300\n' > $AKKU_SETTINGS; CL=$DIR/charging.test.log; rm -f $CL
mkfake 4450000 4200000 1 Charging 2000000; echo -2000000 > "$ICHG"; mkfakebin
CHARGING_LOG=$CL PATH=$FB:$PATH INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv sh $DIR/akkuanzeige.sh --sysroot $F > $DIR/out.test 2>&1 &
sleep 7
[ "$(cat $NODE)" = 1 ] && ok || bad "w1: nicht freigegeben [$(cat $NODE)]"
grep -q "charge limit: charging did not stop, limit disabled" $DIR/out.test && ok || bad "w1: Ausgabe [$(cat $DIR/out.test)]"
[ "$(grep -c -- '--es kind notice --es reason limit_failed' $FB/calls)" = 1 ] && ok || bad "w1: nicht genau ein Hinweis limit_failed [$(grep -c -- 'kind notice' $FB/calls)]"
grep -q -- '--es limit failed' $FB/calls && ok || bad "w1: Status ohne limit failed"
[ "$(grep -c 'charge limit: paused at' $DIR/out.test)" = 1 ] && ok || bad "w1: erneut angehalten [$(cat $DIR/out.test)]"
grep -q 'limit failed: charging did not stop' $CL 2>/dev/null && ok || bad "w1: keine Zeile in charging.log [$(cat $CL 2>/dev/null)]"
# w1b) aus- und wieder einschalten -> neuer Versuch; diesmal wirkt der Schalter (Akkustrom positiv), es bleibt angehalten
: > $AKKU_SETTINGS; sleep 3; echo 300000 > "$ICHG"
printf 'charge_limit_enabled=1\ncharge_limit_mv=4300\n' > $AKKU_SETTINGS; sleep 5
[ "$(cat $NODE)" = 0 ] && ok || bad "w1b: nach Aus und Ein kein neuer Versuch [$(cat $DIR/out.test)]"
grep -q -- '--es cable limit --es limit ok' $FB/calls && ok || bad "w1b: Status nicht wieder ok"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; sleep 1; rm -f $DIR/pid.test $CL; stopguards
# w2) der Schalter lässt sich weder setzen noch freigeben (hier: ein Ordner statt einer Datei) -> Review-Befund 5:
#     sofort aufgeben, als angehalten führen, weiter freizugeben versuchen und einen Wächter starten
printf 'charge_limit_enabled=1\ncharge_limit_mv=4300\n' > $AKKU_SETTINGS
mkfake 4350000 4200000 1 Charging 2000000; rm -f $NODE; mkdir $NODE; mkfakebin
CHARGING_LOG=$DIR/charging.test.log PATH=$FB:$PATH GUARD_INTERVAL=1 INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv sh $DIR/akkuanzeige.sh --sysroot $F > $DIR/out.test 2>&1 &
sleep 4
grep -q "charge limit: switch cannot be set or released, limit disabled" $DIR/out.test && ok || bad "w2: Ausgabe [$(cat $DIR/out.test)]"
[ "$(grep -c -- '--es kind notice --es reason limit_failed' $FB/calls)" = 1 ] && ok || bad "w2: nicht genau ein Hinweis [$(grep -c -- 'kind notice' $FB/calls)]"
guard_running $DIR/pid.test.guard && ok || bad "w2: kein Wächter, obwohl das Freigeben scheiterte"
[ "$(grep -c "charge limit: could not re-enable charging" $DIR/out.test)" -ge 1 ] && ok || bad "w2: kein weiterer Freigabe-Versuch [$(cat $DIR/out.test)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; sleep 1; rm -f $DIR/pid.test; stopguards
# w3) Anhalten scheitert, Freigeben gelingt (restrict_cur lässt sich nicht schreiben) -> nach 2 Versuchen limit_failed,
#     das Laden bleibt frei
printf 'charge_limit_enabled=1\ncharge_limit_mv=4300\n' > $AKKU_SETTINGS
mkfake 4350000 4200000 1 Charging 2000000; mkrestrict 0 1000000; rm -f $QB/restrict_cur; mkdir $QB/restrict_cur; mkfakebin
CHARGING_LOG=$DIR/charging.test.log PATH=$FB:$PATH INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 6 sh $DIR/akkuanzeige.sh --sysroot $F > $DIR/out.test 2>&1
grep -q "charge limit: switch cannot be set, limit disabled" $DIR/out.test && ok || bad "w3: Ausgabe [$(cat $DIR/out.test)]"
[ "$(cat $QB/restrict_chg)" = 0 ] && ok || bad "w3: restrict_chg nicht frei [$(cat $QB/restrict_chg)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test $DIR/charging.test.log; rm -rf $QB/restrict_cur
# u1) kein Ladeschalter (weder LineageOS noch Stock), Ladegrenze an -> genau ein Hinweis limit_unsupported,
#     der Status meldet limit unsupported
printf 'charge_limit_enabled=1\ncharge_limit_mv=4300\n' > $AKKU_SETTINGS
mkfake 4350000 4200000 1 Charging 2000000; rm -f $NODE; mkfakebin
PATH=$FB:$PATH INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 5 sh $DIR/akkuanzeige.sh --sysroot $F > $DIR/out.test 2>&1
[ "$(grep -c -- '--es kind notice --es reason limit_unsupported' $FB/calls)" = 1 ] && ok || bad "u1: nicht genau ein Hinweis [$(grep -c -- 'kind notice' $FB/calls)]"
grep -q -- '--es cable charging --es limit unsupported' $FB/calls && ok || bad "u1: Status ohne limit unsupported [$(cat $FB/calls)]"
grep -q "charge limit not supported on this device" $DIR/out.test && ok || bad "u1: Ausgabe [$(cat $DIR/out.test)]"
# Review-Befund 8: ein Hinweis vibriert nicht (mit der App v7 käme sonst eine Vibration ohne Meldung)
grep -q '^cmd vibrator' $FB/calls && bad "u1: Hinweis hat vibriert" || ok
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
# u2) kein Ladeschalter, Ladegrenze aus -> kein Hinweis; der Status meldet trotzdem limit unsupported
: > $AKKU_SETTINGS; mkfake 4000000 4200000; rm -f $NODE; mkfakebin
PATH=$FB:$PATH INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 3 sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1
grep -q -- '--es kind notice' $FB/calls && bad "u2: Hinweis trotz ausgeschalteter Grenze" || ok
grep -q -- '--es limit unsupported' $FB/calls && ok || bad "u2: Status ohne limit unsupported [$(cat $FB/calls)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
# <<< v8
# c4) Ladegrenze aus, Schalter steht noch auf 0 (z. B. nach Absturz) -> Start gibt das Laden frei
: > $AKKU_SETTINGS; mkfake 4000000 4200000; echo 0 > $NODE; mkfakebin
PATH=$FB:$PATH INTERVAL=5 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 3 sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1
[ "$(cat $NODE)" = 1 ] && ok || bad "c4: Start hat das Laden nicht freigegeben"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
# s2) Herunterfahren aus: kein svc, stattdessen Warnung empty_noshutdown
printf 'shutdown_enabled=0\n' > $AKKU_SETTINGS; mkfake 3350000 4200000; mkfakebin
PATH=$FB:$PATH INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 5 sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1
grep -q '^svc power' $FB/calls && bad "s2: trotz Einstellung heruntergefahren" || ok
grep -q -- '--es kind warn --es reason empty_noshutdown' $FB/calls && ok || bad "s2: keine Warnung empty_noshutdown [$(cat $FB/calls)]"
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
# s3) Abschaltgrenze 3,30 V, Akku bei 3,35 V (OCV 3363) -> weder Warnung noch Herunterfahren
printf 'shutdown_mv=3300\n' > $AKKU_SETTINGS; mkfake 3350000 4200000; mkfakebin
PATH=$FB:$PATH INTERVAL=1 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv timeout 4 sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1
grep -q -E '^svc power|reason empty' $FB/calls && bad "s3: Grenze 3300 nicht beachtet [$(cat $FB/calls)]" || ok
pkill -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -f $DIR/pid.test
: > $AKKU_SETTINGS; rm -f $DIR/out.test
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
# c5) stop.sh gibt das Laden frei (auch wenn die Anzeige schon steht)
echo 0 > $NODE; AKKU_SYSROOT=$F sh $DIR/stop.sh >/dev/null 2>&1
[ "$(cat $NODE)" = 1 ] && ok || bad "c5: stop.sh hat das Laden nicht freigegeben"
# r4) v8: stop.sh gibt auch die Stock-Schalter frei
mkrestrict 1 0; AKKU_SYSROOT=$F sh $DIR/stop.sh >/dev/null 2>&1
[ "$(rst)" = "0/1000000" ] && ok || bad "r4: stop.sh hat die Stock-Schalter nicht freigegeben [$(rst)]"
INTERVAL=3 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv sh $DIR/akkuanzeige.sh --sysroot $F > /dev/null 2>&1 &
sleep 8
dumpsys notification --noredact 2>/dev/null | grep -A40 "pkg=$AP " | grep -q -E "4[.,]31 V" && ok || bad "e: keine Status-Benachrichtigung der App mit den Werten dieses Laufs"
kill "$(cat $DIR/pid.test 2>/dev/null)" 2>/dev/null; sleep 1
am broadcast -f 0x20 -n $AP/.UpdateReceiver -a $AP.UPDATE --es kind cancel >/dev/null 2>&1
rm -rf $F $DIR/pid.test $DIR/pid.test.hb $DIR/pid.test.guard $DIR/log.test.csv $AKKU_SETTINGS
# ohne die Test-Einstellungen neu starten (exportiertes AKKU_SETTINGS würde sonst vererbt)
[ $WAS = 1 ] && AKKU_SETTINGS='' sh $DIR/start.sh >/dev/null 2>&1
if [ $fail -eq 0 ]; then echo "PASS $pass"; else echo "FAILED $fail, PASS $pass"; fi
