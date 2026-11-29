#!/system/bin/sh
# Prüfungen: stop.sh beendet nur die Akkuanzeige (nie einen fremden Prozess) und wartet, bis sie wirklich weg ist.
DIR=/data/local/tmp/akkuanzeige; pass=0; fail=0
pkill -9 -f "sh $DIR/akkuanzeige.sh" 2>/dev/null; rm -f $DIR/pid
# f) fremde PID in der PID-Datei darf nicht beendet werden
sleep 300 & D=$!; echo $D > $DIR/pid
sh $DIR/stop.sh >/dev/null 2>&1
kill -0 $D 2>/dev/null && { pass=$((pass+1)); kill $D; } || { fail=$((fail+1)); echo "FAIL f: stop.sh hat fremden Prozess $D beendet"; }
# g) echte Anzeige ist nach stop.sh sofort weg
sh $DIR/start.sh >/dev/null 2>&1; P=$(cat $DIR/pid)
sh $DIR/stop.sh >/dev/null 2>&1
kill -0 $P 2>/dev/null && { fail=$((fail+1)); echo "FAIL g: Anzeige $P läuft nach stop.sh noch"; pkill -9 -f "sh $DIR/akkuanzeige.sh"; } || pass=$((pass+1))
[ $fail -eq 0 ] && echo "PASS $pass" || echo "FAILED $fail, PASS $pass"
