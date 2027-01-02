# AngryMurlocs 2.0: Design

Stand: 2027-01-01. Bauplan für die neue Hauptversion des Gilden-Addons. Bild-Entwurf: `docs/design-v2/` (ein Bild je Seite, dazu die Quelldateien mit allen Maßen, Symbolpfaden und dem Murloc-Kopf). Banner, Fähnchen und Symbole werden daraus als TGA erzeugt; die Schrift Protest Strike kommt neu dazu. Wo Bild und Text sich widersprechen, gilt der Text. Regeln aus `AGENTS.md` gelten weiter.

## Absicht

Das jetzige Addon kann viel, aber man findet wenig davon. Mit 2.0 versteht jedes Gildenmitglied das Addon ohne Erklärung: extrem modern, sehr einfach, unverkennbar Angry Murlocs. Auftraggeber ist der Gildenmeister, kein Entwickler.

**Gelungen ist es, wenn** ein Mitglied ohne Hilfe in unter einer Minute sieht, wer online ist, jemanden für ein Rezept findet und bei einem Auftrag zusagt.

**Nicht-Ziele in 2.0:** Raids und Beute (RaidSignup), „Nerglisch“, ein eigenes „Neu in dieser Version“-Fenster für spätere Versionen, freie Farbthemen. Die letzten beiden sind mögliche spätere Versionen.

**Gescheitert wäre es, wenn** gespeicherte Daten verloren gehen, alte Clients Fehler bekommen, das Addon Fächer der Bank anzeigt, die jemand im Spiel nicht sehen darf, oder die Oberfläche wieder in Unterpunkten versinkt.

## Entscheidungen des Gildenmeisters

- Komplett neues Addon, veröffentlicht unter dem alten: Ordner `AngryMurlocs`, gleiche CurseForge-Seite.
- Design: Gildenbanner als Menü, dunkles ruhiges Fenster, Meldungen mit Fähnchen.
- Bereiche: Übersicht, Gilde (neu mit Rolle und Main), Werkstatt (Berufe, Rezepte und Aufträge zusammen), Wanted, Gildenbank, Karte, Meldungen, Einstellungen auf einer Seite.
- Erster Start mit drei Fragen. Auftrag erstellen: Gegenstand, Menge, fertig.
- Raids/Beute und Nerglisch entfallen.
- Bank (neu entschieden am 01.01.2027): Jeder sieht im Addon genau die Fächer, die er im Spiel sehen darf, mit Bestand und vollem Protokoll, dazu Goldstand und Goldprotokoll. Der Abgleich läuft immer, ohne Schalter, über alle Mitglieder. Mitglieder fragen Gegenstände an, wer aus dem Fach entnehmen darf, entscheidet, egal welcher Rang. Aufträge sieht jeder ohne Anmeldung, geteilt wird erst, wenn jemand selbst mitmacht.
- Zuerst Fenster + Übersicht + Gilde zum Testen im Spiel. Veröffentlicht wird erst, wenn alles drin ist und er zustimmt.

## Betrachtete Wege

| Weg | Abwägung |
| --- | --- |
| A. Jede Zeile neu, auch der Datenaustausch | Sauberster Code. Wanted-Zähler, Rezept- und Auftragsabgleich wurden aber über viele Versionen im echten Spiel fehlerfrei gemacht; das alles müsste erneut reifen, und gemischte Gilden wären riskant. |
| **B. Alles Sichtbare und die Struktur neu, geprüfte Regeln und Nachrichtenformate übernehmen** | Spieler sehen ein komplett neues Addon. Daten und alte Clients bleiben verträglich, die bestehenden Tests sichern den Kern (mindestens 15 der 65 Testdateien laden alte Oberflächen und müssen vor deren Entfernen umgezogen oder ersetzt werden). **Gewählt** (Vorschlag des Entwicklers, der Gildenmeister überlässt die Technik). |
| C. Nur neue Farben auf die alten Fenster | Am schnellsten, heute mehrfach versucht und verworfen. Die Bedienung bliebe kompliziert. |

## Rahmen

