#!/system/bin/sh
# Prüfung Task 4: Nach dem Booten darf eine veraltete PID-Datei (PID gehört fremdem Prozess) den Start nicht verhindern.
DIR=/data/local/tmp/akkuanzeige; M=${MODDIR_TEST:-/data/adb/modules/akkuanzeige}
[ -f $M/service.sh ] || { echo "FAIL: $M/service.sh fehlt"; exit 1; }
rm -f $DIR/service.out
sh $DIR/stop.sh >/dev/null 2>&1
echo 1 > $DIR/pid          # PID 1 (init) lebt immer -> simuliert fremden Prozess mit alter Nummer
sh $M/service.sh
out=$(cat $DIR/service.out); n=$(ps -A -o ARGS 2>/dev/null | grep -c "^sh $DIR/akkuanzeige.sh$")
case "$out" in gestartet*) [ "$n" = 1 ] && echo "PASS (\"$out\", Prozesse: $n)" || echo "FAIL Prozesse: $n";; *) echo "FAIL service.out: [$out]";; esac
