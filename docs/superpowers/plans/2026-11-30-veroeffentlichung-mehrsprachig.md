# Veröffentlichung und Mehrsprachigkeit (v6) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Modul und App v6 sprechen Deutsch, Englisch und vereinfachtes Chinesisch. Die Sprache stellt man über das App-Symbol ein. Das Repo wird mit bereinigtem Verlauf (nur „philpav“) als neues Repo veröffentlicht.

**Architecture:**
- Das Root-Skript bleibt das Gehirn (Messung, Schätzung, Warnungen, Herunterfahren). Statt fertiger deutscher Texte schickt es der App Zahlen und Kennungen (Protokoll 2).
- Die App macht daraus Texte aus Android-Ressourcen je Sprache. Ihre reine Logik ist JVM-getestet.
- Eine Launcher-Activity ohne Oberfläche öffnet Androids Sprachauswahl für die App.
- Der bereinigte Verlauf landet in einem neuen GitHub-Repo. Das alte wird umbenannt und archiviert.

**Tech Stack:** POSIX-Shell (mksh/toybox auf dem Handy; busybox ash, dash und bash in der CI), Kotlin ohne AndroidX, AGP 9.5.3, JDK 21 nur in GitHub Actions, JUnit 4.13.2, `gh`, `git filter-branch`, adb + su.

**Spec:** `docs/superpowers/specs/2026-11-30-veroeffentlichung-mehrsprachig-design.md`

## Global Constraints

- **Unverändert bleiben:**
  - Modulkennung `akkuanzeige` und Live-Verzeichnis `/data/local/tmp/akkuanzeige/`.
  - Paket `io.github.philpav.fallbackbatterygauge`, Receiver `.UpdateReceiver`, Action `io.github.philpav.fallbackbatterygauge.UPDATE`, Berechtigung `io.github.philpav.fallbackbatterygauge.permission.UPDATE` (`signature`).
  - Kanal-IDs `status_v2` und `warnings`, Benachrichtigungs-IDs 1 und 2.
  - Timeouts: Status 90 min, Warnung 15 min.
  - `log.csv`: Spalten und Inhalt.
- **Version:** `version=6`, `versionCode=6`, Tag `v6`, Zip `fallback-battery-gauge-v6.zip`.
- **Protokoll 2:**
  - Status: `--es kind status --ei pct <N> --ei mv <N> --es cable none|charging|idle`.
  - Fehlmessung: `--es kind status --ei pct -1 --ei mv -1 --es cable none`.
  - Warnung: `--es kind warn --es reason low|empty --ei pct <N> --ei mv <N>`.
  - Abbrechen: `--es kind cancel`.
  - Präfix immer: `am broadcast -f 0x20 -n <pkg>/.UpdateReceiver -a <pkg>.UPDATE`.
- **Texte:** genau laut Tabelle „Texte“ der Spec. Ordner `values/` (Englisch, Grundsprache), `values-de/` und `values-zh-rCN/`.
- **Identität:**
  - Jeder Commit und Tag trägt `philpav <1005481+philpav@users.noreply.github.com>`.
  - Nie über den Knopf auf der GitHub-Website zusammenführen.
  - Den vollen Namen oder die private Mail-Adresse nie in eine Datei schreiben, auch nicht in diesen Plan. Suchmuster kommen nur über die Umgebungsvariable `PERSONAL_PATTERN`.
- **Signaturschlüssel:** nie lesen, ausgeben oder kopieren. Die Secrets setzt der Nutzer selbst.
- **Handy:**
  - Kein Neustart, kein Moduswechsel.
  - Änderungen nur über `scripts/device-test.sh`, `scripts/install-app.sh` und `scripts/install-device.sh`.
