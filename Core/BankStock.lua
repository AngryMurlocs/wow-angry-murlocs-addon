-- What lies in the guild bank, and who may see it (pure rules, no WoW APIs).
--
--   BKS|1|<tab>|<t>|<name>|<item>:<count>,...   one tab as somebody saw it at time t
--   BKI|1|<q>|<tab>,<t>,<sum>;...|<t>,<copper>  what the sender knows; q = 1 asks for anything newer
--   BKP|1|<what>|<t>,<tabs>,<rank>;...      rights per rank; what: 0 all, 2 one just read, 1 question with a checksum
--
-- Saved: store.stock[tab] = { t, h, items = { [item id] = count } }, h = checksum of items
--        store.rights[rank name] = { t, tabs = "210" }, one digit per tab: 0 hidden, 1 see, 2 take
local GR = AngryMurlocs or {}
AngryMurlocs = GR
local Stock = {}
GR.BankStock = Stock

Stock.MAX_TAB = 20
local MAX_SKEW = 300
local MAX_ITEMS = 98
local MOD = 2147483647

function Stock.Sum(text)
  local h = 7
  for i = 1, #text do h = (h * 33 + text:byte(i)) % MOD end
  return h
end

local function Body(items)
  local ids, out = {}, {}
  for id in pairs(items) do ids[#ids + 1] = id end
  table.sort(ids)
  for i, id in ipairs(ids) do out[i] = string.format("%d:%d", id, items[id]) end
  return table.concat(out, ",")
end

function Stock.Record(t, items) return { t = t, h = Stock.Sum(Body(items)), items = items } end

-- Newest reading wins. Returns "new" (contents changed), "time" (same contents, seen later) or nil.
function Stock.Put(store, tab, rec)
  store.stock = store.stock or {}
  local old = store.stock[tab]
  if old and old.t >= rec.t then return nil end
  store.stock[tab] = rec
  return old and old.h == rec.h and "time" or "new"
end

local function Whole(s, min, max)
  local n = type(s) == "string" and s:match("^%d+$") and tonumber(s)
  return n and n >= min and n <= max and n or nil
end

function Stock.Encode(tab, rec, name)
  name = tostring(name or ""):gsub("[|%c]", "")
  return string.format("BKS|1|%d|%d|%s|%s", tab, rec.t, name, Body(rec.items))
end

-- tab, record, name; nil when anything is broken.
function Stock.Decode(rest, now)
  local tab, t, name, body = tostring(rest or ""):match("^1|(%d+)|(%d+)|([^|%c]*)|([%d:,]*)$")
  tab, t = Whole(tab, 1, Stock.MAX_TAB), Whole(t, 1, now + MAX_SKEW)
  if not tab or not t or #name > 64 then return nil end
  local items, n = {}, 0
  for one in body:gmatch("[^,]+") do
    local id, count = one:match("^(%d+):(%d+)$")
    id, count = Whole(id, 1, MOD), Whole(count, 1, 1e6)
    if not id or not count or items[id] then return nil end
    items[id], n = count, n + 1
  end
  if n > MAX_ITEMS then return nil end
  return tab, Stock.Record(t, items), name
end

-- tabs (optional): only these, { [tab] = true }
function Stock.EncodeList(store, asking, tabs)
  local out = {}
  for tab = 1, Stock.MAX_TAB do
    local rec = (store.stock or {})[tab]
    if rec and (not tabs or tabs[tab]) then out[#out + 1] = string.format("%d,%d,%d", tab, rec.t, rec.h) end
  end
  local b = store.balance
  return string.format("BKI|1|%d|%s|%s", asking and 1 or 0, table.concat(out, ";"),
    b and string.format("%d,%.0f", b.t, b.money) or "")
end

-- { asking, tabs = { [tab] = { t, h } }, balance = { t, money } | nil } or nil
function Stock.DecodeList(rest, now)
  local q, body, gold = tostring(rest or ""):match("^1|([01])|([%d,;]*)|([%d,]*)$")
  if not q then return nil end
  local out = { asking = q == "1", tabs = {} }
  for one in body:gmatch("[^;]+") do
    local tab, t, h = one:match("^(%d+),(%d+),(%d+)$")
    tab, t, h = Whole(tab, 1, Stock.MAX_TAB), Whole(t, 1, now + MAX_SKEW), Whole(h, 0, MOD)
    if not tab or not t or not h then return nil end
    out.tabs[tab] = { t = t, h = h }
  end
  local t, money = gold:match("^(%d+),(%d+)$")
  t, money = Whole(t, 1, now + MAX_SKEW), Whole(money, 0, 1e12)
  if t and money then out.balance = { t = t, money = money } end
  return out
end

-- Rights per rank ------------------------------------------------------------

local MAX_RANKS, DAY = 20, 86400

local function RankKey(name)
  if type(name) ~= "string" or name == "" then return nil end
  return (name:gsub("[|;,%c]", " "))
end

-- take = stacks a day, -1 = no limit
function Stock.RightDigit(see, take) return see and (take ~= 0 and "2" or "1") or "0" end

-- The newest reading wins. Returns "new" (other rights), "time" (the same, seen later) or nil.
function Stock.PutRight(store, rank, t, tabs)
  rank = RankKey(rank)
  if not rank then return nil end
  store.rights = store.rights or {}
  local old = store.rights[rank]
  if old and (old.t > t or old.t == t and tostring(old.tabs) >= tabs) then return nil end
  store.rights[rank] = { t = t, tabs = tabs }
  local n, oldest = 0, nil
  for name, r in pairs(store.rights) do
    n = n + 1
    if not oldest or r.t < store.rights[oldest].t then oldest = name end
  end
  if n > MAX_RANKS then store.rights[oldest] = nil end
  return old and old.tabs == tabs and "time" or "new"
end

-- An own reading. Seeing the same again counts once a day.
function Stock.SeenRight(store, rank, now, tabs)
  local old = (store.rights or {})[RankKey(rank) or ""]
  if old and old.tabs == tabs and now - old.t < DAY then return nil end
  return Stock.PutRight(store, rank, math.max(now, old and old.t + 1 or 0), tabs)
end

-- 0 hidden, 1 see, 2 take, nil = not known (yet).
function Stock.Right(store, rank, tab)
  local r = (store.rights or {})[RankKey(rank) or ""]
  if not r or type(r.tabs) ~= "string" then return nil end
  return tonumber(r.tabs:sub(tab, tab)) or 0
end

local function RightList(store, only)
  local out = {}
  for rank, r in pairs(store.rights or {}) do
    if type(r.tabs) == "string" and (not only or rank == RankKey(only)) then out[#out + 1] = string.format("%d,%s,%s", r.t, r.tabs, rank) end
  end
  table.sort(out)
  return table.concat(out, ";")
end

function Stock.RightsSum(store) return Stock.Sum(RightList(store)) end

-- what: 1 question, 0 everything, 2 only this rank
function Stock.EncodeRights(store, what, rank)
  return string.format("BKP|1|%d|%s", what, what == 1 and Stock.RightsSum(store) or RightList(store, rank))
end

-- what, checksum or { [rank] = { t, tabs } }; nil when broken.
function Stock.DecodeRights(rest, now)
  local what, body = tostring(rest or ""):match("^1|([012])|([^|%c]*)$")
  what = tonumber(what)
  if what == 1 then
    local sum = Whole(body, 0, MOD)
    return sum and what, sum or nil
  end
  if not what then return nil end
  local out, n = {}, 0
  for one in body:gmatch("[^;]+") do
    local t, tabs, rank = one:match("^(%d+),([012]+),([^,]+)$")
    t, n = Whole(t, 1, now + MAX_SKEW), n + 1
    if not t or #tabs > Stock.MAX_TAB or #rank > 96 or n > MAX_RANKS then return nil end
    out[rank] = { t = t, tabs = tabs }
  end
  return what, out
end

return Stock
