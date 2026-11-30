# Veröffentlichung, Mehrsprachigkeit und Einstellungen (v6) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** v6 bringt:
- drei Sprachen (de, en, zh-CN);
- eine einzige Benachrichtigung, damit die Zahl nicht mehr verschwindet;
- früheres Herunterfahren unter Last;
- einen Einstellungsbildschirm mit Ladegrenze, abschaltbarem Herunterfahren und Sprachwahl.

Danach wird das Repo mit bereinigtem Verlauf (nur „philpav“) als neues Repo veröffentlicht.

**Architecture:**
- Das Root-Skript bleibt das Gehirn: Messung, Schätzung, Warnungen, Herunterfahren, Ladegrenze.
- Es schickt der App Zahlen und Kennungen (Protokoll 2). Die Einstellungen liest es aus einer Datei, die die App schreibt.
- Die App macht aus den Zahlen und Kennungen Texte aus Android-Ressourcen. Sie zeigt immer nur eine Benachrichtigung und hat einen Einstellungsbildschirm.
- Ein Wächterprozess setzt das Laden wieder frei, falls das Skript stirbt, während es angehalten hat.

**Tech Stack:** POSIX-Shell (mksh/toybox auf dem Handy; busybox ash, dash und bash in der CI), Kotlin ohne AndroidX, AGP 9.5.3, JDK 21 nur in GitHub Actions, JUnit 4.13.2, `gh`, `git filter-branch`, adb + su.

**Spec:** `docs/superpowers/specs/2026-11-30-veroeffentlichung-mehrsprachig-design.md`, inklusive des Abschnitts „Nachtrag“

## Global Constraints

- **Unverändert:**
  - Modulkennung `akkuanzeige`, Live-Verzeichnis `/data/local/tmp/akkuanzeige/`.
  - Paket `io.github.philpav.fallbackbatterygauge`, Receiver `.UpdateReceiver`, Action `…UPDATE`, Berechtigung `…permission.UPDATE` (`signature`).
  - Kanal-IDs `status_v2` und `warnings`.
  - `log.csv` (Spalten und Inhalt).
- **Benachrichtigung:** nur noch ID 1, für Status und Warnung.
  - Status im Kanal `status_v2`, Warnung im Kanal `warnings`.
  - Zeitlimit 90 min. Das Symbol zeigt immer die Zahl, `?` bei einer Fehlmessung.
  - `cancel` entfernt ID 1 und ID 2.
- **Version:** `version=6`, `versionCode=6`, Tag `v6`, Zip `fallback-battery-gauge-v6.zip`.
- **Protokoll 2:**
  - Präfix: `am broadcast -f 0x20 -n <pkg>/.UpdateReceiver -a <pkg>.UPDATE`.
  - Status: `--es kind status --ei pct <N> --ei mv <N> --es cable none|charging|idle|limit`.
  - Fehlmessung: `--ei pct -1 --ei mv -1 --es cable none`.
  - Warnung: `--es kind warn --es reason low|empty|empty_noshutdown --ei pct <N> --ei mv <N>`.
  - Abbrechen: `--es kind cancel`.
- **Einstellungen:**
  - Datei `/data/user_de/0/io.github.philpav.fallbackbatterygauge/files/settings.conf`; im Skript überschreibbar mit `AKKU_SETTINGS`.
  - Zeilen `charge_limit_enabled=0|1`, `charge_limit_mv=<mV>`, `shutdown_enabled=0|1`, `shutdown_mv=<mV>`.
  - Standard: `0`, `4300`, `1`, `3400`.
  - Gültige Bereiche im Skript: Grenze 4000–4400, Abschaltung 3200–3600.
  - Auswahl in der App: Grenze 4180/4240/4300/4385 (≈ 80/85/90/95 %), Abschaltung 3300/3350/3400/3450/3500.
- **Ladeschalter:** `<sysroot>/class/qcom-battery/charging_enabled`, wobei `1` laden heißt und `0` anhalten.
  - Anhalten bei OCV ≥ Grenze, Weiterladen bei OCV ≤ Grenze − 100.
  - Immer `1` bei: Kabel ab, OCV < 3700, Ladegrenze aus, Fehlmessung, Skriptstart, Skriptende (trap), `stop.sh`, `service.sh`.
  - Wächter `guard.sh`: Heartbeat älter als 180 s ergibt `1`.
- **Herunterfahren:**
  - Zählt die ungeglättete OCV ≤ Abschaltgrenze, ohne Laden: 1. Durchlauf Warnung, 2. Durchlauf in Folge `svc power shutdown`.
  - Bei ausgeschaltetem Herunterfahren stattdessen die Warnung `empty_noshutdown`, einmal und dann alle 10 Durchläufe.
- **Texte:** genau laut Spec-Tabellen. Ordner `values/` (Englisch, Grundsprache), `values-de/`, `values-zh-rCN/`.
- **Identität:**
  - Jeder Commit und Tag trägt `philpav <1005481+philpav@users.noreply.github.com>`.
  - Nie über die GitHub-Website zusammenführen.
  - Den vollen Namen oder die private Mail-Adresse nie in eine Datei schreiben. Suchmuster nur über die Umgebungsvariable `PERSONAL_PATTERN`.
- **Signaturschlüssel:** nie lesen, ausgeben oder kopieren. Die Secrets setzt der Nutzer.
- **Handy:**
  - Kein Neustart, kein Moduswechsel.
  - Änderungen nur über `scripts/device-test.sh`, `scripts/install-app.sh` und `scripts/install-device.sh`.
  - Der Ladeschalter wird außerhalb der Tests nie auf `0` gelassen.
