-- Bank log, contents and requests between clients.
-- From repo root: luajit Tests/BankSync_sim_test.lua
local Sim = dofile("Tests/sim.lua")
local fails = 0
local function check(name, cond, extra)
  if cond then print("OK  " .. name) else
    fails = fails + 1
    print("FAIL " .. name .. (extra ~= nil and (" (" .. tostring(extra) .. ")") or ""))
  end
end
-- rank 0 master, 1 officer, 3 member
local RANKS = { { "Anna", 1 }, { "Bert", 3 }, { "Carl", 3 }, { "Dora", 1 }, { "Chef", 0 } }
local function Link(id) return "|cffffffff|Hitem:" .. id .. "::::|h[Ding" .. id .. "]|h|r" end

-- bank: { stock = { [tab] = { [item] = count } }, see = { [tab] = 0|1|2 }, log = { [tab] = { {type,name,item,count,hours}, ... } }, gold = { {type,name,copper,hours}, ... }, money }
local function Add(sim, name, opts)
  opts = opts or {}
  local bank = opts.bank or { log = {}, gold = {}, money = 0 }
  local frames, asked, loaded, hooks, picked = {}, {}, {}, {}, nil
  local c
  local function Slot(tab, slot)
    if not loaded[tab] then return nil end
    local ids = {}
    for id in pairs((bank.stock or {})[tab] or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids[slot], ids[slot] and bank.stock[tab][ids[slot]]
  end
  c = sim:AddClient(name, { db = opts.db,
    extraFiles = { "Core/BankLog.lua", "Core/BankShare.lua", "Core/BankStock.lua", "Core/BankRequests.lua",
      "Modules/BankRights.lua", "Modules/BankRead.lua", "Modules/BankSync.lua", "Modules/BankRequests.lua" },
    env = {
      Enum = { PlayerInteractionType = { GuildBanker = 10 } },
      CreateFrame = function()
        local f = Sim.Stub()
        f.SetScript = function(_, what, fn) if what == "OnEvent" then frames[#frames + 1] = fn end end
        return f
      end,
      GetNumGuildBankTabs = function() return 2 end,
      GetGuildBankTabInfo = function(t) 
        local right = (bank.see or {})[t] or 2
        return "Fach " .. t, 1, right > 0, true, right == 2 and 5 or 0, 5
      end,
      QueryGuildBankTab = function(t)
        loaded[t] = true
        sim:Schedule(0.2, function() c.Event("GUILDBANKBAGSLOTS_CHANGED") end)
      end,
      GetGuildBankItemInfo = function(t, i)
        local id, n = Slot(t, i)
        if id then return 1, n end
      end,
      GetGuildBankItemLink = function(t, i) return Link((Slot(t, i))) end,
      GetGuildInfo = function() return "Angry Murlocs", "Rang" .. (opts.rank or 3), opts.rank or 3 end,
      IsGuildLeader = function() return opts.rank == 0 end,
      GetNumGuildMembers = function() return #RANKS end,
      GetGuildRosterInfo = function(i) return RANKS[i][1] .. "-Realm", "Rang" .. RANKS[i][2], RANKS[i][2], 60, "", "", "", "", true, 0, "MAGE" end,
      C_GuildInfo = { GuildControlGetRankFlags = function(order) return { true, true, order <= 2, order <= 2 } end },
      QueryGuildBankLog = function(t) asked[t] = true end,
      GetNumGuildBankTransactions = function(t) return #(bank.log[t] or {}) end,
      GetGuildBankTransaction = function(t, i)
        local r = bank.log[t][i]
        -- as in the game: type, name, link, count, from tab, to tab, year, month, day, hour
        local move = r[1] == "move"
        return r[1], r[2], Link(r[3]), r[4], move and t or nil, move and 2 or nil, 0, 0, math.floor(r[5] / 24), r[5] % 24
      end,
      GetNumGuildBankMoneyTransactions = function() return #bank.gold end,
      GetGuildBankMoneyTransaction = function(i)
        local r = bank.gold[i]
        return r[1], r[2], r[3], 0, 0, 0, r[4]
      end,
      GetGuildBankMoney = function() return bank.money end,
      -- guild controls; bank.ranks = { [name] = { { see, take }, ... } }
      hooksecurefunc = function(fn, hook) hooks[fn] = hook end,
      GuildControlSetRank = function() end,
      GuildControlGetRankName = function(i) picked = "Rang" .. i - 1 return picked end,
      GetGuildBankTabPermissions = function(t) local p = bank.ranks[picked][t] return p[1], true, false, p[2] end,
    } })
  c.asked, c.hooks = asked, hooks
  c.Event = function(...) for _, fn in ipairs(frames) do fn(nil, ...) end end
  c.Store = function() return c.GR.Util.GetScopeDB().bank or { items = {}, gold = {} } end
  c.GR.GuildRoster.Refresh()
  c.Login = function() c.GR:SendMessage("GUILD_UPDATE") end
  return c
end
local function FullBank()
  return { money = 12840000,
    log = { { { "deposit", "Mira", 100, 5, 1 }, { "withdraw", "Geheimer", 777, 3, 1 }, { "move", "Geheimer", 777, 2, 2 } },
      { { "deposit", "Grimm", 101, 8, 30 } } },
    gold = { { "deposit", "Mira", 50000, 2 }, { "withdraw", "Geheimer", 77700, 1 }, { "repair", "Geheimer", 77701, 1 },
      { "buyTab", "Geheimer", 77702, 1 }, { "withdrawForTab", "Geheimer", 77703, 1 } } }
end

do
  local sim = Sim.New(3)
  local anna = Add(sim, "Anna", { bank = FullBank() })
  local bert = Add(sim, "Bert")
  anna.Login() bert.Login()
  sim:Run(60)
  anna.Event("GUILDBANKFRAME_OPENED")
  sim:Run(60)
  check("all tabs and the gold log asked", anna.asked[1] and anna.asked[2] and anna.asked[9])
  check("read at home", #anna.Store().items == 4 and #anna.Store().gold == 5, #anna.Store().items .. "/" .. #anna.Store().gold)
  check("everything arrives, without any switch", #bert.Store().items == 4 and #bert.Store().gold == 5,
    #bert.Store().items .. "/" .. #bert.Store().gold)
  check("gold amount arrives", bert.Store().balance.money == 12840000)
  local sent = sim:Count("BKD")
  for _ = 1, 5 do anna.Event("GUILDBANKLOG_UPDATE") sim:Run(10) end
  check("read again, nothing new sent", sim:Count("BKD") == sent)
  check("receiver does not repeat it", sim:Count("BKD", function(m) return m.from == "Bert" end) == 0)

  -- the one who read it leaves, somebody else comes back and learns it from Bert
  anna.online = false
  local carl = Add(sim, "Carl")
  carl.Login()
  sim:Run(120)
  check("late joiner learns everything", #carl.Store().items == 4 and #carl.Store().gold == 5, #carl.Store().items)
  check("and the gold amount", carl.Store().balance and carl.Store().balance.money == 12840000)

  -- knows everything already: no answer
  sent = sim:Count("BKD")
  local again = sim:Reload(carl)
  again.GR:SendMessage("GUILD_UPDATE")
  sim:Run(120)
  check("nothing missing, no answer", sim:Count("BKD") == sent, sim:Count("BKD") - sent)
end

-- read at the bank while nobody was there: the next question brings it to the others
do
  local sim = Sim.New(4)
  local bert = Add(sim, "Bert")
  bert.Login()
  sim:Run(60)
  bert.online = false
  local anna = Add(sim, "Anna", { bank = FullBank() })
  anna.Event("GUILDBANKFRAME_OPENED")
  sim:Run(60)
  bert.online = true
  anna.Login()
  sim:Run(300)
  check("who knows less asks as well", #bert.Store().items == 4 and #bert.Store().gold == 5, #bert.Store().items)
end

-- contents
do
  local sim = Sim.New(8)
  local bank = { money = 5, gold = {}, log = {}, stock = { { [100] = 25, [101] = 3 }, { [102] = 1 } } }
  local anna, bert = Add(sim, "Anna", { bank = bank }), Add(sim, "Bert")
  anna.Event("GUILDBANKFRAME_OPENED")
  sim:Run(30)
  local function Has(c, tab, item) return ((c.Store().stock or {})[tab] or { items = {} }).items[item] end
  check("contents read", Has(anna, 1, 100) == 25 and Has(anna, 2, 102) == 1, Has(anna, 1, 100))
  check("contents arrive with the tab's name", Has(bert, 1, 101) == 3 and Has(bert, 2, 102) == 1 and bert.Store().tabNames[1] == "Fach 1")
  local n = sim:Count("BKS")
  check("each tab sent once", n == 2, n)
  -- something is taken out while the bank is open
  bank.stock[1][100] = 20
  anna.Event("GUILDBANKBAGSLOTS_CHANGED")
  sim:Run(20)
  check("change arrives at once", Has(bert, 1, 100) == 20, Has(bert, 1, 100))
  check("only the changed tab", sim:Count("BKS") == n + 1, sim:Count("BKS"))
  -- a tab becomes empty
  bank.stock[2] = {}
  anna.Event("GUILDBANKBAGSLOTS_CHANGED")
  sim:Run(30)
  check("empty tab is empty", Has(bert, 2, 102) == nil and bert.Store().stock[2] ~= nil)
  anna.Event("GUILDBANKFRAME_CLOSED")
  -- next day nothing changed: only the time
  sim.clock = sim.clock + 86400
  n = sim:Count("BKS")
  anna.Event("GUILDBANKFRAME_OPENED")
  sim:Run(30)
  check("same contents: only a newer time", sim:Count("BKS") == n and sim:Wall() - bert.Store().stock[1].t < 60)
  -- away meanwhile, the reader is gone
  anna.online = false
  local carl = Add(sim, "Carl")
  carl.Login()
  sim:Run(90)
  check("late joiner learns contents", Has(carl, 1, 100) == 20 and carl.Store().stock[2] ~= nil, Has(carl, 1, 100))
  n = sim:Count("BKS") + sim:Count("BKI")
  sim:Reload(carl).GR:SendMessage("GUILD_UPDATE")
  sim:Run(90)
  check("knows all: one question, no answer", sim:Count("BKS") + sim:Count("BKI") == n + 1, sim:Count("BKS") + sim:Count("BKI") - n)
end

-- a full bank with long lists survives the way
do
  local sim = Sim.New(81)
  local stock = { {}, {} }
  for i = 1, 98 do stock[1][200000 + i] = 200 end
  local anna, bert = Add(sim, "Anna", { bank = { money = 1, gold = {}, log = {}, stock = stock } }), Add(sim, "Bert")
  anna.Event("GUILDBANKFRAME_OPENED")
  sim:Run(40)
  local n = 0
  for _ in pairs(bert.Store().stock[1].items) do n = n + 1 end
  check("98 different items arrive", n == 98, n)
end

-- rights
do
  local sim = Sim.New(82)
  local bank = { money = 5, gold = {}, log = {}, stock = { { [100] = 25 }, { [102] = 1 } }, see = { 1, 0 } }
  local bert = Add(sim, "Bert", { bank = bank })
  local function R(c) return c.GR:GetModule("BankRead") end
  check("before the first visit nothing is known", not R(bert):RightsKnown() and not R(bert):MaySee(1))
  bert.Event("GUILDBANKFRAME_OPENED")
  sim:Run(20)
  check("sees the first, not the second", R(bert):MaySee(1) and not R(bert):MaySee(2) and bert.Store().stock[2] == nil)
  check("member gives nothing", not R(bert):MayGive(1))
  local anna = Add(sim, "Anna", { rank = 1, bank = { money = 5, gold = {}, log = {}, see = { 2, 1 } } })
  anna.Event("GUILDBANKFRAME_OPENED")
  sim:Run(20)
  check("gives only where they may take", R(anna):MayGive(1) and not R(anna):MayGive(2) and R(anna):MaySee(2))
  local carl = Add(sim, "Carl", { rank = 3, bank = { money = 5, gold = {}, log = {}, see = { 1, 2 } } })
  carl.Event("GUILDBANKFRAME_OPENED")
  sim:Run(20)
  check("so does a rank that is no officer", R(carl):MayGive(2) and not R(carl):MayGive(1))
  local chef = Add(sim, "Chef", { rank = 0 })
  check("guild master sees and gives everything", R(chef):MaySee(2) and R(chef):MayGive(2) and R(chef):RightsKnown())
end

-- requests
do
  local sim = Sim.New(83)
  local function Officer(name) return Add(sim, name, { rank = 1, bank = { money = 1, gold = {}, log = {}, stock = { { [100] = 25 }, {} } } }) end
  local anna, bert = Officer("Anna"), Add(sim, "Bert")
  local function Mod(c) return c.GR:GetModule("BankRequests") end
  local function Get(c, id) return (c.Store().requests or {})[id] or {} end
  anna.Event("GUILDBANKFRAME_OPENED")
  sim:Run(20)
  local news = {}
  bert.GR:BindMessage({}, "BANK_REQUEST", function(_, r, sender) news[#news + 1] = r.s .. (sender and "!" or "") end)
  local r = Mod(bert):Ask({ item = 100, count = 10, tab = 1, note = "Raid" })
  sim:Run(5)
  check("officer gets the request", Get(anna, r.id).count == 10 and Get(anna, r.id).who == "Bert-Realm")
  check("member cannot approve", Mod(bert):Act(r.id, "approve") == nil)
  Mod(anna):Act(r.id, "approve")
  sim:Run(5)
  check("answer arrives", Get(bert, r.id).s == "approved" and Get(bert, r.id).by == "Anna-Realm")
  check("told who did it", news[1] == "open" and news[2] == "approved!", table.concat(news, ","))

  -- Dora was away the whole time, Anna leaves, Bert passes it on
  anna.online = false
  local dora = Officer("Dora")
  dora.Event("GUILDBANKFRAME_OPENED")
  dora.Login()
  sim:Run(120)
  check("passed on by the member", Get(dora, r.id).s == "approved", Get(dora, r.id).s)
  bert.online = false
  Mod(dora):Act(r.id, "give")
  sim:Run(5)
  dora.online = false
  -- Anna comes back and is alone, later Dora logs in and asks
  anna.online, anna.GR = true, anna.GR
  anna.Login()
  sim:Run(60)
  dora = (function() dora.online = true return sim:Reload(dora) end)()
  dora.GR:SendMessage("GUILD_UPDATE")
  sim:Run(150)
  check("who asks also gives: Anna knows it was handed over", Get(anna, r.id).s == "given" and Get(anna, r.id).giver == "Dora-Realm", Get(anna, r.id).s)
  local n = sim:Count("BKR")
  sim:Reload(dora).GR:SendMessage("GUILD_UPDATE")
  sim:Run(120)
  check("all equal: nothing sent again", sim:Count("BKR") == n, sim:Count("BKR") - n)

  -- in the name of somebody else
  local q = { id = "1-1", who = "Carl-Realm", item = 100, count = 5, tab = 1, t = sim:Wall(), note = "", s = "approved", by = "Dora-Realm", at = sim:Wall() }
  anna.GR:SendMessage("BANK_WIRE", "BKR", "Bert-Realm", (anna.GR.BankRequests.Encode(q, true):gsub("^BKR|", "")))
  check("approval in the name of somebody else refused", Get(anna, "1-1").s == nil)
end

-- many requests, many clients: the channel stays quiet
do
  local sim = Sim.New(84)
  local first = Add(sim, "Anna", { rank = 1 })
  local store = first.GR.Util.GetScopeDB()
  store.bank = first.GR.BankLog.Ensure({})
  store.bank.requests = {}
  for i = 1, 200 do
    store.bank.requests[i .. "-7"] = { id = i .. "-7", who = "Mira-Realm", item = i, count = 1, tab = 1, t = i, note = "", s = "canceled", by = "Mira-Realm", at = i }
  end
  for i = 1, 8 do
    local c = Add(sim, "M" .. i)
    c.GR.Util.GetScopeDB().bank = Sim.DeepCopy(store.bank)
    c.Login()
  end
  sim:Run(60)
  check("equal histories: only questions", sim:Count("BKR") == 0)
  local late = Add(sim, "Late")
  late.Login()
  sim:Run(400)
  local n = 0
  for _ in pairs(late.Store().requests or {}) do n = n + 1 end
  check("late one has the whole history", n == 200, n)
  check("told about once, not nine times", sim:Count("BKR") <= 260, sim:Count("BKR"))
end

-- counts and times are right, at the reader and at everybody else
do
  local sim = Sim.New(9)
  local bank = { money = 5, gold = {}, log = { {}, {} } }
  local function Put(tab, times, ...) for _ = 1, times do table.insert(bank.log[tab], { ... }) end end
  Put(1, 1, "deposit", "Grimm", 101, 8, 75)
  Put(1, 2, "move", "Mira", 101, 8, 30)
  Put(1, 5, "deposit", "Mira", 100, 20, 1)
  Put(1, 3, "withdraw", "Mira", 100, 20, 0)
  local anna, bert = Add(sim, "Anna", { bank = bank }), Add(sim, "Bert")
  anna.Event("GUILDBANKFRAME_OPENED")
  sim:Run(30)
  local function Number(c, kind, who)
    local n = 0
    for _, r in ipairs(c.Store().items) do if r.kind == kind and r.who == who then n = n + 1 end end
    return n
  end
  check("five in, three out", Number(anna, "deposit", "Mira") == 5 and Number(anna, "withdraw", "Mira") == 3)
  check("others know all five", Number(bert, "deposit", "Mira") == 5, Number(bert, "deposit", "Mira"))
  local age = math.floor((sim:Wall() - anna.Store().items[1].t) / 3600)
  check("three days are three days", age == 75, age)
  check("moving was yesterday, not a year ago", sim:Wall() - anna.Store().items[2].t < 2 * 86400)

  -- one more equal stack while the bank is open: the log is asked for again
  anna.asked[1] = nil
  Put(1, 1, "deposit", "Mira", 100, 20, 0)
  anna.Event("GUILDBANKBAGSLOTS_CHANGED")
  sim:Run(3)
  check("log asked again after a change", anna.asked[1] == true)
  anna.Event("GUILDBANKLOG_UPDATE")
  sim:Run(30)
  check("sixth stack here and there", Number(anna, "deposit", "Mira") == 6 and Number(bert, "deposit", "Mira") == 6,
    Number(anna, "deposit", "Mira") .. "/" .. Number(bert, "deposit", "Mira"))

  -- next day the same log is a day older
  sim.clock = sim.clock + 86400
  for _, r in ipairs(bank.log[1]) do r[5] = r[5] + 24 end
  anna.Event("GUILDBANKFRAME_OPENED")
  sim:Run(30)
  check("read again next day: nothing twice", #anna.Store().items == 12, #anna.Store().items)
  check("nor at the others", #bert.Store().items == 12, #bert.Store().items)
  anna.Event("GUILDBANKFRAME_CLOSED")
  anna.asked[1] = nil
  anna.Event("GUILDBANKBAGSLOTS_CHANGED")
  sim:Run(3)
  check("closed: not asked", anna.asked[1] == nil)
end

-- several who know the same answer once, not each
do
  local sim = Sim.New(5)
  local many = {}
  for i = 1, 6 do
    many[i] = Add(sim, "Off" .. i, { bank = FullBank() })
    many[i].Event("GUILDBANKFRAME_OPENED")
  end
  sim:Run(60)
  local before = sim:Count("BKD")
  local late = Add(sim, "Late")
  late.Login()
  sim:Run(240)
  check("late one knows all", #late.Store().items == 4 and #late.Store().gold == 5)
  check("one answer, two messages", sim:Count("BKD") - before <= 2, sim:Count("BKD") - before)
  for i = 1, 6 do check("no double after sharing " .. i, #many[i].Store().items == 4) end
end

-- a question repeated by somebody does not make others flood the channel
do
  local sim = Sim.New(6)
  local anna = Add(sim, "Anna", { bank = FullBank() })
  anna.Event("GUILDBANKFRAME_OPENED")
  local share = anna.GR.BankShare
  local question = share.EncodeSums(share.Sums({ items = {}, gold = {} }, sim:Wall()), true):sub(5)
  for _ = 1, 60 do
    anna.GR:SendMessage("BANK_WIRE", "BKQ", "Bert-Realm", question)
    sim:Run(2)
  end
  check("at most one answer a minute", sim:Count("BKD") >= 4 and sim:Count("BKD") <= 8, sim:Count("BKD"))
end

-- Cases found in a review ----------------------------------------------------

-- n records of `people` persons over `days` days; every reader sees them up to an hour late
local function History(n, days, people, late)
  local out = {}
  math.randomseed(42)
  for i = 1, n do out[i] = { kind = i % 3 == 0 and "withdraw" or "deposit", t = math.floor(1700000000 - 3600 - math.random() * days * 86400),
    tab = 1, who = "P" .. i % people, item = 1000 + i, name = "", count = 5 } end
  math.randomseed(late or 1)
  for _, r in ipairs(out) do if late then r.t = r.t + math.random(0, 3599) end end
  return out
end
local function Fill(c, list)
  local scope = c.GR.Util.GetScopeDB()
  scope.bank = scope.bank or c.GR.BankLog.Ensure({})
  c.GR.BankLog.Merge(scope.bank, list, 1700000000)
end

-- opening the bank while somebody asks must not count anything twice
do
  local twice = 0
  for seed = 1, 40 do
    local sim = Sim.New(seed)
    local bank = { money = 1, gold = {}, log = { {} } }
    for i = 1, 10 do bank.log[1][i] = { "deposit", "Mira" .. i, 100 + i, 5, i } end
    local anna, bert, carl = Add(sim, "Anna", { bank = bank }), Add(sim, "Bert"), Add(sim, "Carl")
    bert.Login()
    sim:Schedule(20 + seed % 20, function() anna.Event("GUILDBANKFRAME_OPENED") end)
    sim:Run(200)
    if #bert.Store().items ~= 10 or #carl.Store().items ~= 10 then twice = twice + 1 end
  end
  check("bank visit next to an answer: nothing twice", twice == 0, twice)
end

-- three members who read the same log themselves, then many logins
do
  local sim, all = Sim.New(21), {}
  for i = 1, 12 do
    all[i] = Add(sim, "M" .. i)
    Fill(all[i], History(600, 10, 40, 100 + i % 3))
  end
  for i = 1, 12 do sim:Schedule(i * 60, function() all[i].Login() end) end
  sim:Run(3000)
  local good, sums = 0, all[1].GR.BankShare.Sums(all[1].Store(), sim:Wall()).sums
  for _, c in ipairs(all) do
    if #c.Store().items == 600 and c.GR.BankShare.Sums(c.Store(), sim:Wall()).sums == sums then good = good + 1 end
  end
  check("different reading times end up equal", good == 12, good)
  check("without sending everything again and again", sim:Count("BKD") < 350, sim:Count("BKD"))
  local n = #sim.bus
  sim:Run(7200)
  check("then it is quiet", #sim.bus == n, #sim.bus - n)
end

-- more than a few hundred records, and two who know the same number of different ones
do
  local sim = Sim.New(22)
  local anna, bert = Add(sim, "Anna"), Add(sim, "Bert")
  local list = History(1400, 20, 40)
  Fill(anna, list)
  bert.Login()
  sim:Run(900)
  check("the whole month arrives", #bert.Store().items == 1400, #bert.Store().items)
  sim = Sim.New(23)
  anna, bert = Add(sim, "Anna"), Add(sim, "Bert")
  local a, b = {}, {}
  for i = 1, 50 do table.insert(i <= 25 and a or b, list[i]) end
  Fill(anna, a) Fill(bert, b)
  anna.Login()
  sim:Run(400)
  check("same number, different records", #anna.Store().items == 50 and #bert.Store().items == 50, #anna.Store().items .. "/" .. #bert.Store().items)
end

-- one login, one set of contents
do
  local sim = Sim.New(24)
  local stock = { {}, {} }
  for i = 1, 60 do stock[1][200000 + i], stock[2][300000 + i] = 20, 20 end
  Add(sim, "Anna", { bank = { money = 5, gold = {}, log = {}, stock = stock } }).Event("GUILDBANKFRAME_OPENED")
  for i = 1, 15 do Add(sim, "M" .. i) end
  sim:Run(100)
  local function Tabs(m) return m.msg:find("^BKS") or m.msg:find("^FRAG|.*BKS|1|") end
  local n = 0
  for _, m in ipairs(sim.bus) do if Tabs(m) then n = n + 1 end end
  Add(sim, "Late").Login()
  sim:Run(300)
  local after = 0
  for _, m in ipairs(sim.bus) do if Tabs(m) then after = after + 1 end end
  check("each tab answered once", n == 2 and after - n == 2, n .. "/" .. after - n)
end

-- short visits, changes during the look, two tabs emptied, gold only
do
  local function World()
    local sim = Sim.New(25)
    local bank = { money = 100, gold = {}, log = {}, stock = { { [100] = 25 }, { [102] = 1 } } }
    local anna, bert = Add(sim, "Anna", { bank = bank }), Add(sim, "Bert")
    anna.Event("GUILDBANKFRAME_OPENED")
    return sim, bank, anna, bert, function(tab, item) return (((bert.Store().stock or {})[tab] or {}).items or {})[item] end
  end
  local sim, bank, anna, bert, Has = World()
  sim:Run(2.5)
  anna.Event("GUILDBANKFRAME_CLOSED")
  sim:Run(20)
  check("closed early: the first tab and the gold arrive", Has(1, 100) == 25 and bert.Store().balance ~= nil, Has(1, 100))
  sim, bank, anna, bert, Has = World()
  sim:Run(2.5)
  bank.stock[1][100] = 3
  sim:Run(30)
  check("taken out during the look", Has(1, 100) == 3, Has(1, 100))
  for tab, item in ipairs({ 100, 102 }) do
    bank.stock[tab] = {}
    anna.Event("GUILDBANKBAGSLOTS_CHANGED")
    sim:Run(40)
    check("emptied tab " .. tab, Has(tab, item) == nil, Has(tab, item))
  end
  bank.money = 900
  anna.Event("GUILDBANK_UPDATE_MONEY")
  sim:Run(20)
  check("gold put in later", bert.Store().balance.money == 900, bert.Store().balance.money)
end

-- opened again three hours later: for a moment the game still shows the old ages
do
  local sim = Sim.New(27)
  local bank = { money = 1, gold = {}, log = { { { "deposit", "Mira", 100, 5, 1 } } } }
  local anna = Add(sim, "Anna", { bank = bank })
  anna.Event("GUILDBANKFRAME_OPENED")
  sim:Run(20)
  anna.Event("GUILDBANKFRAME_CLOSED")
  sim:Run(3 * 3600)
  anna.Event("GUILDBANKFRAME_OPENED")
  sim:Run(0.5)
  bank.log[1][1][5] = 4
  anna.Event("GUILDBANKLOG_UPDATE")
  sim:Run(20)
  check("old ages are not read", #anna.Store().items == 1, #anna.Store().items)
end

-- few persons, equal stacks, different reading times: never more, never less
do
  local wrong = 0
  for seed = 1, 60 do
    math.randomseed(seed)
    local truth = {}
    for i = 1, 60 do truth[i] = 1700000000 - math.random(1, 5 * 24) * 3600 - math.random(0, 1) * 7200 end
    local stores, B = {}, Add(Sim.New(seed), "Anna").GR.BankLog
    for k = 1, 4 do
      local age, list = math.random(0, 3599), {}
      for i, t in ipairs(truth) do list[i] = { kind = "deposit", t = t + age, tab = 1, who = "P" .. i % 3, item = 7, name = "", count = 5 } end
      stores[k] = B.Ensure({})
      B.Merge(stores[k], list, 1700000000)
    end
    for _ = 1, 3 do
      for a = 1, 4 do for b = 1, 4 do if a ~= b then B.Merge(stores[a], stores[b].items, 1700000000, true) end end end
    end
    for k = 1, 4 do if #stores[k].items ~= 60 then wrong = wrong + 1 end end
  end
  check("equal stacks are counted right at everybody", wrong == 0, wrong)
end

-- rights change: everybody of that rank knows, without a visit to the bank
do
  local sim = Sim.New(28)
  local function Bank(...) return { money = 5, gold = {}, log = {}, stock = { { [100] = 25 }, { [102] = 1 } }, see = { ... } } end
  local function R(c) return c.GR:GetModule("BankRead") end
  local bert, carl = Add(sim, "Bert", { rank = 3, bank = Bank(1, 0) }), Add(sim, "Carl", { rank = 3 })
  local anna = Add(sim, "Anna", { rank = 1, bank = Bank(2, 1) })
  bert.Event("GUILDBANKFRAME_OPENED")
  sim:Run(20)
  check("one visit tells the whole rank", R(carl):RightsKnown() and R(carl):MaySee(1) and not R(carl):MaySee(2))
  check("but not other ranks", not R(anna):RightsKnown())
  bert.Event("GUILDBANKFRAME_CLOSED")

  -- the guild master clicks through the ranks in the guild controls and changes one
  local ranks = { Rang1 = { { true, -1 }, { true, 0 } }, Rang3 = { { true, 0 }, { false, 5 } } }
  local chef = Add(sim, "Chef", { rank = 0, bank = { money = 5, gold = {}, log = {}, ranks = ranks } })
  for rank = 1, 4 do if rank ~= 3 then chef.hooks.GuildControlSetRank(rank) end end
  sim:Run(5)
  check("the guild master's look tells every rank", R(anna):MayGive(1) and R(anna):MaySee(2) and not R(anna):MayGive(2))
  ranks.Rang3 = { { true, 0 }, { true, 3 } }
  chef.hooks.GuildControlSaveRank()
  sim:Run(5)
  check("a change arrives at once", R(carl):MayGive(2) and R(bert):MayGive(2) and not R(carl):MayGive(1))
  local rights = carl.GR:GetModule("BankRights")
  check("others know who may decide", anna.GR:GetModule("BankRights"):MayTake("Bert-Realm", 2) and not anna.GR:GetModule("BankRights"):MayTake("Bert-Realm", 1))
  check("guild master may always", rights:MayTake("Chef-Realm", 2) and rights:MayTake("Niemand-Realm", 2) == nil)

  -- away while it changes back; the guild master is gone when they return
  carl.online = false
  ranks.Rang3 = { { true, 0 }, { false, 0 } }
  sim:Run(10)
  chef.hooks.GuildControlSaveRank()
  sim:Run(5)
  chef.online = false
  carl.online = true
  carl.Login()
  sim:Run(60)
  check("learned after the login", not R(carl):MaySee(2) and R(carl):MaySee(1))
  local n = sim:Count("BKP")
  sim:Reload(carl).GR:SendMessage("GUILD_UPDATE")
  sim:Run(300)
  check("all equal: one question, no answer", sim:Count("BKP") == n + 1, sim:Count("BKP") - n)
  -- an old reading never wins over a newer one
  local old = { rights = { Rang3 = { t = 5, tabs = "22" } } }
  bert.GR:SendMessage("BANK_WIRE", "BKP", "Zul-Realm", (carl.GR.BankStock.EncodeRights(old, 0):gsub("^BKP|", "")))
  check("older rights refused", not R(bert):MayGive(2))
  for _, bad in ipairs({ "", "1|0|x", "1|9|5,21,A", "1|0|5,37,A", "1|0|99999999999,21,A", "1|1|x", "1|0|5,,A" }) do
    bert.GR:SendMessage("BANK_WIRE", "BKP", "Zul-Realm", bad)
  end
  check("broken ones refused", bert.Store().rights.A == nil and not R(bert):MayGive(2))
  -- a cheater: approves without the right
  local q = { id = "1-9", who = "Carl-Realm", item = 100, count = 5, tab = 1, t = sim:Wall(), note = "", s = "approved", by = "Bert-Realm", at = sim:Wall() }
  anna.GR:SendMessage("BANK_WIRE", "BKR", "Bert-Realm", (anna.GR.BankRequests.Encode(q, true):gsub("^BKR|", "")))
  check("approval without the right refused", (anna.Store().requests or {})["1-9"] == nil)
end

-- many members with different knowledge end up with the same rights, quietly
do
  local sim, all = Sim.New(29), {}
  for i = 1, 20 do
    all[i] = Add(sim, "M" .. i)
    local store = all[i].GR.Util.GetScopeDB()
    store.bank = all[i].GR.BankLog.Ensure({})
    store.bank.rights = { ["Rang" .. i % 6] = { t = 100 + i, tabs = i % 2 == 0 and "21" or "10" } }
  end
  for i = 1, 20 do sim:Schedule(i * 3, function() all[i].Login() end) end
  sim:Run(900)
  local same, sum = 0, all[1].GR.BankStock.RightsSum(all[1].Store())
  for _, c in ipairs(all) do if c.GR.BankStock.RightsSum(c.Store()) == sum then same = same + 1 end end
  check("same rights at all", same == 20, same)
  check("with few messages", sim:Count("BKP") < 60, sim:Count("BKP"))
  local n = sim:Count("BKP")
  sim:Run(3600)
  check("then it is quiet", sim:Count("BKP") == n)
end

-- a withdrawn request and the next one may arrive in the wrong order
do
  local sim = Sim.New(26)
  local bert, anna = Add(sim, "Bert"), Add(sim, "Anna", { rank = 1 })
  local mod, first = bert.GR:GetModule("BankRequests"), nil
  for i = 1, 10 do first = first or mod:Ask({ item = i, count = 1, tab = 1, note = "" }) sim:Run(2) end
  anna.online = false
  mod:Act(first.id, "cancel")
  sim:Run(5)
  local new = mod:Ask({ item = 99, count = 1, tab = 1, note = "" })
  sim:Run(5)
  anna.online = true
  anna.Login()
  sim:Run(300)
  check("the next request arrives", anna.Store().requests[new.id] ~= nil and anna.Store().requests[first.id].s == "canceled")
end

print("\n" .. fails .. " failures")
os.exit(fails == 0 and 0 or 1)
