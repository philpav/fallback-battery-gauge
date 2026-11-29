# Statusleisten-App Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Eine kleine Android-App zeigt den geschätzten Akkustand als Zahl im Statusleisten-Symbol und übernimmt die ganze Akkuanzeige-Benachrichtigung. Modul v5 spricht die App statt Termux an.

**Architecture:**
- Das Root-Skript des Moduls bleibt das Gehirn: Messung, Schätzung, Warnungen, Herunterfahren und Protokoll.
- Statt Termux schickt es jede Minute einen expliziten Broadcast an einen Receiver der App.
- Die App hat keinen Bildschirm. Sie wandelt die Extras in ein Anzeigemodell um (reine Kotlin-Logik, JVM-getestet), zeichnet die Zahl als Bitmap-Symbol und postet die Benachrichtigung.
- Gebaut wird nur in GitHub Actions, weil es lokal kein JDK und kein SDK gibt.

**Tech Stack:**
- Kotlin, Android Gradle Plugin 9.5.3 (eingebaute Kotlin-Unterstützung), Gradle 9.9.3 per Wrapper, JDK 21 (Temurin).
- compileSdk/targetSdk 37, minSdk 33, JUnit 4.13.2.
- Keine weiteren Abhängigkeiten, kein AndroidX.
- POSIX-Shell (mksh/toybox) für Modul und Gerätetests, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-11-29-statusleisten-app-design.md`

## Global Constraints

- **Paket:** `io.github.philpav.fallbackbatterygauge`. **App-Name:** „Akkuanzeige“.
- **Receiver:** `.UpdateReceiver`, Action `io.github.philpav.fallbackbatterygauge.UPDATE`, `exported="true"`, `directBootAware="true"`.
  - Er ist geschützt durch die Berechtigung `io.github.philpav.fallbackbatterygauge.permission.UPDATE` (`protectionLevel="signature"`).
- **Berechtigungen:** nur `POST_NOTIFICATIONS`. Kein `INTERNET`, keine Activity, `allowBackup="false"`.
- **Broadcast-Extras:**
  - `kind` (String: `status` | `warn` | `cancel`),
  - `pct` (Int, `-1` = unbekannt),
  - `title` (String),
  - `text` (String).
- **Gesendet wird immer** als root mit
  ```
  am broadcast -f 0x20 -n io.github.philpav.fallbackbatterygauge/.UpdateReceiver -a io.github.philpav.fallbackbatterygauge.UPDATE
  ```
- **Benachrichtigungen:**
  - Status: ID `1`, Kanal-ID `status`, Name „Akkustand“, `IMPORTANCE_LOW`, ongoing, nur einmal alarmieren, `setTimeoutAfter(5_400_000)` (90 min).
  - Warnung: ID `2`, Kanal-ID `warnings`, Name „Warnungen“, `IMPORTANCE_HIGH` mit Ton.
  - Sichtbarkeit: `VISIBILITY_PUBLIC`.
- **Symboltext:** `pct` in 0..100 wird als Zahl angezeigt, sonst `?`. Weiße Schrift, transparenter Grund. Textgröße: 0,8 × Symbolhöhe, ab 3 Zeichen 0,6 ×.
- **Vibration** bleibt im Skript: `cmd vibrator_manager synced oneshot 800`.
- **Version:**
  - Die App liest `versionCode`/`version` aus `module/module.prop`. Es gibt eine gemeinsame Version, diese Lieferung ist **5**.
  - Release-Assets: `fallback-battery-gauge-v5.zip`, `fallback-battery-gauge-app-v5.apk`, `SHA256SUMS`.
- **Signatur:**
  - PKCS#12, Alias `release`, ein Passwort für Speicher und Schlüssel.
  - CI-Secrets: `SIGNING_KEYSTORE_BASE64`, `SIGNING_PASSWORD`.
  - Lokale Sicherung: `../Signaturschluessel/fallback-battery-gauge-release.p12` (außerhalb des Repos). Passwort im macOS-Schlüsselbund unter Dienst `fallback-battery-gauge release key`.
  - **Nie ausgeben oder committen.**
- **Gemeinsame Regeln:**
  - Commits mit noreply-Adresse (Repo-Konfiguration besteht) und Trailer `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
  - Gearbeitet wird auf dem Branch `feat/statusbar-app` mit einem Draft-PR, damit CI bei jedem Push läuft.
  - Gerätetests: `sh scripts/device-test.sh` (adb + su). Neustarts des Handys nur nach Zustimmung des Nutzers.

