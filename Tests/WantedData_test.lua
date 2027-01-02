-- What the 2.0 Wanted page asks: list, search, order, poster, place on the map.
-- From repo root: luajit Tests/WantedData_test.lua
local Sim = dofile("Tests/sim.lua")
local fails = 0
local function check(name, cond, extra)
  if cond then print("OK  " .. name) else
    fails = fails + 1
    print("FAIL " .. name .. (extra ~= nil and (" (" .. tostring(extra) .. ")") or ""))
  end
end

local sim = Sim.New(31)
local opened
local c = sim:AddClient("Anna", {
  extraFiles = { "Core/BankLog.lua", "Modules/People.lua", "Modules/Feed.lua", "Modules/Professions.lua",
    "Modules/ProfRecipes.lua", "Modules/Wanted.lua", "Modules/WorkshopSync.lua", "UI/Data.lua", "UI/DataWorkshop.lua",
    "UI/DataWanted.lua" },
  env = { LOCALIZED_CLASS_NAMES_MALE = { ROGUE = "Schurke" }, C_Map = { OpenWorldMap = function(id) opened = id end } },
})
local GR, D, WL = c.GR, c.GR.Data, c.GR.WantedLogic
local Wanted = GR:GetModule("Wanted")
local now = Wanted:Now()

check("empty", #D.WantedList({}) == 0 and D.WantedOne("x") == nil and D.WantedOne(nil) == nil)

local function Kill(killer, victim, n, ago, zone)
  WL.MergeOrigin(Wanted:State(), Wanted.cfg, killer, victim, { n = n, seq = 1, t = now - ago, zone = zone }, now)
end
Kill("Edwin Falkenhand-Realm", "Mira Schlammzahn-Realm", 6, 7200, "Tanaris")
Kill("Edwin Falkenhand-Realm", "Grimm Flossenbiss-Realm", 3, 90000, "Feralas")
Kill("Lyra Grünblatt-Realm", "Mira Schlammzahn-Realm", 1, 50, "")
Kill("Übel Ork-Realm", "Mira Schlammzahn-Realm", 4, 4000, "Tanaris")
local state = Wanted:State().wanted
state["Edwin Falkenhand-Realm"].legacy, state["Edwin Falkenhand-Realm"].classFile = 4, "ROGUE"
WL.Recount(state["Edwin Falkenhand-Realm"])

local function Keys(opts)
  local out = {}
  for i, w in ipairs((D.WantedList(opts))) do out[i] = w.display:match("^%S+") end
  return table.concat(out, " ")
end
check("most dangerous first", Keys({ sort = "level" }) == "Edwin Übel Lyra", Keys({ sort = "level" }))
Wanted:ApplySighting("Lyra Grünblatt-Realm", "Feralas", "Mira Schlammzahn-Realm", now - 120)
check("last seen first", Keys({ sort = "seen" }):match("^Lyra"), Keys({ sort = "seen" }))
check("search ignores umlauts and case", Keys({ text = "GRUENBLATT lyra" }) == "Lyra", Keys({ text = "GRUENBLATT lyra" }))
local none, all = D.WantedList({ text = "gibtesnicht" })
check("search without hit still knows the total", #none == 0 and all == 3)

local w = D.WantedOne("Edwin Falkenhand-Realm")
check("level counts everything", w.kills == 13 and w.rank == "SCOURGE", w.kills)
check("class name", w.class == "Schurke")
check("latest kill", w.kill.victim == "Mira Schlammzahn" and w.kill.zone == "Tanaris" and w.kill.at == now - 7200)
check("victims, old data last", #w.victims == 3 and w.victims[1].n == 6 and w.victims[2].n == 3 and w.victims[3].n == 4)
check("never seen: no map", not w.canMap and w.whyNot == "V2_MAP_UNSEEN" and not w.seen)
local lyra = D.WantedOne("Lyra Grünblatt-Realm")
check("seen without a place", lyra.seen.fresh and lyra.seen.by == "Mira Schlammzahn" and lyra.whyNot == "V2_MAP_NO_PLACE")
check("unknown class", lyra.class == nil and lyra.kill.zone == nil)
check("no place: map stays closed", D.WantedOnMap("Lyra Grünblatt-Realm") == false and opened == nil)

Wanted:ApplySighting("Lyra Grünblatt-Realm", "Feralas", "Mira Schlammzahn-Realm", now - 60, 69, 0.4, 0.5)
check("seen with a place", D.WantedOne("Lyra Grünblatt-Realm").canMap)
check("opens the map", D.WantedOnMap("Lyra Grünblatt-Realm") and opened == 69, opened)
GR.db.map = GR.db.map or {}
for _, k in ipairs({ "showPins", "showSightPins" }) do
  GR.db.map[k] = false
  check("says so when pins are off: " .. k, D.WantedOne("Lyra Grünblatt-Realm").whyNot == "V2_MAP_OFF")
  GR.db.map[k] = true
end
state["Lyra Grünblatt-Realm"].lastSeenTime = now - 4 * 3600
check("old sighting", D.WantedOne("Lyra Grünblatt-Realm").whyNot == "V2_MAP_TOO_OLD")
check("one kill", D.Kills(1) == GR.Util.L("V2_KILLS_ONE"))

GR.Util.GuildScopeKey = function() return nil end
check("no guild", #D.WantedList({}) == 0 and D.WantedOne("Lyra Grünblatt-Realm") == nil)

print(fails .. " failures")
os.exit(fails == 0 and 0 or 1)
