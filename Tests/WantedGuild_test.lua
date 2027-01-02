-- Guild members never stay on the Wanted list: not from own deaths, live kills,
-- sync records or sightings, and existing entries go once the roster is known.
-- Run from addon root: luajit Tests/WantedGuild_test.lua
local Sim = dofile("Tests/sim.lua")
local failures = 0
local function check(label, ok, detail)
  if ok then print("OK  " .. label) else
    failures = failures + 1
    print("FAIL " .. label .. (detail and (" (" .. tostring(detail) .. ")") or ""))
  end
end
local files = { "Modules/Wanted.lua", "Modules/WantedSync.lua" }
local function Roster(c, names)
  -- Real API returns total, online. Online outside 2-36 must not become tonumber base.
  c.env.GetNumGuildMembers = function() return #names, 40 end
  c.env.GetGuildRosterInfo = function(i) return names[i] end
end
local function Has(c, killer)
  local scope = c.GR.Util.GetScopeDB()
  return scope and scope.wanted and scope.wanted[killer .. "-Realm"] ~= nil or false
end

do
  local sim = Sim.New(901)
  local a = sim:AddClient("Alice", { extraFiles = files })
  local b = sim:AddClient("Bob", { extraFiles = files })
  Roster(b, { "Alice-Realm", "Bob-Realm", "Mikettv-Realm" })
  local wa, wb = a.GR:GetModule("Wanted"), b.GR:GetModule("Wanted")
  wb:RefreshGuildMembers()
  sim:Run(2)

  -- Alice runs an older roster (empty) and records the guildmate.
  wa:RecordOwnDeath("Mikettv", "Stratholme")
  sim:Run(3)
  check("sender without roster still has the entry", Has(a, "Mikettv"))
  check("live kill of a guild member is refused", not Has(b, "Mikettv"))

  check("own death to a guild member is refused", not (wb:RecordOwnDeath("Mikettv", "Stratholme") or {}).ok)
  check("sighting of a guild member is refused", wb:ApplySighting("Mikettv", "Stratholme", "Alice", sim:Wall()) == false)

  wa:RecordOwnDeath("Ganker", "Hillsbrad")
  sim:Run(3)
  check("non-member still reaches the guild", Has(b, "Ganker"))

  -- Roster arrives on Alice: the stored guildmate entry goes, others stay.
  Roster(a, { "Alice-Realm", "Bob-Realm", "Mikettv-Realm" })
  wa:RefreshGuildMembers()
  sim:Run(3)
  check("roster update removes stored guild member", not Has(a, "Mikettv"))
  check("roster update keeps outsiders", Has(a, "Ganker"))
  check("guild member is known", wa:IsGuildMember("Mikettv") and wa:IsGuildMember("Mikettv-Realm"))
  check("outsider is not a guild member", not wa:IsGuildMember("Ganker"))
end

-- A player is news once in five minutes, and not right after a kill (the killer is usually still targeted).
do
  local sim = Sim.New(902)
  local a = sim:AddClient("Alice", { extraFiles = files })
  local b = sim:AddClient("Bob", { extraFiles = files })
  local news, toasts = {}, {}
  for _, c in ipairs({ a, b }) do
    news[c], toasts[c] = {}, 0
    c.GR:BindMessage(news[c], "SIGHT_APPLIED", function(_, _, _, _, quiet) table.insert(news[c], quiet and "quiet" or "news") end)
    c.GR.ToastQueue = { IsQuiet = function() return true end, Enqueue = function(e) if e.kind == "sight" then toasts[c] = toasts[c] + 1 end end }
  end
  local function Target(c)
    c.env.UnitExists = function() return true end
    c.env.UnitIsPlayer = function() return true end
    c.env.UnitName = function() return "Ganker", "Realm" end
    c.env.UnitFullName = c.env.UnitName
    c.GR:GetModule("Wanted"):_OnTargetChangedForTest()
    sim:Run(3)
  end
  sim:Run(100) -- past the send cooldown counted from zero
  a.GR:GetModule("Wanted"):RecordOwnDeath("Ganker", "Hillsbrad")
  sim:Run(3)
  Target(a)
  local seen = b.GR:GetModule("Wanted"):State().wanted["Ganker-Realm"]
  check("sighting after a kill is quiet at the victim", news[a][1] == "quiet" and #news[a] == 1, table.concat(news[a], ","))
  check("and at the guild", news[b][1] == "quiet" and toasts[b] == 0, table.concat(news[b], ",") .. " " .. toasts[b])
  check("but the poster knows the last place", seen and seen.lastSeenTime > 0)
  sim:Run(310)
  Target(a)
  check("later it is news again", news[a][2] == "news" and news[b][2] == "news" and toasts[b] == 1, table.concat(news[b], ",") .. " " .. toasts[b])
  sim:Run(90)
  Target(a)
  check("targeting again soon is no news", news[a][3] == "quiet" and news[b][3] == "quiet" and toasts[b] == 1, table.concat(news[b], ",") .. " " .. toasts[b])
  sim:Run(310)
  Target(a)
  check("but after five minutes it is", news[a][4] == "news" and news[b][4] == "news" and toasts[b] == 2, table.concat(news[b], ",") .. " " .. toasts[b])
end

print(string.format("\n%d failures", failures))
if failures > 0 then os.exit(1) end
