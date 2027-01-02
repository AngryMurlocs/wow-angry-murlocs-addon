-- Keeps the guild-bank log and contents equal at all members (rules and wire format:
-- Core/BankShare.lua and Core/BankStock.lua). Everything is passed on, always; what a member
-- gets to see is decided by the pages.
local GR = AngryMurlocs
local U = GR.Util
local BL, Share, Stock = GR.BankLog, GR.BankShare, GR.BankStock

local Sync = GR:NewModule("BankSync")
local REPLY_PAUSE = 60
local COLLECT = 5 -- the bank log arrives tab by tab
local QUIET = 8 -- seconds without a message: the sender is done
local AHEAD = 10 -- messages waiting at the same time, so an answer never fills the queue

local outgoing -- { scope, list } waiting for the rest of the log
local reply -- { scope, days, heard, listed } while an answer is being prepared
local asked -- { scope, theirs, heard } after an own question
local latest -- checksums somebody had after an exchange
local checking = false
local lastReply = -REPLY_PAUSE
local lastBusy = -REPLY_PAUSE -- the last log message on the channel, own ones too
local lastAsked, pause = -120, 120
local askedScope
local inbox = {} -- [sender] = { scope, list, n, last }

local function Store()
  local scope = U.GetScopeDB and U.GetScopeDB()
  if not scope then return nil end
  if not scope.bank then scope.bank = BL.Ensure({}) end
  return scope.bank
end

local function Count(records)
  local n = {}
  for _, r in ipairs(records) do
    local text = Share.Text(r)
    if text then n[text] = (n[text] or 0) + 1 end
  end
  return n
end

local function Heard(records)
  lastBusy = U.Now()
  for _, mine in ipairs({ reply or false, asked or false }) do
    for text, n in pairs(mine and Count(records) or {}) do mine.heard[text] = math.max(mine.heard[text] or 0, n) end
  end
end