## Review Focus

1. **Neustart, noch nicht entsperrt:** Die Benachrichtigung muss trotzdem erscheinen (`directBootAware`). Test: `app_test` p prüft das Manifest-Flag im Gerät. Die echte Probe kommt in Task 4 beim nächsten Neustart, den der Nutzer auslöst.
2. **App nie gestartet oder zwangsweise gestoppt:** Der Broadcast muss trotzdem ankommen (`-f 0x20`). Test: `app_test` m3.
3. **Absender ohne Root** (ADB-Shell, fremde App) muss ignoriert werden. Test: `app_test` m2.
4. **Umlaute und Sonderzeichen** (`ö`, `·`, `–`, `%`) müssen unverändert ankommen. Test: `app_test` m1.
5. **App fehlt oder `am` schlägt fehl:** Das Skript läuft weiter, Warnvibration und Herunterfahren funktionieren. Test: `akkuanzeige_test` k2.

---

### Task 1: Android-Projekt, Anzeige-Logik, CI-Job

**Files:**
- Create: `android/settings.gradle.kts`, `android/build.gradle.kts`, `android/gradle.properties`, `android/gradle/libs.versions.toml`
- Create: `android/gradlew`, `android/gradlew.bat`, `android/gradle/wrapper/gradle-wrapper.jar`, `android/gradle/wrapper/gradle-wrapper.properties`
- Create: `android/app/build.gradle.kts`, `android/app/src/main/AndroidManifest.xml` (zunächst ohne Receiver)
- Create: `android/app/src/main/kotlin/io/github/philpav/fallbackbatterygauge/Update.kt`
- Test: `android/app/src/test/kotlin/io/github/philpav/fallbackbatterygauge/UpdateTest.kt`
- Modify: `.github/workflows/ci.yml` (neuer Job `android`), `.github/dependabot.yml` (Ökosystem `gradle`, Verzeichnis `/android`), `.gitignore` (`/android/**/build/`, `/android/.gradle/`, `/android/local.properties`)

**Interfaces:**
- Produces (`Update.kt`):
  - `enum class Kind { STATUS, WARN, CANCEL }`
  - `data class Update(val kind: Kind, val iconText: String, val title: String, val text: String)`
  - `fun parseUpdate(kind: String?, pct: Int, title: String?, text: String?): Update?` gibt bei unbekanntem oder fehlendem `kind` `null` zurück. Fehlender `title` wird `"Akkuanzeige"`, fehlender `text` wird `""`.
  - `fun iconText(pct: Int): String`
  - `fun textScale(iconText: String): Float`
  - `const val STATUS_TIMEOUT_MS: Long = 5_400_000L`
- Produces: CI-Job `android` (läuft in `android/`) mit `./gradlew --no-daemon testReleaseUnitTest assembleRelease`.

- [ ] **Step 1: Branch und Draft-PR anlegen**

```bash
git switch -c feat/statusbar-app && git push -u origin feat/statusbar-app
gh pr create --draft --title "Status bar app replaces Termux (v5)" --body "Implements docs/superpowers/plans/2026-11-29-statusleisten-app.md"
```
Expected: PR-URL wird ausgegeben.

- [ ] **Step 2: Gradle-Wrapper 9.9.3 ohne lokales Gradle holen und prüfen**
  - `gradlew`, `gradlew.bat` und `gradle/wrapper/gradle-wrapper.jar` aus `https://raw.githubusercontent.com/gradle/gradle/v9.9.3/` laden.
  - Die SHA-256 der JAR muss in der Menge aller `wrapperChecksumUrl`-Werte aus `https://services.gradle.org/versions/all` vorkommen. Das ist dieselbe Prüfung wie bei `wrapper-validation`.
  - `gradle-wrapper.properties` bekommt `distributionUrl=https\://services.gradle.org/distributions/gradle-9.9.3-bin.zip` und `distributionSha256Sum` aus `gradle-9.9.3-bin.zip.sha256`.
  - `chmod 755 android/gradlew`.

Expected: Die Checksumme kommt in der Liste vor (Skript gibt `wrapper jar OK` aus).

