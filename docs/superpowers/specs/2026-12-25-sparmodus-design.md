# Strom sparen ab einem Ladestand, mit Extrem-Modus (v9): Design

Stand: 25.12.2026. Status: von einem unabhängigen Leser auf Lücken geprüft, am 25.12.2026 vom Nutzer freigegeben.

## Anlass

Der Nutzer möchte, dass ab einem bestimmten Ladestand Strom gespart wird. Android kann das mit einem unlesbaren Akku nicht: Es sieht immer 60 %. Daraus folgen zwei Fehler, die am Gerät belegt sind:

- **Der Energiesparmodus geht nie von selbst an.** Die Automatik richtet sich nach den 60 %.
- **Er geht nie von selbst aus.** Einmal eingeschaltet, kommt er nach jedem Abstecken zurück („sticky“), auch bei 87 %. Android beendet das erst ab 90 % (`low_power_sticky_auto_disable_level`), und die werden nie gemeldet.

Das Modul kennt den echten Ladestand und kann beides steuern.

Dazu kommt ein Fehler im Modul v8: Liefert eine schwache Quelle mehr als 100 mA, gilt das Handy als „lädt“, auch wenn es mehr verbraucht, als hereinkommt. Das Herunterfahren bei leerem Akku greift dann nicht. Am 20.12. fiel der Akku so am Kabel bis auf 2,65 V.

## Ziele, Nicht-Ziele, Anti-Ziele

- **Ziele:**
  - Unter einer einstellbaren Schwelle spart das Handy von selbst, darüber läuft es normal.
  - Unter einer zweiten, einstellbaren Schwelle geht Googles Extrem-Energiesparmodus an.
  - Den Extrem-Modus kann der Nutzer jederzeit von Hand ein- und ausschalten. Das wirkt sofort, nicht erst nach einer Minute.
  - Entlädt sich der Akku trotz Kabel, greift das Herunterfahren.
- **Nicht-Ziele:**
  - Abdunkeln und 5G abschalten. Beides ist gemessen und bringt hier nichts (siehe unten).
  - Eine eigene App-Sperre. Das macht Googles Extrem-Modus.
  - Androids Akkuwerte ändern. Das Modul schreibt sie weiterhin nie.
- **Darf nicht passieren:**
  - Apps bleiben pausiert, der Prozessor gebremst oder die Abschaltzeit verkürzt, obwohl nicht mehr gespart werden soll. Das gilt auch, wenn die Anzeige abstürzt, beendet oder deinstalliert wird.
  - Das Modul kämpft gegen den Nutzer: Was er von Hand umstellt, gilt.
  - Nach dem Update ändert sich etwas, ohne dass der Nutzer es einschaltet.

## Befunde vom 25.12. (Edge+ 2023, Resurrected Remix 20261217, Android 17)

Verbrauch mit eingeschaltetem Bildschirm, gemessen im Wechsel mit und ohne Bremse:

| Bremse | Ersparnis |
|---|---|
| Prozessor höchstens 1,56/1,65/1,71 GHz, beim Scrollen | rund 5 % |
| Prozessor höchstens 1,23/1,29/1,25 GHz, beim Scrollen | rund 8 % |
| Prozessor-Bremse bei fester Rechenlast | nicht messbar |
| Extra Dim auf weißer Seite bei Abendhelligkeit | 0–4 %, im Messfehler |
| 5G statt LTE (Verlauf über 5 Tage) | kein Unterschied |

