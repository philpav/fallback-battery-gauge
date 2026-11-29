# Statusleisten-App: Kurz-Design

Stand: 29.11.2026. Vom Nutzer freigegeben: „App ersetzt Termux“ und Kurz-Design („ok“).

## Zweck

Beim Blick aufs Handy soll der geschätzte Akkustand **als Zahl in der Statusleiste** stehen, so wie bei Battery Guru. Bisher steht er nur in der aufgeklappten Termux-Benachrichtigung.

Termux kann das nicht: Es hat nur ein festes Statusleisten-Symbol (`ic_event_note`, in der APK geprüft). Battery Guru zeichnet die Zahl als Bild und setzt es als Symbol seiner Benachrichtigung ein. Das kann nur eine eigene App.

Die App **übernimmt die ganze Akkuanzeige-Benachrichtigung** (Entscheidung des Nutzers). Termux wird für das Modul nicht mehr gebraucht. Damit entfällt eine Fehlerquelle: Termux hing ohne laufenden Dienst, war nach dem Neustart erst nach dem Entsperren verfügbar und brauchte den Umweg über `su <uid>`.

## Ziele, Nicht-Ziele, Anti-Ziele

- **Ziele:**
  - Zahl in der Statusleiste (5er-Schritte, wie die bisherige Schätzung).
  - Dieselben Texte und Warnungen wie bisher.
  - Funktioniert auch vor dem ersten Entsperren.
  - Kein Termux mehr.
- **Nicht-Ziele:**
  - Eigene Messung oder Schätzung in der App: Das Skript bleibt das Gehirn.
  - Ein Bildschirm, Einstellungen, Diagramme.
  - Androids Akkuwert (🔋60) ändern.
- **Anti-Ziele:**
  - **Eine eingefrorene, glaubwürdige Zahl.** Stirbt das Skript, darf die Zahl nicht ewig stehen bleiben.
  - Fremde Apps, die der App Werte unterschieben können.
  - Merklicher Mehrverbrauch.

## Ansätze

| | Ansatz | Entscheidung |
|---|---|---|
| **A** | **Dünne Anzeige-App.** Das Skript misst, schätzt, warnt, fährt herunter und protokolliert wie bisher. Jede Minute schickt es der App per Root-Broadcast Zahl, Titel und Text. | **gewählt**: Die getestete Logik bleibt unverändert, die App ist klein. |
| B | App macht alles selbst: liest die Messkanäle per Root (libsu), schätzt, warnt und fährt herunter | verworfen: schreibt die getestete Logik neu, bringt dem Nutzer nichts dazu |
| C | Schätzung an Android übergeben (`dumpsys battery set level`) | verworfen: Android liest dann auch den Ladezustand nicht mehr selbst, und stirbt das Skript, bleibt ein eingefrorener Wert (Anti-Ziel) |

## Festgelegt (freigegeben)

- **Die App:** heißt „Akkuanzeige“. Kein Bildschirm, keine Internet-Berechtigung, nur die Berechtigung für Benachrichtigungen.
- **Zwei Benachrichtigungskanäle:**
  - „Akkustand“: still, laufende Benachrichtigung, Zahl als Statusleisten-Symbol.
  - „Warnungen“: mit Ton.
  - Beide sind in den Android-Einstellungen anpassbar.
- **Das Symbol:**
  - Die Zahl in 5er-Schritten, weiß wie alle Statusleisten-Symbole.
  - „100“ in kleinerer Schrift.
  - Bei einer Fehlmessung „?“.
- **Der Text** bleibt wie bisher. Zeile 1: „Akku ca. 35 % · bald laden“. Zeile 2: Spannung · Kabel · Uhrzeit.
- **Schutz:** Nur Root darf der App Werte schicken.
- **Modul v5:** ruft die App statt Termux auf, der Termux-Teil wird entfernt, die Tests werden angepasst.
- **Bauen:** GitHub Actions baut die App. Auf dem Mac gibt es weder JDK noch Android SDK.
- **Installieren:** über den Mac (adb), die Berechtigung setzt Root.

## Meine Entscheidungen (technisch, bitte beim Lesen prüfen)

