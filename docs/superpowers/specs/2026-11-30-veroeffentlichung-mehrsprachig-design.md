# Veröffentlichung und Mehrsprachigkeit (v6): Design

Stand: 30.11.2026. Vom Nutzer entschieden:
- Ansatz A: Die App schreibt die Texte.
- Der App-Name wird je Sprache angezeigt.
- Öffentlich erscheint nur der GitHub-Name „philpav“, kein Vor- oder Nachname.
- Die Sprache stellt man von Hand über ein App-Symbol ein, das Androids Sprachauswahl öffnet (Variante A).
- Nachtrag 30.11. abends, nach dem Fehlerbefund vom selben Tag:
  - Nur noch eine Benachrichtigung (Korrektur „Zahl fehlt“).
  - Früher herunterfahren unter Last.
  - Das App-Symbol öffnet einen eigenen Einstellungsbildschirm.
  - Eine Ladegrenze und das Herunterfahren lassen sich dort ein- und ausschalten, und die Grenzen sind einstellbar.
  - Alles kommt in v6. Siehe den Abschnitt „Nachtrag: Korrekturen und Einstellungen“.

## Zweck

Das Repo soll öffentlich werden, damit andere mit demselben Problem etwas davon haben. Das Problem: Nach dem Einbau eines Nachbau-Akkus kann das Handy die Ladestandsanzeige des Akkus nicht lesen. Android zeigt dann feste 60 % und fährt bei leerem Akku nie herunter.

Wer davon profitieren kann, sind Handys mit dem PMIC PM8550B (Snapdragon 8 Gen 2), vor allem:
- Motorola Edge+ 2023 / Edge 40 Pro (`rtwo`);
- das chinesische Schwestermodell moto X40. Ein Beitrag auf Coolapk beschreibt genau diesen Fehler.

Deshalb braucht es Englisch und vereinfachtes Chinesisch. Die Sprache soll sich von Hand einstellen lassen. Die Veröffentlichung darf weder den vollen Namen noch die private Mail-Adresse des Nutzers zeigen.

## Ziele, Nicht-Ziele, Anti-Ziele

- **Ziele:**
  - Alle Texte für Nutzer gibt es auf Deutsch, Englisch und vereinfachtem Chinesisch. Bei jeder anderen Handysprache ist die App englisch.
  - Die Sprache folgt dem Handy. Von Hand stellt man sie über die eingebaute App-Sprache von Android ein. Ein Tipp auf das App-Symbol öffnet diese Seite direkt.
  - Der App-Name ist je Sprache verschieden.
  - Ein öffentliches Repo ohne den vollen Namen und ohne die private Mail-Adresse, weder im Verlauf noch in Pull Requests, Tags oder Dateien.
  - Die Installation bricht auf Geräten ohne die nötigen Messkanäle mit einer klaren Meldung ab.
  - Der Root-Manager meldet neue Versionen selbst (`updateJson`).
  - Das README enthält Haftungsausschluss, unterstützte Geräte und die Spracheinstellung. Dazu kommt ein chinesisches README.
- **Nicht-Ziele:**
  - ~~Ein eigener Einstellungsbildschirm in der App.~~ Durch den Nachtrag überholt: Es gibt jetzt einen, siehe unten.
  - Ein übersetzter Modulname im Root-Manager. `module.prop` hat nur einen Text.
  - Unterstützung weiterer Geräte oder eine automatische Einmessung.
  - Übersetzungen von Entwicklerteilen, `CHANGELOG.md` und `docs/superpowers/`.
  - Neue Werte für die Modulkennung `akkuanzeige`, die Pfade unter `/data/local/tmp/akkuanzeige/` oder den Paketnamen `io.github.philpav.fallbackbatterygauge`.
- **Anti-Ziele:**
  - Der volle Name oder die private Mail-Adresse taucht irgendwo im öffentlichen Repo auf.
  - Beim Umstieg auf dem Handy des Nutzers fällt die Anzeige länger als ein paar Minuten aus, oder es braucht einen Neustart. Laut Geräteregeln wird von Neustarts abgeraten, solange der Akku nicht lesbar ist.
  - Bei gemischten Versionen (Modul v5 mit App v6 oder umgekehrt) zeigt die App nichts oder Unsinn.
  - Der Signaturschlüssel wechselt. Dann gäbe es keine Updates ohne Deinstallation mehr.

## Ansätze

### Wo die Texte entstehen