- **Prozessor:** Der Touch-Boost des ROMs hebt die Obergrenze nicht an, sie bleibt stehen. Ein Neustart setzt sie zurück.
- **Energiesparmodus und Kabel:** Sobald ein Kabel steckt, schaltet Android den Modus ab und lehnt `cmd power set-mode 1` ab. Das gilt auch, wenn kein Strom fließt. An einem streikenden Ladegerät wirken nur die Bremsen des Moduls.
- **Extrem-Modus** (`com.google.android.flipendo`, auf ROMs mit Pixel-Apps):
  - Er pausiert alle Apps außer einer Liste wichtiger Apps, schaltet die WLAN- und Bluetooth-Suche aus und setzt die Bildschirm-Abschaltzeit auf 30 s. Pausierte Apps zeigen keine Benachrichtigungen.
  - Schalten und Abfragen geht über den Anbieter der App. Erlaubt ist es vorinstallierten Apps, also als UID 2000 (Shell), nicht als UID 0:
    - `content call --uri content://com.google.android.flipendo.api --method update_flipendo_mode_method --extra update_flipendo_mode:i:<0|1|2>` (0 = Standard, 1 = Extrem, 2 = jedes Mal fragen)
    - `… --method get_flipendo_state` → `is_flipendo_aggressive` (gewählter Modus), `flipendo_state` (gerade aktiv)
  - Aktiv wird er bei Modus 1 **und** eingeschaltetem Energiesparmodus. Der Aufruf wertet den Zustand sofort neu aus.
  - Resurrected Remix meldet der App den Wechsel des Energiesparmodus nicht (`config_powerSaveModeChangedListenerPackage` ist leer). Ohne erneuten Aufruf blieben 162 Apps pausiert, nachdem der Energiesparmodus aus war. Mit Modus 0 waren alle zurück.
  - Seine App-Liste öffnet der Intent `android.settings.batterysaver.flipendo` (exportiert, jede App darf ihn starten).
  - Von außen auf die Liste setzen lässt sich eine App nicht: Der Test-Broadcast `com.google.android.flipendo.ALLOW` wirkt nur, wenn `ro.build.type` nicht `user` ist. Auf dem Testgerät meldet das ROM `user`, der Empfänger lehnt ab (geprüft).
  - Die Liste steht in `/data/user_de/0/com.google.android.flipendo/shared_prefs/allowed_app_list_preferences.xml` als `<boolean name="<Paket>" value="true" />` und ist für root lesbar.
- **Sofort reagieren:** `inotifyd` (toybox) auf dem Ordner der Einstellungsdatei weckt ein `read -t` in mksh etwa 50 ms nach dem Speichern.
- **UID 2000 aus dem Root-Skript:** `su 2000 -c '…'` geht, ebenso `/data/adb/ksu/bin/busybox setuidgid 2000 …`.

## Ansätze

| | Ansatz | Entscheidung |
|---|---|---|
| A | Nur Androids Energiesparmodus nach dem echten Ladestand schalten | zu wenig: spart fast nur bei ausgeschaltetem Bildschirm |
| **B** | **Zwei Stufen: Energiesparmodus mit eigenen Bremsen, darunter Googles Extrem-Modus** | **gewählt**: nutzt, was das ROM kann, und bleibt klein |
| C | Eigene Notreserve, das Modul sperrt Apps selbst | verworfen: Nach einem Absturz könnten Apps gesperrt bleiben, und Google hat das schon gebaut |

Für das Umschalten von Hand:

| | Weg | Entscheidung |
|---|---|---|
| **1** | **Die App schreibt den Wunsch in die Einstellungsdatei, das Skript wacht davon auf** | **gewählt**: gleicher Weg wie alle Einstellungen, keine neuen Rechte für die App |
| 2 | Die App schaltet selbst | geht nicht: Der Anbieter lehnt nachinstallierte Apps ab |
| 3 | Auf eine Lösung im ROM warten | verworfen: hilft nur dort, Termin offen. Kommt sie, stört sie nicht |

## Vom Nutzer entschieden

- Zwei Stufen, und die zweite ist Googles Extrem-Modus.
- Beide Schwellen sind einstellbar.
- Der Extrem-Modus lässt sich jederzeit von Hand ein- und ausschalten.

Alles Weitere unten hat der Bauende festgelegt.

## Verhalten

### Stufen

| Stufe | Wann | Was |
|---|---|---|
| 0 | über den Schwellen, oder es wird spürbar geladen | nichts |
| 1 Sparen | Anzeige ≤ „Sparen ab“ | Energiesparmodus an, Prozessor auf 1,56/1,65/1,71 GHz, Bildschirm-Abschaltzeit höchstens 30 s |
| 2 Extrem | Anzeige ≤ „Extrem-Modus ab“, oder von Hand eingeschaltet | wie Stufe 1, dazu der Extrem-Modus |

