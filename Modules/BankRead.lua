-- Reads the guild bank while it is open: log, contents, gold and what this character may see.
-- WoW keeps only the last ~25 lines per tab, so every open tops up the saved log. No
-- guessing: it books exactly what the client reports. Defensive: reading is wrapped in pcall.
-- News go out as BANK_READ (log) and BANK_STOCK_READ (contents); Modules/BankSync.lua shares them.
local GR = AngryMurlocs
local U = GR.Util
local BL, Stock = GR.BankLog, GR.BankStock

local Read = GR:NewModule("BankRead")

local function Store()
  local scope = U.GetScopeDB and U.GetScopeDB()
  if not scope then return nil end
  if not scope.bank then scope.bank = BL.Ensure({}) end
  return scope.bank
end

-- Rights -------------------------------------------------------------------

local function Leader() return IsGuildLeader and U.Plain(IsGuildLeader()) == true end

-- 0 hidden, 1 see, 2 take; nil while unknown.
function Read:Right(tab)
  if Leader() then return 2 end
  local scope = U.GuildScopeKey() and U.GetScopeDB()
  return scope and scope.bank and Stock.Right(scope.bank, GR.GuildRoster.OwnRankName(), tab)
end

function Read:RightsKnown()
  return self:Right(1) ~= nil
end

function Read:MaySee(tab)
  return (self:Right(tab) or 0) > 0
end

-- Requests are decided by whoever can take the item out themselves, whatever their rank.
function Read:MayGive(tab)
  return self:Right(tab) == 2
end

local function ReadRights()
  local tabs, known = "", false
  for tab = 1, tonumber((U.Plain(GetNumGuildBankTabs()))) or 0 do
    local name, _, see, _, take = GetGuildBankTabInfo(tab)
    if U.Plain(name) then known = true end
    tabs = tabs .. Stock.RightDigit(U.Plain(see), tonumber((U.Plain(take))) or 0)
  end
  if known then GR:GetModule("BankRights"):Learn(GR.GuildRoster.OwnRankName(), tabs) end
end

-- Log ------------------------------------------------------------------------

