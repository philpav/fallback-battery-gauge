# Extrem-Modus: auch ausgenommene Apps anhalten (v10): Design

Stand: 26.12.2026. Status: am 26.12.2026 vom Nutzer freigegeben. Gebaut wird nach der Veröffentlichung von Version 9, Bauplan: `docs/superpowers/plans/2026-12-26-akku-ausnahmen.md`.

Nach der Freigabe beim Planen ergänzt: Android speichert Ausnahmen verzögert, die Reihenfolge beim Wegnehmen und Zurückgeben, Googles Einstellung „immer“.

## Anlass

Im Extrem-Modus pausiert Googles App alle Apps außer den wichtigen. Das Pausieren allein hält eine App aber nicht auf. Das erledigen Androids Energiesparmodus und der tiefe Standby, und beide lassen Apps durch, die von der Akku-Optimierung ausgenommen sind.

In der Nacht zum 26.12. waren 161 Apps pausiert:

- 156 davon starteten zwischen 1:31 und 8:56 Uhr keinen einzigen Hintergrundauftrag, zwei liefen zusammen nur wenige Sekunden.
- Weitergelaufen sind genau die drei ausgenommenen. Ein hängender Auftrag einer Uhren-App war für 163 der 174 wachen Minuten verantwortlich.

## Ziel, Nicht-Ziele, Anti-Ziel

- **Ziel:** Solange der Extrem-Modus läuft, hat keine pausierte App eine Ausnahme von der Akku-Optimierung. Danach hat jede wieder, was sie vorher hatte.
- **Nicht-Ziele:**
  - Wichtige Apps, System-Apps und die Listen des ROMs bleiben unberührt. Es geht nur um die Einträge des Nutzers (`user,…`).
  - Kein neuer Schalter. Wer eine App weiterlaufen lassen will, setzt sie auf Googles Liste der wichtigen Apps.
  - App-Profile für den Extrem-Modus bekommen einen eigenen Entwurf.
  - Läuft der Extrem-Modus nur, weil Googles App selbst auf „immer“ steht, greift das Modul nicht ein.
- **Darf nicht passieren:** Eine App verliert ihre Ausnahme auf Dauer. Das gilt auch nach einem Absturz, bei leerem Akku, nach einem Neustart und nach dem Entfernen des Moduls.

## Was Android macht

Geprüft im Quelltext (`android17-release`, wo nichts anderes steht) und im Protokoll des Geräts:

- **Tiefer Standby:** `DeviceIdleJobsController` hält die Aufträge aller Apps an, die nicht ausgenommen sind. Ein laufender Vordergrunddienst ändert daran nichts.
- **Energiesparmodus:** `AppStateTrackerImpl` hält Aufträge und Wecker an, außer bei ausgenommenen Apps und bei solchen, die gerade aktiv sind.
- **Uhren-Apps:** Bei jeder Verbindung der gekoppelten Uhr setzt Android die Ausnahme ihrer App von selbst neu (`CompanionExemptionProcessor`; Quelltext nur für Android 16 öffentlich, im Protokoll von Android 17 steht derselbe Schritt). Einmal wegnehmen reicht deshalb nicht.
- **Befehle:** `cmd deviceidle whitelist` zeigt die Liste (25 bis 35 ms), `-paket` nimmt eine Ausnahme weg, `+paket` gibt sie zurück. Beides gilt über einen Neustart hinaus.
- **Verzögertes Speichern:** Android schreibt eine geänderte Liste erst fünf Sekunden später nach `/data/system/deviceidle.xml` (`DeviceIdleController`). Geht das Handy vorher aus, ist die Änderung verloren.
- **Grenze:** Mit einem Vordergrunddienst darf eine App das Handy auch ohne Ausnahme durch einen eigenen Weckhalter wach halten (`PowerManagerService`). Gegen Aufträge wie den vom 26.12. hilft dieser Entwurf, gegen solche Weckhalter nicht.

## Ansätze

| # | Ansatz | Bewertung |
|---|---|---|
| **1** | **Die Ausnahme wegnehmen, solange die App pausiert ist, und danach zurückgeben** | **gewählt** (Nutzer, 26.12.): Den Rest erledigt Android selbst, und es gibt wenig zurückzunehmen. |
| 2 | Ausgenommene Apps zu Beginn beenden (Force Stop) | Wirkt auch gegen Vordergrunddienste. Die Apps starten danach aber nicht von selbst: Einer Uhren-App fehlen Abgleich und Benachrichtigungen, bis der Nutzer sie öffnet. |
| 3 | Akkunutzung der App auf „Eingeschränkt“ stellen | Wirkungslos, solange die App ausgenommen ist: Android prüft die Ausnahme zuerst. |

## Verhalten