- Maßgeblich ist die angezeigte Zahl (geglättet, auf 5 % gerundet), damit Schwelle und Anzeige zusammenpassen.
- **Zurück auf eine niedrigere Stufe** ohne Laden erst bei Schwelle + 10 %. Die Schätzung steigt nach einer Last um einige Punkte, ohne diesen Abstand würde es flattern.
- **„Spürbar geladen“** heißt: In einer Messung fließen mindestens 1000 mA netto in den Akku, oder in zwei Messungen in Folge mindestens 300 mA. Am normalen Ladegerät läuft das Handy damit nach höchstens einer Minute wieder normal. Ein steckendes Kabel allein genügt nicht. An einer schwachen Quelle bleibt die Stufe, bis Schwelle + 10 % erreicht ist, sonst schaltet es hin und her.
- **Nach spürbarem Laden** gilt Stufe 0, solange das Kabel steckt. Erst wenn der Akku in 5 Messungen in Folge netto entladen wird, zählt wieder die Schwelle.
- **Fehlmessung:** Die Stufe bleibt. Nach 5 Fehlmessungen in Folge nimmt das Skript alles zurück, bis es wieder messen kann.
- Beide Schalter sind unabhängig. Ist nur der Extrem-Modus eingeschaltet, gibt es keine Stufe 1. Liegt „Extrem-Modus ab“ über „Sparen ab“, gilt die stärkere Stufe.

### Von Hand

- **Extrem-Modus ein:** Stufe 2 gilt sofort, bei jedem Ladestand und auch bei ausgeschalteter Automatik. Sie endet, wenn der Nutzer sie ausschaltet oder spürbar geladen wird.
- **Extrem-Modus aus:** Geht immer, auch am Kabel. Will die Automatik ihn, bleibt er trotzdem aus bis zum nächsten spürbaren Laden. Stufe 1 läuft weiter, wenn sie gilt.
- **Am Kabel** lässt Android den Energiesparmodus nicht zu, deshalb geht das **Ein**schalten dort nicht. Kachel und Schalter sagen „Geht nur ohne Kabel“ und schicken keinen Wunsch ab. Läuft Stufe 2 schon und das Ladegerät liefert nicht spürbar, bleibt sie, und die Apps bleiben pausiert.
- **Der Nutzer schaltet Androids Energiesparmodus aus** (ohne Kabel, in Stufe 1 oder 2): Das Modul hebt alles auf und pausiert bis zum nächsten spürbaren Laden. Das ist auch der Notausgang, falls die Kachel nicht erreichbar ist. Hat Android selbst ausgeschaltet, weil kurz ein Kabel steckte, zählt das nicht als Wunsch des Nutzers. Das erkennt das Skript daran, dass in dieser oder der vorigen Messrunde ein Kabel steckte oder `dumpsys power` als letzten Grund `mLastChangedStrReason=Plugged in` nennt. Die Kennzahl daneben ist Android-intern und wird nicht benutzt. Das Skript schaltet den Modus ohne Kabel wieder ein.
- **Mitten in einer Runde:** War der Energiesparmodus in dieser Stufe schon an und ist jetzt aus, schaltet ihn das Skript in derselben Runde nicht wieder ein, und der Extrem-Modus startet nicht neu. Nur die Prüfung am Anfang der nächsten Runde entscheidet, ob es der Nutzer war. Dasselbe gilt für eine Umstellung in Googles App.
- **Der Nutzer schaltet Androids Energiesparmodus über der Schwelle ein:** Das Modul lässt ihn in Ruhe.
- **Ausnahmen halten:** „Extrem aus“ und die Pause stehen in der Zustandsdatei und gelten über einen Neustart hinaus, bis spürbar geladen wird. Ein von Hand **ein**geschalteter Extrem-Modus endet dagegen mit jedem Ende der Anzeige.

### Googles eigene Auswahl

Googles App kennt drei Modi: `savings_mode_mild_key` = 0, `savings_mode_aggressive_key` = 1, `savings_mode_ask_key` = 2. Auf Resurrected Remix kann der Nutzer sie nicht umstellen, auf Pixel-ROMs schon.

