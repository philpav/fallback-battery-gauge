# Extrem-Modus: auch ausgenommene Apps anhalten (v10) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Solange das Modul den Extrem-Modus eingeschaltet hat, hat keine pausierte App eine Ausnahme von der Akku-Optimierung. Danach hat jede wieder ihre.

**Architecture:** Neue Funktionen in `saver_lib.sh` nehmen die Ausnahmen, prüfen sie nach und geben sie zurück. Sie hängen in `ex_on` und `ex_off`. So nimmt jeder vorhandene Ausweg (Anzeige, `stop.sh`, Wächter, Booten, Aufräumskript) sie ohne eigenen Code mit. Die Anzeige prüft in Stufe 2 zusätzlich in jeder Messrunde nach.

**Tech Stack:** POSIX-Shell (mksh/toybox auf dem Gerät; CI: mksh, busybox ash, dash, bash), adb + su. In der App ändern sich nur Texte.

**Spec:** `docs/superpowers/specs/2026-12-26-akku-ausnahmen-design.md`

**Beginn:** erst nach der Veröffentlichung von Version 9, auf dem Zweig `feat/exemptions` ab `main`. Der Plan bezieht sich auf Commit `5207661`. Haben sich `saver_lib.sh` oder `akkuanzeige.sh` bis dahin geändert, zuerst die genannten Stellen abgleichen.

## Global Constraints

- **Nur Einträge `user,…`** aus `cmd deviceidle whitelist`, nie `system,…` oder `system-excidle,…`. Paketnamen nur aus Buchstaben, Ziffern, Punkt und Unterstrich.
- **Merker:** `exempt=<paket>,<paket>` in der Zustandsdatei. Er zählt als offene Änderung. Neue Pakete kommen dazu, jedes einmal; überschrieben wird er nie.
- **Reihenfolge:** Ein: Googles App bestätigt, merken, wegnehmen. Aus: zurückgeben, dann den Extrem-Modus beenden, auch wenn Android die Rückgabe gerade nicht annimmt.
- **Gestrichen** wird eine App nur in zwei Fällen: Android hat `Added: <paket>` geantwortet **und** ihr Eintrag `<wl n="<paket>"` steht in `/data/system/deviceidle.xml`, oder es hat `Unknown package: <paket>` geantwortet. Enthält die Datei kein `<config` (unlesbar, anderes Format), genügt `Added:`. Verglichen wird fester Text: die ganze Antwortzeile (`grep -Fxq`), in der Datei bis zum schließenden Anführungszeichen (`grep -Fq`).
- **Systemaufrufe** nur über `q` (5 s). Ein hängender Dienst darf je Durchgang nur ein Zeitlimit kosten: Nehmen und Zurückgeben laufen für alle Pakete in **einem** Aufruf. `pkg_state` fragt je App; bleibt eine Antwort aus, fragt der Durchgang keine weitere.
- **Exit-Codes:** `ex_off` sagt wie bisher nur, ob der Extrem-Modus beendet ist. `saver_reset` bekommt einen dritten: 0 nichts mehr offen, 1 etwas fehlt noch, 2 alles zurück, nur das Speichern steht noch aus. Exit 2 ist gleich nach dem Ende der Normalfall und wird nirgends als Fehler gemeldet.
- **Nur wenn das Modul Extrem eingeschaltet hat.** Bei Googles „immer“ in Stufe 1 bleiben die Ausnahmen unberührt.
- **Kein neuer Schalter, kein neues Feld** im Status an die App.
- **Version:** `version=10`, `versionCode=10`, Tag `v10`. Commits auf Englisch, Autor `philpav`, nur lokal.
- **Rückfragen:** Hochladen, Installieren, Tests an echten Apps, Neustart und Veröffentlichen jeweils erst nach einem Ja des Nutzers.

## Review Focus

