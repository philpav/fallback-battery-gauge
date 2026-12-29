# shellcheck shell=sh
# Sparstufen (v9): unter einer Schwelle Androids Energiesparmodus mit eigenen Bremsen (Stufe 1), darunter
# Googles Extrem-Energiesparmodus (Stufe 2). Seit v10 ruhen in Stufe 2 auch die Ausnahmen von der Akku-Optimierung.
# Wird nach akku_lib.sh eingebunden (braucht is_num und APP_PKG).
#
# Jede Änderung am Gerät steht VOR dem Schalten in der Zustandsdatei. saver_reset nimmt alles daraus zurück; die
# Anzeige, stop.sh, service.sh, der Wächter und das Aufräumskript für den nächsten Start benutzen dieselbe Funktion.
SAVER_STATE="${SAVER_STATE:-/data/local/tmp/akkuanzeige/saver.state}"
# Der Root-Manager legt hier "disable" oder "remove" an, wenn das Modul abgeschaltet oder entfernt werden soll
AKKU_MODDIR="${AKKU_MODDIR:-/data/adb/modules/akkuanzeige}"
SAVER_CLEAN="${AKKU_SERVICED:-/data/adb/service.d}/fallback-battery-gauge-cleanup.sh"   # siehe cleanup_write
CPUFREQ="${CPUFREQ:-${AKKU_SYSROOT:-/sys}/devices/system/cpu/cpufreq}"
SAVER_PAUSE="${SAVER_PAUSE:-1}"          # Sekunden zwischen zwei Nachfragen beim Extrem-Modus
SAVER_TIMEOUT_MS=30000                   # höchste Abschaltzeit des Bildschirms, solange gespart wird
# Prozessor-Obergrenzen je Kern-Gruppe (kHz): das Sparprofil, das das ROM selbst mitbringt (Snapdragon 8 Gen 2)
CPU_CAPS="${CPU_CAPS:-0:1555200 3:1651200 7:1708800}"
FL_PKG=com.google.android.flipendo       # Googles Extrem-Energiesparmodus; seine Dateien: die wichtigen Apps, der Modus
FL_PREFS="${FL_PREFS:-/data/user_de/0/$FL_PKG/shared_prefs/allowed_app_list_preferences.xml}"
FL_MODES="${FL_MODES:-/data/user_de/0/$FL_PKG/shared_prefs/settings_preferences.xml}"
IDLE_FILE="${IDLE_FILE:-/data/system/deviceidle.xml}"   # hier speichert Android die Ausnahmen des Nutzers, fünf Sekunden verzögert

# --- Entscheidung (reine Funktionen) ---

charge_count() {  # <bisher> <usb_online> <ichg_ma> -> 0..2; 2 = spürbar geladen
  # einmal ab 1000 mA netto oder zweimal in Folge ab 300 mA. Ein steckendes Kabel allein sagt nichts (25.12.: 22 min ohne Strom).
  if [ "$2" != 1 ]; then echo 0
  elif [ "$3" -le -1000 ]; then echo 2
  elif [ "$3" -le -300 ]; then if [ "$1" -ge 1 ]; then echo 2; else echo 1; fi
  else echo 0; fi
}

hyst() {          # <aktiv 0|1> <angezeigte %> <schwelle> -> 0|1: ein bei <= Schwelle, aus erst ab Schwelle + 10
  if [ "$2" -le "$3" ]; then echo 1
  elif [ "$1" = 1 ] && [ "$2" -lt $(( $3 + 10 )) ]; then echo 1
  else echo 0; fi
}

saver_want() {    # <geladen> <von_hand> <pause> <extrem_aus> <schwelle 1 aktiv> <schwelle 2 aktiv> -> Stufe 0|1|2
  # Bei Pause 1 warten beide Automatiken. Bei 2 wartet nur die des Energiesparmodus, dann ist <schwelle 1 aktiv> schon 0.
  if [ "$1" = 1 ]; then echo 0
  elif [ "$2" = 1 ]; then echo 2
  elif [ "$3" = 1 ]; then echo 0
  elif [ "$6" = 1 ] && [ "$4" != 1 ]; then echo 2
  elif [ "$5" = 1 ]; then echo 1
  else echo 0; fi
}