Der gewählte Modus steht in ihrer Datei `settings_preferences.xml`, neben der App-Liste. Die Einstellung `extra_automatic_power_save_mode` schreibt die App nur beim Hochfahren, danach ist sie veraltet (am Gerät gemessen, 25.12.2026). Sie gilt nur, wenn in der Datei noch kein Modus steht.

- Vor Stufe 2 merkt sich das Skript den Modus und stellt danach genau diesen wieder ein, auch 2. „Jedes Mal fragen“ beendet einen laufenden Extrem-Modus nicht. Deshalb stellt das Skript zuerst auf 0, wartet auf „aus“ und stellt dann auf 2. Unter Android 17 gibt es „jedes Mal fragen“ praktisch nicht mehr: Die App nimmt 2 an, stellt aber sofort und bei jedem Hochfahren selbst auf 0 um (Version 17, am Gerät und in ihrem Code geprüft, 26.12.2026).
- Steht er auf 1 („immer“), ist Extrem bei jedem Energiesparmodus aktiv, also auch in Stufe 1. Das ist die Wahl des Nutzers und bleibt so. Schaltet das Skript den Energiesparmodus aus, ruft es die App danach noch einmal auf, weil nicht jedes ROM ihr das sagt. Sonst blieben die Apps pausiert.
- „Extrem-Modus aus“ von Hand setzt ihn auf 0 und vergisst den alten Wert. Sonst wäre „aus“ bei „immer“ wirkungslos.
- Stellt jemand den Modus während Stufe 2 um, gilt das wie „Extrem-Modus aus“ von Hand, und der neue Wert bleibt. Das zählt erst, wenn vorher die eigene Umstellung auf 1 zu sehen war: Eine veraltete Auskunft darf den Extrem-Modus nie beenden.

### Nach dem Laden

Android merkt sich den Energiesparmodus und schaltet ihn beim Abstecken wieder ein. Es prüft neu, sobald sich `low_power_sticky_auto_disable_level` ändert, und vergisst ihn, wenn der gemeldete Ladestand (fest 60 %) darüber liegt. Das nutzt das Skript einmalig am Kabel:

- **Wann:** Es wird spürbar geladen, `low_power_sticky` steht auf 1, und eine der Automatiken ist an oder das Modul hatte den Energiesparmodus eingeschaltet.
- **Was:** den Wert auf 5 setzen, eine Sekunde warten, den alten Wert zurückschreiben (fehlte er, den Schlüssel löschen). Es bleibt nichts verstellt. Android zeigt dabei einmal seine Meldung „Energiesparmodus deaktiviert“.
- **Am Gerät zu prüfen.** Klappt es nicht, schaltet das Skript den Modus nach dem Abstecken über der Schwelle einmal aus.

### Rücknahme

- Vor jeder Änderung schreibt das Skript den alten Wert in eine Zustandsdatei neben den Skripten und sichert sie mit `fsync` auf den Speicher, denn dieser Akku kann hart ausfallen. Sie ist die einzige Quelle für die Rücknahme. Eine Notiz verschwindet erst, wenn die Rücknahme bestätigt ist: Antwortet Android gerade nicht, heißt das weder „an“ noch „aus“.
- **Reihenfolge:** Beim Einschalten erst die eigenen Bremsen, dann Extrem. Beim Ausschalten erst Extrem, dann die eigenen. Der Extrem-Modus verkürzt die Abschaltzeit nur, wenn sie über 30 s liegt, und stellt nur zurück, was er selbst geändert hat. So kommen sich beide nicht in die Quere.
- **Prozessor:** immer zurück auf `cpuinfo_max_freq`. `scaling_max_freq` zeigt beim Lesen auch eine Drosselung wegen Hitze, der gelesene Wert taugt deshalb nicht als alter Wert. Andere Werkzeuge, die die Obergrenze setzen, vertragen sich nicht mit der Funktion; das README sagt das.
- **Alles andere** wird nur zurückgesetzt, wenn es noch so steht, wie das Modul es gesetzt hat.
- **Extrem:** Nach dem Verlassen von Stufe 2 fragt das Skript `flipendo_state` ab und wiederholt den Aufruf in jeder Runde, bis der Modus aus ist. Ausnahme: Der wiederhergestellte Modus ist 1 und der Energiesparmodus noch an.
- **Dieselbe Rücknahme läuft:**
  - beim Start der Anzeige und bei ihrem Ende (auch durch `TERM`);
  - in `stop.sh` und beim Booten in `service.sh`;
  - durch den Wächter;
  - **sobald `disable` oder `remove` im Modulordner auftaucht** (Ordner als Variable `AKKU_MODDIR`, damit Tests ihn nachstellen können). Der Root-Manager legt diese Dateien an, wenn der Nutzer das Modul abschaltet oder entfernt. Danach schaltet die Anzeige bis zum Neustart keine Stufe mehr.