- WoW Forever, Interface 16001. Kein Build-Schritt, keine Bibliotheken. Alle APIs müssen `Tests/ForeverApi_test.lua` bestehen.
- Das Kampflog ist gesperrt; Killer nur aus dem Todesrückblick, sonst „unbekannt“.
- Wire-Prefix `GildenRadar`, alle bestehenden Nachrichten und ihre Felder bleiben unverändert. Neue Daten nur über neue Tags, die alte Clients ignorieren.
- `AngryMurlocsDB` wird nur ergänzt: kein Feld umbenennen, umdeuten oder löschen. Ein Zurück auf 1.0.8 muss ohne Datenverlust gehen. Nicht mehr genutzte Felder (`ui.nerglishStyle`) bleiben liegen.
- `Core/BankLog.lua` und sein Speicherformat sind ein stabiler Vertrag: Felder und Bedeutung bleiben. Der Abgleich gleicher Einträge darf sich ändern (siehe Gildenbank).
- Spieltexte deutsch und englisch. Commits und Changelog englisch.
- Version **2.0.0** (Bedienung und Privatsphäre-Verhalten ändern sich grundlegend).

## Aufbau

Entwickelt wird im Branch `feature/v2`.

| Teil | Was damit geschieht |
| --- | --- |
| `Core/` Protocol, Queue, Comm, WantedLogic, BankLog, WorkshopLogic, RecipeSyncLogic, MetaReplyPolicy, RecipeCategories, WorkshopItemSearch, Util, Events, GuildRoster, ActivityLog, Diag, Sounds | bleibt, samt Tests; nur gezielt erweitert |
| `Modules/` Positions, MapPins, Professions, ProfRecipes, Wanted, WantedSync, WorkshopSync, WorkshopMailTrack, WorkshopGuildBankTrack, BankRead | bleibt als Datenschicht; enthaltene Anzeigeteile wandern in die neue Oberfläche |
| `Modules/Death.lua`, `LevelUp.lua`, `Core/Toasts.lua` | Erkennung und Warteschlange bleiben, Darstellung neu |
| `Modules/UI`, `WorkshopPanel`, `ProfRecipePanel`, `WantedPanel`, `GBankPanel`, `Options`, `MinimapButton`, `Core/Theme`, `Core/Nerglish`, `Modules/NerglishEvents` | entfallen, ersetzt durch `UI/` |
| `UI/` neu | `Style` (Farben, Schriften), `Widgets` (Knopf, Suchfeld, Liste, Schalter, Filter, Balken), `Window` (Banner, Kopf, Seitenwechsel), eine Datei je Seite, `Search`, `Toast`, `Minimap`, `Setup` |
| `Core/People.lua` neu | reine Regeln für Rolle und Main, mit Tests |

Seiten greifen nie direkt auf gespeicherte Tabellen zu, sondern auf Abfragen der Datenschicht, und zeichnen sich nach den bestehenden Bus-Nachrichten neu. Listen verwenden Zeilen wieder und zeichnen nur Sichtbares.

Befehle bleiben: `/am`, `config`, `wanted`, `prof` (öffnet Werkstatt → Rezepte), `sync`, `map`, `share`, `diag`, `help`. Neu: `/am bank`. Das vorläufige `/ambank` entfällt.

## Aussehen

- **Maße:** Der Entwurf ist 1160 × 716 Pixel groß, dazu das Banner mit Überstand (gesamt etwa 812 hoch). WoW rechnet mit 768 Einheiten Höhe, deshalb gilt der Entwurf × 0,8: Fenster 928 × 573, Banner gesamt etwa 650 hoch. Größe einstellbar von 80 bis 120 %, das Fenster bleibt mitsamt Banner immer im Bild, ist verschiebbar und merkt sich den Platz. Esc schließt es.
- **Farben:** Grund `#1b1614`, Zeile `#271e1a`, Feld `#30251f`, Linie `#3a2d26`, Banner `#a3161b`, dunkles Rot `#6d0d12`, Creme `#f6e6c6`, gedämpft `#bba98d`, Grün `#9acb2b` (Text darauf `#16200a`), Gold `#f5c518`, Naht `#d9bd8b`. Grün füllt nur Handlungen, Fortschritt und die Kopfzeile der Übersicht.
- **Schrift:** Überschriften „Protest Strike“ (OFL, Lizenz beilegen), Text Source Sans 3 (liegt schon bei). Namen mit Zeichen, die diese Schriften nicht haben, fallen auf die Spielschrift zurück. Keine Schrift unter 11 Einheiten.
- **Grafik:** Banner, Kopf, Symbole und Fähnchen als TGA mit Zweierpotenz-Maßen. Gegenstände zeigen ihr echtes WoW-Symbol.
- Aktiver Menüpunkt: cremefarbene Fläche, rote Schrift. Jeder Knopf hat sichtbare Zustände für Überfahren, Drücken und Gesperrt. Kein Zustand wird nur über Farbe gezeigt.