- **Einschalten:** Sobald Googles App bestätigt, dass der Extrem-Modus läuft, verliert jede pausierte App mit einem Eintrag `user,…` ihre Ausnahme.
- **Solange er läuft:** Jede Messrunde (etwa jede Minute, solange das Handy wach ist) liest die Liste neu. Steht wieder eine pausierte App darauf, verliert sie die Ausnahme erneut.
- **Eine App wird zwischendurch wichtig oder vorübergehend freigegeben:** Spätestens nach fünf Messrunden hat sie ihre Ausnahme zurück.
- **Ende:** Mit jedem Ende des Extrem-Modus bekommen alle gemerkten Apps ihre Ausnahme zurück, auch wenn Googles App gerade nicht antwortet oder ihn selbst beendet hat.
- **Reihenfolge:** Weggenommen wird nach dem Pausieren, zurückgegeben vor dem Fortsetzen. So läuft beim Ein- und Ausschalten keine App ohne ihre Ausnahme.
- **Erst merken, dann schalten:** Die Pakete stehen in `saver.state` (`exempt=a,b,c`), bevor die erste Ausnahme wegfällt. Gestrichen wird eine App erst, wenn ihre Ausnahme wieder in Androids Datei steht. Sonst wäre sie weg, wenn das Handy gleich nach der Rückgabe ausgeht, etwa wegen leeren Akkus. `saver_dirty` und `saver_reset` kennen den neuen Schlüssel. Damit räumen auch `stop.sh`, `service.sh`, der Wächter und das Aufräumskript auf.
- **Deinstallierte Apps** fallen beim Zurückgeben aus dem Merker.
- **In Kauf genommen:**
  - Nimmt Android die Rückgabe gerade nicht an, endet der Extrem-Modus trotzdem, und die Ausnahme folgt in der nächsten Runde. Pausierte Apps wären schlimmer.
  - Nimmt der Nutzer einer pausierten App währenddessen selbst die Ausnahme, bekommt sie sie am Ende trotzdem zurück. Das Skript kann das nicht unterscheiden.
  - Ist die Uhr am Ende nicht verbunden, hat ihre App die Ausnahme trotzdem, bis Android sie bei der nächsten Verbindung neu bewertet.

## Texte

- **App, unter „Extrem-Modus jetzt“**, jeweils ein Satz mehr:
  - Deutsch: „Auch ihre Ausnahmen von der Akku-Optimierung ruhen so lange.“
  - Englisch: “Their exemptions from battery optimization are suspended meanwhile, too.”
  - Chinesisch: “它们的电池优化豁免也会暂时失效。”
- **README:**
  - Bei „Essential apps“: Pausieren allein hält eine App nicht auf, deshalb ruht auch ihre Ausnahme. Wer Benachrichtigungen auf der Uhr braucht, setzt die Uhren-App auf die Liste.
  - Beim Zurückwechseln auf eine ältere Fassung heißt es künftig „older than 10“: Version 9 kennt den neuen Merker nicht.

## Rahmen

- Baut auf Version 9 auf und beginnt, wenn sie veröffentlicht ist. Versionsnummer 10.
- Testgetrieben: `cmd deviceidle` kommt als Attrappe in `tests/fake_android.sh`, neue Fälle in die Tests von Sparstufen, Anzeige und Wächter. `real_test.sh` vergleicht zusätzlich die Ausnahmeliste vorher und nachher.
- Jeder Systemaufruf hat ein Zeitlimit. Paketnamen gelten nur mit Buchstaben, Ziffern, Punkt und Unterstrich.
- Das Umschalten per Kachel wird höchstens eine Sekunde langsamer.

## Erwartete Wirkung

Ein Schutz gegen Hänger, keine laufende Ersparnis: Laut Android brauchten die drei ausgenommenen Apps zusammen rund 21 mAh in 7,7 Tagen Akkubetrieb, also unter 0,1 Prozentpunkte am Tag. Der Hänger in der Nacht zum 26.12. kostete grob geschätzt 2 bis 4 Prozentpunkte, weil er das ganze Handy wach hielt. Er begann in derselben Sekunde, in der die Uhr die Verbindung verlor, kann also wiederkommen.

## Vor der Veröffentlichung am Gerät prüfen

- Im Extrem-Modus steht keine pausierte App mehr unter `user,…`.
- Nach einem Neustart wenige Sekunden nach dem Ende des Extrem-Modus ist die Liste wie vorher.
- Nach jedem Ausweg ist die Liste wie vorher: Laden, Schwelle + 10, Kachel, Schalter, Androids eigener Schalter, `stop.sh`, `kill -9`, Neustart, Modul abschalten, Modul entfernen.
- Uhr im Extrem-Modus trennen und wieder verbinden: Die Ausnahme ist nach spätestens zwei Messrunden wieder weg.
- Eine App im Extrem-Modus auf Googles Liste setzen: Sie bekommt ihre Ausnahme zurück.
- Bleibt die Uhr verbunden, und kommen Benachrichtigungen an, wenn ihre App pausiert ist? Das Ergebnis kommt ins README.
- Eine Nacht im Extrem-Modus: Im tiefen Standby startet keine ausgenommene, pausierte App einen Auftrag.

## Dem Bauenden überlassen

Reihenfolge und Takt der Abfragen, solange die Regeln oben gelten.