- **Nur mit ausdrücklichem OK des Nutzers im Moment der Aktion:** altes Repo umbenennen und archivieren, öffentlich schalten.
- **App:** minSdk 33, kein `INTERNET`, kein AndroidX, `allowBackup="false"`.
- **Shell:** POSIX-kompatibel (mksh, busybox ash, dash, bash), ShellCheck `--severity=warning` sauber.
- **Commits:** Englisch, Conventional Commits, mit der Zeile `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Laden bleibt blockiert,** nachdem das Skript hart beendet wurde. Der Wächter setzt den Schalter spätestens nach 180 s Funkstille zurück. Getestet in Task 3 (`g1`, `g2`).
2. **Die Zahl verschwindet wieder.** Nach Warnung und Status gibt es genau eine Benachrichtigung, und `AUTOGROUP_SUMMARY` taucht nicht auf. Getestet in Task 7 (`n1`, `n2`).
3. **Kaputte oder fremde `settings.conf`:** Ungültiges gilt als Standard, nie als „Herunterfahren aus“. Getestet in Task 3 (`settings_get` mit Müll, leerer Datei, `shutdown_enabled=2`).
4. **Vor dem ersten Entsperren** kann das Lesen der App-Sprache scheitern. Dann gilt die Handysprache, kein Absturz. Getestet in Task 5 (`appLocaleOrNull_throwing_isNull`).
5. **`update.json` auf `main` zeigt auf ein Release, das es noch nicht gibt.** Deshalb erst den Tag pushen, dann `main` (Task 9).

---

### Task 1: Bereinigter Verlauf und neues Repo

**Files:**
- Create: `scripts/check-personal-data.sh`
- Rewrite (alle Commits): `LICENSE`, `module/module.prop` (`author=`)

**Interfaces:**
- Produces: `PERSONAL_PATTERN='<ERE>' sh scripts/check-personal-data.sh [--releases] [rev...]`
  - Standard-Revisionen: `--branches --tags`.
  - Ohne `PERSONAL_PATTERN` Exit 2. Sauber: Exit 0 und `OK`. Sonst Exit 1 und je Fund `HIT <wo>: <was>`.
  - Prüft:
    1. Autor und Committer sind genau `philpav` / Noreply-Adresse.
    2. Tagger ebenso.
    3. Commit- und Tag-Nachrichten gegen das Muster.
    4. Dateiinhalte aller Commits (`git grep -I -i -E`).
    5. Mit `--releases` die Release-Texte über `gh`.

- [ ] **Step 1:** Der Nutzer schaltet in GitHub unter Settings → Emails „Keep my email addresses private“ und „Block command line pushes that expose my email“ ein. Weiter erst nach seiner Bestätigung.
- [ ] **Step 2: Sicherung.** `git bundle create "../fallback-battery-gauge-vor-umschreiben.bundle" --all`

  Expected: Die Datei liegt im Projektordner. Dort ist sie nicht versioniert, weil die `.gitignore` dort mit einer Freigabeliste arbeitet.
- [ ] **Step 3:** `scripts/check-personal-data.sh` schreiben (Interface oben).
- [ ] **Step 4: Gegen den alten Verlauf laufen lassen.** `PERSONAL_PATTERN` nur in der Shell setzen: Vor- und Nachname aus `git log --format=%an` des alten Verlaufs plus die private Mail-Domain, mit `|` verbunden.

  Expected: Exit 1 mit Funden in `LICENSE`, `module.prop`, beim Autor eines Commits und bei den Taggern von v4/v5.
- [ ] **Step 5: Verlauf umschreiben.**

  ```sh
  N=philpav; E=1005481+philpav@users.noreply.github.com
  FILTER_BRANCH_SQUELCH_WARNING=1 git filter-branch -f \
    --env-filter "export GIT_AUTHOR_NAME=$N GIT_AUTHOR_EMAIL=$E GIT_COMMITTER_NAME=$N GIT_COMMITTER_EMAIL=$E" \
    --tree-filter 'perl -pi -e "s/^Copyright \(c\) 2026 .*/Copyright (c) 2026 philpav/" LICENSE; perl -pi -e "s/^author=.*/author=philpav/" module/module.prop' \
    -- main
  ```
- [ ] **Step 6: Tags v4 und v5 neu anlegen.**
  - Die alten Nachrichten übernehmen: „v4: discharge-test voltage table, clean shutdown at 3.40 V“ und „v5: status bar app replaces Termux“.
  - Den neuen Ziel-Commit jeweils über den Betreff finden.
  - Dann `git tag -f -a`.
  - Danach `git for-each-ref refs/original --format='%(refname)' | xargs -n1 git update-ref -d`.
- [ ] **Step 7: Committen und prüfen.** `chore: add personal data check` committen.

  Run: `PERSONAL_PATTERN=… sh scripts/check-personal-data.sh main --tags && AKKU_DIR=module/files dash tests/akku_test.sh`

  Expected: `OK` und `PASS …`.
- [ ] **Step 8: Altes Repo umbenennen und archivieren.** Nur nach ausdrücklichem OK.

  Run: `gh repo rename fallback-battery-gauge-old -R philpav/fallback-battery-gauge --yes && gh repo archive philpav/fallback-battery-gauge-old --yes`

  Expected: Das alte Repo ist archiviert und `PRIVATE`.
- [ ] **Step 9: Neues privates Repo anlegen, nur `main` pushen.**

  ```sh
  gh repo create philpav/fallback-battery-gauge --private --disable-wiki --description "KernelSU module + app: estimates the battery level from the real PMIC voltage when an aftermarket battery's fuel gauge cannot be read, and shuts down cleanly when empty"
  gh repo edit philpav/fallback-battery-gauge --add-topic kernelsu,android,battery,motorola,rtwo,aftermarket-battery
  git fetch --prune origin
  git push -u origin main
  ```

  Expected: CI grün, mit unsignierter App.
  - Lehnt GitHub `.github/workflows/` ab, führt der Nutzer `gh auth refresh -h github.com -s workflow` aus.
- [ ] **Step 10: Secrets.** Der Nutzer führt aus (mit `!`):

  ```sh
  base64 -i "../Signaturschluessel/fallback-battery-gauge-release.p12" | gh secret set SIGNING_KEYSTORE_BASE64 -R philpav/fallback-battery-gauge
  security find-generic-password -s "fallback-battery-gauge release key" -w | gh secret set SIGNING_PASSWORD -R philpav/fallback-battery-gauge
  ```

  Expected: `gh secret list` zeigt beide.
- [ ] **Step 11:** `git push origin v4 v5`.

  Expected: Releases v4 (Zip) und v5 (Zip, APK, SHA256SUMS). Der SHA-256 des Zertifikats im Log ist derselbe wie im README.

### Task 2: Skript – Protokoll 2, englische Meldungen, früheres Herunterfahren

**Files:**
- Modify: `module/files/akku_lib.sh`, `akkuanzeige.sh`, `start.sh`, `stop.sh`
- Test: `tests/akku_test.sh`, `tests/akkuanzeige_test.sh`, `tests/check_module.sh`

**Interfaces:**
- Produces:
  - `cable_state <online> <status> <iin_ma>` gibt `none|charging|idle` aus.
  - `fmt_volt <mv>` gibt `4.02 V` aus.
  - `low_count <vorher> <ocv_mv> <laden 0|1> <grenze_mv>` gibt `0` aus, wenn geladen wird oder OCV > Grenze, sonst `vorher+1`.
  - `verdict` und `shutdown_due` entfallen.
- Konsolentexte, genau so:
  - `start.sh`: `already running`, `started (PID <n>)`, `start failed`.
  - `stop.sh`: `stopped`, `not running`.
  - `akkuanzeige.sh`:
    - `already running`;
    - `app io.github.philpav.fallbackbatterygauge missing: no notifications (vibration and shutdown still work)`;
    - `battery empty: shutting down`;
    - `battery readable again: display stopped`.
  - `--once`: eine Zeile, `approx. <pct> % · <fmt_volt> · <cable>` oder `reading failed`.
- **Herunterfahren:**
  - `LOWC=$(low_count $LOWC $OCV $CHG $SHUTDOWN_MV)`.
  - Bei `LOWC=1` kommt die Warnung `empty`, bei `LOWC≥2` `svc power shutdown`.
  - In diesem Task ist die Grenze fest `SHUTDOWN_MV` (3400), Task 3 macht sie einstellbar.

- [ ] **Step 0:** Branch `feat/v6` von `main` anlegen.
- [ ] **Step 1: Tests anpassen.**
  - `akku_test.sh`:
    - `cable_state`: `charging` (1 Charging 1500), `idle` (1 Charging 20), `idle` (1 "Not charging" 0), `none` (0 Discharging 0).
    - `fmt_volt`: `4.02 V`, `4.03 V`, `4.00 V`.
    - `verdict` und `shutdown_due` entfernen.
    - Neu `low_count`, mit der Messreihe vom 30.11. aus der Spec: Die OCV-Werte 3534, 3512, 3502, 3515, 3490 ergeben jeweils 0, 3391 ergibt 1, 3295 ergibt 2. Dazu: `low_count 1 3300 1 3400` ergibt 0 (lädt), `low_count 0 3400 0 3400` ergibt 1 (Gleichheit zählt).
  - `akkuanzeige_test.sh`:
    - a): Zeile `approx. [0-9]* % · *`.
    - b), b2): `reading failed`.
    - d): `battery readable again: display stopped`, i) und j) mit demselben Text.
    - k), k2): `battery empty: shutting down`; zusätzlich `--es kind warn --es reason empty` vor `svc`.
    - Neu n): mkfake 4300000/4200000, ein Durchlauf. `calls` enthält `--es kind status --ei pct 90 --ei mv 4313 --es cable none`.
    - Neu n2): garbage. `calls` enthält `--ei pct -1 --ei mv -1 --es cable none`.
    - Neu o): 3700000. `calls` enthält `--es kind warn --es reason low --ei pct 15 --ei mv 3713`.
    - e): Statt der deutschen Anzeige wird `4[.,]31 V` gesucht.
  - `check_module.sh`: `started*`.
- [ ] **Step 2:** `AKKU_DIR=module/files dash tests/akku_test.sh` muss scheitern (FAIL bei `cable`, `fmt`, `low_count`).
- [ ] **Step 3:** Umsetzen.
  - `app()` nimmt die Extras als `"$@"`.
  - `notify <pct> <mv> <cable>`, `warn <reason> <pct> <mv>` (vibriert), `cancel`.
  - Für das Herunterfahren wird die ungeglättete `$OCV` verwendet.
- [ ] **Step 4:** `for s in dash bash; do AKKU_DIR=module/files $s tests/akku_test.sh; done` muss zweimal PASS ergeben.
- [ ] **Step 5:** Committen (`feat(module): protocol 2, English console messages, shut down on unsmoothed voltage`). Pushen und Entwurfs-PR „v6“ anlegen. Expected: CI ShellCheck und Unit grün.

### Task 3: Skript – Einstellungen, Ladegrenze, Wächter

**Files:**
- Modify: `module/files/akku_lib.sh`, `akkuanzeige.sh`, `stop.sh`, `module/service.sh` (kopiert zusätzlich `guard.sh`, setzt den Schalter vor dem Start auf `1`)
- Create: `module/files/guard.sh`
- Test: `tests/akku_test.sh`, `tests/akkuanzeige_test.sh`, neu `tests/guard_test.sh` (läuft in der CI und auf dem Gerät)

**Interfaces:**
- Produces:
  - `settings_get <datei> <schlüssel> <standard> <min> <max>` gibt den Wert aus, den Standard bei fehlender Datei oder fehlendem Schlüssel, bei nicht numerischem Wert oder bei Werten außerhalb von min..max.
  - `charge_action <an> <grenze> <ocv> <online> <angehalten>` gibt `pause|resume|keep` aus.
    - Reihenfolge der Regeln:
      1. Ist angehalten und gilt `an=0`, `online=0` oder `ocv<3700`, dann `resume`.
      2. Ist nicht angehalten, gilt `an=1` und `online=1`, `ocv≥3700` und `ocv≥grenze`, dann `pause`.
      3. Ist angehalten und `ocv≤grenze-100`, dann `resume`.
      4. Sonst `keep`.
  - `charge_set <knoten> <0|1>` schreibt den Wert und liest ihn zurück. Exit 0 nur, wenn danach der gewünschte Wert dasteht.
  - `stop.sh` und `akkuanzeige.sh` lesen `SYS=${AKKU_SYSROOT:-/sys}`, `akkuanzeige.sh` außerdem `--sysroot`.
  - `guard.sh [knoten]`:
    - Abstand `GUARD_INTERVAL` (60), Höchstalter `GUARD_MAX_AGE` (180), PID-Datei `$DIR/guard.pid`.
    - Läuft schon ein Wächter, beendet sich der neue sofort.
    - Steht der Knoten auf `1`, endet der Wächter.
    - Fehlt `$DIR/heartbeat` oder ist sie älter als das Höchstalter, schreibt er `1`, dann `guard: charging re-enabled (display not running)` nach `$DIR/akkuanzeige.out`, und endet.
    - Das Alter berechnet er mit `$(date +%s) - $(stat -c %Y heartbeat)`.
- **In `akkuanzeige.sh`:**
  - In jedem Durchlauf `heartbeat` anfassen und die Einstellungen neu lesen.
  - Den eigenen Zustand `PAUSED` führen. Als angehalten gilt nur `PAUSED=1` **und** ein Knoten mit `0`.
  - Bei `pause`:
    - `charge_set 0`;
    - den Wächter mit `setsid sh $DIR/guard.sh <knoten> </dev/null >/dev/null 2>&1 &` starten;
    - `charge limit: paused at <ocv>` in die Ausgabe schreiben.
  - Bei `resume`: `charge_set 1` und `charge limit: resumed at <ocv>`.
  - Während angehalten ist, steht im Status `cable limit`.
  - Das Laden wird freigegeben:
    - beim Start und beim Ende (`trap … EXIT`) mit `charge_set 1`;
    - bei einer Fehlmessung.
  - Fehlt der Knoten, steht einmal `charge limit not supported on this device` in der Ausgabe.
  - Ist das Herunterfahren aus und `LOWC≥1`, kommt die Warnung `empty_noshutdown`, beim ersten Mal und dann alle 10 Durchläufe, und kein `svc`.

- [ ] **Step 1: Tests schreiben.**
  - `akku_test.sh`:
    - `settings_get` mit gültigem Wert, fehlendem Schlüssel, fehlender Datei, `abc`, `9999` (außerhalb des Bereichs) und `shutdown_enabled=2` (Bereich 0..1). Die letzten vier ergeben den Standard.
    - `charge_action`:
      - `1 4300 4300 1 0` → pause;
      - `1 4300 4299 1 0` → keep;
      - `1 4300 4200 1 1` → resume;
      - `1 4300 4201 1 1` → keep;
      - `1 4300 4350 0 1` → resume;
      - `0 4300 4350 1 1` → resume;
      - `1 4300 3600 1 1` → resume;
      - `0 4300 4350 1 0` → keep.
  - `guard_test.sh` (Temp-Verzeichnis, Fake-Knoten):
    - `g1`: Knoten `0`, kein Heartbeat, `GUARD_INTERVAL=1`. Nach höchstens 3 s steht der Knoten auf `1`, in der Ausgabe steht `guard: charging re-enabled`.
    - `g2`: Knoten `0`, frischer Heartbeat, `GUARD_MAX_AGE=100`. Nach 3 s steht der Knoten noch auf `0`. Danach den Wächter beenden.
    - `g3`: Knoten `1`. Der Wächter endet sofort.
    - `g4`: Ein zweiter Wächter neben einem laufenden endet sofort.
  - `akkuanzeige_test.sh` (Fake-Sysroot bekommt `class/qcom-battery/charging_enabled` = 1, `AKKU_SETTINGS` zeigt auf eine Testdatei):
    - `c1`: Grenze an, 4300. Werte 4350000 µV, online, Charging, iin 2 A. Nach einem Durchlauf steht der Knoten auf `0`, `calls` enthält `--es cable limit`.
    - `c2`: weiter mit 4150000. Der Knoten steht wieder auf `1`.
    - `c3`: angehalten, dann Kabel ab. Der Knoten steht auf `1`.
    - `c4`: Ladegrenze aus und Knoten `0` vorbelegt. Nach dem Start steht er auf `1`.
    - `c5`: angehalten, dann `AKKU_SYSROOT=$F sh stop.sh`. Der Knoten steht auf `1`.
    - `s2`: `shutdown_enabled=0`, 3350000 µV, drei Durchläufe. Kein `svc` in `calls`, aber `--es reason empty_noshutdown`.
    - `s3`: `shutdown_mv=3300`, 3350000 µV. Kein `svc`.
  - CI: `tests/guard_test.sh` im Unit-Job für jede Shell.
- [ ] **Step 2:** `AKKU_DIR=module/files dash tests/akku_test.sh; AKKU_DIR=module/files dash tests/guard_test.sh` müssen scheitern.
- [ ] **Step 3:** Umsetzen laut Interface.
- [ ] **Step 4:** `for s in dash bash; do AKKU_DIR=module/files $s tests/akku_test.sh && AKKU_DIR=module/files $s tests/guard_test.sh; done` muss PASS ergeben.
- [ ] **Step 5:** Committen (`feat(module): settings file, charge limit with guard, optional shutdown`) und pushen. Expected: CI grün.

### Task 4: App – Protokoll 2, Texte, eine Benachrichtigung

**Files:**
- Modify: `android/app/src/main/kotlin/io/github/philpav/fallbackbatterygauge/Update.kt`, `UpdateReceiver.kt`, `Notifier.kt`, `AndroidManifest.xml` (Labels → `@string`)
- Create: `android/app/src/main/res/values/strings.xml`, `values-de/strings.xml`, `values-zh-rCN/strings.xml`
- Test: `UpdateTest.kt`, neu `StringsTest.kt`

**Interfaces:**
- Produces (`Update.kt`):
  ```kotlin
  enum class Cable { NONE, CHARGING, IDLE, LIMIT }
  enum class Reason { LOW, EMPTY, EMPTY_NOSHUTDOWN }
  enum class Verdict { NO_NEED, SOON, NOW }
  sealed interface Update {
      data class Status(val pct: Int, val mv: Int, val cable: Cable) : Update { val failed: Boolean } // pct !in 0..100 || mv <= 0
      data class Warn(val reason: Reason, val pct: Int, val mv: Int) : Update
      data object Cancel : Update
      data class Legacy(val warn: Boolean, val pct: Int, val title: String, val text: String) : Update
  }
  fun parseUpdate(kind: String?, pct: Int, mv: Int, cable: String?, reason: String?, title: String?, text: String?): Update?
  fun verdict(pct: Int): Verdict                 // >= 40 NO_NEED, >= 20 SOON, sonst NOW
  fun iconText(update: Update): String           // iconText(pct) für Status, Warn, Legacy; "?" bei Status.failed; "" für Cancel
  fun formatVolt(mv: Int, decimalSeparator: String): String // c = (mv + 5) / 10
  ```
  - Bleiben: `iconText(pct)`, `textScale`, `STATUS_TIMEOUT_MS`. Es entfallen `Kind`, die alte `Update`-Klasse, `WARN_TIMEOUT_MS` und `"!"`.
  - `parseUpdate`:
    - `cancel` ergibt `Cancel`.
    - `status`/`warn` mit `title != null` ergibt `Legacy`.
    - Unbekanntes `cable` ergibt `NONE`, unbekannter `reason` ergibt `LOW`.
    - Unbekannte `kind` ergibt `null`.
- **`Notifier`:**
  - Immer ID 1. Status mit `status_v2`, `setOnlyAlertOnce(true)`. Warnung und Legacy-Warnung mit `warnings`.
  - Zeitlimit für alle 90 min.
  - `cancel` entfernt ID 1 und ID 2.
  - Uhrzeit über `DateFormat.getTimeFormat(ctx)`.
  - Die Spannung mit `formatVolt(mv, getString(R.string.decimal_separator))`.
- **Ressourcen-Schlüssel**, Texte genau laut Spec-Tabellen, Prozent als `%%`:
  - Grundlagen: `app_name`, `permission_update_label`, `channel_status`, `channel_warnings`, `decimal_separator`.
  - Status:
    - `status_title` (`%1$d`, `%2$s`);
    - `verdict_no_need`, `verdict_soon`, `verdict_now`;
    - `status_text` (`%1$s · %2$s · %3$s`);
    - `cable_none`, `cable_charging`, `cable_idle`, `cable_limit`.
  - Fehlmessung: `failed_title`, `failed_text` (`%1$s`).
  - Warnungen:
    - `warn_low_title` (`%1$d`), `warn_low_text` (`%1$s`, `%2$s`);
    - `warn_empty_title`, `warn_empty_text` (`%1$s`, `%2$s`);
    - `warn_empty_noshutdown_title`, `warn_empty_noshutdown_text` (`%1$s`, `%2$s`).

- [ ] **Step 1: Tests schreiben.**
  - `UpdateTest.kt`:
    - `status_protocol2`;
    - `status_unknownCable_isNone`, `status_limitCable`;
    - `status_failed_whenPctMinus1`, `status_failed_whenMvMissing`;
    - `warn_low`, `warn_empty`, `warn_emptyNoShutdown`, `warn_unknownReason_isLow`;
    - `cancel_ignoresExtras`;
    - `legacy_statusWithTitle`, `legacy_warnWithTitle`;
    - `unknownKind_isNull`, `missingKind_isNull`;
    - `verdict_boundaries` (100/40 → NO_NEED, 39/20 → SOON, 19/0 → NOW);
    - `iconText_byUpdate`: Status 35 → "35", fehlgeschlagen → "?", Warn 15 → "15", Legacy-Warnung 15 → "15";
    - `formatVolt_separators` (4021 "," → "4,02 V", 4025 "." → "4.03 V", 3995 "," → "4,00 V");
    - Behalten: `iconText_inRange`, `iconText_unknown`, `textScale_byLength`, `timeoutIs90Minutes`.
  - `StringsTest.kt`:
    - `sameKeysInAllLanguages`, `samePlaceholdersInAllLanguages`, `noBarePercent`;
    - `appNames` (en `Fallback Battery Gauge`, de `Akkuanzeige`, zh `电量估算`);
    - `decimalSeparators` (en `.`, de `,`, zh `.`).
- [ ] **Step 2:** Pushen. Expected: Der Android-Job scheitert (`Unresolved reference`).
- [ ] **Step 3:** Umsetzen laut Interface.
- [ ] **Step 4:** Pushen. Expected: Alle Jobs grün, `app-apk` signiert, gleicher SHA-256 wie im README.
- [ ] **Step 5:** Committen (`feat(app): protocol 2, texts in en/de/zh-CN, one notification`) und pushen.

### Task 5: App – Einstellungsbildschirm und Sprachwahl

**Files:**
- Create:
  - `android/app/src/main/kotlin/io/github/philpav/fallbackbatterygauge/Settings.kt`;
  - `SettingsActivity.kt`;
  - `android/app/src/main/res/xml/locales_config.xml`;
  - `android/app/src/main/res/mipmap-anydpi/ic_launcher.xml` (adaptiv aus `ic_app`, weißer Hintergrund);
  - `android/app/src/main/res/layout/activity_settings.xml`.
- Modify: `AndroidManifest.xml`, `Notifier.kt` (`localized()`), `strings.xml` ×3
- Test: neu `SettingsTest.kt`, `UpdateTest.kt` (`appLocaleOrNull_*`)

**Interfaces:**
- Produces (`Settings.kt`):
  ```kotlin
  data class Settings(val chargeLimitEnabled: Boolean = false, val chargeLimitMv: Int = 4300,
                      val shutdownEnabled: Boolean = true, val shutdownMv: Int = 3400)
  val CHARGE_LIMIT_OPTIONS: List<Pair<Int, Int>> = listOf(4180 to 80, 4240 to 85, 4300 to 90, 4385 to 95) // mV to ≈ %
  val SHUTDOWN_OPTIONS_MV: List<Int> = listOf(3300, 3350, 3400, 3450, 3500)
  fun Settings.toConf(): String     // vier Zeilen "schlüssel=wert\n" in der Reihenfolge der Global Constraints
  fun parseSettings(text: String?): Settings  // fehlend, ungültig oder nicht in der Optionsliste → Standard je Feld
  fun appLocaleOrNull(read: () -> List<Locale>): Locale?  // erstes Element; null bei leer oder Exception
  ```
  - Speichern: `createDeviceProtectedStorageContext().filesDir/settings.conf`, atomar (`settings.conf.tmp` schreiben, dann `renameTo`).
- **`SettingsActivity`:**
  - `exported="true"`, `MAIN`/`LAUNCHER`, Theme `@android:style/Theme.DeviceDefault.DayNight`.
  - Inhalt wie in der Skizze der Spec: zwei Schalter, zwei Auswahlen (`Spinner`) und der Knopf „Sprache ändern“.
  - Beim Ausschalten des Herunterfahrens kommt erst der `AlertDialog` mit `shutdown_off_dialog`. Bei „Abbrechen“ springt der Schalter zurück.
  - Jede Änderung speichert sofort.
  - „Sprache ändern“ startet `Settings.ACTION_APP_LOCALE_SETTINGS` (Uri `package:`). Bei `ActivityNotFoundException` stattdessen `ACTION_APPLICATION_DETAILS_SETTINGS`.
- **Weitere Ressourcen-Schlüssel** (Texte laut Spec):
  - `settings_charge_limit`, `settings_charge_limit_at`;
  - `settings_shutdown`, `settings_shutdown_at`;
  - `settings_language`;
  - `shutdown_off_dialog`, `shutdown_off_confirm`, `shutdown_off_cancel`;
  - `option_charge_limit` (`≈%1$d %% (%2$s)`).
- **Manifest:** `android:localeConfig="@xml/locales_config"` (en, de, zh-CN), `android:icon="@mipmap/ic_launcher"`.
- **`Notifier.localized(context)`:** Ist `appLocaleOrNull { LocaleManager.applicationLocales }` nicht `null`, entsteht ein `createConfigurationContext`. Das gilt immer.

- [ ] **Step 1: Tests schreiben.**
  - `SettingsTest`:
    - `defaults`;
    - `roundTrip`;
    - `garbage_isDefaults` (`"x=y\ncharge_limit_mv=abc"`);
    - `valueNotInOptions_isDefault` (`charge_limit_mv=4000`, `shutdown_mv=3600`);
    - `shutdownEnabledTwo_isDefaultOn`;
    - `optionsExact`;
    - `toConf_format`, das genau `"charge_limit_enabled=0\ncharge_limit_mv=4300\nshutdown_enabled=1\nshutdown_mv=3400\n"` ergibt.
  - `appLocaleOrNull_first`, `appLocaleOrNull_empty_isNull`, `appLocaleOrNull_throwing_isNull`.
  - Die neuen Schlüssel sind durch `StringsTest` automatisch abgedeckt.
- [ ] **Step 2:** Pushen. Expected: CI scheitert (`Unresolved reference: parseSettings`).
- [ ] **Step 3:** Umsetzen.
- [ ] **Step 4:** Pushen. Expected: CI grün.
- [ ] **Step 5:** Committen (`feat(app): settings screen (charge limit, shutdown, language)`) und pushen.

### Task 6: Modulpaket für andere Geräte

**Files:**
- Modify: `module/module.prop`, `.github/workflows/ci.yml` (Unit-Job: zusätzlich `check_customize.sh`, `check_meta.sh`)
- Create: `module/customize.sh`, `update.json`, `tests/check_customize.sh`, `tests/check_meta.sh`

**Interfaces:**
- **`module.prop`:**
  - `name=Fallback Battery Gauge`, `version=6`, `versionCode=6`, `author=philpav`.
  - `updateJson=https://raw.githubusercontent.com/philpav/fallback-battery-gauge/main/update.json`.
  - `description=Estimates the battery level from the real cell voltage (PMIC) when the phone cannot read an aftermarket battery's fuel gauge. Shows it in the status bar (companion app in the release), shuts down cleanly when empty and can limit charging.`
