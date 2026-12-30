# Energiesparmodus von Hand (v10) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Ein Schalter „Energiesparmodus jetzt“ in der App schaltet Stufe 1 sofort ein, bei jedem Ladestand, bis der Nutzer ihn ausschaltet oder das Handy lädt.

**Architecture:** Gleicher Weg wie „Extrem-Modus jetzt“: Die App schreibt den Wunsch mit einer wachsenden Nummer in `settings.conf`, das Skript wacht davon auf und antwortet mit einem Status. Im Skript zählt „von Hand“ wie eine unterschrittene Schwelle 1. Damit nehmen alle vorhandenen Auswege die Stufe zurück.

**Tech Stack:** POSIX-Shell (mksh/toybox auf dem Gerät; CI: mksh, busybox ash, dash, bash), Kotlin ohne AndroidX, adb + su.

**Spec:** `docs/superpowers/specs/2026-12-29-energiesparmodus-jetzt-design.md`

**Beginn:** auf `feat/exemptions`, Commit `c623b2f`. Die Versionsnummer bleibt 10.

## Global Constraints

- **Einstellungen:** `saver_request` 0|1, `saver_request_id` Unix-Sekunden, wächst immer. Beide stehen am Ende von `settings.conf`.
- **Zustandsdatei:** `hand=1` und `sreq=<nummer>`. Beide gehören nicht zu `SAVER_KEYS`: Sie sind keine Änderung am Gerät.
- **Reihenfolge:** erst der Wunsch zum Energiesparmodus, dann der zum Extrem-Modus.
- **Zustand nach einem harten Ausfall** kann Unsinn enthalten: `hand` zählt nur, wenn dort genau `1` steht, und gerechnet wird nie mit einem gelesenen Wert.
- **Keine neuen Systemaufrufe in der Ruhe:** Ohne neuen Wunsch kostet der Schalter keinen Aufruf.
- **Texte** auf Deutsch, Englisch und Chinesisch mit gleichen Schlüsseln. Der Modus heißt überall gleich (`StringsTest`).
- **Commits** auf Englisch, Autor `philpav`, nur lokal.
- **Rückfragen:** Hochladen, Installieren, Tests an echten Apps, Neustart und Veröffentlichen erst nach einem Ja des Nutzers.

## Review Focus

1. **Ausgeschaltet über der Schwelle, später fällt der Stand darunter:** Die Automatik springt an. Task 1, `v31g`.
2. **Mit Androids Kachel ein-, dann mit dem Schalter der App ausgeschaltet:** Der Modus ist wirklich aus, auch nach dem nächsten Laden. Task 1, `v31h`.
3. **Neustart mitten im Modus:** Er gilt weiter, und ein alter Wunsch in der Datei schaltet trotzdem nichts. Task 1, `v31c` und `v31d`.
4. **Bildschirm der App gedreht, während der Modus läuft:** Das ist kein Tipp und schickt keinen Wunsch. Task 2, `switchesByHandAreNotRestored`.
5. **Beide Schalter kurz nacheinander angetippt:** Der zweite wartet, bis der erste beantwortet ist. Task 2, `control_busyWithTheOther`.

---

### Task 1: Skript

**Files:** Modify `module/files/akkuanzeige.sh`; Test `tests/akkuanzeige_test.sh`

**Interfaces:**
- Consumes: `saver_want`, `req_new`, `st_get`, `st_put`, `st_del`, `lp_get`, `hyst`.
- Produces: Variablen `SMAN` (von Hand ein, 0|1), `S1` (Stufe 1 gewünscht: Schwelle oder von Hand), `AUTO` (die Automatik verlangt gerade eine Stufe oder tat es bis zu diesem Schritt), `SRL` (letzter bearbeiteter Wunsch).

