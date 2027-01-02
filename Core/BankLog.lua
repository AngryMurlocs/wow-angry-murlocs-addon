-- Shared guild-bank log (pure rules, no WoW APIs). Safe for CLI unit tests.
--
-- STABLE SAVED FORMAT — everything members have saved relies on it. Do not repurpose or
-- rename these fields; BankLog_test.lua pins them. The log lives in the addon's
-- scope DB as:
--
--   store = {
--     format = <int>,            -- BankLog.FORMAT
--     items  = { <item record>, ... },
--     gold   = { <gold record>, ... },
--     balance = { t, money } | nil, -- copper in the bank, newest known reading
--     stock = { [tab] = { t, h, items = { [item id] = count } } }, -- Core/BankStock.lua
--     requests = { [id] = <request> },                            -- Core/BankRequests.lua
--     rights = { [rank name] = { t, tabs = "210" } },  -- per tab: 0 hidden, 1 see, 2 take
--   }
--
--   item record = { t, tab, kind, who, item, name, count }
--     t     = server time (integer seconds) of the transaction
--     tab   = guild-bank tab index (integer)
--     kind  = "deposit" | "withdraw" | "move"
--     who   = short character name (no realm suffix)
--     item  = item id (integer)
--     name  = item name or link as seen (string, display only; "" when a member sent it)
--     count = stack size (integer)
--
--   gold record = { t, kind, who, money }
--     kind  = "depositMoney" | "withdrawMoney" | "repair" | "buyTab" | "withdrawForTab"
--     money = copper (integer)
--
--   exact = 1 marks a store whose records are counted one by one; itemsBefore2 keeps
--   the item records of older versions, whose times were wrong.
--
-- Several officers read overlapping 25-entry windows. Readings are merged by
-- pairing equal records at most one hour apart (WoW only dates to the hour), so
-- nothing is counted twice and equal stacks are all kept.
local GR = AngryMurlocs or {}
AngryMurlocs = GR
local BankLog = {}
GR.BankLog = BankLog

BankLog.FORMAT = 1
BankLog.MAX_ITEMS = 4000
BankLog.MAX_GOLD = 2000

local ITEM_KINDS = { deposit = true, withdraw = true, move = true }
local GOLD_KINDS = { depositMoney = true, withdrawMoney = true, repair = true, buyTab = true, withdrawForTab = true }

-- In-memory dedup index per store, never saved to disk (rebuilt by Ensure).
local index = setmetatable({}, { __mode = "k" })

local function ShortName(name)
  if type(name) ~= "string" then return nil end
  name = name:gsub("%-.*$", "") -- drop realm suffix
  if name == "" then return nil end
  return name
end

local function Int(v)
  v = tonumber(v)
  if not v then return nil end
  return math.floor(v)
end

--- Clean a raw record into the stable shape, or nil if it is not usable.
function BankLog.Normalize(rec)
  if type(rec) ~= "table" then return nil end
  local who = ShortName(rec.who)
  local t = Int(rec.t)
  if not who or not t then return nil end
  local kind = rec.kind
  if ITEM_KINDS[kind] then
    local item, count = Int(rec.item), Int(rec.count)
    if not item or not count or count < 0 then return nil end
    local tab = Int(rec.tab) or 0
    local name = type(rec.name) == "string" and rec.name or ""
    return { t = t, tab = tab, kind = kind, who = who, item = item, name = name, count = count }, "items"
  elseif GOLD_KINDS[kind] then
    local money = Int(rec.money)
    if not money or money < 0 then return nil end
    return { t = t, kind = kind, who = who, money = money }, "gold"
  end
  return nil
end

--- Everything that makes two records the same transaction, except the time.
function BankLog.Key(rec)
  if rec.money ~= nil and not ITEM_KINDS[rec.kind] then
    return "g|" .. rec.kind .. "|" .. rec.who .. "|" .. rec.money
  end
  return "i|" .. (rec.tab or 0) .. "|" .. rec.kind .. "|" .. rec.who .. "|" .. rec.item .. "|" .. rec.count
end

-- WoW reports the age in whole hours, so t = now - ago of one transaction differs
-- by up to an hour between two readings or two readers. Old entries only carry
-- months and days, which drift further.
local SAME_WITHIN = 3600
local OLD_AGE, OLD_WITHIN = 28 * 86400, 7 * 86400

