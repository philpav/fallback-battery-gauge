# Energiesparmodus von Hand (v10): Design

Stand: 29.12.2026. Status: am 29.12.2026 vom Nutzer freigegeben, kommt noch in Version 10. Bauplan: `docs/superpowers/plans/2026-12-29-energiesparmodus-jetzt.md`.

## Anlass

Der Extrem-Modus lässt sich seit Version 9 jederzeit von Hand einschalten, der Energiesparmodus nur über eine Schwelle von höchstens 50 %. Der Nutzer möchte auch ihn jederzeit starten können, vor allem am Berg. Androids eigene Kachel „Energiesparmodus“ bremst den Prozessor nicht, und nach dem Laden kommt sie wieder, wenn beide Automatiken aus sind.

## Ziel, Nicht-Ziele, Anti-Ziel

- **Ziel:** Ein Schalter „Energiesparmodus jetzt“ in der App schaltet Stufe 1 sofort ein, bei jedem Ladestand. Er gilt, bis der Nutzer ihn ausschaltet oder das Handy spürbar lädt.
- **Nicht-Ziele:**
  - Keine zweite Kachel. Android hat schon eine mit demselben Namen.
  - Androids Kachel bleibt, wie sie ist: Das Modul bremst nicht mit, nur weil jemand Androids Energiesparmodus einschaltet.
  - „Extrem-Modus jetzt“ ändert sich nicht.
- **Darf nicht passieren:** Die Automatik verstummt, ohne dass der Nutzer das wollte. Oder der Schalter steht auf „aus“, und der Energiesparmodus läuft trotzdem weiter.

## Ansätze

| # | Ansatz | Bewertung |
|---|---|---|
| **1** | **Schalter in der App, gleicher Weg wie „Extrem-Modus jetzt“** | **gewählt** (Nutzer, 29.12.): keine neuen Rechte, wirkt in Sekunden, passt zur vorhandenen Rücknahme |
| 2 | Zusätzlich eine eigene Kachel | verworfen: zwei Kacheln mit demselben Namen |
| 3 | Androids Kachel mitbenutzen: Schaltet sie jemand ein, bremst das Modul mit | verworfen: Nach dem Update wäre bei jedem der Prozessor gebremst, der Androids Kachel benutzt, ohne dass er es eingeschaltet hat |

## Verhalten

- **Ein:** Stufe 1 gilt sofort, auch wenn „Energiesparmodus automatisch“ aus ist. Am Kabel geht das nicht, weil Android den Modus dort ablehnt. Der Schalter sagt dann „Geht nur ohne Kabel“.
- **Ende:**
  - sobald spürbar geladen wird, nach derselben Regel wie bei der Automatik;
  - wenn der Nutzer ihn ausschaltet, mit diesem Schalter oder mit Androids eigenem;
  - wenn das Modul abgeschaltet oder die App entfernt wird.
  - Die 10 Punkte über der Schwelle gelten nur für die Automatik.
- **Neustart:** Er gilt danach weiter, wie Androids eigener Energiesparmodus. Der Extrem-Modus von Hand endet dagegen mit jedem Ende der Anzeige, weil er Apps pausiert.
- **Aus heißt aus:** Auch Androids Energiesparmodus geht aus und kommt nach dem Laden nicht wieder, selbst wenn ihn der Nutzer vorher mit Androids Kachel eingeschaltet hatte. Ausschalten geht immer, auch am Kabel.
- **Automatik:** Ausschalten hält sie bis zum nächsten Laden an, aber nur, wenn sie den Modus sonst sofort wieder einschalten würde. Wer ihn bei 60 % ausschaltet, bekommt ihn bei 40 % trotzdem von selbst.
  - Dieselbe Regel gilt jetzt für Androids eigenen Schalter. Bis Version 9 hielt er die Automatik in jeder Stufe an.
  - **Ergänzt nach der Durchsicht (29.12.):** Die Pause überdauert kein Laden, das das Modul nicht sehen kann (kabellos, bei ausgeschaltetem Handy). Sie endet auch, wenn der Stand 20 Punkte über sein Tief seit dem Ausschalten steigt oder 10 Punkte über allen eingeschalteten Schwellen liegt. Für „Extrem von Hand aus“ gilt nur die erste Regel.
  - Stellt der Nutzer eine Automatik um, endet die Pause für sie sofort, für die andere nicht. Der neue Stand zählt von vorn.
  - Was von Hand eingeschaltet ist, endet nur, wenn das Modul das Laden sieht. Im Zweifel wird gespart.
- **Ein nach einer solchen Pause:** Die Pause endet. War auch der Extrem-Modus an der Reihe, bleibt der bis zum nächsten Laden aus, denn gewünscht war nur der Energiesparmodus.
- **Mit dem Extrem-Modus:** Der enthält ihn. Solange er läuft, steht der Schalter auf „ein“, ist gesperrt und sagt „Im Extrem-Modus enthalten“. Danach gilt der Energiesparmodus weiter, wenn er von Hand eingeschaltet war oder die Schwelle ihn verlangt.

## App

Die beiden Schalter für „jetzt“ stehen direkt untereinander am Anfang des Sparteils. Darunter folgen die Automatiken mit ihren Erklärungen.

```
Energiesparmodus jetzt        [ ]
Extrem-Modus jetzt            [ ]
Gilt sofort und bei jedem Ladestand, bis du den Modus ausschaltest oder das Handy lädt.
─────────────────────────────────
Energiesparmodus automatisch  [x]
Energiesparmodus ab           40 %
…
```

- Der Schalter zeigt die Stufe, die das Modul meldet, nicht den Wunsch. Hat der Nutzer nur Androids Kachel eingeschaltet, steht er auf „aus“: Der Prozessor ist dann nicht gebremst. Ein Tipp holt das nach.
- Solange die Antwort auf einen Wunsch aussteht, sind beide Schalter gesperrt.
- Geräte ohne Googles Extrem-Modus zeigen nur den ersten Schalter.

## Protokoll

- `settings.conf`: `saver_request` (0 oder 1) und `saver_request_id` (Unix-Sekunden, immer größer als die letzte Nummer), wie beim Extrem-Modus.
- `saver.state`: `hand=1`, solange er von Hand eingeschaltet ist, `sreq`, der zuletzt bearbeitete Wunsch, und `low`, der tiefste Stand seit dem Ausschalten. `hold=2` heißt: Nur die Automatik des Energiesparmodus wartet noch. Das sind keine Änderungen am Gerät. Ältere Versionen überlesen sie.
- Der Status an die App bleibt gleich. Ein Modul der Version 9 kennt den Wunsch nicht: Dann steht dort nach zehn Sekunden „Modul antwortet nicht“.

## Vor der Veröffentlichung am Gerät prüfen

- Ein und aus ohne Kabel, dazu der Extrem-Modus darüber und wieder weg.
- Laden beendet ihn, und nach dem Abstecken kommt er nicht zurück.
- Er gilt nach einem Neustart der Anzeige weiter.

## Dem Bauenden überlassen

Aufteilung im Skript und in der App, solange die Regeln oben gelten.