- [ ] **Step 3: Projekt anlegen**
  - Dateien wie oben. Der Versionskatalog setzt `agp = "9.5.3"` und `junit = "4.13.2"`.
  - `app/build.gradle.kts` wendet nur `com.android.application` an (eingebautes Kotlin von AGP 9).
  - Weitere Einstellungen: `namespace`/`applicationId` = Paket, `compileSdk = 37`, `targetSdk = 37`, `minSdk = 33`.
  - `versionCode`/`versionName` kommen aus `../module/module.prop` (`versionCode`, `version`), gelesen als UTF-8 mit `java.util.Properties`.
  - Das Manifest enthält vorerst nur `<application android:label="Akkuanzeige" android:allowBackup="false">` und `POST_NOTIFICATIONS`.

- [ ] **Step 4: Tests schreiben, Stubs mit falschen Werten**

`UpdateTest.kt` (JUnit 4). Die Stubs in `Update.kt` geben `null`, `""` bzw. `0f` zurück, damit die Tests **scheitern statt nicht zu kompilieren**:
```kotlin
@Test fun status_withValues() = assertEquals(Update(Kind.STATUS, "35", "Akku ca. 35 % · bald laden", "3,79 V · lädt · 18:26"), parseUpdate("status", 35, "Akku ca. 35 % · bald laden", "3,79 V · lädt · 18:26"))
@Test fun warn() = assertEquals(Kind.WARN, parseUpdate("warn", 15, "Akku fast leer: ca. 15 %", "x")?.kind)
@Test fun cancel_ignoresExtras() = assertEquals(Kind.CANCEL, parseUpdate("cancel", -1, null, null)?.kind)
@Test fun unknownKind_isNull() = assertNull(parseUpdate("STATUS", 35, "t", "x"))
@Test fun missingKind_isNull() = assertNull(parseUpdate(null, 35, "t", "x"))
@Test fun missingTitleAndText_defaults() = assertEquals(Update(Kind.STATUS, "35", "Akkuanzeige", ""), parseUpdate("status", 35, null, null))
@Test fun iconText_inRange() { assertEquals("0", iconText(0)); assertEquals("35", iconText(35)); assertEquals("100", iconText(100)) }
@Test fun iconText_unknown() { assertEquals("?", iconText(-1)); assertEquals("?", iconText(101)) }
@Test fun textScale_byLength() { assertEquals(0.8f, textScale("5")); assertEquals(0.8f, textScale("35")); assertEquals(0.8f, textScale("?")); assertEquals(0.6f, textScale("100")) }
@Test fun timeoutIs90Minutes() = assertEquals(90L * 60 * 1000, STATUS_TIMEOUT_MS)
```

- [ ] **Step 5: CI-Job `android` ergänzen**
  - `ci.yml`, Job `android`, `defaults.run.working-directory: android`.
  - Schritte:
    1. `actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1`
    2. `gradle/actions/wrapper-validation@8da46b539cd8fe6ab27ca75128919a18d757604c # v6.4.1`
    3. `actions/setup-java@d1374f8ac74474200d16ef8ecee22c7ae7a51880 # v6.3.0` (temurin, 21)
    4. `gradle/actions/setup-gradle@8da46b539cd8fe6ab27ca75128919a18d757604c # v6.4.1`
    5. `./gradlew --no-daemon testReleaseUnitTest assembleRelease`
  - Ohne Signatur-Secrets entsteht ein unsigniertes APK. Das reicht für diesen Task.

- [ ] **Step 6: Push, RED beobachten**

Run: `git push` und dann `gh run watch` für den CI-Lauf des Branches.
Expected: Job `android` FAIL in `testReleaseUnitTest`, und zwar wegen der Assertions (zum Beispiel `expected:<35> but was:<>`), nicht wegen Build-Fehlern. Bei Build-Fehlern zuerst den Aufbau korrigieren. Reicht das eingebaute Kotlin nicht, `org.jetbrains.kotlin.android` 2.4.21 ergänzen und als Ruling ins Protokoll.

- [ ] **Step 7: `Update.kt` implementieren, Push, GREEN**

Expected: alle CI-Jobs grün, Job `android` mit 10 bestandenen Tests.

- [ ] **Step 8: Commit** (falls nicht schon mit den Pushes geschehen)

```bash
git commit -m "feat(app): Android project with display model and CI job"
```

### Task 2: Signatur, Receiver und Benachrichtigung, Gerätetest

