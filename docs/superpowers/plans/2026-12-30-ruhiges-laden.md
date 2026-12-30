# Ruhiges Laden am Schnellladegerät (v11) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Ein Schalter in der App steuert das Hilfsskript für das ruhige Laden, eine Zeile zeigt dessen wirklichen Zustand, und am Schnellladegerät sagt die Anzeige klar, wenn dort nicht richtig geladen wird.

**Architecture:** Das Hilfsskript bleibt getrennt. Das Modul gibt den Schalter über eine Datei weiter, liest den Zustand aus einer zweiten und schickt ihn der App mit dem Status. Die Regeln für das Schnellladegerät stehen als reine Funktionen in `akku_lib.sh`.

**Tech Stack:** POSIX-Shell (mksh/toybox auf dem Gerät; CI: mksh, busybox ash, dash, bash), Kotlin ohne AndroidX, adb + su.

**Spec:** `docs/superpowers/specs/2026-12-30-ruhiges-laden-design.md`

**Beginn:** Zweig `feat/gentle` ab `main` (`d47a2ff`). Neue Versionsnummer 11.

## Global Constraints

- **Ohne Hilfsskript und ohne Schnellladegerät** sind alle Nachrichten an die App Zeichen für Zeichen wie in Version 10.
- **Ordner:** `GENTLE_DIR`, Standard `/data/adb/sanftladen`. Tests setzen immer einen eigenen und berühren den echten nie.
- **Dateien** `schalter` und `zustand`: neu schreiben, dann umbenennen, nur bei einer Änderung.
- **Unbekanntes** aus `zustand` geht nie unverändert an `am`: nur die Kennungen aus der Spec.
- **Texte** auf Deutsch, Englisch und Chinesisch mit gleichen Schlüsseln.
- **Commits** auf Englisch, Autor `philpav`, nur lokal.
- **Rückfragen:** Hochladen, Installieren, Neustart, Tests am echten Ladechip und Veröffentlichen erst nach einem Ja des Nutzers.

## Review Focus

1. **Die Anzeige hat bei 90 % angehalten, jemand gibt frei, und die 3-A-Grenze greift gleich wieder:** Das zählt als freigegeben, nicht als Pause. Task 1, `limit_enabled lineage` mit Grenze; Task 2, `g3`.
2. **Alarm, während die Anzeige angehalten hat, und die Spannung fällt unter die Schwelle zum Weiterladen:** Die Anzeige gibt den Strom trotzdem nicht frei. Task 2, `g4`.
3. **Das Handy hat am Kabel eine halbe Stunde geschlafen und ist dabei normal voller geworden:** kein „Sprung“. Task 1, `voltage_jump`.
4. **Schalter aus, während ein Schnellladegerät steckt:** Nichts wird freigegeben, bis es abgesteckt ist. Hilfsskript, `aus_pps`.
5. **Die Einstellungen werden geöffnet, während die Anzeige nicht läuft:** Nach zehn Sekunden steht dort „Modul antwortet nicht“. Task 3, `gentleLine`.

---

### Task 1: Regeln in `akku_lib.sh`

**Files:** Modify `module/files/akku_lib.sh`; Test `tests/akku_test.sh`, `tests/guard_test.sh`

**Interfaces (Produces):**
- `pid_is <pid> <name>` (aus `proc_is` herausgelöst)
- `capped <Q>`: Exit 0, wenn `restrict_chg` = 1 und `restrict_cur` > 0
- `gentle_here`, `gentle_state`, `gentle_switch <0|1>`
- `fast_charger <usb_real_type> <kabel mV>`
- `voltage_jump <ocv vorher|leer> <kabel vorher 0|1> <sekunden seither> <ocv> <gerade angehalten 0|1> <grenze mV>`