1. **Das Handy geht wenige Sekunden nach der Rückgabe aus:** Nach dem nächsten Start sind alle Ausnahmen wieder da. Task 1, `e6` und `g`.
2. **Die Uhr verbindet sich mitten im Extrem-Modus neu:** Ihre App verliert die Ausnahme binnen zwei Runden wieder. Task 2, `v20`.
3. **Stufe 2 geht in Stufe 1 über, und Android antwortet gerade nicht:** Zurückgegeben wird in der nächsten Runde, nicht erst am Ende von Stufe 1. Task 2, `v20c`.
4. **Ein Kabel ohne Strom steckt, und Googles App beendet den Extrem-Modus selbst** (auf ROMs, die ihr das Ende des Energiesparmodus melden): Die Ausnahmen kommen zurück, obwohl die Schwelle Stufe 2 noch verlangt. Task 2, `v20e`.
5. **Ein anderes ROM speichert die Liste anders:** Das Modul wartet nicht endlos auf einen Eintrag, den es nie gibt. Task 1, `e10`.

---

### Task 1: Nehmen, nachprüfen, zurückgeben

**Files:** Modify `module/files/saver_lib.sh`; Test `tests/fake_android.sh`, `tests/saver_test.sh`, `tests/check_uninstall.sh`

**Interfaces:**
- Consumes: `q`, `st_get`, `st_put`, `st_del`, `APP_PKG`.
- Produces:
  - `IDLE_FILE`, Standard `/data/system/deviceidle.xml`
  - `pkg_state <paket>` → `paused` | `free` | `gone` (nicht installiert) | leer (keine Antwort). Es zählt nur die Zeile `User 0:`, denn im Arbeitsprofil kann dieselbe App für sich pausiert sein. `app_paused` benutzt es.
  - `exempt_list` → die ausgenommenen Pakete des Nutzers, eins je Zeile
  - `exempt_sync [alle]` → nimmt Ausnahmen weg. Exit 1 nur, wenn sich der Merker nicht schreiben lässt; dann wird nichts geschaltet.
  - `exempt_back [paket …]` → gibt zurück, ohne Angabe alles Gemerkte. Exit 0: davon ist nichts mehr gemerkt, 1: nicht angenommen, 2: angenommen, aber noch nicht gespeichert. Ist nichts gemerkt, folgt kein Systemaufruf.
  - `saver_reset` → Exit 0, 1 oder 2 wie oben

- [x] **Step 1: Attrappe** in `tests/fake_android.sh`:
  - Dateien: `apps` (installierte Pakete), `idle` (gültige Ausnahmen des Nutzers), `deviceidle.xml` (was gespeichert ist). `IDLE_FILE` zeigt darauf und wird exportiert, damit auch das Aufräumskript die Attrappe liest. `fake_reset` leert alle drei.
  - `cmd deviceidle whitelist` ohne Angabe: `system-excidle,com.android.shell,2000`, `system,com.android.vending,10149`, dann je Eintrag `user,<paket>,10001`. Mit `+paket`: `Added: …` oder `Unknown package: …`. Mit `-paket`: `Removed: …`, wenn es dastand. Mehrere Angaben in einem Aufruf.
  - Gespeichert wird sofort. Mit dem Schalter `idle_spaet` (Inhalt: Sekunden) erst danach von selbst, mit `nie` nur durch `fake_idle_save`. Wie in Android beginnt die Wartezeit nur bei einer echten Änderung, nicht bei `+paket` für einen vorhandenen Eintrag.
  - Weitere Schalter: `idle_dead` (nur `cmd deviceidle` antwortet nicht), `pkg_dead` (nur `dumpsys package` antwortet nicht), `user10` (`dumpsys package` zeigt zusätzlich `User 10: suspended=true`). Fragen an `dumpsys package` stehen in `pkg_calls`.
  - `dumpsys package <paket>`: die eigene App wie bisher; sonst `Unable to find package: …`, wenn es nicht in `apps` steht, `suspended=true`, wenn Extrem läuft und es nicht in `list.xml` steht, andernfalls `suspended=false`.
  - Helfer: `fake_exempt <paket …>` (installiert, ausgenommen, gespeichert) und `fake_idle_neustart` (es gilt wieder, was gespeichert ist).
