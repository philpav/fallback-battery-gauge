#!/bin/sh
# Tests für saver_lib.sh (Sparstufen, v9; Ausnahmen von der Akku-Optimierung, v10): Entscheidung, Zustandsdatei, Schalten und Rücknahme.
# Läuft auf dem Rechner, in der CI und auf dem Handy, ohne echte Einstellungen anzufassen:
#   AKKU_DIR=module/files sh tests/saver_test.sh
# akku_test.sh ruft diese Datei am Ende mit derselben Shell auf.
SRC="${AKKU_DIR:-/data/local/tmp/akkuanzeige}"
T="${TMPDIR:-/data/local/tmp}/savertest.$$"
mkdir -p "$T" || { echo "FAIL Vorbereitung"; exit 1; }
pass=0; fail=0
eq() { if [ "$1" = "$2" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $3: erwartet [$1], ist [$2]"; fi; }
ex() { if "$@"; then echo 0; else echo $?; fi; }   # Exit-Code als Text

# --- Nachgebautes Android (siehe fake_android.sh)
SAVER_STATE="$T/saver.state"; CPUFREQ="$T/cpufreq"; export SAVER_STATE CPUFREQ
. "$(dirname "$0")/fake_android.sh"
fake_android "$T"
fresh() { rm -f "$SAVER_STATE"; fake_reset; rm -rf "$CPUFREQ"; fake_cpufreq "$CPUFREQ"; }

. "$SRC/akku_lib.sh"
. "$SRC/saver_lib.sh"

# --- Entscheidung ---
# charge_count: spürbar geladen = einmal ab 1000 mA oder zweimal in Folge ab 300 mA netto (2 = erreicht)
eq 2 "$(charge_count 0 1 -1000)" "cc 1000 mA sofort"
eq 1 "$(charge_count 0 1 -300)"  "cc 300 mA erstes Mal"
eq 2 "$(charge_count 1 1 -300)"  "cc 300 mA zweites Mal"
eq 2 "$(charge_count 2 1 -300)"  "cc bleibt bei 2"
eq 0 "$(charge_count 1 1 -299)"  "cc 299 mA"
eq 0 "$(charge_count 1 0 -2000)" "cc ohne Kabel"
eq 0 "$(charge_count 1 1 500)"   "cc entlädt am Kabel"
# hyst: ein bei Anzeige <= Schwelle, aus erst ab Schwelle + 10
eq 1 "$(hyst 0 20 20)" "hyst auf der Schwelle"
eq 1 "$(hyst 0 5 20)"  "hyst darunter"
eq 0 "$(hyst 0 25 20)" "hyst darüber"
eq 1 "$(hyst 1 25 20)" "hyst hält bis +10"
eq 0 "$(hyst 1 30 20)" "hyst aus bei +10"
# saver_want <geladen> <von_hand> <pause> <extrem_aus> <l1> <l2>
eq 0 "$(saver_want 0 0 0 0 0 0)" "want nichts"
eq 1 "$(saver_want 0 0 0 0 1 0)" "want Sparen"
eq 2 "$(saver_want 0 0 0 0 0 1)" "want nur Extrem-Automatik"
eq 2 "$(saver_want 0 0 0 0 1 1)" "want beide Schwellen"
eq 0 "$(saver_want 1 1 0 0 1 1)" "want geladen schlägt alles"
eq 2 "$(saver_want 0 1 0 0 0 0)" "want von Hand"
eq 2 "$(saver_want 0 1 1 1 0 0)" "want von Hand schlägt Pause und Extrem-aus"
eq 0 "$(saver_want 0 0 1 0 1 1)" "want Pause"
eq 2 "$(saver_want 0 0 2 0 0 1)" "want Pause nur für den Energiesparmodus"
eq 1 "$(saver_want 0 0 0 1 1 1)" "want Extrem aus, Sparen läuft weiter"
eq 0 "$(saver_want 0 0 0 1 0 1)" "want Extrem aus, ohne Sparen"
# req_new <id> <letzte> <jetzt>
eq 0 "$(ex req_new 1000 900 1005)" "req neu"
eq 0 "$(ex req_new 1000 900 1120)" "req 120 s alt gilt noch"
eq 1 "$(ex req_new 1000 900 1121)" "req zu alt"
eq 1 "$(ex req_new 1000 1000 1005)" "req schon bearbeitet"
eq 1 "$(ex req_new 0 0 1005)" "req nie gestellt"
eq 0 "$(ex req_new 50 1000 60)" "req nach Neuinstallation: kleinere Nummer zählt auch"

# --- Zustandsdatei ---
fresh
eq "" "$(st_get cpu)" "st leer"
eq 1 "$(ex saver_dirty)" "st sauber"
st_put timeout 60000; st_put cpu 1; st_put timeout 120000
eq 120000 "$(st_get timeout)" "st überschreibt"; eq 1 "$(st_get cpu)" "st zweiter Schlüssel bleibt"
eq 0 "$(ex saver_dirty)" "st offen"
st_del timeout; st_del cpu; eq "" "$(st_get timeout)" "st gelöscht"
# Speicher voll: Eine Notiz zu löschen darf die anderen nicht mitnehmen, sonst nimmt niemand mehr etwas zurück
st_put timeout 60000; st_put cpu 1; st_put hold 1; ( ulimit -f 0; st_del hold ) 2>/dev/null
eq "60000 1" "$(st_get timeout) $(st_get cpu)" "st Speicher voll: die anderen Notizen bleiben"; st_del timeout; st_del cpu
st_put hold 1; st_put xoff 1; st_put req 1000
eq 1 "$(ex saver_dirty)" "Ausnahmen und Wunschnummer sind keine offene Änderung"

# --- Bremsen ---
fresh; brakes_on 0; eq 0 $? "t1 Exit"
eq 1 "$(sv global.low_power)" "t1 Energiesparmodus"; eq 1555200/1651200/1708800 "$(cpu)" "t1 Prozessor"
eq 30000 "$(sv system.screen_off_timeout)" "t1 Abschaltzeit"
# Der Akku kann hart ausfallen, und Android sichert seine Einstellungen selbst: Die Notiz muss vorher auf dem Speicher stehen
a=$(grep -n '^fsync .*saver.state' "$T/calls" | head -1 | cut -d: -f1); b=$(grep -n 'set-mode 1' "$T/calls" | cut -d: -f1)
[ "${a:-99}" -lt "${b:-0}" ] && x=ja || x=nein; eq ja "$x" "t1 Notiz gesichert, bevor geschaltet wird"
brakes_on 0; eq 60000 "$(st_get timeout)" "t1 zweiter Aufruf merkt sich nicht die eigenen 30 s"
brakes_off; eq 0 $? "t2 Exit"
eq "0 2016000/2803200/3187200 60000" "$(sv global.low_power) $(cpu) $(sv system.screen_off_timeout)" "t2 alles wie vorher"
eq 1 "$(ex saver_dirty)" "t2 nichts offen"
fresh; brakes_on 0; echo 120000 > "$T/s/system.screen_off_timeout"; brakes_on 0; brakes_off
eq 120000 "$(sv system.screen_off_timeout)" "t3 vom Nutzer geänderte Abschaltzeit bleibt"
fresh; echo 15000 > "$T/s/system.screen_off_timeout"; brakes_on 0
eq 15000 "$(sv system.screen_off_timeout)" "t4 kürzere Abschaltzeit bleibt"; brakes_off
eq 15000 "$(sv system.screen_off_timeout)" "t4 auch danach"
fresh; fake_plug; brakes_on 1
eq "0 1555200/1651200/1708800 30000" "$(sv global.low_power) $(cpu) $(sv system.screen_off_timeout)" "t5 am Kabel ohne Energiesparmodus"
eq "" "$(st_get low_power)" "t5 nicht als eingeschaltet gemerkt"
grep -q 'set-mode' "$T/calls" && x=ja || x=nein; eq nein "$x" "t5 kein Versuch am Kabel"
fresh; echo 1 > "$T/s/global.low_power"; brakes_on 0; brakes_off
eq 1 "$(sv global.low_power)" "t6 vom Nutzer eingeschalteter Energiesparmodus bleibt an"
fresh; echo "1344000 2016000 " > "$CPUFREQ/policy0/scaling_available_frequencies"; rm -rf "$CPUFREQ/policy7"; brakes_on 0
eq 2016000/1651200 "$(cat "$CPUFREQ/policy0/scaling_max_freq")/$(cat "$CPUFREQ/policy3/scaling_max_freq")" "t7 fehlende Stufe oder fehlender Kern wird übersprungen"
brakes_off; eq 2803200 "$(cat "$CPUFREQ/policy3/scaling_max_freq")" "t7 zurück"
# Zustand lässt sich nicht festhalten (Speicher voll, hier: Ordner fehlt) -> nichts schalten, was sich nicht zurücknehmen ließe
fresh; o=$SAVER_STATE; SAVER_STATE="$T/fehlt/state"; { brakes_on 0; x=$?; ex_on; y=$?; } 2>/dev/null; SAVER_STATE=$o
eq "1 1" "$x $y" "t8 Exit"; eq "0 $CPU_FREE 60000 off" "$(sv global.low_power) $(cpu) $(sv system.screen_off_timeout) $(fl)" "t8 nichts geschaltet"
# Android antwortet nicht (es startet gerade neu): Das heißt weder "an" noch "aus"
fresh; brakes_on 0; : > "$T/dead"; eq "" "$(lp_get)" "t9 keine Auskunft"; brakes_off; eq "1 1" "$? $(st_get low_power)" "t9 bleibt vorgemerkt"
rm -f "$T/dead"; brakes_off; eq "0 0 60000 1" "$? $(sv global.low_power) $(sv system.screen_off_timeout) $(ex saver_dirty)" "t9 nächste Runde: alles zurück"
fresh; echo 1 > "$T/s/global.low_power"; : > "$T/dead"; brakes_on 0; rm -f "$T/dead"; brakes_on 0; brakes_off
eq 1 "$(sv global.low_power)" "t9b der Energiesparmodus des Nutzers wird nicht zum eigenen"
# Ein Kern lässt sich nicht freigeben (hier: ein Ordner statt der Datei) -> nicht vergessen
# t12) schon an gesehen und jetzt aus: Das war der Nutzer, also nicht wieder einschalten. Die eigenen Bremsen gelten trotzdem.
fresh; brakes_on 0; cmd power set-mode 0; brakes_on 0 1; eq "0 $CPU_SAVE" "$(sv global.low_power) $(cpu)" "t12 vom Nutzer ausgeschaltet"
brakes_on 0 0; eq 1 "$(sv global.low_power)" "t12 noch nicht an gesehen: einschalten"
fresh; brakes_on 0; f="$CPUFREQ/policy3/scaling_max_freq"; rm -f "$f"; mkdir "$f"; brakes_off; eq "1 1" "$? $(st_get cpu)" "t10 Prozessor bleibt vorgemerkt"
rmdir "$f"; echo 1651200 > "$f"; brakes_off; eq "0 $CPU_FREE" "$? $(cpu)" "t10 nächste Runde: frei"
# Android antwortet genau beim Zurückstellen der Schwelle nicht -> der Wert des Nutzers bleibt vorgemerkt
fresh; echo 5 > "$T/s/global.low_power_sticky_auto_disable_level"; st_put sticky_level 90; : > "$T/dead"; sticky_back
eq "1 90" "$? $(st_get sticky_level)" "t11 Schwelle bleibt vorgemerkt"
rm -f "$T/dead"; sticky_back; eq "0 90 " "$? $(sv global.low_power_sticky_auto_disable_level) $(st_get sticky_level)" "t11 nächste Runde: zurück"

# --- Googles Auswahl: Es zählt die Datei der App, denn die Einstellung dazu schreibt sie nur beim Hochfahren ---
fresh; for x in mild:0 aggressive:1 ask:2; do fl_select "${x%:*}"; eq "${x#*:}" "$(fl_mode)" "m1 $x"; done
fresh; fl_set_mode 1; eq 1 "$(fl_mode)" "m2 die eigene Umstellung ist sofort zu sehen"
fresh; rm -f "$FL_MODES"; echo savings_mode_ask_key > "$T/s/secure.extra_automatic_power_save_mode"
eq 2 "$(fl_mode)" "m3 noch nie umgestellt: es gilt die Einstellung vom Hochfahren"
rm -f "$T/s/secure.extra_automatic_power_save_mode"; eq "" "$(fl_mode)" "m4 keine Auskunft"

# --- Extrem-Modus ---
fresh; brakes_on 0
eq off "$(fl_state)" "x1 vorher aus"; ex_on; eq 0 $? "x1 Exit"
eq on "$(fl_state)" "x1 läuft"; eq 0 "$(st_get extreme)" "x1 alter Modus gemerkt"
ex_off; eq 0 $? "x1 aus Exit"; eq "off 0" "$(fl_state) $(fl_mode)" "x1 aus, Modus wie vorher"
eq "" "$(st_get extreme)" "x1 nichts offen"
fresh; brakes_on 0; fl_select ask; ex_on; ex_off
eq "off 2" "$(fl_state) $(fl_mode)" "x1 Modus 'fragen' bleibt erhalten"
fresh; brakes_on 0; fl_select aggressive; ex_on; ex_off; eq 0 $? "x2 Exit"
eq "on 1" "$(fl_state) $(fl_mode)" "x2 Modus 'immer' bleibt, solange der Energiesparmodus an ist"
eq "" "$(st_get extreme)" "x2 nichts offen"
fresh; brakes_on 0; fl_select aggressive; ex_on; ex_off 0
eq "off 0" "$(fl_state) $(fl_mode)" "x2b von Hand aus setzt den Modus auf 0"
fresh; brakes_on 0; ex_on; fl_select ask; ex_off
eq "off 2" "$(fl_state) $(fl_mode)" "x2c inzwischen umgestellter Modus bleibt, die Apps laufen wieder"
fresh; brakes_on 0; echo '<map></map>' > "$FL_PREFS"; ex_on; eq 2 $? "x3 eigene App fehlt"
grep -q 'update_flipendo_mode:i:1' "$T/calls" && x=ja || x=nein; eq nein "$x" "x3 nichts pausiert"
echo '<map><boolean name="io.github.philpav.fallbackbatterygauge" value="false" /></map>' > "$FL_PREFS"; ex_on; eq 2 $? "x3b abgewählt zählt als fehlend"
fresh; brakes_on 0; rm -f "$FL_PREFS"; : > "$T/app_paused"; ex_on; eq 2 $? "x3c Liste unlesbar, App doch pausiert"
eq off "$(fl_state)" "x3c wieder zurückgenommen"
fresh; brakes_on 0; : > "$T/fl_dead"; ex_on; eq 1 $? "x4 Anbieter antwortet nicht"
eq 4 "$(grep -c get_flipendo_state "$T/calls")" "x4 nach zwei Fehlern je Richtung wird aufgegeben"
eq 0 "$(st_get extreme)" "x4 Ausgang unklar: bleibt zum Zurücknehmen vorgemerkt"
rm -f "$T/fl_dead"; ex_off; eq "0 off " "$? $(fl_state) $(st_get extreme)" "x4 nächste Runde: bestätigt aus, nichts offen"
fresh; brakes_on 0; ex_on; : > "$T/no_fl"; : > "$T/pm_dead"; ex_off; eq 0 "$(st_get extreme)" "x6 Paketdienst stumm: Änderung nicht vergessen"
rm -f "$T/pm_dead"; ex_off; eq "0 " "$? $(st_get extreme)" "x6 Googles App wirklich entfernt: nichts mehr offen"
fresh; brakes_on 0; fl_select aggressive; : > "$T/fl_on"; ex_off
eq "on 1" "$(fl_state) $(fl_mode)" "x7 Googles 'immer' ohne Zutun des Moduls bleibt"
ex_off 0; eq "off 0" "$(fl_state) $(fl_mode)" "x7 von Hand aus schaltet es ab"
fresh; ex_off 0; eq "0 0" "$? $(grep -c content "$T/calls")" "x8 von Hand aus, wenn nichts läuft: kein Aufruf"
# Googles App erfährt nicht auf jedem ROM, dass der Energiesparmodus aus ist: Auch bei "immer" darf keine App pausiert bleiben
fresh; fl_select aggressive; brakes_on 0; ex_on; saver_reset; eq "0 off 1" "$? $(fl_state) $(fl_mode)" "x9 alles zurück, Modus 'immer' bleibt"
fresh; fl_select aggressive; brakes_on 0; : > "$T/fl_on"; brakes_off; eq "0 off 1" "$? $(fl_state) $(fl_mode)" "x9b Stufe 1 bei 'immer': danach läuft nichts mehr"
fresh; fl_select aggressive; brakes_on 0; : > "$T/fl_on"; : > "$T/fl_dead"; brakes_off
eq "1 0 1" "$? $(sv global.low_power) $(st_get low_power)" "x9c Googles App stumm: bleibt vorgemerkt"
rm -f "$T/fl_dead"; brakes_off; eq "0 off " "$? $(fl_state) $(st_get low_power)" "x9c nächste Runde: aus, nichts offen"
fresh; eq 0 "$(ex fl_installed)" "x5 vorhanden"; : > "$T/no_fl"; eq 1 "$(ex fl_installed)" "x5 nicht vorhanden"

# --- Ausnahmen von der Akku-Optimierung (v10) ---
# U, S und W sind ausgenommen, W ist eine wichtige App. Ihre Namen beginnen gleich, damit ungenaue Vergleiche auffallen.
U=com.foo; S=com.foo.bar; W=com.foo.baz; N=com.neu
kurz() { LC_ALL=C sort | sed -e "s/^$U\$/U/" -e "s/^$S\$/S/" -e "s/^$W\$/W/" -e "s/^$N\$/N/" | tr '\n' ' ' | sed 's/ $//'; }
liste() { kurz < "$T/idle"; }                                          # wer gerade ausgenommen ist
gemerkt() { st_get exempt | tr ',' '\n' | kurz; }
rufe() { grep -c "^cmd deviceidle whitelist $1" "$T/calls"; }          # <-|+> Aufrufe, die Ausnahmen nehmen oder zurückgeben
zeile() { x=$(grep -n -- "$1" "$T/calls" | tail -n 1 | cut -d: -f1); echo "${x:-0}"; }
lage() { fresh; echo 1 > "$T/s/global.low_power"; fake_exempt $U $S $W; fake_wichtig $W; }    # vom Modul ist noch nichts gemerkt
lage; ex_on; eq "0 W U S" "$? $(liste) $(gemerkt)" "e1 pausierte Apps verlieren ihre Ausnahme"
ex_off; eq "0 U S W 1" "$? $(liste) $(ex saver_dirty)" "e1 danach wie vorher, nichts offen"
# Reihenfolge: pausieren, merken (auf dem Speicher), wegnehmen; zurückgeben, dann erst fortsetzen. Je ein Aufruf für alle.
lage; ex_on; a=$(zeile update_flipendo_mode:i:1); b=$(zeile "^fsync $SAVER_STATE"); c=$(zeile '^cmd deviceidle whitelist -')
[ "$a" -gt 0 ] && [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ] && x=ja || x="nein ($a $b $c)"; eq "ja 1" "$x $(rufe -)" "e2 Reihenfolge beim Einschalten"
ex_off; a=$(zeile '^cmd deviceidle whitelist +'); b=$(zeile update_flipendo_mode:i:0)
[ "$a" -gt 0 ] && [ "$a" -lt "$b" ] && x=ja || x="nein ($a $b)"; eq "ja 1" "$x $(rufe +)" "e2 Reihenfolge beim Ausschalten"
eq 0 "$(grep '^cmd deviceidle whitelist [-+]' "$T/calls" | grep -cE "$W|vending|shell")" "e3 wichtige Apps und die Listen des ROMs bleiben unberührt"
# Android nimmt U wieder auf die Liste (Uhren-Apps bei jeder Verbindung), und N wird neu ausgenommen
lage; ex_on; fake_exempt $U $N; exempt_sync; eq "0 W N U S" "$? $(liste) $(gemerkt)" "e4 jede Runde: die gemerkten Apps"
exempt_sync alle; eq "0 W U S N" "$? $(liste) $(gemerkt)" "e4 alle: auch neu ausgenommene, der Merker wächst"
ex_off; eq "U S W N" "$(liste)" "e4 alle bekommen sie zurück"
lage; ex_on; fake_wichtig $W $S; exempt_sync; eq "W U S" "$(liste) $(gemerkt)" "e5 jede Runde: S noch nicht zurück"
exempt_sync alle; eq "S W U" "$(liste) $(gemerkt)" "e5 alle: S ist jetzt wichtig und bekommt sie zurück"
# Android speichert die Liste verzögert. Geht das Handy vorher aus, muss der nächste Start die Ausnahme noch einmal zurückgeben.
lage; ex_on; echo nie > "$T/idle_spaet"; saver_reset; eq "2 U S W U S" "$? $(liste) $(gemerkt)" "e6 zurück, aber noch nicht gespeichert"
fake_idle_neustart; eq W "$(liste)" "e6 Vorbedingung: das Handy ging vorher aus"
saver_reset; eq "2 U S W" "$? $(liste)" "e6 nach dem Start wieder zurückgegeben"
fake_idle_save; saver_reset; eq "0 U S W " "$? $(liste) $(gemerkt)" "e6 gespeichert: nichts mehr gemerkt"
lage; echo nie > "$T/idle_spaet"; ex_on; : > "$T/idle_dead"; saver_reset
eq "1 U S" "$? $(gemerkt)" "e7 Android antwortet nicht: bleibt gemerkt, auch wenn die alte Datei sie noch enthält"
rm -f "$T/idle_dead"; saver_reset; eq "0 U S W " "$? $(liste) $(gemerkt)" "e7 danach zurück"
lage; ex_on; fake_uninstall $S; saver_reset; eq "0 U W " "$? $(liste) $(gemerkt)" "e8 deinstalliert: fällt aus dem Merker"
lage; ex_on; echo nie > "$T/idle_spaet"; fake_uninstall $S; saver_reset; eq "2 U" "$? $(gemerkt)" "e8 nur die deinstallierte"
lage; ex_on; : > "$T/fl_dead"; ex_off; eq "1 0 U S W" "$? $(st_get extreme) $(liste)" "e9 Googles App stumm: die Ausnahmen kommen trotzdem zurück"
# Ein anderes ROM speichert anders: nicht auf einen Eintrag warten, den es nie gibt
for x in fehlt abx; do
  lage; ex_on; IDLE_FILE="$T/idle.$x"; [ $x = abx ] && printf 'ABX\000\002com.foo' > "$IDLE_FILE"
  saver_reset; eq "0 U S W " "$? $(liste) $(gemerkt)" "e10 Datei $x: Androids Antwort genügt"; IDLE_FILE="$T/deviceidle.xml"
done
lage; : > "$T/fl_on"; o=$SAVER_STATE; SAVER_STATE="$T/fehlt/state"; exempt_sync alle 2>/dev/null; x=$?; SAVER_STATE=$o
eq "1 0 U S W" "$x $(rufe -) $(liste)" "e11 nicht gemerkt, also auch nicht weggenommen"
lage; for f in apps idle; do echo 'com.a;b' >> "$T/$f"; done; ex_on; ex_off; eq 0 "$(grep -c 'com\.a' "$T/calls")" "e12 fremde Zeichen im Paketnamen"
lage; : > "$T/fl_dead"; ex_on; eq "1 0 U S W" "$? $(rufe -) $(liste)" "e13 Extrem startet nicht: nichts weggenommen"
lage; echo '<map></map>' > "$FL_PREFS"; ex_on; eq "2 0 U S W" "$? $(rufe -) $(liste)" "e13 eigene App fehlt: nichts weggenommen"
lage; : > "$T/fl_on"; : > "$T/pkg_dead"; exempt_sync alle; eq "1 0 U S W" "$(grep -c . "$T/pkg_calls") $(rufe -) $(liste)" "e14 Paketdienst stumm: nur einmal fragen"
lage; : > "$T/user10"; eq "free 1" "$(pkg_state $U) $(ex app_paused)" "e15 nur im Arbeitsprofil pausiert"
: > "$T/fl_on"; eq "paused free gone" "$(pkg_state $U) $(pkg_state $W) $(pkg_state com.fehlt)" "e15 pausiert, wichtig, nicht installiert"
: > "$T/pkg_dead"; eq "" "$(pkg_state $U)" "e15 keine Auskunft"
fresh; brakes_on 0; ex_on; : > "$T/calls"; exempt_sync; saver_reset; eq "0 0" "$? $(grep -c deviceidle "$T/calls")" "e16 nichts gemerkt: kein Aufruf"
# Jeder Aufruf ohne Antwort kostet das volle Zeitlimit: höchstens einer je Durchgang
lage; ex_on; fake_wichtig $W $S; : > "$T/idle_dead"; : > "$T/calls"; exempt_sync alle; eq 1 "$(grep -c deviceidle "$T/calls")" "e17 stumm beim Nachsehen: ein Aufruf"
: > "$T/calls"; saver_reset; eq "1 1" "$? $(grep -c deviceidle "$T/calls")" "e17 stumm beim Zurückgeben: ein Aufruf"
lage; ex_on; echo nie > "$T/idle_spaet"; saver_reset; : > "$T/calls"; saver_reset; eq "2 0" "$? $(grep -c '^fsync' "$T/calls")" "e18 unveränderter Merker: nicht neu geschrieben"
# Der Akku fällt gleich nach dem Ende hart aus, Android hat die Liste noch nicht gespeichert: Der Merker muss auch dann auf dem Speicher
# stehen, wenn danach noch andere Einträge gestrichen wurden (Durchsicht 28.12.)
lage; brakes_on 0; ex_on; echo nie > "$T/idle_spaet"; saver_reset; eq "2 U S" "$? $(gemerkt)" "e19 Vorbedingung: zurück, aber noch gemerkt"
fake_stromausfall; saver_reset; eq "U S W" "$(liste)" "e19 Stromausfall gleich danach: Ausnahmen wieder da"

# --- Nach dem Laden: Android soll den Energiesparmodus nicht zurückholen ---
fresh; brakes_on 0; fake_plug; sticky_clear 1
eq "0 null" "$(sv global.low_power_sticky) $(sv global.low_power_sticky_auto_disable_level)" "s1 vergessen, Schwellwert wieder gelöscht"
[ -f "$T/pending" ] && x=ja || x=nein; eq nein "$x" "s1 Android merkt ihn sich nicht mehr"
fresh; echo 80 > "$T/s/global.low_power_sticky_auto_disable_level"; brakes_on 0; fake_plug; sticky_clear 0
eq "0 80" "$(sv global.low_power_sticky) $(sv global.low_power_sticky_auto_disable_level)" "s1 vorhandener Schwellwert wieder da"
fresh; echo 0 > "$T/s/global.low_power_sticky_auto_disable_enabled"; brakes_on 0; fake_plug; : > "$T/calls"; sticky_clear 0
eq "1 0" "$(sv global.low_power_sticky) $(grep -c put "$T/calls")" "s2 vom Nutzer gewollt (Deaktivieren ab 90 % aus): unverändert"
sticky_clear 1; eq 0 "$(sv global.low_power_sticky)" "s2 vom Modul eingeschaltet: trotzdem vergessen"

# --- Rücknahme ---
fresh; brakes_on 0; ex_on; st_put hold 1; st_put xoff 1; st_put req 77
saver_reset; eq 0 $? "r1 Exit"
eq "0 2016000/2803200/3187200 60000 off 0" "$(sv global.low_power) $(cpu) $(sv system.screen_off_timeout) $(fl_state) $(fl_mode)" "r1 alles zurück"
eq "1 1 77" "$(st_get hold) $(st_get xoff) $(st_get req)" "r1 Ausnahmen und Wunschnummer bleiben"
fresh; brakes_on 0; ex_on; : > "$T/fl_dead"; saver_reset; eq 1 $? "r2 Anbieter stumm: noch nicht fertig"
eq 0 "$(st_get extreme)" "r2 bleibt vorgemerkt"; eq 60000 "$(sv system.screen_off_timeout)" "r2 die Bremsen sind trotzdem gelöst"
rm -f "$T/fl_dead"; saver_reset; eq 0 $? "r2 zweiter Versuch"; eq off "$(fl_state)" "r2 aus"
fresh; brakes_on 0; fake_plug; saver_reset
eq "0 1" "$(sv global.low_power_sticky) $(ex saver_dirty)" "r3 am Kabel: kommt nach dem Abstecken nicht zurück"
fresh; saver_reset; eq "0 0" "$? $(grep -c . "$T/calls")" "r4 ohne offene Änderung kein einziger Aufruf"

rm -rf "$T"
if [ $fail -eq 0 ]; then echo "PASS $pass (saver)"; exit 0; else echo "FAILED $fail, PASS $pass (saver)"; exit 1; fi