- **Nur mit ausdrücklichem OK des Nutzers im Moment der Aktion:** altes Repo umbenennen/archivieren, öffentlich schalten.
- **App:** minSdk 33, kein `INTERNET`, kein AndroidX, `allowBackup="false"`.
- **Shell:** POSIX-kompatibel (mksh, busybox ash, dash, bash) und ShellCheck `--severity=warning` sauber.
- **Commits:** Englisch, Conventional Commits, mit der Zeile `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Vor dem ersten Entsperren** kann das Lesen der App-Sprache scheitern. Dann gilt die Handysprache: Die Benachrichtigung kommt trotzdem, nie ein Absturz. Getestet in Task 4 mit `appLocaleOrNull_throwing_isNull`.
2. **Ein ROM ohne Androids Sprachseite für Apps:** Das App-Symbol öffnet stattdessen die App-Details. Die Activity ruft `finish()` in `onCreate` auf (Pflicht bei `Theme.NoDisplay`). Im Code-Schritt von Task 4 festgelegt; den Normalfall prüft Task 6 auf dem Gerät.
3. **Handysprache weder de, en noch zh (zum Beispiel Französisch):** englischer Text mit Punkt als Dezimaltrennzeichen. Das Trennzeichen kommt aus den Ressourcen der Textsprache, nicht aus dem Handy-Locale. Getestet in Task 3 mit `decimalSeparators`.
4. **`update.json` auf `main` darf nie auf ein Release zeigen, das es noch nicht gibt.** Erst den Tag pushen und das Release abwarten, dann `main`. Festgelegt in der Schrittfolge von Task 8.
5. **Status mit gültigem `pct`, aber fehlender Spannung oder unbekanntem `cable`:** Anzeige „Fehlmessung“ bzw. „kein Kabel“, nie ein Absturz. Getestet in Task 3 mit `status_failed_whenMvMissing` und `status_unknownCable_isNone`.

---

### Task 1: Bereinigter Verlauf und neues Repo

**Files:**
- Create: `scripts/check-personal-data.sh`
- Rewrite (alle Commits): `LICENSE`, `module/module.prop` (`author=`)

**Interfaces:**
- Produces: `PERSONAL_PATTERN='<ERE>' sh scripts/check-personal-data.sh [--releases] [rev...]`
  - Standard-Revisionen: `--branches --tags`. Ohne `PERSONAL_PATTERN` endet es mit Exit 2.
  - Exit 0 und `OK`, wenn alles sauber ist. Sonst Exit 1 und je Fund eine Zeile `HIT <wo>: <was>`.
  - Prüft:
    1. Autor und Committer jedes Commits sind genau `philpav` / `1005481+philpav@users.noreply.github.com`.
    2. Tagger jedes annotierten Tags ebenso.
    3. Commit- und Tag-Nachrichten werden mit `grep -i -E "$PERSONAL_PATTERN"` durchsucht.
    4. Dateiinhalte aller Commits mit `git grep -I -i -E "$PERSONAL_PATTERN" $(git rev-list <revs>)`.
    5. Mit `--releases` zusätzlich die Release-Texte (`gh release list` / `gh release view --json body`).

- [ ] **Step 1: Nutzer stellt GitHub um.** Er schaltet unter Settings → Emails „Keep my email addresses private“ und „Block command line pushes that expose my email“ ein. Weiter erst nach seiner Bestätigung.
- [ ] **Step 2: Sicherung**

  Run: `git bundle create "../fallback-battery-gauge-vor-umschreiben.bundle" --all`

  Expected: Die Datei liegt im Projektordner. Dort ist sie nicht versioniert, weil die `.gitignore` dort mit einer Freigabeliste arbeitet.
- [ ] **Step 3: `scripts/check-personal-data.sh` schreiben** (Interface oben).
- [ ] **Step 4: Gegen den alten Verlauf laufen lassen.** `PERSONAL_PATTERN` setzt der Ausführende nur in der Shell: Vor- und Nachname aus `git log --format=%an` des alten Verlaufs sowie die private Mail-Domain, mit `|` verbunden.

  Run: `PERSONAL_PATTERN=… sh scripts/check-personal-data.sh`

  Expected: Exit 1 mit Funden in `LICENSE`, `module/module.prop`, Autor `8b7c57a…` und den Taggern von v4/v5.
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
  - Die neuen Ziel-Commits findet man über den Betreff mit `git log --format='%h %s' main`.
  - Danach `git tag -f -a v4 <commit> -m …` (Tagger kommt aus der lokalen Konfiguration `philpav`).
  - Am Ende `git for-each-ref refs/original --format='%(refname)' | xargs -n1 git update-ref -d`.
- [ ] **Step 7: `check-personal-data.sh` committen** (`chore: add personal data check`). Dann prüfen.

  Run: `PERSONAL_PATTERN=… sh scripts/check-personal-data.sh main --tags && AKKU_DIR=module/files dash tests/akku_test.sh`

  Expected: `OK` und `PASS …`.
- [ ] **Step 8: Altes Repo umbenennen und archivieren.** Nur nach ausdrücklichem OK des Nutzers.

  Run: `gh repo rename fallback-battery-gauge-old -R philpav/fallback-battery-gauge --yes && gh repo archive philpav/fallback-battery-gauge-old --yes`

  Expected: `gh repo view philpav/fallback-battery-gauge-old --json isArchived,visibility` zeigt `true`, `PRIVATE`.
- [ ] **Step 9: Neues Repo anlegen, nur `main` pushen.**

  ```sh
  gh repo create philpav/fallback-battery-gauge --private --disable-wiki \
    --description "KernelSU module + app: estimates the battery level from the real PMIC voltage when an aftermarket battery's fuel gauge cannot be read, and shuts down cleanly when empty"
  gh repo edit philpav/fallback-battery-gauge --add-topic kernelsu,android,battery,motorola,rtwo,aftermarket-battery
  git fetch --prune origin 2>/dev/null; git push -u origin main
  ```

  Expected: Push gelingt. Ohne Secrets baut die CI eine unsignierte App und ist grün (`gh run list --limit 1`).

  Lehnt GitHub den Push von `.github/workflows/` ab, führt der Nutzer `gh auth refresh -h github.com -s workflow` aus.
- [ ] **Step 10: Nutzer setzt die Secrets.** Er führt die Befehle selbst mit `!` aus. Der Dateiname kommt aus `ls ../Signaturschluessel/`; den Inhalt nicht lesen.

  ```sh
  base64 -i "../Signaturschluessel/fallback-battery-gauge-release.p12" | gh secret set SIGNING_KEYSTORE_BASE64 -R philpav/fallback-battery-gauge
  security find-generic-password -s "fallback-battery-gauge release key" -w | gh secret set SIGNING_PASSWORD -R philpav/fallback-battery-gauge
  ```

  Expected: `gh secret list -R philpav/fallback-battery-gauge` zeigt beide.
- [ ] **Step 11: Tags pushen.**

  Run: `git push origin v4 v5`

  Expected: Zwei Release-Läufe sind grün. `gh release list` zeigt v4 (Zip) und v5 (Zip, APK, SHA256SUMS). Im Log von v5 ist der SHA-256 des Zertifikats derselbe wie im README unter „Install“.

### Task 2: Skript sendet Protokoll 2

**Files:**
- Modify: `module/files/akku_lib.sh`, `module/files/akkuanzeige.sh`, `module/files/start.sh`, `module/files/stop.sh`
- Test: `tests/akku_test.sh`, `tests/akkuanzeige_test.sh`, `tests/check_module.sh`

**Interfaces:**
- Produces (Shell):
  - `cable_state <usb_online> <status> <iin_ma>` gibt `none` | `charging` | `idle` aus (Logik unverändert).
  - `fmt_volt <mv>` gibt `4.02 V` aus (Punkt, gerundet wie bisher).
  - `verdict` entfällt.
  - Die Broadcasts laut Global Constraints.
- Produces (Konsole, genau so):
  - `start.sh`: `already running`, `started (PID <n>)`, `start failed`.
  - `stop.sh`: `stopped`, `not running`.
  - `akkuanzeige.sh`:
    - `already running`;
    - `app io.github.philpav.fallbackbatterygauge missing: no notifications (vibration and shutdown still work)`;
    - `battery empty: shutting down`;
    - `battery readable again: display stopped`.
  - `--once` gibt eine Zeile aus: `approx. <pct> % · <fmt_volt> · <cable>`, bei einer Fehlmessung `reading failed`.

- [ ] **Step 0:** Branch `feat/v6-i18n` von `main` anlegen.
- [ ] **Step 1: Tests anpassen.**
  - `tests/akku_test.sh`:
    - `cable_state`: `charging` (1 Charging 1500), `idle` (1 Charging 20), `idle` (1 "Not charging" 0), `none` (0 Discharging 0).
    - `fmt_volt`: `4.02 V` (4021), `4.03 V` (4025), `4.00 V` (3995).
    - Die `verdict`-Fälle entfernen.
  - `tests/akkuanzeige_test.sh`:
    - a): erste Zeile passt auf `approx. [0-9]* % · *`.
    - b), b2): `reading failed`.
    - d): `battery readable again: display stopped`, i) und j) mit demselben neuen Text.
    - k), k2): `battery empty: shutting down`. In k zusätzlich prüfen: Aufruf mit `--es kind warn --es reason empty`.
    - Neu n): `mkfake 4300000 4200000; mkfakebin`, ein Durchlauf. `calls` enthält `--es kind status --ei pct 90 --ei mv 4313 --es cable none`.
    - Neu n2): `mkfake garbage 4200000`, ein Durchlauf. `calls` enthält `--es kind status --ei pct -1 --ei mv -1 --es cable none`.
    - Neu o): `mkfake 3700000 4200000; mkfakebin`, ein Durchlauf. `calls` enthält `--es kind warn --es reason low --ei pct 15 --ei mv 3713`.
    - e): Statt `4,31 V · kein Kabel` auf `4[.,]31 V` prüfen, die Sprache der App ist hier offen.
  - `tests/check_module.sh`: `started*` statt `gestartet*`.
- [ ] **Step 2: Lokal laufen lassen.**

  Run: `AKKU_DIR=module/files dash tests/akku_test.sh`

  Expected: FAIL bei `cable` und `fmt`.
- [ ] **Step 3: Skripte umsetzen.**
  - `akku_lib.sh`: `cable_state`, `fmt_volt`, `verdict` entfernen.
  - `akkuanzeige.sh`:
    - `app()` nimmt die Extras als `"$@"`.
    - `notify <pct> <mv> <cable>`, `warn <reason> <pct> <mv>` (vibriert wie bisher), `cancel`.
    - Konsolentexte und `--once` wie oben.
  - `start.sh` und `stop.sh`: Texte wie oben.
- [ ] **Step 4: Prüfen.**

  Run: `for s in dash bash; do AKKU_DIR=module/files $s tests/akku_test.sh; done`

  Expected: zweimal `PASS …`.
- [ ] **Step 5: Committen** (`feat(module): send protocol 2, English console messages`). Branch pushen und Entwurfs-PR „v6: three languages, public release“ anlegen.

  Expected: In der CI sind ShellCheck und Unit tests grün. Die Gerätetests laufen in Task 6.

### Task 3: App wertet Protokoll 2 aus und schreibt die Texte

**Files:**
- Modify: `android/app/src/main/kotlin/io/github/philpav/fallbackbatterygauge/Update.kt`, `UpdateReceiver.kt`, `Notifier.kt`, `android/app/src/main/AndroidManifest.xml` (Labels → `@string`)
- Create: `android/app/src/main/res/values/strings.xml`, `values-de/strings.xml`, `values-zh-rCN/strings.xml`
- Test: `android/app/src/test/kotlin/io/github/philpav/fallbackbatterygauge/UpdateTest.kt`, neu `StringsTest.kt`

**Interfaces:**
- Produces (Kotlin, `Update.kt`):
  ```kotlin
  enum class Cable { NONE, CHARGING, IDLE }
  enum class Reason { LOW, EMPTY }
  enum class Verdict { NO_NEED, SOON, NOW }
  sealed interface Update {
      data class Status(val pct: Int, val mv: Int, val cable: Cable) : Update { val failed: Boolean } // pct !in 0..100 || mv <= 0
      data class Warn(val reason: Reason, val pct: Int, val mv: Int) : Update
      data object Cancel : Update
      data class Legacy(val warn: Boolean, val pct: Int, val title: String, val text: String) : Update // from module v5
  }
  fun parseUpdate(kind: String?, pct: Int, mv: Int, cable: String?, reason: String?, title: String?, text: String?): Update?
  fun verdict(pct: Int): Verdict          // >= 40 NO_NEED, >= 20 SOON, else NOW
  fun iconText(update: Update): String    // Status: Zahl, "?" wenn failed; Warn und Legacy-Warnung: "!"; Legacy-Status: iconText(pct); Cancel: ""
  fun formatVolt(mv: Int, decimalSeparator: String): String // c = (mv + 5) / 10 → "3,98 V"
  ```
  - Bleiben: `iconText(pct: Int)`, `textScale`, `STATUS_TIMEOUT_MS`, `WARN_TIMEOUT_MS`. `Kind` und die alte `data class Update` entfallen.
  - `parseUpdate`:
    - `cancel` ergibt `Cancel`.
    - `status`/`warn` mit `title != null` ergibt `Legacy` (`text ?: ""`).
    - Unbekanntes oder fehlendes `cable` ergibt `NONE`, unbekannter oder fehlender `reason` ergibt `LOW`.
    - Unbekannte oder fehlende `kind` ergibt `null`.
- Produces (Ressourcen-Schlüssel, Texte genau laut Spec-Tabelle):
  - `app_name`, `permission_update_label`, `channel_status`, `channel_warnings`, `decimal_separator` (en `.`, de `,`, zh `.`).
  - `status_title` (`%1$d` pct, `%2$s` Bewertung), `verdict_no_need`, `verdict_soon`, `verdict_now`.
  - `status_text` (`%1$s · %2$s · %3$s` = Spannung, Kabel, Uhrzeit), `cable_none`, `cable_charging`, `cable_idle`.
  - `failed_title`, `failed_text` (`%1$s` Uhrzeit).
  - `warn_low_title` (`%1$d`), `warn_low_text` (`%1$s` Spannung, `%2$s` Uhrzeit).
  - `warn_empty_title`, `warn_empty_text` (`%1$s` Spannung, `%2$s` Uhrzeit).
  - Ein Prozentzeichen ist im Text `%%`, zum Beispiel `Akku ca. %1$d %% · %2$s`.

- [ ] **Step 1: Tests schreiben.**
  - `UpdateTest.kt` neu:
    - `status_protocol2`: `parseUpdate("status", 70, 3980, "charging", null, null, null) == Update.Status(70, 3980, Cable.CHARGING)`.
    - `status_unknownCable_isNone` (`"foo"` und `null`).
    - `status_failed_whenPctMinus1`: `Status(-1, -1, NONE).failed`.
    - `status_failed_whenMvMissing`: `parseUpdate("status", 70, -1, "none", …)` ist `failed`.
    - `warn_low`, `warn_empty`, `warn_unknownReason_isLow`.
    - `cancel_ignoresExtras`.
    - `legacy_statusWithTitle`: `Legacy(false, 35, "Akku ca. 35 % · bald laden", "3,79 V · lädt · 18:26")`.
    - `legacy_warnWithTitle`.
    - `unknownKind_isNull`, `missingKind_isNull`.
    - `verdict_boundaries`: 100/40 → `NO_NEED`, 39/20 → `SOON`, 19/0 → `NOW`.
    - `iconText_byUpdate`: `"35"`, `"?"`, `"!"`, `"!"`, `"100"`.
    - `formatVolt_separators`: `(4021, ",")` → `"4,02 V"`, `(4025, ".")` → `"4.03 V"`, `(3995, ",")` → `"4,00 V"`, `(3980, ".")` → `"3.98 V"`.
    - Behalten: `iconText_inRange`, `iconText_unknown`, `textScale_byLength`, `timeoutIs90Minutes`, `warnTimeoutIs15Minutes`.
  - `StringsTest.kt` liest die drei `src/main/res/values*/strings.xml` mit `javax.xml.parsers`:
    - `sameKeysInAllLanguages`.
    - `samePlaceholdersInAllLanguages`: Menge der `%\d+\$[ds]` je Schlüssel gleich.
    - `noBarePercent`: jedes `%` ist `%%` oder `%n$d`/`%n$s`.
    - `appNames`: en `Fallback Battery Gauge`, de `Akkuanzeige`, zh `电量估算`.
    - `decimalSeparators`: en `.`, de `,`, zh `.`.
- [ ] **Step 2: Pushen und die CI beobachten.**

  Run: `git push && gh run watch $(gh run list --branch feat/v6-i18n --limit 1 --json databaseId --jq '.[0].databaseId')`

  Expected: Der Job „Android app“ scheitert, mit `Unresolved reference` bei `Update.Status` und fehlenden Ressourcendateien.
- [ ] **Step 3: Umsetzen.**
  - Typen und Funktionen in `Update.kt` laut Interface, dazu die drei `strings.xml`.
  - `UpdateReceiver` liest zusätzlich `mv` (`getIntExtra("mv", -1)`), `cable` und `reason`.
  - `Notifier`:
    - Kanalnamen aus `R.string.channel_*`.
    - Texte aus den Ressourcen, Uhrzeit über `android.text.format.DateFormat.getTimeFormat(ctx).format(Date())`.
    - Spannung über `formatVolt(mv, ctx.getString(R.string.decimal_separator))`.
    - `Legacy` zeigt `title`/`text` unverändert.
    - Fehlmessung: `failed_title` und `failed_text`.
  - Manifest: `android:label="@string/app_name"`, Berechtigungs-Label `@string/permission_update_label`.
- [ ] **Step 4: CI prüfen.**

  Run: wie Step 2.

  Expected: Alle Jobs grün, das Artefakt `app-apk` ist signiert. Im Log steht derselbe SHA-256 wie im README.
- [ ] **Step 5: Committen** (`feat(app): protocol 2 and texts in en, de, zh-CN`) und pushen.

### Task 4: Sprachwahl über das App-Symbol

**Files:**
- Create: `android/app/src/main/kotlin/io/github/philpav/fallbackbatterygauge/LanguageActivity.kt`, `android/app/src/main/res/xml/locales_config.xml`, `android/app/src/main/res/mipmap-anydpi/ic_launcher.xml` (adaptives Symbol aus `ic_app`, weißer Hintergrund)
- Modify: `AndroidManifest.xml`, `Update.kt`, `Notifier.kt`
- Test: `UpdateTest.kt`

**Interfaces:**
- Consumes: `Notifier` aus Task 3.
- Produces:
  - `fun appLocaleOrNull(read: () -> List<Locale>): Locale?`: das erste Element; `null` bei leerer Liste oder Exception.
  - Im `Notifier` wird jeder Kontext für Texte zu `localized(context)`.
    - Ist `appLocaleOrNull { LocaleManager.applicationLocales }` nicht `null`, entsteht ein `createConfigurationContext` mit diesem Locale, sonst bleibt der Kontext unverändert.
    - Das gilt immer, nicht erst bei Bedarf (Ruling: spart eine Runde CI und Gerät, falls Android die App-Sprache im Receiver nicht anwendet).

- [ ] **Step 1: Tests schreiben.** `appLocaleOrNull_first` (`listOf(Locale.ENGLISH)` → `ENGLISH`), `appLocaleOrNull_empty_isNull`, `appLocaleOrNull_throwing_isNull` (Lambda wirft `IllegalStateException`).
- [ ] **Step 2: Pushen.** Expected: CI scheitert mit `Unresolved reference: appLocaleOrNull`.
- [ ] **Step 3: Umsetzen.**
  - `appLocaleOrNull` und `localized()`.
  - `locales_config.xml` mit `en`, `de`, `zh-CN`. Im Manifest `android:localeConfig="@xml/locales_config"` und `android:icon="@mipmap/ic_launcher"`.
  - `LanguageActivity`:
    - `exported="true"`, Intent-Filter `MAIN`/`LAUNCHER`, Theme `@android:style/Theme.NoDisplay`.
    - In `onCreate` startet sie `Settings.ACTION_APP_LOCALE_SETTINGS` mit `Uri.fromParts("package", packageName, null)`.
    - Bei `ActivityNotFoundException` startet sie stattdessen `Settings.ACTION_APPLICATION_DETAILS_SETTINGS` mit derselben Uri.
    - Danach sofort `finish()`, ebenfalls in `onCreate`.
- [ ] **Step 4: CI prüfen.** Expected: alles grün, APK signiert.
- [ ] **Step 5: Committen** (`feat(app): choose the language from the app icon`) und pushen.

### Task 5: Modulpaket für andere Geräte

**Files:**
- Modify: `module/module.prop`, `.github/workflows/ci.yml` (Job `unit`: zusätzlich `tests/check_customize.sh` und `tests/check_meta.sh` mit `$TEST_SHELL`)
- Create: `module/customize.sh`, `update.json`, `tests/check_customize.sh`, `tests/check_meta.sh`

**Interfaces:**
- Produces:
  - `module.prop`:
    - `name=Fallback Battery Gauge`, `version=6`, `versionCode=6`, `author=philpav`.
    - `updateJson=https://raw.githubusercontent.com/philpav/fallback-battery-gauge/main/update.json`.
    - `description=Estimates the battery level from the real cell voltage (PMIC) when the phone cannot read an aftermarket battery's fuel gauge. Shows it in the status bar (companion app in the release) and shuts down cleanly at 3.40 V.`
  - `update.json`:
    ```json
    {"version": "v6", "versionCode": 6,
     "zipUrl": "https://github.com/philpav/fallback-battery-gauge/releases/download/v6/fallback-battery-gauge-v6.zip",
     "changelog": "https://raw.githubusercontent.com/philpav/fallback-battery-gauge/main/CHANGELOG.md"}
    ```
  - `customize.sh`:
    - Prüft `${AKKU_SYSROOT:-/sys}/bus/iio/devices/iio:device0/` auf `in_voltage_pm8550b_vbat_sns_qbg_input`, `in_current_pm8550b_ichg_fb_input` und `in_current_pm8550b_iin_fb_input` (`[ -e ]`).
    - Fehlt einer, gibt es `ui_print "! Unsupported device: PMIC channel <name> not found."` und `ui_print "! 不支持此设备：未找到 PMIC 通道 <name>。"`.
    - Danach `abort "! See Supported devices: https://github.com/philpav/fallback-battery-gauge#supported-devices"`.

