#!/system/bin/sh
# Beendet die Akkuanzeige und entfernt ihre Benachrichtigungen (App). Als root ausführen.
DIR="${AKKU_DIR:-/data/local/tmp/akkuanzeige}"
. "$DIR/akku_lib.sh"
SAVER_STATE="${SAVER_STATE:-$DIR/saver.state}"
. "$DIR/saver_lib.sh"
if akku_running "$DIR/pid"; then
  P=$(cat "$DIR/pid")
  kill "$P"; pkill -P "$P" 2>/dev/null   # laufendes sleep beenden, sonst wirkt TERM erst nach bis zu 60 s
  # Bis zu 15 s: Beim Beenden nimmt die Anzeige eine Sparstufe zurück, das braucht mehrere Systemaufrufe (v9)
  i=0; while kill -0 "$P" 2>/dev/null && [ $i -lt 15 ]; do sleep 1; i=$((i+1)); done
  kill -0 "$P" 2>/dev/null && kill -9 "$P"
  echo "stopped"
else
  echo "not running"
fi
rm -f "$DIR/pid"
# Ladegrenze: das Laden nie angehalten zurücklassen (auch beim Deinstallieren, uninstall.sh ruft stop.sh)
Q="${AKKU_SYSROOT:-/sys}/class/qcom-battery"
limit_reset "$(limit_backend "$Q")" "$Q"
# Sparstufe: Apps nie pausiert, Prozessor und Abschaltzeit nie verstellt zurücklassen (v9). Android speichert zurückgegebene Ausnahmen
# von der Akku-Optimierung erst fünf Sekunden später (v10): bis zu 8 s darauf warten, danach kann schon das Handy neu starten.
# Was dann noch offen ist, erledigt der Wächter oder der nächste Start.
i=0; T0=$(date +%s)
while saver_reset; rc=$?; [ $rc != 0 ] && [ $i -lt 8 ] && [ $(( $(date +%s) - T0 )) -lt 8 ]; do i=$((i+1)); sleep 1; done
[ $rc != 1 ] || echo "power saving could not be undone yet"
# Benachrichtigungen der App entfernen
app --es kind cancel
