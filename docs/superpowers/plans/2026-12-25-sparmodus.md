# Strom sparen ab einem Ladestand, mit Extrem-Modus (v9) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Unter einstellbaren Schwellen spart das Handy in zwei Stufen, der Extrem-Modus lässt sich jederzeit von Hand schalten, und das Herunterfahren greift auch, wenn sich der Akku trotz Kabel entlädt.

**Architecture:**
- Neue Bibliothek `saver_lib.sh`: reine Entscheidungsfunktionen, eine Zustandsdatei und die Schalter. Jede Änderung steht vor dem Schalten in der Zustandsdatei, `saver_reset` nimmt alles daraus zurück.
- `akkuanzeige.sh` ruft am Ende jeder Messrunde einen Sparschritt auf, **nach** der Prüfung auf leeren Akku. Ein Weckruf durch `inotifyd` ruft nur den Sparschritt auf.
- Die App schreibt Einstellungen und Wünsche, zeigt den gemeldeten Zustand und bekommt eine Kachel.

**Tech Stack:** POSIX-Shell (mksh/toybox auf dem Gerät; CI: mksh, busybox ash, dash, bash), Kotlin ohne AndroidX (Build nur in der CI), adb + su.

**Spec:** `docs/superpowers/specs/2026-12-25-sparmodus-design.md`

## Global Constraints

- **Schlüssel und Standards:** `saver_enabled` 0, `saver_pct` 20, `extreme_enabled` 0, `extreme_pct` 10 (beide 5–50), `extreme_request` 0|1, `extreme_request_id` Unix-Sekunden.
- **Stufen:** ein bei Anzeige ≤ Schwelle, aus bei Anzeige ≥ Schwelle + 10. Spürbar geladen: einmal ≥ 1000 mA oder zweimal in Folge ≥ 300 mA netto. Danach Stufe 0 am Kabel, bis 5 Messungen in Folge netto entladen wird.
- **Bremsen:** `policy0` 1555200, `policy3` 1651200, `policy7` 1708800; Abschaltzeit höchstens 30000 ms; zurück auf `cpuinfo_max_freq`.
- **Extrem-Modus:** nur über den Anbieter `content://com.google.android.flipendo.api` als UID 2000, Modus 0|1|2 wie in der Spec.
- **Reihenfolge:** Ein: Bremsen, dann Extrem. Aus: Extrem, dann Bremsen.
- **Zeitlimit:** jeder neue Systemaufruf `timeout 5`.
- **Zähler, Glättung, `log.csv` und Ladegrenze** ändern sich nur in der Messrunde.
- **Protokoll:** Status zusätzlich `--es saver off|on|extreme --es extreme ok|unsupported|app_missing`; Warnung `empty_weak`; Hinweis `extreme_app_missing`.
- **Version:** `version=9`, `versionCode=9`, Tag `v9`. Commits auf Englisch, Autor `philpav`.
- **Rückfragen:** Hochladen, Installieren, Neustart und Veröffentlichen erst nach einem Ja des Nutzers. Commits bis dahin nur lokal vorbereitet.

## Review Focus

1. **Zwei schnelle Tipps bei leerem Akku** fahren das Handy nicht herunter und schreiben keine Zeile in `log.csv`. Task 4, `v5`.
2. **Der Nutzer ändert die Abschaltzeit während Stufe 1:** Sein Wert bleibt danach stehen. Task 3, `t3`.
3. **Der Anbieter antwortet nicht oder hat sich geändert:** Keine App ist pausiert, Stufe 1 läuft, die Schleife hängt nicht. Task 3, `x4`.
4. **Die Funktion wird in der App ausgeschaltet, während eine Stufe gilt:** Alles ist sofort zurück. Task 4, `v4`.
5. **Die Anzeige wird in Stufe 2 hart beendet:** Der Wächter pausiert keine App weiter. Task 5, `g13`.

---

### Task 1: Entladen trotz Kabel

