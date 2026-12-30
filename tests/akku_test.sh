#!/bin/sh
# Tests für akku_lib.sh – läuft auf dem Handy (mksh/toybox):
#   cd /data/local/tmp/akkuanzeige && sh akku_test.sh
# Auf dem Rechner/CI:  AKKU_DIR=module/files sh tests/akku_test.sh
. "${AKKU_DIR:-/data/local/tmp/akkuanzeige}/akku_lib.sh"

pass=0; fail=0
assert_eq() {
  if [ "$1" = "$2" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $3: erwartet [$1], ist [$2]"; fi
}

# soc_from_mv: Spannungstabelle aus dem Entladetest 29.11. (voll 00:09 -> 3,40 V 17:55, 4556 mAh), linear, begrenzt
assert_eq 100 "$(soc_from_mv 4520)" "soc 4520 (über Tabelle)"
assert_eq 100 "$(soc_from_mv 4470)" "soc 4470"
assert_eq 98  "$(soc_from_mv 4450)" "soc 4450"
assert_eq 80  "$(soc_from_mv 4180)" "soc 4180"
assert_eq 50  "$(soc_from_mv 3870)" "soc 3870"
assert_eq 35  "$(soc_from_mv 3800)" "soc 3800"
assert_eq 20  "$(soc_from_mv 3740)" "soc 3740"
assert_eq 10  "$(soc_from_mv 3685)" "soc 3685"
assert_eq 1   "$(soc_from_mv 3500)" "soc 3500"
assert_eq 0   "$(soc_from_mv 3400)" "soc 3400"
assert_eq 0   "$(soc_from_mv 3300)" "soc 3300 (unter Tabelle)"

# ocv_correct: Lastabfall mit R = 45 mOhm (aus Lastsprüngen im Probelauf gemessen)
assert_eq 4419 "$(ocv_correct 4392 610 0)" "ocv entladen"
assert_eq 4365 "$(ocv_correct 4392 610 1)" "ocv laden"
# Probelauf 19:49: Anstecken mit 2529 mA bei 4465 mV – vorher 4352 mV (OCV), darf nicht einbrechen
assert_eq 4352 "$(ocv_correct 4465 2529 1)" "ocv beim Anstecken"
assert_eq 4000 "$(ocv_correct 4000 0 0)"   "ocv ohne Strom"

# round5
assert_eq 70  "$(round5 72)"  "round5 72"
assert_eq 75  "$(round5 73)"  "round5 73"
assert_eq 10  "$(round5 12)"  "round5 12"
assert_eq 100 "$(round5 100)" "round5 100"
assert_eq 0   "$(round5 0)"   "round5 0"

# avg: Mittelwert, Lastspitze darf nicht durchschlagen
assert_eq 4400 "$(avg "4400 4380 4390 4410 4420")" "avg gleichmäßig"
assert_eq 4180 "$(avg "4400 4400 4400 4400 3300")" "avg mit Spitze"

# cable_state: Kennungen fuer Protokoll 2
assert_eq "charging" "$(cable_state 1 Charging 1500)"    "cable laedt"
assert_eq "idle"     "$(cable_state 1 Charging 20)"      "cable kaum Strom"
assert_eq "idle"     "$(cable_state 1 "Not charging" 0)" "cable blockiert"
assert_eq "none"     "$(cable_state 0 Discharging 0)"    "cable ab"

# fmt_volt: Dezimalpunkt, gerundet (nur fuer --once)
assert_eq "4.02 V" "$(fmt_volt 4021)" "fmt 4021"
assert_eq "4.03 V" "$(fmt_volt 4025)" "fmt 4025"
assert_eq "4.00 V" "$(fmt_volt 3995)" "fmt 3995"

# is_num: kaputte Sensorwerte erkennen
is_num 4392;                      assert_eq 0 $? "is_num 4392"
is_num -17;                       assert_eq 0 $? "is_num -17"
is_num "";                        assert_eq 1 $? "is_num leer"
is_num "cat: Permission denied";  assert_eq 1 $? "is_num Fehlertext"

# plausible (Prüfbefund 5): unmögliche Messwerte verwerfen
plausible 4300 500;   assert_eq 0 $? "plausible normal"
plausible 0 500;      assert_eq 1 $? "plausible 0 V"
plausible 9000 500;   assert_eq 1 $? "plausible 9 V"
plausible 4300 12000; assert_eq 1 $? "plausible 12 A"

# agrees (Prüfbefund 4): Selbstabschaltung nur, wenn Android dieselbe Spannung meldet wie der PMIC
agrees 4290000 4300; assert_eq 0 $? "agrees 10 mV"
agrees 0 4300;       assert_eq 1 $? "agrees 0"
agrees 4200000 4400; assert_eq 1 $? "agrees fester Wert"
agrees "" 4300;      assert_eq 1 $? "agrees leer"

# really_readable (Fehler 28.11. 22:51): fester Android-Wert 4200 mV darf nie als "wieder lesbar" gelten,
# auch wenn die echte Spannung zufällig in der Nähe liegt
really_readable 4200000 4250; assert_eq 1 $? "readable fester Wert, echte 4,25 V"
really_readable 4200000 4200; assert_eq 1 $? "readable fester Wert, echte 4,20 V"
really_readable 4290000 4300; assert_eq 0 $? "readable echte Werte"
really_readable 0 4300;       assert_eq 1 $? "readable 0"

# low_count (Befund 30.11.): Herunterfahren nach der ungeglaetteten OCV, zwei Durchlaeufe in Folge.
# Messreihe 30.11. 19:19-19:25 (OCV mit 45 mOhm): Warnung bei 3391, Herunterfahren bei 3295.
c=0
for o in 3534 3512 3502 3515 3490; do c=$(low_count $c $o 0 3400); done
assert_eq 0 "$c" "low_count Reihe bis 3490"
c=$(low_count $c 3391 0 3400); assert_eq 1 "$c" "low_count 3391 (Warnung)"
c=$(low_count $c 3295 0 3400); assert_eq 2 "$c" "low_count 3295 (Herunterfahren)"
assert_eq 0 "$(low_count 1 3300 1 3400)" "low_count laedt"
assert_eq 1 "$(low_count 0 3400 0 3400)" "low_count Gleichheit zaehlt"
assert_eq 0 "$(low_count 1 3401 0 3400)" "low_count wieder darueber"

# settings_get (Nachtrag 30.11.): Einstellungen der App, streng geprüft; Ungültiges gilt als Standard
# Seit v9 bekommt es den Inhalt statt der Datei: Alle Werte stammen so aus derselben Fassung, auch wenn die App gerade speichert
SF="${TMPDIR:-/data/local/tmp}/akku_settings_test.$$"
printf 'charge_limit_enabled=1\ncharge_limit_mv=4240\nshutdown_enabled=2\nshutdown_mv=abc\nx=9999\n' > "$SF"
assert_eq 1    "$(settings_get "$(cat "$SF")" charge_limit_enabled 0 0 1)"    "settings gültig 0/1"
assert_eq 4240 "$(settings_get "$(cat "$SF")" charge_limit_mv 4300 4000 4400)" "settings gültig mV"
assert_eq 1    "$(settings_get "$(cat "$SF")" shutdown_enabled 1 0 1)"        "settings 2 ausserhalb -> Standard"
assert_eq 3400 "$(settings_get "$(cat "$SF")" shutdown_mv 3400 3200 3600)"    "settings abc -> Standard"
assert_eq 3400 "$(settings_get "$(cat "$SF")" fehlt 3400 3200 3600)"          "settings Schlüssel fehlt"
assert_eq 4300 "$(settings_get "$(cat "$SF")" x 4300 4000 4400)"              "settings 9999 ausserhalb"
assert_eq 4300 "$(settings_get "$(cat "$SF.nicht-da" 2>/dev/null)" charge_limit_mv 4300 4000 4400)" "settings Datei fehlt"
# Review-Befund 2: führende Nullen sind ungültig ("01" darf das Herunterfahren nicht ausschalten,
# "04300" wäre in dash/bash oktal)
printf 'shutdown_enabled=01\ncharge_limit_enabled=00\ncharge_limit_mv=04300\n' > "$SF"
assert_eq 1    "$(settings_get "$(cat "$SF")" shutdown_enabled 1 0 1)"        "settings 01 -> Standard"
assert_eq 0    "$(settings_get "$(cat "$SF")" charge_limit_enabled 0 0 1)"    "settings 00 -> Standard"
assert_eq 4300 "$(settings_get "$(cat "$SF")" charge_limit_mv 4300 4000 4400)" "settings 04300 -> Standard"
printf 'shutdown_enabled=0\n' > "$SF"
assert_eq 0    "$(settings_get "$(cat "$SF")" shutdown_enabled 1 0 1)"        "settings 0 bleibt 0"
: > "$SF"
assert_eq 1    "$(settings_get "$(cat "$SF")" shutdown_enabled 1 0 1)"        "settings leere Datei"
printf 'x_saver_pct=45\nsaver_pct=25\nsaver_pct_alt=40\nsaver_pct=30\nextreme_pct=15\r\nende_pct=35' > "$SF"
assert_eq 30   "$(settings_get "$(cat "$SF")" saver_pct 20 5 50)"             "settings nur der ganze Schlüssel, die letzte Zeile gilt"
assert_eq 10   "$(settings_get "$(cat "$SF")" extreme_pct 10 5 50)"           "settings Zeilenende von Windows -> Standard"
assert_eq 35   "$(settings_get "$(cat "$SF")" ende_pct 10 5 50)"              "settings letzte Zeile ohne Zeilenende"
rm -f "$SF"

# charge_action: Ladegrenze mit 100 mV Abstand; Kabel ab, Grenze aus oder OCV < 3700 geben das Laden frei
assert_eq pause  "$(charge_action 1 4300 4300 1 0)" "charge Grenze erreicht"
assert_eq keep   "$(charge_action 1 4300 4299 1 0)" "charge knapp darunter"
assert_eq resume "$(charge_action 1 4300 4200 1 1)" "charge Grenze - 100"
assert_eq keep   "$(charge_action 1 4300 4201 1 1)" "charge Grenze - 99"
assert_eq resume "$(charge_action 1 4300 4350 0 1)" "charge Kabel ab"
assert_eq resume "$(charge_action 0 4300 4350 1 1)" "charge Grenze aus"
assert_eq resume "$(charge_action 1 4300 3600 1 1)" "charge OCV unter 3700"
assert_eq keep   "$(charge_action 0 4300 4350 1 0)" "charge aus, nicht angehalten"
assert_eq keep   "$(charge_action 1 4300 4350 0 0)" "charge ohne Kabel nie anhalten"

# charge_set: schreibt und liest zurück
CN="${TMPDIR:-/data/local/tmp}/akku_node_test.$$"
echo 1 > "$CN"
charge_set "$CN" 0; assert_eq 0 $? "charge_set 0 Exit"
assert_eq 0 "$(cat "$CN")" "charge_set 0 Wert"
charge_set "$CN.nicht/da" 1; assert_eq 1 $? "charge_set unmöglich"
# Ein abgelehnter Schreibversuch zählt nicht, auch wenn der Wert schon dasteht (das zweite Freigeben, siehe unten)
RO=/proc/sys/kernel/ngroups_max; [ -e "$RO" ] || { RO="$CN.ro"; echo 1 > "$RO"; chmod 444 "$RO"; }   # auch für root gesperrt
charge_set "$RO" "$(cat "$RO")"; assert_eq 1 $? "charge_set abgelehnt, obwohl der Wert schon dasteht"
rm -f "$CN" "$CN.ro"

# noinput_count (v7, Befund 01.12.: 72 min Kabel erkannt, kein Eingangsstrom): zählt Messungen ohne Eingang
assert_eq 1 "$(noinput_count 0 1 -17 0 3730)"  "noinput erste Messung"
assert_eq 5 "$(noinput_count 4 1 -17 0 3730)"  "noinput fünfte Messung"
assert_eq 5 "$(noinput_count 4 1 49 0 3730)"   "noinput 49 mA zählt"
assert_eq 0 "$(noinput_count 4 1 50 0 3730)"   "noinput 50 mA zählt nicht"
assert_eq 0 "$(noinput_count 4 1 120 0 3730)"  "noinput voll, Handy zieht 120 mA"
assert_eq 0 "$(noinput_count 4 0 -17 0 3730)"  "noinput kein Kabel"
assert_eq 0 "$(noinput_count 4 1 -17 1 3730)"  "noinput Ladegrenze hat angehalten"
# Review-Befund: fast voll verweigert der Ladechip ("Over voltage", 28.11. 20:08 bei OCV 4,39 V) – das ist normal
assert_eq 0 "$(noinput_count 4 1 -17 0 4399)" "noinput fast voll (Over voltage) zählt nicht"
assert_eq 0 "$(noinput_count 4 1 -17 0 4200)" "noinput ab 4,20 V zählt nicht"
assert_eq 5 "$(noinput_count 4 1 -17 0 4199)" "noinput knapp unter 4,20 V zählt"
# v9, Befund 27.12.: Das Kabel versorgt das Handy (180–350 von 3000 mA), aber im Akku kommt nichts an.
# Zusätzlich: Akkustrom (negativ = lädt) und Stromgrenze der Quelle, 0 = unbekannt
assert_eq 5 "$(noinput_count 4 1 255 0 3951 0 3000)"      "noinput Akku bekommt nichts"
assert_eq 5 "$(noinput_count 4 1 255 0 3951 120 3000)"    "noinput Akku wird am Kabel leerer"
assert_eq 5 "$(noinput_count 4 1 255 0 3951 -49 3000)"    "noinput 49 mA in den Akku sind nichts"
assert_eq 0 "$(noinput_count 4 1 255 0 3951 -50 3000)"    "noinput 50 mA in den Akku reichen"
assert_eq 0 "$(noinput_count 4 1 2817 0 3951 -2700 3000)" "noinput lädt normal"
assert_eq 5 "$(noinput_count 4 1 1499 0 3951 0 3000)"     "noinput unter der Hälfte der Quelle"
assert_eq 0 "$(noinput_count 4 1 1500 0 3951 0 3000)"     "noinput ab der Hälfte braucht das Handy den Strom selbst"
assert_eq 0 "$(noinput_count 4 1 450 0 3740 30 500)"      "noinput schwache Quelle am Anschlag (20.12.)"
assert_eq 0 "$(noinput_count 4 1 255 0 3951 0 0)"         "noinput Grenze der Quelle unbekannt"
assert_eq 5 "$(noinput_count 4 1 -17 0 3730 300 0)"       "noinput kein Eingang zählt auch ohne bekannte Grenze"
assert_eq 0 "$(noinput_count 4 1 255 1 3951 0 3000)"      "noinput Akku bekommt nichts, weil die Ladegrenze angehalten hat"
assert_eq 0 "$(noinput_count 4 1 255 0 4200 0 3000)"      "noinput Akku bekommt nichts, aber ab 4,20 V"
assert_eq 0 "$(noinput_count 4 0 255 0 3951 0 3000)"      "noinput Akku bekommt nichts ohne Kabel"

# --- Schalter-Schicht (v8): zwei Varianten des Ladeschalters ---
# lineage = charging_enabled (LineageOS), restrict = restrict_chg + restrict_cur (Stock-Kernel), none = keiner
QD="${TMPDIR:-/data/local/tmp}/akku_qb_test.$$"
mkq() {  # <lineage|restrict|none> – frischer Ordner mit den Schaltern der Variante
  rm -rf "$QD"; mkdir -p "$QD"
  case $1 in
    lineage) echo 1 > "$QD/charging_enabled" ;;
    restrict) echo 0 > "$QD/restrict_chg"; echo 1000000 > "$QD/restrict_cur" ;;
  esac
}
rq() { cat "$QD/$1" 2>/dev/null; }

