-- From repo root: luajit Tests/BankLog_test.lua
--
-- Core/BankLog.lua is the STABLE, shared guild-bank log: a documented saved
-- format plus an idempotent merge, so several officers' readings combine
-- without duplicates and a reload never double-counts. Pure logic, no WoW APIs.
AngryMurlocs = AngryMurlocs or {}
dofile("Core/BankLog.lua")

local B = AngryMurlocs.BankLog
assert(B, "BankLog missing")

local fails = 0
local function check(name, cond)
  if cond then
    print("OK  " .. name)
  else
    fails = fails + 1
    print("FAIL " .. name)
  end
end

local function Clone(v)
  if type(v) ~= "table" then return v end
  local o = {}
  for k, x in pairs(v) do o[k] = Clone(x) end
  return o
end

local function CountList(l)
  local n = 0
  for _ in ipairs(l) do n = n + 1 end
  return n
end

-- Ensure builds the documented shape
local s = B.Ensure({})
check("format version", s.format == B.FORMAT and B.FORMAT >= 1)
check("empty lists", CountList(s.items) == 0 and CountList(s.gold) == 0)

-- An item withdrawal is stored with its fields intact
check("add item", B.Add(s, { t = 1000, tab = 1, kind = "withdraw", who = "Bob-Realm", item = 7, name = "Leinenstoff", count = 20 }))
check("item fields", s.items[1].who == "Bob" and s.items[1].item == 7 and s.items[1].count == 20 and s.items[1].kind == "withdraw")

-- The very same transaction, seen again by anyone, is not stored twice
check("same not twice", not B.Add(s, { t = 1000, tab = 1, kind = "withdraw", who = "Bob", item = 7, name = "Leinenstoff", count = 20 }))
check("still one item", CountList(s.items) == 1)

-- A different count is a different transaction
check("different count", B.Add(s, { t = 1000, tab = 1, kind = "withdraw", who = "Bob", item = 7, name = "Leinenstoff", count = 5 }))
check("now two items", CountList(s.items) == 2)

-- Gold goes to its own list
check("add gold", B.Add(s, { t = 2000, kind = "withdrawMoney", who = "Anna-Realm", money = 50000 }))
check("gold stored", CountList(s.gold) == 1 and s.gold[1].who == "Anna" and s.gold[1].money == 50000 and CountList(s.items) == 2)

-- Garbage is rejected, not stored
check("no who", not B.Add(s, { t = 3, kind = "withdraw", item = 1, count = 1 }))
check("bad kind", not B.Add(s, { t = 3, kind = "teleport", who = "X", item = 1, count = 1 }))
check("no payload", not B.Add(s, { t = 3, kind = "withdraw", who = "X" }))
check("garbage ignored", CountList(s.items) == 2 and CountList(s.gold) == 1)

-- Merge is a union by key: two officers with overlapping windows, no duplicates
local a = B.Ensure({})
B.Add(a, { t = 10, tab = 1, kind = "deposit", who = "Cara", item = 3, name = "Erz", count = 4 })
B.Add(a, { t = 11, tab = 1, kind = "withdraw", who = "Dora", item = 9, name = "Trank", count = 1 })
local b = B.Ensure({})
B.Add(b, { t = 11, tab = 1, kind = "withdraw", who = "Dora", item = 9, name = "Trank", count = 1 }) -- overlap
B.Add(b, { t = 12, tab = 2, kind = "deposit", who = "Emil", item = 5, name = "Leder", count = 8 })
B.Merge(a, b.items)
check("merge union", CountList(a.items) == 3)
B.Merge(a, b.items)
check("merge idempotent", CountList(a.items) == 3)

-- Survives a SavedVariables reload (clone) without losing or doubling anything
local reloaded = B.Ensure(Clone(a))
check("reload keeps all", CountList(reloaded.items) == 3 and reloaded.format == B.FORMAT)
check("reload no double on re-add", not B.Add(reloaded, { t = 10, tab = 1, kind = "deposit", who = "Cara", item = 3, name = "Erz", count = 4 }))