**Files:** Modify `module/files/akku_lib.sh`, `module/files/akkuanzeige.sh`; Test `tests/akku_test.sh`, `tests/akkuanzeige_test.sh`

**Interfaces:**
- Produces: `net_charging <online> <iin_ma> <ichg_ma>` (Exit 0 = es wird netto geladen); `cable_state <online> <status> <iin_ma> [ichg_ma]`.

- [x] **Step 1: Tests schreiben** in `tests/akku_test.sh`:
  - `net_charging 1 447 -450` → 0; `1 447 -49` → 1; `1 447 496` → 1 (20.12.); `1 100 -450` → 1; `0 447 -450` → 1.
  - `cable_state 1 Charging 447 496` → `idle`; `1 Charging 2000 -2400` → `charging`; `1 Charging 2000` → `charging` (ohne viertes Argument wie bisher).
- [x] **Step 2:** `AKKU_DIR=module/files dash tests/akku_test.sh` → FAIL.
- [x] **Step 3: Umsetzen.** `CHG` kommt aus `net_charging`. Die Lastkorrektur bekommt als Richtung das Vorzeichen von `ICHG_MA`. Beim leeren Akku mit `ONLINE=1` heißt der Warngrund `empty_weak`, sonst `empty`.
- [x] **Step 4:** Tests laufen durch (dash und bash).
- [x] **Step 5: Gerätetests** in `tests/akkuanzeige_test.sh`: `mkfake` bekommt ein sechstes Argument `ichg_uA` (Standard 300000). `l` und alle Fälle „es lädt“ mit `-2000000`. Neu:
  - `l2`: 3,375 V, Kabel, `Charging`, 447 mA Eingang, +496 mA Akku → `svc power shutdown` nach zwei Runden, Warngrund `empty_weak`.
  - `l3`: dieselben Werte mit −400 mA Akku → kein Herunterfahren.

### Task 2: Entscheidung und Zustandsdatei

**Files:** Create `module/files/saver_lib.sh`, `tests/saver_test.sh`; Modify `tests/akku_test.sh` (ruft am Ende `saver_test.sh` mit derselben Shell auf, damit die CI es ohne Änderung am Workflow mitlaufen lässt)

**Interfaces:**
- Consumes: `is_num` aus `akku_lib.sh`; `SAVER_STATE` (Pfad der Zustandsdatei).
- Produces:
  - `charge_count <bisher> <online> <ichg_ma>` → 0..2 (2 = spürbar geladen)
  - `hyst <aktiv 0|1> <pct> <schwelle>` → 0|1
  - `saver_want <geladen> <von_hand> <pause> <extrem_aus> <l1> <l2>` → 0|1|2
  - `req_new <id> <letzte_id> <jetzt>` → Exit 0, wenn neu und höchstens 120 s alt
  - `st_get <k>`, `st_put <k> <v>`, `st_del <k>`, `saver_dirty` (Exit 0, wenn eine Änderung offen ist: `low_power`, `cpu`, `timeout`, `extreme`, `sticky_level`)

- [x] **Step 1: Tests schreiben:**
  - `charge_count`: `0 1 -1000` → 2; `0 1 -300` → 1; `1 1 -300` → 2; `1 1 -299` → 0; `1 0 -2000` → 0; `0 1 500` → 0.
  - `hyst`: `0 20 20` → 1; `0 25 20` → 0; `1 25 20` → 1; `1 30 20` → 0.
  - `saver_want`: geladen schlägt alles (`1 1 0 0 1 1` → 0); von Hand schlägt Pause (`0 1 1 0 0 0` → 2); Pause (`0 0 1 0 1 1` → 0); Extrem aus (`0 0 0 1 1 1` → 1, `0 0 0 1 0 1` → 0); nur L2 → 2; nur L1 → 1; nichts → 0.
  - `req_new`: gleiche Nummer → nein; 121 s alt → nein; neu → ja; `0 0 x` → nein.
  - Zustandsdatei: Schreiben, Überschreiben, Löschen; `xoff`, `hold` und `req` gelten nicht als offene Änderung.
