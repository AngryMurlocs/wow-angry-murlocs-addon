-- The notification on screen: texts, click, fights, switches, moving, new orders.
-- From repo root: luajit Tests/UIToast_test.lua [folder for pictures, see tools/v2_render.py]
local PICTURES = arg and arg[1]
local Sim = dofile("Tests/sim.lua")
local fails = 0
local function check(name, cond, extra)
  if cond then print("OK  " .. name) else
    fails = fails + 1
    print("FAIL " .. name .. (extra ~= nil and (" (" .. tostring(extra) .. ")") or ""))
  end
end

local FILES = { "Modules/People.lua", "Modules/Feed.lua", "Modules/Professions.lua", "Modules/ProfRecipes.lua",
  "Modules/Wanted.lua", "Modules/Death.lua", "Modules/LevelUp.lua", "Modules/WorkshopSync.lua",
  "Core/BankLog.lua", "Core/BankShare.lua", "Core/BankStock.lua", "Core/BankRequests.lua", "Modules/BankRights.lua", "Modules/BankRead.lua", "Modules/BankRequests.lua",
  "UI/Style.lua", "UI/Widgets.lua", "UI/Data.lua", "UI/DataWorkshop.lua", "UI/DataWanted.lua", "UI/DataBank.lua",
  "UI/Song.lua", "UI/Window.lua", "UI/Toast.lua" }

