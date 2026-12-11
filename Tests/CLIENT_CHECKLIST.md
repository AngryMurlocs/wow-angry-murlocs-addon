# AngryMurlocs 0.9.0 — Client-Checkliste (WoW Forever)

Diese Punkte lassen sich nur im echten Client prüfen. Die Lua-Tests (`luajit Tests/run_all.lua`) simulieren Logik, Protokoll und mehrere Clients mit gestubbter WoW-API. Sie ersetzen keinen Ingame-Test.

Vorbereitung: Mindestens zwei Accounts oder zwei Gildenmitglieder mit 0.7+, ideal 0.8.1; optional ein drittes mit 0.6.1. Vorher SavedVariables sichern (`WTF\Account\<Account>\SavedVariables\AngryMurlocs.lua`). Auf allen Clients `/am diag on`.

Ergebnis je Punkt notieren: OK / Fehler + `/am diag show`-Auszug.

## 0. Laden und Migration

- [ ] Addon lädt ohne Lua-Fehler (BugSack). Chat zeigt „AngryMurlocs 0.9.0 loaded“.
- [ ] Bestehende Wanted-Einträge aus 0.6.1 sind noch da, mit demselben Level (Tooltip: „Altdaten aus 0.6.x“).
- [ ] Teilen-Einstellungen, Pin-Stil, Pin-Größe und Toast-Positionen sind unverändert.
- [ ] `/reload` zweimal: Level und Einträge bleiben gleich.

## 6. Viele Mitglieder loggen gleichzeitig ein

- [ ] 3+ Mitglieder loggen innerhalb weniger Sekunden ein. Nach ca. 30 s zeigt Tab „Allgemein“ bei allen „Wanted-Sync: vollständig …“ oder „Kein antwortendes Gildenmitglied“ (nur wenn sonst niemand 0.7+ hat).
- [ ] `/am diag show`: `sent_*`-Zähler steigen nicht weiter, wenn niemand etwas tut (keine Sync-Schleife). `queue=0` nach spätestens 2 Minuten.
- [ ] Ladebildschirm (Instanz betreten/verlassen) startet **keinen** neuen Wanted-Sync (Diag-Log zeigt kein neues `sync pending`).
- [ ] Sync-Button ist während des Syncs grau und danach wieder klickbar.
- [ ] Kein Disconnect und keine Chat-Drosselungsmeldung während des Syncs.

## 8. Sichtungs-Frische + Pin-Fading (0.8.0+)

- [ ] Wanted-Spieler anvisieren: Sichtung erscheint bei anderen mit Zone und Melder.
- [ ] Innerhalb ~60 s: Liste/Tooltip „frisch“ (+); nach 1–5 Min „aktuell“; nach 5+ Min „veraltet“ (*). Panel offen lassen — Markierung wechselt ohne Reload.
- [ ] Weltkarte: Gilden-Pin voll sichtbar; nach ~45 s ohne Update blasser; bei 60 s weg.
- [ ] Zwei Pins auf demselben Punkt: nebeneinander, Reihenfolge bleibt nach einem Update gleich. Drei als Dreieck, vier als Raster. Eine Reihe von Spielern entlang einer Straße bleibt auf den echten Positionen.
- [ ] Karte zoomen: die Gruppe bleibt zusammen und die Pins überdecken sich nicht neu. Hover hebt den Pin und zeigt die Frische-Zeile.

## Wanted-Sichtungs-Pins auf der Weltkarte (Unreleased)

Client-Build notieren: `/dump GetBuildInfo()` → ________

Vorbereitung: zwei Gildenmitglieder A/B, gleicher bekannter Wanted-Eintrag, Karte + „Wanted-Sichtungen anzeigen“ an, Positionsfreigabe an.

- [ ] A visiert das Wanted-Ziel an; B öffnet die Karte erst danach. Beide sehen denselben roten Fadenkreuz-Pin (Asset, ca. 24 px) am Melder-Standort.
- [ ] Tooltip: Name · Zone · Alter · gesehen von …; Zusatz „Ungefährer Sichtungsort“.
- [ ] Kartenzoom: Pin bleibt am Ort; persönlicher Wegpunkt bleibt frei.
- [ ] Karte offen lassen: Pin nach ~30 Min blasser; bei genau 3 h weg (ohne neue Sichtung).
- [ ] Zielwechsel im Kampf: Alarm/Sendepause wie bisher; kein Extra-Klick nötig.
- [ ] Positionsfreigabe aus: Sichtungstext kommt noch, Pin-Koordinaten nicht (Zone-only).
- [ ] Höchstens ein Pin pro Wanted-Ziel; neuere Sichtung mit Koordinaten versetzt ihn.

## Kartenpins hinter anderen Symbolen (0.11.10)

- [ ] Weltkarte: Murloc liegt hinter Quest-!, Kiste und Pins anderer Addons.
- [ ] Freier Murloc: Tooltip mit Name und Frische. Hover legt ihn über andere Murlocs, nicht über das Quest-Symbol.
- [ ] Zoom und Cluster wie bisher.
- [ ] Berufe: Online zuerst; Offline gedimmt mit ·; bei >40 Einträgen Seiten `<` `>` und Kopfzeile „Top 40 von N“.
- [ ] Mehrere Tode/Level-Ups schnell hintereinander: Toasts nacheinander (Tod vor Level), kein Überlappen, im Kampf Pause bis Kampfende.

## Meldungen und Blizzard-Fenster (Unreleased)

- [ ] Sterben, während eine Gilden-Todesmeldung läuft: Das Fenster „Geist freilassen“ liegt oben und ist klickbar. Überschneidet sich die Meldung, rutscht sie einmal direkt darunter und bleibt dort bis zum Ende der Anzeige.
- [ ] Meldung in den Einstellungen nach links verschoben, sodass sie das Fenster nicht berührt: Sie bleibt beim Öffnen des Fensters an ihrer Stelle.
- [ ] Nächste Meldung nach dem Ausweichen erscheint wieder an der gespeicherten Position.
- [ ] Beim Verschieben in den Einstellungen weicht die Meldung nie aus.
- [ ] Beide Stile (Murloc-Bild und klassische Leiste) und die Level-up-Meldung verhalten sich gleich, z. B. bei einer Gruppeneinladung.