| | Ansatz | Entscheidung |
|---|---|---|
| **A** | **Die App schreibt die Texte.** Das Skript schickt nur Zahlen und Kennungen. Die Texte liegen als Android-Ressourcen je Sprache vor. | **gewählt** (Nutzer): Es gibt eine einzige Stelle für Sprache und Texte, und die Spracheinstellung pro App ist in Android eingebaut. |
| B | Das Skript schreibt die Texte in drei Sprachen. Die Sprache wird über eine Datei oder einen Knopf im Root-Manager eingestellt. | verworfen: zwei Stellen für die Sprache (Kanalnamen der App, Texte des Skripts), und die Einstellung braucht Root |

### Wie der Verlauf sauber wird

Pull Request #1 im bestehenden Repo und seine Commits lassen sich auf GitHub nicht löschen. Seine Commits tragen den vollen Namen, und der Zusammenführungs-Commit `8b7c57a` trägt die private Mail-Adresse. GitHub hat ihn beim Zusammenführen auf der Website angelegt.

| | Ansatz | Entscheidung |
|---|---|---|
| **H1** | **Neues Repo mit umgeschriebenem Verlauf.** Das alte Repo wird umbenannt, bleibt privat und wird archiviert. | **gewählt** (meine Entscheidung): Der Verlauf und die Tags v4 und v5 bleiben erhalten, nichts vom Alten wird öffentlich. |
| H2 | Den Verlauf im bestehenden Repo umschreiben und mit Force-Push hochladen | verworfen: Über PR #1 bleiben die alten Commits samt Name und Mail-Adresse erreichbar. |
| H3 | Neues Repo mit einem einzigen frischen Commit | Rückfallebene, falls H1 scheitert. Dabei geht der Verlauf verloren. |

## Festgelegt

### Nachricht Skript → App (Protokoll 2)

```
am broadcast -f 0x20 -n <pkg>/.UpdateReceiver -a <pkg>.UPDATE \
  --es kind status|warn|cancel --ei pct <N> --ei mv <N> --es cable none|charging|idle --es reason low|empty
```

- `status` hat `pct`, `mv` und `cable`.
  - `pct` ist der gerundete Ladestand, `mv` die geglättete Spannung.
  - Bei einer Fehlmessung sind `pct` und `mv` beide `-1`.
  - `cable` übernimmt die bisherige Logik von `cable_state`: `none` = kein Kabel, `charging` = lädt (Kabel steckt, Status `Charging`, mehr als 100 mA), `idle` = Kabel steckt, lädt nicht.
- `warn` hat `reason`, `pct` und `mv`.
  - `low`: unter 20 %, wann gewarnt wird, ist unverändert.
  - `empty`: Herunterfahren in 1 Minute.
- `cancel` hat keine weiteren Angaben.
- **Keine Uhrzeit:** Die App nimmt die Uhrzeit des Empfangs. Sie formatiert sie nach der Sprache und der 12/24-Stunden-Einstellung des Handys (`DateFormat.getTimeFormat`).
- **Zusammenspiel mit v5:**
  - Bringt die Nachricht ein `title` mit, kommt sie von einem v5-Modul. Die App v6 zeigt dann `title` und `text` wie bisher.
  - Ein v6-Modul mit der App v5 zeigt die Zahl im Symbol, den Titel „Akkuanzeige“ und keinen Text. Das ist hinnehmbar. Das README sagt, dass Modul und App zusammen aktualisiert werden.

### Texte

Englisch ist die Grundsprache (`values/`), dazu kommen `values-de/` und `values-zh-rCN/`. Die chinesischen Texte hat Claude übersetzt, ein Muttersprachler hat sie noch nicht geprüft. Das README sagt das und bittet um Korrekturen.

| Zweck | Deutsch | Englisch | Chinesisch |
|---|---|---|---|
| App-Name | Akkuanzeige | Fallback Battery Gauge | 电量估算 |
| Kanal Status | Akkustand | Battery level | 电量 |
| Kanal Warnungen | Warnungen | Warnings | 警告 |
| Berechtigung (Label) | Akkuanzeige aktualisieren | Update the battery gauge | 更新电量估算 |
| Titel Status | Akku ca. %d % · %s | Battery approx. %d% · %s | 电量约 %d% · %s |
| Bewertung ≥ 40 % | kein Laden nötig | no need to charge | 无需充电 |
| Bewertung 20–39 % | bald laden | charge soon | 请尽快充电 |
| Bewertung < 20 % | jetzt laden | charge now | 立即充电 |
| Text Status | Spannung · Kabel · Uhrzeit | gleich | gleich |
| Kabel `none` | kein Kabel | not plugged in | 未连接充电器 |
| Kabel `charging` | lädt | charging | 正在充电 |
| Kabel `idle` | Kabel steckt, lädt NICHT | plugged in, NOT charging | 已连接，但未充电 |
| Titel Fehlmessung | Akku: Messung fehlgeschlagen | Battery: reading failed | 电量：读取失败 |
| Text Fehlmessung | Sensor nicht lesbar · Uhrzeit | sensor not readable · time | 传感器不可读 · 时间 |
| Titel Warnung `low` | Akku fast leer: ca. %d % | Battery almost empty: approx. %d% | 电量即将耗尽：约 %d% |
| Text Warnung `low` | Jetzt laden · Spannung · Uhrzeit | Charge now · … | 请立即充电 · … |
| Titel Warnung `empty` | Akku leer: Handy fährt in 1 Minute herunter | Battery empty: shutting down in 1 minute | 电量耗尽：1 分钟后关机 |
| Text Warnung `empty` | Zum Abbrechen Ladegerät anstecken · Spannung · Uhrzeit | Plug in a charger to cancel · … | 连接充电器可取消 · … |