## Seiten

**Banner-Menü:** Übersicht, Gilde (Zahl online), Werkstatt (Zahl ungelesener Aufträge), Wanted, Gildenbank, Einstellungen. Kopfzeile: Titel, Suche, Schließen.

**Suche:** Ein Feld über allem. Ab zwei Zeichen ersetzt die Trefferliste die Seite: Rezepte, Aufträge, Mitglieder, Gesuchte, Bank-Gegenstände. Ein Klick springt zum Eintrag. Aus der Bank erscheint nur, was in sichtbaren Fächern liegt oder lag.

**Übersicht:** Kopfzeile mit Anzahl online, offenen Aufträgen und eigenen Zusagen. Links bis zu vier offene Aufträge, zuerst die eigenen Zusagen, dann die neuesten. Rechts Neues aus der Gilde: Level-ups, Tode, Sichtungen, neue Aufträge, Einlagen. Keine Entnahmen. Die Neuigkeiten bleiben je Gilde gespeichert, höchstens 50 Einträge und 7 Tage, nur auf dem eigenen Rechner.

**Gilde:** Filter Online/Alle, dazu Rolle. Spalten Name (Klassenfarbe), Stufe, Ort, Rolle, Beruf, Anflüstern. Offline steht „zuletzt online“. Ist jemand ein Twink, steht unter dem Namen „Twink von …“. Name, Stufe, Klasse, Ort und Online-Stand kommen aus der Gildenliste des Spiels, also auch von Mitgliedern ohne Addon.

**Werkstatt:** zwei Reiter.
- *Aufträge:* Filter Offen/Meine/Erledigt und Beruf. Zeile mit Symbol, Titel, Auftraggeber, Fortschritt und Zusage-Knopf. Der Knopf schlägt den kleineren Wert aus Rest und einem Stapel vor; die Menge lässt sich in der Detailansicht ändern. Dort auch Zusage zurückziehen, Lieferung per Post oder Bank, Bestätigen und Chat. Alle Abläufe aus 1.0.8 (mehrere Gegenstände, Verzauberungen, Daueraufträge) bleiben möglich. Raid-Markierung und Entfernen fremder Aufträge wirken in 1.0.8 tatsächlich nur bei der Gildenleitung; das bleibt so, und nur sie sieht die Knöpfe.
- *Rezepte:* „Wer kann mir das herstellen?“ Suche, Filter nach Beruf, Kategorien, Hersteller mit Online-Stand, Materialien, Anflüstern und „Auftrag daraus machen“.
- *Neuer Auftrag:* Gegenstand, Menge, Einstellen. „Mehr Angaben“ klappt Notiz, Lieferweg, Frist und weitere Gegenstände auf. Der Entwurf bleibt beim Schließen erhalten.
- *Zusehen ohne Anmelden:* Aufträge werden auch bei `shareWorkshop = false` empfangen und beim Login nachgefragt. Erst bei der ersten eigenen Handlung (Zusage oder Auftrag) fragt ein kurzer Satz im Ablauf nach dem Teilen und setzt den Schalter. Wer den Schalter ausstellt, sieht weiter, sendet aber nichts Eigenes.

**Wanted:** Liste mit Suche und Sortierung (Gefahr, zuletzt gesehen). Rechts Steckbrief mit Rang, Kills, letzter Sichtung, Opfern und „Auf der Karte zeigen“ (nur mit bekannten Koordinaten, sonst gesperrt mit Grund). Zählregeln unverändert.