local function ByTime(a, b) return a.t < b.t end

local function Rebuild(store)
  local seen = {}
  for _, bucket in ipairs({ "items", "gold" }) do
    for _, r in ipairs(store[bucket]) do
      local key = BankLog.Key(r)
      seen[key] = seen[key] or {}
      table.insert(seen[key], r)
    end
  end
  index[store] = seen
  return seen
end

-- Older versions read the item log one value off (days taken for hours), so every
-- visit stored the same transactions again with another wrong time. Those items are
-- set aside, not deleted; the next visit reads them afresh. Gold times were right,
-- there only entries stored twice are dropped.
local function Repair(store)
  if #store.items > 0 then store.itemsBefore2 = store.items end
  store.items = {}
  local last, keep = {}, {}
  table.sort(store.gold, ByTime)
  for _, r in ipairs(store.gold) do
    local key = BankLog.Key(r)
    if not last[key] or r.t - last[key] > SAME_WITHIN then
      last[key] = r.t
      keep[#keep + 1] = r
    end
  end
  store.gold = keep
  store.exact = 1
end

--- Initialise / migrate the store in place and return it.
function BankLog.Ensure(store)
  if type(store) ~= "table" then store = {} end
  if store.format ~= BankLog.FORMAT or type(store.items) ~= "table" or type(store.gold) ~= "table" then
    store.format = BankLog.FORMAT
    store.items = type(store.items) == "table" and store.items or {}
    store.gold = type(store.gold) == "table" and store.gold or {}
  end
  if store.exact ~= 1 then Repair(store) end
  Rebuild(store)
  return store
end

-- Deposits and everything else have their own limit, so many deposits never push out
-- withdrawals.
local function Trim(store, bucket, seen, max)
  local list = store[bucket]
  if #list <= max then return end
  local over = { [true] = -max, [false] = -max }
  for _, r in ipairs(list) do
    local given = r.kind == "deposit" or r.kind == "depositMoney"
    over[given] = over[given] + 1
  end
  if over[true] <= 0 and over[false] <= 0 then return end
  local keep = {}
  for _, r in ipairs(list) do
    local given = r.kind == "deposit" or r.kind == "depositMoney"
    if over[given] > 0 then
      over[given] = over[given] - 1
      local same = seen[BankLog.Key(r)] or {}
      for i, x in ipairs(same) do
        if x == r then table.remove(same, i) break end
      end
    else
      keep[#keep + 1] = r
    end
  end
  store[bucket] = keep
end

--- Merge one reading (or what one member sent) into the store. Every incoming
-- record is paired with at most one stored record, so five equal stacks stay five
-- and reading them again adds nothing. lower: of two times for the same transaction the
-- earlier one stays (it is never too early), so all members end up with the same time.
-- Returns how many were new, and those records.
function BankLog.Merge(store, incoming, now, lower)
  local seen = index[store] or Rebuild(store)
  local groups, order, fresh = {}, {}, {}
  for _, rec in ipairs(type(incoming) == "table" and incoming or {}) do
    local clean, bucket = BankLog.Normalize(rec)
    if clean then
      local key = BankLog.Key(clean)
      if not groups[key] then
        groups[key] = { bucket = bucket }
        order[#order + 1] = key
      end
      table.insert(groups[key], clean)
    end
  end
  for _, key in ipairs(order) do
    local group = groups[key]
    local known = seen[key] or {}
    table.sort(group, ByTime)
    table.sort(known, ByTime)
    local i, new = 1, {}
    for _, r in ipairs(group) do
      local within = now and now - r.t > OLD_AGE and OLD_WITHIN or SAME_WITHIN
      while known[i] and known[i].t < r.t - within do i = i + 1 end
      local twin = known[i]
      if twin and twin.t <= r.t + within then
        i = i + 1
        if lower and r.t < twin.t then twin.t = r.t end
        -- records from other members come without the item's name
        if twin.name == "" and r.name ~= "" then twin.name = r.name end
      else
        new[#new + 1] = r
      end
    end
    for _, r in ipairs(new) do
      known[#known + 1] = r
      fresh[#fresh + 1] = r
      table.insert(store[group.bucket], r)
    end
    seen[key] = known
  end
  Trim(store, "items", seen, BankLog.MAX_ITEMS)
  Trim(store, "gold", seen, BankLog.MAX_GOLD)
  return #fresh, fresh
end

--- Add one raw record. Returns true if it was new and stored.
function BankLog.Add(store, rec) return BankLog.Merge(store, { rec }) > 0 end

-- Turning raw WoW guild-bank transactions into records (still pure; the module
-- feeds it what GetGuildBankTransaction / GetGuildBankMoneyTransaction return).
-- WoW reports the age as elapsed (year, month, day, hour), not a timestamp.

-- Item id out of an item link, e.g. "|Hitem:7:0|h[Ding]|h" -> 7.
function BankLog.ItemId(link)
  if type(link) ~= "string" then return nil end
  return tonumber(link:match("|Hitem:(%d+)"))
end

local function AgoSeconds(years, months, days, hours)
  years, months = Int(years) or 0, Int(months) or 0
  days, hours = Int(days) or 0, Int(hours) or 0
  return ((years * 365 + months * 30 + days) * 86400) + hours * 3600
end

-- WoW money-transaction kinds -> our stable gold kinds.
local MONEY_KIND = {
  deposit = "depositMoney",
  withdraw = "withdrawMoney",
  withdrawal = "withdrawMoney",
  repair = "repair",
  buyTab = "buyTab",
  withdrawForTab = "withdrawForTab",
  withdrawPerTab = "withdrawForTab",
}

--- Record for an item transaction, or nil if unusable.
function BankLog.ItemRecord(now, txType, who, link, count, tab, years, months, days, hours)
  return (BankLog.Normalize({
    t = (Int(now) or 0) - AgoSeconds(years, months, days, hours),
    tab = tab,
    kind = txType,
    who = who,
    item = BankLog.ItemId(link),
    name = link,
    count = count,
  }))
end

--- Record for a money transaction, or nil if unusable.
function BankLog.MoneyRecord(now, txType, who, amount, years, months, days, hours)
  return (BankLog.Normalize({
    t = (Int(now) or 0) - AgoSeconds(years, months, days, hours),
    kind = MONEY_KIND[txType],
    who = who,
    money = amount,
  }))
end

-- View helpers (pure): filtering the stored log and resolving tab names.

--- A display label for a tab: its current name, or "Fach N".
function BankLog.TabLabel(store, tab)
  local name = store.tabNames and store.tabNames[tab]
  if type(name) == "string" and name ~= "" then return name end
  return "Fach " .. tostring(tab)
end

--- Filtered, newest-first view of the item log.
-- opts = { see=fn(tab), kind="all"|"deposit"|"withdraw"|"move", tab=<int>, search=<string> }
-- see tells which tabs this character may look into; without it nothing is shown.
function BankLog.Filter(store, opts)
  opts = opts or {}
  local search = type(opts.search) == "string" and opts.search ~= "" and opts.search:lower() or nil
  local out = {}
  for _, e in ipairs(store.items or {}) do
    local ok = true
    if not opts.see or not opts.see(e.tab) then ok = false end
    if ok and opts.kind and opts.kind ~= "all" and e.kind ~= opts.kind then ok = false end
    if ok and opts.tab and e.tab ~= opts.tab then ok = false end
    if ok and search then
      local hay = ((e.name or "") .. " " .. (e.who or "")):lower()
      if hay:find(search, 1, true) == nil then ok = false end
    end
    if ok then out[#out + 1] = e end
  end
  table.sort(out, function(a, b) return a.t > b.t end)
  return out
end

--- Newest-first view of the gold log, which the game shows to everybody.
function BankLog.FilterGold(store)
  local out = {}
  for _, e in ipairs(store.gold or {}) do
    out[#out + 1] = e
  end
  table.sort(out, function(a, b) return a.t > b.t end)
  return out
end

--- Compare the last-seen tab names with a fresh read; record renames and update.
-- Returns how many renames were recorded. New tabs are learned, not counted.
function BankLog.RecordTabChanges(store, newNames, now)
  store.tabNames = store.tabNames or {}
  store.changes = store.changes or {}
  local n = 0
  for tab, name in pairs(newNames) do
    if type(name) == "string" and name ~= "" then
      local old = store.tabNames[tab]
      if old and old ~= name then
        store.changes[#store.changes + 1] = { t = Int(now) or 0, tab = tab, from = old, to = name }
        n = n + 1
      end
      store.tabNames[tab] = name
    end
  end
  return n
end