## 11. Gilden-/Realmwechsel und gemischte Versionen

- [ ] Forever-Login / Reload: Realm-APIs dauerhaft leer — Wanted/Berufe erscheinen nach Club-ID (`GetGuildClubId` / `INITIAL_CLUBS_LOADED`); kein Zwischen-Bucket `Realm::Gilde`; Listen nach `/reload` weiter da. Ingame-Befund: Club-ID nach Login und nach `/reload` für dieselbe Gilde stabil?
- [ ] Gildenumbenennung: gleicher Club-Scope, Listen bleiben; Anzeigename aktualisiert.
- [ ] Belegter Altbereich `CAMWOWEU4Realm6PvP::Angry Murlocs`: nach Login/Reload ohne Popup in `club:<id>` übernommen; kein zweiter Import. `::Angry Murlocs` ohne Herkunftsbeleg bleibt liegen. Login/Gildenwechsel: kein Import-Popup. Andere Club-ID nie übernehmen.
- [ ] Leerer Realm + zwei Mitglieder mit gleichem Vornamen (z. B. `Vorname-NachnameA` / `Vorname-NachnameB`): Level-up / Tod des anderen kommt an (nicht als eigenes Echo verworfen). Build und gesehene Namensformen notieren.
- [ ] Wanted: alter Eintrag (Import aus belegtem Altbereich) — Sichtung aktualisiert denselben Eintrag; weiterer Kill erhöht die Stufe. Nach `/reload` mit leerem Realm unverändert.
- [ ] Berufe: alter Rezeptkatalog desselben Charakters unter heutigem Namen (ohne Legacy-Suffix) öffnen und ein Update empfangen; zwei gleichnamige Vornamen mit anderem Nachnamen bleiben getrennte Besitzer.
- [ ] Zwei Gildenmitglieder tauschen Wanted/Berufe; Charakter ohne Gilde und gleichnamige andere Club-ID erhalten nichts. Gildenwechsel bei laufender Übertragung: alte Queue/Fragmente nicht in neuem Bereich.
- [ ] Charakter in Gilde B einloggen: Gilde-A-Wanted-Einträge und Berufe erscheinen **nicht**.
- [ ] Zurück zu Gilde A: alte Einträge sind wieder da, nichts aus Gilde B ist hineingemischt.
- [ ] 0.6.1-Client meldet einen Tod/Clear: 0.7+-Clients ändern nichts. `/am diag show` zählt `legacy_ignored`.
- [ ] 0.7+-Sync-Anfrage wird von 0.6.1-Clients nicht beantwortet (erwartet).

## 12. Bestehende Funktionen

- [ ] Pin-Stile Heads / Body / Rings wechseln; Größenregler wirkt auf alle drei.
- [ ] Wanted-Suche, Sortierung (Gefahrenstufe / zuletzt gesehen), Seiten `<` `>`; Fußzeile „1–40 von N · Seite …“.
- [ ] Wanted-Zeile: Name in Klassenfarbe (nach Target-Sichtung oder POS/Prof-Cache). Detail zeigt Kill, Sichtung, Quellen, Opfer.
- [ ] Minimap: Button ist Kind von `Minimap` (UI-Packs können ihn sammeln); Linksklick Hauptfenster, Rechtsklick Einstellungen; Ziehen verschiebt den Button.
- [ ] `/am config` öffnet Esc-Settings-Kategorie (Stub) wenn `Settings` API da; Button „Einstellungen öffnen“ → Addon-Tab.
- [ ] Optionen: Hinweis unter „Gilden-Tode teilen“ / Privacy überdeckt keine Checkboxen.
- [ ] General: Discord-Icon kopiert Invite (URL nicht dauerhaft sichtbar); Popup mit EditBox.
- [ ] Optionen: Häkchen „Gilden-Tode teilen“ zeigt den Hinweistext; Ausschalten → eigener Tod erscheint bei anderen weder als Toast noch in Wanted; Positions-Pin zeigt keinen Tot-Status.
- [ ] Optionen bei **640 × 460**: linke Seitenleiste flach (kein rotes Panel-Chrom), aktiver Eintrag grün; Abstand vor Oberfläche. Haupt-Tabs etwas größer. Seitentitel rechts; Oberfläche: kurze Labels, Hint eng am Reset, größere Lücke zur Minimap-Gruppe; „Position sperren“ ausgegraut wenn Button aus (SV bleibt). Notes/Pins/Resets in der rechten Breite ohne Overlap. Sound-Menü schließt bei Bereichswechsel/Fenster zu.
- [ ] Optionen Layout-Flow: Freigaben — Notes unter Checkboxen, keine Überlagerung; Karte — kleiner Abstand vor Pin-Kacheln, „Pin-Größe“+Slider darunter sichtbar.
- [ ] `/am sync`, `/am diag show`, `/am diag off` funktionieren.
- [ ] Admin-Tab: nur als Gildenlead/Offizier sichtbar; als Member fehlt der Button. Promote/Demote → Button erscheint/verschwindet (ggf. Roster kurz aktualisieren). Placeholder-Text im Tab.

## Plündermeister / Beute (Unreleased — Client noch ungeprüft)

Nur im Spiel prüfbar. Build, Instanz und Ergebnis notieren.

