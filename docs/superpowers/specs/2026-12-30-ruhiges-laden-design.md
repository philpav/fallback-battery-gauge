# Ruhiges Laden am Schnellladegerät (v11): Design

Stand: 30.12.2026. Status: am 30.12.2026 vom Nutzer freigegeben („ja, bau Version 11 mit dem Schalter“). Bauplan: `docs/superpowers/plans/2026-12-30-ruhiges-laden.md`.

## Anlass

Kann das Handy den Akku nicht auslesen, rechnet die Ladesoftware des Testgeräts fest mit 4,2 V. Am Schnellladegerät (PPS) startet sie damit ihre Ladepumpe. In allen zehn Fällen mit bekannter Spannung floss bis 3,87 V gar kein Strom, und ab 3,99 V sprang die Spannung auf bis zu 4,54 V. Die Anzeige hielt daraufhin an und meldete bei rund 70 % „Ladegrenze erreicht“.

Seit dem 30.12. läuft auf dem Testgerät ein eigenes Hilfsskript (`sanftladen`). Es bringt die Ladesoftware dazu, ohne Pumpe zu laden: gleichmäßig mit höchstens 3 A. Der Nutzer möchte es in der App steuern können. Zeigen soll sie auch, ob es zum installierten ROM passt.

## Ziel, Nicht-Ziele, Anti-Ziel

- **Ziele:**
  - ein Schalter in der App für das ruhige Laden, mit einer Zeile, die sagt, was wirklich gilt;
  - eine klare Meldung am Schnellladegerät statt „Ladegrenze erreicht“, auch auf Geräten ohne das Hilfsskript.
- **Nicht-Ziele:**
  - Das Hilfsskript wird nicht Teil des Moduls. Es enthält einen Kernelbaustein, der nur zu einem Kernel passt, und spricht nur mit einer geprüften Ladesoftware.
  - Die Anzeige hält das Laden nicht anders an als bisher.
  - Kein kabelloses Laden.
- **Darf nicht passieren:** Der Schalter steht auf „an“, und das Laden ist trotzdem ungeschützt, ohne dass es jemand merkt. Oder das Ausschalten lässt die Pumpe loslaufen, während ein Schnellladegerät steckt.

## Ansätze

| # | Ansatz | Bewertung |
|---|---|---|
| **1** | **Hilfsskript bleibt getrennt, das Modul reicht den Schalter weiter und meldet den Zustand** | **gewählt**: Das Modul bleibt für alle gleich. Ohne Hilfsskript erscheint nichts davon in der App. |
| 2 | Hilfsskript und Kernelbaustein ins Modul aufnehmen | verworfen: Der Baustein passt nur zu einem Kernel und einer Ladesoftware, die anderen Nutzer hätten nichts davon |
| 3 | Das Hilfsskript liest die Einstellungen der App selbst | verworfen: Beim frühen Start sind sie womöglich noch nicht lesbar. Dann gälte „an“, obwohl der Nutzer ausgeschaltet hat. |

## Schnittstelle zum Hilfsskript

Ordner `/data/adb/sanftladen` (`GENTLE_DIR`):

| Datei | schreibt | Inhalt |
|---|---|---|
| `sanftladen.sh` | – | das Hilfsskript selbst; fehlt es, gibt es die Funktion hier nicht |
| `zustand` | Hilfsskript | `<pid> <kennung>`; fehlt die Datei, gibt es die Funktion hier auch nicht |
| `schalter` | Modul | `0` = aus. Alles andere oder keine Datei = an |

Beide schreiben in einem Schritt (neue Datei, dann umbenennen) und nur bei einer Änderung.

| Kennung | Bedeutung |
|---|---|
| `start` | wird gerade geprüft und eingestellt |
| `on` | aktiv, passt zu diesem ROM |
| `ending` | ausgeschaltet, wirkt aber noch: bis das Ladekabel abgesteckt ist oder das Handy neu startet |
| `off` | aus |
| `rom` | passt nicht zu diesem ROM, es wurde nichts eingestellt |
| `crash` | Das Handy ist beim Einstellen abgestürzt, seither bleibt es aus |
| `silent` | Die Ladesoftware antwortet nicht |
| `alarm` | Am Schnellladegerät stimmt etwas nicht. Das Hilfsskript hält den Strom auf 0 und vibriert, bis abgesteckt ist |

Lebt der Prozess zur `pid` nicht mehr, meldet das Modul `stopped`.

## Verhalten

- **Einstellung:** `gentle_enabled` in `settings.conf`, Standard an. Fehlt der Schlüssel (ältere App, gelöschte Daten), gilt an: Das ist der geschützte Zustand, und ausschalten könnte es dann niemand mehr.
- **Aus:** Es wird nichts eingestellt, nichts begrenzt und nichts gemeldet, auch nicht nach einem Neustart. Steckt gerade ein Kabel, gilt das erst nach dem Abstecken: An einem Schnellladegerät könnte sonst sofort die Pumpe anlaufen, und bis das Handy eines erkennt, vergehen Sekunden.
- **Ein:** wie nach einem Neustart, mit denselben Prüfungen auf Absturz, Ladesoftware und Kernel. Läuft die Pumpe da schon, schlägt das Hilfsskript Alarm: Beenden kann es sie nicht.
- **Antwort:** Die Anzeige reicht einen Tipp sofort weiter und meldet den neuen Zustand, sobald ihn das Hilfsskript schreibt. Zusammen dauert das wenige Sekunden. Auch beim Öffnen der Einstellungen fragt die App so nach. Bleibt die Antwort aus, steht dort nach 10 s „Modul antwortet nicht“, denn der letzte Stand muss nicht mehr stimmen.
- **Während eines Alarms** fasst die Anzeige den Ladeschalter nicht an. Bis Version 10 gab sie ihn einmal je Minute frei. Stirbt das Hilfsskript im Alarm, gibt sie ihn nach dem Abstecken frei, auch bei ausgeschalteter Ladegrenze.
- **Begrenzter Strom gilt als frei:** Das Hilfsskript begrenzt mit `restrict_chg` = 1 und `restrict_cur` = 3 A. LineageOS' Schalter liest dabei 0 wie bei einer Pause. Künftig zählt nur ein Strom von 0 als angehalten, wie es bei der Variante `restrict` schon immer war. Damit hebt die Anzeige die Grenze nicht mehr jede Minute kurz auf.