- **`update.json`:** `{"version": "v6", "versionCode": 6, "zipUrl": "https://github.com/philpav/fallback-battery-gauge/releases/download/v6/fallback-battery-gauge-v6.zip", "changelog": "https://raw.githubusercontent.com/philpav/fallback-battery-gauge/main/CHANGELOG.md"}`
- **`customize.sh`:**
  - Prüft unter `${AKKU_SYSROOT:-/sys}/bus/iio/devices/iio:device0/` die drei Kanäle.
  - Fehlt einer: `ui_print "! Unsupported device: PMIC channel <name> not found."`, dann `ui_print "! 不支持此设备：未找到 PMIC 通道 <name>。"`, dann `abort "! See Supported devices: https://github.com/philpav/fallback-battery-gauge#supported-devices"`.

- [ ] **Step 1: Tests schreiben.**
  - `check_customize.sh`:
    - Er definiert eigene `ui_print`/`abort` und lädt `customize.sh` in einer Subshell mit `AKKU_SYSROOT` auf `mktemp -d`.
    - Fall „alle drei“: Exit 0.
    - Fall „`iin` fehlt“: Exit 1, mit Name und `ABORT`.
  - `check_meta.sh`: Alle Werte aus dem Interface werden mit `sed`/`grep` geprüft, `versionCode` muss gleich sein.