- **Spannung:** zwei Nachkommastellen mit dem Dezimaltrennzeichen der Sprache, also „3,98 V“ auf Deutsch und „3.98 V“ auf Englisch und Chinesisch.
- **Bewertung:** Die Grenzen 40 und 20 wandern vom Skript in die App, als reine Kotlin-Logik mit Unit-Tests.
- **Kanalnamen:** Die App legt ihre Kanäle bei jeder Nachricht neu an. Ändert sich die Sprache, bekommen die Kanäle beim nächsten Mal den neuen Namen.

### Spracheinstellung

- Die App meldet über `localeConfig` ihre Sprachen (en, de, zh-CN).
- **Ein App-Symbol (Nutzer-Entscheidung, Variante A):** Android zeigt den Punkt „Sprache“ in den App-Einstellungen nur für Apps mit einem Eintrag in der App-Liste. Das prüft die AOSP-Funktion `AppLocaleUtil.canDisplayLocaleUi`.
  - Die App bekommt deshalb eine Launcher-Activity ohne eigene Oberfläche, zum Beispiel mit dem Theme `Theme.NoDisplay`.
  - Die Activity öffnet `Settings.ACTION_APP_LOCALE_SETTINGS` mit `package:<pkg>` und beendet sich sofort.
  - Name und Symbol sind die der App.
  - Nebenwirkung: Die App gilt nicht mehr als „nie benutzt“. Die `appops`-Ausnahme gegen den Entzug der Berechtigung bleibt trotzdem.
- **Risiko, als Erstes auf dem Gerät prüfen:** Die App hat keine Activity, und die Nachrichten kommen in einem Receiver an, auch vor dem ersten Entsperren. Dass die App-Sprache dort trotzdem gilt, ist noch nicht belegt. Geprüft wird es mit `cmd locale set-app-locales <pkg> --locales en`. Gilt sie nicht, setzt die App die Sprache selbst: Sie liest `LocaleManager.getApplicationLocales()` und erzeugt damit einen eigenen Kontext (`createConfigurationContext`).

### Skript und Modul

- `akkuanzeige.sh` sendet Protokoll 2 und enthält keine deutschen Texte mehr.
  - Die Meldungen in `akkuanzeige.out`, `start.sh` und `stop.sh` werden englisch.
  - `--once` gibt eine englische Zeile aus, zum Beispiel `approx. 70 % · 3.98 V · charging` oder `reading failed`.
  - Spalten und Inhalt von `log.csv` bleiben unverändert.
- `akku_lib.sh`:
  - `verdict` fällt weg.
  - `cable_state` liefert `none`, `charging` oder `idle`.
  - `fmt_volt` liefert einen Punkt als Dezimaltrennzeichen und dient nur noch `--once`.
- `module.prop`:
  - `name=Fallback Battery Gauge`, `author=philpav`, englische Beschreibung.
  - `version=6`, `versionCode=6`. Ohne „v“, denn der Release-Workflow prüft den Tag gegen `v$(version)`.
  - `updateJson=https://raw.githubusercontent.com/philpav/fallback-battery-gauge/main/update.json`.
- `update.json` im Wurzelverzeichnis des Repos:
  - Inhalt: `version`, `versionCode`, `zipUrl` (Download-Link des Release-Zips) und `changelog` (Raw-Link auf `CHANGELOG.md`).
  - Die CI prüft, dass `versionCode` mit `module.prop` übereinstimmt.
- **Neu `customize.sh`:** Fehlt einer der drei IIO-Kanäle, bricht die Installation mit `abort` ab. Die Meldung ist englisch und chinesisch und verweist auf den Abschnitt „Supported devices“ im README.

### Tests

- `tests/akku_test.sh`: Kennungen statt deutscher Texte. `fmt_volt` arbeitet mit Punkt als Dezimaltrennzeichen.
- `tests/akkuanzeige_test.sh`:
  - Das Fake-`am` prüft die Angaben von Protokoll 2 für Status, Fehlmessung und beide Warnungen.
  - `--once` wird mit den englischen Zeilen geprüft.