- **Ist das Modul beim nächsten Start abgeschaltet oder entfernt,** läuft keine Anzeige mehr. Dafür gibt es ein einmaliges Skript in `/data/adb/service.d/`:
  - Die Anzeige legt es an, sobald `disable` oder `remove` auftaucht und noch etwas offen ist, und löscht es, wenn alles zurückgenommen ist. `uninstall.sh` legt es ebenfalls an, falls beim Booten noch etwas in der Zustandsdatei steht. Es läuft, bevor Android bereit ist, und ruft selbst weder `settings` noch `cmd` auf.
  - Das Skript geht sofort in den Hintergrund, wartet auf `sys.boot_completed` und auf `settings`, setzt zurück (höchstens 5 Minuten lang, bis auch der Anbieter antwortet) und löscht dann sich und die Zustandsdatei. Klappt es nicht, bleibt es für den nächsten Start liegen.
  - Ist das Modul inzwischen wieder aktiv, löscht es nur sich selbst. Aufräumen ist dann Sache des Moduls.
- **Wächter:** `guard.sh` läuft ab jetzt, solange die Ladegrenze angehalten hat **oder** eine Stufe gilt, auch auf Geräten ohne Ladeschalter. Heute beendet er sich dort sofort, ebenso bei freiem Laden. Er startet, bevor Googles App an der Reihe ist.
  - Ist die Anzeige weg oder hat sich ihr Lebenszeichen bei fünf Prüfungen in Folge nicht erneuert, setzt er beides zurück: Ladegrenze und Sparstufe. Wie alt das Lebenszeichen nach der Uhr ist, zählt nicht mehr: Im Standby läuft sie weiter, während beide Prozesse schlafen.
  - Ist die Anzeige weg, meldet er der App danach das Ende. Sonst blieben die letzte Zahl und die letzte Stufe stehen.
  - Hat die Anzeige nur lange gehangen und läuft wieder, gilt die Stufe ab der nächsten Runde wieder. Das ist kein Wunsch des Nutzers.

### Entladen trotz Kabel

- „Lädt“ heißt ab jetzt: Kabel steckt, mehr als 100 mA kommen herein **und** es fließen netto mindestens 50 mA in den Akku (`ichg` negativ). Sonst zeigt die App wie bisher „Kabel steckt, lädt NICHT“.
- Die Lastkorrektur rechnet mit dem Vorzeichen des Akkustroms statt mit dem Kabelzustand.
- Das Herunterfahren zählt auch am Kabel, solange nicht netto geladen wird. Für diesen Fall gibt es den eigenen Warngrund `empty_weak`: „Akku leer trotz Kabel: Handy fährt in 1 Minute herunter“ / „Das Ladegerät liefert zu wenig“.
- Die Ladegrenze und die Warnung „es fließt kein Strom“ bleiben unverändert.

## Einstellungen

Die App schreibt, das Skript liest. Ungültiges gilt als Standard, wie bisher.