- [ ] **Step 2:** `dash tests/check_customize.sh; dash tests/check_meta.sh` müssen scheitern.
- [ ] **Step 3:** Umsetzen, dazu die CI-Schritte.
- [ ] **Step 4:** `for s in dash bash; do $s tests/check_customize.sh && $s tests/check_meta.sh; done && sh scripts/build.sh`. Expected: PASS, und das Zip enthält `customize.sh` und `files/guard.sh`.
- [ ] **Step 5:** Committen (`feat(module): install check, update.json, English metadata`), pushen, CI grün.

### Task 7: Gerätetests und Umstieg auf dem Handy

**Files:**
- Modify: `tests/app_test.sh`, `scripts/device-test.sh` (zusätzlich `guard_test.sh`)

- [ ] **Step 1:** Das Handy ist angeschlossen (`adb devices`).
- [ ] **Step 2: `app_test.sh` umstellen.**
  - Die App-Sprache sichern und am Ende wiederherstellen (`cmd locale get-app-locales`/`set-app-locales`). Wie „Handysprache“ zurückgesetzt wird, vorher auf dem Gerät ausprobieren.
  - **Sprachen**, je `de`/`en`/`zh-CN` mit `pct 35 mv 3790 cable charging`:
    - de: `Akku ca. 35 % · bald laden`, `3,79 V · lädt`, Kanal `mName=Akkustand`;
    - en: `Battery approx. 35% · charge soon`, `3.79 V · charging`, Kanal `Battery level`;
    - zh: `电量约 35% · 请尽快充电`, `3.79 V · 正在充电`, Kanal `电量`.
  - **In `en`:**
    - Fehlmessung → `Battery: reading failed`.
    - `cable limit` → `charge limit reached, not charging`.
    - `warn low 15` → `Battery almost empty: approx. 15%`.
    - `warn empty` → `Battery empty: shutting down in 1 minute`.
    - `warn empty_noshutdown` → `Battery empty: charge now`.
  - **`n1`:** Status, dann `warn low`. `cmd notification list` zeigt genau **eine** Zeile der App, id 1 im Kanal `warnings`. `dumpsys notification` enthält für das Paket kein `AUTOGROUP_SUMMARY`. Das Symbol ist ein Bitmap.
  - **`n2`:** danach wieder ein Status. Weiter genau eine Zeile, Kanal `status_v2`, `importance=3`.
  - **v5-Nachricht:** `--es title "LEGACY 35"` wird angezeigt.
  - **Wie bisher:** p, p2, m2 (nur root), m3 (force-stop) und m5 (cancel entfernt alles), auf Protokoll 2 umgestellt.
  - **Launcher:** `cmd package query-activities … LAUNCHER` enthält `$P/`. Nach `am start -W -n $P/.SettingsActivity` ist sie die oberste Activity. Danach `input keyevent KEYCODE_BACK`.