-- first, last (optional): messages to go before and after the records.
local function Send(records, first, last)
  local list, i = Share.Encode(records), 0
  if first then table.insert(list, 1, first) end
  list[#list + 1] = last
  local function Next(ok)
    i = i + 1
    local msg = ok and list[i]
    if not msg then return end
    lastBusy = U.Now()
    if msg:find("^BKD") then Heard(Share.Decode(msg:sub(5), U.WallTime())) end
    GR.Comm:Send(msg, "data", "bank", { onAck = Next })
  end
  for _ = 1, AHEAD do Next(true) end
end

local function Mine(store) return Share.Sums(store, U.WallTime()) end
local function Busy() return U.Now() - lastBusy < QUIET + 2 end

-- New records this client just read at the bank.
function Sync:Offer(records)
  if #records == 0 then return end
  local scope = U.GuildScopeKey()
  if not outgoing or outgoing.scope ~= scope then
    local mine = { scope = scope, list = {} }
    outgoing = mine
    C_Timer.After(COLLECT, function()
      if outgoing ~= mine then return end
      outgoing = nil
      if U.GuildScopeKey() ~= scope then return end
      Send(Share.WithEqual(Share.Recent(Store(), U.WallTime()), mine.list))
    end)
  end
  for _, r in ipairs(records) do outgoing.list[#outgoing.list + 1] = r end
end

local function Answer()
  local mine = reply
  if not mine then return end
  if U.GuildScopeKey() ~= mine.scope then reply = nil return end
  -- somebody else is answering: wait until they are done, then add what is missing
  if Busy() then
    C_Timer.After(QUIET + 2 + math.random() * 10, Answer)
    return
  end
  local store = Store()
  reply, lastReply = nil, U.Now()
  local missing = Share.Missing(store, U.WallTime(), mine.days, mine.heard)
  -- the own checksums tell the one who asked what they know better
  if #missing > 0 or not mine.listed then Send(missing, Share.EncodeSums(Mine(store), false)) end
end

local function Ask(store)
  lastAsked, latest = U.Now(), nil
  local mine = { scope = U.GuildScopeKey(), heard = {} }
  asked = mine
  GR.Comm:Send(Share.EncodeSums(Mine(store), true), "data", "sync")
  C_Timer.After(180, function() if asked == mine and not mine.theirs then asked = nil end end)
end

-- After an own question and its answers: pass on what the others did not have, then
-- tell everybody the result.
local function GiveBack()
  local mine = asked
  if not mine then return end
  if U.GuildScopeKey() ~= mine.scope then asked = nil return end
  if Busy() then
    C_Timer.After(QUIET, GiveBack)
    return
  end
  asked = nil
  local store = Store()
  local sums = Mine(store)
  local days = Share.Differ(mine.theirs, sums)
  Send(days and Share.Missing(store, U.WallTime(), days, mine.heard) or {}, nil, Share.EncodeSums(sums, false))
end

-- Two others exchanged what they know. Whoever still differs afterwards asks as well, one
-- after the other and less and less often.
local function Check()
  if not latest then checking = false return end
  local wait = Busy() or reply or asked
  local again = math.max(wait and 20 + math.random() * 20 or 0, lastAsked + pause - U.Now())
  if again > 0 then
    C_Timer.After(again, Check)
    return
  end
  checking = false
  local store = latest.scope == U.GuildScopeKey() and Store()
  if store and Share.Differ(latest, Mine(store)) then
    pause = math.min(pause * 2, 3600)
    Ask(store)
  end
  latest = nil
end

local function OnSums(rest)
  local theirs, asking = Share.DecodeSums(rest)
  local store = Store()
  if not theirs or not store then return end
  local scope = U.GuildScopeKey()
  if not asking then
    lastBusy = U.Now()
    if reply then reply.listed = true end
    if asked and not asked.theirs then
      asked.theirs = theirs
      C_Timer.After(QUIET, GiveBack)
    end
    theirs.scope, latest = scope, theirs
    if not checking then
      checking = true
      C_Timer.After(60 + math.random() * 60, Check)
    end
    return
  end
  local days = Share.Differ(theirs, Mine(store))
  if not days then latest = nil return end
  if reply and reply.scope == scope then
    for day in pairs(days) do reply.days[day] = true end
    reply.heard, reply.listed = {}, false
    return
  end
  local running = reply ~= nil
  reply = { scope = scope, days = days, heard = {}, listed = false }
  if running then return end
  C_Timer.After(math.max(0, lastReply + REPLY_PAUSE - U.Now()) + 2 + math.random() * 28, Answer)
end

-- One sender's messages are merged together: equal records may be spread over two. The
-- same record in two messages is the same one sent twice; equal ones come as a number.
local function OnRecords(sender, rest)
  local scope = U.GuildScopeKey()
  local records = scope and Share.Decode(rest, U.WallTime()) or {}
  if #records == 0 then return end
  Heard(records)
  local box = inbox[sender]
  if not box or box.scope ~= scope then
    box = { scope = scope, list = {}, n = {} }
    inbox[sender] = box
  end
  local here = {}
  for _, r in ipairs(records) do
    local text = Share.Text(r)
    here[text] = (here[text] or 0) + 1
    if here[text] > (box.n[text] or 0) and #box.list < 6000 then
      box.n[text] = here[text]
      box.list[#box.list + 1] = r
    end
  end
  box.last = U.Now()
  C_Timer.After(QUIET, function()
    if inbox[sender] ~= box or U.Now() - box.last < QUIET - 0.1 then return end
    inbox[sender] = nil
    local store = U.GuildScopeKey() == scope and Store()
    if store and BL.Merge(store, box.list, U.WallTime(), true) > 0 then GR:SendMessage("BANK_UPDATED") end
  end)
end

-- Contents -------------------------------------------------------------------

local fresh, telling = {}, false -- tabs whose contents this client just saw change
local owe -- { scope, tabs = { [tab] = needs the contents, not only the time }, heard = { [tab] = t } }
local wantTab, lastTabAsk = {}, -300
local lastTab = -100 -- the last contents on the channel

local function SendTab(store, tab)
  GR.Comm:Send(Stock.Encode(tab, store.stock[tab], (store.tabNames or {})[tab]), "data", "bank")
end

-- After a look at the bank: changed tabs completely, then the times of all.
function Sync:Tell()
  if telling then return end
  telling = true
  local scope = U.GuildScopeKey()
  C_Timer.After(3, function()
    telling = false
    local store, tabs = U.GuildScopeKey() == scope and Store(), fresh
    fresh = {}
    if not store or not store.stock then return end
    for tab in pairs(tabs) do
      if store.stock[tab] then SendTab(store, tab) end
    end
    GR.Comm:Send(Stock.EncodeList(store, false), "data", "bank")
  end)
end

local function AnswerTabs()
  local mine = owe
  if not mine then return end
  if U.GuildScopeKey() ~= mine.scope then owe = nil return end
  -- somebody else is answering; a whole tab takes several messages
  if U.Now() - lastTab < 6 or GR.Comm:HasOpenFrag() then
    C_Timer.After(6 + math.random() * 10, AnswerTabs)
    return
  end
  owe = nil
  local store = Store()
  local times = {}
  for tab, full in pairs(mine.tabs) do
    local rec = store.stock and store.stock[tab]
    if rec and (mine.heard[tab] or 0) < rec.t then
      if full then SendTab(store, tab) else times[tab] = true end
    end
  end
  if next(times) or mine.money and (mine.heard.money or 0) < (store.balance or { t = 0 }).t then
    GR.Comm:Send(Stock.EncodeList(store, false, times), "data", "bank")
  end
end

local function AskTabs()
  local store = Store()
  if store then
    lastTabAsk = U.Now()
    GR.Comm:Send(Stock.EncodeList(store, true), "data", "sync")
  end
end

-- Somebody has newer contents. They usually follow by themselves; if not, ask.
local function Want(tab, t)
  local first = next(wantTab) == nil
  wantTab[tab] = math.max(wantTab[tab] or 0, t)
  if not first then return end
  local scope = U.GuildScopeKey()
  C_Timer.After(math.max(0, lastTabAsk + 300 - U.Now()) + 40 + math.random() * 40, function()
    local list = wantTab
    wantTab = {}
    local store = U.GuildScopeKey() == scope and Store()
    for wanted, at in pairs(store and list or {}) do
      if ((store.stock or {})[wanted] or { t = 0 }).t < at then return AskTabs() end
    end
  end)
end

local function OnTab(rest)
  local store = Store()
  local tab, rec, name = Stock.Decode(rest, U.WallTime())
  if not store or not tab then return end
  lastTab = U.Now()
  if owe then owe.heard[tab] = math.max(owe.heard[tab] or 0, rec.t) end
  if not Stock.Put(store, tab, rec) then return end
  if name ~= "" then
    store.tabNames = store.tabNames or {}
    store.tabNames[tab] = name
  end
  GR:SendMessage("BANK_UPDATED")
end

local function OnList(rest)
  local store, list = Store(), Stock.DecodeList(rest, U.WallTime())
  if not store or not list then return end
  if not list.asking then lastTab = U.Now() end
  local stock, tabs, changed = store.stock or {}, nil, false
  local function Owe(tab, full)
    tabs = tabs or {}
    tabs[tab] = tabs[tab] or full
  end
  for tab, seen in pairs(list.tabs) do
    local mine = stock[tab]
    if owe and not list.asking then owe.heard[tab] = math.max(owe.heard[tab] or 0, seen.t) end
    if mine and mine.h == seen.h then
      if seen.t > mine.t then mine.t, changed = seen.t, true end
      if list.asking and mine.t > seen.t then Owe(tab, false) end
    elseif not mine or seen.t > mine.t then
      Want(tab, seen.t)
    elseif list.asking and mine.t > seen.t then
      Owe(tab, true)
    end
  end
  local b, money = store.balance, false
  if list.balance and (not b or list.balance.t > b.t) then
    store.balance, changed = list.balance, true
  elseif list.asking and b and b.t > (list.balance or { t = 0 }).t then
    money = true
  end
  if owe and not list.asking and list.balance then owe.heard.money = math.max(owe.heard.money or 0, list.balance.t) end
  if changed then GR:SendMessage("BANK_UPDATED") end
  if not list.asking then return end
  for tab in pairs(stock) do
    if not list.tabs[tab] then Owe(tab, true) end
  end
  if not tabs and not money then return end
  if owe then
    for tab, full in pairs(tabs or {}) do owe.tabs[tab], owe.heard[tab] = owe.tabs[tab] or full, nil end
    if money then owe.money, owe.heard.money = true, nil end
    return
  end
  owe = { scope = U.GuildScopeKey(), tabs = tabs or {}, money = money, heard = {} }
  C_Timer.After(2 + math.random() * 28, AnswerTabs)
end

-- Once per guild and session: ask for what happened meanwhile.
local function Login()
  local key = U.GuildScopeKey and U.GuildScopeKey()
  if not key or key == askedScope then return end
  askedScope = key
  C_Timer.After(15 + math.random() * 20, function()
    local store = U.GuildScopeKey() == key and Store()
    if not store then return end
    Ask(store)
    AskTabs()
  end)
end

local WIRE = {
  BKD = function(sender, rest) OnRecords(tostring(sender), rest) end,
  BKQ = function(_, rest) OnSums(rest) end,
  BKS = function(_, rest) OnTab(rest) end,
  BKI = function(_, rest) OnList(rest) end,
}

function Sync:OnEnable()
  if self.enabled then return end
  self.enabled = true
  GR:BindMessage(self, "BANK_WIRE", function(_, tag, sender, rest)
    if WIRE[tag] then WIRE[tag](sender, rest) end
  end)
  GR:BindMessage(self, "BANK_READ", function(_, records) Sync:Offer(records) end)
  GR:BindMessage(self, "BANK_STOCK_READ", function(_, tab) fresh[tab] = true end)
  GR:BindMessage(self, "BANK_STOCK_SEEN", function() Sync:Tell() end)
  GR:BindMessage(self, "GUILD_UPDATE", Login)
end

function Sync:OnDisable()
  self.enabled = false
  GR:UnbindMessages(self)
end
