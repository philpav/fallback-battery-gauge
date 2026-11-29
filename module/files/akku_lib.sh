# shellcheck shell=sh
# Rechenlogik der Akkuanzeige (mksh/toybox, nur Ganzzahlen).
# Spannungen in mV, Ströme in mA, Ladestand in %.

# Spannungstabelle mV:% (absteigend), dazwischen linear, außerhalb begrenzt.
# Aus dem Entladetest 29.11.: voll (00:09) bis 3,40 V (17:55) = 4556 mAh; 0 % = Abschaltgrenze.
AKKU_TABLE="${AKKU_TABLE:-4470:100 4300:90 4180:80 4075:70 3930:60 3870:50 3820:40 3780:30 3740:20 3685:10 3655:5 3590:2 3400:0}"
# Android fährt mit diesem Akku nie selbst herunter (Entladetest: hart aus bei ~2,8 V).
# Unter 3,40 V stecken nur noch ~2 % (~10 min).
SHUTDOWN_MV="${SHUTDOWN_MV:-3400}"
# Innenwiderstand in Milliohm: aus Lastsprüngen im Probelauf 28.11. (2,5-A-Sprünge: 43 mOhm, Anstecken: 51 mOhm).
R_MOHM="${R_MOHM:-45}"

is_num() {
  local n
  case "$1" in -*) n=${1#-} ;; *) n=$1 ;; esac
  case "$n" in ''|*[!0-9]*) return 1 ;; esac
  return 0
}

ocv_correct() {   # <mv> <ma> <laden 0|1>
  local drop=$(( $2 * R_MOHM / 1000 ))
  if [ "$3" = 1 ]; then echo $(( $1 - drop )); else echo $(( $1 + drop )); fi
}

soc_from_mv() {   # <mv>
  local mv=$1 e v p pv="" pp=""
  for e in $AKKU_TABLE; do
    v=${e%%:*}; p=${e##*:}
    if [ "$mv" -ge "$v" ]; then
      if [ -z "$pv" ]; then echo "$p"; else echo $(( p + (mv - v) * (pp - p) / (pv - v) )); fi
      return
    fi
    pv=$v; pp=$p
  done
  echo 0
}

round5() { echo $(( ($1 + 2) / 5 * 5 )); }

avg() {           # "<wert> <wert> ..."
  local s=0 n=0 x
  for x in $1; do s=$(( s + x )); n=$(( n + 1 )); done
  [ $n -gt 0 ] && echo $(( s / n ))
}

verdict() {       # <pct>
  if [ "$1" -ge 40 ]; then echo "kein Laden nötig"
  elif [ "$1" -ge 20 ]; then echo "bald laden"
  else echo "jetzt laden"; fi
}

cable_state() {   # <usb_online> <status> <iin_ma>
  if [ "$1" != 1 ]; then echo "kein Kabel"
  elif [ "$2" = Charging ] && [ "$3" -gt 100 ]; then echo "lädt"
  else echo "Kabel steckt, lädt NICHT"; fi
}

fmt_volt() {      # <mv> -> "4,02 V"
  local c=$(( ($1 + 5) / 10 ))
  echo "$(( c / 100 )),$(printf '%02d' $(( c % 100 ))) V"
}

akku_running() {  # <pid-datei> – Exit 0 nur, wenn die PID darin wirklich die Akkuanzeige ist
  local p; p=$(cat "$1" 2>/dev/null)
  is_num "$p" || return 1
  grep -q "akkuanzeige.sh" "/proc/$p/cmdline" 2>/dev/null
}

plausible() {     # <mv> <ma> – physikalisch mögliche Messung? (sonst als Fehlmessung behandeln)
  [ "$1" -ge 2500 ] && [ "$1" -le 4700 ] && [ "$2" -lt 10000 ]
}

termux_uid_from() {  # <Ausgabe von "pm list packages -U com.termux"> -> UID
  local x=${1##*uid:}
  [ "$x" != "$1" ] && is_num "$x" && echo "$x"
}

termux_ready() {  # <uid> <termux-bin> – nur App-UID (>= 10000) und nur nach dem Entsperren
  is_num "$1" && [ "$1" -ge 10000 ] && [ -x "$2/termux-notification" ]
}

agrees() {        # <android voltage_now µV> <pmic mV> – meldet Android wieder echte Werte?
  is_num "$1" || return 1
  local d=$(( $1 / 1000 - $2 ))
  [ $d -lt 0 ] && d=$(( -d ))
  [ $d -lt 100 ]
}

really_readable() {  # <android voltage_now µV> <pmic mV> – Akku wieder lesbar: nicht der feste
  # Ersatzwert 4200 mV (in dessen Nähe die echte Spannung beim Entladen liegt) UND gleiche Spannung
  [ "$1" != 4200000 ] && agrees "$1" "$2"
}

shutdown_due() {  # <geglättete Spannung mV> <lädt 0|1> – Akku leer und lädt nicht?
  [ "$2" != 1 ] && [ "$1" -le "$SHUTDOWN_MV" ]
}
