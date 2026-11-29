#!/system/bin/sh
# Prüfbefund 3: Termux-Dienst gestoppt, App-Prozess lebt noch -> Skript muss den Dienst wieder starten.
DIR=/data/local/tmp/akkuanzeige; F=$DIR/fake
sh $DIR/stop.sh >/dev/null 2>&1
rm -rf $F; I="$F/bus/iio/devices/iio:device0"; mkdir -p "$I" $F/class/power_supply/usb $F/class/power_supply/battery
echo 4300000 > $I/in_voltage_pm8550b_vbat_sns_qbg_input; echo 300000 > $I/in_current_pm8550b_ichg_fb_input; echo -18000 > $I/in_current_pm8550b_iin_fb_input
echo 0 > $F/class/power_supply/usb/online; echo Discharging > $F/class/power_supply/battery/status; echo 4200000 > $F/class/power_supply/battery/voltage_now
am stopservice -n com.termux/.app.TermuxService >/dev/null 2>&1; sleep 2
echo "vorher: Prozess $(pidof com.termux >/dev/null && echo lebt || echo weg), Dienst $(dumpsys activity services com.termux | grep -c 'app=ProcessRecord')"
INTERVAL=300 PIDF=$DIR/pid.test LOG=$DIR/log.test.csv sh $DIR/akkuanzeige.sh --sysroot $F >/dev/null 2>&1 &
sleep 45
n=$(dumpsys activity services com.termux | grep -c 'app=ProcessRecord')
pkill -9 -f "akkuanzeige.sh --sysroot" 2>/dev/null; rm -rf $F $DIR/pid.test $DIR/log.test.csv
[ "$n" -ge 1 ] && echo "PASS (Dienst läuft wieder)" || echo "FAIL h: Termux-Dienst nicht neu gestartet"
