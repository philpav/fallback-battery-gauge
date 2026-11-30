#!/system/bin/sh
# Beendet die Akkuanzeige und entfernt ihre Benachrichtigungen (App). Als root ausführen.
DIR=/data/local/tmp/akkuanzeige
. $DIR/akku_lib.sh
if akku_running $DIR/pid; then
  P=$(cat $DIR/pid)
  kill $P; pkill -P $P 2>/dev/null   # laufendes sleep beenden, sonst wirkt TERM erst nach bis zu 60 s
  i=0; while kill -0 $P 2>/dev/null && [ $i -lt 5 ]; do sleep 1; i=$((i+1)); done
  kill -0 $P 2>/dev/null && kill -9 $P
  echo "stopped"
else
  echo "not running"
fi
rm -f $DIR/pid
# Ladegrenze: das Laden nie angehalten zurücklassen (auch beim Deinstallieren, uninstall.sh ruft stop.sh)
N="${AKKU_SYSROOT:-/sys}/class/qcom-battery/charging_enabled"
[ -e "$N" ] && echo 1 > "$N"
# Benachrichtigungen der App entfernen
timeout 15 am broadcast -f 0x20 -n "$APP_PKG/.UpdateReceiver" -a "$APP_PKG.UPDATE" --es kind cancel >/dev/null 2>&1