- [ ] **Step 1: Tests schreiben.**
  - `tests/check_customize.sh` definiert `ui_print` (gibt aus) und `abort` (gibt `ABORT <msg>` aus, `exit 1`) und lädt `module/customize.sh` mit `.` in einer Subshell mit `AKKU_SYSROOT` auf ein `mktemp -d`.
    - Fall „alle drei vorhanden“: Exit 0, kein `ABORT`.
    - Fall „`iin` fehlt“: Exit 1, die Ausgabe enthält `in_current_pm8550b_iin_fb_input` und `ABORT`.
    - Ausgabe am Ende `PASS n` oder `FAIL …`.
  - `tests/check_meta.sh` prüft mit `sed`/`grep` (ohne `jq`) die genauen Werte aus dem Interface:
    - `versionCode` in `update.json` und `module.prop` gleich;
    - `"version": "v<version>"`;
    - die `zipUrl` aus `version`;
    - `changelog` und `updateJson` wie oben;
    - `author=philpav`.
- [ ] **Step 2: Laufen lassen.**

  Run: `dash tests/check_customize.sh; dash tests/check_meta.sh`

  Expected: beide FAIL, weil `customize.sh` und `update.json` fehlen.
- [ ] **Step 3: Umsetzen** laut Interface, dazu die CI-Schritte.
- [ ] **Step 4: Prüfen.**

  Run: `for s in dash bash; do $s tests/check_customize.sh && $s tests/check_meta.sh; done && sh scripts/build.sh`

  Expected: `PASS` viermal, `dist/fallback-battery-gauge-v6.zip` enthält `customize.sh`.