-- Pull every tab's log plus the money log into the store. Safe to call often.
local function ReadAll()
  local store = Store()
  if not store then return 0 end
  ReadRights()
  local now = (U.WallTime and U.WallTime()) or 0
  local fresh = {}
  local function Take(list)
    local _, new = BL.Merge(store, list, now)
    for _, r in ipairs(new) do fresh[#fresh + 1] = r end
  end
  local tabs = GetNumGuildBankTabs() or 0
  local newNames = {}
  for tab = 1, tabs do
    local tabName = U.Plain(GetGuildBankTabInfo(tab))
    if type(tabName) == "string" and tabName ~= "" then newNames[tab] = tabName end
    local list = {}
    for i = 1, GetNumGuildBankTransactions(tab) or 0 do
      -- two tabs (where from, where to) stand between the count and the age
      local txType, name, link, count, _, _, y, mo, d, h = GetGuildBankTransaction(tab, i)
      list[#list + 1] = BL.ItemRecord(now, U.Plain(txType), U.Plain(name), U.Plain(link), count, tab, y, mo, d, h)
    end
    Take(list)
  end
  BL.RecordTabChanges(store, newNames, now)
  local list = {}
  for i = 1, GetNumGuildBankMoneyTransactions() or 0 do
    local txType, name, amount, y, mo, d, h = GetGuildBankMoneyTransaction(i)
    list[#list + 1] = BL.MoneyRecord(now, U.Plain(txType), U.Plain(name), amount, y, mo, d, h)
  end
  Take(list)
  local money = tonumber((U.Plain(GetGuildBankMoney())))
  if money then store.balance = { t = now, money = money } end
  if #fresh > 0 then GR:SendMessage("BANK_READ", fresh) end
  GR:SendMessage("BANK_UPDATED")
  return #fresh
end

-- Contents -------------------------------------------------------------------

-- { [item id] = count }, or nil while something has not arrived yet.
local function Items(tab)
  local out = {}
  for slot = 1, MAX_GUILDBANK_SLOTS_PER_TAB or 98 do
    local texture, count = GetGuildBankItemInfo(tab, slot)
    if U.Plain(texture) then
      local link = U.Plain(GetGuildBankItemLink(tab, slot))
      if type(link) ~= "string" then return nil end
      local id = tonumber(link:match("item:(%d+)"))
      count = tonumber((U.Plain(count))) or 0
      if id and id > 0 and count > 0 then out[id] = (out[id] or 0) + count end
    end
  end
  return out
end

-- { loaded = { [tab] = true }, again = { [tab] = true }, walking, stored, arrived, money } while the bank is open
local visit

local function Keep(tab, items)
  local store = Store()
  if not store then return false end
  local name = store.tabNames and store.tabNames[tab]
  local how = Stock.Put(store, tab, Stock.Record(U.WallTime(), items))
  visit.loaded[tab], visit.again[tab], visit.stored = true, nil, true
  if how == "new" then GR:SendMessage("BANK_STOCK_READ", tab, name) end
  return how == "new"
end

-- True when the amount is another one than last time.
local function Gold()
  local store, money = Store(), tonumber((U.Plain(GetGuildBankMoney())))
  if not store or not money or money == visit.money then return false end
  visit.money = money
  store.balance = { t = U.WallTime(), money = money }
  return true
end

local Compare

-- Asks for one tab after the other, because the game sends contents only when asked. An
-- empty answer counts on the second try and only when the game reported something.
local function Walk()
  local mine = visit
  if not mine or mine.walking then return end
  mine.walking = true
  local Step
  local function Next(tab, try)
    if visit ~= mine then return end
    if tab > (tonumber((U.Plain(GetNumGuildBankTabs()))) or 0) then
      mine.walking, mine.stored = false, nil
      Gold()
      GR:SendMessage("BANK_STOCK_SEEN")
      GR:SendMessage("BANK_UPDATED")
      return Compare() -- changes made meanwhile
    end
    if not U.Plain((select(3, GetGuildBankTabInfo(tab)))) then return Next(tab + 1, 1) end
    Step(tab, try)
  end
  function Step(tab, try)
    mine.arrived = false
    QueryGuildBankTab(tab)
    C_Timer.After(1, function()
      if visit ~= mine then return end
      local ok, items = pcall(Items, tab)
      if ok and items and (next(items) or try == 2 and mine.arrived) then
        Keep(tab, items)
      elseif try == 1 then
        return Next(tab, 2)
      end
      Next(tab + 1, 1)
    end)
  end
  Next(1, 1)
end

-- Something was put in or taken out while the bank is open.
function Compare()
  if not visit or visit.walking then return end
  local changed = Gold()
  for tab in pairs(visit.loaded) do
    local ok, items = pcall(Items, tab)
    local old = ((Store() or {}).stock or {})[tab]
    if ok and items and old and Stock.Record(0, items).h ~= old.h then
      if next(items) then
        changed = Keep(tab, items) or changed
      elseif not visit.again[tab] then
        visit.again[tab] = true -- suddenly empty: make sure once
        return Walk()
      end
    end
  end
  if changed then
    GR:SendMessage("BANK_STOCK_SEEN")
    GR:SendMessage("BANK_UPDATED")
  end
end

function Read:OnEnable()
  if self._frame then return end
  local function Query()
    for tab = 1, GetNumGuildBankTabs() or 0 do QueryGuildBankLog(tab) end
    QueryGuildBankLog((MAX_GUILDBANK_TABS or 8) + 1) -- the gold log
  end
  -- Right after opening the game may still hold the log of the last visit with its old ages.
  -- So the log is read a moment after the answers came, or after a while without any.
  local due
  local function Later(delay)
    local mine = {}
    due = mine
    C_Timer.After(delay, function()
      if due ~= mine or not self._open then return end
      due = nil
      pcall(ReadAll)
    end)
  end
  local function Opened()
    local again = self._open
    self._open = true
    if again then return end
    Query()
    pcall(ReadRights)
    Later(4)
    local mine = { loaded = {}, again = {} }
    visit = mine
    pcall(Gold)
    C_Timer.After(1, function() if visit == mine then Walk() end end)
  end
  local function Closed()
    self._open = false
    -- closed early: what was seen so far counts all the same
    local seen = visit and visit.stored
    visit = nil
    if seen then GR:SendMessage("BANK_STOCK_SEEN") end
  end
  -- The game only sends the log when asked, so ask again after every change.
  local waiting
  local function Changed()
    if visit then visit.arrived = true end
    if waiting or not self._open then return end
    waiting = true
    C_Timer.After(2, function()
      waiting = false
      if not self._open then return end
      Query()
      Compare()
    end)
  end
  local f = CreateFrame("Frame")
  f:SetScript("OnEvent", function(_, event, arg1)
    if event == "GUILDBANKFRAME_OPENED" then
      Opened()
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
      if U.Plain(arg1) == Enum.PlayerInteractionType.GuildBanker then Opened() end
    elseif event == "GUILDBANKLOG_UPDATE" then
      if self._open then Later(1) end
    elseif event == "GUILDBANKBAGSLOTS_CHANGED" or event == "GUILDBANK_UPDATE_MONEY" then
      Changed()
    elseif event == "GUILDBANK_UPDATE_TABS" then
      C_Timer.After(1, function() if self._open then pcall(ReadRights) end end) -- rights may have changed
    elseif event == "GUILDBANKFRAME_CLOSED" then
      Closed()
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
      if U.Plain(arg1) == Enum.PlayerInteractionType.GuildBanker then Closed() end
    end
  end)
  -- Named *_EVENTS so Tests/ForeverApi_test.lua validates each event name.
  local BANKREAD_EVENTS = {
    "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED", "GUILDBANKLOG_UPDATE",
    "GUILDBANKBAGSLOTS_CHANGED", "GUILDBANK_UPDATE_MONEY", "GUILDBANK_UPDATE_TABS", "PLAYER_INTERACTION_MANAGER_FRAME_SHOW",
    "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
  }
  for _, e in ipairs(BANKREAD_EVENTS) do
    if U.SafeRegisterEvent then U.SafeRegisterEvent(f, e) else f:RegisterEvent(e) end
  end
  self._frame = f
end