- [x] **Step 2: Tests** in `tests/saver_test.sh`. `U` = `com.foo`, `S` = `com.foo.bar` und `W` = `com.foo.baz` sind ausgenommen, `W` steht in Googles Liste. Die Namen beginnen gleich, damit ungenaue Vergleiche auffallen. `liste` gibt die gültigen Einträge des Nutzers sortiert aus.
  - `e1` `ex_on` → Exit 0, `liste` = `W`, gemerkt sind `U` und `S`. `ex_off` → `liste` = `U S W`, `saver_dirty` = 1.
  - `e2` Reihenfolge in `calls`: `update_flipendo_mode:i:1`, dann `fsync` der Zustandsdatei, dann genau ein Aufruf mit `-`; beim Beenden genau einer mit `+`, dann `update_flipendo_mode:i:0`.
  - `e3` `W` und `com.android.vending` stehen in keinem Aufruf mit `-` oder `+`.
  - `e4` In Stufe 2 kommt `U` zurück auf die Liste, und die pausierte App `N` (`com.neu`) wird neu ausgenommen: `exempt_sync` nimmt nur `U`, `exempt_sync alle` auch `N`. Danach `ex_off` → `liste` = `U S W N`, der Merker wurde also nicht überschrieben.
  - `e5` `S` kommt in Googles Liste: `exempt_sync` ändert nichts, `exempt_sync alle` gibt `S` zurück und streicht es; `U` bleibt weggenommen.
  - `e6` Verlust beim Ausgehen: `ex_on`, `fake_idle_save`, `idle_spaet` = `nie`, `saver_reset` → Exit 2, `liste` = `U S W`, weiter gemerkt. `fake_idle_neustart` → `liste` = `W`. `saver_reset` → `liste` = `U S W`. `fake_idle_save`, `saver_reset` → Exit 0, nichts gemerkt.
  - `e7` `idle_spaet` = `nie`, `ex_on`, `idle_dead`, `saver_reset` → Exit 1, weiter gemerkt, obwohl die alte Datei die Apps noch enthält. Ohne `idle_dead`: Exit 0.
  - `e8` `S` wird in Stufe 2 deinstalliert: `saver_reset` → Exit 0, nichts gemerkt. Dasselbe mit `idle_spaet` = `nie` → Exit 2, gemerkt ist genau `U`.
  - `e9` `fl_dead` beim Beenden: `ex_off` → Exit 1, `extreme` bleibt gemerkt, aber `liste` = `U S W`.
  - `e10` `IDLE_FILE` fehlt oder enthält `ABX`: `saver_reset` → Exit 0 schon beim ersten Mal.
  - `e11` Ordner der Zustandsdatei fehlt: `exempt_sync alle` → Exit 1, kein Aufruf mit `-`.
  - `e12` Die Zeile `user,com.a;b,10001` taucht in keinem Aufruf auf.
  - `e13` `ex_on` scheitert (`fl_dead`) oder die eigene App fehlt in Googles Liste: kein Aufruf mit `-`.
  - `e14` `pkg_dead`: `exempt_sync alle` → genau eine Frage in `pkg_calls`, kein Aufruf mit `-`.
  - `e15` `pkg_state`: mit `user10` und ohne Extrem `free`, und `app_paused` ist nicht erfüllt; nicht installiert `gone`; mit `pkg_dead` leer.
  - In `tests/check_uninstall.sh`: `g` nur `exempt` ist offen, `idle_spaet` = 2, `CLEANUP_PAUSE=1` → `uninstall.sh` legt das Skript an; nach dem Start ist `liste` wie vorher und das Skript weg.
