# AngryMurlocs 2.0 — Client-Checkliste (WoW Forever)

Diese Punkte lassen sich nur im echten Client prüfen. Die Lua-Tests (`luajit Tests/run_all.lua`) simulieren Logik, Protokoll, Fenster und mehrere Clients mit nachgebauter WoW-API. Sie ersetzen keinen Test im Spiel.

Vorbereitung: zwei Gildenmitglieder mit 2.0, dazu eines mit 1.0.8. Vorher SavedVariables sichern (`WTF\Account\<Account>\SavedVariables\AngryMurlocs.lua`). Nach neuen Dateien WoW ganz schließen.

## Oberfläche 2.0

- [ ] Lädt ohne Lua-Fehler. Einstellungen, Wanted-Liste, Rezepte und Aufträge aus 1.0.8 sind noch da.
- [ ] Erstes Öffnen: drei Fragen, dann die Tour mit dunklem Bildschirm und hellem Spot; einzeln und mit einem Klick überspringbar. Nur der helle Bereich lässt sich klicken, Esc und ein Kampf beenden sie. Danach kommen sie nicht wieder. Tour startet auch aus den Einstellungen.
- [ ] Alle sechs Menüpunkte mehrmals hin und her: kein Text fehlt länger als zwei Sekunden.
- [ ] Fenster ziehen, Größe 80 und 120 %, Esc schließt. Im Kampf öffnet es nicht und meldet keinen Fehler.
- [ ] Gegenstände zeigen überall ihren Tooltip.
- [ ] Meldungen: jede Art mit dem grünen Knopf testen, Ton und Tonkanal wählen, Größe mit dem Regler ändern (Platz bleibt), Verschieben, Zurücksetzen. Klick auf eine echte Meldung öffnet die Seite. Im Kampf still, mit „Ruhe“ auch im Dungeon; danach kommen höchstens drei und eine Zusammenfassung.
- [ ] Karte: Regler und Aussehen wirken in der Vorschau und auf der offenen Weltkarte gleich.
- [ ] Minikarten-Knopf: Links- und Rechtsklick, ziehen, aus. In einem Sammelfach für Knöpfe bleibt der Kopf groß und liegt mittig über dem Kästchen, auch mit Zahl.

## Gildenbank

- [ ] Verlauf stimmt mit dem Log im Spiel überein. Beim zweiten Bankbesuch kommt nichts doppelt dazu.
- [ ] Bestand stimmt mit jedem Fach überein, auch nach Einlagern und Entnehmen bei offener Bank.
- [ ] Normales Mitglied sieht nur Fächer, die es im Spiel öffnen darf, auch in Suche und Übersicht. Solange niemand mit seinem Rang an der Bank war, steht dort der Hinweis.
- [ ] Gildenleitung ändert in der Gildenverwaltung das Bankrecht eines Rangs und speichert: Bei einem Mitglied mit diesem Rang ändert sich die Anzeige nach wenigen Sekunden, ohne Bankbesuch.
- [ ] Ein Mitglied öffnet die Bank, ein anderes mit 2.0 sieht Verlauf, Bestand und Gold.
- [ ] Anfragen, genehmigen, übergeben, ablehnen und zurückziehen zwischen zwei Personen. Wer entschieden hat, sieht es danach unter Ausgegeben.
- [ ] Ein Rang ohne Offiziersrechte, der aus dem Fach entnehmen darf, bekommt die Anfrage. Ein Offizier ohne Entnahmerecht bekommt sie nicht.

## Gemischte Gilde (2.0 und 1.0.8)

- [ ] Position, Level-up, Tod, Wanted, Rezepte und Aufträge kommen in beide Richtungen an.
- [ ] Zusagen, liefern und bestätigen zwischen beiden Versionen.
- [ ] 1.0.8 meldet keine Lua-Fehler.

## 6. Viele Mitglieder loggen gleichzeitig ein

- [ ] 3+ Mitglieder loggen innerhalb weniger Sekunden ein. Nach ca. 30 s zeigt Tab „Allgemein“ bei allen „Wanted-Sync: vollständig …“ oder „Kein antwortendes Gildenmitglied“ (nur wenn sonst niemand 0.7+ hat).
- [ ] `/am diag show`: `sent_*`-Zähler steigen nicht weiter, wenn niemand etwas tut (keine Sync-Schleife). `queue=0` nach spätestens 2 Minuten.
- [ ] Ladebildschirm (Instanz betreten/verlassen) startet **keinen** neuen Wanted-Sync (Diag-Log zeigt kein neues `sync pending`).
- [ ] Sync-Button ist während des Syncs grau und danach wieder klickbar.
- [ ] Kein Disconnect und keine Chat-Drosselungsmeldung während des Syncs.

## Letzter Gildenping auf der Weltkarte (Unreleased)

Zwei Forever-Clients A/B, gleiche Gilde, Addon mit diesem Stand. Ingame-Prüfung offen.

- [ ] A teilt Position, B öffnet die Weltkarte: Pin von A sichtbar, voll deckend.
- [ ] A bleibt stehen oder sendet nichts Neues: nach mehr als 60 s bleibt der Pin. Tooltip zeigt „Letzter Ping …“.
- [ ] A wechselt die Zone: Pin springt auf den neuen Ort.
- [ ] A geht offline: Pin bei B verschwindet.
- [ ] A schaltet **Meine Position teilen** aus: Pin bei B verschwindet, ohne eine Minute zu warten.
- [ ] A schaltet Teilen wieder ein: Pin kommt mit der neuen Position zurück.
- [ ] `/reload` bei B: fremde Pins sind weg, bis wieder ein Ping kommt.
- [ ] Wanted-Sichtungs-Pins verblassen weiter nach ihren eigenen Zeiten.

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

## Priester: Geist der Erlösung (Unreleased)

Zwei Gildenmitglieder, außerhalb von Schlachtfeld und Arena. Client-Build notieren: `/dump GetBuildInfo()` → ________

Annahme bis zur Spielprüfung: Aura 27827 ist während der Form sichtbar; `UnitIsDeadOrGhost("player")` ist in der Form `false`. Offen, falls der Client etwas anderes zeigt: Form erst nach einem Lebensereignis sichtbar; Aura-API vor dem endgültigen Tod weg; Totstatus bei unlesbarer Aura und erst danach lesbar fehlende Form.

- [ ] Priester mit diesem Addon, Todesfreigabe an, stirbt durch einen bekannten Gegner, nutzt Geist der Erlösung und lässt die Form auslaufen.
- [ ] Beobachter nach Kampfende, Warteschlange leer: **ein** Toast mit ursprünglicher Ursache, **ein** Ton wenn Sound an, **ein** Eintrag im Aktivitätsverlauf.
- [ ] Danach wiederbeleben und erneut sterben. Der zweite echte Tod muss sichtbar sein.
- [ ] Optional `/dump C_UnitAuras.GetPlayerAuraBySpellID(27827)`, `/dump UnitIsDeadOrGhost("player")`, `/dump GetShapeshiftFormID()` lebend, in der Form und nach Formende. Keine Secret-Werte ausgeben.