| Schlüssel | Standard | Werte |
|---|---|---|
| `saver_enabled` | 0 | 0, 1 |
| `saver_pct` | 20 | 5 bis 50 in 5er-Schritten |
| `extreme_enabled` | 0 | 0, 1 |
| `extreme_pct` | 10 | 5 bis 50 in 5er-Schritten |
| `extreme_request` | 0 | 0 = aus, 1 = ein (Wunsch von Hand) |
| `extreme_request_id` | 0 | Zeitpunkt des Wunsches in Unix-Sekunden, mindestens letzter Wert + 1 |

- Ein Wunsch gilt als neu, wenn seine Nummer von der zuletzt bearbeiteten abweicht **und** er höchstens 2 Minuten alt ist. Ältere übernimmt das Skript als bearbeitet, ohne zu schalten. So löst weder ein Neustart noch eine Neuinstallation einen alten Wunsch aus.
- Feinere Schritte als 5 % wären Scheingenauigkeit, die Schätzung ist auf 5 % gerundet.

### Bildschirm der App

```
Ladegrenze                              [an ]
  Laden anhalten bei                    ≈90 % (4,30 V) ▾
------------------------------------------------
Bei leerem Akku herunterfahren          [an ]
  Herunterfahren bei                    3,40 V ▾
------------------------------------------------
Automatisch sparen                      [aus]
  Sparen ab                             20 % ▾
------------------------------------------------
Extrem-Modus automatisch                [aus]
  Extrem-Modus ab                       10 % ▾
Extrem-Modus jetzt                      [aus]
  Pausiert alle Apps außer den wichtigen. Pausierte Apps
  melden sich nicht und wecken dich nicht.
[ Wichtige Apps auswählen ]
------------------------------------------------
[ Sprache ändern ]
```

- „Extrem-Modus jetzt“ zeigt den echten Zustand laut Skript, nicht den Wunsch.
- „Wichtige Apps auswählen“ öffnet Googles Liste.
- Fehlt der Extrem-Modus auf dem Gerät, steht an seiner Stelle nur: „Auf diesem Gerät nicht vorhanden.“

### Schnelleinstellung

Eine Kachel **„Extrem-Modus“**, ein Tipp schaltet um. Zustände: aktiv, aus, nicht verfügbar. Nicht verfügbar ist sie ohne Extrem-Modus auf dem Gerät, und am Kabel, solange er aus ist. Ist er am Kabel noch an, schaltet ein Tipp ihn aus. Ob ein Kabel steckt, fragt die App bei Android selbst ab, die letzte Meldung des Skripts kann dafür zu alt sein. Antwortet das Skript nach einem Tipp nicht innerhalb von 5 Sekunden, zeigt die Kachel „Modul antwortet nicht“ und wieder den letzten bekannten Zustand.

### Benachrichtigung

Gilt eine Stufe, steht sie am Ende der zweiten Zeile: „3,71 V · kein Kabel · 18:26 · Sparmodus“ oder „… · Extrem-Modus“.

### Eigene App nicht aussperren

Im Extrem-Modus würde auch die Akkuanzeige pausiert, wenn sie nicht auf Googles Liste steht. Dann fehlen Zahl, Warnungen und Kachel.

- **Vor dem Einschalten** liest das Skript die Liste. Fehlt die eigene App, schaltet es den Extrem-Modus nicht ein, bleibt bei der Stufe, die ohne ihn gilt (1 oder 0), und schickt einmal den Hinweis `extreme_app_missing`: „Extrem-Modus: Bitte ‚Akkuanzeige‘ zu den wichtigen Apps hinzufügen“. Die Einstellungen zeigen dasselbe neben „Wichtige Apps auswählen“.
- **Nach dem Einschalten** prüft es, ob die App trotzdem pausiert ist (etwa weil sich das Format der Liste geändert hat). Dann nimmt es den Extrem-Modus zurück, wartet, bis die App nicht mehr pausiert ist, und schickt **erst danach** den Hinweis. An eine pausierte App ginge er verloren.
- Nach einem neuen Wunsch oder dem nächsten Laden versucht es das wieder.

## Meldungen an die App

