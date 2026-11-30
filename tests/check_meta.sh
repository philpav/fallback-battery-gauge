#!/bin/sh
# Prüft module.prop und update.json (Update-Meldung im Root-Manager) auf die festgelegten Werte.
#   sh tests/check_meta.sh   (CI und Mac)
cd "$(dirname "$0")/.." || exit 1
pass=0; fail=0
eq() { if [ "$1" = "$2" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $3: erwartet [$1], ist [$2]"; fi; }
prop() { sed -n "s/^$1=//p" module/module.prop; }
json() { sed -n "s/.*\"$1\": *\"\{0,1\}\([^\",}]*\)\"\{0,1\}.*/\1/p" update.json | head -n 1; }
R=https://github.com/philpav/fallback-battery-gauge
V=$(prop version); C=$(prop versionCode)
eq "$C" "$V" "version gleich versionCode"
eq "Fallback Battery Gauge" "$(prop name)" "name"
eq philpav "$(prop author)" "author"
eq akkuanzeige "$(prop id)" "id"
eq "https://raw.githubusercontent.com/philpav/fallback-battery-gauge/main/update.json" "$(prop updateJson)" "updateJson"
eq "$C" "$(json versionCode)" "update.json versionCode"
eq "v$V" "$(json version)" "update.json version"
eq "$R/releases/download/v$V/fallback-battery-gauge-v$V.zip" "$(json zipUrl)" "update.json zipUrl"
eq "https://raw.githubusercontent.com/philpav/fallback-battery-gauge/main/CHANGELOG.md" "$(json changelog)" "update.json changelog"
if [ $fail -eq 0 ]; then echo "PASS $pass"; exit 0; else echo "FAILED $fail, PASS $pass"; exit 1; fi
