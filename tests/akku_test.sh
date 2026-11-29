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

# verdict: Stufen
assert_eq "kein Laden nötig" "$(verdict 40)" "verdict 40"
assert_eq "bald laden"       "$(verdict 39)" "verdict 39"
assert_eq "bald laden"       "$(verdict 20)" "verdict 20"
assert_eq "jetzt laden"      "$(verdict 19)" "verdict 19"

# cable_state
assert_eq "lädt"                     "$(cable_state 1 Charging 1500)"       "cable lädt"
assert_eq "Kabel steckt, lädt NICHT" "$(cable_state 1 Charging 20)"         "cable kaum Strom"
assert_eq "Kabel steckt, lädt NICHT" "$(cable_state 1 "Not charging" 0)"    "cable blockiert"
assert_eq "kein Kabel"               "$(cable_state 0 Discharging 0)"       "cable ab"

# fmt_volt: Dezimalkomma, gerundet
assert_eq "4,02 V" "$(fmt_volt 4021)" "fmt 4021"
assert_eq "4,03 V" "$(fmt_volt 4025)" "fmt 4025"
assert_eq "4,00 V" "$(fmt_volt 3995)" "fmt 3995"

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

# termux_uid_from / termux_ready (Prüfbefund 1): nie mit leerer oder System-UID, nicht vor dem Entsperren
assert_eq 10534 "$(termux_uid_from "package:com.termux uid:10534")" "uid aus pm"
assert_eq ""    "$(termux_uid_from "")"                              "uid leer"
TD="${TMPDIR:-/data/local/tmp}/akku_tr_test.$$"; mkdir -p $TD; : > $TD/termux-notification; chmod 755 $TD/termux-notification
termux_ready ""    $TD;          assert_eq 1 $? "ready leere UID"
termux_ready 0     $TD;          assert_eq 1 $? "ready UID 0"
termux_ready 10534 /nonexistent; assert_eq 1 $? "ready gesperrt"
termux_ready 10534 $TD;          assert_eq 0 $? "ready ok"
rm -rf $TD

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

# shutdown_due (Entladetest 29.11.: Android fährt nie selbst herunter, Handy lief bis 2,8 V):
# bei geglätteter Spannung <= 3,40 V herunterfahren, außer es lädt
shutdown_due 3400 0; assert_eq 0 $? "shutdown 3,40 V"
shutdown_due 3401 0; assert_eq 1 $? "shutdown 3,401 V"
shutdown_due 3300 1; assert_eq 1 $? "shutdown lädt"
shutdown_due 2826 0; assert_eq 0 $? "shutdown 2,83 V"

if [ $fail -eq 0 ]; then echo "PASS $pass"; exit 0; else echo "FAILED $fail, PASS $pass"; exit 1; fi