req_new() {       # <nummer> <zuletzt bearbeitet> <jetzt> – Exit 0 nur für einen neuen Wunsch von Hand, höchstens 2 min alt
  # Die Nummer ist der Zeitpunkt des Wunsches (Unix-Sekunden). So löst weder ein Neustart noch eine Neuinstallation einen alten aus.
  [ "$1" -gt 0 ] && [ "$1" != "$2" ] && [ $(( $3 - $1 )) -le 120 ]
}

# --- Zustandsdatei: eine Zeile je Schlüssel. Offene Änderungen: low_power, cpu, timeout, extreme, sticky_level und
#     exempt (Apps ohne ihre Ausnahme von der Akku-Optimierung, mit Komma getrennt).
#     Keine Änderungen am Gerät: hold (Pause), xoff (Extrem aus), low (tiefster Stand seither), hand (Energiesparmodus von Hand
#     ein), req und sreq (letzter Wunsch zu Extrem und zum Energiesparmodus), seen (Bremsen schon einmal gesetzt).

#     Misslingt das Schreiben (Speicher voll), bleibt die Datei, wie sie war: Ohne Notiz nähme niemand mehr etwas zurück.

st_get() { sed -n "s/^$1=//p" "$SAVER_STATE" 2>/dev/null | tail -n 1; }
st_rest() { [ ! -f "$SAVER_STATE" ] || grep -v "^$1=" "$SAVER_STATE" || [ $? = 1 ]; }   # die anderen Zeilen (grep: 1 = keine)
# Dieser Akku fällt auch hart aus (20.12., danach standen Nullbytes in log.csv). Android sichert seine Einstellungen selbst, also muss
# die Notiz vorher auf dem Speicher stehen. Das gilt auch beim Streichen: Die anderen Zeilen stehen danach nur noch in der neuen
# Datei, und eine zurückgegebene Ausnahme speichert Android erst fünf Sekunden später. Nur das Gerät kennt den Befehl fsync.
st_del() {
  [ -f "$SAVER_STATE" ] || return 0
  grep -q "^$1=" "$SAVER_STATE"; [ $? != 1 ] || return 0     # steht nicht darin: nichts neu schreiben
  st_rest "$1" > "$SAVER_STATE.$$" && mv "$SAVER_STATE.$$" "$SAVER_STATE" || return 1
  fsync "$SAVER_STATE" 2>/dev/null
  return 0
}
st_put() {
  { st_rest "$1" && echo "$1=$2"; } > "$SAVER_STATE.$$" && mv "$SAVER_STATE.$$" "$SAVER_STATE" || return 1
  fsync "$SAVER_STATE" 2>/dev/null
  return 0
}
SAVER_KEYS='low_power|cpu|timeout|extreme|sticky_level'
saver_dirty() {   # [schlüssel|schlüssel] – Ist noch eine Änderung am Gerät offen?
  [ -f "$SAVER_STATE" ] && grep -q -E "^(${1:-$SAVER_KEYS|exempt})=" "$SAVER_STATE" 2>/dev/null
}

# --- Schalten. Jeder Systemaufruf hat ein Zeitlimit: Ein hängender Dienst darf das Herunterfahren nie aufhalten.

q() { timeout "${SAVER_LIMIT:-5}" "$@" 2>/dev/null; }
lp_get() {        # Androids Energiesparmodus -> 0 | 1, leer ohne Auskunft (Android startet gerade neu): Das heißt nicht "aus"
  case "$(q settings get global low_power)" in 1) echo 1 ;; 0|null) echo 0 ;; esac
}