- [x] **Step 1: Tests** in sechs neuen Gruppen `jetzt1` bis `jetzt6`. `tipp <spar|extrem> <1|0> [einstellungen]` schreibt wie die App immer beide Wünsche mit wachsender Nummer.
  - `v31` 80 %, keine Automatik, Takt 30 s: ein → `STUFE1` in 5 s, Status `on ok`, Wächter läuft. Aus → `NORMAL` in 5 s, Status `off ok`.
  - `v31b` am Kabel: ein → Status `off ok`, nichts geschaltet. Läuft der Modus schon und das Kabel liefert zu wenig (200 mA netto): aus → `NORMAL`, auch nach dem Abstecken.
  - `v31c` ein Wunsch von vor 10 Minuten → `NORMAL`.
  - `v31d` ein, Anzeige beenden → `NORMAL`; neu starten → `STUFE1`, auch nach drei Messungen. Laden mit 2 A → `NORMAL`; abstecken und noch ein Neustart → bleibt `NORMAL`.
  - `v31e` ein, dann Extrem ein → `STUFE2`; Extrem aus → `STUFE1`, auch nach drei Messungen; aus → `NORMAL`.
  - `v31f` die Automatik (20 %) spart schon: aus → `NORMAL`, auch nach drei Messungen; laden und abstecken → wieder `STUFE1`.
  - `v31g` Automatik bei 20 %, Stand 80 %: ein und wieder aus, dann fällt der Stand auf 20 % → `STUFE1` von selbst. Dasselbe, wenn mit Androids Schalter ausgeschaltet wurde.
  - `v31h` Androids Energiesparmodus ist schon an (Kachel): Das Modul bremst nicht mit. Ein → `STUFE1`, aus → `NORMAL`. Noch einmal beides, diesmal laden statt ausschalten: Nach dem Abstecken bleibt er aus.
  - `v31i` beide Automatiken, Stand 10 %, `STUFE2`: mit Androids Schalter aus → `NORMAL`; dann ein → `STUFE1`, auch nach drei Messungen nicht `STUFE2`.
  - `v31j` ein, dann Extrem, aber die eigene App fehlt in Googles Liste → `STUFE1` bleibt, Status `on app_missing`.
  - `v31k` ein, dann verschwindet `settings.conf` → `NORMAL`. Ein, dann `disable` im Modulordner → `NORMAL`; nach dem Löschen von `disable` bleibt es dabei.
- [x] **Step 2:** Am Handy in der Nachbildung laufen lassen: `sh akkuanzeige_test.sh jetzt1 … jetzt6`. Expected: FAIL in jeder Gruppe, weil „ein“ nichts schaltet.
- [x] **Step 3: Umsetzen** in `akkuanzeige.sh`:
  - `read_settings` liest `SRQ` und `SRQID`.
  - `saver_step` bestimmt `L1`, `L2` und `AUTO`, bevor es fragt, was der Nutzer getan hat; `S1` danach.
  - `saver_request` behandelt den neuen Wunsch zuerst. Ein: `SMAN=1`; eine Pause endet, und verlangt die Automatik gerade Extrem, gilt `xoff`. Aus: `SMAN=0`, Pause nur bei `AUTO=1`. In beiden Fällen gehört Androids Energiesparmodus ab jetzt dem Modul (`low_power=1`), wenn er an ist.
  - `saver_user`: Pause nur bei `AUTO=1`; `SMAN=0` immer. Die Meldung beginnt weiter mit `battery saver turned off by the user`.
  - `saver_count`: Laden beendet `SMAN`.
  - `saver_update` antwortet auch auf diesen Wunsch sofort.
- [x] **Step 4:** Dieselben Gruppen → PASS. Dann alle Gruppen, dazu `akku_test.sh` und `guard_test.sh` auf dem Mac. Expected: PASS.
- [x] **Step 5:** Absichtlich kaputte Fassungen, jede muss auffallen: Pause immer; Pause nie; Androids Modus nicht übernommen; `hand` nicht gemerkt; Laden beendet ihn nicht; Extrem kommt nach der Pause zurück; `XBLK` fällt auf `L1` statt `S1`.
- [x] **Step 6:** Commit.

### Task 2: App

**Files:** Modify `Settings.kt`, `Saver.kt`, `SettingsActivity.kt`, `ExtremeTileService.kt`, `res/layout/activity_settings.xml`, `res/values*/strings.xml`; Test `SettingsTest.kt`, `SaverTest.kt`, `StringsTest.kt`

