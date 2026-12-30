#!/system/bin/sh
# Gerätetest der App (als root): Protokoll 2, drei Sprachen, eine einzige Benachrichtigung,
# Absender-Schutz, Zustellung nach force-stop, App-Symbol mit Einstellungen.
# Das Display sollte entsperrt sein (Test der Einstellungen-Activity).
P=io.github.philpav.fallbackbatterygauge
S="am broadcast -f 0x20 -n $P/.UpdateReceiver -a $P.UPDATE"
pass=0; fail=0
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
send() { $S "$@" >/dev/null 2>&1; sleep 2; }
clear() { send --es kind cancel; }
st() { send --es kind status --ei pct "$1" --ei mv "$2" --es cable "$3"; }
wn() { send --es kind warn --es reason "$1" --ei pct "$2" --ei mv "$3"; }
has() { cmd notification list 2>/dev/null | grep -q "|$P|$1|"; }
count() { cmd notification list 2>/dev/null | grep -c "|$P|"; }
rec() {   # Datensätze der aktiven Benachrichtigungen der App (nur "Notification List", kein Archiv)
  dumpsys notification --noredact 2>/dev/null | awk -v p="pkg=$P " '
    /^  Notification List:/ { l = 1; next }
    /^  [A-Za-z]/ { l = 0 }
    l && /NotificationRecord\(/ { b = (index($0, p) > 0) }
    l && b'
}
chan() { dumpsys notification 2>/dev/null | grep -q "NotificationChannel{mId='$1', mName=$2,"; }
lang() { cmd locale set-app-locales $P --locales "$1" >/dev/null 2>&1; sleep 1; }
seen() {  # <text> – erscheint in der Benachrichtigung der App (bis zu 6 s warten)
  i=0; while [ $i -lt 6 ]; do rec | grep -q "$1" && return 0; sleep 1; i=$((i+1)); done; return 1
}
hasw() { i=0; while [ $i -lt 6 ]; do has "$1" && return 0; sleep 1; i=$((i+1)); done; return 1; }
PREV=$(cmd locale get-app-locales $P 2>/dev/null | sed -n 's/.*\[\(.*\)\].*/\1/p')
# Die Live-Anzeige schickt jede Minute ihren echten Status an dieselbe Benachrichtigung (ID 1)
# und würde die Testwerte überschreiben: währenddessen anhalten, am Ende wieder starten.
D=/data/local/tmp/akkuanzeige; . $D/akku_lib.sh
WAS=0; akku_running $D/pid && WAS=1
# Danach ist alles wie vorher, auch wenn er abgebrochen wird oder die Verbindung abreißt: Akkuansicht, Sprache, Anzeige
schluss() { cmd battery reset; lang "$PREV"; [ $WAS = 0 ] || AKKU_DIR=$D sh $D/start.sh >/dev/null 2>&1; }
trap schluss EXIT; trap 'exit 1' HUP INT TERM PIPE
AKKU_DIR=$D sh $D/stop.sh >/dev/null 2>&1
F=/data/user_de/0/$P/files
stx() { send --es kind status --ei pct "$1" --ei mv "$2" --es cable "$3" --es limit ok --es saver "$4" --es extreme "$5"; }   # Status wie von Modul v9
stg() { send --es kind status --ei pct 70 --ei mv 3990 --es cable "$1" --es limit ok --es saver off --es extreme ok ${2:+--es charger "$2"} ${3:+--es gentle "$3"}; }   # v11: <kabel> <ladegerät> <ruhiges Laden>

# p) App installiert, Receiver läuft auch vor dem ersten Entsperren (direct boot)
dumpsys package $P 2>/dev/null | grep -qiE 'direct_?boot_?aware' && ok || bad "p: App fehlt oder nicht direct-boot-aware"
# p2) Android darf der App die Benachrichtigungs-Berechtigung nicht entziehen
appops get $P AUTO_REVOKE_PERMISSIONS_IF_UNUSED 2>/dev/null | grep -q ignore && ok || bad "p2: Berechtigung kann bei Nichtnutzung entzogen werden (appops)"

# l1-l3) Texte und Kanalname in den drei Sprachen (Protokoll 2: die App schreibt die Texte)
for L in de en zh-CN; do
  lang $L; clear; st 35 3790 charging
  case $L in
    de) T="Akku ca. 35 % · bald laden"; X="3,79 V · lädt"; C=Akkustand ;;
    en) T="Battery approx. 35% · charge soon"; X="3.79 V · charging"; C="Battery level" ;;
    zh-CN) T="电量约 35% · 请尽快充电"; X="3.79 V · 正在充电"; C="电量" ;;
  esac
  seen "$T" && ok || bad "l $L: Titel [$T] fehlt"
  seen "$X" && ok || bad "l $L: Text [$X] fehlt"
  chan status_v2 "$C" && ok || bad "l $L: Kanalname [$C] fehlt"