- [x] **Step 2:** FAIL. **Step 3:** umsetzen. **Step 4:** PASS mit dash und bash.

### Task 3: Schalter und Rücknahme

**Files:** Modify `module/files/saver_lib.sh`; Test `tests/saver_test.sh`

**Interfaces:**
- Consumes: Task 2; überschreibbar für Tests: `CPUFREQ`, `FL_PREFS`, `SAVER_STATE`, Befehle über `PATH`.
- Produces:
  - `brakes_on <online>`, `brakes_off`; `lp_get` → 0|1
  - `fl_installed`, `fl_state` → `on|off|none`, `fl_mode` → 0|1|2, `fl_app_listed`
  - `ex_on` → Exit 0 läuft, 1 Fehler, 2 eigene App fehlt; `ex_off [modus]` → Exit 0 = aus
  - `sticky_clear <vom_modul 0|1>`
  - `saver_reset` → Exit 0, wenn nichts mehr offen ist

- [x] **Step 1: Attrappen** in `tests/saver_test.sh`: `settings` (Werte als Dateien), `cmd` (`power set-mode` setzt `low_power` und `low_power_sticky`, am „Kabel“ ohne Wirkung), `content` (Modus, `flipendo_state`, abschaltbar), `dumpsys`, `pm`, `su`, `timeout`.
- [x] **Step 2: Tests:**
  - `t1` Bremsen an: `low_power` 1, Prozessor 1555200/1651200/1708800, Abschaltzeit 30000. `t2` aus: alles wie vorher, Zustandsdatei ohne offene Änderung.
  - `t3` Abschaltzeit während der Stufe auf 120000 → bleibt 120000. `t4` vorher 15000 → bleibt durchgehend 15000.
  - `t5` am Kabel: `low_power` bleibt 0, die übrigen Bremsen wirken. `t6` Energiesparmodus war schon an → bleibt nach `brakes_off` an.
  - `t7` fehlende Frequenzstufe → dieser Kern bleibt unberührt.
  - `x1` `ex_on` → Zustand `on`; `ex_off` → `off`, Modus wie vorher (0 und 2 geprüft). `x2` Modus vorher 1: nach `ex_off` wieder 1. `x3` eigene App fehlt in der Liste → Exit 2, kein Aufruf mit Modus 1. `x4` Anbieter antwortet nicht → Exit 1, nichts offen.
  - `s1` `sticky_clear`: `low_power_sticky` 0, Schlüssel `…_auto_disable_level` danach wieder wie vorher (fehlend und mit Wert 80). `s2` Nutzer hat „Deaktivieren ab 90 %“ aus und das Modul war es nicht → unverändert.
  - `r1` `saver_reset` nach Stufe 2 → alles zurück, `hold`/`xoff`/`req` bleiben. `r2` Anbieter antwortet beim ersten Mal nicht → Exit 1, `extreme` bleibt offen, zweiter Aufruf räumt auf.
- [x] **Step 3:** umsetzen, PASS mit dash und bash.

### Task 4: Einbau in die Anzeige

**Files:** Modify `module/files/akkuanzeige.sh`, `module/files/akku_lib.sh` (nur `DIR`-Standard), `tests/akkuanzeige_test.sh`, `scripts/device-test.sh`

**Interfaces:**
- Consumes: Tasks 1–3.
- Produces: Umgebungsvariablen `SAVER_STATE` (Standard `$DIR/saver.state`), `AKKU_MODDIR` (Standard `/data/adb/modules/akkuanzeige`); Statuszeile mit `--es saver … --es extreme …`.

