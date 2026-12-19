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
local files = { "Modules/Wanted.lua", "Modules/WantedSync.lua", "Modules/WantedPanel.lua" }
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

print(string.format("\n%d failures", failures))
if failures > 0 then os.exit(1) end
