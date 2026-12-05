# Ladegrenze auf dem Stock-ROM, Erkennung und Hinweis (v8) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Die Ladegrenze funktioniert auch mit Motorolas Schaltern `restrict_chg`/`restrict_cur`, das Modul prüft, ob das Anhalten wirkt, und die App zeigt einen Hinweis, wenn die Grenze nicht geht.

**Architecture:**
- `akku_lib.sh` bekommt eine Schalter-Schicht mit zwei Varianten (`lineage`, `restrict`) und `none`. `akkuanzeige.sh`, `guard.sh`, `stop.sh` und `service.sh` benutzen nur noch diese Schicht.
- Die Wirkprüfung ist ein Zähler als reine Funktion. Das Skript meldet den Gerätezustand in jeder Statusmeldung (`--es limit …`) und schickt bei eingeschalteter, nicht funktionierender Grenze eine Meldung der neuen Art `notice`.
- Die App merkt sich den Gerätezustand, zeigt die Meldung und eine Zeile in den Einstellungen.

**Tech Stack:** POSIX-Shell (mksh/toybox, CI: busybox ash, dash, bash), Kotlin ohne AndroidX (Build nur in der CI), adb + su.

**Spec:** `docs/superpowers/specs/2026-12-05-ladegrenze-stock-rom-design.md`

## Global Constraints

- **Varianten:** `lineage` = `<Q>/charging_enabled` vorhanden; sonst `restrict` = `<Q>/restrict_chg` und `<Q>/restrict_cur` vorhanden; sonst `none`. `<Q>` ist `<sysroot>/class/qcom-battery`.
- **`restrict`:** angehalten genau bei `restrict_chg` = 1 und `restrict_cur` = 0. Freigeben: `restrict_chg` = 0, dann `restrict_cur` auf den gemerkten Wert, sonst `1000000`.
- **Zurückhaltung:** Bei `restrict` wird außerhalb der eingeschalteten Grenze nur geschrieben, wenn der Zustand „angehalten“ vorliegt.
- **Wirkprüfung:** Roh-Akkustrom ≤ −200 mA bei 2 Messungen in Folge, während das Skript angehalten hat. Der Durchlauf des Anhaltens zählt nicht. Ebenso 2 misslungene Anhalte-Versuche in Folge.
- **Protokoll:** Status zusätzlich `--es limit ok|unsupported|failed`. Hinweis: `--es kind notice --es reason limit_unsupported|limit_failed --ei pct <NPCT> --ei mv <NMV>`.
- **Ausgabezeilen:** `charge limit: charging did not stop, limit disabled` und `charge limit: switch cannot be set, limit disabled`; die bisherigen Zeilen bleiben wörtlich.
- **Texte:** wie in der Tabelle der Spec. Schlüssel: `notice_limit_unsupported_title`, `notice_limit_unsupported_text` (`%1$s` Uhrzeit), `notice_limit_failed_title`, `notice_limit_failed_text` (`%1$s` Uhrzeit), `settings_charge_limit_unsupported`, `settings_charge_limit_failed`.
- **Version:** `version=8`, `versionCode=8`, Tag `v8`.
- **Wie bisher:** Commits auf Englisch, Autor `philpav`, lokal zusammenführen. Erst den Tag pushen, dann `main`. Vor dem Veröffentlichen `check-personal-data.sh`.

## Review Focus

1. **Laden bleibt nie angehalten zurück:** Ende der Anzeige, `stop.sh`, Booten und der Wächter geben bei beiden Varianten frei. Getestet in Task 1 (`limit_reset`), Task 2 (`g9`) und Task 3 (`r3`, `c5`).
2. **Grenze aus, fremde Einschränkung** (`restrict_chg` = 1, `restrict_cur` = 500000): Das Skript ändert nichts. Getestet in Task 1 und `r2`.
3. **Lesefehler am Schalter** gilt nie als „frei“ (der Wächter läuft weiter). Getestet in Task 1 (`limit_enabled`) und `g8`.
4. **Entladen während des Anhaltens** (Akku stützt die Last, Strom positiv) löst die Wirkprüfung nicht aus. Getestet in Task 1 (`ineffective_count`) und durch die bestehenden Tests `c1`–`c7`, deren Akkustrom +300 mA ist.
5. **App v7 mit Modul v8:** `kind notice` wird ignoriert, `limit` wird ignoriert. Getestet in Task 4 (`unknownKind_isNull` bleibt, neue Art nur in v8).

---

### Task 1: Schalter-Schicht und Wirkprüfung in `akku_lib.sh`

**Files:** Modify `module/files/akku_lib.sh`; Test `tests/akku_test.sh`

