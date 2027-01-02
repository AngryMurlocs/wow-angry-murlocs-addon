---
name: whats-new
description: Pflegt die Seite „Was ist neu?“ im Addon (UI/WhatsNew.lua). Immer nutzen, wenn eine Änderung für Spieler sichtbar ist, wenn CHANGELOG.md eine neue Zeile bekommt oder wenn eine Version (release) vorbereitet wird.
---

# „Was ist neu?“ pflegen

Im Addon zeigt die Seite „Was ist neu?“ (Einstellungen → Fenster & Hilfe) die Änderungen jeder Version. Nach einem Update weist die Übersicht einmal darauf hin. Die Texte stehen in `UI/WhatsNew.lua`, die Seite selbst in `UI/PageNews.lua`.

`CHANGELOG.md` und diese Seite sind zweierlei: Der Changelog ist die vollständige englische Liste für CurseForge. Die Seite nennt nur, was Spieler ausprobieren sollen, auf Deutsch und Englisch.

## Wann

- **Bei jeder sichtbaren Änderung**, im selben MR wie die Zeile unter `## Unreleased`. Nicht erst beim Release, dann weiß keiner mehr, was wichtig war.
- **Beim Release:** Der oberste Block muss die neue Versionsnummer tragen. `luajit Tests/Version_test.lua release` schlägt sonst fehl.

## Ablauf

1. `git describe --tags --abbrev=0 origin/main` zeigt die letzte veröffentlichte Version. Gibt es in `UI/WhatsNew.lua` oben schon einen Block für eine neuere, kommt der Eintrag dort hinein. Sonst oben einen neuen Block mit der voraussichtlichen nächsten Nummer anlegen (Stufen: `docs/versioning.md`) und beim Release anpassen.
2. Eintrag schreiben:
   ```lua
   { icon = "Bank", page = "bank",
     de = { "Gildenbank von überall", "Bestand ansehen, Gegenstände anfragen und im Verlauf nachlesen." },
     en = { "Guild bank from anywhere", "See what is in it, request items and read the history." } },
   ```
   - `icon`: Name eines Bildes `Media/V2/Icon<Name>.tga`
   - `page`: Seite, die der Klick öffnet (`start`, `guild`, `workshop`, `wanted`, `bank`, `deaths`, `options`)
   - `tab`: nur bei `options`, der Bereich (`me`, `toasts`, `map`, `window`)
3. Passt die Änderung zu einem Eintrag, der in diesem Block schon steht, diesen erweitern statt einen zweiten anzulegen.
4. Hat die Version nur kleine Korrekturen, bekommt der Block `quiet = true`: Er steht auf der Seite, die Übersicht weist aber nicht darauf hin.
5. Prüfen: `luajit Tests/WhatsNew_test.lua`, danach `luajit Tests/run_all.lua`. Ein Bild der Seite: `luajit Tests/UIWindow_test.lua <neuer leerer Ordner>`, dann `python tools/v2_render.py <Ordner>` und `deDE-neu-im-addon.png` ansehen.

Veröffentlichte Blöcke bleiben stehen und werden nicht mehr umgeschrieben. Es bleiben die letzten zehn Versionen, ältere werden entfernt.

## So schreiben

- Titel: höchstens 32 Zeichen, nennt die Sache. Satz: höchstens 80 Zeichen, sagt, was man davon hat oder wo man klickt.
- Einfache Sprache, auf Deutsch per Du. Keine Dateinamen, Funktionen oder Fachbegriffe, kein „diverse Verbesserungen“.
- Höchstens acht Einträge pro Version, das Wichtigste zuerst.
- Umbauten, Tests und Doku gehören nicht hinein.
- Das Repo ist öffentlich: keine Namen von Mitgliedern, keine internen Adressen und nichts Internes der Gilde.

| Gut | Schlecht |
|-----|----------|
| „Zweitrolle“ / „Gib an, was du noch spielst.“ | „People-Sync erweitert“ / „Neues Feld role2 im Protokoll.“ |