**Interfaces:**
- `enum class Mode { SAVER, EXTREME }`
- `Settings.withRequest(mode: Mode, on: Boolean, nowSeconds: Long): Settings`, ersetzt `withExtremeRequest`. Neue Felder am Ende: `saverRequest: Boolean = false`, `saverRequestId: Long = 0`.
- `ExtremeHint`, `ExtremeControl` und `ExtremeRequest` heißen jetzt `ModeHint`, `ModeControl` und `ModeRequest`. `ModeHint` bekommt `IN_EXTREME`, `Answer` bekommt `BUSY` (das Skript arbeitet noch am anderen Wunsch).
- `saverControl(state: SaverState?, plugged: Boolean, answer: Answer): ModeControl`
- `ModeRequest.send(mode: Mode, on: Boolean)`, `ModeRequest.answerTo(mode: Mode): Answer`
- `answerFor(asked: Mode?, answer: Answer, mode: Mode): Answer`, ohne Android testbar: für den angetippten Schalter die Antwort, für den anderen `BUSY` statt `WAITING`, sonst `DONE`.

- [x] **Step 1: Tests**
  - `SettingsTest`: `defaults`, `roundTrip` und `toConf_format` mit den neuen Feldern; `requests_doNotTouchEachOther`; `saverRequest_numberAlwaysGrows`; `saverRequest_missingInSettingsOfV9`.
  - `SaverTest`: `saver_offAndOn`, `saver_inExtreme` → `(true, false, IN_EXTREME)`, auch am Kabel; `saver_pluggedIn` → aus: `(false, false, PLUGGED_IN)`, ein: `(true, true, null)`; `saver_withoutExtreme` (`UNSUPPORTED`, `APP_MISSING`) → normal bedienbar; `saver_oldModule`; `saver_unknownState`; `saver_waitingAndNoAnswer`; `control_busyWithTheOther` für beide Schalter; `answerFor_onlyTheSwitchThatAsked`.
  - `StringsTest`: `oneNamePerMode` prüft zusätzlich `settings_<mode>_now`; `switchesByHandAreNotRestored`: Beide Schalter haben `android:saveEnabled="false"` und stehen im Layout direkt untereinander, `saver_now` zuerst.
- [x] **Step 2:** Übersetzen und testen. Expected: FAIL, weil die neuen Namen fehlen.
- [x] **Step 3: Umsetzen.** Neue Texte:

  | Schlüssel | Deutsch | Englisch | Chinesisch |
  |---|---|---|---|
  | `settings_saver_now` | Energiesparmodus jetzt | Battery Saver now | 立即开启省电模式 |
  | `settings_now_info` | Gilt sofort und bei jedem Ladestand, bis du den Modus ausschaltest oder das Handy lädt. | Takes effect at once and at any level, until you turn it off or the phone charges. | 在任何电量下立即生效，直到你将其关闭或手机开始充电。 |
  | `hint_in_extreme` | Im Extrem-Modus enthalten | Included in extreme mode | 已包含在超级省电模式中 |

- [x] **Step 4:** Übersetzen und testen. Expected: alle Tests grün.
- [x] **Step 5:** Commit.

### Task 3: Texte und Prüfungen am echten Android

**Files:** Modify `README.md`, `README.zh-CN.md`, `CHANGELOG.md`, `tests/app_test.sh`, `tests/real_test.sh`

- [x] README (en, de, zh): Tabelle der Einstellungen, Tabelle der Stufen, „By hand“, Hilfe zu „Module not responding“. CHANGELOG unter `[10]`.
- [x] `app_test.sh`: `x5` prüft beide Schalter, den Stand „ein“ in Stufe 1 und den Hinweis im Extrem-Modus.
- [x] `real_test.sh`: ein Fall mehr. Von Hand ein, Extrem darüber und wieder weg, aus; noch einmal ein, laden, abstecken.
- [x] Trockenlauf von `real_test.sh` gegen das nachgebaute Android am Handy. Expected: PASS mit der richtigen Fassung, FAIL mit einer, die „aus“ nicht ausführt.
- [x] Commit.