**Interfaces (Produces):**
- `limit_backend <Q>` → `lineage|restrict|none`
- `limit_paused <variante> <Q>` → Exit 0 nur, wenn angehalten
- `limit_enabled <variante> <Q>` → Exit 0 nur bei lesbar freiem Laden
- `limit_pause <variante> <Q>` → Exit 0 nur, wenn danach angehalten
- `limit_release <variante> <Q> [restrict_cur µA]` → Exit 0 nur, wenn danach frei
- `limit_reset <variante> <Q> [restrict_cur µA]` → `lineage`: schreibt immer 1; `restrict`: gibt nur frei, wenn angehalten; `none`: Exit 0
- `restrict_cur_prev <Q>` → Wert von `restrict_cur`, wenn Zahl > 0, sonst `1000000`
- `ineffective_count <bisher> <akkustrom mA, negativ = lädt>` → Zähler
- `limit_state <variante> <fehlgeschlagen 0|1>` → `ok|unsupported|failed`

- [x] Tests für alle neun Funktionen in `tests/akku_test.sh` (Ordner mit Dateien als Schalter), inklusive: `restrict` mit fremder Einschränkung bleibt bei `limit_reset` unberührt; Lesefehler bei `limit_enabled`; `ineffective_count 1 -201` = 2, `… 1 -200` = 0, `… 1 300` = 0.
- [x] `AKKU_DIR=module/files dash tests/akku_test.sh` schlägt fehl (Funktionen fehlen).
- [x] Funktionen schreiben. Tests grün unter dash und, wenn vorhanden, bash.
- [x] Commit `feat(module): charging switch layer with stock restrict_chg/restrict_cur`.

### Task 2: Wächter mit Varianten

**Files:** Modify `module/files/guard.sh`; Test `tests/guard_test.sh`

**Interfaces:** Aufruf `guard.sh <variante> <Q> <pid-datei> [restrict_cur µA]`.

- [x] `tests/guard_test.sh` auf den neuen Aufruf umstellen (Schalter `"$T/qb/charging_enabled"`), dazu `g9`: `restrict`, Anzeige läuft nicht → `restrict_chg` = 0 und `restrict_cur` = übergebener Wert; `g10`: `restrict` frei → Wächter endet sofort.
- [x] Test schlägt fehl, dann `guard.sh` umstellen, dann grün.
- [x] Commit `feat(module): guard supports both switch variants`.

### Task 3: Anzeige, `stop.sh`, `service.sh`, `customize.sh`

**Files:** Modify `module/files/akkuanzeige.sh`, `module/files/stop.sh`, `module/service.sh`, `module/customize.sh`; Test `tests/akkuanzeige_test.sh`, `tests/check_customize.sh`

**Interfaces:** nutzt Task 1 und 2. `measure` setzt zusätzlich `ICHG_MA` (mit Vorzeichen).

- [x] Gerätetests ergänzen: `r1` (restrict: anhalten, weiterladen, Werte der Schalter), `r2` (Grenze aus, fremde Einschränkung unberührt), `r3` (Start gibt übrig gebliebenes Anhalten frei), `w1` (Akkustrom −2 A bleibt → freigegeben, Ausgabezeile, `notice limit_failed`, `--es limit failed`, kein erneutes Anhalten), `w2` (Schalter nicht setzbar → `limit_failed`), `u1` (kein Schalter, Grenze an → genau ein `notice limit_unsupported`, `--es limit unsupported`), `u2` (kein Schalter, Grenze aus → kein Hinweis), `n` zusätzlich `--es limit ok`. `stopguards` an den neuen Wächter-Aufruf anpassen.
- [x] `tests/check_customize.sh`: Installationsausgabe nennt die gefundene Variante oder „not available“.
- [x] Skripte umstellen. `charge_diag` meldet `switch=` je Variante.
- [x] Mac: `akku_test.sh`, `guard_test.sh`, `check_customize.sh`, `check_meta.sh` grün. Handy: `sh scripts/device-test.sh` grün.
- [x] Commit `feat(module): charge limit on stock kernels, self-check and notice`.

### Task 4: App

**Files:** Modify `Update.kt`, `UpdateReceiver.kt`, `Notifier.kt`, `Settings.kt`, `SettingsActivity.kt`, `res/layout/activity_settings.xml`, drei `strings.xml`; Test `UpdateTest.kt`, `tests/app_test.sh`

**Interfaces (Produces):**
- `enum class LimitState { OK, UNSUPPORTED, FAILED }`, `fun parseLimitState(limit: String?): LimitState?`
- `enum class NoticeReason { LIMIT_UNSUPPORTED, LIMIT_FAILED }`, `Update.Notice(reason, pct, mv)`; `parseUpdate("notice", …)` liefert bei unbekanntem Grund `null`
- `object LimitStateStore { fun read(ctx): LimitState?; fun write(ctx, state: LimitState?) }`, Datei `limit.state` im gerätegeschützten Speicher
- Layout-ID `charge_limit_hint`