- **Schnittstelle:** expliziter Broadcast an einen Receiver der App, zum Beispiel:
  ```
  am broadcast -f 0x20 -n <paket>/.UpdateReceiver --es kind status|warn|cancel --ei pct 35 --es title … --es text …
  ```
  - `-f 0x20` (`FLAG_INCLUDE_STOPPED_PACKAGES`), damit es auch zugestellt wird, wenn die App nie gestartet wurde.
  - `kind=cancel` entfernt die Benachrichtigungen. Das braucht die Selbstabschaltung und `stop.sh`.
- **Absender-Schutz:** Der Receiver verlangt eine eigene Berechtigung der Stufe `signature`. Root (UID 0) besteht jede Berechtigungsprüfung, andere Apps und die ADB-Shell (UID 2000) nicht.
- **Vor dem Entsperren:** Der Receiver ist `directBootAware`. Die App braucht keinen verschlüsselten Speicher.
- **Gegen eingefrorene Zahlen:** Die Status-Benachrichtigung bekommt `setTimeoutAfter(90 min)`. Kommt 90 Minuten lang keine Aktualisierung, verschwindet sie.
  - Die längste normale Pause im Tiefschlaf war 57 Minuten (Entladetest).
  - Die Uhrzeit in Zeile 2 bleibt der Hinweis auf kürzere Verzögerungen.
- **Kanal-Wichtigkeit:**
  - ~~„Akkustand“ bekommt `IMPORTANCE_LOW`. Bei `MIN` würde Android das Symbol in der Statusleiste ausblenden.~~
  - **Korrigiert nach dem Gerätetest:** Auf dem Handy ist `hideSilentStatusBar=true` gesetzt. Android blendet dann auch die Symbole von `LOW`-Benachrichtigungen aus, der Nutzer sah keine Zahl.
  - „Akkustand“ bekommt deshalb `IMPORTANCE_DEFAULT` ohne Ton und ohne Vibration, im neuen Kanal `status_v2`. So macht es auch Battery Guru (`battery_info_low_v2`: Wichtigkeit 3, kein Ton).
  - „Warnungen“ bekommt `IMPORTANCE_HIGH` mit Ton.
  - Die Vibration bleibt im Skript (`cmd vibrator_manager`, unabhängig von der App). Test k prüft sie.
- **Symbol zeichnen:** Ein Bitmap mit der Zahl als weißer Text auf transparentem Grund wird über `Icon.createWithBitmap` eingesetzt. Die Schriftgröße wird an die Ziffernzahl angepasst.
- **Fehlt die App**, schreibt das Skript einen Hinweis in `akkuanzeige.out`. Warnungen vibrieren weiter, und das Herunterfahren funktioniert weiter, weil beides nicht von der App abhängt.
- **Versionen:** Modul und App haben eine gemeinsame Version (v5). Ein Release enthält Modul-ZIP, APK und Prüfsummen.
- **Signatur:**
  - Der Release-Schlüssel wird einmal lokal mit `openssl` als PKCS#12 erzeugt, ohne JDK.
  - Er liegt als GitHub-Secret im Repo, dazu eine lokale Sicherung außerhalb des Repos und das Passwort im macOS-Schlüsselbund.
  - Ohne denselben Schlüssel gibt es keine Updates ohne Deinstallation.
- **Technik:** Kotlin, Gradle (Android Gradle Plugin), minSdk 33, Ziel-SDK nach dem Stand der Werkzeuge im Plan. Das Handy hat API 37.
- **Tests:**
  - JVM-Unit-Tests für die reine Logik: Extras in ein Anzeigemodell umsetzen, Symboltext (Zahl, „100“, „?“), Grenzfälle.
  - Ein Gerätetest per `am broadcast` und `cmd notification list`.
  - Die bestehenden Skript-Tests werden von Termux auf die App umgestellt, mit Fake-`am` im `PATH`.

## Offen für den Plan

- Genaue Versionen von AGP, Gradle, Kotlin und Ziel-SDK, passend zu den GitHub-Runnern.
- Ob der Gradle-Wrapper in CI erzeugt wird (lokal gibt es kein Gradle).
- Paketname. Vorschlag: `io.github.philpav.fallbackbatterygauge`.