- [x] **Step 1: Skript-Tests in einem eigenen Ordner.** `DIR="${AKKU_DIR:-/data/local/tmp/akkuanzeige}"` in den Gerätetests; `device-test.sh` legt für die Tests ohne echte App `/data/local/tmp/akkuanzeige-test` an, damit die laufende Anzeige unberührt bleibt.
- [x] **Step 2: Gerätetests** mit Attrappen, `INTERVAL` wie angegeben:
  - `v1` Automatik an, 20 %, Messwert 3,72 V → `cmd power set-mode 1`, Status `--es saver on`. `v2` danach 3,90 V → `saver off`, alles zurück.
  - `v3` Extrem ab 10 %, 3,68 V → `saver extreme`. Laden mit −2000 mA → nach einer Runde `saver off`.
  - `v4` Stufe 1 gilt, `saver_enabled=0` schreiben, `INTERVAL=30` → innerhalb von 3 s alles zurück.
  - `v5` 3,35 V, `INTERVAL=30`, zehnmal die Einstellungsdatei mit neuem Wunsch schreiben → kein `svc power shutdown`, genau eine Zeile in `log.csv`, Zustand folgt dem letzten Wunsch.
  - `v6` von Hand ein bei 80 % → `saver extreme` innerhalb von 3 s; von Hand aus → `saver off`.
  - `v7` Nutzer schaltet `low_power` in Stufe 1 aus → alles zurück, `hold` gesetzt, nächste Runde bleibt Stufe 0.
  - `v8` Datei `remove` im Modulordner → alles zurück, danach keine Stufe mehr.
  - `v9` fünf Fehlmessungen in Stufe 1 → alles zurück.
- [x] **Step 3: Umsetzen.** Messrunde wie bisher, Sparschritt als letzter Teil vor dem Warten, `notify` erneut nur bei geändertem Zustand. Warten mit `inotifyd` und `read -t`; kommt `read` dreimal in unter einer Sekunde ohne Ereignis zurück, weiter mit `sleep`.
- [x] **Step 4:** alle Gerätetests laufen im eigenen Ordner durch.

### Task 5: Wächter, Stoppen, Booten, Entfernen

**Files:** Modify `module/files/guard.sh`, `module/files/stop.sh`, `module/service.sh`, `module/uninstall.sh`; Test `tests/guard_test.sh`, `tests/check_stop.sh`; Create `tests/check_uninstall.sh`

- [x] **Step 1: Tests:**
  - `g13` keine Anzeige, offene Änderung in der Zustandsdatei, freies Laden → Wächter ruft `saver_reset` auf und endet. `g14` Variante `none` mit offener Änderung → dasselbe. `g15` Anzeige läuft, Stufe gilt → Wächter läuft weiter, nichts geändert.
  - `check_stop` `h`: offene Änderung → nach `stop.sh` zurückgesetzt.
  - `check_uninstall`: ohne offene Änderung entsteht kein Skript; mit offener Änderung entsteht genau eines, es ist ausführbar, geht in den Hintergrund, setzt zurück und löscht sich und die Zustandsdatei. `uninstall.sh` ruft kein `settings`, `cmd`, `content` oder `am` auf.
- [x] **Step 2: Umsetzen.** `service.sh` kopiert auch `saver_lib.sh` und ruft vor dem Start `saver_reset` auf. `stop.sh` wartet bis zu 15 s auf das Ende der Anzeige.
- [x] **Step 3:** PASS (Mac: dash; Handy: eigener Ordner).

### Task 6: App: Einstellungen, Meldungen, Bildschirm

**Files:** Modify `Settings.kt`, `Update.kt`, `UpdateReceiver.kt`, `Notifier.kt`, `SettingsActivity.kt`, `res/layout/activity_settings.xml`, `res/values*/strings.xml`; Test `SettingsTest.kt`, `UpdateTest.kt`