- [ ] **Step 3:** `sh scripts/device-test.sh` gegen die installierte App v5. Expected: FAIL in `app_test.sh` und bei `akkuanzeige_test` e); Task-2/3-Prüfungen grün.
- [ ] **Step 4:** `sh scripts/install-app.sh && sh scripts/device-test.sh`. Expected: `ALL PASS`. Der Ladeschalter steht danach auf `1` (`cat /sys/class/qcom-battery/charging_enabled`).
- [ ] **Step 5:** Modul installieren und Anzeige prüfen.
  - `sh scripts/install-device.sh`. Expected: kein `Unsupported device`.
  - Danach `sh start.sh; tail -2 log.csv; cat akkuanzeige.out` auf dem Gerät. Expected: Die Anzeige läuft mit v6-Skripten, keine Fehler.
- [ ] **Step 6: Der Nutzer prüft von Hand.**
  - Ein Tipp auf das App-Symbol öffnet die Einstellungen.
  - Bei „Ladegrenze an“ steht danach `charge_limit_enabled=1` in `settings.conf`. Das prüfe ich lesend.
  - Beim Ausschalten des Herunterfahrens kommt der Dialog. Mit „Abbrechen“ bleibt es an.
  - „Sprache ändern“ zeigt Deutsch, English und 中文（简体）. Mit English kommt innerhalb einer Minute englischer Text. Danach zurück auf „Systemsprache“.
  - Am Ende die Einstellungen auf das zurückstellen, was der Nutzer haben will.