- [ ] **Zugang zum Beutefenster:** Nur Raidleitung (bzw. bestimmter Plündermeister) im Raid öffnet `/am loot`. Alle anderen und jeder außerhalb des Raids bekommen „Das Loot-Fenster ist nur für Raidleitung und Plündermeister.“ Raider bekommen weiterhin das Würfelfenster.
- [ ] Beuteart Plündermeister: Der Plündermeister des Spiels darf das Fenster auch öffnen und würfeln lassen.
- [ ] Fenster offen, dann Raidleitung abgeben oder jemand anderen bestimmen: Fenster schließt sich mit derselben Zeile.
- [ ] **Absender-Prüfung:** Ein Raider ohne Rolle kann kein Würfelfenster und keine Zuweisung bei anderen auslösen (z. B. `/run` mit gefälschter Nachricht): nichts passiert. Nach `/reload` des Plündermeisters kommen seine Würfel-Starts weiter bei allen an.
- [ ] Im Kampf (Namen evtl. „secret“): Kommen Würfel-Starts noch an? Wenn nicht, ist das gewollt (ungeprüfte Absender werden verworfen); Ergebnis notieren.
- [ ] **Mitschreiber:** Ein Gezeitenorakel, Orakel oder Gezeitenlord ist im Raid, aber nicht Raidleitung. `/am loot` öffnet sich, oben steht „du schreibst mit“. „Abend starten“ geht, Bosse und Gruppen-Loot-Gewinner landen in seiner Liste, „String erstellen“ geht. Würfeln starten und Zuweisen sind gesperrt. Ein Mitglied mit anderem Rang bekommt weiter „nur für Raidleitung, Plündermeister und Offiziere“.
- [ ] **Gruppen-Loot ohne Addon:** Beuteart „Plündern als Gruppe“, Raidleitung öffnet die Leiche nicht, alle würfeln Bedarf/Gier. Jedes Item steht genau einmal in der Liste, mit Gewinner und Wurf (Status „Übergeben“). Gewinnt die Raidleitung selbst, bleibt es bei einem Eintrag. Öffnet die Raidleitung vorher die Leiche, bekommt dieser Eintrag den Gewinner, kein zweiter. Falls nichts erscheint: Gewinner-Zeile aus dem Chat kopieren und notieren.
- [ ] **Plündermeister-Beute erlaubt?** In einer Raid-Instanz Beuteart auf Plündermeister stellen. Klappt das in Forever? Liefert `IsMasterLooter()` true, zeigt `GetMasterLootCandidate` die Raidmitglieder, und kommt das Item mit „Jetzt geben“ / Bestätigen per `GiveMasterLoot` beim Gewinner an (Liste zeigt „Übergeben“)? Wenn nicht: Ergebnis notieren, dann läuft alles über Handel.
- [ ] **Chat „secret“ im Kampf?** In einer Instanz im Bosskampf `/roll` würfeln lassen. Erscheint der Wurf in der Liste, oder kommt „Würfe sind hier im Kampf nicht lesbar“? Wenn secret: im Raid ansagen, dass erst nach dem Kampf gewürfelt wird.
- [ ] **Chat senden in Instanzen:** Raidwarnung (Würfeln starten) und Raidchat (Gewinner, Übergabe) kommen in der Instanz an, auch kurz nach einem Bosskill. Wenn nicht, erscheinen die Texte nur lokal im eigenen Chat.
- [ ] **Würfeln ohne Countdown (Standard):** „Würfeln starten“ → Raidwarnung „… Der Plündermeister beendet das Würfeln.“ ohne Sekunden. Würfe kommen live in die Liste, auch nach Minuten. Der Knopf heißt jetzt „Würfeln beenden“; Klick → Raidchat „Würfeln für … ist beendet.“, danach Gewinner zum Bestätigen. Würfelfenster der Raider zeigt „Offen, bis der Plündermeister beendet“ und schließt sich beim Beenden.
- [ ] **Mit Countdown:** Haken „Mit Countdown“, Sekunden im Feld ändern (z. B. 30, Enter). Raidwarnung nennt die Sekunden, Raidchat sagt „noch 10 Sekunden“ und „noch 5 Sekunden“ (je einmal), dann „ist beendet“. „Würfeln beenden“ beendet vorzeitig. Einstellung bleibt nach `/reload`. `/am loot countdown 45`, `… on`, `… off` stellen dasselbe ein; Werte außerhalb 5–120 werden begrenzt.
- [ ] **Chat-Kommentar:** Ein Raider ohne Addon sieht im Raidchat jeden Schritt: Start, Countdown, Ende, Gleichstand und wer neu würfelt, Gewinner mit Wurf, manuelle Zuweisung, Entzaubern, Gildenbank, geänderter Gewinner („… geht jetzt an X statt an Y“), Übergabe. Kein Text pro einzelnem Wurf.
- [ ] Würfelfenster bei Raidern mit Addon: Item, eigenes getragenes Item im Platz, „Würfeln“ würfelt 1–100 und schließt; das getragene Item steht beim Plündermeister neben dem Wurf.
- [ ] Raider ohne Addon: `/roll` zählt; `/roll 50` (1–50) und zweiter Wurf zählen nicht; Gewinner in Reichweite → getragenes Item per Inspect.
- [ ] Gleichstand: nur die Gleichen bekommen das Fenster erneut, Nachwürfe stehen in der Liste.
- [ ] Würfe auf einem deutschen und einem englischen Client werden erkannt (`RANDOM_ROLL_RESULT`).
- [ ] **Handelshelfer:** „Jetzt geben“ öffnet den Handel mit dem Gewinner und legt das Item in den ersten freien Platz. Der Handel wird nicht automatisch angenommen. Nach „Handel abgeschlossen“ steht der Eintrag auf „Übergeben“.
- [ ] Gewinner öffnet selbst den Handel mit dem Plündermeister: alle ihm zugewiesenen Items (auch mehrere) liegen sofort im Handel, angenommen wird nicht automatisch.
- [ ] „Jetzt geben“, Gewinner weiter als ca. 11 m weg: kein Handel, stattdessen Flüstern „Komm bitte zu mir …“ und eine Zeile im eigenen Chat. Erneuter Klick innerhalb von 30 s flüstert nicht nochmal.
- [ ] Handel ohne Knopf: Item aus der Liste an den Gewinner → „Übergeben“; an jemand anderen → Zuweisung „trade“ an diese Person.
- [ ] Handelszeit: Tooltip eines frisch erbeuteten Items zeigt in Forever vier Stunden? Die Zeit im Fenster („Noch etwa … Minuten handelbar“) passt zum Tooltip (deutscher und englischer Client). Warnung etwa 15 Minuten vor Ende.
- [ ] Bosskill (`ENCOUNTER_END`) erscheint im Export als B-Zeile; Items danach tragen die Encounter-ID.
- [ ] Raidleitung bestimmt über „Plündermeister…“ jemand anderen: alle Clients zeigen den neuen Namen; ein später beigetretener Raider erfährt ihn auch.
- [ ] `/reload` mitten im Abend: Liste und Zustände bleiben; „String erstellen“ liefert denselben Inhalt. Der String lässt sich auf murlocs.eu einfügen.
- [ ] Namen im String: Format der Charakternamen (mit Leerzeichen / Bindestrich, ohne Realm) passt zu den Namen auf murlocs.eu.