- [ ] **Step 5: Committen** (`feat(module): install check, update.json, English metadata`), pushen, CI grün.

### Task 6: Gerätetests und Umstieg auf dem Handy

**Files:**
- Modify: `tests/app_test.sh`

**Interfaces:**
- Consumes: Protokoll 2 (Task 2), Texte (Task 3), `LanguageActivity` (Task 4), `customize.sh` (Task 5).

- [ ] **Step 1: Nutzer schließt das Handy an.** Expected: `adb devices` zeigt das Gerät.
- [ ] **Step 2: `tests/app_test.sh` auf Protokoll 2 umstellen.**
  - Zu Beginn die App-Sprache sichern (`cmd locale get-app-locales $P`), am Ende wiederherstellen. Leere Sprache heißt Handysprache, Befehl `cmd locale set-app-locales $P --locales ""`; vorher auf dem Gerät ausprobieren.
  - Je Sprache `de`, `en`, `zh-CN`: `set-app-locales`, dann ein Status mit `--ei pct 35 --ei mv 3790 --es cable charging`. Erwartet in `rec`:
    - de: `Akku ca. 35 % · bald laden` und `3,79 V · lädt`, Kanalname `Akkustand`;
    - en: `Battery approx. 35% · charge soon` und `3.79 V · charging`, Kanalname `Battery level`;
    - zh: `电量约 35% · 请尽快充电` und `3.79 V · 正在充电`, Kanalname `电量`.
    - Den Kanalnamen in `dumpsys notification` als `mId='status_v2', mName=<Name>` suchen.
  - In `en`:
    - Fehlmessung (`pct -1 mv -1`) ergibt `Battery: reading failed`.
    - `warn low 15 3713` ergibt id 2, Kanal `warnings`, `Battery almost empty: approx. 15%`.
    - `warn empty` ergibt `Battery empty: shutting down in 1 minute`.
  - v5-Nachricht `--es kind status --ei pct 35 --es title "LEGACY 35" --es text x` ergibt `LEGACY 35`.
  - Die Fälle p, p2 und m1–m5 bleiben, ihre Broadcasts nutzen Protokoll 2.
  - Neu:
    - `cmd package query-activities -a android.intent.action.MAIN -c android.intent.category.LAUNCHER` enthält `$P/`.
    - `am start -W -n $P/.LanguageActivity`: In `dumpsys activity activities` enthält die oberste Activity `Locale` (Androids Sprachseite). Danach `input keyevent KEYCODE_HOME`.