mkq lineage;  assert_eq lineage  "$(limit_backend "$QD")" "backend lineage"
mkq restrict; assert_eq restrict "$(limit_backend "$QD")" "backend restrict"
mkq none;     assert_eq none     "$(limit_backend "$QD")" "backend none"
# beide vorhanden: der bewährte LineageOS-Schalter gewinnt
mkq restrict; echo 1 > "$QD/charging_enabled"; assert_eq lineage "$(limit_backend "$QD")" "backend beide -> lineage"
# nur einer der beiden Stock-Schalter reicht nicht
mkq restrict; rm -f "$QD/restrict_cur"; assert_eq none "$(limit_backend "$QD")" "backend nur restrict_chg"

# lineage: anhalten, Zustand, freigeben
mkq lineage
limit_enabled lineage "$QD"; assert_eq 0 $? "lineage frei"
limit_paused lineage "$QD";  assert_eq 1 $? "lineage nicht angehalten"
limit_pause lineage "$QD";   assert_eq 0 $? "lineage pause Exit"
assert_eq 0 "$(rq charging_enabled)" "lineage pause Wert"
limit_paused lineage "$QD";  assert_eq 0 $? "lineage angehalten"
limit_enabled lineage "$QD"; assert_eq 1 $? "lineage angehalten ist nicht frei"
limit_release lineage "$QD"; assert_eq 0 $? "lineage release Exit"
assert_eq 1 "$(rq charging_enabled)" "lineage release Wert"

