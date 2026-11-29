#!/system/bin/sh
# Startet die Akkuanzeige entkoppelt (überlebt das Ende der ADB-Sitzung). Als root ausführen.
DIR=/data/local/tmp/akkuanzeige
. $DIR/akku_lib.sh
if akku_running $DIR/pid; then echo "läuft bereits"; exit 1; fi
cd /
setsid nohup sh $DIR/akkuanzeige.sh > $DIR/akkuanzeige.out 2>&1 < /dev/null &
sleep 2
if akku_running $DIR/pid; then echo "gestartet (PID $(cat $DIR/pid))"; else echo "Start fehlgeschlagen"; cat $DIR/akkuanzeige.out; fi
