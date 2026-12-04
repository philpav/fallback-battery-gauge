#!/system/bin/sh
# Startet die Akkuanzeige nach dem Booten. Quelle der Skripte ist das Modul.
MODDIR=${0%/*}
DIR=/data/local/tmp/akkuanzeige
until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 5; done
sleep 20
mkdir -p $DIR
for f in akku_lib.sh akkuanzeige.sh start.sh stop.sh guard.sh; do
  cmp -s "$MODDIR/files/$f" "$DIR/$f" || cp "$MODDIR/files/$f" "$DIR/$f"
done
# Beim Booten kann keine Anzeige laufen: alte PID-Datei könnte eine inzwischen fremde PID enthalten.
rm -f $DIR/pid
# Ladegrenze: nach dem Start nie angehalten beginnen
. $DIR/akku_lib.sh
Q=/sys/class/qcom-battery
limit_reset "$(limit_backend $Q)" $Q
sh $DIR/start.sh > $DIR/service.out 2>&1