done

lang en
# f) Fehlmessung und Ladegrenze
clear; st -1 -1 none
seen "Battery: reading failed" && ok || bad "f: Fehlmessung"
st 90 4337 limit
seen "charge limit reached, not charging" && ok || bad "f: Ladegrenze"

# n1) Status, dann Warnung: genau EINE Benachrichtigung (Befund 30.11.: zwei wurden gruppiert, die Zahl verschwand)
clear; st 35 3790 none; wn low 15 3713
[ "$(count)" = 1 ] && ok || bad "n1: $(count) Benachrichtigungen statt 1"
rec | grep "NotificationRecord(" | grep " id=1 " | grep -q "channel=warnings" && ok || bad "n1: Warnung nicht als ID 1 im Kanal warnings"
dumpsys notification --noredact 2>/dev/null | grep "pkg=$P " | grep -q AUTOGROUP && bad "n1: Android hat gruppiert" || ok
seen "Battery almost empty: approx. 15%" && ok || bad "n1: Warntext"
seen "typ=BITMAP" && ok || bad "n1: Symbol ist kein Bitmap"
wn empty 0 3391
seen "Battery empty: shutting down in 1 minute" && ok || bad "n1: Text empty"
wn empty_noshutdown 0 3363
seen "Battery empty: charge now" && ok || bad "n1: Text empty_noshutdown"
wn no_input 18 3700
seen "Charging not working: re-plug the cable" && ok || bad "n1: Text no_input"
# n2) danach wieder Status: weiter eine Benachrichtigung, still im Kanal status_v2 (Wichtigkeit 3, Symbol sichtbar)
st 35 3790 none
[ "$(count)" = 1 ] && ok || bad "n2: $(count) Benachrichtigungen statt 1"
rec | grep "NotificationRecord(" | grep " id=1 " | grep "channel=status_v2" | grep -q "importance=3" && ok || bad "n2: Status nicht still in status_v2"

# h1/h2) v8: Hinweise zur Ladegrenze kommen als eigene Art "notice", mit Ton im Kanal warnings
clear; send --es kind notice --es reason limit_unsupported --ei pct 95 --ei mv 4420
seen "Charge limit not available on this device" && ok || bad "h1: Text limit_unsupported"
rec | grep "NotificationRecord(" | grep " id=1 " | grep -q "channel=warnings" && ok || bad "h1: Hinweis nicht als ID 1 im Kanal warnings"
send --es kind notice --es reason limit_failed --ei pct 90 --ei mv 4337
seen "Charge limit not working: charging did not stop" && ok || bad "h2: Text limit_failed"
# h3) unbekannter Grund -> ignoriert (lieber kein Hinweis als ein falscher)
clear; send --es kind notice --es reason x --ei pct 90 --ei mv 4337
[ "$(count)" = 0 ] && ok || bad "h3: unbekannter Hinweis wurde angezeigt"
# h4) der Status meldet, ob die Ladegrenze auf dem Gerät geht; die App merkt es sich für die Einstellungen
LS=/data/user_de/0/$P/files/limit.state
send --es kind status --ei pct 35 --ei mv 3790 --es cable none --es limit unsupported
[ "$(cat $LS 2>/dev/null)" = unsupported ] && ok || bad "h4: limit.state [$(cat $LS 2>/dev/null)]"
send --es kind status --ei pct 35 --ei mv 3790 --es cable none --es limit failed
[ "$(cat $LS 2>/dev/null)" = failed ] && ok || bad "h4: limit.state nach failed [$(cat $LS 2>/dev/null)]"
# h5) Status ohne limit (Modul bis v7) -> unbekannt, kein veralteter Hinweis
st 35 3790 none
[ -e $LS ] && bad "h5: limit.state bleibt nach einem Status ohne limit" || ok