- `tests/app_test.sh` (Gerät):
  - Protokoll 2 in den drei Sprachen über `cmd locale set-app-locales`, jeweils mit Titel, Kabeltext und Kanalnamen.
  - Eine v5-Nachricht mit `title` wird weiter angezeigt.
  - Das App-Symbol existiert, also eine Launcher-Activity für das Paket (`cmd package query-activities` mit `MAIN`/`LAUNCHER`).
  - Ein Start der Activity öffnet die Sprachseite von Android.
  - Von Hand prüft der Nutzer einmal, dass dort die drei Sprachen zur Auswahl stehen.
  - Die bisherigen Prüfungen m1–m5 und p bleiben, angepasst an Protokoll 2.
  - Am Ende stellt der Test die vorherige App-Sprache wieder her.
- `UpdateTest.kt` (JVM):
  - Protokoll 2 und das alte Protokoll auslesen.
  - Bewertung an den Grenzen 19/20/39/40.
  - Spannung formatieren mit `Locale.GERMAN`, `Locale.US` und `Locale.SIMPLIFIED_CHINESE`.
  - Fehlmessung, unbekannte `kind`, fehlende Angaben.
- **Prüfung auf persönliche Daten:**
  - Sie läuft nur lokal, nicht in der CI.
  - Die Suchmuster (Vor- und Nachname, private Mail-Adresse) kommen aus einer Umgebungsvariable und stehen nie im Repo. Sonst stünde der Name ja wieder drin.
  - Gesucht wird in allen Commits (Autor, Committer, Nachricht, Dateiinhalt), in Tags samt Tagger und in den Release-Texten.
  - Erlaubt ist nur die Noreply-Adresse. Das Ergebnis muss leer sein.

### Dokumentation

- **README (englisch):**
  - Neue Abschnitte:
    - **Supported devices:** mit Prüfbefehl `ls /sys/bus/iio/devices/iio:device0/ | grep pm8550b`. Getestet ist nur das Edge+ 2023. Das moto X40 sollte passen, ist aber ungeprüft. Die Tabelle stammt von einer einzigen Zelle.
    - **Language:** Die Sprache folgt dem Handy. Ein Tipp auf das App-Symbol öffnet Androids Sprachauswahl für die App. Der App-Name folgt immer der Handysprache.
    - **Disclaimer:** Nutzung auf eigene Gefahr, weil das Modul das Handy herunterfährt. Ob Laden bis 4,52 V bei Nachbau-Zellen sicher ist, wurde nicht bewertet. Kein zugesagter Support.
  - Ein FAQ-Eintrag zur Sprache, der App-Name je Sprache und der Hinweis auf Updates über den Root-Manager.
  - Ganz oben ein Link auf `README.zh-CN.md`.
- **`README.zh-CN.md`:** Abschnitte für Nutzer: was es tut, wie es schätzt, unterstützte Geräte, Installation, Sprache, FAQ, Fehlersuche, Haftungsausschluss, Lizenz. Für Entwicklerteile verweist es auf das englische README. Oben steht ein Hinweis auf die Übersetzung.
- **Deutsche Kurzfassung:** bleibt und wird angepasst.
- **`CHANGELOG.md`:** neuer Eintrag `[6]`.
- **`LICENSE`:** `Copyright (c) 2026 philpav`.
- **`docs/superpowers/`:** bleibt deutsch. Die Specs nennen keinen Namen, das ist geprüft.

### Ablauf der Veröffentlichung

1. **GitHub-Konto:** Vor dem ersten Push schaltet der Nutzer „Keep my email addresses private“ und „Block command line pushes that expose my email“ ein.
2. **Verlauf lokal umschreiben.** Nach dem Willen des Nutzers („nur philpav“) verschwindet auch der Vorname:
   - Alle Commits bekommen als Autor und Committer `philpav <1005481+philpav@users.noreply.github.com>`.
   - In jedem Commit wird `LICENSE` auf `philpav` umgeschrieben, ebenso `author=` in `module/module.prop`.
   - Die annotierten Tags v4 und v5 werden mit `philpav` als Tagger neu erstellt und zeigen auf die neuen Commits.
   - Die lokale `user.name` ist `philpav`.
   - Werkzeug: `git filter-branch` mit `--env-filter` und `--tree-filter`, denn `git filter-repo` ist nicht installiert.
3. **Altes GitHub-Repo:** umbenennen in `fallback-battery-gauge-old`, privat lassen und archivieren. Nichts wird gelöscht. Ob es später weg soll, entscheidet der Nutzer.
4. **Neues Repo `philpav/fallback-battery-gauge`:**
   - Vorerst **privat**, mit Beschreibung und Themen, ohne Wiki, mit Issues.
   - Zuerst nur `main` pushen.
