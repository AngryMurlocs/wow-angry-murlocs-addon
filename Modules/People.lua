-- Shares and remembers role and main (rules: Core/People.lua). Everyone speaks
-- only for the character they are playing. Officers fill gaps for others; their entries
-- are kept equal at all members by Modules/PeopleSync.lua.
local GR = AngryMurlocs
local U = GR.Util
local P = GR.People

local People = GR:NewModule("People")
local REPLY_PAUSE = 60
local greetedScope
local replyPending = false
local lastReply = -REPLY_PAUSE

local function Store()
  local scope = U.GetScopeDB and U.GetScopeDB()
  if not scope then return nil end
  scope.people = type(scope.people) == "table" and scope.people or {}
  return scope.people
end

local function Set()
  local scope = U.GetScopeDB and U.GetScopeDB()
  if not scope then return nil end
  scope.peopleSet = type(scope.peopleSet) == "table" and scope.peopleSet or {}
  return scope.peopleSet
end
People.Set = Set

local function MyKey()
  return U.CharKey(U.PlayerName())
end

local function IsMember(key)
  local snap = GR.GuildRoster and GR.GuildRoster.Snapshot()
  if not snap or not snap.ready then return true end
  return snap.byKey[key] ~= nil
end

local function SendMine()
  local store = Store()
  local rec = store and store[MyKey()]
  if not rec then return false end
  return GR.Comm:Send(P.Encode(rec.role, rec.main, rec.t, rec.role2, rec.said), "data", "people")
end

function People:Mine()
  local store = Store()
  return (store and store[MyKey()]) or { role = "", role2 = "", main = "" }
end

-- For lists: fetch once, then pass to Get/CanBeMain for every member.
function People:Store()
  return Store()
end

-- As P.Effective, but main = name|nil and only when it can be shown.
function People:Get(name, store)
  store = store or Store()
  local key = U.CharKey(name)
  local set = Set()
  local out = P.Effective(store, set, key or "")
  out.main = P.MainOf(store, key, U.CharKey, IsMember, set)
  if not out.main then out.mainBy = nil end
  return out
end

-- Names that may be chosen as main: guild members who are not a twink themselves.
function People:CanBeMain(name, store)
  store = store or Store()
  local key = U.CharKey(name)
  if not store or not key or not IsMember(key) then return false end
  return P.Effective(store, Set(), key).main == ""
end

-- said = true: main "" means "this is my main", not "never answered".
function People:SetMine(role, main, role2, said)
  local store, key = Store(), MyKey()
  role, main = role or "", main or ""
  if not store or not key then return false, "no_scope" end
  if not P.ValidRole(role) then return false, "bad_role" end
  if main ~= "" and U.CharKey(main) == key then main = "" end
  local old = store[key]
  -- A main saved earlier stays allowed, even if they left the guild meanwhile.
  local same = old and old.main == main
  if main ~= "" and not same and not self:CanBeMain(main, store) then return false, "bad_main" end
  said = main ~= "" or said or old and old.said and old.main == "" or nil
  if not old and role == "" and main == "" and not said then return true end
  local t = U.WallTime()
  if old and (old.t or 0) >= t then t = old.t + 1 end
  if P.Put(store, key, { role = role, main = main, t = t, role2 = role2, said = said }) then
    SendMine()
    GR:SendMessage("PEOPLE_CHANGED")
  end
  return true
end

-- An officer enters role and main of somebody else. Parts they entered themselves stay theirs.
function People:SetFor(name, role, main, role2)
  local store, set, key = Store(), Set(), U.CharKey(name)
  if not store or not key or not IsMember(key) or not P.ValidRole(role) then return false end
  if not GR.GuildRoster.IsSelfOfficer() then return false end
  if main ~= "" and U.CharKey(main) == key then main = "" end
  local old = set[key]
  if main ~= "" and not (old and old.main == main) and not self:CanBeMain(main, store) then return false end
  role2 = P.Second(role, role2)
  if (old and old.role or "") == role and (old and old.role2 or "") == role2 and (old and old.main or "") == main then return true end
  local rec = { name = name, role = role, role2 = role2, main = main, by = U.PlayerName(),
    t = math.max(U.WallTime(), (old and old.t or 0) + 1) }
  if not P.PutSet(set, key, rec) then return false end
  GR.Comm:Send(P.EncodeSet({ set[key] })[1], "data", "people")
  GR:SendMessage("PEOPLE_CHANGED")
  return true
end

local function OnWire(tag, sender, rest)
  local store = Store()
  if not store or not sender then return end
  if tag == "ME" then
    local rec = P.Decode(rest)
    if rec and not U.ClampTs(rec.t) then rec = nil end
    if rec and P.Put(store, U.CharKey(sender), rec) then GR:SendMessage("PEOPLE_CHANGED") end
  elseif tag == "MEQ" and not replyPending then
    replyPending = true
    local scopeKey = U.GuildScopeKey()
    local wait = math.max(0, lastReply + REPLY_PAUSE - U.Now())
    C_Timer.After(wait + 2 + math.random() * 18, function()
      replyPending = false
      if U.GuildScopeKey() ~= scopeKey then return end
      lastReply = U.Now()
      SendMine()
    end)
  end
end

-- Once per guild and session: say who we are and ask the others.
local function Greet()
  local key = U.GuildScopeKey and U.GuildScopeKey()
  if not key or key == greetedScope then return end
  greetedScope = key
  C_Timer.After(5 + math.random() * 10, function()
    if U.GuildScopeKey() ~= key then return end
    SendMine()
    GR.Comm:Send("MEQ|1", "data", "people")
  end)
end

function People:OnEnable()
  if self.enabled then return end
  self.enabled = true
  GR:BindMessage(self, "PEOPLE_WIRE", function(_, tag, sender, rest) OnWire(tag, sender, rest) end)
  GR:BindMessage(self, "GUILD_UPDATE", Greet)
end

function People:OnDisable()
  self.enabled = false
  GR:UnbindMessages(self)
end
