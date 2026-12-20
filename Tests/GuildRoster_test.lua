-- GuildRoster must call Forever GetGuildInfo("player"). No-arg calls throw.
-- From repo root: luajit Tests/GuildRoster_test.lua
local fails = 0
local function check(name, cond, extra)
  if cond then
    print("OK  " .. name)
  else
    fails = fails + 1
    print("FAIL " .. name .. (extra and (" (" .. tostring(extra) .. ")") or ""))
  end
end

local function ForeverGetGuildInfo(guild)
  return function(unit)
    if unit ~= "player" then
      error('Usage: GetGuildInfo("unit")', 2)
    end
    return guild
  end
end

local function LoadRoster(env)
  for k, v in pairs(env) do _G[k] = v end
  _G.AngryMurlocs = {}
  dofile("Core/Util.lua")
  dofile("Core/GuildRoster.lua")
  return _G.AngryMurlocs.GuildRoster, _G.AngryMurlocs.Util
end

do
  local names = { "Alice-Realm", "Bob-Realm" }
  local R, U = LoadRoster({
    IsInGuild = function() return true end,
    GetGuildInfo = ForeverGetGuildInfo("Angry Murlocs"),
    GetNumGuildMembers = function() return #names end,
    GetGuildRosterInfo = function(i) return names[i], nil, i end,
  })
  local ok, snap = pcall(R.Refresh)
  check("in guild Refresh does not throw", ok, snap)
  check("in guild snapshot ready", ok and snap and snap.ready == true)
  check("in guild member count", ok and snap and snap.n == 2, snap and snap.n)
  check("in guild guild name", ok and snap and snap.guild == "Angry Murlocs", snap and snap.guild)
  check("in guild Alice is member", R.IsMember("Alice-Realm"))
  check("in guild outsider is not member", not R.IsMember("Ganker"))
  check("CharKey lookup", U.CharKey("Alice-Realm") and snap and snap.byKey[U.CharKey("Alice-Realm")] ~= nil)
end

do
  local called = false
  local R = LoadRoster({
    IsInGuild = function() return false end,
    GetGuildInfo = function(unit)
      called = true
      if unit ~= "player" then
        error('Usage: GetGuildInfo("unit")', 2)
      end
      return "Should not read"
    end,
    GetNumGuildMembers = function() return 2 end,
    GetGuildRosterInfo = function() return "Alice-Realm" end,
  })
  local ok, snap = pcall(R.Refresh)
  check("not in guild Refresh does not throw", ok, snap)
  check("not in guild snapshot empty", ok and snap and not snap.ready and snap.n == 0)
  check("not in guild guild false", ok and snap and snap.guild == false)
  check("not in guild skips GetGuildInfo", called == false)
end

print(string.format("\n%d failures", fails))
if fails > 0 then os.exit(1) end
