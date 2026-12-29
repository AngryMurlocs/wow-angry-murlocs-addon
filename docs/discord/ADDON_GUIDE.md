# AngryMurlocs – Discord-Anleitung

Kopierfertige Nachrichten für Gildenmitglieder. Entwicklungsstand – Veröffentlichung nicht bestätigt. Basis: Release **1.0.8**.

---

## Nachricht 1

**AngryMurlocs – Gildenhilfe für WoW Forever**
Stand: Entwicklungsstand – Veröffentlichung nicht bestätigt. Basis **1.0.8**

Das Addon zeigt Gildenmitglieder auf der Weltkarte, sammelt Berufe und Rezepte, führt die Wanted-Liste, hilft bei Gildenaufträgen und meldet Tode und Level-ups. Geteilt wird nur in der eigenen Gilde.

**Schnellstart**
1. CurseForge-App oder ZIP von https://www.curseforge.com/wow/addons/angry-murlocs. Ordner `AngryMurlocs` nach `World of Warcraft\_forever_\Interface\AddOns\`.
2. Spiel neu starten. `/am` öffnet das Fenster (im Kampf nicht). Minimap-Knopf: Linksklick **Übersicht**, Rechtsklick **Einstellungen**.
3. Unter **Einstellungen → Freigaben** prüfen, was du teilst. Für die Werkstatt extra **An der Gildenwerkstatt teilnehmen** einschalten (Standard: aus).

**Übersicht**
Tabs: **Übersicht**, **Gildenwerkstatt**, **Wanted**, **Einstellungen**.
Auf der Übersicht: Status, **Sync jetzt**, **Neues aus der Gilde**, **Gildenaufträge** und **Für dich**.
**Addon-Nutzer · 10 Min.** heißt: in den letzten zehn Minuten per Addon gehört. Das ist kein Online-Status der ganzen Gilde.
**Sync jetzt** oder `/am sync` gleicht Wanted und Berufsstufen ab. Rezepte holst du unter **Gildenwerkstatt → Rezeptsuche → Rezeptdaten aktualisieren**.

---

## Nachricht 2

Entwicklungsstand – Veröffentlichung nicht bestätigt.

**Karte**
Gildenmitglieder erscheinen auf der Weltkarte als Murlocs in Klassenfarbe. Der Pin bleibt am letzten bekannten Ort, solange die Person online ist und ihre Position teilt. Überfahren zeigt Name, Stufe, Zone und das Alter des letzten Pings. **Tot** erscheint nur, wenn die Person Tode teilt.

So geht's: Weltkarte öffnen. Pins an/aus mit `/am map` oder **Einstellungen → Karte → Gildenpins auf der Weltkarte**.
Stil und Größe: **Murloc-Köpfe** (Standard), **Ganzkörper (alt)** oder **Ringe (Gold)**. **Überlappende Pins auseinanderziehen** rückt gleiche Orte auseinander.

Deine Position teilen: **Einstellungen → Freigaben → Meine Position teilen**, oder `/am share on|off`.
Standard: **Position nur außerhalb vom Kampf senden** und **In Schlachtfeldern/Arena nicht senden**. **In Instanzen nicht teilen** ist extra und standardmäßig aus.
Ausschalten stoppt neue Sends und nimmt deinen Pin bei anderen mit aktuellem Addon von der Karte. Bei älteren Addon-Versionen kann der letzte Pin noch kurz stehen bleiben. Schon empfangene Pins anderer holst du nicht als Verlauf zurück.

Wanted-Sichtungen auf der Karte: **Wanted-Sichtungen anzeigen**. Roter Pin am ungefähren Ort, etwa 30 Minuten kräftig, bis drei Stunden sichtbar. Koordinaten kommen nur, wenn der Melder seine Position teilt. Das ist keine lückenlose Ortung.

---

## Nachricht 3

Entwicklungsstand – Veröffentlichung nicht bestätigt.

**Gildenwerkstatt**
Gemeinsame Aufträge: Gegenstand, Verzauberung, Raid oder dauerhafte Aufgabe.