- [ ] **Step 3: Gegen die installierte App v5 laufen lassen.**

  Run: `sh scripts/device-test.sh`

  Expected:
  - FAIL in `app_test.sh` (Sprachen, Launcher) und in `akkuanzeige_test.sh` e). Die App v5 zeigt Protokoll 2 ohne Text.
  - Alles andere ist grün, auch die neuen n, n2 und o aus Task 2.
- [ ] **Step 4: App v6 aus der CI des Branches installieren und erneut prüfen.**

  Run: `sh scripts/install-app.sh && sh scripts/device-test.sh`

  Expected: `ALL PASS`. Scheitert nur der englische oder chinesische Fall, liegt es an der App-Sprache im Receiver: die Logs und `localized()` aus Task 4 prüfen.
- [ ] **Step 5: Modul v6 installieren.** `device-test.sh` hat die v6-Skripte schon ins Live-Verzeichnis gelegt; das Modul selbst wirkt erst beim nächsten Neustart.

  Run: `sh scripts/install-device.sh`

  Expected: Die Ausgabe von `ksud` zeigt kein `Unsupported device` (echter Test von `customize.sh`).

  Danach prüfen:

  ```sh
  printf '%s\n' 'cd /data/local/tmp/akkuanzeige; sh start.sh; tail -2 log.csv; cat akkuanzeige.out' | adb shell su
  ```

  Expected: `already running` oder `started (PID …)`, eine Zeile in `log.csv` von dieser Minute, keine Fehlermeldung.