cpu_set() {       # <an 0|1> – Obergrenze setzen oder freigeben; fehlt ein Kern oder eine Stufe, bleibt er unberührt.
  # Exit 1, wenn ein Kern den Wert nicht angenommen hat
  local e d f rc=0
  for e in $CPU_CAPS; do
    d="$CPUFREQ/policy${e%%:*}"; f=${e#*:}
    [ -w "$d/scaling_max_freq" ] && grep -qw "$f" "$d/scaling_available_frequencies" 2>/dev/null || continue
    # Frei heißt immer cpuinfo_max_freq: scaling_max_freq zeigt beim Lesen auch eine Drosselung wegen Hitze
    [ "$1" = 1 ] || f=$(cat "$d/cpuinfo_max_freq" 2>/dev/null)
    [ -n "$f" ] && { echo "$f" > "$d/scaling_max_freq"; } 2>/dev/null || rc=1
  done
  return $rc
}

brakes_on() {     # <usb_online> [war schon an 0|1] – Stufe 1; in jeder Runde aufrufbar. Am Kabel lehnt Android den Energiesparmodus ab.
  # War er in dieser Stufe schon an, schaltet ihn nur der Nutzer aus: Dann bleibt er hier aus, saver_user (akkuanzeige.sh) entscheidet.
  # Lässt sich der alte Zustand nicht festhalten (Speicher voll), wird auch nichts geschaltet.
  local v
  if [ "$1" != 1 ] && [ "${2:-0}" != 1 ] && [ "$(lp_get)" = 0 ]; then
    st_put low_power 1 && q cmd power set-mode 1 > /dev/null
  fi
  [ -n "$(st_get cpu)" ] || st_put cpu 1 || return 1
  cpu_set 1
  # Abschaltzeit nur beim ersten Mal: Stellt der Nutzer sie danach um, gilt sein Wert.
  if [ -z "$(st_get seen)" ]; then
    v=$(q settings get system screen_off_timeout)
    if is_num "$v" && [ "$v" -gt $SAVER_TIMEOUT_MS ]; then
      st_put timeout "$v" && q settings put system screen_off_timeout $SAVER_TIMEOUT_MS
    fi
    is_num "$v" && st_put seen 1
  fi
  return 0
}

brakes_off() {    # Exit 0 nur, wenn alles gelöst ist; sonst bleibt der Rest in der Zustandsdatei für die nächste Runde
  local o v rc=0
  o=$(st_get timeout)
  if [ -n "$o" ]; then
    v=$(q settings get system screen_off_timeout)
    if [ "$v" = $SAVER_TIMEOUT_MS ]; then
      q settings put system screen_off_timeout "$o"; v=$(q settings get system screen_off_timeout)
      [ "$v" = "$o" ] || v=""
    fi
    if is_num "$v"; then st_del timeout; else rc=1; fi     # ein anderer Wert ist der des Nutzers und bleibt
  fi
  if [ -n "$(st_get cpu)" ]; then if cpu_set 0; then st_del cpu; else rc=1; fi; fi
  if [ -n "$(st_get low_power)" ]; then
    case "$(lp_get)" in 1) q cmd power set-mode 0 > /dev/null ;; 0) sticky_clear 1 ;; esac
    if [ "$(lp_get)" != 0 ]; then rc=1
    # Steht Googles App auf "immer", lief Extrem mit. Nicht jedes ROM sagt ihr, dass der Energiesparmodus aus ist: anstoßen
    elif [ "$(fl_mode)" = 1 ] && ! { fl_set_mode 1 && fl_wait off; }; then rc=1
    else st_del low_power; fi
  fi
  st_del seen
  return $rc
}

sticky_clear() {  # <vom_modul_eingeschaltet 0|1> – am Kabel: Android soll den Energiesparmodus nach dem Abstecken nicht zurückholen
  # Android vergleicht dafür den Ladestand mit low_power_sticky_auto_disable_level, sieht mit diesem Akku aber immer 60 %.
  # Es prüft neu, sobald sich der Wert ändert: kurz verstellen genügt, danach steht wieder der alte.
  local o l=5
  [ "$(q settings get global low_power_sticky)" = 1 ] && [ "$(lp_get)" = 0 ] || return 0
  # "Deaktivieren ab 90 %" vom Nutzer ausgeschaltet: Er will den Modus behalten, außer das Modul hatte ihn eingeschaltet
  if [ "$1" != 1 ] && [ "$(q settings get global low_power_sticky_auto_disable_enabled)" = 0 ]; then return 0; fi
  o=$(q settings get global low_power_sticky_auto_disable_level); [ -n "$o" ] || return 1
  [ "$o" = 5 ] && l=6
  st_put sticky_level "$o" || return 1
  q settings put global low_power_sticky 0
  q settings put global low_power_sticky_auto_disable_level $l
  sleep "$SAVER_PAUSE"
  sticky_back
}
sticky_back() {
  local o; o=$(st_get sticky_level)
  case "$o" in
    '') return 0 ;;
    null) q settings delete global low_power_sticky_auto_disable_level > /dev/null || return 1 ;;
    *) q settings put global low_power_sticky_auto_disable_level "$o" || return 1 ;;
  esac
  st_del sticky_level
}