- [x] **Step 3:** `AKKU_DIR=module/files dash tests/akku_test.sh` → FAIL bei `e1` bis `e15` und `g`.
- [x] **Step 4: Umsetzen.**
  - `exempt_sync` betrachtet ohne `alle` nur Apps, die schon gemerkt sind und wieder auf der Liste stehen, mit `alle` die ganze Liste. Weggenommen wird nur, wer `paused` ist. Mit `alle` gehen gemerkte Apps, die `free` sind, danach an `exempt_back`.
  - `ex_on` ruft unmittelbar vor `return 0` `exempt_sync alle` auf; dessen Exit zählt nicht.
  - `ex_off` ruft als Erstes `exempt_back` auf, noch vor dem frühen `return` ohne gemerkten Modus. Das Ergebnis hält es nicht auf und ändert seinen Exit-Code nicht: Kein Aufrufer wertet ihn aus, und was offen ist, sagt `saver_dirty`.
  - `saver_dirty` und der Kommentar über der Zustandsdatei bekommen `exempt`.
- [x] **Step 5:** PASS mit dash, bash und busybox ash; ShellCheck ohne Befund. Commit. (Hier dash, bash und mksh am Handy; busybox ash prüft die CI.)

### Task 2: Anzeige, Wächter und Stoppen

**Files:** Modify `module/files/akkuanzeige.sh`, `module/files/guard.sh`, `module/files/stop.sh`; Test `tests/akkuanzeige_test.sh`, `tests/guard_test.sh`, `tests/check_stop.sh`

**Interfaces:**
- Consumes: `exempt_sync [alle]`, `exempt_back`, `ex_off`, `saver_reset` (Exit 0, 1, 2); die Attrappe aus Task 1.
- Produces: `saver_extreme <usb_online> <messrunde 0|1>`

- [x] **Step 1: Tests.** Neue Gruppe `akku` in `tests/akkuanzeige_test.sh`, `INTERVAL=1`:
  - `v20` Extrem von Hand ein → `U` ist nicht mehr ausgenommen. `fake_exempt U` → nach höchstens zwei Runden wieder weg. Von Hand aus → `liste` wie vorher, nichts gemerkt.
  - `v20b` `S` kommt in Stufe 2 in Googles Liste → nach höchstens fünf Runden ausgenommen, `U` nicht.
  - `v20c` Beide Schwellen; Stufe 2 geht in Stufe 1 über, während `idle_dead` gilt. Danach ohne `idle_dead` → in der nächsten Runde `liste` wie vorher, Stufe 1 läuft weiter.
  - `v20d` `idle_spaet` = 5, von Hand aus → `saver off` ist nach höchstens 3 s gemeldet; spätestens nach 10 s ist nichts mehr gemerkt. In der Ausgabe steht genau einmal `back to normal` und nie `could not undo`.
  - `v20e` Stufe 2 durch die Schwelle, dann ein Kabel ohne Strom, und `fl_on` wird gelöscht (Googles App hat selbst beendet) → nach höchstens fünf Runden `liste` wie vorher. Nach dem Abstecken gilt Stufe 2 wieder, und `U` ist nicht mehr ausgenommen.
  - `tests/guard_test.sh`: Stufe 2 mit `U`, `idle_spaet` = 2, Anzeige tot → `liste` wie vorher, der Wächter endet, nichts gemerkt. In `guard.log` steht genau einmal `power saving undone` und nie `could not undo`.
  - `tests/check_stop.sh`: `h3` `stop.sh` in Stufe 2 mit `idle_spaet` = 5 → `liste` wie vorher, nichts gemerkt, die Ausgabe enthält kein `could not be undone`.
- [x] **Step 2:** FAIL. Den Wächter prüft `AKKU_DIR=module/files dash tests/guard_test.sh` auf dem Mac, Anzeige und `stop.sh` prüft `sh scripts/device-test.sh` auf dem Handy, im eigenen Ordner gegen das nachgebaute Android.
- [x] **Step 3: Umsetzen.**
  - `saver_extreme`: Läuft Stufe 2 weiter, folgt in einer Messrunde `exempt_sync`; hat Googles App gerade bestätigt, dass Extrem läuft (alle fünf Runden, nach einem Kabelwechsel), stattdessen `exempt_sync alle`. Ist Extrem beendet und lässt sich am Kabel nicht neu starten, folgt `exempt_back`.
  - `saver_step`: In Stufe 1 holt jede Runde mit `exempt_back` nach, was noch gemerkt ist. In Stufe 0 macht das schon `saver_reset`.
  - Anzeige (Start und Ende) und Wächter schreiben bei Exit 2 nichts. `back to normal` und `power saving undone` kommen erst mit Exit 0, und erst dann verschwindet das Aufräumskript.
  - `stop.sh`: `saver_reset` bis zu 8 s lang jede Sekunde wiederholen, bis Exit 0. Danach meldet es nur Exit 1; den Rest erledigt der Wächter oder der nächste Start.