5. **Secrets:** Der Nutzer setzt `SIGNING_KEYSTORE_BASE64` und `SIGNING_PASSWORD` im neuen Repo selbst. Er bekommt die Befehle, Claude fasst den Schlüssel nicht an.
6. **Tags v4 und v5 pushen:** Der Release-Workflow baut beide Releases neu.
   - v4 enthält nur das Zip.
   - v5 enthält Zip und APK, signiert mit demselben Schlüssel.
   - Weil sich `module.prop` geändert hat, haben die Zips neue Prüfsummen. Das ist in Ordnung, denn die alten Releases waren nie öffentlich.
7. **v6 entwickeln:**
   - Auf einem Branch im neuen Repo, mit Entwurfs-PR und CI.
   - Zusammengeführt wird **lokal**, dann gepusht. Nie über den Knopf auf der Website.
8. **Handy des Nutzers:**
   - App v6 mit `adb install -r` installieren.
   - Modul v6 mit `ksud` installieren. Das wirkt erst beim nächsten Neustart, deshalb zusätzlich die Skripte ins Live-Verzeichnis kopieren und die Anzeige neu starten. Kein Neustart.
   - Der Nutzer prüft die Anzeige, auch nach einem Sprachwechsel.
9. **Release:** Tag v6 setzen, der Release wird gebaut.
10. **Letzte Prüfung:**
    - Die Prüfung auf persönliche Daten über alle Commits, Tags und Release-Texte.
    - `gh pr list` im neuen Repo darf nur PRs mit `philpav` zeigen.
11. **Öffentlich schalten:** nur mit ausdrücklichem OK des Nutzers.
12. **Danach, jeweils nur mit OK des Nutzers:**
    - Link im XDA-Beitrag ergänzen (postet der Nutzer).
    - `CLAUDE.md` im Projektordner anpassen (Repo-Name, v6, Sprache).

## Offen für den Bauenden

- Wie Formatierung und Ressourcen im Kotlin-Code aufgeteilt werden. Die reine Logik muss ohne Android-Ressourcen testbar bleiben.
- Feinschliff der chinesischen Formulierungen und der englischen `--once`-Zeile.
- Ob der Ordner `values-zh-rCN` oder `values-b+zh+Hans` heißt. Für eine vereinfacht-chinesische Handysprache aus China muss er greifen.
- In welcher Reihenfolge die Aufgaben laufen. Schritt 1–6 (neues Repo) muss vor der v6-Entwicklung fertig sein, weil die App nur in der CI gebaut wird.
- Die Form von `zipUrl` und wann `update.json` angepasst wird. Spätestens mit dem Tag muss die Datei auf `main` zur neuen Version passen.

## Nachtrag: Korrekturen und Einstellungen (30.11. abends)

### Anlass

Befund vom 30.11.:
- **Die Zahl fehlt in der Statusleiste,** sobald neben dem Status eine Warnung angezeigt wird.
  - Android 17 fasst die beiden Benachrichtigungen dann automatisch zur Gruppe `g:Aggregate_AlertingSection` zusammen (Flag `AUTOGROUP_SUMMARY`).
  - In der Statusleiste steht dann nur noch das allgemeine App-Symbol.
  - Am Gerät nachgestellt mit einer Test-Warnung.
- **Das saubere Herunterfahren kam unter starker Last spät.**
  - Die lastbereinigte Spannung lag schon um 19:24 unter 3,40 V. Der 5-Minuten-Durchschnitt fiel erst um 19:26 darunter, und abgeschaltet wurde um 19:27.
  - Um 19:26 lagen an den Kontakten nur noch 3,03 V an, bei 1,3 A.
- **Wunsch des Nutzers:** eine Ladegrenze und das Herunterfahren, beide in der App ein- und ausschaltbar, mit einstellbarer Grenze.

### Eine einzige Benachrichtigung

- Status und Warnung teilen sich die Benachrichtigungs-ID 1. Weil die App nie zwei Benachrichtigungen zugleich hat, gruppiert Android nichts.
- **Eine Warnung** postet ID 1 im Kanal `warnings` (mit Ton). Das Symbol zeigt dabei die Zahl, nicht mehr „!“. Ein veralteter Wert kann nicht stehen bleiben, denn der nächste Status ersetzt die Benachrichtigung ohnehin.
- **Der nächste Status** postet ID 1 wieder im Kanal `status_v2` (still, `setOnlyAlertOnce`).
- **Zeitlimit:** einheitlich 90 min. Das eigene Warn-Zeitlimit von 15 min entfällt.
- **`cancel`** entfernt ID 1 und, zum Aufräumen nach dem Update, die alte ID 2.
- **Risiko, auf dem Gerät prüfen:** Darf eine Benachrichtigung beim Aktualisieren den Kanal wechseln? Klingelt die Warnung, und bleibt der folgende Status still? Falls nicht, ist der Ersatzweg:
  - eine eigene Gruppe `akku` mit dem Status als Zusammenfassung (`setGroupSummary`) und der Warnung als Kind;
  - dazu `setGroupAlertBehavior(GROUP_ALERT_CHILDREN)`.