- [x] **Step 1: Tests**
  - `fast_charger`: `PD_PPS 5000`, `HVDCP 5000`, `HVDCP_3 5000`, `PD 9000`, `? 6001` → 0; `PD 5230`, `USB_DCP 5000`, `Unknown ?`, `PD 6000` → 1.
  - `voltage_jump`: `3990 0 318 4538 1 4300` → 0; `4265 1 61 4530 1 4300` → 0; `4166 1 61 4265 0 4300` → 1; `'' 0 0 4538 1 4300` → 1; `3990 1 181 4538 1 4300` → 1; `3990 1 180 4538 0 4300` → 0; `3344 0 1400 3542 0 4300` → 1; `3578 1 61 3800 0 4300` → 1; `4180 1 61 4310 1 4300` → 0; `4201 1 61 4310 1 4300` → 1.
  - `limit_enabled`/`limit_paused lineage` mit `charging_enabled` 0 und 1/3000000 → frei, nicht angehalten; mit 1/0 und mit 0/0 → angehalten, nicht frei; ohne `restrict_*` wie bisher.
  - `limit_release lineage`, während eine Grenze sofort wieder greift (Schalter liest 0, 1/3000000) → Exit 0; bleibt 1/0 stehen → Exit 1.
  - `gentle_state`: kein Ordner, kein `zustand` → leer; lebender Prozess mit `on` → `on`; unbekannte Kennung → `stopped`; toter Prozess und fremder Prozess → `stopped`.
  - `gentle_switch`: ohne Hilfsskript wird nichts angelegt; 0 → Datei `0`; noch einmal 0 → nicht neu geschrieben; 1 ohne Datei → keine Datei; 1 nach 0 → `1`.
  - `guard_test.sh`: Anzeige weg, Laden nur begrenzt (1/3000000) → der Wächter endet, ohne etwas zu schreiben.
- [x] **Step 2:** `AKKU_DIR=module/files dash tests/akku_test.sh`. Expected: FAIL, weil die Funktionen fehlen.
- [x] **Step 3:** Umsetzen. `lineage_free` schreibt weiter zweimal die 1 und gelingt, wenn beide Schreibvorgänge angenommen wurden und danach `limit_enabled` gilt.
- [x] **Step 4:** Dieselben Tests mit dash, bash und auf dem Handy. Expected: PASS.
- [x] **Step 5:** Commit.

### Task 2: Anzeige

**Files:** Modify `module/files/akkuanzeige.sh`; Test `tests/akkuanzeige_test.sh`

**Interfaces:**
- Consumes: alles aus Task 1.
- Produces: `--es charger gentle|trouble|alarm`, `--es gentle <kennung>` am Ende von `status` und `warn`. Variablen `GT_ON` (Schalter), `GS` (Kennung), `FAST`, `JUMP`, `CHARGER`.

- [x] **Step 1: Tests** in neuen Gruppen `sanft1` bis `sanft4`. `sanft <kennung>` schreibt `zustand` wie das Hilfsskript; der Prozess dazu ist ein schlafendes Skript mit demselben Namen im Testordner.
  - `g1` ohne Hilfsskript: Der Status endet wie in Version 10 mit `--es extreme ok`, und im Ordner wird nichts angelegt.
  - `g1b` mit Hilfsskript, `on`: Status mit `--es gentle on`, ohne `charger`. `gentle_enabled=0` speichern → `schalter` ist in 5 s `0`; dann `zustand` auf `off` → Status mit `--es gentle off` in 5 s, ohne neue Messung. `gentle_enabled=1` → `1`. Einstellungen gelöscht → `1`.
  - `g1c` der Prozess endet → `--es gentle stopped`.
  - `g2` Schnellladegerät, `on`, 2 A in den Akku → `--es cable charging`, `--es charger gentle`.
  - `g3` lineage, Ladegrenze an, unter der Grenze, 1/3000000 und Schalter 0 → über drei Messungen wird nichts geschrieben; über der Grenze → angehalten; danach von außen 1/3000000 → „re-enabled from outside“, und die Grenze hält erneut an.
  - `g4` Alarm (1/0): Über drei Messungen schreibt die Anzeige nichts, Status `--es cable idle --es charger alarm --es gentle alarm`, keine Warnung `no_input`; auch dann nicht, wenn sie vorher selbst angehalten hatte und die Spannung unter die Grenze − 100 mV fällt.
  - `g5` Schnellladegerät ohne Hilfsskript, vorher 3,99 V, dann 4,54 V: angehalten, Status `--es cable idle … --es charger trouble`, genau eine Warnung `no_input` mit `--es charger trouble`, eine Zeile `voltage jumped` in `charging.log`. Nach dem Abstecken ist alles wieder normal, nach neuem Anstecken mit Sprung kommt die Warnung noch einmal.
  - `g5b` dasselbe mit `off` → die Warnung trägt `--es gentle off`. Mit `on` → kein `trouble`, Status `limit`.
  - `g6` Schnellladegerät, 3,80 V, kein Eingang: ab der zweiten Messung `--es charger trouble`, nach fünf die Warnung mit `--es charger trouble`.
  - `g7` derselbe Sprung an einem einfachen Netzteil (`PD`, 5,2 V) → `limit` wie bisher, keine Warnung.
