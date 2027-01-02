-- What the guild-bank page shows: only tabs this character may see in the game.
local GR = AngryMurlocs
local U, D, BL, Req = GR.Util, GR.Data, GR.BankLog, GR.BankRequests

local TAKEN = { withdraw = true, withdrawMoney = true, withdrawForTab = true, repair = true, buyTab = true }
local GIVEN = { deposit = true, depositMoney = true }

local function Bank() return GR:GetModule("BankRead") end
local function Officer() return GR.GuildRoster.IsSelfOfficer() == true end

-- Works on requests: officers and everybody who may take something out of some tab.
function D.BankStaff()
  for tab = 1, GR.BankStock.MAX_TAB do
    if Bank():MayGive(tab) then return true end
  end
  return Officer()
end
-- Answers "may this character see tab n"; every tab is looked up only once.
function D.TabFilter()
  local known = {}
  return function(tab)
    if known[tab] == nil then known[tab] = Bank():MaySee(tab) end
    return known[tab]
  end
end
-- false until the bank was opened once with this character and rank
function D.BankRightsKnown() return Bank():RightsKnown() end

local function Store() return D.Ready() and (U.GetScopeDB() or {}).bank or nil end

local function Thousands(n)
  local s = string.format("%.0f", n)
  local sep = U.L("V2_THOUSANDS")
  while true do
    local k
    s, k = s:gsub("^(%d+)(%d%d%d)", "%1" .. sep .. "%2")
    if k == 0 then return s end
  end
end

-- "1.284 Gold", "5 Gold 20 Silber", "30 Silber", "7 Kupfer"
function D.Money(copper)
  copper = math.max(0, tonumber(copper) or 0)
  local g, s = math.floor(copper / 10000), math.floor(copper / 100) % 100
  if g == 0 and s == 0 then return string.format(U.L("V2_COPPER"), copper) end
  if g == 0 then return string.format(U.L("V2_SILVER"), s) end
  local gold = string.format(U.L("V2_GOLD"), Thousands(g))
  return g < 100 and s > 0 and gold .. " " .. string.format(U.L("V2_SILVER"), s) or gold
end

local function TabName(store, tab)
  local name = store.tabNames and store.tabNames[tab]
  return type(name) == "string" and name ~= "" and name or D.BankTab(tab)
end