**Interfaces:**
- Produces:
  - `Settings(…, saverEnabled=false, saverPct=20, extremeEnabled=false, extremePct=10, extremeRequest=false, extremeRequestId=0L)`, `SAVER_PCT_OPTIONS = (5..50 step 5).toList()`, `Settings.requestExtreme(on: Boolean, nowSeconds: Long): Settings`
  - `enum class SaverState { OFF, ON, EXTREME }`, `enum class ExtremeSupport { OK, UNSUPPORTED, APP_MISSING }`, `data class Saver(val state: SaverState, val support: ExtremeSupport)`, `parseSaver(saver: String?, extreme: String?): Saver?`
  - `SaverStore.read/write(ctx)` und `SaverStore.listener`
- [x] **Step 1: Tests:** Rundreise und Format von `toConf` mit den neuen Schlüsseln; `saver_pct=12` → 20; `requestExtreme` erhöht die Nummer auch zweimal in derselben Sekunde; `parseSaver(null, null)` → `null`; unbekannter Wert → `null`; `empty_weak` → `Reason.EMPTY_WEAK`; `extreme_app_missing` → `NoticeReason.EXTREME_APP_MISSING`.
- [x] **Step 2: Umsetzen.** Bildschirm wie in der Spec. „Extrem-Modus jetzt“ folgt `SaverStore`. Am Kabel (`BatteryManager.EXTRA_PLUGGED`) ist er bei „aus“ gesperrt. Ohne `saver` im Status: „Modul aktualisieren“.

### Task 7: App: Kachel

**Files:** Create `ExtremeTileService.kt`, `res/drawable/ic_tile_extreme.xml`; Modify `AndroidManifest.xml`, `UpdateReceiver.kt`

- [x] Kachel mit `BIND_QUICK_SETTINGS_TILE`, Zustände wie in der Spec, Antwortfrist 5 s, `TileService.requestListeningState` bei jeder Zustandsänderung.
- [x] Reine Funktion `tileModel(saver: Saver?, plugged: Boolean, waiting: Boolean, timedOut: Boolean): TileModel` mit Tests für jeden Zustand der Spec.

### Task 8: Dokumentation und Version

**Files:** Modify `README.md`, `README.zh-CN.md`, `CHANGELOG.md`, `module/module.prop`, `update.json`

- [x] Abschnitt „Saving power“ mit den gemessenen Werten, neue Zeilen in der Einstellungstabelle, Protokoll, Grenzen (Kabel, andere CPU-Werkzeuge, eigene App in der Liste). `sh tests/check_meta.sh` → PASS.

### Task 9: Am Gerät

- [x] Nach Rückfrage: hochladen (CI baut die App), Modul und App installieren, neu starten.
- [x] Jeden Weg aus Stufe 2 aus der Spec durchgehen, danach je 0 pausierte Apps, alte Abschaltzeit, `cpuinfo_max_freq`. Ausnahme: „Modul entfernen“, siehe unten.
- [x] `sticky_clear` am Kabel: nach dem Abstecken bleibt `low_power` 0.
- [x] Unabhängige Durchsicht des ganzen Branches, dann erst die Frage nach der Veröffentlichung.

## Abweichungen beim Bauen

