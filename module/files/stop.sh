#!/system/bin/sh
# Beendet die Akkuanzeige und entfernt die Benachrichtigungen. Als root ausführen.
DIR=/data/local/tmp/akkuanzeige
. $DIR/akku_lib.sh
if akku_running $DIR/pid; then
  P=$(cat $DIR/pid)
  kill $P; pkill -P $P 2>/dev/null   # laufendes sleep beenden, sonst wirkt TERM erst nach bis zu 60 s
  i=0; while kill -0 $P 2>/dev/null && [ $i -lt 5 ]; do sleep 1; i=$((i+1)); done
  kill -0 $P 2>/dev/null && kill -9 $P
  echo "gestoppt"
else
  echo "lief nicht"
fi
rm -f $DIR/pid
TP=/data/data/com.termux/files/usr; U=$(termux_uid_from "$(pm list packages -U com.termux 2>/dev/null)")
termux_ready "$U" "$TP/bin" && for t in akku_status akku_warn; do timeout 15 su "$U" -c "export PREFIX=$TP HOME=/data/data/com.termux/files/home PATH=$TP/bin TMPDIR=$TP/tmp LD_PRELOAD=$TP/lib/libtermux-exec.so; termux-notification-remove $t" >/dev/null 2>&1; done