- [x] `UpdateTest.kt`: `notice_limitUnsupported`, `notice_limitFailed`, `notice_unknownReason_isNull`, `limitState_parse`, `iconText` für `Notice`.
- [x] `tests/app_test.sh`: `h1`/`h2` Hinweistexte (en), `h3` Datei `limit.state` nach einem Status mit `--es limit unsupported`, `h4` Status ohne `limit` löscht sie.
- [x] App-Code und Texte. Build und Unit-Tests in der CI.
- [x] Commit `feat(app): charge limit notice and settings hint`.

### Task 5: Doku, Version 8, Test beim Laden, Release

- [x] README (en, zh-CN, Kurzfassung), CHANGELOG `[8]`, `module.prop`, `update.json`.
- [x] Test am Gerät beim Laden auf dem Stock-ROM: Anhalten stoppt den Ladestrom, Freigeben lässt ihn wieder fließen. Ergebnis in den CHANGELOG.
- [ ] Nach dem Ja des Nutzers: `check-personal-data.sh`, Tag `v8` pushen, dann `main`.

## Stand 05.12.2026, 00:35

- Task 1 bis 4 sind erledigt. Mac: `akku_test.sh` 137, `guard_test.sh` 17, `check_customize.sh` 10, `check_meta.sh` 9. Handy (Stock-ROM): `akku_test.sh` 137, `guard_test.sh` 17, `akkuanzeige_test.sh` 63, `check_stop.sh` 2, `check_module.sh`. CI auf dem Zweig `feat/stock-charge-limit` grün, einschließlich der App.
- Die App v8 aus der CI ist auf dem Handy installiert. Ohne Ton geprüft: `limit.state` folgt dem Status, die Einstellungen zeigen beide Hinweise und bei `ok` keinen.
- Offen: `tests/app_test.sh` am Handy (spielt Warntöne, deshalb nachts nicht gelaufen), der Test beim Laden auf dem Stock-ROM (der Akku war voll) und das Release.
- Nachtrag 00:44: Der komplette Gerätetest lief durch, auch `tests/app_test.sh` (40).
- Nachtrag 00:52: Test beim Laden auf dem Stock-ROM (inzwischen mit WildKernel r23, der Ladetreiber ist weiter der von Motorola). Anhalten wirkt: Der Strom in den Akku fiel innerhalb von 2 Sekunden von 2,0 A auf 0, das Handy lief über USB weiter, Status „Not charging“. Das Wiederanlaufen ließ sich nicht zeigen, weil der Ladechip bei 4,39 V von sich aus verweigert („Over voltage“). Es fehlt noch ein Durchlauf bei etwa 4,2 V.
- Nachtrag 01:47: Modul v8 aus dem Zweig auf dem Handy installiert (`ksud module install`), die laufenden Skripte auf v8 getauscht. Der Installer meldet „Charge limit: stock charging switches found“. Ladegrenze aus, `limit.state` = `ok`. Eine unabhängige Prüfung des Zweigs läuft.
- Warum das Wiederanlaufen um 00:52 nicht zu sehen war: Der Ladechip arbeitet mit FV = 4400 mV (`mmi_configure_charger`). Bei einer Ruhespannung um 4,39 V gilt der Akku nach einer Unterbrechung als voll („Over voltage“) und das Laden beginnt erst wieder, wenn die Spannung deutlich gesunken ist. Der Test braucht deshalb einen Akku um 80 % (etwa 4,18 V).
- Nachtrag 05.12., 16:57: **Wiederanlaufen bestanden.** Grenze ≈80 %: Anhalten bei 4,18 V um 16:43 (2,5 A → 0). Kabel ab und wieder an: 2,5 A. Erneut angehalten bei 4,19 V um 16:52. Umgestellt auf ≈90 % bei steckendem Kabel: um 16:57 freigegeben, 3 s später 2,5 A. Messreihe im Arbeitsordner unter `Akkutausch-2026-11-28/messprotokoll/2026-12-05_ladegrenze-v8_*`.
- Review-Befunde 2–5, 7, 8 und 10 behoben (Commit `a4c67e2`), 6 durch genauere Doku, 9 (Hinweis nur bis zum nächsten Status sichtbar) bleibt bekannt; die Zeile in den Einstellungen bleibt stehen.
- Testläufe w2 und w3 schreiben jetzt in eine eigene `charging.test.log` statt in die echte.

