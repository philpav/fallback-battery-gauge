#!/bin/sh
# Tests für module/customize.sh (Installationsprüfung): bricht ohne die PMIC-Kanäle mit einer klaren Meldung ab.
#   sh tests/check_customize.sh   (CI und Mac)
cd "$(dirname "$0")/.." || exit 1
pass=0; fail=0
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
T="$(mktemp -d)"
I="$T/bus/iio/devices/iio:device0"
mkdir -p "$I"
for c in in_voltage_pm8550b_vbat_sns_qbg_input in_current_pm8550b_ichg_fb_input in_current_pm8550b_iin_fb_input; do : > "$I/$c"; done
install() { (ui_print() { echo "$*"; }; abort() { echo "ABORT $*"; exit 1; }; AKKU_SYSROOT="$T"; . ./module/customize.sh) 2>&1; }

out=$(install); rc=$?
[ $rc = 0 ] && ok || bad "alle Kanäle: Exit $rc [$out]"
case "$out" in *ABORT*) bad "alle Kanäle: Abbruch [$out]" ;; *) ok ;; esac

rm -f "$I/in_current_pm8550b_iin_fb_input"
out=$(install); rc=$?
[ $rc != 0 ] && ok || bad "iin fehlt: kein Abbruch"
case "$out" in *in_current_pm8550b_iin_fb_input*) ok ;; *) bad "iin fehlt: Kanal nicht genannt [$out]" ;; esac
case "$out" in *"ABORT ! See Supported devices: https://github.com/philpav/fallback-battery-gauge#supported-devices"*) ok ;; *) bad "iin fehlt: Hinweis fehlt [$out]" ;; esac
case "$out" in *"不支持此设备"*) ok ;; *) bad "iin fehlt: chinesische Meldung fehlt [$out]" ;; esac

# v8: die Installation nennt, ob und über welchen Schalter die Ladegrenze auf diesem Kernel geht
: > "$I/in_current_pm8550b_iin_fb_input"; Q="$T/class/qcom-battery"; mkdir -p "$Q"
out=$(install)
case "$out" in *"Charge limit: not available"*) ok ;; *) bad "kein Schalter: Hinweis fehlt [$out]" ;; esac
case "$out" in *"充电上限不可用"*) ok ;; *) bad "kein Schalter: chinesischer Hinweis fehlt [$out]" ;; esac
: > "$Q/restrict_chg"; : > "$Q/restrict_cur"; out=$(install)
case "$out" in *"Charge limit: stock charging switches found"*) ok ;; *) bad "Stock-Schalter nicht genannt [$out]" ;; esac
: > "$Q/charging_enabled"; out=$(install)
case "$out" in *"Charge limit: LineageOS charging switch found"*) ok ;; *) bad "LineageOS-Schalter nicht genannt [$out]" ;; esac

rm -rf "$T"
if [ $fail -eq 0 ]; then echo "PASS $pass"; exit 0; else echo "FAILED $fail, PASS $pass"; exit 1; fi
