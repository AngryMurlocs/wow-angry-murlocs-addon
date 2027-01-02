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

-- Hours since a member was last online, or nil.
local function LastOnline(i)
  if type(GetGuildRosterLastOnline) ~= "function" then return nil end
  local y, mo, d, h = GetGuildRosterLastOnline(i)
  y, mo, d, h = tonumber(U.Plain(y)), tonumber(U.Plain(mo)), tonumber(U.Plain(d)), tonumber(U.Plain(h))
  if not (y or mo or d or h) then return nil end
  return (y or 0) * 8760 + (mo or 0) * 730 + (d or 0) * 24 + (h or 0)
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

-- Officer = may read and write the officer chat (rank flags 3 and 4). index 0 = guild master.
-- nil when the game does not tell.
function R.OfficerRank(index)
  if index == 0 then return true end
  if not index or not C_GuildInfo or type(C_GuildInfo.GuildControlGetRankFlags) ~= "function" then return nil end
  local ok, flags = pcall(C_GuildInfo.GuildControlGetRankFlags, index + 1)
  if not ok or type(flags) ~= "table" then return nil end
  local any = false
  for i = 1, #flags do any = any or U.Plain(flags[i]) == true end
  if not any then return nil end -- every rank may do something, so this is no answer
  return U.Plain(flags[3]) == true and U.Plain(flags[4]) == true
end

-- Row of one member or nil.
function R.Member(name)
  local key = U.CharKey(name)
  return key and snap.byKey[key]
end

function R.OwnRankName()
  return (U.Plain((select(2, GetGuildInfo("player")))))
end

function R.OwnRank()
  local _, _, index = GetGuildInfo("player")
  return tonumber((U.Plain(index)))
end

function R.IsSelfOfficer()
  if IsGuildLeader and U.Plain(IsGuildLeader()) then return true end
  local known = R.OfficerRank(R.OwnRank())
  if known == nil then return U.IsGuildOfficer() == true end
  return known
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
    local name, rankName, rankIndex, level, _, zone, _, _, onlineRaw, _, classFile = GetGuildRosterInfo(i)
    name = U.Plain and U.Plain(name) or name
    if type(name) == "string" and name ~= "" then
      local row = {
        name = name,
        rankIndex = tonumber(rankIndex) or 99,
        rankName = U.Plain(rankName),
        officerCapable = false,
        online = ReadOnline(onlineRaw),
        -- Display only; a new zone alone does not count as a changed roster.
        level = tonumber(U.Plain(level)),
        zone = U.Plain(zone),
        classFile = U.Plain(classFile),
      }
      if not row.online then row.lastOnline = LastOnline(i) end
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