**Files:**
- Create: `android/app/src/main/kotlin/io/github/philpav/fallbackbatterygauge/UpdateReceiver.kt`, `Notifier.kt`, `android/app/src/main/res/drawable/ic_app.xml` (einfaches Akku-Vektorsymbol für die App-Liste)
- Modify: `android/app/src/main/AndroidManifest.xml` (Berechtigung, Receiver), `android/app/build.gradle.kts` (Release-Signatur aus Umgebung)
- Modify: `.github/workflows/ci.yml` (Signatur-Secrets, Artefakt `app-apk`)
- Create: `tests/app_test.sh` (Gerät)
- Create: `scripts/install-app.sh`

**Interfaces:**
- Consumes: `parseUpdate`, `iconText`, `textScale`, `STATUS_TIMEOUT_MS`, `Kind` aus Task 1.
- Produces:
  - `class UpdateReceiver : BroadcastReceiver` nach den Global Constraints. `STATUS` postet ID 1, `WARN` postet ID 2, `CANCEL` entfernt beide, `null` wird ignoriert.
  - `object Notifier { fun show(context: Context, update: Update); fun cancelAll(context: Context) }` legt die Kanäle bei jedem Aufruf an (idempotent).
  - CI-Artefakt `app-apk` mit `app-release.apk`.
  - `scripts/install-app.sh [apk]`: ohne Argument das Artefakt `app-apk` des letzten erfolgreichen CI-Laufs des aktuellen Branches laden (`gh run download`), dann `adb install -r` und `pm grant io.github.philpav.fallbackbatterygauge android.permission.POST_NOTIFICATIONS` als root.

- [ ] **Step 1: Signaturschlüssel erzeugen und hinterlegen (einmalig)**
  - Mit `openssl`: RSA 4096, selbstsigniert, 10000 Tage, CN „Fallback Battery Gauge“, PKCS#12 mit Alias `release`. Das Passwort kommt aus `openssl rand -base64 32` und steht nur in einer Variable.
  - `gh secret set SIGNING_KEYSTORE_BASE64` und `gh secret set SIGNING_PASSWORD` per stdin.
  - Sicherung nach `../Signaturschluessel/`, Passwort per `security add-generic-password -U -s "fallback-battery-gauge release key" -a philpav -w`.
  - PEM-Zwischendateien löschen, SHA-256-Zertifikatfingerabdruck ausgeben.

Expected: `gh secret list` zeigt beide Namen. Die `.p12` liegt außerhalb des Repos, `git status` ist sauber.

- [ ] **Step 2: Gerätetest schreiben (`tests/app_test.sh`)**

Der Test läuft als root auf dem Gerät. `P=io.github.philpav.fallbackbatterygauge`, `S="am broadcast -f 0x20 -n $P/.UpdateReceiver -a $P.UPDATE"`. Vor jedem Fall: `$S --es kind cancel`.
  - **p:** `dumpsys package $P` zeigt den Receiver als direct-boot-aware (`grep -i 'directBoot'`). Die App ist installiert.
  - **m1:** `$S --es kind status --ei pct 35 --es title "Akku ca. 35 % · kein Laden nötig" --es text "3,79 V · lädt · 18:26"`. Danach `cmd notification list` mit `|$P|1|`. In `dumpsys notification --noredact` steht die Zeichenkette `kein Laden nötig` und `typ=BITMAP` innerhalb des Datensatzes von `$P`.
  - **m2:** derselbe Status-Broadcast über `su 2000 -c "$S …"` (ADB-Shell-UID) führt zu **keiner** Benachrichtigung.
  - **m3:** `am force-stop $P`, dann m1 senden. Die Benachrichtigung ist da.
  - **m4:** `$S --es kind warn --ei pct 15 --es title "Akku fast leer: ca. 15 %" --es text "Jetzt laden"` ergibt `|$P|2|`, Kanal `warnings`.
  - **m5:** `$S --es kind cancel` hinterlässt keine `|$P|`-Einträge.
  - Jede Einzelprüfung zählt einmal: p 1, m1 3 (Liste, Umlaut, Bitmap), m2 bis m5 je 1, zusammen 8. Ausgabe: `PASS n` bzw. `FAILED x, PASS y`, wie in den anderen Tests.

- [ ] **Step 3: RED auf dem Gerät**

