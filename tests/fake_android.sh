# shellcheck shell=sh
# Nachgebautes Android für die Tests der Sparstufen (v9): settings, cmd, content, dumpsys, pm, su, am und svc als kleine
# Skripte, dazu ein nachgestelltes cpufreq. Nichts davon fasst das echte Gerät an.
#   . fake_android.sh; fake_android <ordner>
# Einstellungen liegen als Dateien in <ordner>/s (<bereich>.<schlüssel>, fehlt die Datei, ist der Wert "null"), alle
# schreibenden Aufrufe in <ordner>/calls, die Auswahl in Googles App in <ordner>/modes.xml (Befehl fl_select).
# Schalter (Dateien in <ordner>):
#   plugged     Kabel steckt          pending     Android merkt sich den Energiesparmodus für nach dem Abstecken
#   fl_on       Extrem-Modus läuft    fl_dead     Googles App antwortet mit einem Fehler   fl_hang  sie hängt
#   no_fl       Googles App fehlt     app_paused  die eigene App würde im Extrem-Modus pausiert
#   pm_dead     der Paketdienst antwortet nicht               dead     settings und cmd antworten nicht (Android startet neu)
#   reason      letzter Grund einer Änderung laut dumpsys power
#   idle_dead   nur cmd deviceidle antwortet nicht            pkg_dead  nur dumpsys package antwortet nicht
#   idle_spaet  <sekunden>: so viel später speichert Android geänderte Ausnahmen, "nie": erst mit fake_idle_save
#   user10      ein Arbeitsprofil, in dem jede App pausiert ist
# Ausnahmen von der Akku-Optimierung (v10): apps = installierte Pakete, idle = wer gerade ausgenommen ist, deviceidle.xml = was
# Android davon gespeichert hat, pkg_calls = Fragen an dumpsys package. Helfer: fake_exempt, fake_uninstall, fake_idle_...
# Der Nutzer handelt mitten in einem Durchlauf der Anzeige (jeweils einmal, danach ist die Datei weg):
#   lp_user     <n>: Er schaltet den Energiesparmodus aus, genau vor der n-ten Abfrage nach der nächsten Statusmeldung
#   conf_user   <n>: Die App ersetzt <datei> durch conf_neu, genau vor dem n-ten Lesen nach der nächsten Statusmeldung.
#               Vorher fake_conf <datei> aufrufen: Es stellt sed und cat bereit, die mitzählen.
#   fl_user     Er stellt Googles Auswahl auf "nie", genau bevor die App das nächste Mal nach ihrem Zustand gefragt wird
#   lp_fl       Er schaltet den Energiesparmodus aus, genau bevor die App das nächste Mal gerufen wird, und dieses ROM sagt es ihr

fake_android() {  # <ordner> – legt die Befehle an und stellt sie vorn in den PATH
  FA="$1"; mkdir -p "$FA/bin" "$FA/s"
  cat > "$FA/bin/settings" <<END
#!/bin/sh
[ -f "$FA/dead" ] && exit 1
if [ "\$1 \$3" = "get low_power" ] && [ -f "$FA/lp_armed" ]; then
  n=\$(( \$(cat "$FA/lp_armed") - 1 )); echo \$n > "$FA/lp_armed"
  if [ \$n -le 0 ]; then "$FA/bin/cmd" power set-mode 0; rm -f "$FA/lp_armed"; fi
fi
f="$FA/s/\$2.\$3"
case "\$1" in
  get) if [ -f "\$f" ]; then cat "\$f"; else echo null; fi ;;
  put) echo "\$4" > "\$f"; echo "put \$3 \$4" >> "$FA/calls" ;;
  delete) rm -f "\$f"; echo "delete \$3" >> "$FA/calls" ;;