- [x] **Step 2:** Am Handy in der Nachbildung: `sh akkuanzeige_test.sh sanft1 sanft2 sanft3 sanft4`. Expected: FAIL in jeder Gruppe.
- [x] **Step 3:** Umsetzen. Reihenfolge in der Messrunde: Einstellungen, `gentle_step`, Schnellladegerät, Ladegrenze (nicht bei Alarm), Zähler ohne Strom, Sprung, `CHARGER`, Status, Warnungen. Ein Weckruf durch `zustand` meldet sofort, wenn die App den Zustand noch nicht kennt.
- [x] **Step 4:** Dieselben Gruppen → PASS, dann alle Reihen.
- [x] **Step 5:** Absichtlich kaputte Fassungen, jede muss auffallen.
- [x] **Step 6:** Commit.

### Task 3: App

**Files:** Create `Gentle.kt`, `GentleTest.kt`; Modify `Settings.kt`, `Update.kt`, `UpdateReceiver.kt`, `Notifier.kt`, `SettingsActivity.kt`, `res/layout/activity_settings.xml`, `res/values*/strings.xml`; Test `SettingsTest.kt`, `UpdateTest.kt`, `StringsTest.kt`

**Interfaces:**
- `Settings.gentleEnabled: Boolean = true`, letzte Zeile `gentle_enabled=…` in `toConf`.
- `enum class GentleState { START, ON, OFF, ENDING, ROM, CRASH, SILENT, ALARM, STOPPED }`, `parseGentleState(code: String?): GentleState?`, `GentleStateStore` (Datei `gentle.state`).
- `enum class GentleLine { ACTIVE, OFF, ENDING, CHECKING, WAITING, ROM, CRASH, SILENT, ALARM, STOPPED, NO_ANSWER }` mit `problem: Boolean` und `text(): Int`; `gentleLine(wanted: Boolean, state: GentleState, late: Boolean): GentleLine`.
- `enum class Charger { NORMAL, GENTLE, TROUBLE, ALARM }`; `Update.Status` und `Update.Warn` bekommen `charger`, `Warn` zusätzlich `gentleOff: Boolean`.

- [x] **Step 1: Tests**
  - `GentleTest`: jede Kennung, unbekannt und fehlend → `null`; Tabelle für `gentleLine` (alle Zustände mal Wunsch mal `late`); `problem` nur bei `ROM`, `CRASH`, `SILENT`, `ALARM`, `STOPPED`, `NO_ANSWER`.
  - `SettingsTest`: Standard, Hin- und Rückweg, fehlender Schlüssel aus Version 10 → an.
  - `UpdateTest`: Status und Warnung mit und ohne die neuen Angaben, unbekannter Wert → `NORMAL`.
  - `StringsTest`: `gentle` in der Liste der Schalter; der Abschnitt ist im Layout anfangs ausgeblendet.
- [x] **Step 2:** Übersetzen und testen. Expected: FAIL, weil die neuen Namen fehlen.
- [x] **Step 3:** Umsetzen, Texte in drei Sprachen.
- [x] **Step 4:** Übersetzen und testen. Expected: alle Tests grün.
- [x] **Step 5:** Commit.

### Task 4: Texte, Gerätetest, Version

**Files:** Modify `README.md`, `README.zh-CN.md`, `CHANGELOG.md`, `module/module.prop`, `tests/app_test.sh`

- [x] README (en, de, zh): Funktionsliste, Tabelle der Einstellungen, eigener Abschnitt mit der Schnittstelle, Beispiel fürs Protokoll, Hilfe zu „Charging not working“, Rückkehr zu Version 10.
- [x] CHANGELOG `[11]`, `module.prop` 11.
- [x] `app_test.sh`: Statustexte `gentle`, `trouble` und `alarm`, Warnung mit `trouble`, Abschnitt in den Einstellungen mit und ohne Zustand.
- [x] Commit.

### Task 5: Abschluss