# Befund 27.12.: LineageOS' Treiber (qti_battery_charger.c) schickt den Strom an die Ladesoftware, bevor er seine eigene Sperre
# aufhebt. Die erste 1 nach einer 0 setzt dort deshalb noch einmal 0 A, obwohl der Schalter danach 1 liest.
mit_treiber() (  # <funktion ...> – führt sie nacheinander am nachgebauten Treiber aus -> Ladestrom, der in der Ladesoftware steht
  charge_put() {
    if [ "$2" = 1 ] && [ "$(cat "$1")" = 1 ]; then echo 12400000 > "$1.fcc"; else echo 0 > "$1.fcc"; fi
    echo "$2" > "$1"
  }
  for f in "$@"; do "$f" lineage "$QD"; done
  rq charging_enabled.fcc
)
mkq lineage; assert_eq 0        "$(mit_treiber limit_pause)"               "Treiber: angehalten"
mkq lineage; assert_eq 12400000 "$(mit_treiber limit_pause limit_release)" "Treiber: nach einer Pause wirklich frei"
mkq lineage; assert_eq 12400000 "$(mit_treiber limit_pause limit_reset)"   "Treiber: Neustart nach einer Pause gibt wirklich frei"
mkq lineage; assert_eq 12400000 "$(mit_treiber limit_reset)"               "Treiber: Start ohne Pause"