esac
# Android prüft den gemerkten Energiesparmodus neu, sobald sich eine dieser Einstellungen ändert, und vergisst ihn, wenn er
# abgewählt ist oder der gemeldete Ladestand (mit diesem Akku immer 60) die Schwelle erreicht
case "\$1 \$3" in
  "put low_power_sticky"*) if [ -f "$FA/pending" ] && [ -f "$FA/plugged" ]; then
    st=\$(cat "$FA/s/global.low_power_sticky" 2>/dev/null)
    en=\$(cat "$FA/s/global.low_power_sticky_auto_disable_enabled" 2>/dev/null)
    lv=\$(cat "$FA/s/global.low_power_sticky_auto_disable_level" 2>/dev/null)
    if [ "\$st" = 0 ] || { [ "\$en" != 0 ] && [ "\${lv:-90}" -le 60 ]; }; then
      rm -f "$FA/pending"; echo 0 > "$FA/s/global.low_power_sticky"
    fi
  fi ;;
esac
exit 0
END
  cat > "$FA/bin/cmd" <<END
#!/bin/sh
echo "cmd \$*" >> "$FA/calls"
[ -f "$FA/dead" ] && exit 1
if [ "\$1 \$2" = "power set-mode" ] && [ ! -f "$FA/plugged" ]; then   # am Kabel lehnt Android ab
  echo "\$3" > "$FA/s/global.low_power"; echo "\$3" > "$FA/s/global.low_power_sticky"
  if [ "\$3" = 1 ]; then echo "Manual ON" > "$FA/reason"; else echo "Manual OFF" > "$FA/reason"; fi
fi
if [ "\$1 \$2" = "deviceidle whitelist" ]; then shift 2; exec "$FA/bin/idle_liste" "\$@"; fi
exit 0
END
  # Antworten wie in DeviceIdleController. Die Wartezeit bis zum Speichern beginnt mit jeder echten Änderung neu.
  cat > "$FA/bin/idle_liste" <<END
#!/bin/sh
[ -f "$FA/idle_dead" ] && exit 1
if [ \$# = 0 ]; then
  echo "system-excidle,com.android.shell,2000"; echo "system,com.android.vending,10149"
  while read -r p; do echo "user,\$p,10001"; done < "$FA/idle"
  exit 0
fi
neu=0
for a in "\$@"; do
  p=\${a#?}
  case "\$a" in
    +*) if grep -Fxq "\$p" "$FA/apps"; then
          echo "Added: \$p"; grep -Fxq "\$p" "$FA/idle" || { echo "\$p" >> "$FA/idle"; neu=1; }
        else echo "Unknown package: \$p"; fi ;;
    -*) if grep -Fxq "\$p" "$FA/idle"; then
          grep -Fxv "\$p" "$FA/idle" > "$FA/idle.neu"; mv "$FA/idle.neu" "$FA/idle"; echo "Removed: \$p"; neu=1
        fi ;;
  esac
done
[ \$neu = 1 ] || exit 0
w=\$(cat "$FA/idle_spaet" 2>/dev/null)
case "\$w" in
  nie) ;;
  '') "$FA/bin/idle_save" ;;
  *) echo \$\$ > "$FA/idle_uhr"
     # Mit exec, nicht an der Klammer: mksh hielte sonst die alte Ausgabe offen, und der Aufrufer wartete bis zum Speichern (28.12.)
     exec > /dev/null 2>&1 < /dev/null
     ( sleep "\$w"; [ "\$(cat "$FA/idle_uhr")" = \$\$ ] && "$FA/bin/idle_save" ) & ;;
esac
exit 0
END
  cat > "$FA/bin/idle_save" <<END
#!/bin/sh
{ echo "<?xml version='1.0' encoding='utf-8' standalone='yes' ?>"; echo '<config>'
  while read -r p; do echo "<wl n=\"\$p\" />"; done < "$FA/idle"
  echo '</config>'; } > "$FA/deviceidle.neu" && mv "$FA/deviceidle.neu" "$FA/deviceidle.xml"
END
  # Googles App hält die Auswahl in einer eigenen Datei. Die Einstellung extra_automatic_power_save_mode schreibt sie nur beim
  # Hochfahren (am Gerät gemessen, 25.12.), deshalb bleibt sie hier auf ihrem alten Wert stehen.
  cat > "$FA/bin/fl_select" <<END
