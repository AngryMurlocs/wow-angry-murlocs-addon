-- What every rank may do at the guild bank, known to all members (rules: Core/BankStock.lua).
-- Two sources: everybody reads the rights of their own rank at the bank, and the guild master's
-- client reads along when a rank is clicked or saved in the guild controls. An addon may not
-- select a rank there by itself. The newest reading wins.
local GR = AngryMurlocs
local U, Stock = GR.Util, GR.BankStock

local M = GR:NewModule("BankRights")
local askedScope
local owe, telling = false, false -- somebody knows less than this client

local function Store()
  local scope = U.GuildScopeKey() and U.GetScopeDB()
  if not scope then return nil end
  if not scope.bank then scope.bank = GR.BankLog.Ensure({}) end
  return scope.bank
end

-- A reading: tabs = "210", one digit per tab.
function M:Learn(rank, tabs)
  local store = Store()
  local how = store and Stock.SeenRight(store, rank, U.WallTime(), tabs)
  if not how then return end
  GR.Comm:Send(Stock.EncodeRights(store, 2, rank), "ctrl", "bank")
  if how == "new" then GR:SendMessage("BANK_UPDATED") end
end

-- May this member take something out of the tab? nil when not known.
function M:MayTake(name, tab)
  local row = GR.GuildRoster.Member(name)
  if not row then return nil end
  if row.rankIndex == 0 then return true end
  local right = Stock.Right(Store() or {}, row.rankName, tab)
  return right and right == 2
end

local function TellSoon()
  owe = true
  if telling then return end
  telling = true
  local scope = U.GuildScopeKey()
  C_Timer.After(2 + math.random() * 20, function()
    telling = false
    local store = owe and U.GuildScopeKey() == scope and Store()
    owe = false
    if store then GR.Comm:Send(Stock.EncodeRights(store, 0), "data", "bank") end
  end)
end

local function OnWire(rest)
  local store = Store()
  local what, list = Stock.DecodeRights(rest, U.WallTime())
  if not store or not what then return end
  if what == 1 then
    if list ~= Stock.RightsSum(store) then TellSoon() end
    return
  end
  local changed, more = false, false
  for rank, r in pairs(list) do
    changed = Stock.PutRight(store, rank, r.t, r.tabs) == "new" or changed
    more = more or store.rights[rank] ~= nil and store.rights[rank].t > r.t
  end
  if what == 0 then
    for rank, r in pairs(store.rights or {}) do more = more or type(r.tabs) == "string" and not list[rank] end
    if not more then owe = false end -- all of it was just said
  end
  if more then TellSoon() end
  if changed then GR:SendMessage("BANK_UPDATED") end
end

local function Ask()
  local key = U.GuildScopeKey()
  if not key or key == askedScope then return end
  askedScope = key
  C_Timer.After(8 + math.random() * 8, function()
    local store = U.GuildScopeKey() == key and Store()
    if store then GR.Comm:Send(Stock.EncodeRights(store, 1), "data", "sync") end
  end)
end

-- rank counts from 1 = guild master
local function ReadRank(rank)
  if type(rank) ~= "number" or rank < 2 or U.Plain(IsGuildLeader()) ~= true then return end
  local name, tabs = U.Plain(GuildControlGetRankName(rank)), ""
  for tab = 1, tonumber((U.Plain(GetNumGuildBankTabs()))) or 0 do
    local see, _, _, take = GetGuildBankTabPermissions(tab)
    take = tonumber((U.Plain(take)))
    if not take then return end
    tabs = tabs .. Stock.RightDigit(U.Plain(see), take)
  end
  if type(name) == "string" and name ~= "" and tabs ~= "" then M:Learn(name, tabs) end
end

local hooked = false
local function ReadAlong()
  if hooked or type(hooksecurefunc) ~= "function" or type(GuildControlSetRank) ~= "function" then return end
  hooked = true
  local selected
  hooksecurefunc("GuildControlSetRank", function(rank)
    selected = tonumber((U.Plain(rank)))
    pcall(ReadRank, selected)
  end)
  hooksecurefunc("GuildControlSaveRank", function()
    local rank = selected
    C_Timer.After(1, function() if selected == rank then pcall(ReadRank, rank) end end)
  end)
end

function M:OnEnable()
  if self.enabled then return end
  self.enabled = true
  ReadAlong()
  GR:BindMessage(self, "BANK_WIRE", function(_, tag, _, rest) if tag == "BKP" then OnWire(rest) end end)
  GR:BindMessage(self, "GUILD_UPDATE", Ask)
end

function M:OnDisable()
  self.enabled = false
  GR:UnbindMessages(self)
end