-- A cap keeps the newest and drops the oldest, so it can't grow without bound
local big = B.Ensure({})
for i = 1, B.MAX_ITEMS + 50 do B.Add(big, { t = i, tab = 1, kind = "deposit", who = "P" .. i, item = i, name = "X", count = 1 }) end
check("capped", CountList(big.items) == B.MAX_ITEMS)
check("kept newest", big.items[CountList(big.items)].t == B.MAX_ITEMS + 50)
check("dropped oldest", big.items[1].t == 51)

-- Turning raw WoW transactions into records (what the in-game reader will feed)
check("item id from link", B.ItemId("|cffffffff|Hitem:18532:0|h[Ding]|h|r") == 18532)
check("item id none", B.ItemId("kein link") == nil and B.ItemId(nil) == nil)

local now = 100000
local r = B.ItemRecord(now, "withdraw", "Bob-Realm", "|Hitem:7:0|h[Leinen]|h", 20, 1, 0, 0, 2, 3)
check("item record fields", r and r.kind == "withdraw" and r.who == "Bob" and r.item == 7 and r.count == 20 and r.tab == 1)
check("item record time from ago", r.t == now - (2 * 86400 + 3 * 3600))
check("item record bad type", B.ItemRecord(now, "teleport", "Bob", "|Hitem:7:0|h[x]|h", 1, 1, 0, 0, 0, 1) == nil)
check("item record no item", B.ItemRecord(now, "withdraw", "Bob", "kein link", 1, 1, 0, 0, 0, 1) == nil)

local g = B.MoneyRecord(now, "withdraw", "Anna-Realm", 50000, 0, 0, 0, 1)
check("money record", g and g.kind == "withdrawMoney" and g.who == "Anna" and g.money == 50000 and g.t == now - 3600)
check("money deposit maps", B.MoneyRecord(now, "deposit", "A", 5, 0, 0, 0, 0).kind == "depositMoney")
check("money repair maps", B.MoneyRecord(now, "repair", "A", 5, 0, 0, 0, 0).kind == "repair")
check("both words for taking gold", B.MoneyRecord(now, "withdrawal", "A", 5, 0, 0, 0, 0).kind == "withdrawMoney")
check("money summary dropped", B.MoneyRecord(now, "depositSummary", "A", 5, 0, 0, 0, 0) == nil)

-- A record built from a raw transaction goes straight into the store
local st = B.Ensure({})
check("add from item record", B.Add(st, r) and CountList(st.items) == 1)
check("add from money record", B.Add(st, g) and CountList(st.gold) == 1)

-- Re-reading the same transaction must never duplicate it. WoW reports the age
-- in whole hours, so t = now - ago drifts by seconds between two reads while the
-- bank is open (GUILDBANKLOG_UPDATE fires repeatedly). The key buckets t to the
-- hour so the same transaction, read again, collapses instead of piling up.
local dup = B.Ensure({})
local read1 = B.ItemRecord(100000, "deposit", "Mik-Realm", "|Hitem:7:0|h[Essenz]|h", 10, 2, 0, 0, 0, 1)
local read2 = B.ItemRecord(100600, "deposit", "Mik-Realm", "|Hitem:7:0|h[Essenz]|h", 10, 2, 0, 0, 0, 1) -- 10 min later, same tx
check("reread first is new", B.Add(dup, read1))
check("reread same minute not twice", not B.Add(dup, read2) and CountList(dup.items) == 1)
-- An hour later the age ticks up by one; now and ago move together, still one.
local read3 = B.ItemRecord(100000 + 3600, "deposit", "Mik-Realm", "|Hitem:7:0|h[Essenz]|h", 10, 2, 0, 0, 0, 2)
check("reread across the hour not twice", not B.Add(dup, read3) and CountList(dup.items) == 1)
-- A genuinely older transaction (different hour) is kept, not collapsed.
local older = B.ItemRecord(100000, "deposit", "Mik-Realm", "|Hitem:7:0|h[Essenz]|h", 10, 2, 0, 0, 0, 3)
check("different hour kept", B.Add(dup, older) and CountList(dup.items) == 2)
-- Gold re-reads collapse the same way.
local gdup = B.Ensure({})
check("gold reread first", B.Add(gdup, B.MoneyRecord(100000, "withdraw", "Mik", 500, 0, 0, 0, 1)))
check("gold reread not twice", not B.Add(gdup, B.MoneyRecord(100420, "withdraw", "Mik", 500, 0, 0, 0, 1)) and CountList(gdup.gold) == 1)

