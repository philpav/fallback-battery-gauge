# Warnung „kein Ladestrom“ (v7) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Das Modul erkennt „Kabel steckt, aber kein Ladestrom“, warnt mit „Kabel neu anstecken“ und schreibt Diagnosewerte in `charging.log`.

**Architecture:**
- Ein Zähler im Skript (`noinput_count`, reine Funktion in `akku_lib.sh`) zählt Messungen ohne Eingangsstrom.
- Beim 5. Treffer und danach alle 30 Treffer sendet `akkuanzeige.sh` eine Warnung `reason no_input` und hängt eine Diagnosezeile an `charging.log` an. Endet der Zustand, folgt eine Abschlusszeile.
- Die App bekommt `Reason.NO_INPUT` und die Texte in drei Sprachen.

**Tech Stack:** POSIX-Shell (mksh/toybox, CI: busybox ash, dash, bash), Kotlin ohne AndroidX (Build nur in der CI), adb + su.

**Spec:** `docs/superpowers/specs/2026-12-01-kein-ladestrom-design.md`

## Global Constraints

- **Schwellen:** Kabel (`ONLINE=1`), `IIN_MA < 50`, `PAUSED=0` (Ladegrenze hat nicht angehalten). Ab 5 Messungen in Folge, Fehlmessungen lassen den Zähler stehen.
- **Warnung:** `--es kind warn --es reason no_input --ei pct <PCT> --ei mv <AVG>`. Sie kommt bei Zählerstand 5, 35, 65 und so weiter, also wenn `(n - 5) % 30 == 0`.
- **Diagnosezeile:** `<YYYY-MM-DD HH:MM:SS> no input: usb_type=<usb/type> real_type=<qcom-battery/usb_real_type> usb_mv=<usb/voltage_now/1000> icl_ma=<usb/input_current_limit/1000> moisture=<qcom-battery/moisture_detection_status> health=<battery/health> status=<battery/status> switch=<charging_enabled> ocv=<OCV>`. Fehlende Werte werden als `?` geschrieben.
- **Abschlusszeile:** `<Zeit> no input ended after <n> readings: current flows again`, beziehungsweise `…: cable unplugged`.
- **Texte:**
  - de: „Laden funktioniert nicht: Kabel neu anstecken“ / „Kabel erkannt, aber es fließt kein Strom · %1$s · %2$s“
  - en: „Charging not working: re-plug the cable“ / „Cable detected, but no current flows · %1$s · %2$s“
  - zh: „未在充电：请重新插拔充电线“ / „已检测到充电线，但没有电流 · %1$s · %2$s“
- **Version:** `version=7`, `versionCode=7`, Tag `v7`.
- **Wie bisher:**
  - Commits auf Englisch, Autor `philpav`, lokal zusammenführen.
  - Erst den Tag pushen, dann `main`.
  - Vor dem Release `check-personal-data.sh` laufen lassen.

## Review Focus

1. **Anhalten durch die Ladegrenze** (Eingang 0,1–0,3 A, einzeln auch −15 mA) darf nie warnen. Getestet in Task 1 (`noinput_count` mit `paused=1`) und im Gerätetest `q3`.
2. **Einzelne Einbrüche auf 0** setzen den Zähler zurück, statt eine Warnung auszulösen. Getestet in Task 1 (Unit) und `q2`.
3. **Voll geladen ohne Ladegrenze:** Das Handy zieht für sich selbst noch ≥ 100 mA, das darf nicht zählen. Getestet in Task 1 (`noinput_count 0 1 120 0` ergibt 0).
4. **Eine Fehlmessung** lässt den Zähler stehen, die Funktion wird dann nicht aufgerufen. Abgedeckt durch den Code-Schritt in Task 1.
5. **`charging.log` wächst nur pro Vorfall,** nicht pro Messung. Getestet in `q1`: genau eine Diagnosezeile bei 6 Messungen.

---

### Task 1: Skript – Erkennung, Warnung, Diagnose

**Files:**
- Modify: `module/files/akku_lib.sh`, `module/files/akkuanzeige.sh`
- Test: `tests/akku_test.sh`, `tests/akkuanzeige_test.sh`

**Interfaces:**
- Produces:
  - `noinput_count <bisher> <online 0|1> <iin_ma> <angehalten 0|1>` ergibt `bisher+1`, wenn `online=1`, `iin < 50` und `angehalten=0`, sonst `0`.
  - `charge_diag` gibt die Diagnosezeile ohne Zeitstempel aus und liest über `$PS`, `$SYS` und `$NODE`, ist also mit `--sysroot` fälschbar.
  - Die Datei ist `$DIR/charging.log`, überschreibbar mit `CHARGING_LOG`.

- [ ] **Step 1: Tests schreiben.**
  - `akku_test.sh`, Werte jeweils als `noinput_count <bisher> <online> <iin> <angehalten>` → Ergebnis:
    - `0 1 -17 0` → 1
    - `4 1 -17 0` → 5
    - `4 1 49 0` → 5
    - `4 1 50 0` → 0
    - `4 1 120 0` → 0
    - `4 0 -17 0` → 0
    - `4 1 -17 1` → 0
  - `akkuanzeige_test.sh`:
    - `q1`: online, `Charging`, iin −17000 µA, 4,00 V, `INTERVAL=1`, 7 Durchläufe (`timeout 8`). `calls` enthält genau einmal `--es reason no_input`. `charging.log` enthält genau eine Zeile mit `no input: usb_type=` und `moisture=`.
    - `q2`: wie `q1`, aber nach 3 Durchläufen auf iin 2000000 µA umschalten. Kein `no_input`, und keine Abschlusszeile, weil die Schwelle nie erreicht wurde.
    - `q3`: Ladegrenze an (4300), 4,35 V, iin −17000 µA, online. Das Skript hält an. Kein `no_input` in `calls`.
    - `q4`: wie `q1`, danach `usb/online` auf 0. `charging.log` enthält `ended after` und `cable unplugged`.