# restrict: angehalten = restrict_cur 0 und restrict_chg 1
mkq restrict
limit_enabled restrict "$QD"; assert_eq 0 $? "restrict frei"
limit_paused restrict "$QD";  assert_eq 1 $? "restrict nicht angehalten"
limit_pause restrict "$QD";   assert_eq 0 $? "restrict pause Exit"
assert_eq "1/0" "$(rq restrict_chg)/$(rq restrict_cur)" "restrict pause Werte"
limit_paused restrict "$QD";  assert_eq 0 $? "restrict angehalten"
limit_enabled restrict "$QD"; assert_eq 1 $? "restrict angehalten ist nicht frei"
# freigeben: restrict_chg 0, restrict_cur auf den gemerkten Wert, sonst Standard des Treibers
limit_release restrict "$QD" 1500000; assert_eq 0 $? "restrict release Exit"
assert_eq "0/1500000" "$(rq restrict_chg)/$(rq restrict_cur)" "restrict release gemerkter Wert"
limit_pause restrict "$QD"; limit_release restrict "$QD"
assert_eq "0/1000000" "$(rq restrict_chg)/$(rq restrict_cur)" "restrict release Standard"
# fremde Einschränkung (0,5 A): gilt als frei, nicht als angehalten
echo 1 > "$QD/restrict_chg"; echo 500000 > "$QD/restrict_cur"
limit_paused restrict "$QD";  assert_eq 1 $? "restrict fremde Einschränkung nicht angehalten"
limit_enabled restrict "$QD"; assert_eq 0 $? "restrict fremde Einschränkung ist frei"
# restrict_cur_prev: der Wert, der beim Freigeben zurückgeschrieben wird
assert_eq 500000  "$(restrict_cur_prev "$QD")" "cur_prev Wert"
echo 0 > "$QD/restrict_cur";  assert_eq 1000000 "$(restrict_cur_prev "$QD")" "cur_prev 0 -> Standard"
echo x > "$QD/restrict_cur";  assert_eq 1000000 "$(restrict_cur_prev "$QD")" "cur_prev Unsinn -> Standard"
rm -f "$QD/restrict_cur";     assert_eq 1000000 "$(restrict_cur_prev "$QD")" "cur_prev fehlt -> Standard"

