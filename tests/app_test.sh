#!/system/bin/sh
# Gerätetest der Statusleisten-App (als root): Zustellung, Absender-Schutz, Zahlen-Symbol, Umlaute.
P=io.github.philpav.fallbackbatterygauge
S="am broadcast -f 0x20 -n $P/.UpdateReceiver -a $P.UPDATE"
pass=0; fail=0
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
send() { $S "$@" >/dev/null 2>&1; sleep 2; }
clear() { send --es kind cancel; }
has() { cmd notification list 2>/dev/null | grep -q "|$P|$1|"; }
rec() {   # Datensätze der aktiven Benachrichtigungen der App (nur "Notification List", kein Archiv)
  dumpsys notification --noredact 2>/dev/null | awk -v p="pkg=$P " '
    /^  Notification List:/ { l = 1; next }
    /^  [A-Za-z]/ { l = 0 }
    l && /NotificationRecord\(/ { b = (index($0, p) > 0) }
    l && b'
}
TITLE="Akku ca. 35 % · kein Laden nötig"

# p) App installiert, Receiver läuft auch vor dem ersten Entsperren (direct boot)
dumpsys package $P 2>/dev/null | grep -qiE 'direct_?boot_?aware' && ok || bad "p: App fehlt oder nicht direct-boot-aware"
# p2) Android darf der App (ohne Oberfläche, nie "benutzt") die Benachrichtigungs-Berechtigung nicht entziehen
appops get $P AUTO_REVOKE_PERMISSIONS_IF_UNUSED 2>/dev/null | grep -q ignore && ok || bad "p2: Berechtigung kann bei Nichtnutzung entzogen werden (appops)"

# m1) Status von root: Benachrichtigung, Umlaute unverändert, Zahl als Bitmap-Symbol
clear; send --es kind status --ei pct 35 --es title "$TITLE" --es text "3,79 V · lädt · 18:26"
has 1 && ok || bad "m1: keine Status-Benachrichtigung"
rec | grep -q "kein Laden nötig" && ok || bad "m1: Text mit Umlaut fehlt"
rec | grep -q "typ=BITMAP" && ok || bad "m1: Symbol ist kein Bitmap"
# Symbol in der Statusleiste: Android blendet stille Benachrichtigungen dort aus (hideSilentStatusBar),
# deshalb braucht der Status-Kanal die Wichtigkeit "Standard" (3) ohne Ton, wie bei Battery Guru
rec | grep "NotificationRecord(" | grep " id=1 " | grep -q "importance=3" && ok || bad "m1: Status ist still eingestuft, Symbol fehlt in der Statusleiste"

# m2) derselbe Broadcast von der ADB-Shell-UID (ohne Root) muss abgewiesen werden.
#     Gegenprobe gegen ein leeres Bestehen: wirklich UID 2000, wirklich gesendet, und von root angenommen.
clear
[ "$(su 2000 -c 'id -u' 2>/dev/null)" = 2000 ] && ok || bad "m2: su 2000 läuft nicht als UID 2000"
out=$(su 2000 -c "$S --es kind status --ei pct 35 --es title m2 --es text m2" 2>&1); sleep 2
case "$out" in *"Broadcast completed"*) ok ;; *) bad "m2: Broadcast als UID 2000 nicht gesendet [$out]" ;; esac
has 1 && bad "m2: Broadcast ohne Root wurde angenommen" || ok
send --es kind status --ei pct 35 --es title m2 --es text m2
has 1 && ok || bad "m2: Gegenprobe, derselbe Broadcast von root kommt nicht an"

# m3) App gestoppt (force-stop) -> Broadcast kommt trotzdem an
clear; am force-stop $P; send --es kind status --ei pct 35 --es title "$TITLE" --es text x
has 1 && ok || bad "m3: nach force-stop nicht zugestellt"

# m4) Warnung: eigene Benachrichtigung (ID 2) im Kanal "warnings"
clear; send --es kind warn --ei pct 15 --es title "Akku fast leer: ca. 15 %" --es text "Jetzt laden"
rec | grep "NotificationRecord(" | grep " id=2 " | grep -q "channel=warnings" && ok || bad "m4: keine Warnung im Kanal warnings"

# m5) cancel entfernt Status und Warnung
send --es kind status --ei pct 35 --es title "$TITLE" --es text x; clear
cmd notification list 2>/dev/null | grep -q "|$P|" && bad "m5: nach cancel noch Benachrichtigungen" || ok

if [ $fail -eq 0 ]; then echo "PASS $pass"; else echo "FAILED $fail, PASS $pass"; fi