## 13. UI-Redesign — Sichtprüfung (nur Client; Lua-Smoke deckt Layout nicht ab)

### Übersicht (General)

- [ ] Hauptreiter: Übersicht · Gildenwerkstatt · Wanted · Raids · Einstellungen; aktiv dunkelgrün+Gold, inaktiv dunkelrot+Gold.
- [ ] Kopf: Gildenname links, Version rechts; darunter kurzer Wanted-Abgleich-Status.
- [ ] **Gildenaufträge:** offene Raid- und Daueraufträge für alle sichtbar (auch ohne Zusage); Mengen-Jobs erscheinen hier nicht; „Zum Auftrag“ öffnet Detail mit Zurück zur Übersicht; Titel mit Badge [Raid]/[Dauerhaft]; Icon+Titel+Meta lesbar (nicht nur Button); Sektion nicht unnötig hoch.
- [ ] **Für dich:** nur eigene offene Werkstatt-Zusagen; zwei Zusagen → beide „Zum Auftrag“ öffnen jeweils den richtigen Eintrag; geänderte Zusage nach Rückkehr sofort sichtbar; Titel mit Badge [Gegenstand]/[Verzauberung]/[Raid]/[Dauerhaft]; darunter Feed sichtbar.

- [ ] **Neues aus der Gilde:** bestehender Sitzungs-Feed (Level-Up / Sichtung / …); Leerzustand verständlich; keine Raid-Entwürfe.
- [ ] Details/Hilfe erreichbar ohne Für-dich/Feed zu verdecken; Statuskarten + Position/Pins/Sync liegen unter Details.
- [ ] Fensterbreite ~640; lange DE-Titel: Status und Aktionsbutton lesbar.
- [ ] Raids-Reiter: Stub/Hinweis (kein Kalender bis Teil 2).
- [ ] DE- und EN-Texte: nichts abgeschnitten/überlappend.

### Gildenwerkstatt — UI-Vorlagen (Teil 1)

- [ ] Brett: Filter Offen/Meine/Erledigt + „+ Neuer Auftrag“; Zeile Icon/goldener Titel/Kontext/Status; Klick → Detail.
- [ ] Detail: Zurück = **Zum Brett** (Filter+Scroll) bzw. **Zur Übersicht** bei Einstieg über Für dich.
- [ ] Mengenwahl **inline** im Detail (−/Zahl/+ / „N Stück zusagen“ / Abbrechen); kein zweites Overlay-Konzept.
- [ ] Teilbelieferung 20 Bedarf / 8 zugesagt / 5 geliefert → 3 ausständig, 5 geliefert, 12 frei; Doppelklick/Sync ändert nichts.
- [ ] Bildvergleich Übersicht / Brett / Detail bei gleicher UI-Skalierung vs. Vorlagen (Deploy allein zählt nicht).

### Berufe (Unterreiter)

- [ ] Unterreiter **Übersicht** / **Rezeptsuche** gleiche Position/Breite; Start = Übersicht.
- [ ] Übersicht: Suche, Beruf, Mindestfertigkeit, „Nur kürzlich aktive“, Reset, Sync erreichbar.
- [ ] Beruf gewählt + Min-Skill: nur dieser Beruf zählt.
- [ ] Zeile: Name Klassenfarbe; feste Berufsicons + Skill; Nebenberufe als Icons; Volltext im Tooltip.
- [ ] Klick **Icon** → Rezeptliste dieses Mitglieds; Klick **Name** → Anflüstern.
- [ ] Sort / Seitenfuß / Leerzustände wie zuvor.

### Rezept-Unterkategorien (Unreleased — Client noch ungeprüft)

Voraussetzung: Forever-Build + Locale notieren. Lua-Suite deckt Logik ab; Darstellung/Scroll hier bestätigen.

- [ ] Mitgliederkatalog: Beruf → geschlossene Kategorieköpfe mit Zähler; Aufklappen nur dieser Gruppe; Footer „X Rezepte · Y Kategorien“.
- [ ] Suche im Katalog findet Treffer aus geschlossenen Gruppen; Suche leeren stellt Aufklappzustand wieder her.
- [ ] Detail → Zurück: Gruppen + Scrollposition erhalten.
- [ ] Unten Gruppe schließen / Suche bei Scroll ändern: keine leeren Löcher, keine Geister-IDs.
- [ ] Rezeptsuche: Beruf wählen → gleiche Unterkategorien; zwei Hersteller → eine Rezeptzeile; globale Suche ohne Beruf bleibt flat + Rank.
- [ ] Wechsel Beruf-Kategorien ↔ globale Suche: kein State-Leak; Gildenwechsel leert Gruppenzustand.
- [ ] Kategorie-Nachzug verschiebt Rezept aus „Sonstiges“ ohne Mat-Request-Sturm.
- [ ] DE/EN Labels; UI-Skalierung; großer Katalog (Pool bleibt begrenzt).
- [ ] Eigenes + fremdes Rezept: `categoryID` + lokalisierter Name verfügbar (sonst Restfall dokumentieren).

### Options → Log (Unreleased — Client noch ungeprüft)

Client-Build notieren: `/dump GetBuildInfo()` → ________ · Basis lokal: Addon-Branch mit ActivityLog.

