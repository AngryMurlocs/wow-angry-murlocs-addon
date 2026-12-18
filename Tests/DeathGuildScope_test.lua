-- A delayed own death must only reach the guild it happened in.
-- Death stamps GuildScopeKey + leave epoch (Comm:OnGuildLeft) and re-checks both
-- before RecordOwnDeath and before the DEATH / WK sends.
-- Run from addon root: luajit Tests/DeathGuildScope_test.lua
local Sim = dofile("Tests/sim.lua")
local failures, serial = 0, 0
local function check(label, ok, detail)
  if ok then print("OK  " .. label) else
    failures = failures + 1
    print("FAIL " .. label .. (detail and (" (" .. tostring(detail) .. ")") or ""))
  end
end

local CLUB_A, CLUB_B = 111, 222
local GUILD_A, GUILD_B = "Angry Murlocs", "Other Guild"
local KILLER = "Ganker"
local KILLER_KEY = "Ganker-Realm"

local function Frame()
  local f = Sim.Stub()
  f._scripts = {}
  f.SetScript = function(self, name, fn) self._scripts[name] = fn end
  return f
end

local function World(c, w)
  w = w or {}
  local e = c.env
  e.UnitAffectingCombat = function() return false end
  e.UnitExists = function(token) return token == "player" end
  e.UnitIsPlayer = function() return false end
  e.UnitCanAttack = function() return false end
  e.UnitName = function(token) return token == "player" and c.name or nil end
  e.UnitFullName = function(token) if token == "player" then return c.name, "Realm" end end
  e.IsInInstance = function() return false, "none" end
  e.IsFalling = function() return false end
  e.UnitIsDeadOrGhost = function() return w.dead or false end
end