- Namen in der App: `withExtremeRequest`, `SaverStateStore`, `parseSaverState` und `extremeControl` statt `requestExtreme`, `SaverStore`, `parseSaver` und `tileModel`. `extremeControl` beschreibt Schalter und Kachel gemeinsam.
- `TileService.requestListeningState` gilt nur für aktive Kacheln. Diese hört zu, solange die Schnelleinstellungen offen sind, und bekommt den Status im selben Prozess gemeldet (`StatusListeners`).
- `check_uninstall.sh` läuft am Ende von `akku_test.sh` mit, damit die CI ohne eigenen Schritt auskommt.
- `tests/real_test.sh` kam dazu: Er geht am echten Android jeden Weg aus Stufe 2 durch. Der erste Lauf (25.12.) zeigte, dass das nachgebaute Android an einer Stelle nicht stimmte: Der Modus von Googles App steht in ihrer Datei, die Einstellung dazu ist nach dem Hochfahren veraltet. Der Extrem-Modus hätte sich deshalb nach einer Runde selbst beendet. Attrappe, Code und Entwurf sind korrigiert, ebenso die Fälle „jedes Mal fragen“ und „immer“.
- Der zweite Lauf am echten Android (26.12.) fand noch einen Fehler: Schaltete der Nutzer den Energiesparmodus genau zwischen zwei Abfragen derselben Runde aus, bemerkte das Skript es nicht und schaltete ihn eine Runde später wieder ein. Jetzt schaltet eine Runde nie wieder ein, was in dieser Stufe schon an war. Vier Tests stellen das nach (`v21` bis `v24`), weil das nachgebaute Android den Nutzer jetzt auch mitten in einer Runde handeln lässt. Die zweite Abweichung war eine falsche Erwartung im Test: „Jedes Mal fragen“ gibt es unter Android 17 nicht mehr.
- Beim Nachprüfen fiel ein weiterer Fehler auf: Das Skript las jede Einstellung einzeln aus der Datei. Speicherte die App genau dazwischen, war der Wunsch noch der alte, seine Nummer aber schon die neue, und aus „ein“ wurde „aus“. Jetzt liest es die Datei pro Runde nur einmal, `settings_get` bekommt den Inhalt statt der Datei (Test `v25`).
- Die Kachel wartet 10 statt 5 Sekunden auf die Antwort des Skripts.
- Die Durchsicht fand einen schweren Fehler und 14 kleinere Punkte. Alle Fehler sind mit einem Test nachgestellt und behoben:
  - **Schwer:** Der Wächter maß das Alter des Lebenszeichens mit der Uhr. Die läuft im Standby weiter, also galt eine gesunde Anzeige als hängend. Er nahm die Stufe zurück, die Anzeige hielt das für den Wunsch des Nutzers und sparte bis zum nächsten Laden nicht mehr. Jetzt zählt, ob sich das Lebenszeichen erneuert, und eine Rücknahme von außen ist kein Wunsch.
  - **Zustandsdatei:** Ein voller Speicher löscht keine Notizen mehr. Sie ist mit `fsync` gesichert, bevor geschaltet wird. Antwortet Android nicht oder nimmt ein Kern den Wert nicht an, bleibt die Notiz stehen.
  - **Ende ohne Anzeige:** Der Wächter startet vor Googles App. Wird das Modul abgeschaltet oder entfernt, räumt notfalls ein Skript beim nächsten Start auf und versucht es wieder, bis es klappt. Nach einem Absturz verschwinden Zahl und Stufe aus der App.
  - **App:** Ein Hinweis kommt nach dem Status und wird nicht mehr sofort ersetzt. Sind die Daten der App weg, endet ein von Hand eingeschalteter Extrem-Modus, und der nächste Tipp weckt das Skript wieder. Fehlt die eigene App plötzlich in Googles Liste, endet der Extrem-Modus.
  - **Uhr:** Eine zurückgestellte Uhr hält die Messungen nicht mehr an.