# x1) v9: die geltende Sparstufe steht am Ende der zweiten Zeile; ohne Stufe steht dort nichts
clear; stx 15 3713 none on ok
seen "· battery saver" && ok || bad "x1: Stufe 1 fehlt in der Benachrichtigung"
[ "$(cat $F/saver.state 2>/dev/null)" = "ON OK" ] && ok || bad "x1: saver.state [$(cat $F/saver.state 2>/dev/null)]"
stx 10 3693 none extreme ok
seen "· extreme mode" && ok || bad "x1: Stufe 2 fehlt in der Benachrichtigung"
stx 35 3790 none off ok
rec | grep -qE "battery saver|extreme mode" && bad "x1: Stufe steht noch da" || ok
# x2) leer trotz Kabel, und die eigene App fehlt auf der Liste der wichtigen Apps
wn empty_weak 0 3397
seen "Battery empty despite the cable: shutting down in 1 minute" && ok || bad "x2: Text empty_weak"
send --es kind notice --es reason extreme_app_missing --ei pct 10 --ei mv 3693
seen "to the essential apps" && ok || bad "x2: Text extreme_app_missing"
# x3) ein Modul bis v8 schickt die neuen Angaben nicht: Die App merkt sich, dass es veraltet ist
st 35 3790 none
[ "$(cat $F/saver.state 2>/dev/null)" = "OFF OLD_MODULE" ] && ok || bad "x3: saver.state [$(cat $F/saver.state 2>/dev/null)]"
# x4) die Kachel ist bei Android angemeldet und nur für das System erreichbar
cmd package query-services -a android.service.quicksettings.action.QS_TILE 2>/dev/null | grep -q "$P.ExtremeTileService" && ok || bad "x4: Kachel nicht angemeldet"
dumpsys package $P 2>/dev/null | grep -q "BIND_QUICK_SETTINGS_TILE" && ok || bad "x4: Kachel ohne Schutz"

# g1) v11: Am Schnellladegerät sagt der Status, was dort los ist
clear; stg charging gentle on
seen "charging gently at the fast charger" && ok || bad "g1: Text zum ruhigen Laden"
[ "$(cat $F/gentle.state 2>/dev/null)" = "on $(settings get global boot_count)" ] && ok || bad "g1: gentle.state [$(cat $F/gentle.state 2>/dev/null)]"
stg idle trouble ""
seen "fast charger not charging properly" && ok || bad "g1: Text bei einer Störung"
[ -e $F/gentle.state ] && bad "g1: gentle.state bleibt nach einem Status ohne gentle" || ok
stg idle alarm alarm
seen "please unplug the fast charger" && ok || bad "g1: Text im Alarm"
# g2) Die Warnung rät dort zu einem anderen Ladegerät. Zum Einschalten rät sie nur, wo es das ruhige Laden gibt und es aus ist.
send --es kind warn --es reason no_input --ei pct 70 --ei mv 4540 --es charger trouble
seen "This fast charger does not charge properly" && seen "Please use a simple charger or a computer" && ok || bad "g2: Warnung ohne ruhiges Laden"
send --es kind warn --es reason no_input --ei pct 70 --ei mv 4540 --es charger trouble --es gentle off
seen "turn on gentle charging in the app" && ok || bad "g2: Warnung mit ausgeschaltetem ruhigen Laden"

# v) Nachricht eines v5-Moduls (fertige Texte) wird unverändert gezeigt
clear; send --es kind status --ei pct 35 --es title "LEGACY 35" --es text x
seen "LEGACY 35" && ok || bad "v: v5-Nachricht nicht angezeigt"

# m2) derselbe Broadcast von der ADB-Shell-UID (ohne Root) muss abgewiesen werden
clear
[ "$(su 2000 -c 'id -u' 2>/dev/null)" = 2000 ] && ok || bad "m2: su 2000 läuft nicht als UID 2000"
out=$(su 2000 -c "$S --es kind status --ei pct 35 --ei mv 3790 --es cable none" 2>&1); sleep 2
case "$out" in *"Broadcast completed"*) ok ;; *) bad "m2: Broadcast als UID 2000 nicht gesendet [$out]" ;; esac
has 1 && bad "m2: Broadcast ohne Root wurde angenommen" || ok
st 35 3790 none
hasw 1 && ok || bad "m2: Gegenprobe, derselbe Broadcast von root kommt nicht an"

# m3) App gestoppt (force-stop) -> Broadcast kommt trotzdem an
clear; am force-stop $P; st 35 3790 none
hasw 1 && ok || bad "m3: nach force-stop nicht zugestellt"

# m5) cancel entfernt alles
st 35 3790 none; wn low 15 3713; clear
[ "$(count)" = 0 ] && ok || bad "m5: nach cancel noch Benachrichtigungen"