- [x] **Step 4:** PASS mit beiden Befehlen, alle vorhandenen Fälle eingeschlossen. Commit.

### Task 3: Prüfung am echten Android

**Files:** Modify `tests/real_test.sh`

- [x] **Step 1: Vorsorge.** Zu Beginn gibt der Test die Ausnahmen des Nutzers aus. Startet das Handy mitten im Test neu, lassen sie sich damit von Hand zurückgeben, denn sein Merker liegt im Testordner, und beim Booten räumt dort niemand auf.
- [x] **Step 2: Testapp `X`.** Solange in Fall 2 der Extrem-Modus läuft, die erste App aus `pm list packages -3` mit `pkg_state` = `paused`, die in keiner Zeile von `cmd deviceidle whitelist` steht. So ist sicher, dass Googles App sie pausiert (Startbildschirm und Tastatur zum Beispiel nicht). Nach Fall 2 nimmt der Test sie aus. Findet er keine, zählt das als Fehler, und die übrigen Fälle laufen ohne `X` weiter.
- [x] **Step 3: Vergleiche:** `voll` verlangt zusätzlich, dass `X` pausiert und nicht ausgenommen ist. `wie_vorher` verlangt zusätzlich, dass jeder frühere Eintrag wieder dasteht, und nennt sonst den fehlenden. Weitere Einträge sind erlaubt, weil Android Uhren-Apps selbst nachträgt. Fall 9 wartet bis zu 12 s auf `power saving undone`, denn das kommt erst nach dem Speichern.
- [x] **Step 4: Fall 2b,** gleich nach Fall 2: `X` in Stufe 2 von außen wieder ausnehmen → nach höchstens zwei Runden wieder weg.
- [x] **Step 5:** `schluss` wiederholt `saver_reset` höchstens 10 s lang bis Exit 0. Erst danach nimmt es `X` von der Liste (vorher trüge `saver_reset` sie wieder ein) und löscht den Ordner. Bleibt etwas offen, bleibt der Ordner mit dem Merker liegen, und der Test nennt ihn. Syntax und ShellCheck ohne Befund. Commit.

### Task 4: Texte und Fassung

**Files:** Modify `android/app/src/main/res/values{,-de,-zh-rCN}/strings.xml`, `README.md`, `README.zh-CN.md`, `CHANGELOG.md`, `module/module.prop`, `update.json`

- [x] `settings_extreme_info` bekommt in jeder Sprache den Satz aus der Spec, Abschnitt „Texte“.
- [x] README, Absatz „Essential apps“: „Pausing alone does not stop an app that is exempt from battery optimization. While extreme mode runs, the module therefore takes this exemption away from paused apps and gives it back afterwards. If you need notifications on a watch, put the watch's app on the list.“
- [x] README, Grenzen: „A paused app with a foreground service can still keep the phone awake.“ Und beim Zurückwechseln „older than 10“ statt „older than 9“. Dasselbe auf Chinesisch.
- [x] README, Kurzfassung (Deutsch), Punkt „Extrem-Modus“, nach „außer den wichtigen.“: „Ist eine pausierte App von der Akku-Optimierung ausgenommen, ruht diese Ausnahme so lange (seit Version 10).“
- [x] CHANGELOG `## [10] - unreleased`, Added: „Extreme mode now also stops paused apps that are exempt from battery optimization: they lose the exemption while it runs and get it back afterwards.“
- [x] Version 10 in `module.prop` und `update.json`; `sh tests/check_customize.sh && sh tests/check_meta.sh` → PASS. Commit.