- [ ] Einstellungen → **Protokoll**: Unteransicht Status standardmäßig; Wechsel Status|Debug bleibt in der Sitzung.
- [ ] Beruf öffnen / craften / neues Rezept lernen: Erfassung erscheint unter Status, **nicht** im Chat (Wiederholungen beim Skillen bleiben still).
- [ ] Manuell **Rezepte aktualisieren**: Erfolg/Öffnen/Gesendet/Cooldown → Status; Fehler (API fehlt, Fenster nötig, leer verdächtig, keine Gilde, Fail) → Chat.
- [ ] Status leeren: Liste leer; unveränderter erneuter Scan erzeugt keine neue Erfassungszeile; Rezeptkatalog/Revision unverändert.
- [ ] Debug: Checkbox = `/am diag on|off`; Zeilen und Zähler erscheinen live ohne Toggle-Flip; Ausschalten leert Debugzeilen, Zähler bleiben; gespeichertes „an“ überlebt `/reload`.
- [ ] Scroll: ältere Zeilen lesen → neue Einträge verschieben die Position nicht unnötig; ganz oben → neue Zeilen sichtbar.
- [ ] `/reload`: Status- und Debugzeilen leer; Diag-Flag wie gespeichert; Options öffnen holt neue Ereignisse nach.
- [ ] Lange Texte / UI-Skalierung lesbar. Offene Punkte ehrlich notieren.

### Rezeptsuche + Detail (gemeinsam)

Voraussetzung: Forever `C_TradeSkillUI` (Interface 16001). Nur erfasste Cache-Rezepte.

- [ ] Rezeptsuche idle (leeres Feld / nur Leerzeichen, Alle Berufe): Crafting-Berufskategorien; keine Sammelberufe; Klick → Rezepte; Scroll/Filter-Reset beim Wechsel.
- [ ] Tippen (ohne Beruf): flache Trefferliste; Beruf gewählt: Unterkategorien mit Aufklappen; 3 Hersteller = 1 Rezeptzeile.
- [ ] Abdeckungszeile: „Rezeptdaten von X Charakteren · Y vollständige Berufskataloge“ (kein Gilden-Allwissen).
- [ ] Button **Rezeptdaten aktualisieren**: Status laden/fertig/Timeout; Tippen in Suche sendet **keine** Anfrage.
- [ ] Suche: „Healing Test“ findet „Test Healing Potion“; `item:118` / Itemlink; `recipe:ID`; Umlaute.
- [ ] Klick Treffer → Detail mit Herstellerwahl (Klassenfarbe, voller Name/Tooltip); Scan-Datum mit Tag+Uhr.
- [ ] Menge ± aktualisiert Benötigt/Fehlt/Summary; Beuteländerung bei offenem Detail aktualisiert Mats.
- [ ] Unbekannter Bestand ≠ 0; kein grünes „alles da“ bei unbekannten Mats.
- [ ] Hover auf Rezeptliste/Suche/Detail-Name: nativer Item-Tooltip (Werte/Effekte) + Ausbeute; Verzauberung ohne Item → Spell-Tooltip. Vergleich mit Blizzard-Berufsfenster.
- [ ] „Umhang – Geringer Schutz“ (13421): gleicher Rüstungswert wie Berufsfenster; auch wenn Gildenkatalog nur ID+Name hat. Wechsel zu „Umhang – Feuerwiderstand“ → passender Resist, kein alter Rüstungstext. Suche behält Herstellernamen.
- [ ] Ausrüstungsteil, Verzauberung, Mehrfachausbeute, Gildenmitglied-Rezept: Mats/Ausbeute/Tooltip gegen Berufsfenster prüfen.
- [ ] Pflichtplatz mit Alternativen: Auswahl nötig → Summary „wählen“; nach Wahl aggregierte Beutelrechnung; Ergebnis-Tooltip aktualisiert, wenn Forever einen Auswahl-Ergebnislink liefert.
- [ ] Feste Ausbeute: Label „Gewünschte Menge“; variable/unbekannte: „Herstellvorgänge“.
- [ ] Scroll/Schließen während Item-Nachladen: kein falscher Tooltip danach.
- [ ] Hover löst keine Gilden-Meta-Anfrage aus.
- [ ] Anfrage: Entwurf wird bei Mengen-/Hersteller-/Materialwechsel **veraltet**; „Neu erstellen“ nötig; „In Flüsterchat“ gesperrt bis Rebuild.
- [ ] Chat-Ziel inkl. Realmbezug; bestehender Chat-Entwurf bleibt unberührt; kein Auto-Send.
- [ ] Neuer Katalog ohne Rezept → Anfrage gesperrt („kennt nicht mehr“); kein stiller Herstellerwechsel.
- [ ] Zurück stellt Suche/Filter/Scroll (bzw. Übersichtsliste) wieder her.
- [ ] Übersicht-Pfad: Icon → Liste → Detail; kein Scan → „Noch keine Rezeptdaten…“ (≠ „niemand in der Gilde“).
- [ ] Sammelberuf: verständlicher Leerzustand. DE-/EN-Lange Namen + UI-Skalierung >1 lesbar.

### Rezeptsuche — Zwei Gildenmitglieder (A teilt, B sucht)

Voraussetzung: Beide online in derselben Gilde; A hat Beruf mit bestätigtem Scan geteilt (`shareProfessions`).

1. **A:** Berufsfenster öffnen → Addon scannt → Katalog vollständig. Optional Filter leeren, „Rezepte aktualisieren“.
2. **B (frisch / ohne vorgefüllte Meta):** Berufe → Rezeptsuche → **Rezeptdaten aktualisieren** → Status beobachten (laden → fertig/Timeout).
3. **B:** Rezept per Namen suchen (nicht nur `#ID`). Detail öffnen: Zutaten/Ausgabe soweit verfügbar sichtbar.
4. **B:** Menge 1→2 bei offener Vorschau → Entwurf veraltet; „Neu erstellen“ → neuer Text; selbst in Flüsterchat übernehmen (A empfängt nichts automatisch).
5. **B:** Item in Beutel legen/entfernen bei offenem Detail → Need/Bag/Missing aktualisiert sich.
6. **A:** Rezept verlernen / leeren bestätigten Katalog pushen → bei B Anfrage für alte Kombi gesperrt.
7. Diag: `/am diag show` — `recv_PROFR` / ggf. Meta-Tags; keine Dauerschleife bei wiederholtem Klick (Cooldown).