- [ ] **Step 2:** `AKKU_DIR=module/files dash tests/akku_test.sh` muss scheitern (`noinput_count: not found`).
- [ ] **Step 3: Umsetzen.**
  - In der Schleife nach der Ladegrenzen-Logik: `NIC=$(noinput_count $NIC $ONLINE $IIN_MA $PAUSED)`, nur bei `OK=1`.
  - Bei `NIC ≥ 5` und `(NIC-5) % 30 == 0`: `warn no_input "$PCT" "$AVG"`. Nur bei `NIC == 5` zusätzlich die Diagnosezeile anhängen.
  - Fällt `NIC` von ≥ 5 auf 0, die Abschlusszeile anhängen: `cable unplugged`, wenn `ONLINE != 1`, sonst `current flows again`.
- [ ] **Step 4:** `for s in dash bash; do AKKU_DIR=module/files $s tests/akku_test.sh; done` muss PASS ergeben.
- [ ] **Step 5:** Committen (`feat(module): warn when the cable is connected but no current flows`).

### Task 2: App – `Reason.NO_INPUT`

**Files:** Modify `Update.kt`, `Notifier.kt`, `res/values*/strings.xml` (3), Test `UpdateTest.kt`

**Interfaces:**
- Produces: `Reason.NO_INPUT`. `parseUpdate(... reason = "no_input")` ergibt `Update.Warn(Reason.NO_INPUT, …)`.
- Ressourcen: `warn_no_input_title`, `warn_no_input_text` (`%1$s` Spannung, `%2$s` Uhrzeit), Texte laut Global Constraints.

- [ ] **Step 1: Test schreiben:** `warn_noInput`: `parseUpdate("warn", 18, 3700, null, "no_input", null, null) == Update.Warn(Reason.NO_INPUT, 18, 3700)`.
- [ ] **Step 2:** Pushen. Expected: Die CI scheitert (`Unresolved reference: NO_INPUT`).
- [ ] **Step 3:** Enum, Auslesen von `no_input`, die Ausgabe im `Notifier` (Kanal `warnings`) und die Texte umsetzen.
- [ ] **Step 4:** Pushen. Expected: CI grün, `StringsTest` grün.
- [ ] **Step 5:** Committen (`feat(app): no-input-current warning`).

### Task 3: Version 7 und Doku

**Files:** `module/module.prop`, `update.json`, `README.md`, `README.zh-CN.md`, `CHANGELOG.md`

- [ ] **Step 1:** In `module.prop` und `update.json` überall 6 → 7 ändern.

  Run: `sh tests/check_meta.sh`

  Expected: PASS.
- [ ] **Step 2: README anpassen.**
  - „What it does“, Punkt Warnings: neu „Charging not working: re-plug the cable“ nach 5 Minuten ohne Eingangsstrom.
  - Troubleshooting: Neuer Eintrag zu dieser Warnung, mit dem Hinweis auf `charging.log`. `charging.log` kommt auch in die Befehlsliste.
  - Die zwei zurückgestellten Doku-Kleinigkeiten:
    - den zu absoluten Satz zur Ladesteuerung abschwächen;
    - im chinesischen README den Hinweis auf kabelloses Laden ergänzen.
  - Das chinesische README entsprechend ändern.
- [ ] **Step 3: `CHANGELOG.md`:** Eintrag `[7] - 2026-12-01`.
  - Added: die Warnung und `charging.log`.
  - Compatibility: App v6 zeigt `no_input` als „almost empty“; App und Modul zusammen aktualisieren.
- [ ] **Step 4:** Committen (`docs: no-input warning, version 7`).

### Task 4: Gerät, Release

- [ ] **Step 1:** In `tests/app_test.sh` einen Fall ergänzen: `en`, `wn no_input 18 3700`. Erwartet wird `Charging not working: re-plug the cable` als ID 1 im Kanal `warnings`.
- [ ] **Step 2:** `sh scripts/device-test.sh` gegen App v6. Expected: FAIL nur im neuen App-Fall, `q1`–`q4` grün.
- [ ] **Step 3:** `sh scripts/install-app.sh && sh scripts/device-test.sh`. Expected: `ALL PASS`. Danach committen (`test: device test for the no-input warning`) und pushen; CI grün.
- [ ] **Step 4:** Unabhängige Prüfung des ganzen Branches. Wichtige Befunde mit Test vorab beheben.
- [ ] **Step 5: Release.**
  - `check-personal-data.sh` muss OK ergeben.
  - `git checkout main && git merge --ff-only feat/v7 && git tag -a v7 -m "v7: warn when the cable is connected but no current flows"`.
  - `git push origin v7`, den Release-Lauf abwarten (Zip, APK, `SHA256SUMS`), dann `git push origin main`.
- [ ] **Step 6: Aufs Handy.** `sh scripts/install-device.sh <release-apk>` (Modul greift beim nächsten Neustart, die Live-Skripte hat `device-test.sh` schon aktualisiert). Danach `CLAUDE.md` im Projektordner nachziehen und deutsch committen.