- [ ] **Step 7:** Committen (`test: device tests for protocol 2, one notification, languages, settings`) und pushen.

### Task 8: Dokumentation

**Files:** Modify `README.md`, `CHANGELOG.md`. Create `README.zh-CN.md`.

- [ ] **Step 1: README anpassen.**
  - Ganz oben der Link auf `README.zh-CN.md`.
  - Einleitung:
    - App-Name je Sprache und die drei Sprachen;
    - „It never writes to the charger“ wird ersetzt durch: „It changes the charger only when you turn on the charge limit“.
  - **Neue Abschnitte:**
    - `## Settings`: Ladegrenze, Herunterfahren und Sprache, mit Standardwerten. Dazu, wie die Ladegrenze arbeitet: anhalten bei der Grenze, weiterladen 100 mV darunter, der Wächter und das Restrisiko „beide hart beendet“. Und: die ROM-Ladesteuerung und andere Lade-Tools wie ACC ausgeschaltet lassen.
    - `## Supported devices`: Prüfbefehl, nur auf dem Edge+ 2023 getestet, X40 und Edge 40 Pro ungeprüft, eine Zelle, die Installation bricht ab.
    - `## Disclaimer`: eigene Gefahr, das Modul fährt herunter und kann das Laden anhalten. 4,48 V bei Nachbau-Zellen sind nicht bewertet. Kein Support.
  - **Bestehende Abschnitte:**
    - „What it does“ und „How the estimate works“: Protokoll 2, eine Benachrichtigung, Herunterfahren nach zwei ungeglätteten Messungen in Folge.
    - FAQ: Einträge zu Sprache, Ladegrenze und „Can I turn the shutdown off?“; die Ladefrage aktualisieren.
    - Troubleshooting: englische Konsolentexte, `--once` und `cable limit`. Den Eintrag „No number in the status bar“ um die behobene Gruppierung ergänzen (bis v5).
  - Deutsche Kurzfassung ergänzen.