-- A store of an older version: item times were wrong, so items are set aside once;
-- gold stored twice is dropped.
local messy = { format = B.FORMAT, items = { { t = 5, tab = 1, kind = "deposit", who = "Mik", item = 7, name = "E", count = 10 } },
  gold = { { t = 96400, kind = "repair", who = "Mik", money = 5 }, { t = 97000, kind = "repair", who = "Mik", money = 5 },
    { t = 20000, kind = "repair", who = "Mik", money = 5 } } }
local healed = B.Ensure(messy)
check("old items set aside, not deleted", CountList(healed.items) == 0 and healed.itemsBefore2[1].who == "Mik")
check("old gold cleaned", CountList(healed.gold) == 2)

-- Exact counting: five equal stacks are five, however often and by whom they are read
local function Stack(t, who) return { t = t, tab = 1, kind = "withdraw", who = who or "Mik", item = 7, name = "E", count = 20 } end
local five = {}
for i = 1, 5 do five[i] = Stack(100000) end
local ex = B.Ensure({})
check("five equal stacks", B.Merge(ex, five) == 5)
check("read again", B.Merge(ex, five) == 0)
ex = B.Ensure(Clone(ex))
check("kept over reload", CountList(ex.items) == 5 and B.Merge(ex, five) == 0)
local later = { Stack(101000) }
for i = 1, 5 do later[i + 1] = Stack(100900) end
local n6, new6 = B.Merge(ex, later)
check("one more is found", n6 == 1 and CountList(ex.items) == 6 and new6[1].t == 101000, n6)
check("window moved on", B.Merge(ex, { Stack(100400), Stack(100400) }) == 0)