#!/bin/sh
for k in mild ask aggressive; do
  if [ "\$k" = "\$1" ]; then v=true; else v=false; fi
  echo "    <boolean name=\"savings_mode_\${k}_key\" value=\"\$v\" />"
done > "$FA/modes.xml"
END
  # Sie wertet nur beim Aufruf neu aus (Resurrected Remix sagt ihr nicht, wenn der Energiesparmodus endet)
  cat > "$FA/bin/content" <<END
#!/bin/sh
echo "content \$*" >> "$FA/calls"
[ -f "$FA/fl_hang" ] && exec sleep 30
if [ -f "$FA/fl_dead" ] || [ -f "$FA/no_fl" ]; then echo "Error while accessing provider" >&2; exit 0; fi   # auch dann Rückgabewert 0 (am Gerät geprüft)
if [ -f "$FA/lp_fl" ]; then rm -f "$FA/lp_fl" "$FA/fl_on"; "$FA/bin/cmd" power set-mode 0; fi
case "\$*" in
  *update_flipendo_mode:i:*)
    a="\$*"; m=\${a##*:i:}
    case "\$m" in 1) k=aggressive ;; 2) k=ask ;; *) k=mild ;; esac
    "$FA/bin/fl_select" \$k
    # Wie im Code der App: "jedes Mal fragen" beendet einen laufenden Extrem-Modus nicht, ohne Energiesparmodus endet er immer
    case "\$m\$(cat "$FA/s/global.low_power" 2>/dev/null)" in 11) : > "$FA/fl_on" ;; 21) ;; *) rm -f "$FA/fl_on" ;; esac
    echo "Result: Bundle[{}]" ;;
  *get_flipendo_state*)
    if [ -f "$FA/fl_user" ]; then rm -f "$FA/fl_user" "$FA/fl_on"; "$FA/bin/fl_select" mild; fi
    a=false; s=false; grep -q 'aggressive_key" value="true"' "$FA/modes.xml" && a=true; [ -f "$FA/fl_on" ] && s=true
    echo "Result: Bundle[{is_flipendo_aggressive=\$a, flipendo_state=\$s}]" ;;
esac
END
  cat > "$FA/bin/dumpsys" <<END
#!/bin/sh
case "\$1" in
  package)
    echo "\$2" >> "$FA/pkg_calls"; [ -f "$FA/pkg_dead" ] && exit 1
    s=false
    case "\$2" in
      io.github.philpav.fallbackbatterygauge) [ -f "$FA/fl_on" ] && [ -f "$FA/app_paused" ] && s=true ;;
      *) grep -Fxq "\$2" "$FA/apps" || { echo "Unable to find package: \$2"; exit 0; }
         [ -f "$FA/fl_on" ] && ! grep -q "name=\"\$2\" value=\"true\"" "$FA/list.xml" && s=true ;;
    esac
    # Aufbau wie am Gerät (28.12.): "User 0:" steht mehrmals da, bei aktualisierten System-Apps auch für die alte Fassung
    echo "Preferred Activities User 0:"; echo "Packages:"; echo "  Package [\$2] (1a2b3c):"
    echo "    User 0: ceDataInode=1 installed=true hidden=false suspended=\$s distractionFlags=0"
    if [ -f "$FA/user10" ]; then echo "    User 10: ceDataInode=2 installed=true hidden=false suspended=true distractionFlags=0"; fi
    echo "Hidden system packages:"; echo "  Package [\$2] (4d5e6f):"
    echo "    User 0: ceDataInode=0 installed=true hidden=false suspended=false distractionFlags=0" ;;
  power) echo "  mLastChangedStrReason=\$(cat "$FA/reason" 2>/dev/null)" ;;
esac
END
  cat > "$FA/bin/pm" <<END
