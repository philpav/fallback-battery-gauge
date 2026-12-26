#!/system/bin/sh
# Startet die Akkuanzeige entkoppelt (überlebt das Ende der ADB-Sitzung). Als root ausführen.
DIR="${AKKU_DIR:-/data/local/tmp/akkuanzeige}"
. "$DIR/akku_lib.sh"
if akku_running "$DIR/pid"; then echo "already running"; exit 1; fi
cd /
setsid nohup sh "$DIR/akkuanzeige.sh" > "$DIR/akkuanzeige.out" 2>&1 < /dev/null &
sleep 2
if akku_running "$DIR/pid"; then echo "started (PID $(cat "$DIR/pid"))"; else echo "start failed"; cat "$DIR/akkuanzeige.out"; fi