- [x] Hilfsskript mit Schalter und Zustand, mit eigenen Tests (liegt nicht in diesem Repo), dazu ein gemeinsamer Lauf mit der neuen Anzeige.
- [x] Alle Reihen auf dem Mac (dash, bash) und am Handy in der Nachbildung, ShellCheck, `scripts/check-personal-data.sh`.
- [x] Unabhängige Durchsicht; Befunde testgetrieben beheben.
- [x] Nach Rückfrage: hochladen, CI baut die App, installieren, Schalter am Mac prüfen (30.12.: bestanden, die Ladesoftware bestätigt „aus“ und „ein“).
- [x] `app_test.sh` mit der echten App (30.12.: alle 89 Prüfungen bestanden, der Teil mit den Einstellungen erst im zweiten Lauf).
- [x] Laden am Schnellladegerät bis zur Ladegrenze (30.12.: am 68-W-Netzteil von Motorola mit PPS von 80 auf 90 %, 2,9 A, die Ladegrenze hat dort von selbst angehalten). Nicht geprüft sind eine stundenlange Pause und ein Neustart mit gestecktem Schnellladegerät; beides betrifft nur das Hilfsskript, das nicht Teil dieses Moduls ist.
- [x] Nach Rückfrage: veröffentlichen, zuerst der Tag `v11`, dann `main` (31.12.2026).

## Abweichungen beim Bauen

- **`uninstall.sh` löscht `schalter`.** Sonst bliebe das ruhige Laden nach dem Entfernen des Moduls aus, und nichts könnte es wieder einschalten. Fehlt die Datei, gilt „an“.
- **Ein Sprung zählt nur, solange kein Strom fließt.** Lädt es danach doch, meldet der Status keine Störung. Nach zwei Messungen in Folge mit Ladestrom ist er vergessen.
- **`--es charger` und `--es gentle` stehen in jeder Warnung,** nicht nur in der zu fehlendem Strom.
- **Die Zeile in `charging.log` entsteht bei jedem Sprung,** egal was das Hilfsskript meldet.
- **Kommt das Hilfsskript erst später dazu,** startet die Anzeige ihre Beobachtung neu und meldet dann auch seine Zustände sofort.
- **Auch „Aus“ steht in der App in Rot.** So steht es im Entwurf („Was gegen ein Schnellladegerät spricht, steht in Rot“), im Plan fehlte es.
- **Ein gemeldeter Zustand gilt nur bis zum nächsten Start des Handys.** Die App merkt sich dazu, der wievielte Start es ist. Sonst stünde nach einem neuen ROM ohne Root weiter „Aktiv, passt zu diesem ROM“ da, weil niemand mehr etwas meldet.
- **Die Knöpfe der Rückfrage** heißen in den Texten jetzt `off_confirm` und `off_cancel`, weil zwei Schalter sie benutzen.
- **Zusätzliche Testgruppen `sanft5` bis `sanft10`.** Sechs der ersten 28 absichtlich kaputten Fassungen waren zuerst nicht aufgefallen. Die letzten drei Gruppen gehören zu den Durchsichten.
- **Warnungen lassen sich aufklappen.** Der Rat am Schnellladegerät ist jetzt länger als eine Zeile.

## Durchsichten

Zwei unabhängige Prüfer, kein Blocker. Jeder Punkt wurde nachgestellt, jede Korrektur hat einen Test, der vorher durchfiel. Behoben:

- **Störung an der Ladegrenze, obwohl es normal geladen hat:** Ein Sprung blieb bis zum Abstecken gemerkt.
- **Falscher Sprung nach langem Schlaf:** ohne Kabel gemessen, dann stundenlang am Schnellladegerät. Fließt in dieser Messung Strom, ist es keiner.
- **Aussetzer beim Lesen:** Fehlte die Art des Netzteils in einer Messung, galt es als abgesteckt, und danach kam eine zweite Warnung. Misslang die Messung selbst, konnte die Warnung „0,00 V“ zeigen.
- **„Aktiv“ ohne Modul:** Nach `stop.sh` oder einem Absturz blieb die Zeile stehen. Beim Öffnen der Einstellungen fragt die App jetzt nach, und ohne Antwort steht dort „Modul antwortet nicht“.
- **0 A blieben liegen,** wenn das Hilfsskript im Alarm stirbt und die Ladegrenze aus ist.
- **Der Rat in der Warnung** ließ das Ladegerät stecken. Läuft die Pumpe schon, führt Einschalten dort in den Alarm. Jetzt heißt es: abstecken, einschalten, wieder anstecken.
- **README:** Wann die Meldung endet und wo sie nicht kommt, stand nicht da.

Geblieben, mit Grund:

- Stirbt die Anzeige genau im Alarm, hebt sie oder ihr Wächter die 0 A für höchstens eine Sekunde auf, dann setzt das Hilfsskript sie wieder.
- Eine alte Anzeige mit neuem Hilfsskript und umgekehrt verhalten sich wie bisher. Nur die Meldungen fehlen.