### Wanted

- [ ] Vier Spalten: Spieler · Gefahrenstufe (`N · Rang`, **kein** `Lv.N`) · Letzte Sichtung · Zone.
- [ ] Ohne Sichtung: „Noch nicht gesichtet“; mit Sichtung: Frisch/Aktuell/Veraltet + Alter (kein +/*).
- [ ] Warnfarben nur auf Gefahrenstufe und Sichtungsstatus.
- [ ] Klick öffnet Detailbereich unter der Liste (Liste schrumpft, keine Überlappung); Auswahl bleibt nach Refresh.
- [ ] Detail: Rang, Melder, Opfer, Quellen; Button „Nur bei mir ausblenden“.
- [ ] Filter „Nur Sichtungen der letzten 5 Minuten“; Sort Gefahrenstufe / Zuletzt gesehen.
- [ ] Lange Namen/Zonen gekürzt + Tooltip; >40 Einträge Seitenwechsel; eigene Leerzustände.

## Review 21.11.2026 — Client-Nachweise (Unreleased)

Client-Build: `/dump GetBuildInfo()` → ________

- [ ] Tod teilen aus, Position an: wartendes POS nach Abschalten zeigt bei anderen **kein** Tot-Symbol; Koordinaten kommen an.
- [ ] Toast laufen lassen → Options „Aussehen zurücksetzen“ → neues Tod-/Level-Ereignis erscheint einmal (kein Hänger).
- [ ] Karte: Alice bei ~0.50/0.50, Bob bei ~0.505/0.505 — Bobs Pin sichtbar; eigener Pin nicht.
- [ ] Options → Protokoll: viele Statuszeilen → Scrollinhalt wächst; älteste Zeile erreichbar; nach Leeren kürzerer Scroll.
- [ ] Gilde beitreten mit Positionsfreigabe: nach Beitritt gehen Positionsupdates (nicht erst nach Option-Toggle).

## Murloc-Rufe / Nerglish Yell (Unreleased — HW outdoor)

Client-Build notieren: `/dump GetBuildInfo()` → ________ · BugSack offen.

- [ ] Stil Nerglish oder Schmäh; draußen Auto-Anlass (z. B. Gildenbeitritt): **kein** `ADDON_ACTION_BLOCKED` in BugSack. Nach dem nächsten Klick oder Tastendruck erscheint wirklich `/y` (nicht nur pending weg).
- [ ] Im Kampf pending Yell: Taste → **kein** BugSack-`ADDON_ACTION_BLOCKED`; Klick flush’t weiterhin `/y`.
- [ ] Außerhalb Kampf: erster Tastendruck nach Queue flush’t (Propagate schon beim Armieren, nicht erst im OnKeyDown).
- [ ] Options → Oberfläche → **Öffentlich testen (/y)**: ein Klick schreit sofort (auch draußen); Vorschau bei Stil **Aus** bleibt Nerglish; 2s-Cooldown.
- [ ] Tastenbelegung „Öffentlich testen (/y)“: sofortiger Yell.
- [ ] Pending Auto-Ruf: Stil auf **Aus** stellen → danach Klick/Taste schreit nicht den vorgemerkten Text.
- [ ] In Instanz/Dungeon: Auto-Ruf kann ohne Extra-Klick gehen (HW-Regel gilt outdoor).

## Bindings.xml TOC (Unreleased)

Forever **komplett neu starten** (nicht nur `/reload`). BugSack/LUA_WARNING prüfen.

- [ ] Keine neuen `Unrecognized XML: Binding` / Attribute / `header … more than once` für AngryMurlocs.
- [ ] Esc → Tastaturbelegung → AddOns: Test yell, Stil wechseln, **Schmäh · Auto**, **Schmäh · Azeroth Auto**, plus 5 Kategorien (Raid / Dungeon / Open World / Gasthaus / Stadt) sichtbar.
- [ ] Vorhandene Tasten: öffentlicher Testruf bzw. Rufstil-Wechsel funktionieren weiterhin.
- [ ] Schmäh · Auto outdoor: sofort `/y` (Keybind = Hardware), Kategorie passt zum Ort (Raid/Dungeon/Rest/Stadt/Welt).

## Death toast: Forever names + UTF-8 (Unreleased)

Client-Build notieren: `/dump GetBuildInfo()` → ________ · beide Toast-Stile (Art + klassisch).

- [ ] Opfer mit Vor- und Nachname (`First-Last`): Toast zeigt beides, nicht nur den Vornamen.
- [ ] Kyrillischer kurzer Killer-/Opfername: Zeichen korrekt (kein Mid-Schnitt). Spielschrift unverändert; erscheinen trotz korrekter Bytes Kästchen → separat als Schriftbefund notieren, kein Addon-Kürzungsfehler.

## Killer-Quelle + Death Recap (0.8.1)

Ziel: CLEU bleibt gesperrt; Recap `Player-*` darf Wanted zählen. Ziel/Angreifer allein nie.

1. `/am diag on` auf dem Opfer-Client.
2. Kontrolliert sterben: (a) durch einen feindlichen Spieler in der offenen Welt, (b) durch einen NPC, während ein feindlicher Spieler im Ziel ist, (c) durch Fallschaden, (d) im Duell.
3. Nach jedem Tod `/am diag death` und den Ausdruck sichern.
4. Auswerten:
   - Zeile `apis:` — ist `C_DeathInfo`, `C_DeathRecap` oder `GetDeathRecapLink` `true`?
   - Zeilen `recap:` / `recap[n]:` — nach PvP-Tod (a): steht ein Tätername (`source=…`, `guid=Player`)? Bei NPC+falsches Ziel (b): darf **nicht** der Spieler im Ziel als Recap-Source erscheinen.
   - Zeile `registered:` — welche Events ließen sich registrieren?
   - Erwartet bei (a) mit aktuellem tödlichem Recap `Player-*`: Wanted-Zähler + Spieler-Toast. Bei (b)/(c): belegter Mob-/Umwelttod oder „Ursache unbekannt“, ohne Wanted-Credit; bei (d): ausgeschlossen.
   - Ziel/Angreifer ohne Recap-Player: kein Wanted (`unclear_killer` / `no_player`).
5. Ergebnis an die Entwicklung geben. Forever-Recap-Vollständigkeit bleibt **client-confirmed** erst nach diesem Check.

## Sync-Last / doppelte Rezept-Antworten (Simulator + Client)

Lua: `luajit Tests/MetaSync_sim_test.lua` (A/B Policy an/aus). Stand Messung: S1 (~30 gleiche Anbieter) spart Median-Frames, **50%-Ziel im Sim nicht erreicht** (erste Antwortwelle vor `Observe`). Client-Lauf offen.

- [ ] Gleichzeitiger Login mehrerer Charaktere mit geteilten Berufen: Rezeptansicht/Sync ohne Dauerschleife; `/am diag show` — `sent_*` beruhigt sich.
- [ ] Freigabe „Berufe teilen“ aus/an während offener Anfragen: keine Antworten an falsche Gilde; Queue leert sich.
- [ ] Gildenwechsel während Sync: keine alten PROFRM/PROFRC in die neue Gilde.
- [ ] 10 Minuten Ruhe: keine neuen Meta/Kategorie-Antwortpakete ohne Anlass; grob Frames/Bytes, Latenzgefühl, Speicher/CPU vs. vorher notieren.
- [ ] Ergebnis an Entwicklung: ob spürbar weniger doppelte Rezeptdaten als ohne Policy (0.11.8-Verhalten).

## Gildenwerkstatt — Einfach bedienen (640 px)

Client-Build: `/dump GetBuildInfo()` → ________ · Locale: deDE

- [ ] Brett nur Auswahl; Detail: Bedarf, freie Menge, Lieferziel; Header **Auftrag verwalten** (kein unterer Manage-Button); Zeilen-Aktionen für Helfen/Liefern.
- [ ] 20 Bedarf, 12 frei → Ich helfe → 5 zusagen → 7 frei, „Du bringst 5“, Lieferung vorbereiten.
- [ ] Menge ändern 5→3 mit veraltetem Stand abgelehnt → beide Clients wieder 5; Overlay floor = MinPledge.
- [ ] Post: Vorbereiten zeigt Code; fremde Mail bucht nicht; eigene passende Sendung → Verschickt; Abbruch behält Zusage; zweites Vorbereiten blockiert.
- [ ] Bank: A und B zugesagt, B zahlt ein, A beobachtet → nur B gutgeschrieben (oder manuelle Bestätigung).
- [ ] Persönlich: Helfer meldet Übergabe → Ersteller bestätigt Menge → Abgegeben.
- [ ] Termin: Datum eingeben → Publish → Peer gleiche Zeit → Ich bin dabei / Abmelden.
- [ ] Angebot mit Menge: Ich hole ab; Post Creator→Anforderer.
- [ ] Filter/Scroll nach Zurück erhalten; langer DE-Titel lesbar.

## Gildenwerkstatt — Demo-Auftrag (Test)

- [ ] `/am ws demo` → Brett + Detail eines **fremden** Raid-Auftrags; Banner/Chat: „Demo — kein echter Auftrag“; kein Löschen; Primary wie Helfer („Ich helfe“).
- [ ] `/am ws demo` Detail: **3 Icon-Zeilen** je mit **„Ich helfe“**; Klick → −/Zahl/+/Zusagen/Abbrechen **in derselben Zeile**; „Lieferung vorbereiten“-Label vollständig lesbar; Post-Icon + Liefertext.
- [ ] Zwei Helfer: unterschiedliche Items desselben Auftrags → freie Mengen pro Zeile korrekt.
- [ ] Gildenbank-/Übergabe-Auftrag: Coin- bzw. Taschen-Icon + passender Liefertext.
- [ ] `/am ws demo item` → eine Icon-Zeile; Standing/Termin ohne Items → keine leeren Icon-Zeilen.
- [ ] Nach Reload: Demo nicht im Brett gespeichert / nicht an Gilde synchronisiert.

## Gildenwerkstatt — Brett / Detail (640 px)

Client-Build: `/dump GetBuildInfo()` → ________ · Locale: deDE

- [ ] Brett-Zweizeiler: Icon links, Titel+Kontext, rechts ein Status; Hover/Hintergrund dezent; Sektionszeile (Raid/Anfragen) nicht klickbar.
- [ ] Status stimmt: frei / voll zugesagt / vollständig geliefert / erledigt / abgesagt.
- [ ] Kontext: Mengen = Item · Lieferziel; Termin = Due; Daueraufgabe = Zuständige (oder unbesetzt).
- [ ] Langer DE-Titel im Brett und Detail mit **Liefern** + **Zusage ändern**: Titel und Status/Buttons überdecken sich nicht.
- [ ] Detail: nur ein **Zurück**; bei erledigt/abgesagt Aktionsbuttons weg, Status rechts.
- [ ] Offen → erledigt/abgesagt wechseln: keine übrig gebliebenen Buttons (Löschen/Liefern/Raid/…).
- [ ] Volle Liste mit Raid-Sektion: letzten Eintrag öffnen → Zurück → Scrollposition wie zuvor.

## Gildenwerkstatt — Neuer Eintrag / Item-Suche (640 px)

Client-Build: `/dump GetBuildInfo()` → ________ · Locale: deDE

- [ ] Brett leer: sichtbarer Leerzustand-Text. Mengenauftrag-Zeile zeigt Status/Kontext (frei / Item · Lieferweg).
- [ ] **Vorlagen beim Erstellen:** Gegenstand + Verzauberung (alle); Raid + Dauerhaft nur Officer/Raid-Lead (Test-Flag kann freischalten). Gegenstand: kein Titel, Anzeige aus Items; **Raid:** Titel Pflicht, keine Art; Verzauberung: Dropdown Client-Sprache; **Dauerhaft:** Titel, keine Art, Beruf-Symbol (Erze/Kräuter/…) für Brett-Icon.
- [ ] **Beruf-Filter:** Tab **Offen** zeigt fremde Mengen-/Enchant-Jobs nur bei passendem Beruf; eigene + Zusagen immer; Tab **Alle** zeigt alle offenen; Termine/Dauerhaft ohne Item für alle; **Raid** immer sichtbar und oben angepinnt. Item-/Enchant-Picker nur gildenherstellbare Outputs. Brett-Zeilen mit Badge [Raid]/[Gegenstand]/[Verzauberung]/[Dauerhaft].
- [ ] Raid/Gegenstand mit **≥2 Items**: Brett zeigt Item-Icons nebeneinander; bei ≥2 Berufen ohne Multi-Item weiter Berufssymbole; ab 4 Icons kleiner.
- [ ] Raid-Vorlage pinnt den Auftrag; Mitglied ohne Recht sieht nur Gegenstand.
- [ ] Spaltenköpfe **Gegenstand** und **Menge** über den Item-Zeilen erkennbar und bündig.
- [ ] Officer: Checkbox **Raid-Eintrag** beim Veröffentlichen; Brett-Abschnitt **Raid** oben, darunter **Anfragen**.
- [ ] Officer oder Raid-Lead: Detail-Button **Raid** / **Raid lösen** auch bei fremden Einträgen.
- [ ] **Ersteller:** Detail **Löschen** entfernt den offenen Eintrag (nicht nur Schließen); Peer sieht ihn weg.
- [ ] **Mitwirkende:** Detail **Zusage zurücknehmen** ohne Lieferung → Zusage weg; nach Teillieferung → Hinweis, Zusage bleibt mindestens Reserved.
- [ ] **Gegenstand hinzufügen:** zweite Zeile; Publish speichert beide; Detail listet beide.
- [ ] **Heiltrank per Name:** Treffer mit Icon; Enter/Klick setzt Item; Publish ok. Enter veröffentlicht **nicht**.
- [ ] **Kraut als Material:** Reagenz aus lokalem Rezept-Cache in der Vorschlagsliste.
- [ ] **Unbekanntes Item per Link:** Paste setzt interne itemId auch ohne Catalog-Name.
- [ ] **Suchtext nach Auswahl geändert:** interne itemId weg; Publish als Termin wenn keine gültige Zeile.
- [ ] **A laden → B wählen → verspätete A-Antwort:** Anzeige bleibt bei B.
- [ ] Ohne Item-Zeilen → als Termin publish: kein Item/Menge/Lieferweg am Eintrag.
- [ ] Verzauberungs-Prefill ohne Output-Item: leere Item-Zeile, kein Lieferweg.
- [ ] Gildenbank + Bankfach publish → Detail erneut öffnen: Fachname/Fachindex korrekt.
- [ ] Gildenbank → Post → alle Items leeren: keine hängenden Lieferdaten am neuen Eintrag.
- [ ] Bei 640 px: offene Trefferliste vollständig sichtbar, Maus und ↑↓/Enter/Esc erreichbar.

## Gildenwerkstatt — Post / Gildenbank (Stage 3)

Client-Build: `/dump GetBuildInfo()` → ________

Voraussetzung: `shareWorkshop` an, Mengenauftrag mit Item-ID und Lieferweg.

- [ ] **Post:** Teillieferung mit Auftragscode (`AMW:…`) an Ersteller; nach `MAIL_SEND_SUCCESS` Status „Verschickt“. COD / Fehlschlag / Rückläufer → keine Gutschrift.
- [ ] Ersteller-Posteingang: Absender + Empfänger + Item + Menge + Code → automatische Gutschrift; Postfach erneut öffnen → keine zweite Gutschrift.
- [ ] **Gildenbank:** Zwei echte gleich große Einzahlungen (gleicher Spieler/Item/Menge/Fach) — sind Log-Einträge unterscheidbar (`GetGuildBankTransaction` Index + Zeitfelder)? Welche Tab-Rechte braucht der Ersteller?
- [ ] Nur `deposit` ins vorgesehene Fach zählt; Umlagerung/Entnahme nicht. Zwei passende offene Aufträge → Auswahl nötig, kein stilles Raten.
- [ ] Bei unzureichendem Nachweis bleibt manuelle Bestätigung möglich; Auto-Pfad dokumentiert abschalten.

### Regression: Todesursachen im aktuellen Arbeitsstand

- [ ] Falltod nach Mobtreffern: Enthält der Recap `FALLING`, zeigt lokal und beim Gildenmitglied Fallschaden; ältere Mob-/Spielertreffer erhalten keinen Credit.
- [ ] Tödlicher Mobtreffer nach einem harmlosen Sprung: bleibt Mobtod. Ein frischer Bewegungshinweis darf den tödlichen Treffer nicht überschreiben.
- [ ] Kein verwertbarer Recap, feindlicher NPC im Ziel: „Ursache unbekannt“, kein erfundener Täter/Nahkampfangriff.
- [ ] Atemleiste starten, auftauchen und anschließend anders sterben: kein behauptetes Ertrinken. Ohne bestätigten Umweltschaden bleibt die Ursache unbekannt.
- [ ] Zauber/DoT/Fernkampf ohne `spellName`: nutzbare Zauber-ID auflösen oder unbekannten Angriff/Fernkampf anzeigen; kein erfundener Nahkampf.
- [ ] Direkt nach dem Tod Geist freilassen: ausstehende Zuordnung darf nicht verloren gehen. Wiederbelebung und Addon-Deaktivierung beenden dagegen ausstehende Versuche.
- [ ] Verzögert verfügbarer Recap: höchstens ein Todes-Toast/DEATH-Eintrag, mit Zone und Duell-/Instanzkontext vom Todeszeitpunkt.
- [ ] Alte Recap-Daten vom vorherigen Tod dürfen keinen neuen Wanted-Eintrag erzeugen. Tatsächliche Zeitstempel und Recap-Reihenfolge mit Client-Build dokumentieren.