local function Words(text)
  local words = {}
  for w in D.Fold(text):gmatch("%S+") do words[#words + 1] = w end
  return words
end

local function Hit(words, hay)
  hay = #words > 0 and D.Fold(hay) or ""
  for _, word in ipairs(words) do
    if not hay:find(word, 1, true) then return false end
  end
  return true
end

-- Newest first. opts: { kind = "all"|"in"|"out", text }. Second value: how many without the search.
function D.BankRows(opts)
  local out, all = {}, 0
  local store = Store()
  if not store then return out, all end
  local words = Words(opts.text)
  local function Take(r)
    if opts.kind == "in" and not GIVEN[r.kind] or opts.kind == "out" and not TAKEN[r.kind] then return end
    all = all + 1
    local what = r.item and D.BankItemName(r) or nil
    if not Hit(words, r.who .. " " .. (what or U.L("V2_BANK_GOLD"))) then return end
    out[#out + 1] = { kind = r.kind, who = r.who, t = r.t, what = what, item = r.item, count = r.count,
      money = r.money, tab = r.item and TabName(store, r.tab) or nil }
  end
  for _, r in ipairs(BL.Filter(store, { see = D.TabFilter() })) do Take(r) end
  for _, r in ipairs(BL.FilterGold(store)) do Take(r) end
  table.sort(out, function(a, b)
    if a.t ~= b.t then return a.t > b.t end
    if a.who ~= b.who then return a.who < b.who end
    return (a.item or 0) < (b.item or 0)
  end)
  return out, all
end

-- Name of an item; the game may still have to load it.
-- What one member put in and took out, as far as this character may see it. Equal items
-- of the same hour are one line.
function D.BankOf(name)
  local out, stacks = {}, {}
  local store = Store()
  if not store then return out end
  for _, r in ipairs(BL.Filter(store, { see = D.TabFilter() })) do
    if (r.kind == "deposit" or r.kind == "withdraw") and U.SameCharacter(r.who, name) then
      local key = r.kind .. "|" .. r.item .. "|" .. r.t
      local s = stacks[key]
      if not s then
        s = { at = r.t, count = 0, icon = D.ItemIcon(r.item), symbol = "Bank", itemId = r.item,
          page = "bank", arg = { name = D.BankItemName(r) }, kind = r.kind }
        stacks[key], out[#out + 1] = s, s
      end
      s.count = s.count + r.count
      s.text = string.format(U.L(r.kind == "deposit" and "V2_P_IN" or "V2_P_OUT"), s.count, D.BankItemName(r))
    end
  end
  for _, r in ipairs(BL.FilterGold(store)) do
    if (r.kind == "depositMoney" or r.kind == "withdrawMoney") and U.SameCharacter(r.who, name) then
      out[#out + 1] = { at = r.t, symbol = "Bank", page = "bank",
        text = string.format(U.L(r.kind == "depositMoney" and "V2_P_GOLD_IN" or "V2_P_GOLD_OUT"), D.Money(r.money)) }
    end
  end
  return out
end

function D.BankThing(item) return D.ItemName(item) or string.format(U.L("V2_ITEM_NUMBER"), item) end

-- What lies in the visible tabs, by name. Second value: how many without the search.
function D.BankStock(text)
  local out, all = {}, 0
  local store = Store()
  if not store then return out, all end
  local words, see, kept = Words(text), D.TabFilter(), Req.Reserved(store)
  for tab, rec in pairs(store.stock or {}) do
    if see(tab) then
      local tabName = TabName(store, tab)
      for item, count in pairs(rec.items) do
        all = all + 1
        local name = D.BankThing(item)
        if Hit(words, name .. " " .. tabName) then
          local reserved = math.min(count, (kept[tab] or {})[item] or 0)
          out[#out + 1] = { item = item, name = name, fold = D.Fold(name), tab = tab, tabName = tabName, count = count,
            reserved = reserved, free = count - reserved, t = rec.t, take = Bank():Right(tab) == 2 }
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.fold ~= b.fold then return a.fold < b.fold end
    if a.item ~= b.item then return a.item < b.item end
    return a.tab < b.tab
  end)
  return out, all
end

local function Mine(r) return U.SameCharacter(r.who, U.PlayerName()) end
local function Todo(r) return not Req.Closed(r) and not Mine(r) and Bank():MayGive(r.tab) end

local function View(store, r)
  local mine = Mine(r)
  return { id = r.id, item = r.item, name = D.BankThing(r.item), count = r.count, tab = r.tab,
    tabName = TabName(store, r.tab), who = U.DisplayCharName(r.who), note = r.note ~= "" and r.note or nil, s = r.s, t = r.t,
    last = Req.Last(r), by = r.by and U.DisplayCharName(r.by), reason = r.reason, giver = r.giver and U.DisplayCharName(r.giver),
    mine = mine, closed = Req.Closed(r), todo = Todo(r) }
end

-- Staff: what waits for them and their own open ones. Everybody else: all their own.
function D.BankRequests()
  local out, store = {}, Store()
  local staff = D.BankStaff()
  for _, r in pairs(store and store.requests or {}) do
    if not (staff and Req.Closed(r)) and (Mine(r) or Todo(r)) then out[#out + 1] = View(store, r) end
  end
  table.sort(out, function(a, b)
    if a.closed ~= b.closed then return b.closed end
    if a.last ~= b.last then return a.last > b.last end
    return a.id < b.id
  end)
  return out
end

-- Where did it go: everything that is done in the tabs one may take from; officers: in all they see.
function D.BankGiven(text)
  local out, all, store = {}, 0, Store()
  local words, see, officer = Words(text), D.TabFilter(), Officer()
  for _, r in pairs(store and store.requests or {}) do
    if Req.Closed(r) and (Bank():MayGive(r.tab) or officer and see(r.tab) or Mine(r)) then
      local v = View(store, r)
      all = all + 1
      if Hit(words, table.concat({ v.who, v.name, v.by or "", v.giver or "" }, " ")) then out[#out + 1] = v end
    end
  end
  table.sort(out, function(a, b)
    if a.last ~= b.last then return a.last > b.last end
    return a.id < b.id
  end)
  return out, all
end

-- Requests waiting for this character, for the number in the menu.
function D.BankTodo()
  local n, store = 0, Store()
  for _, r in pairs(store and store.requests or {}) do if Todo(r) then n = n + 1 end end
  return n
end

-- The game only dates the log to the hour, so minutes would be made up.
function D.BankAgo(t) return D.AgoHours(math.max(0, U.WallTime() - t) / 3600) end

-- { money, t } from the newest known look at the bank, or nil.
function D.BankBalance()
  local b = (Store() or {}).balance
  return type(b) == "table" and tonumber(b.money) and tonumber(b.t) and b or nil
end

return D