- [ ] **Step 6: Nutzer prüft von Hand.**
  - Tipp auf das App-Symbol öffnet die Sprachauswahl mit Deutsch, English und 中文（简体）.
  - Mit English kommt innerhalb einer Minute ein englischer Text.
  - Danach zurück auf „Systemsprache“.
  - Weiter erst nach seiner Bestätigung.
- [ ] **Step 7: Committen** (`test: device tests for protocol 2, languages and the app icon`) und pushen.

### Task 7: Dokumentation

**Files:**
- Modify: `README.md`, `CHANGELOG.md`
- Create: `README.zh-CN.md`

- [ ] **Step 1: README anpassen.**
  - Ganz oben ein Link „中文说明: README.zh-CN.md“.
  - Einleitung: App-Name je Sprache und „texts in English, German and Simplified Chinese“ statt „user-facing texts are in German“.
  - Neue Abschnitte:
    - `## Supported devices`, vor „Requirements“:
      - der Prüfbefehl `ls /sys/bus/iio/devices/iio:device0/ | grep pm8550b`;
      - getestet nur auf dem Edge+ 2023 (`rtwo`); moto X40 / Edge 40 Pro vermutlich passend, aber ungeprüft;
      - die Tabelle stammt von einer Zelle;
      - die Installation bricht ohne die Kanäle ab.
    - `## Language`: folgt dem Handy, Tipp auf das App-Symbol öffnet Androids Sprachauswahl, der App-Name folgt immer der Handysprache.
    - `## Disclaimer`: eigene Gefahr (das Modul fährt das Handy herunter), Laden bis 4,52 V bei Nachbau-Zellen nicht bewertet, kein zugesagter Support.
  - „Install“: Updates meldet der Root-Manager über `update.json`; App und Modul zusammen aktualisieren.
  - „How the estimate works“: Broadcast-Beispiel auf Protokoll 2.
  - FAQ: Eintrag „How do I change the language?“.
  - Troubleshooting:
    - englische Konsolentexte aus Task 2;
    - `--once` gibt `approx. … · <cable>` aus;
    - `Kabel steckt, lädt NICHT` wird zu „`plugged in, NOT charging`“ (mit Hinweis auf die übrigen Sprachen);
    - `app … missing`, `battery readable again: display stopped`.
  - Deutsche Kurzfassung: Sprache und App-Symbol ergänzen.