### Task 5: Am Gerät und Veröffentlichung

- [x] Unabhängige Durchsicht des ganzen Zweigs; Befunde testgetrieben beheben.
- [x] `scripts/check-personal-data.sh` ohne Befund (`PERSONAL_PATTERN` nur als Umgebungsvariable). Dann nach Rückfrage: Zweig hochladen, die CI baut die App.
- [x] Nach Rückfrage: `sh scripts/device-test.sh --real` → PASS. Die Zeit bis „an“ liegt höchstens 1 s über der von Version 9 (3,6–4,8 s).
- [x] Nach Rückfrage: installieren und neu starten, dann die Liste „Vor der Veröffentlichung am Gerät prüfen“ aus der Spec durchgehen.
  Installiert am 29.12.; Stand der Liste:
  - [x] Keine pausierte App unter `user,…`: `real_test.sh`.
  - [x] Liste wie vorher nach Schalter, Androids eigenem Schalter, Laden, Schwelle + 10, `stop.sh` und `kill -9`: `real_test.sh`. Nach der Kachel: von Hand.
  - [x] Liste wie vorher nach einem Neustart mitten im Extrem-Modus (nach 47 s) und nach dem Abschalten des Moduls (nach 0,9 s; ganz fertig nach rund 4 s, der Merker verschwindet mit der nächsten Messung). Das Entfernen ist nur in der Nachbildung geprüft.
  - [x] Eine pausierte App, die Android neu ausnimmt, verliert die Ausnahme wieder: `real_test.sh` (2b). Das echte Trennen der Uhr ist nicht geprüft.
  - [x] Eine App im Extrem-Modus auf Googles Liste setzen: Ihre Ausnahme kommt in der fünften Runde zurück und verschwindet dann aus dem Merker (mit Runden von 10 s geprüft).
  - [x] Die Uhr bleibt verbunden, und Benachrichtigungen kommen an, obwohl ihre App pausiert ist und keine Ausnahme mehr hat. Android selbst hält deren Zugriff auf die Benachrichtigungen. In 92 Minuten Akkubetrieb, 23 davon im Extrem-Modus, hielt sie das Handy nicht wach und rechnete 11 Sekunden. Steht im README.
  - [x] Eine Nacht im Extrem-Modus (30.12., 00:38–07:32): Im vollen Tiefschlaf (6,4 h, davon 1,9 % wach) startete keine der drei Apps ohne Ausnahme einen Auftrag, und auch sonst lief fast nichts. Der Wecker läutete. Der Verbrauch war trotzdem wie in Nächten ohne den Modus.
- [x] Nach Rückfrage: veröffentlichen, zuerst der Tag `v10`, dann `main` (30.12.2026).

## Abweichungen beim Bauen