**Gildenbank:** Bestand, Anfragen, Ausgegeben (wer entnehmen darf, dazu Offiziere) und Verlauf. Einzelheiten: `docs/plans/2027-01-01-v2-step7.md`.
- *Offizier* heißt: Gildenleitung oder ein Rang, der den Offizierschat lesen und schreiben darf.
- *Teilen:* immer, über alle Mitglieder mit 2.0. Im Gildenkanal laufen auch Fächer mit, die nicht jeder sehen darf; die Oberfläche blendet sie aus, technisch mitlesen ließen sie sich. Das ist bewusst so entschieden.
- *Abgleich:* `BankLog.Key` rundet auf die Uhrstunde, derselbe Vorgang kann je nach Lesezeit in zwei Stunden fallen und doppelt erscheinen. Vor dem Teilen wird das behoben: Einträge mit sonst gleichen Angaben gelten bei höchstens einer Stunde Abstand als derselbe Vorgang. Zuerst als Test. Gleiche Vorgänge derselben Person in dieser Zeit werden einzeln gezählt (fünf gleiche Stapel bleiben fünf): Jede Lesung wird Eintrag für Eintrag mit dem Gespeicherten gepaart.
- Empfangene Einträge landen im bestehenden Speicherformat.

**Karte:** keine eigene Seite. Pins wie bisher auf der Weltkarte, Stil und Größe in den Einstellungen.

**Einstellungen:** eine scrollbare Seite: Ich (Rolle, Main), Was die Gilde von dir sieht (Position, Berufe, Werkstatt, Tode, Level-ups, Sichtungen), Meldungen (an/aus je Art, Ton, Dauer, Platz), Karte (Pins, Stil, Größe), Fenster (Größe, Minikarten-Knopf). Jeder Schalter hat einen erklärenden Satz. Diagnose steht nur unter `/am diag`.

**Erster Start (überholt, siehe „Intro“):** Beim ersten Öffnen von 2.0, auch nach dem Update, drei Schritte: Was teilst du? (bestehende Werte vorbelegt), Welche Rolle?, Wer ist dein Main? Jeder Schritt ist überspringbar, und bis dahin gelten die alten Einstellungen. Das Fenster öffnet sich nie von selbst; der Minikarten-Knopf zeigt einen Punkt.

## Rolle und Main

- Gespeichert je Gilde unter `scopes[key].people[charKey] = { role, main, t }`. `role`: `TANK`, `HEAL`, `DPS` oder leer. `main`: voller Charaktername oder leer, leer heißt „das ist mein Main“ oder nicht angegeben.
- Jeder trägt nur für seinen gerade gespielten Charakter ein. Der Main muss in der Gildenliste stehen und darf nicht selbst ein Twink sein. Bei widersprüchlichen Angaben (Kette, Kreis, Main hat die Gilde verlassen) zeigt das Addon keinen Main.
- Neuer Tag `ME|1|role|main|t`, gesendet nach dem Login mit Zufallsverzögerung und bei Änderung, nur wenn etwas eingetragen ist oder gelöscht wurde. Angenommen nur für den Absender selbst. Angaben gelten, bis der Charakter die Gilde verlässt. Nach dem Login fragt jeder Client einmal mit `MEQ|1`; andere antworten mit ihrem eigenen `ME`, zufällig über 2 bis 20 Sekunden verteilt und höchstens einmal je Minute. Kein Weitersagen für andere: Wer offline ist, wird beim nächsten gemeinsamen Online-Sein bekannt.
- Nachtrag 02.01.2027: `ME` trägt am Ende Zweitrolle und „Main beantwortet“. Offiziere füllen Lücken für andere (`scope.peopleSet`, Tags `MEO` und `MEI`, `Modules/PeopleSync.lua`); jeder gibt diese Einträge weiter, der eigene Eintrag gilt immer.

## Meldungen und Minikarte