-- Alice (dies) and Bob share club A; Carol sits in club B.
local function Setup()
  serial = serial + 1
  local sim = Sim.New(700 + serial)
  local files = { "Modules/Wanted.lua", "Modules/WantedSync.lua", "Modules/WantedPanel.lua", "Modules/Death.lua" }
  local function Add(name, guild, club)
    local c = sim:AddClient(name, {
      guild = guild, guildClubId = club, extraFiles = files, env = { CreateFrame = Frame },
    })
    World(c)
    c.toasts, c.deaths = {}, {}
    c.GR.ToastQueue.Enqueue = function(item) c.toasts[#c.toasts + 1] = item; return true end
    c.GR:RegisterMessage("DEATH_UPDATE", function(_, victim, data)
      c.deaths[#c.deaths + 1] = { victim = victim, data = data }
    end)
    return c
  end
  local a, b, carol = Add("Alice", GUILD_A, CLUB_A), Add("Bob", GUILD_A, CLUB_A), Add("Carol", GUILD_B, CLUB_B)
  return sim, a, b, carol, a.GR:GetModule("Death")
end

local function Event(d, name, ...)
  local f = d._eventFrame
  f._scripts.OnEvent(f, name, ...)
end

local function Recap(c, sim, killer)
  c.env.C_DeathRecap = { GetRecapEvents = function()
    if not killer then return {} end
    return { { event = "SPELL_DAMAGE", sourceName = killer, sourceGUID = "Player-1-ABCDEF",
      spellName = "Fireball", timestamp = sim:Wall(), overkill = 1, amount = 100 } }
  end }
end

-- Same moves the boot frame makes on PLAYER_GUILD_UPDATE.
local function Leave(c)
  c.guild = nil
  c.GR.Comm:OnGuildLeft()
  c.GR:SendMessage("GUILD_UPDATE")
end
local function Join(c, guild, club)
  c.guild, c.guildClubId = guild, club
  c.GR:SendMessage("GUILD_UPDATE")
end

local function AllEntries(c)
  local n = 0
  for _, scope in pairs(c.GR.db.scopes or {}) do
    for _ in pairs(scope.wanted or {}) do n = n + 1 end
  end
  return n
end

-- Start a death whose recap is not ready yet; returns after PLAYER_DEAD was seen.
local function StartPendingDeath(sim, a, d)
  World(a, { dead = true })
  Recap(a, sim, nil)
  Event(d, "PLAYER_DEAD")
end
local function Finish(sim, a, killer)
  Recap(a, sim, killer)
  sim:Run(3)
end

local function NothingLeaked(label, sim, a, b, carol)
  check(label .. ": no DEATH on the wire", sim:Count("DEATH") == 0, sim:Count("DEATH"))
  check(label .. ": no WK on the wire", sim:Count("WK") == 0, sim:Count("WK"))
  check(label .. ": peer got no death", #b.deaths == 0 and #b.toasts == 0)
  check(label .. ": peer has no Wanted", Sim.Level(b, KILLER_KEY) == 0 and AllEntries(b) == 0)
  check(label .. ": other guild got nothing", #carol.deaths == 0 and AllEntries(carol) == 0)
  check(label .. ": no guild Wanted entry for the dead player", AllEntries(a) == 0, AllEntries(a))
end

-- Same guild stays fine; a plain data reload (no leave) does not suppress.
do
  local sim, a, b, carol, d = Setup()
  StartPendingDeath(sim, a, d)
  a.GR:SendMessage("GUILD_UPDATE") -- reload / import of the same membership
  Finish(sim, a, KILLER)
  check("same guild: DEATH sent once", sim:Count("DEATH") == 1, sim:Count("DEATH"))
  check("same guild: WK sent once", sim:Count("WK") == 1, sim:Count("WK"))
  check("same guild: peer sees death", b.deaths[1] and b.deaths[1].data.killer == KILLER, #b.deaths)
  check("same guild: own Wanted", Sim.Level(a, KILLER_KEY) == 1)
  check("same guild: peer Wanted", Sim.Level(b, KILLER_KEY) == 1)
  check("same guild: other guild untouched", #carol.deaths == 0 and AllEntries(carol) == 0)
end

-- Privacy off: nothing goes out (existing gate still holds with the new checks).
do
  local sim, a, b, carol, d = Setup()
  a.GR.db.privacy.shareDeath = false
  StartPendingDeath(sim, a, d)
  Finish(sim, a, KILLER)
  check("privacy off: no DEATH on the wire", sim:Count("DEATH") == 0)
  check("privacy off: no WK on the wire", sim:Count("WK") == 0)
  check("privacy off: peer got nothing", #b.deaths == 0 and AllEntries(b) == 0 and #carol.deaths == 0)
  check("privacy off: own record stays local", Sim.Level(a, KILLER_KEY) == 1)
end

-- Guild switch while the death is still resolving.
do
  local sim, a, b, carol, d = Setup()
  StartPendingDeath(sim, a, d)
  Leave(a)
  Join(a, GUILD_B, CLUB_B)
  Finish(sim, a, KILLER)
  NothingLeaked("switch guild", sim, a, b, carol)
end

-- Left the guild and stayed out.
do
  local sim, a, b, carol, d = Setup()
  StartPendingDeath(sim, a, d)
  Leave(a)
  Finish(sim, a, KILLER)
  NothingLeaked("left guild", sim, a, b, carol)
end

-- Leave -> rejoin the SAME club: the pending death is invalidated.
do
  local sim, a, b, carol, d = Setup()
  a.GR.Diag:SetEnabled(true)
  StartPendingDeath(sim, a, d)
  Leave(a)
  Join(a, GUILD_A, CLUB_A)
  check("rejoin: scope key is the same again", a.GR.Util.GuildScopeKey() == "club:" .. CLUB_A)
  Finish(sim, a, KILLER)
  NothingLeaked("leave+rejoin same club", sim, a, b, carol)
  local dump = a.GR.Diag.deaths[1] and a.GR.Diag.deaths[1].header or ""
  check("rejoin: local diagnostic remains and names the reason", dump:find("guild_scope", 1, true), dump)

  -- A later death after rejoining is a new life in the new membership.
  World(a)
  Event(d, "PLAYER_ALIVE")
  StartPendingDeath(sim, a, d)
  Finish(sim, a, "Other")
  check("rejoin: next death reaches the guild", sim:Count("DEATH") == 1 and b.deaths[1]
    and b.deaths[1].data.killer == "Other", sim:Count("DEATH"))
  check("rejoin: next death Wanted at peer", Sim.Level(b, "Other-Realm") == 1)
end

-- A death that happens right after the rejoin is fine too (stamped after the leave).
do
  local sim, a, b, _, d = Setup()
  Leave(a)
  Join(a, GUILD_A, CLUB_A)
  StartPendingDeath(sim, a, d)
  Finish(sim, a, KILLER)
  check("death after rejoin: DEATH sent", sim:Count("DEATH") == 1)
  check("death after rejoin: peer Wanted", Sim.Level(b, KILLER_KEY) == 1)
end

print(string.format("\n%d failures", failures))
if failures > 0 then os.exit(1) end