### Task 4: Abschluss

- [x] Alle Reihen auf dem Mac (dash, bash) und am Handy in der Nachbildung, ShellCheck, `scripts/check-personal-data.sh`.
- [x] Unabhängige Durchsicht dieser Ergänzung; Befunde testgetrieben beheben.
- [x] Zweig hochladen, die CI baut die App (7 von 7 grün). Auf dem Handy installieren, Test an echten Apps (29.12., 61 Prüfungen, 248 s; Energiesparmodus von Hand: ein nach 1,5 s, aus nach 1,6 s; danach Einstellungen, Ausnahmen und Apps wie vorher).
- [x] `device-test.sh --app` am entsperrten Handy (29.12.): 71 Prüfungen der App, dazu alle Reihen. Beim ersten Lauf fiel x5 durch, weil der Test am Kabel den Hinweis auf die fehlende App erwartete; dort steht zu Recht zuerst „Nur ohne Kabel“. Der Test prüft die Schalter jetzt ohne und mit Kabel und räumt auch nach einem Abbruch auf.
- [x] Den Schalter ohne Kabel von Hand angetippt (29.12., zweimal). Einmal endete der Modus mit Androids eigenem Schalter, einmal mit dem Laden, und nach dem Abstecken kam er nicht zurück.
- [x] Ein Neustart des Handys, während er an war (30.12., 07:46): Der Energiesparmodus war danach von selbst wieder an.

## Abweichungen beim Bauen

**Beim Bauen (Aufgaben 1 bis 3):**

- Der Fall v31 hat sechs Testgruppen statt vier. So bleibt jede unter einer Minute. Dazu kam v31l (Googles Extrem-Modus fehlt, seine Automatik steht aber noch in den Einstellungen), und v31j ist schärfer.
- Eine Änderung kurz nach dem Start der Anzeige blieb bis zu eine Minute liegen, weil die Überwachung der Datei erst nach der ersten Runde anlief. Behoben, Test v16c. Stand nicht im Plan, betraf aber auch den neuen Schalter.
- Der deutsche Text heißt „bis du den Modus ausschaltest“, damit er für beide Schalter passt.
- Fristen der Tests von 2 bis 5 Sekunden auf 10 erhöht: Unter Last fielen vier Gruppen durch, die allein bestanden.

**Nach der unabhängigen Durchsicht (0 kritisch, 2 wichtig, 9 klein), jeder Punkt zuerst mit einem Test, der fehlschlug:**

- Eine Pause konnte ein Laden überdauern, das das Modul nicht sieht, und die Automatik blieb eine ganze Entladung lang stumm. Neue Regeln in der Spec unter „Automatik“; Tests v32 bis v34. Grundlage für die 20 Punkte: 154 Stunden ohne Kabel im Protokoll des Testgeräts, größter Anstieg 5 Punkte.
- „Aus“ an einem Kabel ohne Strom ließ Androids gemerkten Energiesparmodus stehen, wenn ihn der Nutzer mit Androids Kachel eingeschaltet hatte (v31m).
- Mit einem lesbaren Akku schaltete jeder Start den Energiesparmodus kurz ein, wenn er zuletzt von Hand an war (v31n).
- Die Automatik zählte die Schwelle des Extrem-Modus auch mit, wenn der gar nicht laufen konnte (v35).
- Fehlt die App in Googles Liste, steht das jetzt direkt am Schalter (`switchHint_appMissing`).
- Falsche oder ungenaue Sätze in App, Readmes und Änderungsprotokoll berichtigt.
- Mit 73 Testgruppen gleichzeitig war das Handy so langsam, dass Fristen rissen; allein bestanden dieselben Gruppen. Jetzt laufen höchstens 24 zugleich, die langen zuerst, und Fälle über mehrere Messungen haben mehr Zeit.
- Zurückgestellt: Der Einstellungsbildschirm vergisst beim Drehen, dass noch eine Antwort aussteht, und springt nach oben. Jeder Status gilt als Antwort auf einen Wunsch, auch einer, der gerade schon unterwegs war.