# --- Googles Extrem-Energiesparmodus. Der Anbieter der App nimmt Aufrufe nur von vorinstallierten Apps an, also als
#     UID 2000 (Shell), nicht als root. Modus: 0 = nie, 1 = immer mit dem Energiesparmodus, 2 = jedes Mal fragen.

as_shell() {      # <befehlszeile> – als UID 2000 ausführen
  local b
  for b in ${SAVER_BUSYBOX-/data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox /data/adb/magisk/busybox}; do
    if [ -x "$b" ]; then q "$b" setuidgid 2000 sh -c "$1"; return; fi
  done
  q su 2000 -c "$1"
}
fl_call() { as_shell "content call --uri content://$FL_PKG.api --method $*"; }
fl_set_mode() { fl_call update_flipendo_mode_method --extra "update_flipendo_mode:i:$1" > /dev/null; }   # Exit != 0: hängt
fl_installed() { [ -n "$(q pm path $FL_PKG)" ]; }
fl_gone() {       # sicher nicht (mehr) installiert; antwortet der Paketdienst gerade nicht, zählt das nicht als fehlend
  ! fl_installed && [ -n "$(q pm path android)" ]
}
fl_state() {      # -> on | off | none (keine Auskunft)
  case "$(fl_call get_flipendo_state)" in
    *flipendo_state=true*) echo on ;;
    *flipendo_state=false*) echo off ;;
    *) echo none ;;
  esac
}
fl_mode() {       # der gewählte Modus -> 0 | 1 | 2, leer ohne Auskunft
  # Es zählt die Datei der App. Die Einstellung dazu schreibt sie nur beim Hochfahren (am Gerät gemessen, 25.12.); die gilt
  # nur, wenn in der Datei nichts steht, also noch nie etwas umgestellt wurde.
  case "$(grep 'savings_mode_[a-z]*_key" value="true"' "$FL_MODES" 2>/dev/null || q settings get secure extra_automatic_power_save_mode)" in
    *aggressive*) echo 1 ;;
    *ask*) echo 2 ;;
    *mild*) echo 0 ;;
  esac
}
fl_wait() {       # <on|off> – höchstens viermal nachfragen; antwortet der Anbieter zweimal gar nicht, aufgeben
  local i=1 none=0 s
  while :; do
    s=$(fl_state); [ "$s" = "$1" ] && return 0
    [ "$s" = none ] && none=$(( none + 1 ))
    if [ $i -ge 4 ] || [ $none -ge 2 ]; then return 1; fi
    i=$(( i + 1 )); sleep "$SAVER_PAUSE"
  done
}
fl_app_listed() { # Steht die eigene App in Googles Liste wichtiger Apps? Unlesbar gilt als ja, app_paused prüft danach.
  [ -r "$FL_PREFS" ] || return 0
  grep -q "name=\"$APP_PKG\" value=\"true\"" "$FL_PREFS"
}
pkg_state() {     # <paket> -> paused | free | gone (nicht installiert), leer ohne Auskunft. Es zählt der Hauptnutzer: Im Arbeitsprofil
  # kann dieselbe App für sich pausiert sein. Eine aktualisierte System-App steht zweimal da, die gültige Fassung zuerst.
  # Einfache Muster statt grep -E: Bei einer App mit 1,7 MB Ausgabe sind es 0,1 statt 0,33 s, und der Nutzer wartet auf die Kachel (28.12.).
  case "$(q dumpsys package "$1" | grep -m 1 -e 'User 0:.* suspended=' -e '^Unable to find package')" in
    *suspended=true*) echo paused ;;
    *suspended=false*) echo free ;;
    Unable*) echo gone ;;
  esac
}
app_paused() { [ "$(pkg_state "$APP_PKG")" = paused ]; }

# --- Ausnahmen von der Akku-Optimierung. Pausieren allein hält eine App nicht auf: Ist sie ausgenommen, laufen ihre Aufträge im
#     tiefen Standby weiter (Nacht zum 26.12.: ein hängender Auftrag hielt das Handy 163 Minuten wach). Deshalb verliert eine
#     pausierte App ihre Ausnahme, solange der Extrem-Modus läuft. Es geht nur um die Einträge des Nutzers (user,…).