# Lesefehler gilt nie als frei (der Wächter darf dann nicht enden) und nie als angehalten
mkq none
limit_enabled lineage "$QD";  assert_eq 1 $? "lineage Lesefehler nicht frei"
limit_paused lineage "$QD";   assert_eq 1 $? "lineage Lesefehler nicht angehalten"
limit_enabled restrict "$QD"; assert_eq 1 $? "restrict Lesefehler nicht frei"
limit_paused restrict "$QD";  assert_eq 1 $? "restrict Lesefehler nicht angehalten"
limit_pause lineage "$QD/nicht/da";    assert_eq 1 $? "pause unmöglich"
limit_release restrict "$QD/nicht/da"; assert_eq 1 $? "release unmöglich"
limit_pause none "$QD";                assert_eq 1 $? "pause ohne Schalter"
limit_enabled none "$QD";              assert_eq 1 $? "ohne Schalter nie frei gemeldet"

# limit_reset (Start, Ende, stop.sh, Booten): lineage schreibt immer 1
mkq lineage; echo 0 > "$QD/charging_enabled"
limit_reset lineage "$QD"; assert_eq 0 $? "reset lineage Exit"
assert_eq 1 "$(rq charging_enabled)" "reset lineage gibt frei"
# restrict gibt nur frei, wenn der Zustand "angehalten" vorliegt
mkq restrict; limit_pause restrict "$QD"
limit_reset restrict "$QD"; assert_eq 0 $? "reset restrict Exit"
assert_eq "0/1000000" "$(rq restrict_chg)/$(rq restrict_cur)" "reset restrict gibt frei"
# Grenze aus, fremde Einschränkung: nichts anfassen
echo 1 > "$QD/restrict_chg"; echo 500000 > "$QD/restrict_cur"
limit_reset restrict "$QD"; assert_eq 0 $? "reset restrict fremd Exit"
assert_eq "1/500000" "$(rq restrict_chg)/$(rq restrict_cur)" "reset restrict lässt Fremdes stehen"
limit_reset none "$QD"; assert_eq 0 $? "reset ohne Schalter"
rm -rf "$QD"