## Klare Meldung am Schnellladegerät

- **Schnellladegerät:** `usb_real_type` ist `PD_PPS` oder beginnt mit `HVDCP`, oder am Kabel liegen über 6 V.
- **„Lädt nicht richtig“** heißt es dort, solange das ruhige Laden nicht aktiv ist und eines davon zutrifft:
  - **Sprung:** Die Ruhespannung ist seit der vorigen Messung um mindestens 200 mV auf mindestens 4,20 V gestiegen. Oder die Ladegrenze hat gerade angehalten, obwohl sie bei der vorigen Messung noch 100 mV oder mehr entfernt war. Kommt in dieser Messung Strom im Akku an, ist es keiner: Bei allen aufgezeichneten Sprüngen gab der Akku dort ab. Gilt bis zum Abstecken oder bis es zwei Messungen lang normal lädt. Eine vorige Messung am Kabel zählt nur, wenn sie höchstens drei Minuten her ist.
  - **Kein Strom:** Zwei Messungen in Folge kommt nichts im Akku an, und er liegt unter 4,20 V (`noinput_count`).
- Der Status sagt dann „Schnellladegerät lädt nicht richtig“ statt „Ladegrenze erreicht“. Beim Sprung kommt einmal je Anstecken sofort eine Warnung mit Ton, ohne Strom wie bisher nach fünf Messungen. Sie rät zu einem einfachen Ladegerät. Ist das ruhige Laden vorhanden, aber aus, rät sie: abstecken, einschalten, wieder anstecken. Bleibt das Ladegerät dran, schlägt das Hilfsskript beim Einschalten Alarm, wenn die Pumpe schon läuft.
- Grundlage: 16.476 Messungen vom 13. bis 30.12. Größte Sprünge am Schnellladegerät: +265 und +548 mV. An einfachen Quellen gab es über 100 mV innerhalb einer Minute nur bis 3,81 V, höchstens +186 mV.
- Ist das ruhige Laden dort aktiv, sagt der Status „lädt ruhig am Schnellladegerät“. „Ladegrenze erreicht“ heißt dann wirklich das.

## App

Der Abschnitt steht direkt unter der Ladegrenze und erscheint nur, wenn ein Zustand gemeldet wird.

```
Ruhiges Laden am Schnellladegerät      [x]
Aktiv, passt zu diesem ROM.
Das Handy kann diesen Akku nicht auslesen. Schnellladegeräte laden ihn deshalb
stoßweise oder gar nicht. Ist der Schalter an, lädt es dort gleichmäßig mit höchstens
3 A. Einfache Ladegeräte und der Computer laden wie immer.
```

- Der Schalter zeigt den Wunsch, die Zeile darunter den gemeldeten Zustand. Was gegen ein Schnellladegerät spricht, steht in Rot.
- Passen Wunsch und Zustand nicht zusammen, steht dort bis zu zehn Sekunden „Moment …“, danach „Modul antwortet nicht“.
- Vor dem Ausschalten fragt die App nach, wie beim Herunterfahren.
- Ein gemeldeter Zustand gilt nur bis zum nächsten Start des Handys. Meldet danach niemand mehr etwas, etwa nach einem neuen ROM ohne Root, steht dort „Modul antwortet nicht“ statt „Aktiv“.

## Protokoll

- Status und Warnung `no_input` tragen zwei neue Angaben, beide nur bei Bedarf: `--es charger gentle|trouble|alarm` und `--es gentle <kennung>`. Ohne Hilfsskript und ohne Schnellladegerät sind die Nachrichten dieselben wie in Version 10.
- Bei `trouble` und `alarm` meldet das Skript `cable idle` statt `limit`. So sagt auch eine ältere App nicht mehr „Ladegrenze erreicht“.
- Eine ältere App überliest die neuen Angaben. Eine neue App an einem älteren Modul zeigt den Abschnitt nicht.
- Zurück auf Version 10: vorher das ruhige Laden einschalten, sonst bleibt es aus, und der Schalter fehlt.

## Am Gerät prüfen

- Aus und ein am Mac, mit Blick in das Protokoll der Ladesoftware (`demo mode`), und die Zeile in der App dazu.
- Ausschalten am Schnellladegerät: Es bleibt aktiv bis zum Abstecken.
- Ein langes Laden am Schnellladegerät bis zur Ladegrenze: Die Anzeige hebt die 3 A nicht mehr auf.

## Dem Bauenden überlassen

Aufteilung in Skript und App, Aufbau der Tests, genaue Wortwahl auf Englisch und Chinesisch.
