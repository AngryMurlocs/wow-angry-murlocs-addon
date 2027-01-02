-- Keeps the officers' entries about role and main equal at all members, also while the
-- officer is away (rules and wire format: Core/People.lua). At login everyone sends checksums;
-- one member who knows something else answers, and gets back what they miss.
local GR = AngryMurlocs
local U = GR.Util
local P = GR.People

local Sync = GR:NewModule("PeopleSync")
local QUIET = 8 -- seconds until an answer has arrived completely
local askedScope
local answer -- { scope, parts, heard } while waiting to answer
local asked -- { scope, heard } after an own question

local function Set() return GR:GetModule("People").Set() end
local function Send(msg) GR.Comm:Send(msg, "data", "people") end

local function Here(mine)
  return mine and mine.scope == U.GuildScopeKey() and Set()
end

-- true, false or nil when it cannot be told
local function Officer(name)
  local snap = GR.GuildRoster.Snapshot()
  if not snap or not snap.ready then return nil end
  local m = GR.GuildRoster.Member(name)
  if not m then return false end
  return GR.GuildRoster.OfficerRank(m.rankIndex)
end

-- Entries of these parts the others have not heard since.
local function SendParts(set, parts, heard)
  local list = {}
  for key, r in pairs(set) do
    if parts[P.Part(key)] and (heard[key] or 0) < r.t then list[#list + 1] = r end
  end
  table.sort(list, function(a, b) return a.name < b.name end)
  for _, msg in ipairs(P.EncodeSet(list)) do Send(msg) end
end

local function OnEntries(sender, rest)
  local set, changed = Set(), false
  if not set then return end
  local byOfficer = Officer(sender) == true
  for _, r in ipairs(P.DecodeSet(rest)) do
    local key = U.CharKey(r.name)
    if key and U.ClampTs(r.t) and GR.GuildRoster.Snapshot().ready and GR.GuildRoster.IsMember(r.name)
      and (byOfficer or Officer(r.by) ~= false) then
      for _, mine in ipairs({ answer or false, asked or false }) do
        if mine then mine.heard[key] = math.max(mine.heard[key] or 0, r.t) end
      end
      if P.PutSet(set, key, r) then changed = true end
    end
  end
  if changed then GR:SendMessage("PEOPLE_CHANGED") end
end

local function OnSums(rest)
  local theirs, asking = P.DecodeSums(rest)
  local set = Set()
  if not theirs or not set then return end
  local parts = P.Differ(theirs, P.SetSums(set))
  if not asking then
    -- somebody who knows the same has answered already
    if not parts then answer = nil end
    if not asked or asked.told then return end
    local mine = asked
    mine.told = true
    C_Timer.After(QUIET, function()
      if asked ~= mine then return end
      asked = nil
      local now = Here(mine)
      local missing = now and P.Differ(theirs, P.SetSums(now))
      if missing then SendParts(now, missing, mine.heard) end
    end)
    return
  end
  if not parts then return end
  if answer and answer.scope == U.GuildScopeKey() then
    for part in pairs(parts) do answer.parts[part] = true end
    answer.heard = {}
    return
  end
  local mine = { scope = U.GuildScopeKey(), parts = parts, heard = {} }
  answer = mine
  C_Timer.After(2 + math.random() * 28, function()
    if answer ~= mine then return end
    answer = nil
    local now = Here(mine)
    if not now then return end
    SendParts(now, mine.parts, mine.heard)
    Send(P.EncodeSums(P.SetSums(now), false))
  end)
end

-- Once per guild and session.
local function Ask()
  local key = U.GuildScopeKey and U.GuildScopeKey()
  if not key or key == askedScope then return end
  askedScope = key
  C_Timer.After(20 + math.random() * 20, function()
    if U.GuildScopeKey() ~= key then return end
    local mine = { scope = key, heard = {} }
    asked = mine
    Send(P.EncodeSums(P.SetSums(Set()), true))
    C_Timer.After(180, function() if asked == mine then asked = nil end end)
  end)
end

function Sync:OnEnable()
  if self.enabled then return end
  self.enabled = true
  GR:BindMessage(self, "PEOPLE_SET_WIRE", function(_, tag, sender, rest)
    if tag == "MEO" then OnEntries(sender, rest) else OnSums(rest) end
  end)
  GR:BindMessage(self, "GUILD_UPDATE", Ask)
end

function Sync:OnDisable()
  self.enabled = false
  GR:UnbindMessages(self)
end