# ineffective_count (Wirkprüfung): angehalten, aber es fließen weiter mehr als 200 mA in den Akku.
# Roh-Vorzeichen des PMIC: negativ = lädt (Messprotokoll 03.12.: -2,6 A beim Laden, +0,2 A beim Entladen)
assert_eq 1 "$(ineffective_count 0 -2600)" "ineffective lädt weiter"
assert_eq 2 "$(ineffective_count 1 -201)"  "ineffective 201 mA zählt"
assert_eq 0 "$(ineffective_count 1 -200)"  "ineffective 200 mA zählt nicht"
assert_eq 0 "$(ineffective_count 1 0)"     "ineffective kein Strom"
assert_eq 0 "$(ineffective_count 1 660)"   "ineffective Akku stützt die Last (30.11. 22:43)"

# limit_state: Gerätezustand für die App
assert_eq ok          "$(limit_state lineage 0)"  "state lineage"
assert_eq ok          "$(limit_state restrict 0)" "state restrict"
assert_eq unsupported "$(limit_state none 0)"     "state none"
assert_eq failed      "$(limit_state restrict 1)" "state failed"

# net_charging (v9): "lädt" heißt, dass netto Strom in den Akku fließt (ichg negativ), nicht nur, dass etwas hereinkommt.
# Befund 20.12.: 447 mA Eingang, das Handy brauchte mehr, der Akku fiel am Kabel bis auf 2,65 V.
nc() { if net_charging "$1" "$2" "$3"; then echo 1; else echo 0; fi; }
assert_eq 1 "$(nc 1 447 -450)"   "net 447 mA herein, 450 mA in den Akku"
assert_eq 1 "$(nc 1 447 -50)"    "net 50 mA zählt"
assert_eq 0 "$(nc 1 447 -49)"    "net 49 mA zählt nicht"
assert_eq 0 "$(nc 1 447 496)"    "net entlädt trotz Kabel (20.12.)"
assert_eq 0 "$(nc 1 100 -450)"   "net kein nennenswerter Eingang"
assert_eq 0 "$(nc 0 447 -450)"   "net ohne Kabel"
assert_eq idle     "$(cable_state 1 Charging 447 496)"    "cable entlädt trotz Kabel"
assert_eq charging "$(cable_state 1 Charging 2000 -2400)" "cable lädt netto"
assert_eq charging "$(cable_state 1 Charging 2000)"       "cable ohne Akkustrom wie bis v8"
assert_eq none     "$(cable_state 0 Discharging -17 300)" "cable ohne Kabel"