- Die Tests beendeten Prozesse mit `pkill -9 -f`. toybox wertet dabei auch „-9“ als Suchmuster, gleichzeitige Aufrufe beenden sich gegenseitig. Jetzt mit `pgrep` und `kill`.
- Der dritte Lauf am echten Android (26.12., 01:09) war fehlerfrei: 37 von 37 Prüfungen. Danach wurde Version 9 auf dem Testgerät installiert.
- Die erste Nacht im Extrem-Modus (26.12.) sparte nichts Messbares: Im Tiefschlaf laufen auch ohne ihn kaum Hintergrundaufgaben. Die README verspricht deshalb keine Ersparnis.
- Weckertest (27.12.): Im Extrem-Modus klingelte der Wecker bei gesperrtem Handy pünktlich, eine Minute nach dem Einschalten. Der Ton kam aus einer Musik-App, die auf der Liste der wichtigen Apps steht. Die README rät jetzt dazu, sie dort einzutragen. Eine ganze Nacht mit Wecker ist nicht getestet.
- Neustart mit Version 9 (27.12., ohne aktive Stufe): Die Anzeige startete von selbst, die Dateien im Modul stimmen mit dem Projekt überein. Am Nachmittag ging Stufe 1 bei 40 % von selbst an und endete, als die Automatik abgeschaltet wurde.
- Start aus dem ausgeschalteten Zustand (28.12., ohne aktive Stufe): Die erste Messung kam 48 Sekunden nach dem Start, noch vor dem Entsperren. Die laufenden Skripte stimmen mit dem Projekt überein, kein Absturz. Ein Kabel ohne Strom wurde nach zwei Messungen erkannt und nach fünf gemeldet.
- Vierter Lauf am echten Android, am fertigen Stand (28.12., 15:50): 37 von 37 Prüfungen.
- Neustart mitten im Extrem-Modus (28.12., echtes Android, 165 pausierte Apps, Handy am Kabel): Danach lief jede App wieder, und Prozessor, Abschaltzeit, Energiesparmodus und der Modus in Googles App standen wie vorher. Die Apps gab Googles App selbst frei, weil der Energiesparmodus am Kabel nach dem Start aus war. Das Modul stellte danach den Modus zurück und löschte Androids Merker: Nach dem Abstecken kam der Energiesparmodus nicht zurück.
- Neustart ohne Kabel, am echten Android nachgestellt (28.12.): Im Extrem-Modus Anzeige und Wächter mit `kill -9` beendet, dann `service.sh` des installierten Moduls gestartet. Nach 5,3 Sekunden waren alle 165 Apps frei und alles wie vorher. Der Extrem-Modus kam auch ohne Kabel nicht von selbst zurück.
- Modul abgeschaltet mitten im Extrem-Modus (28.12., `ksud module disable`): Nach 3,7 Sekunden war alles zurück. Das Aufräumskript für den nächsten Start lag nur dazwischen da. Ein neuer Wunsch blieb wirkungslos, bis das Modul wieder eingeschaltet war.
- Nicht am echten Gerät geprüft: das Entfernen des Moduls (in der Anzeige derselbe Zweig wie das Abschalten, nur nachgebaut getestet) und ein wirklicher Neustart ohne Kabel. Eine Nacht mit Stufe 1 fehlt; die README verspricht für beide Stufen keine Ersparnis im Standby.
- Ein Fehler der Ladegrenze, den es seit Version 6 gibt, fiel erst jetzt auf (27.12.): Nach einer Pause kam im Akku kein Strom mehr an, obwohl der Schalter auf 1 stand. LineageOS' Treiber schickt den Strom an die Ladesoftware, bevor er seine eigene Sperre aufhebt. Die erste 1 nach einer 0 setzt dort noch einmal 0 A. Bestätigt am Testgerät: Dieselbe 1 ein zweites Mal geschrieben, und sofort flossen 2,8 A.
  - `lineage_free` schreibt die 1 jetzt zweimal. Ein nachgebauter Treiber stellt den Fehler nach (`c4` und die Tests „Treiber“ in `akku_test.sh`).
  - Die Ladeprüfung erkennt auch ein Kabel, das nur das Handy versorgt. Nach 2 Messungen schickt sie die Freigabe noch einmal, nach 5 warnt sie (`q6` bis `q9`).
  - Kein Fehlalarm bei schwacher Quelle, unbekannter Stromgrenze, Hitze oder Kälte und ab 4,20 V.
  - Am echten Ladechip geprüft (27.12., Pause bei 4,20 V): Der Ladestrom fiel sofort von 2,6 A auf 0 und floss eine Sekunde nach der Freigabe wieder mit 2,6 A. Der Chip nimmt die zweite 1 also direkt nach der ersten an.