Meldungen: dunkle Leiste mit Fähnchen (grün Level-up, rot Sichtung, grau Tod, gold neuer Auftrag), Symbol, Titel, eine Zeile Text. Klick öffnet die passende Stelle. Im Kampf warten sie, danach nacheinander, höchstens drei aus derselben Kampfphase, der Rest als eine Sammelmeldung. Ausweichen vor Blizzard-Fenstern wie bisher. Das alte Murloc-Bild und der klassische Stil entfallen; gespeicherte Plätze und Dauer bleiben.

Minikarten-Knopf: Murloc-Kopf mit Zahl ungelesener Aufträge. Linksklick Fenster, Rechtsklick Einstellungen, ziehbar.

## Intro

Beim ersten Einloggen mit Version 2 läuft einmal ein Intro über den ganzen Schirm (`UI/Intro.lua`), danach fliegt das Banner an seinen Platz, das Fenster klappt daneben auf, das Banner wird zum Menü und die Tour beginnt. Die drei Fragen (Rolle, Main, Teilen) kommen nicht von selbst: In der Übersicht leuchtet die Karte „Charakter einrichten“, je Charakter, bis sie erledigt oder geschlossen ist. Es wartet, bis man in Ruhe steht (kein Kampf, kein Dungeon, kein Flug), und verschwindet sofort, wenn ein Kampf beginnt. Überspringen, Ton aus, Später und Escape gehen jederzeit, noch einmal ansehen mit `/am intro` oder in den Einstellungen. Die Musik `Media/Intro.ogg` ist das eigene Gildenlied ab dem ersten Refrain, mit leisem Anfang: „Angry Murlocs“ (mit Suno erstellt), die Bewegungen liegen auf dessen Takt. Film ohne Spiel: `luajit Tests/UIIntro_test.lua <neuer leerer Ordner> 25`, dann `python tools/v2_render.py <Ordner> screen`.

## Übergang

- 1.0.x und 2.0 tauschen Positionen, Berufe, Rezepte, Wanted, Aufträge, Tode, Level-ups und Sichtungen weiter aus. Rolle, Main und Gildenbank sehen nur 2.0-Clients.
- Vor dem ersten Test im Spiel wird `AngryMurlocs.lua` aus den SavedVariables gesichert, ebenso der installierte Ordner.

## Reihenfolge

1. Stil, Fenster, Banner-Menü, Übersicht, Gilde, Rolle/Main, erster Start. **Test im Spiel, Zustimmung des Gildenmeisters.** Noch nicht gebaute Bereiche zeigen „Kommt noch“. Diese Fassung wird nur bei ihm installiert, behält die Nummer 1.0.8 mit Zusatz „Test“ in der Anzeige und sendet keine Versionsmeldung, damit niemand zum Update aufgefordert wird. 2.0.0 steht erst in der Veröffentlichung.
2. Werkstatt (Aufträge, Rezepte, neuer Auftrag), Suche.
3. Wanted.
4. Gildenbank mit Teilen der Einlagen.
5. Karte, Meldungen, Einstellungen, Minikarte; alte Oberfläche entfernen.
6. Gesamttest mit mindestens zwei Clients (2.0 mit 2.0, 2.0 mit 1.0.8), dann Veröffentlichung nach seinem ausdrücklichen Ja.

Jeder Schritt endet mit grünen Tests und einem kurzen Test im Spiel.

## Tests

Neue Logik entsteht zuerst mit Test: People-Regeln, `ME`- und Bank-Nachrichten (auch kaputte und fremde), Empfang ohne Werkstatt-Anmeldung, Sichtbarkeit der Entnahmen in Bank, Suche und Übersicht, Erhalt einer echten 1.0.8-Datenbankstruktur samt Rückweg, Mehr-Client-Simulation 1.0.8 ↔ 2.0. Oberflächen bekommen Smoke-Tests: Jede Seite öffnet mit leeren, normalen und sehr großen Daten ohne Fehler. Testdaten verwenden erfundene Namen.

## Dem Entwickler überlassen

Dateischnitt innerhalb von `UI/`, genaue Abstände, Bewegungen, Texte für Leerzustände, genaue Felder der Bank-Nachrichten, Sendegrenzen innerhalb der bestehenden Warteschlange.