#!/bin/sh
[ -f "$FA/pm_dead" ] && exit 1
case "\$2" in com.google.android.flipendo) [ -f "$FA/no_fl" ] && exit 1 ;; esac
echo "package:/x.apk"
END
  printf '#!/bin/sh\n# su 2000 -c "<befehl>"\nshift 2; exec sh -c "$1"\n' > "$FA/bin/su"
  for c in am svc fsync; do printf '#!/bin/sh\necho "%s $*" >> "%s/calls"\n' "$c" "$FA" > "$FA/bin/$c"; done
  echo "cp \"\$1\" \"$FA/gesichert\"" >> "$FA/bin/fsync"    # was davon sicher auf dem Speicher steht, siehe fake_stromausfall
  # Die Zähler oben beginnen mit einer Statusmeldung, damit sie immer an derselben Stelle der Runde stehen
  cat >> "$FA/bin/am" <<END
case "\$*" in *"kind status"*) for x in lp conf; do [ -f "$FA/\${x}_user" ] && mv "$FA/\${x}_user" "$FA/\${x}_armed"; done ;; esac
exit 0
END
  # Nur wo es kein echtes timeout gibt (macOS): ohne Zeitlimit ausführen
  command -v timeout >/dev/null 2>&1 || printf '#!/bin/sh\nshift; exec "$@"\n' > "$FA/bin/timeout"
  chmod 755 "$FA"/bin/*
  PATH="$FA/bin:$PATH"; export PATH
  SAVER_BUSYBOX=""; export SAVER_BUSYBOX    # nie die echte busybox eines Root-Managers benutzen
  SAVER_PAUSE=0; export SAVER_PAUSE         # keine Wartezeiten im Test
  FL_PREFS="$FA/list.xml"; FL_MODES="$FA/modes.xml"; IDLE_FILE="$FA/deviceidle.xml"; export FL_PREFS FL_MODES IDLE_FILE
  fake_reset
}

fake_reset() {    # Ausgangslage: Energiesparmodus aus, Abschaltzeit 60 s, eigene App in Googles Liste, kein Kabel
  rm -rf "$FA/s" "$FA"/fl_* "$FA/plugged" "$FA/pending" "$FA/reason" "$FA/app_paused" "$FA/no_fl" "$FA/pm_dead" "$FA/dead" "$FA"/lp_* "$FA"/conf_* \
    "$FA"/idle_* "$FA"/pkg_* "$FA/user10" "$FA/gesichert"
  mkdir -p "$FA/s"; : > "$FA/calls"
  echo 0 > "$FA/s/global.low_power"; echo 60000 > "$FA/s/system.screen_off_timeout"
  echo savings_mode_mild_key > "$FA/s/secure.extra_automatic_power_save_mode"; "$FA/bin/fl_select" mild
  fake_wichtig; : > "$FA/apps"; : > "$FA/idle"; "$FA/bin/idle_save"
}

# shellcheck disable=SC2120  # mit Paketen rufen es die Tests auf
fake_wichtig() {  # <paket ...> – Googles Liste der wichtigen Apps: die eigene und diese
  local p
  { printf '<map><boolean name="io.github.philpav.fallbackbatterygauge" value="true" />'
    for p in "$@"; do printf '<boolean name="%s" value="true" />' "$p"; done; echo '</map>'; } > "$FL_PREFS"
}
fake_exempt() {   # <paket ...> – installiert, von der Akku-Optimierung ausgenommen und so gespeichert
  local p f
  for p in "$@"; do for f in apps idle; do grep -Fxq "$p" "$FA/$f" || echo "$p" >> "$FA/$f"; done; done
  "$FA/bin/idle_save"
}
fake_uninstall() { # <paket> – deinstallieren; Android nimmt es dabei auch von der Liste, gespeichert wird wie sonst
  "$FA/bin/idle_liste" "-$1" > /dev/null; grep -Fxv "$1" "$FA/apps" > "$FA/apps.neu"; mv "$FA/apps.neu" "$FA/apps"
}
fake_idle_save() { "$FA/bin/idle_save"; }                                            # die Wartezeit ist um
fake_idle_neustart() { sed -n 's/^<wl n="\(.*\)" \/>$/\1/p' "$FA/deviceidle.xml" > "$FA/idle"; }   # es gilt, was gespeichert war
fake_stromausfall() { # der Akku fällt hart aus: Eine seit dem letzten fsync ersetzte Notiz ist dann leer (wie log.csv am 20.12.)
  [ ! -f "$SAVER_STATE" ] || cmp -s "$SAVER_STATE" "$FA/gesichert" || : > "$SAVER_STATE"
  fake_idle_neustart
}

fake_conf() {     # <datei> – sed und cat in <ordner>/lesen, die das Lesen dieser Datei mitzählen (siehe conf_user)
  local t; mkdir -p "$FA/lesen"
  for t in sed cat; do
    cat > "$FA/lesen/$t" <<END
#!/bin/sh
case "\$*" in *"$1"*) if [ -f "$FA/conf_armed" ]; then
  read -r n < "$FA/conf_armed"; n=\$(( n - 1 )); echo \$n > "$FA/conf_armed"
  [ \$n -gt 0 ] || { rm -f "$FA/conf_armed"; mv "$FA/conf_neu" "$1"; }
fi ;; esac
exec $(command -v $t) "\$@"
END
  done
  chmod 755 "$FA"/lesen/*
}

fake_cpufreq() {  # <ordner> – drei Kern-Gruppen wie beim Snapdragon 8 Gen 2, Obergrenze frei
  local e p r m
  FC="$1"
  for e in 0:2016000:"1344000 1555200 2016000" 3:2803200:"1651200 2803200" 7:3187200:"1708800 3187200"; do
    p=${e%%:*}; r=${e#*:}; m=${r%%:*}; mkdir -p "$FC/policy$p"
    echo "$m" > "$FC/policy$p/cpuinfo_max_freq"; echo "$m" > "$FC/policy$p/scaling_max_freq"
    echo "${r#*:} " > "$FC/policy$p/scaling_available_frequencies"
  done
}

fake_plug() {     # Kabel an: Android beendet den Energiesparmodus und merkt ihn sich
  : > "$FA/plugged"
  if [ "$(sv global.low_power)" = 1 ]; then : > "$FA/pending"; echo "Plugged in" > "$FA/reason"; fi
  echo 0 > "$FA/s/global.low_power"
}
fake_unplug() {   # Kabel ab: Android schaltet den gemerkten Energiesparmodus wieder ein
  rm -f "$FA/plugged"
  if [ -f "$FA/pending" ]; then rm -f "$FA/pending"; echo 1 > "$FA/s/global.low_power"; echo "Sticky restore" > "$FA/reason"; fi
}

beende() {        # <muster> – alle Prozesse hart beenden, deren Befehlszeile das Muster enthält. Nicht "pkill -9 -f": toybox wertet
  # auch das "-9" als Suchmuster. Gleichzeitige Aufrufe beenden sich dann gegenseitig und lassen Prozesse übrig (26.12.).
  local p; for p in $(pgrep -f "$1"); do kill -9 "$p" 2>/dev/null; done
}
sv() { cat "$FA/s/$1" 2>/dev/null || echo null; }                                   # Wert einer Einstellung
cpu() { echo "$(cat "$FC/policy0/scaling_max_freq")/$(cat "$FC/policy3/scaling_max_freq")/$(cat "$FC/policy7/scaling_max_freq")"; }
fl() { if [ -f "$FA/fl_on" ]; then echo on; else echo off; fi; }                     # läuft der Extrem-Modus?
fl_sel() { sed -n 's/.*savings_mode_\([a-z]*\)_key" value="true".*/\1/p' "$FA/modes.xml"; }   # was ist in Googles App gewählt?
# shellcheck disable=SC2034  # beide genutzt von den Tests, die diese Datei einbinden
{ CPU_FREE=2016000/2803200/3187200; CPU_SAVE=1555200/1651200/1708800; }