### Früher herunterfahren

- Für das Herunterfahren zählt die **ungeglättete**, lastbereinigte Spannung (OCV), nicht mehr der 5-Minuten-Durchschnitt.
  - Liegt sie in einem Durchlauf an oder unter der Grenze, kommt die Warnung „fährt in 1 Minute herunter“.
  - Im nächsten Durchlauf genauso: herunterfahren.
  - Einzelne Lastspitzen lösen also nichts aus, denn es braucht zwei Messungen in Folge.
- Mit den Werten vom 30.11. hätte das Skript um 19:25:44 abgeschaltet statt um 19:27:46. Damit gibt es einen Testfall mit genau diesen Messwerten.
- Für Anzeige und Prozentwert bleibt der Durchschnitt.

### Einstellungsbildschirm

Ein Tipp auf das App-Symbol öffnet ihn. Er ersetzt die Activity, die nur die Sprachseite öffnet. Er ist in den drei Sprachen übersetzt.

```
Akkuanzeige
──────────────────────────────────
Ladegrenze                  [ aus ]
  Laden anhalten bei   90 % (4,30 V) ▾
──────────────────────────────────
Bei leerem Akku herunterfahren [ an ]
  Herunterfahren bei       3,40 V   ▾
──────────────────────────────────
Sprache ändern  →
```

- **Ladegrenze:** Standard aus. Auswahl (mV, Anzeige % und V):
  - 4180 (≈ 80 %), 4240 (≈ 85 %), 4300 (≈ 90 %, Standard), 4385 (≈ 95 %).
  - Die Prozentangaben stammen aus der Tabelle des Moduls und stehen als feste Texte in der App.
- **Herunterfahren:** Standard an. Auswahl: 3300, 3350, 3400 (Standard), 3450, 3500 mV.
  - Beim Ausschalten fragt ein Dialog nach. Sinngemäß: „Ohne Herunterfahren läuft das Handy bis etwa 2,8 V und geht dann hart aus. Trotzdem ausschalten?“
- **Sprache ändern** öffnet Androids Sprachauswahl wie bisher geplant, mit derselben Ersatzlösung (App-Details).
- **Gespeichert wird** im gerätegeschützten Speicher der App, damit das Skript die Einstellungen auch vor dem ersten Entsperren lesen kann: `createDeviceProtectedStorageContext().filesDir/settings.conf`, auf dem Gerät `/data/user_de/0/io.github.philpav.fallbackbatterygauge/files/settings.conf`.
  - Format: Zeilen `schlüssel=wert`.
  - Schlüssel: `charge_limit_enabled=0|1`, `charge_limit_mv=<mV>`, `shutdown_enabled=0|1`, `shutdown_mv=<mV>`.
  - Atomar schreiben: erst eine temporäre Datei, dann umbenennen.
- **Die App hat weiter keine Internet-Berechtigung** und keine weiteren Berechtigungen.

### Skript: Einstellungen lesen

- Jeder Durchlauf liest `settings.conf`, Pfad überschreibbar mit `AKKU_SETTINGS` für die Tests.
- Werte werden streng geprüft:
  - `charge_limit_mv` muss in 4000–4400 liegen, `shutdown_mv` in 3200–3600, die Schalter müssen 0 oder 1 sein.
  - Fehlt die Datei, fehlt ein Schlüssel oder ist ein Wert ungültig, gilt für diesen Schlüssel der Standard: Ladegrenze aus, 4300, Herunterfahren an, 3400.
- **Herunterfahren aus:**
  - Kein `svc power shutdown`.
  - Stattdessen bei Unterschreiten der Grenze eine Warnung mit `reason empty_noshutdown` („Akku leer, automatisches Herunterfahren ist aus“). Sie kommt einmal und wird alle 10 Durchläufe wiederholt.

### Ladegrenze

