# Plündermeister: wer darf die Beute verteilen?

Ohne weitere Einstellung ist die Raidleitung der Plündermeister. Sie kann im Beutefenster (`/am loot`) mit „Plündermeister…“ jemand anderen aus dem Raid bestimmen.

## Offiziersnotiz-Markierung `[AM:RL]`

Die Gilde kann festlegen, wer überhaupt Plündermeister sein darf:

1. Ein Offizier öffnet die Gildenliste und schreibt `[AM:RL]` irgendwo in die **Offiziersnotiz** der erlaubten Spieler, z. B. `Tank, [AM:RL]`. Groß- und Kleinschreibung ist egal, der Rest der Notiz bleibt, wie er ist.
2. Sobald mindestens ein Gildenmitglied die Markierung trägt, gilt die Regel:
   - „Abend starten“, „Würfeln starten“, „Plündermeister…“ und alles, was ein Plündermeister tut, geht nur, wenn man Raidleitung (bzw. bestimmter Plündermeister) ist **und** die Markierung trägt.
   - Die Raidleitung kann nur jemanden mit Markierung zum Plündermeister bestimmen.
3. Trägt niemand in der Gilde die Markierung, bleibt alles wie vorher: Die Raidleitung entscheidet allein.

## Rang braucht „Offiziersnotiz ansehen“

Das Addon liest die Markierung aus der Gildenliste. Das geht nur, wenn der Rang das Recht **„Offiziersnotiz ansehen“** hat (Gildenverwaltung → Ränge).

- **Die Raidleitung bzw. der Plündermeister** sollte dieses Recht haben. Ohne das Recht kann das Addon die Regel nicht prüfen. Es verhält sich dann wie vorher und zeigt im Beutefenster den Hinweis „Dein Rang kann keine Offiziersnotizen lesen; die Plündermeister-Markierung lässt sich nicht prüfen.“
- **Offiziere** (alle, die Notizen lesen können) sehen eine Warnung im eigenen Chat, wenn jemand ohne Markierung als Plündermeister auftritt, z. B. „X ist kein eingetragener Plündermeister.“ Die Würfe laufen trotzdem weiter, denn normale Mitglieder können die Markierung nicht prüfen.
- **Normale Mitglieder** ohne das Recht verhalten sich wie vorher und folgen der Raidleitung des Spiels.

## Wer das Beutefenster öffnen darf

`/am loot` öffnet das Fenster nur für Berechtigte. Alle anderen bekommen stattdessen die Zeile „Das Loot-Fenster ist nur für Raidleitung und Plündermeister.“ Das Würfelfenster bekommt trotzdem jeder im Raid, wenn gewürfelt wird.

- Wer `[AM:RL]` trägt (und die Notiz lesen kann), darf das Fenster immer öffnen, auch außerhalb eines Raids, z. B. um den String zu erstellen oder frühere Abende anzusehen.
- Trägt niemand in der Gilde die Markierung: nur Raidleitung bzw. bestimmter Plündermeister, und nur im Raid.
- Kann der eigene Rang keine Offiziersnotizen lesen: ebenfalls nur Raidleitung bzw. bestimmter Plündermeister im Raid.

Verliert man die Berechtigung, während das Fenster offen ist (Markierung entfernt, nicht mehr Raidleitung oder Plündermeister), schließt es sich.

Die Gildenliste wird beim Login und beim Öffnen des Beutefensters neu angefragt. Eine neue Markierung wirkt, sobald das Spiel die Gildenliste aktualisiert hat.