-- Random histories, read at random times by two readers with a 25-line window: the
-- result has to be exactly what happened.
math.randomseed(4)
local wrong = 0
for _ = 1, 300 do
  local truth, clock = {}, 1000000
  local a, b2 = B.Ensure({}), B.Ensure({})
  for _ = 1, 30 do
    local many = math.random(1, 6)
    for _ = 1, many do truth[#truth + 1] = { at = clock, who = "P" .. math.random(1, 2), count = math.random(1, 2) * 10 } end
    clock = clock + math.random(1, 9000)
    for _, s in ipairs({ a, b2 }) do
      local now = clock + math.random(0, 3000)
      clock = now
      local list = {}
      for i = math.max(1, #truth - 24), #truth do
        local x = truth[i]
        list[#list + 1] = B.ItemRecord(now, "withdraw", x.who, "|Hitem:7:0|h[E]|h", x.count, 1, 0, 0,
          math.floor((now - x.at) / 86400), math.floor((now - x.at) / 3600) % 24)
      end
      B.Merge(s, list, now)
    end
  end
  if CountList(a.items) ~= #truth or CountList(b2.items) ~= #truth then wrong = wrong + 1 end
  B.Merge(a, b2.items, clock)
  if CountList(a.items) ~= #truth then wrong = wrong + 1 end
end
check("300 random histories counted exactly", wrong == 0)
if wrong > 0 then print("wrong: " .. wrong) end

-- One transaction read on both sides of a full clock hour, or by two people
local edge = B.Ensure({})
B.Add(edge, { t = 7199, tab = 1, kind = "deposit", who = "Mik", item = 7, name = "E", count = 10 })
check("full hour does not split", not B.Add(edge, { t = 7300, tab = 1, kind = "deposit", who = "Mik", item = 7, name = "E", count = 10 }))
check("exactly one hour is the same", not B.Add(edge, { t = 7199 + 3600, tab = 1, kind = "deposit", who = "Mik", item = 7, name = "E", count = 10 }))
check("more than an hour is another", B.Add(edge, { t = 7199 + 3601, tab = 1, kind = "deposit", who = "Mik", item = 7, name = "E", count = 10 }))
check("no chain: only kept entries count", CountList(edge.items) == 2)
check("other tab is another", B.Add(edge, { t = 7199, tab = 2, kind = "deposit", who = "Mik", item = 7, name = "E", count = 10 }))
-- Entries from other members carry no item name; an own reading adds it
local nameless = B.Ensure({})
B.Add(nameless, { t = 50, tab = 1, kind = "deposit", who = "Mik", item = 7, name = "", count = 1 })
B.Add(nameless, { t = 60, tab = 1, kind = "deposit", who = "Mik", item = 7, name = "[Essenz]", count = 1 })
check("name filled in", CountList(nameless.items) == 1 and nameless.items[1].name == "[Essenz]")
-- Gold log: members only see deposits
local gs = B.Ensure({})
B.Add(gs, { t = 5, kind = "depositMoney", who = "Ann", money = 5 })
B.Add(gs, { t = 9, kind = "repair", who = "Bob", money = 6 })
check("gold for members", #B.FilterGold(gs) == 2)

local function All() return true end
-- Filtering the log for the view
local fs = B.Ensure({})
B.Add(fs, { t = 30, tab = 1, kind = "deposit", who = "Ann", item = 1, name = "Heiltrank", count = 5 })
B.Add(fs, { t = 20, tab = 2, kind = "withdraw", who = "Bob", item = 2, name = "Urerde", count = 3 })
B.Add(fs, { t = 10, tab = 1, kind = "move", who = "Ann", item = 3, name = "Leder", count = 2 })
local all = B.Filter(fs, { see = All })
check("filter all newest first", #all == 3 and all[1].t == 30 and all[3].t == 10)
check("filter deposit only", #B.Filter(fs, { see = All, kind = "deposit" }) == 1)
check("filter by tab", #B.Filter(fs, { see = All, tab = 2 }) == 1)
check("only tabs one may see", #B.Filter(fs, { see = function(tab) return tab == 2 end }) == 1 and #B.Filter(fs, {}) == 0)
check("filter search by item", #B.Filter(fs, { see = All, search = "urerde" }) == 1)
check("filter search by player", #B.Filter(fs, { see = All, search = "ann" }) == 2)

-- Tracking tab renames
local tsv = B.Ensure({})
tsv.tabNames = { [1] = "Allgemein", [2] = "Mats" }
B.RecordTabChanges(tsv, { [1] = "Allgemein", [2] = "Raid", [3] = "Rezepte" }, 500)
check("rename recorded", #(tsv.changes or {}) == 1 and tsv.changes[1].tab == 2 and tsv.changes[1].from == "Mats" and tsv.changes[1].to == "Raid")
check("rename updates current name", tsv.tabNames[2] == "Raid")
check("new tab is no rename", tsv.tabNames[3] == "Rezepte")
B.RecordTabChanges(tsv, { [1] = "Allgemein", [2] = "Raid", [3] = "Rezepte" }, 600)
check("unchanged names add nothing", #tsv.changes == 1)
check("tab label falls back", B.TabLabel(tsv, 9) == "Fach 9" and B.TabLabel(tsv, 2) == "Raid")

-- Deposits can come from anybody, so they never push out what officers read themselves.
do
  local s = B.Ensure({})
  for i = 1, 100 do
    B.Add(s, { t = i, tab = 1, kind = "withdraw", who = "Mira", item = i, name = "X", count = 1 })
    B.Add(s, { t = i, kind = "withdrawMoney", who = "Mira", money = i })
  end
  local flood = {}
  for i = 1, B.MAX_ITEMS + 500 do
    flood[#flood + 1] = { t = 1000 + i, tab = 1, kind = "deposit", who = "Fake", item = i, name = "", count = 1 }
    flood[#flood + 1] = { t = 1000 + i, kind = "depositMoney", who = "Fake", money = i }
  end
  B.Merge(s, flood)
  local out, gold = 0, 0
  for _, r in ipairs(s.items) do if r.kind == "withdraw" then out = out + 1 end end
  for _, r in ipairs(s.gold) do if r.kind == "withdrawMoney" then gold = gold + 1 end end
  check("withdrawals survive a flood of deposits", out == 100 and gold == 100, out .. "/" .. gold)
  check("deposits stay limited", #s.items == B.MAX_ITEMS + 100 and #s.gold == B.MAX_GOLD + 100, #s.items .. "/" .. #s.gold)
end

print(string.format("\n%d failures", fails))
if fails > 0 then
  error(fails .. " test failures")
end