# --- v11: Schnellladegerät und ruhiges Laden ---
# capped: Das Hilfsskript begrenzt den Ladestrom mit restrict_chg 1 und restrict_cur über 0. LineageOS' Schalter liest dabei 0 wie bei
# einer Pause (Test 30.12.). Angehalten ist das Laden aber nur bei 0 A.
mkl() { mkq restrict; echo "$1" > "$QD/charging_enabled"; echo "$2" > "$QD/restrict_chg"; echo "$3" > "$QD/restrict_cur"; }  # wie der Treiber von LineageOS
zst() { limit_enabled lineage "$QD"; set -- $?; limit_paused lineage "$QD"; echo "$1$?"; }                                     # 01 = frei, 10 = angehalten
mkl 1 0 7000000; assert_eq 01 "$(zst)" "lineage mit restrict: frei"
mkl 0 1 3000000; assert_eq 01 "$(zst)" "lineage auf 3 A begrenzt ist frei, nicht angehalten"
mkl 0 1 0;       assert_eq 10 "$(zst)" "lineage angehalten (1/0)"
mkl 0 0 0;       assert_eq 10 "$(zst)" "lineage Reste einer Pause (0/0)"
mkl 0 1 x;       assert_eq 10 "$(zst)" "lineage Grenze unlesbar zählt nicht als frei"
mkq lineage; echo 0 > "$QD/charging_enabled"; assert_eq 10 "$(zst)" "lineage ohne restrict wie bisher"
# Greift die Grenze gleich nach dem Freigeben wieder, ist trotzdem freigegeben. Bleibt es bei 0 A, nicht.
greift() ( rm -f "$QD/charging_enabled"; ln -s /dev/null "$QD/charging_enabled"; limit_release lineage "$QD"; echo $? )
mkl 0 1 3000000; assert_eq 0 "$(greift)" "release: Grenze greift sofort wieder"
mkl 0 1 0;       assert_eq 1 "$(greift)" "release: bleibt angehalten"

# fast_charger: <usb_real_type> <kabel mV>
fc() { if fast_charger "$1" "$2"; then echo 1; else echo 0; fi; }
for x in "PD_PPS 5000" "HVDCP 5000" "HVDCP_3 5000" "PD 9000" "? 6001"; do assert_eq 1 "$(fc ${x% *} ${x#* })" "Schnellladegerät: $x"; done
for x in "PD 5230" "USB_DCP 5000" "PD 6000" "Unknown ?" "SDP 4900"; do assert_eq 0 "$(fc ${x% *} ${x#* })" "einfache Quelle: $x"; done

# voltage_jump: <ocv vorher> <kabel vorher> <sekunden seither> <ocv> <gerade angehalten> <grenze>
vj() { if voltage_jump "$@"; then echo 1; else echo 0; fi; }
assert_eq 1 "$(vj 3990 0 318 4538 1 4300)"  "Sprung 30.12. 09:23"
assert_eq 1 "$(vj 4265 1 61 4530 1 4300)"   "Sprung 14.12. 00:15"
assert_eq 0 "$(vj 4166 1 61 4265 0 4300)"   "Sprung: 99 mV sind noch keiner"
# Kommt in derselben Messung Strom im Akku an (negativ), ist es keiner: Den Strom der Pumpe sieht diese Messstelle nicht, bei allen
# aufgezeichneten Sprüngen gab der Akku dort ab
assert_eq 1 "$(vj 3990 0 318 4538 1 4300 290)"   "Sprung 30.12. mit Akkustrom"
assert_eq 1 "$(vj 4170 1 60 4450 0 4400 -49)"    "Sprung: praktisch kein Ladestrom"
assert_eq 0 "$(vj 4170 1 60 4450 0 4400 -50)"    "kein Sprung: Es kommt Strom an"
assert_eq 0 "$(vj 3950 0 2400 4313 1 4300 -2500)" "kein Sprung: 40 min nicht gemessen, lädt gesund"
assert_eq 0 "$(vj '' 0 0 4538 1 4300)"      "Sprung: erste Messung"
assert_eq 1 "$(vj 3990 1 180 4538 0 4300)"  "Sprung: auch ohne Ladegrenze"
assert_eq 0 "$(vj 3990 1 181 4538 1 4300)"  "Sprung: am Kabel geschlafen, inzwischen normal geladen"
assert_eq 0 "$(vj 3344 0 1400 3542 0 4300)" "Sprung: Erholung eines leeren Akkus (16.12.)"
assert_eq 0 "$(vj 3578 1 61 3800 0 4300)"   "Sprung: unter 4,20 V zählt keiner"
assert_eq 1 "$(vj 4180 1 61 4310 1 4300)"   "Sprung: angehalten, eben noch 120 mV unter der Grenze"
assert_eq 0 "$(vj 4201 1 61 4310 1 4300)"   "Sprung: angehalten, eben noch 99 mV darunter"
assert_eq 0 "$(vj 4180 1 61 4310 0 4300)"   "Sprung: 130 mV ohne Anhalten"