So geht's: `/am` → **Gildenwerkstatt**. Links unter **Aufträge**: **Passende**, **Alle offenen**, **Meine Aufträge**, **Archiv**.
Beim Öffnen der Aufträge fragt das Addon nach Teilnahme. **Teilnehmen** schaltet **An der Gildenwerkstatt teilnehmen** ein.
Ohne Teilnahme kommen keine Aufträge an, und du kannst weder erstellen noch zusagen.
**+ Auftrag erstellen** → Art wählen → ausfüllen → veröffentlichen. Raid- und Daueraufträge nur als Offizier.
Danach z. B. **Übernehmen**, **Anmelden**, **Lieferung vorbereiten**. Lieferweg je Auftrag: Post, Gildenbank oder persönlich. Nach der Vorbereitung Post öffnen bzw. **Übergabe melden**. Der Ersteller bestätigt den Eingang.

`/am prof` öffnet denselben Tab. Demo nur zum Test: `/am ws demo` oder `/am ws demo item`.
Volle Bretter: zuerst einen offenen Auftrag schließen oder erledigen.

---

## Nachricht 4

Entwicklungsstand – Veröffentlichung nicht bestätigt.

**Handwerker**
Liste der Gildenberufe mit Fertigkeit, Suche und Filter.

So geht's: `/am` → **Gildenwerkstatt → Handwerker**. Berufssymbol anklicken öffnet den Katalog dieses Mitglieds.
**Nur kürzlich aktive Addon-Nutzer** filtert nach frischem Addon-Traffic, nicht nach dem echten Loginstatus.
Eigene Berufe teilen: **Einstellungen → Freigaben → Meine Berufe teilen**, oder `/am prof share on|off`.

**Rezeptsuche**
Wer in der Gilde ein Rezept kennt, mit Materialien.

So geht's: **Gildenwerkstatt → Rezeptsuche**. Feld **Gegenstand oder Rezept**, oder einen Beruf öffnen. Innerhalb eines Berufs stehen Rezepte in aufklappbaren Kategorien. Ohne bekannte Kategorie: **Sonstiges**. Die Textsuche ohne Beruf bleibt eine flache Liste.
Rezept öffnen, Hersteller wählen, **Anfragen**. Der Text ist bearbeitbar. **In Flüsterchat** legt ihn nur bereit — du sendest selbst. Das ist kein bestätigter Auftrag.
**Werkstatt** legt aus dem Rezept einen Auftragsentwurf an. Veröffentlichen erst nach deiner Bestätigung.

Eigene Rezepte: Berufsfenster einmal öffnen. Für einen vollen Scan Suche und Filter im Berufsfenster leeren. Status steht unter **Einstellungen → Protokoll → Status**.
Leere Suche heißt nur: in den vorhandenen Daten kein Hersteller. Das ist keine Aussage über die ganze Gilde.

---

## Nachricht 5

Entwicklungsstand – Veröffentlichung nicht bestätigt.

**Wanted**
Wird ein Gildenmitglied von einem Spieler der Gegenseite getötet, kommt der Killer auf die Liste. Jeder weitere Kill erhöht das Level.

Ränge: **Markiert** (ab 1), **Gesucht** (ab 3), **Kopfgeld** (ab 5), **Erzfeind** (ab 8), **Gildenschreck** (ab 12).

So geht's: `/am` → **Wanted** oder `/am wanted`. Zeile anklicken für Details. Suche, Sortierung, Seiten, **Nur Sichtungen der letzten 5 Minuten**.
Nimmst du einen gesuchten Spieler ins Ziel, meldet das Addon die Sichtung. **Wanted-Sichtungen teilen** muss an sein.
Liste gleicht sich beim Login ab, oder mit **Sync jetzt**.

Grenze: Duelle, Schlachtfelder, Arenen, Tode durch Monster oder Umgebung zählen nie. Gilden- und Gruppenmitglieder auch nicht. Unklarer Killer zählt nicht. Opferberichte sind Angaben von Addon-Clients, keine serverbestätigten Kills.
Einträge entfernen geht in dieser Version nicht über die Liste.

---

## Nachricht 6

Entwicklungsstand – Veröffentlichung nicht bestätigt.

**Tode und Level-ups**
Gildenmitglieder sehen den Tod oder das Level-up anderer als Meldung. Deinen eigenen Tod und dein eigenes Level-up siehst du selbst nicht als Toast.
Meldungen warten, bis du aus dem Kampf bist, und erscheinen nacheinander.

