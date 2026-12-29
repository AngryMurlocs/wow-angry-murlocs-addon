-- Shared guild roster snapshot. One API walk per update; modules read this.
local GR = AngryMurlocs
local U = GR.Util
local R = {}
GR.GuildRoster = R

local snap = {
  guild = false, n = 0, members = {}, byKey = {}, ready = false,
  fresh = false, complete = false,
}
local lastChanged = false
R._apiCalls = 0

local function GuildName()
  if type(IsInGuild) == "function" and not IsInGuild() then return nil end
  if U.PlayerGuildName then return U.PlayerGuildName() end
  if type(GetGuildInfo) == "function" then
    -- Forever requires a unit token: GetGuildInfo("player").
    local name = GetGuildInfo("player")
    if type(name) == "string" and name ~= "" then return name end
  end
  return nil
end

local function ReadOnline(v)
  v = U.Plain and U.Plain(v) or v
  if v == true or v == 1 then return true end
  if v == false or v == 0 then return false end
  return nil
end

function R.Reset()
  snap = {
    guild = false, n = 0, members = {}, byKey = {}, ready = false,
    fresh = false, complete = false,
  }
  lastChanged = true
end

function R.Snapshot()
  return snap
end

function R.Members()
  return snap.members
end

function R.IsMember(name)
  local key = type(name) == "string" and name ~= "" and U.CharKey and U.CharKey(name)
  return key and snap.byKey[key] ~= nil or false
end

function R.Refresh()
  local guild = GuildName()
  if not guild then
    local had = snap.ready or snap.n > 0 or snap.guild
    R.Reset()
    return snap, had and true or false
  end
  if snap.guild and snap.guild ~= guild then
    R.Reset()
  end
  if type(GetNumGuildMembers) ~= "function" or type(GetGuildRosterInfo) ~= "function" then
    snap.fresh = false
    return snap, false
  end
  R._apiCalls = (R._apiCalls or 0) + 1
  -- Forever may return a second value; only the member count is used.
  local n = tonumber((GetNumGuildMembers())) or 0
  if n == 0 and snap.ready and snap.guild == guild and snap.n > 0 then
    lastChanged = false
    snap.fresh = false
    return snap, false
  end
  local members, byKey = {}, {}
  local complete = n > 0
  for i = 1, n do
    local name, _, rankIndex, _, _, _, _, _, onlineRaw = GetGuildRosterInfo(i)
    name = U.Plain and U.Plain(name) or name
    if type(name) == "string" and name ~= "" then
      local row = {
        name = name,
        rankIndex = tonumber(rankIndex) or 99,
        officerCapable = false,
        online = ReadOnline(onlineRaw),
      }
      members[#members + 1] = row
      local key = U.CharKey and U.CharKey(name)
      if key then
        byKey[key] = row
      else
        complete = false
      end
    else
      complete = false
    end
  end
  if #members ~= n then complete = false end
  local changed = (not snap.ready and #members > 0) or snap.n ~= #members or snap.guild ~= guild
  if not changed then
    for key, row in pairs(byKey) do
      local old = snap.byKey[key]
      if not old or old.rankIndex ~= row.rankIndex or old.online ~= row.online then
        changed = true
        break
      end
    end
  end
  if not changed then
    for key in pairs(snap.byKey) do
      if not byKey[key] then
        changed = true
        break
      end
    end
  end
  snap = {
    guild = guild,
    n = #members,
    members = members,
    byKey = byKey,
    ready = n > 0,
    fresh = true,
    complete = complete,
  }
  lastChanged = changed
  return snap, changed
end

return R