exempt_list() {   # die ausgenommenen Pakete des Nutzers, eins je Zeile; Exit 1 ohne Auskunft
  local l
  l=$(q cmd deviceidle whitelist) && [ -n "$l" ] || return 1
  printf '%s\n' "$l" | sed -n 's/^user,\([A-Za-z0-9._]*\),[0-9]*$/\1/p'
}

exempt_sync() {   # [alle] – pausierten Apps die Ausnahme nehmen. Exit 1 nur, wenn der Merker nicht zu schreiben ist: Dann bleibt sie.
  # Ohne "alle" nur den gemerkten, die wieder auf der Liste stehen (Android nimmt Uhren-Apps bei jeder Verbindung neu auf). Mit
  # "alle" der ganzen Liste, und wer inzwischen nicht mehr pausiert ist, bekommt seine zurück.
  local g l n p s=x weg="" frei=""
  g=" $(st_get exempt | tr ',' ' ') "; n=$g
  [ "${1:-}" = alle ] || [ "$g" != "  " ] || return 0
  l=$(exempt_list) || return 0
  for p in $l; do
    case "$g" in *" $p "*) ;; *) [ "${1:-}" = alle ] || continue ;; esac
    s=$(pkg_state "$p"); [ -n "$s" ] || break                # keine Auskunft: nicht für jede App erneut warten
    [ "$s" = paused ] || continue
    weg="$weg -$p"
    case "$n" in *" $p "*) ;; *) n="$n$p " ;; esac
  done
  if [ -n "$weg" ]; then
    [ "$n" = "$g" ] || st_put exempt "$(printf '%s,' $n | sed 's/,$//')" || return 1
    q cmd deviceidle whitelist $weg > /dev/null
  fi
  if [ "${1:-}" != alle ] || [ -z "$s" ]; then return 0; fi
  for p in $g; do
    s=$(pkg_state "$p"); [ -n "$s" ] || break
    [ "$s" != free ] || frei="$frei $p"
  done
  [ -z "$frei" ] || exempt_back $frei
  return 0
}

exempt_back() {   # [paket …] – Ausnahmen zurückgeben, ohne Angabe alle gemerkten. Exit 0: davon ist nichts mehr gemerkt,
  # 1: Android hat nicht alle angenommen, 2: angenommen, aber noch nicht gespeichert. Gestrichen wird erst, was gespeichert ist:
  # Ginge das Handy vorher aus, wäre die Ausnahme sonst für immer weg.
  local m g o p plus="" rest="" rc=0 nl='
'
  m=$(st_get exempt); g=$(echo "$m" | tr ',' ' ')
  [ $# -gt 0 ] || set -- $g
  [ $# -gt 0 ] || return 0
  for p in "$@"; do plus="$plus +$p"; done
  o="$nl$(q cmd deviceidle whitelist $plus)$nl"
  for p in $g; do
    case " $* " in
      *" $p "*)
        case "$o" in
          *"${nl}Unknown package: $p$nl"*) continue ;;       # deinstalliert
          *"${nl}Added: $p$nl"*) if idle_saved "$p"; then continue; fi; [ $rc = 1 ] || rc=2 ;;
          *) rc=1 ;;
        esac ;;
    esac
    rest="$rest,$p"
  done
  rest=${rest#,}; [ "$rest" != "$m" ] || return $rc          # nichts zu streichen
  if [ -n "$rest" ]; then st_put exempt "$rest"; else st_del exempt; fi || [ $rc = 1 ] || rc=2
  return $rc
}
idle_saved() {    # <paket> – Steht die Ausnahme in Androids Datei? Speichert ein ROM anders, genügt Androids Antwort.
  grep -q '<config' "$IDLE_FILE" 2>/dev/null || return 0
  grep -qF "<wl n=\"$1\"" "$IDLE_FILE"
}

ex_on() {         # Exit 0 = läuft, 1 = Fehler, 2 = die eigene App würde pausiert (keine Zahl, keine Warnung, keine Kachel)
  local i=0 m
  fl_app_listed || return 2
  m=$(fl_mode)
  [ -n "$(st_get extreme)" ] || st_put extreme "${m:-0}" || return 1
  if ! fl_set_mode 1 || ! fl_wait on; then ex_off; return 1; fi
  if app_paused; then
    ex_off
    while app_paused && [ $i -lt 5 ]; do i=$(( i + 1 )); sleep "$SAVER_PAUSE"; done
    return 2
  fi
  exempt_sync alle                                           # erst jetzt sind die Apps pausiert
  return 0
}

