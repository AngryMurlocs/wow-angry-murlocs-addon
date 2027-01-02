# AngryMurlocs

Gilden-Addon der **Angry Murlocs** für **World of Warcraft: Forever**. Es zeigt Gildenmitglieder als Murlocs auf der Weltkarte, sammelt die Berufe und Rezepte der Gilde, sammelt Aufträge in der Gildenwerkstatt, führt eine gemeinsame Wanted-Liste, zeigt den Verlauf der Gildenbank und meldet Tode und Level-ups.

**Version:** 2.0.0-beta.1

**Download:** [CurseForge](https://www.curseforge.com/wow/addons/angry-murlocs) · **Quellcode:** [GitHub](https://github.com/AngryMurlocs/wow-angry-murlocs-addon) · **Discord:** [discord.murlocs.eu](https://discord.murlocs.eu)

Was sich in jeder Version geändert hat, steht im [CHANGELOG](CHANGELOG.md).

## Installation

1. Über die CurseForge-App installieren, oder das ZIP von der [CurseForge-Seite](https://www.curseforge.com/wow/addons/angry-murlocs) laden und den Ordner `AngryMurlocs` nach `World of Warcraft\_forever_\Interface\AddOns\` kopieren.
2. WoW starten bzw. neu starten.
3. `/am` öffnet das Fenster. Beim ersten Mal kommen drei kurze Fragen und eine kleine Tour. Beides kannst du überspringen, die Tour startest du unter **Einstellungen** jederzeit neu.

Die meisten Funktionen leben vom Austausch mit der Gilde. Je mehr Gildenmitglieder das Addon nutzen, desto mehr zeigt es. Das Addon weist im Chat darauf hin, wenn jemand in der Gilde eine neuere Version hat.

## Funktionen

Das Menü ist das Gildenbanner: **Übersicht, Gilde, Werkstatt, Wanted, Gildenbank, Einstellungen**. Das Suchfeld oben findet Rezepte, Aufträge, Mitglieder, Gesuchte und Gegenstände der Bank auf einmal.

### Übersicht
- Wer online ist, welche Aufträge offen sind, was du zugesagt hast und was es Neues in der Gilde gibt.

### Gilde
- Alle Mitglieder mit Rang, Stufe und Ort, auch ohne Addon. Wer das Addon nutzt, zeigt auch Rolle (Tank, Heiler, Schaden) und Berufe mit Skill und Spezialisierung. Rolle und Main trägt jeder selbst ein; bei einem Twink steht der Main dabei.
- Ein Klick auf ein Mitglied öffnet sein Profil: Berufe mit allen Rezepten, Main und Twinks, offene Aufträge, Bankbuchungen (nur aus Fächern, die du selbst sehen darfst), Level-ups und Tode.
- Jeder kann neben der Hauptrolle eine Zweitrolle angeben. Der Filter zeigt auch, wer nur als Zweitrolle passt.
- Offiziere können im Profil Rolle und Main für andere eintragen, zum Beispiel für Leute ohne Addon. Was jemand selbst einträgt, gilt immer.
- Die Sprechblase flüstert jemanden an.

### Werkstatt
- **Aufträge:** Wer etwas braucht, stellt einen Auftrag mit Gegenstand und Menge ein. Andere sagen zu und liefern per Post, über die Gildenbank oder persönlich. Zusehen kann jeder, geteilt wird erst, wenn du selbst mitmachst.
- **Rezepte:** Wer in der Gilde kann was herstellen, mit Materialien. Die Rezepte eines Mitglieds erscheinen, sobald es sein Berufsfenster einmal geöffnet hat.

### Wanted
- Wird ein Gildenmitglied von einem Spieler der Gegenseite getötet, landet der Killer auf der gemeinsamen Liste. Mit jedem weiteren Kill steigt sein Rang, von **Markiert** bis **Gildenschreck**.
- Duelle, Schlachtfelder, Arenen sowie Tode durch Monster oder Umgebung zählen nie.
- Nimmst du einen Gesuchten ins Ziel, erfährt die Gilde, wo er gesehen wurde. Gemeldet wird dieselbe Person höchstens alle fünf Minuten und nicht direkt nach einem Kill. Der Steckbrief zeigt die letzte Sichtung, auf Wunsch auf der Weltkarte.

### Gildenbank
- **Bestand:** alle Gegenstände der Bank mit Menge und Fach, von überall. Der Stand ist der letzte Besuch eines Mitglieds mit Addon.
- **Anfragen:** für Fächer, die du sehen, aus denen du aber nichts nehmen darfst. Gegenstand, Menge und Zweck wählen, fertig. Wer im Spiel aus dem Fach entnehmen darf, egal mit welchem Rang, bekommt die Anfrage, genehmigt sie oder lehnt ab, nimmt den Gegenstand selbst aus der Bank und bestätigt die Übergabe. Genehmigtes ist vorgemerkt. Über die eigene Anfrage entscheidet niemand selbst.
- **Ausgegeben** (wer entnehmen darf, dazu Offiziere): wer was bekommen hat, wer es genehmigt und wer es übergeben hat.
- **Verlauf:** reicht weiter zurück als das Log im Spiel, auch für Gold.
- Jeder sieht genau die Fächer, die er im Spiel öffnen darf. Die Rechte kennt das Addon je Rang: Es genügt, dass einer mit deinem Rang die Bank geöffnet oder die Gildenleitung den Rang in der Gildenverwaltung angeklickt hat. Änderungen gehen an alle weiter.

### Karte
- Gildenmitglieder erscheinen auf der Weltkarte als Murlocs in ihrer Klassenfarbe. Aussehen und Größe sind einstellbar.
- Ein Pin bleibt am letzten Ort, solange die Person online ist und teilt. Überfahren zeigt, wie alt der letzte Ping ist.
- Gesuchte erscheinen am ungefähren Ort der letzten Sichtung, etwa 30 Minuten kräftig und bis drei Stunden sichtbar.

### Meldungen
- Level-ups, Tode, Sichtungen und neue Aufträge erscheinen als kleine Leiste. Ein Klick öffnet die passende Seite.
- Im Kampf bleibt es still, danach kommen höchstens drei Meldungen und der Rest als eine Zeile. Ton, Größe, Dauer und Platz sind einstellbar, jede Meldung lässt sich dort testen. Auf Wunsch bleibt es auch in Dungeons und Raids still.

### Sprachen
Deutsch und Englisch, je nach Spielsprache.

## Befehle

| Befehl | Wirkung |
|--------|---------|
| `/am` | Fenster öffnen oder schließen |
| `/am config` | Einstellungen (auch `options` / `settings`) |
| `/am wanted` | Gesuchte |
| `/am bank` | Gildenbank |
| `/am prof` | Rezepte der Gilde |
| `/am sync` | Gildendaten jetzt abgleichen |
| `/am map` | Gilde auf der Karte an/aus |
| `/am share on` / `off` | Eigene Position teilen an/aus |
| `/am prof share on` / `off` | Eigene Berufe teilen an/aus |
| `/am diag on` / `off` / `show` / `death` | Diagnose für die Fehlersuche, bleibt auf deinem Rechner |
| `/am help` | Hilfe |

Weitere Kurzformen: `/angrymurlocs`, `/gr`. Knopf an der Minikarte: Linksklick öffnet das Fenster, Rechtsklick die Einstellungen.

## Privatsphäre

Beim ersten Öffnen fragt das Addon, was du teilen willst. Ändern kannst du es jederzeit in den Einstellungen unter **Profil**, jeweils einzeln:

- deine Position (standardmäßig nicht im Kampf und nicht auf Schlachtfeldern)
- deine Berufe und Rezepte
- deine Tode (und damit, wer dich getötet hat)
- deine Level-ups
- Gesuchte, die du siehst

Rolle und Main sieht die Gilde, sobald du sie einträgst. Aufträge, Zusagen und Nachrichten in der Werkstatt sieht sie, sobald du sie abschickst.

Verlauf und Bestand der Gildenbank gibt das Addon immer weiter, damit alle denselben Stand haben. Angezeigt werden nur Fächer, die man im Spiel sehen darf. Übertragen werden aber alle, und der Gildenkanal für Addons ist nicht verschlüsselt: Wer sich technisch auskennt, kann auch die anderen mitlesen.

Geteilt wird nur innerhalb deiner Gilde. Daten verschiedener Gilden und Realms bleiben getrennt.

## Grenzen auf WoW Forever

- Das Kampflog ist auf Forever für Addons gesperrt. Den Killer liest das Addon aus dem **Todesrückblick** (Death Recap) des Spiels. Ist dort kein Spieler eindeutig als Killer erkennbar, steht in der Meldung „Ursache unbekannt“, und auf der Wanted-Liste zählt nichts.
- Wer gerade im Ziel oder im Kampf war, gilt nie automatisch als Killer.
- Mit `/am diag death` siehst du, was das Spiel beim letzten Tod geliefert hat.

## Mitarbeiten

Ablauf, Einrichtung, Versionen und Releases: [CONTRIBUTING.md](CONTRIBUTING.md). Hinweise für KI-Agents wie Cursor oder Claude Code: [AGENTS.md](AGENTS.md).

Tests laufen ohne WoW mit LuaJIT, aus dem Repo-Root:

```
luajit Tests/run_all.lua
```

Was sich nur im Spiel prüfen lässt: [Tests/CLIENT_CHECKLIST.md](Tests/CLIENT_CHECKLIST.md).