- [ ] **Step 2: `README.zh-CN.md`.**
  - Ganz oben der Übersetzungshinweis.
  - Abschnitte: 功能, 估算原理, 设置, 支持的设备, 安装, 语言, 常见问题, 故障排除, 免责声明, 许可证.
- [ ] **Step 3: `CHANGELOG.md` `[6]`.**
  - Added: Sprachen, Einstellungen, Ladegrenze mit Wächter, abschaltbares Herunterfahren, Installationsprüfung, `updateJson`.
  - Changed: eine Benachrichtigung (behebt die fehlende Zahl), Herunterfahren nach ungeglätteter Spannung, Protokoll 2, englische Konsolentexte.
  - Compatibility: App v6 zeigt v5-Nachrichten.
- [ ] **Step 4: Prüfen.** `grep -n -E 'fehlt|beendet|gestartet|Kabel steckt' README.md` darf nur Treffer in der Kurzfassung liefern. Alle `](#…)`-Anker existieren als Überschrift, in beiden READMEs.
- [ ] **Step 5:** Committen (`docs: settings, languages, supported devices, disclaimer, Chinese README`) und pushen.

### Task 9: Release v6

- [ ] **Step 1: Alles prüfen.**
  - Lokal: `akku_test`, `guard_test`, `check_customize`, `check_meta` ergeben PASS, `check-personal-data` ergibt OK.
  - Die CI des Branches ist grün.
