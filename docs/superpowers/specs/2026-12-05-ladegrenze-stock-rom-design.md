# Ladegrenze auch auf dem Stock-ROM, mit Erkennung und Hinweis (v8): kurzes Design

Stand: 05.12.2026. Auftrag des Nutzers vom 04.12.: „Mach das. Das Modul soll erkennen, ob ein kompatibler Kernel oder ein ROM vorhanden ist und die Schalter funktionieren. Wenn nicht, soll ein Hinweis kommen.“ Die Form des Hinweises und die Einzelheiten unten hat der Bauende festgelegt. Der Nutzer hat sie als Kurzfassung gesehen, aber nicht einzeln freigegeben.

## Anlass

Seit dem 04.12. läuft das Handy wieder mit Motorolas Stock-ROM (Android 16, `W1TRS36H.56-13-1-5`). Dort wirkt die Ladegrenze nicht: Der Schalter `/sys/class/qcom-battery/charging_enabled` ist eine Ergänzung von LineageOS im Ladetreiber `qti_battery_charger`. Motorolas Treiber hat ihn nicht. Bisher steht das nur in `akkuanzeige.out` („charge limit not supported on this device“). In der App sieht man nichts davon.

Motorolas Treiber hat aber die beiden Schalter `restrict_chg` und `restrict_cur`. Der LineageOS-Schalter nutzt intern dieselbe Funktion: Er setzt den Ladestrom der Firmware (`BATT_CHG_CTRL_LIM`) auf 0.

Am Gerät geprüft (05.12., Stock-ROM, Akku voll): Beide Schalter lassen sich schreiben und zurücklesen. Ob das Laden damit stoppt, ist noch nicht geprüft, weil der Akku keinen Strom annahm.

## Ziele, Nicht-Ziele

- **Ziele:**
  - Die Ladegrenze funktioniert auf dem Stock-ROM und weiterhin auf ROMs mit dem LineageOS-Schalter.
  - Das Modul erkennt, welchen Schalter der Kernel hat und ob das Anhalten wirklich wirkt.
  - Geht die Grenze nicht, sagt die App das: mit einer Meldung und in den Einstellungen.
- **Nicht-Ziele:**
  - Schnellladen beeinflussen oder Treibergrenzen wie `pd_pmax` ändern (Befund 03.12.: unkontrolliertes Laden bis 4,7 V).
  - Ein anderer Kernel. Der Ladetreiber ist ein Motorola-Modul in `vendor_dlkm`; ein GKI-Kernel wie WildKernel ersetzt ihn nicht.
- **Darf nicht passieren:**
  - Das Laden bleibt angehalten zurück.
  - Das Modul fasst Motorolas Schalter an, obwohl die Ladegrenze aus ist.

## Ansätze

| | Ansatz | Entscheidung |
|---|---|---|
| **A** | Zweite Schalter-Variante `restrict_chg`/`restrict_cur`, vom Skript erkannt | **gewählt**: gleiche Firmware-Funktion wie bisher, kein Eingriff in den Kernel |
| B | `battery/charge_control_limit` auf die höchste Stufe | verworfen: Das lädt mit 0,1 A weiter und ist die Thermik-Regelung von Android |
| C | Kernel mit dem LineageOS-Schalter | verworfen: siehe Nicht-Ziele |

## Festgelegt

- **Erkennung** (`limit_backend`, einmal beim Start):
  - `lineage`: `charging_enabled` vorhanden. Verhalten wie bisher.
  - `restrict`: sonst, wenn `restrict_chg` und `restrict_cur` vorhanden sind.
  - `none`: sonst. Die Ladegrenze gilt als nicht verfügbar.
- **Variante `restrict`:**
  - Anhalten: vorherigen Wert von `restrict_cur` merken, dann `restrict_cur` = 0 und `restrict_chg` = 1.
  - Als angehalten gilt genau: `restrict_chg` = 1 und `restrict_cur` = 0.
  - Freigeben: `restrict_chg` = 0, dann `restrict_cur` auf den gemerkten Wert. Ist keiner bekannt (Wächter nach Absturz, `stop.sh`, Booten), auf 1000000, den Standard des Treibers.
  - Beim Start, beim Ende, in `stop.sh` und `service.sh` wird nur freigegeben, wenn der Zustand „angehalten“ vorliegt. Sonst bleiben beide Schalter unberührt.