- **Schalter:** `/sys/class/qcom-battery/charging_enabled` (`1` = laden, `0` = angehalten; am 30.11. auf dem Gerät gefunden, Wert 1).
  - **Versuch am Gerät (30.11. 19:48, mit OK des Nutzers):**
    - `0` stoppt den Ladestrom innerhalb von 5 s (`ichg` −1,46 A → 0).
    - Das Handy läuft weiter über USB (Eingang 0,5–1,3 A).
    - Android meldet abwechselnd `Not charging` und `Charging`. Das Skript darf sich deshalb nicht auf `status` verlassen, sondern merkt sich selbst, dass es angehalten hat.
    - `1` setzt das Laden fort, nach 25–30 s ist wieder der volle Strom erreicht.
    - Die Spannung fiel nach dem Anhalten in 30 s um 60 mV, das entspricht der I·R-Korrektur. 100 mV Abstand zwischen Anhalten und Weiterladen reichen.
    - Offen ist nur noch, welchen Wert der Schalter nach einem Neustart hat.
  - Was zu prüfen ist:
    1. Stoppt der Ladestrom?
    2. Läuft das Handy dabei weiter über USB?
    3. Kehrt `1` zurück?
    4. Welchen Wert hat der Schalter nach einem Neustart? Das prüft der Nutzer beim nächsten Neustart, den er ohnehin macht.
- **Logik je Durchlauf**, nur wenn die Ladegrenze an ist und der Schalter existiert:
  - Kabel steckt und die ungeglättete OCV ist ≥ Grenze: Schalter auf `0` (angehalten).
  - Angehalten und OCV ≤ Grenze − 100 mV: Schalter auf `1`.
  - Kabel ab: Schalter auf `1`.
- **Sicherheit: Der Schalter wird immer auf `1` gesetzt**
  - beim Start des Skripts;
  - in `stop.sh`, also auch beim Deinstallieren über `uninstall.sh`;
  - in `service.sh` vor dem Start;
  - bei der Selbstabschaltung;
  - wenn die Ladegrenze ausgeschaltet wird;
  - wenn die Messung fehlschlägt;
  - wenn die OCV unter 3700 mV liegt.
  - Die Anzeige darf das Laden nie dauerhaft blockiert zurücklassen.
- **Fehlt der Schalter** (anderes Gerät), schreibt das Skript einmal `charge limit not supported on this device` in `akkuanzeige.out` und ignoriert die Einstellung.
- **Anzeige:** Neuer Kabelzustand `limit` im Protokoll 2 (`--es cable limit`).

  | | Deutsch | Englisch | Chinesisch |
  |---|---|---|---|
  | Kabel `limit` | Ladegrenze erreicht, lädt nicht | charge limit reached, not charging | 已达充电上限，未充电 |

- **`log.csv`** bekommt **keine** neue Spalte. Der Zustand steht in `akkuanzeige.out`, wenn er wechselt: `charge limit: paused at <mV>` / `charge limit: resumed at <mV>`.

### Weitere neue Texte

| Zweck | Deutsch | Englisch | Chinesisch |
|---|---|---|---|
| Titel Warnung `empty_noshutdown` | Akku leer: bitte jetzt laden | Battery empty: charge now | 电量耗尽：请立即充电 |
| Text Warnung `empty_noshutdown` | Automatisches Herunterfahren ist aus · Spannung · Uhrzeit | Automatic shutdown is off · … | 自动关机已关闭 · … |
| Einstellungen: Titel Ladegrenze | Ladegrenze | Charge limit | 充电上限 |
| Einstellungen: Auswahl Ladegrenze | Laden anhalten bei | Stop charging at | 停止充电于 |
| Einstellungen: Titel Herunterfahren | Bei leerem Akku herunterfahren | Shut down when empty | 电量耗尽时关机 |
| Einstellungen: Auswahl Herunterfahren | Herunterfahren bei | Shut down at | 关机电压 |
| Einstellungen: Sprache | Sprache ändern | Change language | 更改语言 |
| Dialog Herunterfahren aus | Ohne Herunterfahren läuft das Handy bis etwa 2,8 V und geht dann hart aus. Trotzdem ausschalten? | Without shutdown the phone runs to about 2.8 V and then cuts out hard. Turn off anyway? | 关闭后，手机将一直运行到约 2.8 V 后强制断电。仍要关闭吗？ |
| Dialog: Ja / Abbrechen | Ausschalten / Abbrechen | Turn off / Cancel | 关闭 / 取消 |

### Tests (zusätzlich)

- **Shell, Unit:**
  - `settings_get <datei> <schlüssel> <standard> <min> <max>`: gültig, fehlt, ungültig, außerhalb des Bereichs.
  - `charge_action <an> <grenze> <ocv> <kabel> <angehalten>`: ergibt `pause`, `resume` oder `keep`, mit den Grenzfällen „Grenze“, „Grenze − 100“, „Kabel ab“ und „OCV < 3700“.
  - `shutdown_due` mit einstellbarer Grenze.
