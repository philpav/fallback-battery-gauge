# Warnung „Kabel steckt, aber kein Ladestrom“ (v7): kurzes Design

Stand: 01.12.2026, vom Nutzer freigegeben („passt, los“).

## Anlass

Am 01.12. hing das Handy von 14:51 bis 16:03 am Netzteil, mit demselben Kabel wie sonst. Android meldete die ganze Zeit „Charging“, aber der Eingangsstrom lag in 72 Messungen in Folge bei −17 mA. Der Akku entlud sich dabei von 20 auf 15 %. Erst Abstecken und neu Anstecken half, danach flossen sofort 2,8 A über USB-PD. Das Modul hatte nichts damit zu tun: Der Ladeschalter stand auf 1, und die Ladegrenze greift erst ab 4,30 V.

Die Ursache ist offen. Infrage kommen der Verbindungsaufbau mit dem Netzteil (PD), die Feuchtigkeitserkennung im USB-Anschluss oder die Ladeschwäche mit dem Nachbau-Akku.

## Ziele, Nicht-Ziele

- **Ziele:**
  - Das Modul erkennt den Zustand und warnt mit Vibration und Ton.
  - Es schreibt Diagnosewerte in eine Datei, die Neustarts übersteht, damit sich die Ursache später eingrenzen lässt.
- **Nicht-Ziele:**
  - Ein automatischer Reparaturversuch. Er kommt erst infrage, wenn die Diagnosen die Ursache zeigen.
  - Eine neue Spalte in `log.csv`.

## Ansätze

| | Ansatz | Entscheidung |
|---|---|---|
| **A** | Erkennung im Skript, Warnung über Protokoll 2 mit neuem `reason no_input` | **gewählt**: Nur das Skript sieht die Messwerte. |
| B | Erkennung in der App | verworfen: Die App hat keinen Zugriff auf sysfs. |

## Festgelegt

- **Erkennung:** Als Messung „ohne Eingang“ zählt: Kabel steckt (`usb/online` = 1), Eingangsstrom unter 50 mA, die Ladegrenze hat nicht angehalten und die ungeglättete OCV liegt **unter 4200 mV**. Ab 5 Messungen in Folge greift die Erkennung.
  - Die Spannungsgrenze kam als Nachtrag nach der Prüfung am 01.12. dazu: Ab etwa 4,25 V verweigert der Ladechip mit diesem Akku selbst und meldet „Over voltage“, zum Beispiel am 28.11. von 20:08 bis 20:19 bei 4,39 V. Das ist normal und darf nicht warnen.
  - Eine Fehlmessung lässt den Zähler stehen.
  - Kurze Einbrüche auf 0 einzeln oder während des Anhaltens, wie am 30.11. nachts, lösen nichts aus.
- **Warnung:** `--es kind warn --es reason no_input --ei pct <N> --ei mv <N>`. Sie kommt bei der 5. Messung und danach alle 30 Messungen, solange der Zustand anhält.

  | | Deutsch | Englisch | Chinesisch |
  |---|---|---|---|
  | Titel | Laden funktioniert nicht: Kabel neu anstecken | Charging not working: re-plug the cable | 未在充电：请重新插拔充电线 |
  | Text | Kabel erkannt, aber es fließt kein Strom · Spannung · Uhrzeit | Cable detected, but no current flows · … | 已检测到充电线，但没有电流 · … |

- **Diagnose:** `$DIR/charging.log` wird nur angehängt, nie überschrieben.
  - Bei Erkennung eine Zeile `<Zeit> no input: usb_type=… real_type=… usb_mv=… icl_ma=… moisture=… health=… status=… switch=… ocv=…`, gelesen aus `usb/type`, `qcom-battery/usb_real_type`, `usb/voltage_now`, `usb/input_current_limit`, `qcom-battery/moisture_detection_status`, `battery/health`, `battery/status` und dem Ladeschalter.
  - Endet der Zustand, eine Zeile `<Zeit> no input ended after <n> readings: current flows again`, beziehungsweise `…: cable unplugged`.
- **App:** `Reason.NO_INPUT` sowie die Texte `warn_no_input_title` und `warn_no_input_text` (`%1$s` Spannung, `%2$s` Uhrzeit) in den drei Sprachen.
- **Zusammenspiel der Versionen:** Modul und App werden zusammen aktualisiert. Eine App v6 würde `no_input` als `low` anzeigen. Das steht im Changelog.
- **Version 7.**

## Dem Bauenden überlassen

Namen der Shell-Funktionen und die Form der Diagnose-Zeile im Detail, solange die Schlüssel oben enthalten sind.