- **Testnamen:** Die neuen Fälle der Anzeige heißen v30 bis v30g, denn v20 bis v20e gibt es seit Version 9.
- **`exempt_sync alle`** läuft bei jeder Bestätigung durch Googles App, auch nach einem Weckruf der App. Sonst könnte ein Weckruf die fünfte Runde verbrauchen, und eine freigegebene App wartete länger als fünf Messrunden auf ihre Ausnahme.
- **`ex_end`** ist aus `ex_off` herausgelöst. So gibt `saver_reset` die Ausnahmen je Durchgang nur einmal zurück.
- **Stummer Dienst:** Antwortet Android gar nicht, kostet jedes Nachsehen und jedes Zurückgeben genau einen Aufruf (e17). Beim ersten Bauen waren es zwei. Beim Ausschalten von Hand wird aber zweimal zurückgegeben, vor dem Extrem-Modus und am Ende: Dann wartet man bei einem stummen Dienst zwei Zeitlimits ab (Durchsicht, offen gelassen). Ein unveränderter Merker wird nicht neu geschrieben (e18).
- **`stop.sh`** begrenzt das Warten auf das Speichern nach Uhr und nach Anzahl (je 8): Hängt Googles App, dauert ein Versuch allein schon viele Sekunden, und eine verstellte Uhr darf nicht ewig warten lassen.
- **Zusätzliche Fälle:** nichts gemerkt (e16), Start mit offener Ausnahme (v30f), Modul abgeschaltet, bevor Android gespeichert hat (v30g).
- **Speichern auf Zuruf:** Die Tests v30d, v30f und h3 lassen das nachgebaute Android erst auf Befehl speichern. Nach festen fünf Sekunden bestanden sie auch ohne Umsetzung, weil das Zurücknehmen in der Nachbildung selbst so lange dauert.
- **Nachbildung:** Ihr verzögertes Speichern hielt unter mksh die Ausgabe offen, und jeder Aufruf dauerte fünf Sekunden. Das echte Android antwortet sofort.
- **`akku_test.sh`** lässt seine beiden Unterreihen gleichzeitig laufen.
- **`real_test.sh`** wählt als Testapp nie eine Ausnahme des Nutzers. In Stufe 2 stehen diese gerade nicht auf der Liste, und die Testapp verliert ihre Ausnahme am Ende für immer. Vor dem echten Android lief er gegen das nachgebaute: Die richtige Fassung besteht, drei absichtlich kaputte fallen mit dem passenden Grund durch.
- **Zusätzlich, auf Wunsch des Nutzers (28.12.):** Langes Tippen auf die Kachel öffnet Googles Liste der wichtigen Apps, bisher zeigte Android die App-Infos. `EssentialAppsActivity` meldet sich dafür an (`QS_TILE_PREFERENCES`), hat keinen eigenen Bildschirm und reicht nur weiter. Ohne Googles App öffnet sie die Einstellungen. Tests: `ManifestTest` in der CI, `x6` in `app_test.sh` am Gerät.
- **Zusätzlich, auf Wunsch des Nutzers (28.12.):** „Automatisch sparen“ heißt jetzt „Energiesparmodus automatisch“, und die Einstellungen erklären beide Modi. Beim Extrem-Modus steht dabei, dass er den Energiesparmodus enthält, auch wenn dessen Schalter aus ist. Die Benachrichtigung nennt den Modus genauso. Am Verhalten ändert sich nichts. Tests: `oneNamePerMode` und `theSettingsExplainBothModes` in `StringsTest`, dazu `x1` und `x5` in `app_test.sh`.
- **Unabhängige Durchsicht (28.12.), behoben:** `st_del` sichert die Notiz jetzt wie `st_put` mit `fsync`, sonst wäre sie nach einem harten Stromausfall gleich nach dem Ende womöglich leer gewesen (e19). `real_test.sh` bricht ab, wenn Android die Liste am Anfang nicht nennt, und gibt fehlende Ausnahmen des Nutzers am Ende selbst zurück. `device-test.sh` nimmt eine offene Notiz erst zurück, bevor es den Ordner löscht, und kürzt Fehlermeldungen nicht mehr. Die Anleitung zur Rückkehr auf eine ältere Version nennt jetzt auch den von Hand eingeschalteten Extrem-Modus.
- **Schneller nachsehen (28.12.):** Der erste Lauf an echten Apps bestand, das Einschalten dauerte aber im Schnitt 1,2 s länger als bei Version 9. `pkg_state` sucht deshalb mit einfachen Mustern statt mit `grep -E`; bei einer App mit 1,7 MB Ausgabe sind es 0,1 statt 0,33 s.
- **Dauer des Umschaltens, zweiter Lauf an echten Apps (28.12.):** „an“ dauert im Mittel 4,6 statt 4,1 s bei Version 9. „aus“ von Hand dauerte 4,7 und 5,0 s, von Version 9 gibt es nur einen Wert (3,7 s). Das Zurückgeben allein kostet am Handy 0,2 bis 0,35 s und läuft dabei zweimal, also rund eine halbe Sekunde; der Rest des Unterschieds ist nicht geklärt. Am Kabel zählt die Dauer nicht, weil die Anzeige das Kabel ohnehin erst bei der nächsten Messung bemerkt.
