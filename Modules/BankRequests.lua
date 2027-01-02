-- Requests for bank items: own actions, sending, catching up (rules: Core/BankRequests.lua).
-- Changes go out as BANK_REQUEST (request, name of the sender or nil) and BANK_UPDATED.
local GR = AngryMurlocs
local U, Req = GR.Util, GR.BankRequests

local M = GR:NewModule("BankRequests")
local REPLY_PAUSE, QUIET, AHEAD = 30, 8, 10

local askedScope
local asked -- { scope, theirs, heard } for two minutes after an own question
local reply -- { scope, groups, heard, lists } while an answer is being prepared
local lastReply, lastHeard = -REPLY_PAUSE, -REPLY_PAUSE

local function Store()
  local scope = U.GuildScopeKey() and U.GetScopeDB()
  if not scope then return nil end
  if not scope.bank then scope.bank = GR.BankLog.Ensure({}) end
  return scope.bank
end

local function Send(r, live) return GR.Comm:Send(Req.Encode(r, live), live and "ctrl" or "data", "bank") end

local function Changed(r, sender)
  GR:SendMessage("BANK_REQUEST", r, sender)
  GR:SendMessage("BANK_UPDATED")
end

-- want = { item, count, tab, note }. Returns the request or nil, "many".
function M:Ask(want)
  local store = Store()
  if not store then return nil end
  want.who = U.PlayerName()
  local r, why = Req.New(store, want, U.WallTime(), math.random(1, 999999), U.SameCharacter)
  if r then
    Send(r, true)
    Changed(r)
  end
  return r, why
end

-- what: "approve" | "decline" | "give" | "cancel"
function M:Act(id, what, reason)
  local store = Store()
  local r = store and (store.requests or {})[id]
  if not r or what ~= "cancel" and not GR:GetModule("BankRead"):MayGive(r.tab) then return nil end
  r = Req.Act(store, id, what, U.PlayerName(), U.WallTime(), reason, U.SameCharacter)
  if r then
    Send(r, true)
    Changed(r)
  end
  return r
end

-- Receiving and catching up ---------------------------------------------------

-- What of the given groups nobody has sent yet, newest first.
local function Missing(store, groups, heard)
  local out = {}
  for id, r in pairs(store.requests or {}) do
    if groups[Req.Group(id)] and heard[id] ~= Req.State(r) then out[#out + 1] = r end
  end
  table.sort(out, function(a, b) return Req.Last(a) > Req.Last(b) end)
  return out
end

local function SendAll(list)
  local i = 0
  local function Next(ok)
    i = i + 1
    if ok and list[i] then GR.Comm:Send(Req.Encode(list[i]), "data", "bank", { onAck = Next }) end
  end
  for _ = 1, AHEAD do Next(true) end
end

local function Answer()
  local mine = reply
  if not mine then return end
  if U.GuildScopeKey() ~= mine.scope then reply = nil return end
  -- somebody else is answering: wait until they are done, then add what is missing
  if U.Now() - lastHeard < 6 then
    C_Timer.After(6 + math.random() * 10, Answer)
    return
  end
  reply, lastReply = nil, U.Now()
  local store = Store()
  local list = Missing(store, mine.groups, mine.heard)
  -- the own list tells the one who asked what they know better
  if #list > 0 or not mine.lists then GR.Comm:Send(Req.EncodeSums(store, false), "data", "bank") end
  SendAll(list)
end

-- After an own question and its answers: pass on what the others did not have.
local function GiveBack()
  local mine, store = asked, Store()
  if not mine or not store or U.GuildScopeKey() ~= mine.scope then return end
  if U.Now() - lastHeard < QUIET then
    C_Timer.After(QUIET, GiveBack)
    return
  end
  asked = nil
  local groups = Req.Differ(mine.theirs, Req.Sums(store))
  if groups then SendAll(Missing(store, groups, mine.heard)) end
end

local function OnSums(rest)
  local store = Store()
  local sums, asking = Req.DecodeSums(rest)
  if not store or not sums then return end
  if not asking then
    if reply then reply.lists = true end
    lastHeard = U.Now()
    if asked and not asked.theirs then
      asked.theirs = sums
      C_Timer.After(QUIET, GiveBack)
    end
    return
  end
  local groups = Req.Differ(sums, Req.Sums(store))
  if not groups then return end
  if reply and reply.scope == U.GuildScopeKey() then
    for g in pairs(groups) do reply.groups[g] = true end
    reply.lists, reply.heard = false, {}
    return
  end
  local running = reply ~= nil
  reply = { scope = U.GuildScopeKey(), groups = groups, heard = {}, lists = false }
  if running then return end
  C_Timer.After(math.max(0, lastReply + REPLY_PAUSE - U.Now()) + 2 + math.random() * 28, Answer)
end

local function OnRequest(sender, rest)
  local store = Store()
  local r, live = Req.Decode(rest, U.WallTime())
  if not store or not r then return end
  if not live then lastHeard = U.Now() end
  local state = Req.State(r)
  if reply then reply.heard[r.id] = state end
  if asked then asked.heard[r.id] = state end
  r = Req.Take(store, r, { sender = sender, live = live, same = U.SameCharacter,
    may = function(name, tab) return GR:GetModule("BankRights"):MayTake(name, tab) end })
  if r then Changed(r, sender) end
end

local function AskAll()
  local key = U.GuildScopeKey()
  if not key or key == askedScope then return end
  askedScope = key
  C_Timer.After(20 + math.random() * 20, function()
    local store = U.GuildScopeKey() == key and Store()
    if not store then return end
    local mine = { scope = key, heard = {} }
    asked = mine
    GR.Comm:Send(Req.EncodeSums(store, true), "data", "sync")
    C_Timer.After(180, function() if asked == mine and not mine.theirs then asked = nil end end)
  end)
end

function M:OnEnable()
  if self.enabled then return end
  self.enabled = true
  GR:BindMessage(self, "BANK_WIRE", function(_, tag, sender, rest)
    if tag == "BKR" then OnRequest(sender, rest) elseif tag == "BKA" then OnSums(rest) end
  end)
  GR:BindMessage(self, "GUILD_UPDATE", AskAll)
end

function M:OnDisable()
  self.enabled = false
  GR:UnbindMessages(self)
end