# s) App-Symbol: Launcher-Eintrag öffnet die Einstellungen
cmd package query-activities -a android.intent.action.MAIN -c android.intent.category.LAUNCHER 2>/dev/null | grep -q "$P" && ok || bad "s: kein App-Symbol (Launcher)"
# h6) v8: steht fest, dass die Ladegrenze hier nicht geht, zeigen die Einstellungen das unter dem Schalter
# x5) v9/v10: Die Schalter für "jetzt" zeigen den gemeldeten Zustand, nicht den Wunsch. Getippt wird hier nicht: Den Wunsch führte die
#     echte Anzeige nach dem Test aus. Die Seite ist länger als der Bildschirm, deshalb zwei Ausschnitte: ganz oben und ganz unten.
#     Android glaubt in diesem Abschnitt, das Kabel sei ab: Am Kabel sind die Schalter gesperrt, und dort steht nur das.
cmd battery unplug
send --es kind status --ei pct 35 --ei mv 3790 --es cable none --es limit unsupported --es saver off --es extreme unsupported
am start -W -n $P/.SettingsActivity >/dev/null 2>&1; sleep 2
dumpsys activity activities 2>/dev/null | grep -E "topResumedActivity|ResumedActivity" | grep -q "$P/.SettingsActivity" && ok || bad "s: Einstellungen nicht im Vordergrund (Display entsperrt?)"
UI=/data/local/tmp/akku_ui.xml; SEITE=/data/local/tmp/akku_seite.xml
dump() { rm -f $UI; uiautomator dump $UI >/dev/null 2>&1; cat $UI >> $SEITE 2>/dev/null; }
# Eine heruntergezogene Benachrichtigungsleiste verdeckt die Seite, und die Zurück-Taste schließt dann nur sie. Deshalb erst zuklappen.
seite() { cmd statusbar collapse; rm -f $SEITE; input swipe 500 600 500 1900 200; sleep 1; dump; input swipe 500 1800 500 500 200; sleep 1; dump; }
zeigt() { grep -q "$@" $SEITE 2>/dev/null; }
schalter() { zeigt "text=\"$1\"[^>]* checked=\"$2\"[^>]* enabled=\"$3\""; }                 # <text> <ein true|false> <bedienbar true|false>
seite; zeigt "Not available on this device: the kernel has no charging switch." && ok || bad "h6: Hinweis fehlt in den Einstellungen"
zeigt "Battery Saver automatically" && ok || bad "x5: Einstellung zum Sparen fehlt"
zeigt "Apps are not paused." && ok || bad "x5: Erklärung zum Energiesparmodus fehlt"
zeigt "Extreme mode: not available on this device." && ok || bad "x5: Hinweis bei fehlendem Extrem-Modus"
zeigt "Extreme mode now" && bad "x5: Schalter trotz fehlendem Extrem-Modus" || ok
zeigt "Battery Saver now" && ok || bad "x5: ohne Extrem-Modus fehlt auch der Schalter für den Energiesparmodus"
# Der Bildschirm folgt dem nächsten Status von selbst: jetzt geht es, die eigene App fehlt aber auf der Liste. Stufe 1 gilt.
stx 35 3790 none on app_missing; seite
zeigt "Extreme mode now" && ok || bad "x5: Schalter erscheint nicht"
zeigt "Always includes Battery Saver" && ok || bad "x5: Erklärung zum Extrem-Modus fehlt"
zeigt "to the essential apps. Otherwise it would be paused, too." && ok || bad "x5: Hinweis app_missing fehlt"
zeigt "Check essential apps" && schalter "Extreme mode now" false true && ok || bad "x5: am Schalter steht nicht, warum er nicht einschaltet"
schalter "Battery Saver now" true true && ok || bad "x5: der Schalter zeigt Stufe 1 nicht an"
stx 35 3790 none extreme ok; seite
zeigt -e "to the essential apps. Otherwise" -e "Check essential apps" && bad "x5: Hinweis app_missing bleibt stehen" || ok
schalter "Extreme mode now" true true && ok || bad "x5: der Schalter zeigt Stufe 2 nicht an"
schalter "Battery Saver now" true false && zeigt "Included in extreme mode" && ok || bad "x5: im Extrem-Modus nicht gesperrt oder ohne Hinweis"
stx 35 3790 none off ok; seite
zeigt "Included in extreme mode" && bad "x5: der Hinweis bleibt nach dem Extrem-Modus stehen" || ok
schalter "Battery Saver now" false true && schalter "Extreme mode now" false true && ok || bad "x5: ohne Kabel nicht aus und bereit"
zeigt "Only without a cable" && bad "x5: Hinweis auf das Kabel, obwohl keines da ist" || ok
cmd battery set ac 1; seite
schalter "Battery Saver now" false false && schalter "Extreme mode now" false false && zeigt "Only without a cable" && ok || bad "x5: am Kabel nicht gesperrt oder ohne Grund"
cmd battery reset
# g3) v11: Den Abschnitt zum ruhigen Laden gibt es nur, wenn das Modul etwas dazu meldet. Der Schalter zeigt den Wunsch aus den echten
#     Einstellungen, die Zeile darunter den gemeldeten Zustand. Passt beides nicht zusammen, sagt sie das.
zeigt "Gentle charging at fast chargers" && bad "g3: Abschnitt ohne Meldung des Moduls" || ok
if grep -q '^gentle_enabled=0' $F/settings.conf 2>/dev/null; then GW=false; J=off; JT="Off. Please do not use a fast charger."; N=on
else GW=true; J=on; JT="Active, fits this ROM."; N=off; fi
stg none "" $J; seite
schalter "Gentle charging at fast chargers" $GW true && zeigt "$JT" && ok || bad "g3: Schalter oder Zeile bei $J"
zeigt "it charges there steadily, at 3 A at most" && ok || bad "g3: Erklärung fehlt"
stg none "" stopped; seite; zeigt "Not running at the moment." && ok || bad "g3: Zeile bei stopped"
stg none "" $N; seite; zeigt "Module not responding" && ok || bad "g3: Widerspruch zwischen Schalter und Zustand nicht gemeldet"
stx 35 3790 none off ok; seite; zeigt "Gentle charging at fast chargers" && bad "g3: Abschnitt bleibt ohne Meldung stehen" || ok
# g4) Eine Meldung von vor dem letzten Start des Handys gilt nicht mehr (neues ROM ohne Root: Dann meldet niemand mehr etwas)
stg none "" $J; input keyevent KEYCODE_BACK; sleep 1; echo "$J 0" > $F/gentle.state
am start -W -n $P/.SettingsActivity >/dev/null 2>&1; sleep 11; seite
zeigt "$JT" && bad "g4: alte Meldung gilt weiter" || ok
zeigt "Module not responding" && ok || bad "g4: ohne neue Meldung fehlt der Hinweis"
# g5) Beim Öffnen fragt die App nach. Antwortet niemand, gilt auch der letzte Stand nicht mehr. Mit der nächsten Meldung steht er wieder da.
input keyevent KEYCODE_BACK; sleep 1; stg none "" $J; am start -W -n $P/.SettingsActivity >/dev/null 2>&1; seite
zeigt "$JT" && ok || bad "g5: letzter Stand fehlt gleich nach dem Öffnen"; sleep 11; seite
zeigt "Module not responding" && ! zeigt "$JT" && ok || bad "g5: ohne Antwort steht weiter der letzte Stand da"
stg none "" $J; seite; zeigt "$JT" && ok || bad "g5: nach einer neuen Meldung fehlt der Stand"
# g6) Das Modul ist beendet (stop.sh): Der Abschnitt bleibt, sein letzter Stand gilt nicht mehr
send --es kind cancel; [ "$(cat $F/gentle.state 2>/dev/null)" = "$J -1" ] && ok || bad "g6: gentle.state [$(cat $F/gentle.state 2>/dev/null)]"
seite; zeigt "Gentle charging at fast chargers" && ! zeigt "$JT" && ok || bad "g6: Abschnitt fehlt oder alter Stand"
stx 35 3790 none off ok
rm -f $UI $SEITE
input keyevent KEYCODE_BACK
# x6) v10: langes Tippen auf die Kachel öffnet Googles Liste der wichtigen Apps, nicht die App-Infos. Ohne Googles App die Einstellungen.
A=android.service.quicksettings.action.QS_TILE_PREFERENCES
cmd package query-activities --brief -a $A 2>/dev/null | grep -q "$P/.EssentialAppsActivity" && ok || bad "x6: langes Tippen führt nur zu den App-Infos"
if cmd package query-activities --brief -a android.settings.batterysaver.flipendo 2>/dev/null | grep -q flipendo/; then Z=com.google.android.flipendo/; else Z=$P/.SettingsActivity; fi
am start -a $A -p $P >/dev/null 2>&1; sleep 2
dumpsys activity activities 2>/dev/null | grep -E "topResumedActivity|ResumedActivity" | grep -q "$Z" && ok || bad "x6: nach langem Tippen steht nicht $Z im Vordergrund"
input keyevent KEYCODE_BACK
# nur das System darf sie öffnen
su 2000 -c "am start -a $A -n $P/.EssentialAppsActivity" 2>&1 | grep -qiE 'permission denial|SecurityException' && ok || bad "x6: auch andere dürfen die Seite öffnen"
clear

if [ $fail -eq 0 ]; then echo "PASS $pass"; else echo "FAILED $fail, PASS $pass"; fi