local function Client(locale, before)
  local sim = Sim.New(5)
  local M = dofile("Tests/widgetmock.lua")
  local world = { combat = false, sounds = {} }
  local files = { unpack(FILES) }
  if locale == "deDE" then table.insert(files, 1, "Localization/deDE.lua") end
  local db = Sim.DefaultDB()
  if before then before(db) end
  local c = sim:AddClient("Anna", { db = db, extraFiles = files, env = {
    GameTooltip = M.Tooltip, CreateFrame = M.CreateFrame, UIParent = M.UIParent, UISpecialFrames = {}, tinsert = table.insert,
    STANDARD_TEXT_FONT = "game", RAID_CLASS_COLORS = {}, GetLocale = function() return locale end,
    UnitAffectingCombat = function() return world.combat end, InCombatLockdown = function() return world.combat end,
    PlaySound = function(path) world.sounds[#world.sounds + 1] = path return true end,
    C_Item = { GetItemNameByID = function(id) return id == 100 and "Feuerschutztränke" or nil end, GetItemIconByID = function() return 1 end },
  } })
  c.M, c.world, c.sim = M, world, sim
  c.Toast, c.Queue, c.Window = c.GR:GetModule("Toast"), c.GR.ToastQueue, c.GR:GetModule("Window")
  c.opened = {}
  c.Window.Show = function(_, id, arg) c.opened = { id, arg } end
  function c:Bar() return M.names and M.names.AngryMurlocsToast end
  function c:Title() local b = self:Bar() return b and b:IsShown() and b.title:GetText() or nil end
  function c:Line() return self:Bar().text:GetText() end
  function c:Combat(on)
    world.combat = on
    local f = self.Toast.events
    f._scripts.OnEvent(f, on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
  end
  function c:Order(id, who, age, more)
    local scope = c.GR.Util.GetScopeDB()
    scope.workshop = c.GR.WorkshopLogic.Ensure(scope.workshop)
    id = id .. "~" .. (sim:Wall() - age) .. "~1"
    local e = { id = id, kind = "request", status = "open", creatorKey = who, title = "Tränke", createdAt = sim:Wall() - age,
      itemId = 100, targetQty = 12, assignees = {} }
    for k, v in pairs(more or {}) do e[k] = v end
    scope.workshop.entries[id] = e
    c.GR:SendMessage("WORKSHOP_CHANGED")
    return id
  end
  return c
end

local function Level(c, name, level) c.GR:SendMessage("LVL_UPDATE", name, level) end
local function Death(c, name, id, data)
  data = data or {}
  data.eventId, data.killer, data.cause, data.zone = id, data.killer or "Borin Erzbart-Realm", data.cause or "player", "Tanaris"
  data.spellKind = data.spellKind or "MELEE"
  c.GR:SendMessage("DEATH_UPDATE", name, data)
end

for _, locale in ipairs({ "deDE", "enUS" }) do
  local de = locale == "deDE"
  local c = Client(locale)
  local L = c.GR.Util.L
  local function Look(name)
    check(locale .. " " .. name .. " translated", not (c:Title() .. c:Line()):find("V2_", 1, true), c:Title())
    if PICTURES then c.M.Dump(PICTURES .. "/" .. locale .. "-meldung-" .. name .. ".tsv", c:Bar()) end
  end
  Level(c, "Mira Schlammzahn-Realm", 58)
  check("level-up", c:Title() == (de and "Mira Schlammzahn ist Stufe 58" or "Mira Schlammzahn is level 58"), c:Title())
  Look("level")
  Level(c, "Grimm-Realm", 20)
  check("one at a time", c:Title():find("Mira", 1, true) ~= nil)
  c.sim:Run(8.5)
  check("then the next", c:Title() and c:Title():find("Grimm", 1, true) ~= nil, c:Title())
  c:Bar()._scripts.OnClick(c:Bar(), "LeftButton")
  check("click opens the member and closes", c.opened[1] == "profile" and c.opened[2].name:find("Grimm") and not c:Title())

  c.sim:Run(3)
  Death(c, "Nessa-Realm", "d1")
  check("death", c:Line() == (de and "Tanaris, durch Borin Erzbart (Nahkampf)." or "Tanaris, by Borin Erzbart (Melee)."), c:Line())
  Look("tod")
  c.opened = {}
  c:Bar()._scripts.OnClick(c:Bar(), "RightButton")
  check("right click only closes", c.opened[1] == nil and not c:Title())
  c.sim:Run(3)
  Death(c, "Nessa-Realm", "d2", { cause = "unknown", killer = "?" })
  check("cause unknown", c:Line() == (de and "Tanaris, Ursache unbekannt." or "Tanaris, Cause unknown."), c:Line())
  c:Bar()._scripts.OnClick(c:Bar(), "LeftButton")
  check("click opens this death", c.opened[1] == "deaths" and c.opened[2].id == "d2")

  c.sim:Run(3)
  c.Wanted:ApplySighting("Lyra Sternenlaub-Realm", "Winterquell", "Mira Schlammzahn-Realm", c.sim:Wall())
  c.sim:Run(0.1)
end

-- sighting by others and oneself
do
  local c = Client("deDE")
  c.Queue.Enqueue({ kind = "sight", name = "Lyra Sternenlaub-Realm", zone = "Winterquell", by = "Mira-Realm" })
  check("sighting", c:Title() == "Lyra Sternenlaub gesichtet" and c:Line() == "Winterquell, gesehen von Mira.", c:Line())
  if PICTURES then c.M.Dump(PICTURES .. "/deDE-meldung-gesichtet.tsv", c:Bar()) end
  c:Bar()._scripts.OnClick(c:Bar(), "LeftButton")
  check("click opens the poster", c.opened[1] == "wanted" and c.opened[2].name == "Lyra Sternenlaub-Realm")
  c.sim:Run(3)
  c.Queue.Enqueue({ kind = "sight", name = "Lyra-Realm", zone = "?", by = "Mira-Realm" })
  check("sighting without place", c:Line() == "Gesehen von Mira.")
end

-- fights: nothing on screen, afterwards three and a summary
do
  local c = Client("deDE")
  c:Combat(true)
  for i = 1, 6 do Level(c, "Murloc" .. i .. "-Realm", i) end
  Death(c, "Nessa-Realm", "d1")
  c.sim:Run(5)
  check("quiet in a fight", not c:Title())
  c:Combat(false)
  local seen = {}
  for _ = 1, 60 do
    local t = c:Title()
    if t and seen[#seen] ~= t then seen[#seen + 1] = t end
    c.sim:Run(1)
  end
  check("deaths first, three, then the rest", #seen == 4 and seen[1] == "Nessa ist gestorben" and seen[4] == "4 weitere Meldungen", table.concat(seen, " / "))
  check("screen is free", not c:Title())
end

-- switches count when it comes in and when it is shown
do
  local c = Client("deDE")
  c.GR.db.levelUp = { showToasts = false }
  Level(c, "Mira-Realm", 2)
  check("switched off", not c:Title())
  c:Combat(true)
  Death(c, "Nessa-Realm", "d1")
  c.GR.db.death = { showToasts = false }
  c:Combat(false)
  c.sim:Run(3)
  check("switched off while waiting", not c:Title() and not c.Queue.IsShowing())
  c.GR.db.levelUp.showToasts = true
  c.GR.Sounds.SetEnabled("lvl", true)
  Level(c, "Mira-Realm", 3)
  check("queue goes on, with sound", c:Title() ~= nil and #c.world.sounds == 1, #c.world.sounds)
end

-- new orders
do
  local c = Client("deDE")
  c:Order("a", "Mira-Realm", 86400)
  c:Order("b", "Anna-Realm", 5)
  c:Order("c", "Mira-Realm", 5, { kind = "offer" })
  c:Order("d", "Mira-Realm", 5, { status = "done" })
  c.sim:Run(3)
  check("old, own, offered and finished orders are quiet", not c:Title(), c:Title())
  local id = c:Order("e", "Mira Schlammzahn-Realm", 5)
  c.sim:Run(3)
  check("new order", c:Title() == "Neuer Auftrag: Feuerschutztränke" and c:Line() == "Mira Schlammzahn braucht noch 12.", c:Title())
  if PICTURES then c.M.Dump(PICTURES .. "/deDE-meldung-auftrag.tsv", c:Bar()) end
  local col = c:Bar().ground._color
  check("orders are gold", col[1] > col[2] and col[2] > col[3])
  c:Bar()._scripts.OnClick(c:Bar(), "LeftButton")
  check("click opens the order", c.opened[1] == "workshop" and c.opened[2].id == id)
  c.GR.Util.GetScopeDB().workshop.entries[id].targetQty = 13
  c.GR:SendMessage("WORKSHOP_CHANGED")
  c.sim:Run(3)
  check("changed order is not new", not c:Title())
  c.Toast:Cfg().orders = false
  c:Order("f", "Mira-Realm", 5)
  c.sim:Run(3)
  check("orders switched off", not c:Title())
end

-- bank requests: who gets told what
do
  local c = Client("deDE")
  local now, leader = c.sim:Wall(), false
  c.env.IsGuildLeader = function() return leader end
  local function Came(r, sender) c.GR:SendMessage("BANK_REQUEST", r, sender) c.sim:Run(2) end
  local function Shut() if c:Title() then c:Bar()._scripts.OnClick(c:Bar(), "RightButton") end c.sim:Run(1) end
  local r = { id = "1-1", who = "Mira-Realm", item = 100, count = 5, tab = 1, t = now, note = "Raid", s = "open" }
  Came(r, "Mira-Realm")
  check("member hears nothing of others", not c:Title(), c:Title())
  leader = true
  Came(r, "Mira-Realm")
  check("who decides is told", c:Title() == "Mira möchte 5 x Feuerschutztränke" and c:Line() == "Raid", c:Title())
  if PICTURES then c.M.Dump(PICTURES .. "/deDE-meldung-bank.tsv", c:Bar()) end
  local col = c:Bar().ground._color
  check("the bank is blue, not gold like orders", col[3] > col[2] and col[2] > col[1])
  c:Bar()._scripts.OnClick(c:Bar(), "LeftButton")
  check("click opens the requests", c.opened[1] == "bank" and c.opened[2].view == "requests")
  c.sim:Run(1)
  r.t = now - 4000
  Came(r, "Zul-Realm")
  check("old ones come without a notice", not c:Title())
  r.who, r.s, r.by, r.at = "Anna-Realm", "approved", "Mira-Realm", now - 3000
  Came(r, "Zul-Realm")
  check("answer is told, even later", c:Title() == "Genehmigt: 5 x Feuerschutztränke" and c:Line():find("Mira") ~= nil, c:Title())
  Shut()
  r.s, r.reason = "declined", "Zu wenig da"
  Came(r, "Mira-Realm")
  check("reason", c:Title() == "Abgelehnt: 5 x Feuerschutztränke" and c:Line() == "Zu wenig da", c:Title())
  Shut()
  local normal = c:Bar():GetHeight()
  r.reason = "Leider brauchen wir die Tränke am Wochenende selbst für den großen Raid in Naxx"
  c.GR.Data.ItemName = function() return "Großer Trank des unendlichen Feuerwiderstands" end
  Came(r, "Mira-Realm")
  check("long texts: the bar grows", c:Bar():GetHeight() > normal, c:Bar():GetHeight())
  check("nothing overlaps", c:Bar().title:GetStringHeight() + c:Bar().text:GetStringHeight() + 3 < c:Bar():GetHeight())
  if PICTURES then c.M.Dump(PICTURES .. "/deDE-meldung-lang.tsv", c:Bar()) end
  Shut()
  Came(r)
  check("own click makes no notice", not c:Title())
  r.at = now - 8 * 86400
  Came(r, "Zul-Realm")
  check("no old news", not c:Title(), c:Title())
  r.at = now
  c.Toast:Cfg().bank = false
  Came(r, "Mira-Realm")
  check("bank requests switched off", not c:Title())
end

-- moving, samples, saved place
do
  local c = Client("deDE", function(db) db.death = { point = { "TOP", "UIParent", "TOP", 10, -80 }, scale = 1 } end)
  check("place of the old version", c.Toast:Cfg().point[5] == -100)
  for i = 1, 5 do
    c.Toast:Sample()
    check("sample " .. i, c:Title() ~= nil and c.Toast:Cfg().duration == 8)
    c:Bar()._scripts.OnClick(c:Bar(), "RightButton")
  end
  c.Toast:Move()
  check("moving", c.Toast:IsMoving() and c:Bar().ready:IsShown() and c:Title() == "Zieh mich, wohin du willst")
  if PICTURES then c.M.Dump(PICTURES .. "/deDE-meldung-verschieben.tsv", c:Bar()) end
  c.Toast:Sample() -- must not disturb
  Level(c, "Mira-Realm", 9)
  c.sim:Run(20)
  check("real ones wait while moving", c:Title() == "Zieh mich, wohin du willst", c:Title())
  c.M.Click("Fertig")
  check("settings come back, waiting one follows", c.opened[1] == "options" and c:Title() == "Mira ist Stufe 9" and not c:Bar().ready:IsShown(), c:Title())
  c:Bar()._scripts.OnClick(c:Bar(), "RightButton")
  c.Toast:Move()
  c:Combat(true)
  check("a fight ends moving", not c.Toast:IsMoving() and not c:Title() and not c.Queue.IsPaused())
  c.Toast:ResetPlace()
  check("place reset", c.Toast:Cfg().point == nil)
  c:Combat(false)
  Level(c, "Mira-Realm", 10)
  c.sim:Run(2)
  check("default place", c:Bar()._points[1][5] == -225, c:Bar()._points[1][5])
end

-- quiet in dungeons, only round levels
do
  local c = Client("deDE")
  local place = "party"
  c.env.IsInInstance = function() return place ~= "none", place end
  local function Enter(where)
    place = where
    c.Toast.events._scripts.OnEvent(c.Toast.events, "PLAYER_ENTERING_WORLD")
  end
  Level(c, "Mira-Realm", 11)
  c.sim:Run(1)
  check("dungeon: shown as long as nobody wants quiet", c:Title() == "Mira ist Stufe 11", c:Title())
  c:Bar()._scripts.OnClick(c:Bar(), "RightButton")
  c.Toast:Cfg().quiet = true
  for i = 12, 16 do Level(c, "Mira-Realm", i) end
  check("no stale warning later", c.Queue.Enqueue({ kind = "sight", name = "Borin-Realm" }) == false)
  c:Combat(true)
  c:Combat(false)
  c.sim:Run(5)
  check("quiet in the dungeon, also after a fight", not c:Title(), c:Title())
  Enter("none")
  c.sim:Run(3)
  check("outside they come", c:Title() == "Mira ist Stufe 12", c:Title())
  check("at most three and a summary", c.Queue.Size() == 3, c.Queue.Size())
  Enter("pvp")
  check("battlegrounds are no dungeon", not c.Queue.IsQuiet())
end
do
  local c = Client("deDE", function(db) db.levelUp = { showToasts = true, tens = true } end)
  Level(c, "Mira-Realm", 19)
  c.sim:Run(1)
  check("19 is not round", not c:Title())
  Level(c, "Mira-Realm", 20)
  c.sim:Run(1)
  check("20 is", c:Title() == "Mira ist Stufe 20", c:Title())
end

print(fails .. " failures")
os.exit(fails == 0 and 0 or 1)