- [ ] **Step 2: `README.zh-CN.md` schreiben.**
  - Oben der Hinweis „本文由 Claude 翻译，尚未经母语者审校，欢迎指正。“.
  - Abschnitte: 功能, 估算原理, 支持的设备, 安装, 语言, 常见问题, 故障排除, 免责声明, 许可证.
  - Für Entwicklerteile auf `README.md` verweisen.
- [ ] **Step 3: `CHANGELOG.md`, Eintrag `[6] - <Datum>`.**
  - Added: Sprachen de/en/zh-CN, App-Symbol für die Sprachwahl, Installationsprüfung, `updateJson`.
  - Changed: Protokoll 2, englische Konsolentexte, Modulname/-beschreibung.
  - Compatibility: App v6 zeigt v5-Nachrichten.
- [ ] **Step 4: Prüfen.**

  Run:

  ```sh
  grep -n -E 'fehlt|beendet|gestartet|Kabel steckt' README.md
  for f in README.md README.zh-CN.md; do grep -o '](#[^)]*)' "$f" | sort -u; done
  ```

  Expected: Deutsche Konsolentexte tauchen nur noch in der Kurzfassung auf. Zu jedem Anker gibt es eine Überschrift, von Hand gegen `grep '^#' <datei>` abgeglichen.
