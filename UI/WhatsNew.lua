-- What each version brings, for the page "What is new?". Only data.
-- How to write it: .claude/skills/whats-new/SKILL.md, checked by Tests/WhatsNew_test.lua.
--
-- Newest version first. Fields of an entry:
--   icon   picture from Media (Start, Gilde, Werkstatt, Wanted, Bank, Optionen, Tod, Glocke, Karte, Tank ...)
--   page   page a click opens; tab (optional): area of the settings
--   de, en = { title, sentence }
-- quiet = true on a version: listed, but without the hint on the overview (only small fixes).
local GR = AngryMurlocs

GR.WhatsNew = {
  {
    version = "2.0.0",
    { icon = "Start", page = "start",
      de = { "Komplett neues Aussehen", "Das Banner ist jetzt das Menü, und alles liegt in einem Fenster." },
      en = { "All new look", "The banner is now the menu, and everything is in one window." } },
    { icon = "Gilde", page = "guild",
      de = { "Profile für alle", "Klick in der Gildenliste auf jemanden: Berufe, Rezepte, Twinks und mehr." },
      en = { "Profiles for everyone", "Click someone in the guild list: professions, recipes, alts and more." } },
    { icon = "Tank", page = "guild",
      de = { "Zweitrolle", "Gib an, was du noch spielst. Offiziere können Lücken bei anderen füllen." },
      en = { "Second role", "Say what else you play. Officers can fill the gaps of others." } },
    { icon = "Werkstatt", page = "workshop",
      de = { "Aufträge ganz einfach", "Gegenstand und Menge reichen. Alle sehen, wo Hilfe gebraucht wird." },
      en = { "Orders made easy", "An item and an amount are enough. Everyone sees where help is needed." } },
    { icon = "Wanted", page = "wanted",
      de = { "Steckbriefe für Gesuchte", "Mit letzter Sichtung, Opfern und der Stelle auf der Karte." },
      en = { "Posters for the wanted", "With the last sighting, the victims and the spot on the map." } },
    { icon = "Bank", page = "bank",
      de = { "Gildenbank von überall", "Bestand ansehen, Gegenstände anfragen und im Verlauf nachlesen." },
      en = { "Guild bank from anywhere", "See what is in it, request items and read the history." } },
    { icon = "Glocke", page = "options", tab = "toasts",
      de = { "Neue Meldungen mit Ton", "Ein Klick öffnet, worum es geht. Den Ton suchst du dir selbst aus." },
      en = { "New notifications with sound", "A click opens what it is about. You choose the sound." } },
    { icon = "Karte", page = "options", tab = "map",
      de = { "Pins auf der Karte", "Sie bleiben am letzten bekannten Ort. Die Größe stellst du selbst ein." },
      en = { "Pins on the map", "They stay at the last known spot. You set their size." } },
  },
}