- [ ] **Step 2:** `git checkout main && git merge --ff-only feat/v6 && git tag -a v6 -m "v6: three languages, settings with charge limit, one notification, install check"`.
- [ ] **Step 3:** Erst `git push origin v6` und den Release-Lauf abwarten. Expected: Assets Zip, APK und `SHA256SUMS`.
- [ ] **Step 4:** Dann `git push origin main`. Expected: Der PR steht auf `MERGED`.

### Task 10: Letzte Prüfung und Veröffentlichung

- [ ] **Step 1: Prüfen.**
  - `PERSONAL_PATTERN=… sh scripts/check-personal-data.sh --releases` ergibt `OK`.
  - Alle PRs sind von `philpav`, ihre Texte ohne Treffer.
- [ ] **Step 2:** Ausdrückliches OK des Nutzers einholen, dann `gh repo edit philpav/fallback-battery-gauge --visibility public --accept-visibility-change-consequences`.
- [ ] **Step 3:** `curl -s https://raw.githubusercontent.com/philpav/fallback-battery-gauge/main/update.json` ergibt `"versionCode": 6`, und ein Abruf der `zipUrl` ergibt `302`.
- [ ] **Step 4:** `../CLAUDE.md` nachziehen:
  - Repo öffentlich, v6, Einstellungen, Ladegrenze, Wächter, drei Sprachen;
  - altes Repo `fallback-battery-gauge-old`;
  - Git-Name `philpav`.

  Im Projekt-Repo deutsch committen.
- [ ] **Step 5:** Einen kurzen XDA-Nachtrag mit Link anbieten. Posten tut der Nutzer.
- [ ] **Step 6:** Fragen, ob das Bundle aus Task 1 gelöscht werden darf.
