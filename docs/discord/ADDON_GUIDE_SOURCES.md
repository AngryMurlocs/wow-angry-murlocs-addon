# Discord-Anleitung – Quellen

| Feld | Wert |
| --- | --- |
| Datum | 2026-12-29 |
| Quelle | AngryMurlocs Arbeitsbaum `feature/keep-last-map-pos` über Release 1.0.8 |
| Revision | Branch `feature/keep-last-map-pos`, Basis `7ec3f1a` |
| Veröffentlichung | Entwicklungsstand – Veröffentlichung nicht bestätigt. CurseForge Latest weiter **v1.0.8** |
| Text | `docs/discord/ADDON_GUIDE.md` — 8 Kopierblöcke, je unter 1900 UTF-16-Einheiten |
| Codeprüfung | TOC, Slash in `AngryMurlocs.lua`, Tabs/Labels `Localization/deDE.lua`, Minimap, Position/Pins, Werkstatt-Opt-in und Wire-Gate, Handwerker/Rezeptsuche, Wanted, Tode, Optionen, Nerglish |
| Im Spiel bestätigt | Anleitung selbst nicht im Client durchgeklickt. Priester-Geist-der-Erlösung-Abnahme in `Tests/CLIENT_CHECKLIST.md` weiter offen |
| Offene Punkte | Formsignal Aura 27827 im Zielclient unbestätigt. Drei Randfälle der Todeszyklus-Sperre ungelöst (siehe frühere Probe) |

## Belege (Auswahl)

- Öffnen: `/am`, `/angrymurlocs`, `/gr`. Minimap LMB Übersicht, RMB Einstellungen. Fenster im Kampf gesperrt.
- Tabs: Übersicht, Gildenwerkstatt, Wanted, Einstellungen. Admin-Tab aus (`ADMIN_TAB_ENABLED = false`).
- Freigaben-Defaults: Position/Berufe/Tod/Level/Sichtungen an; Werkstatt-Teilnahme aus; Position im Kampf und in BG/Arena aus; Instanzen teilen an.
- Pins: Weltkarte, letzter Ping bleibt bis neue POS, Offline, Austritt oder POSOFF. Stile heads/body/rings. Sicht-Pins 30 min / 3 h. Koordinaten nur mit Positionsfreigabe. Tooltip „Letzter Ping …“.
- Werkstatt: ohne `shareWorkshop` kein Senden und kein Empfang der WP-Nachrichten. Raid/Dauer nur Offizier.
- Rezepte: Scan bei offenem Berufsfenster. Anfrage bereitet Flüstertext vor, sendet nicht. `/am sync` holt Wanted + Berufe, keine Rezepte.
- Wanted: Ränge ab 1/3/5/8/12. Kein Entfernen in der Liste (`WANTED_CLICK_CLEAR` unbenutzt). Sichtung beim Anvisieren.
- Tode: kein eigener Todes-/Level-Toast. BG/Arena keine Gilden-Todesmeldung. 1.0.8 Priester-Form laut Code und Changelog.
- Rufe: Standard aus, Chance/Abklingzeit/max. 3 pro Stunde. Bindings in `Bindings.xml`.