Run: `adb push tests/app_test.sh /data/local/tmp/akkuanzeige/ && echo "sh /data/local/tmp/akkuanzeige/app_test.sh" | adb shell su`
Expected: `FAILED 6, PASS 2`. p, die drei Prüfungen von m1, m3 und m4 scheitern, weil die App fehlt. m2 und m5 bestehen trivial.

- [ ] **Step 4: Receiver, Notifier, Manifest und Signatur implementieren**
  - Das Symbol ist ein `Bitmap` der Größe 24 dp (`resources.displayMetrics`). Der Text ist fett, weiß, zentriert, mit der Größe `textScale(...)` × Höhe. Eingesetzt wird es per `Icon.createWithBitmap`.
  - Release-Signatur nur, wenn `SIGNING_KEYSTORE` gesetzt ist (`storeType "pkcs12"`).
  - CI dekodiert das Secret nach `$RUNNER_TEMP/release.p12`, setzt `SIGNING_KEYSTORE`/`SIGNING_PASSWORD` und lädt das Artefakt `app-apk` hoch (`if-no-files-found: error`).

- [ ] **Step 5: Push, CI grün, APK installieren, GREEN auf dem Gerät**

Run: `git push`, `gh run watch`, `sh scripts/install-app.sh`, dann den Gerätetest wie in Step 3.
Expected: CI grün, `apksigner`-Fingerabdruck = Step 1, `app_test` `PASS 8`. Den Nutzer bitten, kurz zu bestätigen, dass in der Statusleiste „35“ steht. Danach `$S --es kind cancel`.

- [ ] **Step 6: Commit**

```bash
git commit -m "feat(app): root-only update receiver with number icon, release signing"
```

### Task 3: Modul v5: Skripte auf die App umstellen

**Files:**
- Modify: `module/files/akku_lib.sh` (`termux_uid_from`/`termux_ready` entfernen, `APP_PKG=io.github.philpav.fallbackbatterygauge` ergänzen)
- Modify: `module/files/akkuanzeige.sh` (Termux-Teil `TP`/`TUID`/`TENV`/`termux_up`/`tx` durch `app()` ersetzen, Fehlmessung sendet `pct -1`)
- Modify: `module/files/stop.sh` (statt `termux-notification-remove`: `am broadcast … --es kind cancel`)
- Modify: `module/module.prop` (`version=5`, `versionCode=5`, Beschreibung ohne Termux, Hinweis „braucht die App Akkuanzeige“)
- Modify: `tests/akku_test.sh` (6 Termux-Prüfungen samt Testordner entfernen), `tests/akkuanzeige_test.sh` (Fake-`am`, e, k2), `scripts/device-test.sh` (`check_termux` raus, `app_test` rein)
- Delete: `tests/check_termux.sh`
- Modify: `.github/workflows/release.yml` (APK bauen, signieren, als `fallback-battery-gauge-app-v<N>.apk` anhängen), `scripts/install-device.sh` (danach `install-app.sh`), `README.md`, `CHANGELOG.md` (`## [5]`)

**Interfaces:**
- Consumes: Broadcast-Vertrag und `install-app.sh` aus Task 2.
- Produces:
  - `app <kind> <pct> <titel> <text>` in `akkuanzeige.sh` (`am broadcast` laut Global Constraints, Ausgabe nach `/dev/null`, nie blockierend: `timeout 15`).
  - Beim Start (nicht `--once`): Ist `pm path $APP_PKG` leer, kommt einmalig die Ausgabe `App $APP_PKG fehlt – keine Benachrichtigungen (Vibration und Herunterfahren laufen weiter)`.

- [ ] **Step 1: Tests anpassen (RED)**
  - `mkfakebin` legt zusätzlich ein Fake-`am` an, das `am $*` in `calls` protokolliert.
  - **e:** Nach einem echten Lauf steht in `cmd notification list` `|io.github.philpav.fallbackbatterygauge|1|`. Aufräumen per `kind cancel`.
  - **k2:** wie k, aber das Fake-`am` schreibt eine Fehlermeldung und endet mit `exit 1`. Ausgabe `Akku leer – Handy wird heruntergefahren`, genau einmal `svc power shutdown`, Vibration vorher.
  - **k:** Prüft zusätzlich, dass `calls` eine Zeile `am broadcast … --es kind warn` **vor** `svc power shutdown` enthält.
  - **akku_test:** Die Prüfungen „uid aus pm“, „uid leer“ und die vier „ready …“ entfallen (erwartet: `PASS 53`).