# shellcheck disable=SC2120  # mit Modus ruft es akkuanzeige.sh auf
ex_off() {        # [modus] – Ausnahmen zurückgeben und Extrem beenden. Exit 0 nur, wenn das Ende bestätigt ist.
  # Zuerst die Ausnahmen, solange die Apps noch pausiert sind: So läuft keine ohne sie. Fehlt noch etwas, folgt es in der nächsten Runde.
  exempt_back
  ex_end "$@"
}
ex_end() {        # [modus] – beenden; ohne Angabe zurück auf den gemerkten Modus. Exit 0 nur, wenn es bestätigt ist.
  # Der Aufruf ist auch nötig, wenn der Energiesparmodus schon aus ist: Nicht jedes ROM sagt es der App (25.12.: 162 Apps blieben pausiert).
  local o m
  o=$(st_get extreme)
  if [ -z "$o" ]; then
    # Von Hand aus, ohne dass das Modul Extrem eingeschaltet hat: Steht Googles App auf "immer", gilt es trotzdem
    if [ -z "${1:-}" ] || [ "$(fl_mode)" != 1 ]; then return 0; fi
    st_put extreme "$1" || return 1
  fi
  if fl_gone; then st_del extreme; return 0; fi
  if [ -n "${1:-}" ]; then m=$1; st_put extreme "$m"         # der alte Modus ist damit vergessen
  else m=$(fl_mode); case "$m" in ''|1) m=$o ;; esac; fi     # inzwischen umgestellt: das gilt
  if [ "$m" = 1 ]; then fl_set_mode 1 && [ "$(fl_state)" != none ] || return 1   # "immer": bleibt mit dem Energiesparmodus an
  else
    fl_set_mode 0 && fl_wait off || return 1
    [ "$m" = 0 ] || fl_set_mode "$m" || return 1             # "jedes Mal fragen" beendet Extrem nicht, deshalb erst danach
  fi
  st_del extreme
}

saver_reset() {   # nimmt alles zurück, was offen ist (erst Extrem, dann die Bremsen). Exit 0: nichts mehr offen, 1: noch nicht alles
  # zurückgenommen, 2: alles zurück, Android muss die Ausnahmen nur noch speichern (dauert ein paar Sekunden)
  local rc
  saver_dirty || return 0
  exempt_back; rc=$?
  ex_end; brakes_off; sticky_back
  if saver_dirty "$SAVER_KEYS"; then return 1; fi
  return $rc
}

cleanup_write() { # <ordner der skripte> – ein Skript für den nächsten Start: Ist das Modul dann abgeschaltet oder entfernt, läuft
  # keine Anzeige mehr, die eine noch offene Stufe zurücknimmt. Es wartet im Hintergrund auf Android und löscht sich danach.
  mkdir -p "${SAVER_CLEAN%/*}"
  cat > "$SAVER_CLEAN" <<END
#!/system/bin/sh
# Einmalig, von der Akkuanzeige angelegt: nimmt eine noch offene Sparstufe zurück und löscht sich danach.
(
  # Nichts mehr offen, oder das Modul ist wieder aktiv und räumt selbst auf
  if [ ! -f "$SAVER_STATE" ] || { [ -d "$AKKU_MODDIR" ] && [ ! -e "$AKKU_MODDIR/disable" ] && [ ! -e "$AKKU_MODDIR/remove" ]; }; then
    rm -f "$SAVER_CLEAN"; exit 0
  fi
  SAVER_STATE="$SAVER_STATE"
  . "$1/akku_lib.sh"; . "$1/saver_lib.sh"
  n=0
  until [ "\$(getprop sys.boot_completed)" = 1 ] && [ -n "\$(lp_get)" ]; do
    n=\$((n+1)); [ \$n -ge 60 ] && break; sleep "\${CLEANUP_PAUSE:-5}"
  done
  # Googles App antwortet kurz nach dem Start noch nicht. Klappt es auch nach fünf Minuten nicht: beim nächsten Start wieder
  n=0
  until saver_reset; do n=\$((n+1)); [ \$n -ge 60 ] && exit 0; sleep "\${CLEANUP_PAUSE:-5}"; done
  rm -f "$SAVER_STATE" "$SAVER_CLEAN"
) &
END
  chmod 755 "$SAVER_CLEAN"
}