- **Shell, Integration** (Fake-Sysroot mit `class/qcom-battery/charging_enabled`):
  - Pause bei Erreichen der Grenze, Fortsetzen nach dem Abfall.
  - Bei `stop` wird der Schalter wieder `1`.
  - Die Messreihe vom 30.11. 19:22–19:27 führt zum Herunterfahren nach dem Durchlauf mit OCV 3295.
  - Bei ausgeschaltetem Herunterfahren gibt es kein `svc`, sondern eine Warnung `empty_noshutdown`.
- **App (JVM):**
  - Einstellungen lesen und schreiben (Format, Standardwerte).
  - Die Optionslisten enthalten die festgelegten Werte.
  - Die Texte vollständig in allen drei Sprachen (`StringsTest`).
- **Gerät:**
  - Warnung und Status nacheinander: immer nur eine Benachrichtigung, kein `AUTOGROUP_SUMMARY`, die Zahl steht im Symbol.
  - Die Warnung klingelt, der folgende Status bleibt still.
  - Der Einstellungsbildschirm öffnet sich über das App-Symbol.
  - Eine geänderte Einstellung kommt in `settings.conf` an.

### Rückfragen aus der Prüfung des Nachtrags (entschieden)

- **Das Skript stirbt, während das Laden angehalten ist** (SIGKILL, Absturz). Dann würde nichts den Schalter zurücksetzen. Entscheidung (Claude): **ein Wächter als Totmannschalter.**
  - Das Skript schreibt in jedem Durchlauf die Datei `$DIR/heartbeat`.
  - Wenn es das Laden anhält, startet es `guard.sh` losgelöst (`setsid`). Es darf immer nur einen Wächter geben (`guard.pid`, Prüfung wie bei `akku_running`).
  - Der Wächter prüft alle 60 s:
    - Ist der Schalter wieder `1`, beendet er sich.
    - Ist `heartbeat` älter als 180 s, setzt er den Schalter auf `1`, schreibt `guard: charging re-enabled (display not running)` in `akkuanzeige.out` und beendet sich.
  - Für die Tests lassen sich Abstände und Alter über `GUARD_INTERVAL` und `GUARD_MAX_AGE` setzen.
  - Restrisiko: Skript und Wächter werden beide hart beendet. Dann setzt erst `service.sh` beim nächsten Start den Schalter zurück. Das steht im README.
- **Schreiben von `1` scheitert, oder beim Zurücklesen steht weiter `0`:**
  - Das Skript schreibt eine Zeile in `akkuanzeige.out` und versucht es in jedem Durchlauf erneut.
  - Die Anzeige zeigt dann `idle` („Kabel steckt, lädt NICHT“). Das stimmt, und es braucht keine neuen Texte.
- **Gibt es andere Schreiber?** Am Gerät nur lesend geprüft (30.11.):
  - Die Ladesteuerung des ROMs (LineageOS „Charging control“, Dienst `vendor.lineage.health`) ist aus (`charging_control_enabled=0`).
  - Sie benutzt einen **anderen** Schalter: `/sys/module/qpnp_adaptive_charge/parameters/charging_enabled`.
  - Unser Schalter `/sys/class/qcom-battery/charging_enabled` gehört nur root.
  - Entscheidung (Claude): Das Skript liest den Schalter in jedem Durchlauf zurück. „Angehalten“ heißt: Das Skript hat angehalten **und** der Schalter steht auf `0`. Weicht der Schalter vom gewünschten Zustand ab, schreibt das Skript ihn neu und notiert es einmal in `akkuanzeige.out`.
  - Das README rät, die Ladesteuerung des ROMs ausgeschaltet zu lassen, weil sie Androids festen Wert von 60 % benutzt. Ebenso rät es von anderen Lade-Tools wie ACC ab.
- **Ob der Schalter überhaupt wirkt,** hat der Versuch am Gerät vom 30.11. 19:48 geklärt (siehe oben). Es gibt keine Schnittlinie für v6.
- **Messreihe für den Abschalt-Test** (`log.csv` vom 30.11., Spalten `v_mv`/`i_ma`, entladen, ohne Kabel):

  | Zeit | v_mv | i_ma |
  |---|---|---|
  | 19:19:41 | 3505 | 646 |
  | 19:20:43 | 3489 | 510 |
  | 19:21:43 | 3484 | 411 |
  | 19:22:43 | 3428 | 1951 |
  | 19:23:43 | 3402 | 1961 |
  | 19:24:44 | 3316 | 1678 |
  | 19:25:44 | 3218 | 1713 |
  | 19:26:44 | 3027 | 1280 |

  OCV mit R = 45 mΩ: 3534, 3512, 3502, 3515, 3490, 3391, 3295, 3084. Mit der neuen Regel kommt die Warnung beim Durchlauf mit 3391 und das Herunterfahren beim Durchlauf mit 3295.
