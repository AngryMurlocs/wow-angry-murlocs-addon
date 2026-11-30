# Plündermeister: wer darf die Beute verteilen?

Jeder Client entscheidet das selbst aus dem eigenen Raid, ohne Einstellung und ohne Gildenrang:

- **Raidleitung** ist ohne weitere Einstellung der Plündermeister.
- Die Raidleitung kann im Beutefenster (`/am loot`) mit „Plündermeister…“ jemand anderen aus dem Raid bestimmen. Dann ist **nur dieser Spieler** Plündermeister, bis die Raidleitung wechselt oder sie wieder sich selbst bestimmt. Die Bestimmung zählt nur, wenn sie von der aktuellen Raidleitung kommt.
- Ist die Beuteart **Plündermeister** (Spieleinstellung), zählt der Plündermeister des Spiels zusätzlich.

Eine Markierung in der Offiziersnotiz gibt es nicht mehr: Normale Ränge können Offiziersnotizen nicht lesen, auch die eigene nicht.

## Wer das Beutefenster öffnen darf

`/am loot` öffnet das Fenster nur für den Plündermeister (siehe oben) und nur im Raid. Alle anderen bekommen stattdessen die Zeile „Das Loot-Fenster ist nur für Raidleitung und Plündermeister.“ Das Würfelfenster bekommt trotzdem jeder im Raid, wenn gewürfelt wird.

Verliert man die Rolle, während das Fenster offen ist (Raidleitung abgegeben, jemand anderen bestimmt, Raid verlassen), schließt es sich.

## Jede Nachricht wird geprüft

Würfel-Start, Zuweisung und Plündermeister-Bestimmung laufen als Addon-Nachricht über den Raid. Jeder Client prüft jede dieser Nachrichten gegen den eigenen Raid und verwirft sie, wenn etwas nicht passt:

- Der Absender muss gerade Plündermeister sein (Bestimmung: gerade Raidleitung). Der Absender kommt vom Spiel und lässt sich nicht fälschen.
- Der Name in der Nachricht muss der Absender sein.
- Jede Nachricht trägt eine Nummer, die beim Absender nur steigt und `/reload` übersteht (gespeichert in den SavedVariables). Eine schon gesehene oder deutlich ältere Nummer wird verworfen, damit sich alte Nachrichten nicht wiederholen lassen.
- Unbekannte Nachrichtentypen, zu lange Felder oder Nachrichten, Steuerzeichen und `|`-Escapes werden verworfen.
- Ist der Absendername im Kampf „secret“ (Forever), lässt er sich nicht prüfen. Die Nachricht wird verworfen.

Das getragene Item, das ein Raider beim Würfeln mitschickt, kommt von jedem Raidmitglied an, zählt aber nur für das Item, um das gerade gewürfelt wird.

## Übergabe

- **„Jetzt geben“** gibt das Item per Plündermeister-Beute oder öffnet den Handel und legt das Item hinein. Ist der Gewinner zu weit weg zum Handeln, flüstert das Addon ihn stattdessen an, herzukommen (höchstens alle 30 Sekunden).
- **Öffnet der Gewinner selbst den Handel** mit dem Plündermeister, legt das Addon alle Items hinein, die ihm zugewiesen sind und noch übergeben werden müssen.
- Angenommen wird ein Handel nie automatisch.

## Handelszeit

Gebundene Raidbeute lässt sich in Forever vier Stunden lang mit den anderen Berechtigten handeln. Das Addon liest die restliche Zeit aus dem Tooltip des Items in der Tasche (Zeile „… für die nächsten …“). Liegt das Item nicht in der Tasche oder ist der Tooltip nicht lesbar, schätzt es vier Stunden ab dem Drop. Etwa 15 Minuten vor Ende kommt eine Warnung.