Run: `sh scripts/device-test.sh`
Expected:
- FAIL e (Termux postet, nicht die App) und FAIL k (kein `am`-Aufruf).
- k2 PASS oder FAIL. Beides ist zulässig, k2 ist ein Wächter.
- Alles andere PASS.

- [ ] **Step 2: Skripte umstellen (GREEN)**

Run: `sh scripts/device-test.sh`
Expected: `ALL PASS` mit akku_test `PASS 53`, akkuanzeige_test `PASS 15` (bisher 11, plus 1 in k, plus 3 in k2), check_stop `PASS 2`, check_module PASS und app_test `PASS 8`.

- [ ] **Step 3: Release-Workflow, Doku, ShellCheck**
  - `release.yml`: Java/Gradle wie im CI-Job `android`, `assembleRelease` signiert, APK umbenennen, in `SHA256SUMS` aufnehmen.
  - README:
    - Voraussetzungen ohne Termux, mit App.
    - Installation von Modul **und** APK.
    - Signatur-Fingerabdruck.
    - Ein Satz, dass Termux nicht mehr gebraucht wird.
  - CHANGELOG: `## [5] - <Datum>` mit Added (App, Zahl in der Statusleiste, funktioniert vor dem Entsperren) und Removed (Termux-Abhängigkeit).

Run: ShellCheck wie in CI (`--severity=warning`) und `AKKU_DIR=module/files sh tests/akku_test.sh` lokal (dash/bash).
Expected: keine Warnungen, `PASS 53`.

- [ ] **Step 4: Push, CI grün, Commit**

```bash
git commit -m "feat(module): v5 talks to the status bar app instead of Termux"
```
Expected: alle CI-Jobs grün.

### Task 4: Umstellung am Handy, Freigabe und Release v5

**Files:**
- Modify: Projekt-Doku außerhalb des Repos: `../CLAUDE.md` (Modulabschnitt: App statt Termux), `../Akkutausch-2026-11-28/AKKU-BERICHT.md` (Abschnitt 6d: Nachtrag v5)

- [ ] **Step 1: v4 sauber stoppen.** Die alte `stop.sh` auf dem Gerät entfernt dabei die Termux-Benachrichtigungen.

Run: `echo "sh /data/local/tmp/akkuanzeige/stop.sh" | adb shell su`
Expected: `gestoppt`. In `cmd notification list` steht kein `akku_status` von `com.termux` mehr.

- [ ] **Step 2: v5 installieren und starten**

Run: `sh scripts/install-device.sh` (Modul + App), dann `scripts/device-test.sh`. Der letzte Schritt `check_module` startet die Anzeige.
Expected:
- `ALL PASS`.
- Die laufenden Skripte entsprechen dem Modul v5 (`cmp` gegen `/data/adb/modules_update/akkuanzeige/files/`).
- `cmd notification list` zeigt `|io.github.philpav.fallbackbatterygauge|1|`.

- [ ] **Step 3: Live-Bestätigung durch den Nutzer**
  - Er schaut aufs Handy: Zahl in der Statusleiste, Text in der Benachrichtigung, still.
  - Den Nutzer fragen, ob PR mergen und v5 veröffentlichen.

Expected: Zustimmung des Nutzers.

- [ ] **Step 4: Mergen, taggen, Release prüfen**

```bash
gh pr ready && gh pr merge --squash --delete-branch
git switch main && git pull && git tag -a v5 -m "v5: status bar app replaces Termux" && git push origin v5
```
Expected:
- Release `v5` mit `fallback-battery-gauge-v5.zip`, `fallback-battery-gauge-app-v5.apk` und `SHA256SUMS`.
- Die Release-APK hat denselben Signatur-Fingerabdruck wie die installierte. Ein `adb install -r` der Release-APK gelingt ohne Deinstallation.

- [ ] **Step 5: Projekt-Doku nachziehen und lokal committen** (Projekt-Repo, nicht GitHub).

- [ ] **Step 6: Direct-Boot-Probe** (Review Focus 1). Beim nächsten Neustart, den der Nutzer selbst auslöst, prüft er vor dem Entsperren, ob die Zahl erscheint. Das Ergebnis kommt in den Bericht. Kein Neustart ohne Zustimmung.