- Jeder Status trägt zusätzlich `--es saver off|on|extreme` und `--es extreme ok|unsupported` (Gerät kann es). `saver` ist der echte Zustand: `extreme` nur, wenn `flipendo_state` es bestätigt. Nach einem Wunsch von Hand kommt der Status sofort.
- Neuer Warngrund `empty_weak`, neuer Hinweisgrund `extreme_app_missing`.
- **Versionen gemischt:** Modul v9 mit App v8: Die Automatik bleibt aus (keine Schlüssel), `empty_weak` zeigt die App als „fast leer“. Modul v8 mit App v9: Die neuen Schalter bewirken nichts; ohne `saver` im Status zeigt die App dort „Modul aktualisieren“.

## Rahmen

- Shell-Logik in `akku_lib.sh`, nur Ganzzahlen, prüfbar mit mksh, busybox ash, dash und bash. `inotifyd` und `read -t` nur in `akkuanzeige.sh`. Fehlt `inotifyd`, wartet das Skript wie bisher mit `sleep`, der Wunsch wirkt dann nach höchstens einer Minute.
- **Ein Weckruf ist keine Messrunde.** Weckt `inotifyd` das Skript, liest es nur die Einstellungen, wendet Wunsch und Stufe auf die letzte Messung an, meldet den Status und wartet dann die Restzeit bis zur nächsten Messung.
  - Glättung, `log.csv`, Ladegrenze und alle Zähler (leerer Akku, kein Ladestrom, Fehlmessungen, netto entladen) ändern sich nur in der Messrunde. Sonst könnten zwei schnelle Tipps bei leerem Akku als zwei Messungen zählen und das Handy sofort herunterfahren.
  - Mehrere Ereignisse kurz nacheinander zählen als eines; schon ein Speichern löst drei aus.
  - Der `inotifyd`-Prozess endet mit der Anzeige.
- **Jeder neue Systemaufruf hat ein Zeitlimit** (`timeout 5`: `settings`, `cmd power`, `dumpsys power`, `content call`). Läuft es ab, gilt der Aufruf als fehlgeschlagen und wird in der nächsten Messrunde wiederholt. Ein hängender Dienst darf das Herunterfahren bei leerem Akku nie aufhalten.
- Kein Wakelock. Im Tiefschlaf steht die Schleife weiterhin.
- Die Prozessorwerte gelten für den Snapdragon 8 Gen 2, den das Modul ohnehin voraussetzt. Fehlt ein Knoten oder eine Stufe in `scaling_available_frequencies`, wird dieser Kern übersprungen.
- Texte auf Deutsch, Englisch und vereinfachtem Chinesisch. Code, Commits und README auf Englisch.
- Keine neuen Rechte für die App.
- Version 9 für Modul und App, Veröffentlichung wie bisher (Tag zuerst, dann `main`).

## Vor der Veröffentlichung am Gerät prüfen

- Jeder Weg aus Stufe 2 endet mit 0 pausierten Apps, alter Abschaltzeit und alten Prozessorwerten: Laden, Schwelle + 10 %, Kachel (mit und ohne Kabel), Androids Schalter, `stop.sh`, `kill -9` (Wächter), Neustart, Modul abschalten, Modul entfernen.
- Fehlt die eigene App in Googles Liste, wird keine App pausiert, und der Hinweis erscheint.
- Nach dem Laden bleibt Androids Energiesparmodus aus.
- Umschalten per Kachel ist nach etwa 4 Sekunden bestätigt (geplant waren 2; gemessen am 25.12.: 3,6–4,8 s, das meiste davon für zwei Aufrufe von Googles App). Zehn schnelle Tipps ändern weder Zähler noch `log.csv`.
- Schwache Quelle: „lädt NICHT“ wird angezeigt, solange der Akku netto entladen wird. Das Herunterfahren selbst nur mit nachgebauten Messwerten testen, nicht am echten Akku.
- Zwei Tage Alltag, dazu je eine Nacht im Standby mit Stufe 1 und mit Stufe 2, um die Ersparnis im Standby zu beziffern. Bis dahin nennt das README nur die gemessenen Werte.

## Dem Bauenden überlassen

Namen von Funktionen und Dateien, Aufbau der Zustandsdatei, Aufrufform des Wächters, Symbol der Kachel, Aufteilung der Tests, der englische und chinesische Wortlaut.