So steuern: **Einstellungen → Freigaben → Gilden-Tode teilen** (steuert auch Wanted-Meldungen) und **Level-Ups teilen**.
Anzeige, Ton, Größe, Dauer: **Einstellungen → Meldungen → Tod** bzw. **Level-Up**.

**1.0.8:** Stirbt ein Priester und läuft danach **Geist der Erlösung** aus, bleibt es bei einer Gilden-Todesmeldung mit der ursprünglichen Ursache. Nach einer echten Wiederbelebung wird ein neuer Tod wieder gemeldet.

Grenze: In Schlachtfeldern und Arenen gibt es keine Gilden-Todesmeldung. Den Killer liest das Addon aus dem Todesrückblick. Ist dort niemand eindeutig, steht **Ursache unbekannt**, und Wanted zählt nichts.

---

## Nachricht 7

Entwicklungsstand – Veröffentlichung nicht bestätigt.

**Einstellungen**
`/am config` oder Rechtsklick auf den Minimap-Knopf.

**Freigaben:** Position, Berufe, Werkstatt-Teilnahme, Tode/Wanted, Level-ups, Sichtungen. Ausschalten verwirft noch wartende Nachrichten dieser Art. Bereits empfangene Kopien anderer lassen sich nicht zurückholen.

**Karte:** Pins, Sichtungs-Pins, Stil, Größe.

**Meldungen:** Tod, Level-Up, Sichtungshinweise auf dem Bildschirm.

**Oberfläche:** Fenster und Toasts verschieben, Minimap-Knopf, Töne. **Murloc-Rufe:** **Aus** (Standard), **Nerglish** oder **Schmäh**. Dann schreit dein Charakter selten per `/y`, z. B. bei Gilden-Tod, Level-up, Sichtung, seltener Beute oder zwischendurch. Höchstens wenige Rufe pro Stunde. Nur in Hörweite, kein Gilden-Chat.
**Öffentlich testen (/y)** hören Spieler in der Nähe. Tasten: Esc → **Tastaturbelegung** → AddOns → **AngryMurlocs**. Nach neuem Addon-Stand den Client ganz neu starten, dann Taste zuweisen.
Draußen wartet ein automatischer Ruf auf Klick oder Taste. Test und Schmäh-Tasten schreien sofort.

**Protokoll:** **Status** für normale Hinweise dieser Sitzung, z. B. erfasste Rezepte. **Debug** nur lokal. `/am diag` bleibt auf deinem Rechner.

---

## Nachricht 8

Entwicklungsstand – Veröffentlichung nicht bestätigt.

**Wichtige Befehle**
`/am` – Fenster
`/am config` – Einstellungen
`/am wanted` – Wanted
`/am prof` – Gildenwerkstatt
`/am sync` – Wanted und Berufsstufen jetzt abgleichen
`/am map` – Kartenpins an/aus
`/am share on|off` – eigene Position teilen
`/am prof share on|off` – eigene Berufe teilen
`/am ws demo` – Werkstatt-Demo (kein echter Auftrag)
`/am diag death` – was das Spiel beim letzten Tod geliefert hat
`/am help` – Hilfe
Auch: `/angrymurlocs`, `/gr`.

**Wenn Daten fehlen**
• Anderes Mitglied braucht das Addon und die passende Freigabe.
• Pins: Weltkarte offen, Position teilen an, nicht im Kampf (wenn so eingestellt).
• Berufe: `/am sync`, beim anderen **Meine Berufe teilen**.
• Rezepte: Berufsfenster öffnen, dann **Rezeptdaten aktualisieren**. `/am sync` holt keine Rezepte.
• Wanted leer: Login abwarten oder **Sync jetzt**. Tod muss außerhalb von Duell/Schlachtfeld/Arena und mit erkennbarem Spieler-Killer passiert sein.
• Werkstatt leer: Teilnahme einschalten. Beide Seiten brauchen das Addon.
• Nach Login kurz warten, falls Listen erst nachziehen.

Geteilt wird nur in der Gilde. Daten verschiedener Gilden bleiben getrennt.