- **Wirkprüfung** (beide Varianten):
  - Das Roh-Vorzeichen von `in_current_pm8550b_ichg_fb_input` zeigt die Richtung: negativ heißt, der Akku wird geladen (Messprotokoll 03.12.: −2,6 A beim Laden, +0,2 A beim Entladen).
  - Hat das Skript angehalten und fließen bei 2 Messungen in Folge mehr als 200 mA in den Akku, gilt der Schalter als wirkungslos. Die Messung im Durchlauf des Anhaltens zählt nicht, sie stammt von davor.
  - Dann: Laden freigeben, Ladegrenze für diesen Lauf abschalten, Zeile in `akkuanzeige.out` und `charging.log`, Hinweis `limit_failed`.
  - Dasselbe gilt, wenn sich der Schalter bei 2 Versuchen in Folge nicht setzen lässt.
  - Die Grenze wird wieder versucht, wenn der Nutzer sie aus- und wieder einschaltet oder die Anzeige neu startet.
- **Hinweise an die App:**
  - Jede Statusmeldung trägt zusätzlich `--es limit ok|unsupported|failed`. Das beschreibt das Gerät, nicht die Einstellung.
  - Neue Meldungsart `--es kind notice --es reason limit_unsupported|limit_failed --ei pct N --ei mv N`, mit Ton und Vibration wie eine Warnung. Sie kommt, wenn die Grenze eingeschaltet ist und nicht geht: einmal je Lauf und nach jedem erneuten Einschalten, bei `limit_failed` beim Erkennen.
  - Eine eigene Art statt eines neuen `reason` für `warn`: Die App v7 zeigt unbekannte Gründe als „Akku fast leer“, unbekannte Arten ignoriert sie.
- **App:**
  - Sie merkt sich den letzten `limit`-Wert im gerätegeschützten Speicher. Fehlt der Wert in einer Statusmeldung (Modul bis v7), gilt er als unbekannt.
  - Die Einstellungen zeigen unter dem Schalter „Ladegrenze“ eine Zeile, wenn der Wert `unsupported` oder `failed` ist. Der Schalter bleibt bedienbar.
  - Texte in den drei Sprachen:

    | | Deutsch | Englisch |
    |---|---|---|
    | Meldung, nicht verfügbar | Ladegrenze auf diesem Gerät nicht verfügbar / Dem Kernel fehlt der Ladeschalter. Der Akku lädt bis voll. | Charge limit not available on this device / The kernel has no charging switch. The battery charges to full. |
    | Meldung, wirkt nicht | Ladegrenze wirkt nicht: Laden wurde nicht angehalten / Die Grenze bleibt aus, bis du sie neu einschaltest. | Charge limit not working: charging did not stop / The limit stays off until you turn it on again. |
    | Einstellungen, nicht verfügbar | Auf diesem Gerät nicht verfügbar: Dem Kernel fehlt der Ladeschalter. | Not available on this device: the kernel has no charging switch. |
    | Einstellungen, wirkt nicht | Hat auf diesem Gerät nicht gewirkt: Das Laden wurde nicht angehalten. Zum erneuten Versuch aus- und wieder einschalten. | Did not work on this device: charging did not stop. Turn the limit off and on to try again. |

- **Wächter:** `guard.sh <variante> <qcom-battery-ordner> <pid-datei> [restrict_cur]`. Er endet nur bei ausdrücklich freiem Laden und gibt wie bisher frei, wenn die Anzeige weg ist oder hängt.
- **Zusammenspiel der Versionen:** Modul v8 mit App v7: Die Grenze funktioniert, der Hinweis fehlt. Modul v7 mit App v8: wie bisher, kein Hinweis.
- **Version 8** für Modul und App.

## Vor der Veröffentlichung

- Test am Gerät beim Laden: Anhalten stoppt den Ladestrom, Freigeben lässt ihn wieder fließen, auf dem Stock-ROM.
- Stoppt der Ladestrom dort nicht, greift die Wirkprüfung. Dann wird die Variante `restrict` nicht als Lösung veröffentlicht, sondern nur Erkennung und Hinweis.

## Dem Bauenden überlassen

Namen der Shell-Funktionen, die genaue Form der Protokollzeilen und der chinesische Wortlaut.