# gentle_*: Schnittstelle zum Hilfsskript für das ruhige Laden, hier ein schlafendes Skript mit demselben Namen
GENTLE_DIR="$QD/sanft"
gibt() { if [ -e "$1" ]; then echo ja; else echo nein; fi; }
assert_eq "" "$(gentle_state)" "gentle: nicht eingerichtet"
gentle_switch 0; assert_eq nein "$(gibt "$GENTLE_DIR")" "gentle: ohne Hilfsskript wird nichts angelegt"
mkdir -p "$GENTLE_DIR"; echo 'while :; do sleep 1; done' > "$GENTLE_DIR/sanftladen.sh"
assert_eq "" "$(gentle_state)" "gentle: ein älteres Hilfsskript ohne Zustand"
gentle_switch 0; assert_eq nein "$(gibt "$GENTLE_DIR/schalter")" "gentle: auch dort kein Schalter"
sh "$GENTLE_DIR/sanftladen.sh" & GP=$!
for x in start on off ending rom crash silent alarm; do echo "$GP $x" > "$GENTLE_DIR/zustand"; assert_eq $x "$(gentle_state)" "gentle: $x"; done
echo "$GP on --ei pct 1" > "$GENTLE_DIR/zustand"; assert_eq stopped "$(gentle_state)" "gentle: Unbekanntes geht nicht an die App"
: > "$GENTLE_DIR/zustand"; assert_eq stopped "$(gentle_state)" "gentle: leere Datei"
echo "$$ on" > "$GENTLE_DIR/zustand"; assert_eq stopped "$(gentle_state)" "gentle: die Nummer gehört einem anderen Prozess"
echo "$GP on" > "$GENTLE_DIR/zustand"; kill $GP; wait $GP 2>/dev/null; assert_eq stopped "$(gentle_state)" "gentle: Prozess beendet"
gentle_switch 1; assert_eq nein "$(gibt "$GENTLE_DIR/schalter")" "gentle: an ist der Standard, dafür braucht es keine Datei"
gentle_switch 0; assert_eq 0 "$(cat "$GENTLE_DIR/schalter")" "gentle: aus"
touch -t 202601010000 "$GENTLE_DIR/schalter"; x=$(heartbeat "$GENTLE_DIR/schalter"); gentle_switch 0
assert_eq "$x" "$(heartbeat "$GENTLE_DIR/schalter")" "gentle: unverändert wird nicht neu geschrieben"
gentle_switch 1; assert_eq 1 "$(cat "$GENTLE_DIR/schalter")" "gentle: wieder an"
assert_eq "sanftladen.sh schalter zustand" "$(cd "$GENTLE_DIR" && echo *)" "gentle: keine Zwischendateien"
rm -rf "$QD"


# Sparstufen und Deinstallation (v9) mit derselben Shell in Subshells: so laufen sie in der CI ohne eigenen Schritt mit.
# Beide gleichzeitig, jede in ihrem eigenen Ordner: Nacheinander dauerten sie am Handy eineinhalb Minuten.
AUS="${TMPDIR:-/data/local/tmp}/akkutest.$$"
( . "$(dirname "$0")/saver_test.sh" ) > "$AUS.1" 2>&1 & P1=$!
( . "$(dirname "$0")/check_uninstall.sh" ) > "$AUS.2" 2>&1 & P2=$!
wait $P1 || fail=$((fail+1)); wait $P2 || fail=$((fail+1))
cat "$AUS.1" "$AUS.2"; rm -f "$AUS.1" "$AUS.2"

if [ $fail -eq 0 ]; then echo "PASS $pass"; exit 0; else echo "FAILED $fail, PASS $pass"; exit 1; fi