- [ ] **Step 5: Committen** (`docs: languages, supported devices, disclaimer, Chinese README`) und pushen.

### Task 8: Release v6

- [ ] **Step 1: Alles lokal prüfen.**

  Run:

  ```sh
  AKKU_DIR=module/files dash tests/akku_test.sh
  dash tests/check_customize.sh
  dash tests/check_meta.sh
  PERSONAL_PATTERN=… sh scripts/check-personal-data.sh
  ```

  Expected: `PASS`, `PASS`, `PASS`, `OK`. Die CI des Branches ist grün.
- [ ] **Step 2: Lokal zusammenführen und taggen.** `git checkout main && git merge --ff-only feat/v6-i18n && git tag -a v6 -m "v6: three languages (de, en, zh-CN), install check, update.json"`.
- [ ] **Step 3: Erst nur den Tag pushen.**

  Run: `git push origin v6`, danach den Release-Lauf mit `gh run watch` verfolgen.

  Expected: `gh release view v6 --json assets --jq '.assets[].name'` zeigt `fallback-battery-gauge-v6.zip`, `fallback-battery-gauge-app-v6.apk` und `SHA256SUMS`.
- [ ] **Step 4: Dann `main` pushen.**

  Run: `git push origin main`

  Expected: `gh pr view --json state` zeigt `MERGED`, weil GitHub den PR erkennt, sobald seine Commits auf `main` liegen.

### Task 9: Letzte Prüfung und Veröffentlichung

- [ ] **Step 1: Persönliche Daten prüfen.**

  Run:

  ```sh
  PERSONAL_PATTERN=… sh scripts/check-personal-data.sh --releases
  gh pr list --state all --json number,author,body --jq '.[] | "\(.number) \(.author.login)"'
  ```

  Expected: `OK`. Alle PRs sind von `philpav`, kein Fund in den PR-Texten (Body mit `PERSONAL_PATTERN` durchsuchen).
- [ ] **Step 2: Öffentlich schalten.** Nutzer um ausdrückliches OK bitten, dann:

  Run: `gh repo edit philpav/fallback-battery-gauge --visibility public --accept-visibility-change-consequences`
- [ ] **Step 3: Erreichbarkeit prüfen.**

  Run:

  ```sh
  curl -s https://raw.githubusercontent.com/philpav/fallback-battery-gauge/main/update.json
  curl -sI <zipUrl> | head -1
  ```

  Expected: `"versionCode": 6`, und für das Zip `HTTP/2 302`.
- [ ] **Step 4: Projektordner nachziehen.** In `../CLAUDE.md` ergänzen: Repo öffentlich, v6, drei Sprachen, App-Symbol, altes Repo `fallback-battery-gauge-old` (archiviert), Git-Name `philpav`. Im Projekt-Repo deutsch committen.
- [ ] **Step 5: XDA-Text anbieten.** Dem Nutzer einen kurzen englischen Nachtrag mit Repo-Link vorschlagen. Posten tut er selbst.
- [ ] **Step 6: Lokale Sicherung entfernen.** Den Nutzer fragen, ob das Bundle aus Task 1 Step 2 gelöscht werden darf. Es enthält den alten Verlauf.
