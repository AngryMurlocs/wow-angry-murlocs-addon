-- What the 2.0 workshop pages ask and do, between simulated clients.
-- From repo root: luajit Tests/WorkshopData_test.lua
local Sim = dofile("Tests/sim.lua")
local fails = 0
local function check(name, cond, extra)
  if cond then print("OK  " .. name) else
    fails = fails + 1
    print("FAIL " .. name .. (extra ~= nil and (" (" .. tostring(extra) .. ")") or ""))
  end
end

local FILES = { "Core/BankLog.lua", "Core/BankStock.lua", "Core/BankRequests.lua", "Modules/BankRights.lua", "Modules/BankRead.lua", "Modules/People.lua", "Modules/Feed.lua", "Modules/Professions.lua",
  "Modules/ProfRecipes.lua", "Modules/Wanted.lua", "Modules/WorkshopSync.lua", "UI/Data.lua", "UI/DataWorkshop.lua", "UI/DataBank.lua" }
local NAMES = { [100] = "Große Manatränke", [101] = "Runenstoffverbände", [102] = "Überzogene Klinge", [200] = "Traumblatt" }
local GUILD = { { "Anna-Realm", 0 }, { "Mira-Realm", 1 }, { "Grimm-Realm", 3 } }

local function Client(sim, name, share)
  local c = sim:AddClient(name, { extraFiles = FILES, env = {
    GetNumGuildMembers = function() return #GUILD end,
    GetGuildRosterInfo = function(i)
      return GUILD[i][1], "Rang", GUILD[i][2], 60, "Magier", "Orgrimmar", "", "", true, 0, "MAGE"
    end,
    C_Item = { GetItemNameByID = function(id) return NAMES[id] end, GetItemIconByID = function(id) return id end,
      GetItemMaxStackSizeByID = function(id) return id == 102 and 1 or 20 end },
    GetItemCount = function() return 1 end,
  } })
  c.GR.GuildRoster.Refresh()
  c.GR.db.privacy.shareWorkshop = share ~= false
  c.D = c.GR.Data
  return c
end
local function Recipes(c, owner, prof, ids)
  local store = c.GR.Util.GetScopeDB().prof.cache
  store[owner] = store[owner] or { time = 1, list = {}, recipes = {} }
  table.insert(store[owner].list, { key = prof, name = prof, skill = 300 })
  store[owner].recipes[prof] = { ids = ids, complete = true, rev = 1, scanAt = 1 }
  c.GR:GetModule("ProfRecipes").InvalidateGuildRecipeIndex()
  c.GR:SendMessage("PROF_RECIPES_CHANGED", owner, prof)
end
local function Meta(c, id, info)
  c.GR:GetModule("ProfRecipes").StoreMeta(id, info)
  c.GR:SendMessage("PROF_RECIPE_META_CHANGED")
end

-- late members get the note, turned down promises are told, officers and namesakes
do
  GUILD[4], GUILD[5], GUILD[6] = { "Tarka Eins-Realm", 3 }, { "Tarka Zwei-Realm", 3 }, { "Spät-Realm", 3 }
  local sim = Sim.New(21)
  local anna, mira, grimm = Client(sim, "Anna"), Client(sim, "Mira"), Client(sim, "Grimm")
  local t1, t2 = Client(sim, "Tarka Eins"), Client(sim, "Tarka Zwei")
  sim:Run(60)
  local id = anna.D.Publish({ kind = "item", note = "Kräuter habe ich", lines = { { itemId = 100, qty = 30, name = "x" } } })
  sim:Run(20)
  mira.D.Chat(id, "Mache ich")
  sim:Run(20)
  local late = Client(sim, "Spät")
  sim:Run(120)
  late.GR:GetModule("WorkshopSync"):RequestCatchup(true)
  sim:Run(120)
  local j = late.D.Job(id)
  check("late member has the note", j and j.chat[1] and j.chat[1].text == "Kräuter habe ich", j and #j.chat)
  check("nobody has it twice", #mira.D.Job(id).chat == 2 and #anna.D.Job(id).chat == 2, #mira.D.Job(id).chat)

  local before = #mira.prints + #grimm.prints
  mira.D.Pledge(id, 100, 5)
  grimm.D.Pledge(id, 100, 5)
  sim:Run(30)
  check("one promise came too late and is told once", #mira.prints + #grimm.prints == before + 1, #mira.prints + #grimm.prints - before)
  check("amounts agree", anna.D.Job(id).items[1].have == 5 and mira.D.Job(id).items[1].have == 5 and grimm.D.Job(id).items[1].have == 5)

  local general = anna.D.Publish({ kind = "ench", title = "Waffe" })
  sim:Run(20)
  mira.D.Join(general)
  grimm.D.Join(general)
  sim:Run(30)
  check("turned down helper is not shown as joined",
    (mira.D.Job(general).joined and 1 or 0) + (grimm.D.Job(general).joined and 1 or 0) == #anna.D.Job(general).helpers,
    #anna.D.Job(general).helpers)

  local own = t1.D.Publish({ kind = "item", lines = { { itemId = 100, qty = 3, name = "x" } } })
  sim:Run(20)
  check("same first name is not the creator", t1.D.Job(own).own and not t2.D.Job(own).own)
  check("no standing order for members", mira.D.FormProblem({ kind = "standing", title = "Kräuter" }) == "V2_NEW_LEADER_ONLY")
  mira.GR.Util.IsGuildOfficer = function() return true end
  check("officers may post standing orders", mira.D.FormProblem({ kind = "standing", title = "Kräuter" }) == nil)
  check("but no raid orders", mira.D.FormProblem({ kind = "raid", title = "MC", lines = {} }) == "V2_NEW_LEADER_ONLY")
  GUILD[4], GUILD[5], GUILD[6] = nil, nil, nil
end

-- one order from start to end
do
  local sim = Sim.New(3)
  local anna, mira, grimm = Client(sim, "Anna"), Client(sim, "Mira"), Client(sim, "Grimm", false)
  sim:Run(60)
  local id, sent = anna.D.Publish({ kind = "item", method = "guildbank", tab = 2, note = "  Bitte bis Freitag ",
    lines = { { itemId = 100, qty = 30, name = NAMES[100] } } })
  check("published", type(id) == "string" and sent == true, sent)
  sim:Run(20)
  local j = mira.D.Job(id)
  check("arrives", j and j.title == NAMES[100] and j.items[1].need == 30 and not j.own)
  check("note arrives as message", j.chat[1] and j.chat[1].text == "Bitte bis Freitag", j.chat[1] and j.chat[1].text)
  check("bank tab arrives", j.where:find("2", 1, true) ~= nil, j.where)
  check("watcher sees it too", grimm.D.Job(id) ~= nil)
  check("watcher cannot promise", grimm.D.Pledge(id, 100, 5) == false)
  check("button offers one stack", mira.D.Jobs()[1].offer == 20)
  check("unread", mira.D.UnreadJobs() == 1)
  mira.D.MarkRead(id)
  check("read", mira.D.UnreadJobs() == 0)

  check("promise", mira.D.Pledge(id, 100, 20))
  check("waits for creator", mira.D.Job(id).pending)
  sim:Run(20)
  j = mira.D.Job(id)
  check("creator answered", not j.pending and j.items[1].mine == 20 and j.items[1].toSend == 20)
  check("too much is refused", mira.D.Pledge(id, 100, 31) == false and mira.D.Job(id).items[1].mine == 20)
  check("change amount", mira.D.Pledge(id, 100, 15))
  sim:Run(20)
  check("changed at creator", anna.D.Job(id).items[1].have == 15, anna.D.Job(id).items[1].have)
  check("deliver part", mira.D.Deliver(id, 100, 10))
  sim:Run(20)
  j = anna.D.Job(id)
  check("creator sees helper by full name", j.helpers[1].display == "Mira" and j.helpers[1].waiting == 10, j.helpers[1].waiting)
  check("rest still to send", mira.D.Job(id).items[1].toSend == 5 and mira.D.Job(id).items[1].floor == 10)
  check("confirm arrival", anna.D.ConfirmArrival(id, j.helpers[1].key))
  check("nothing left to confirm", anna.D.ConfirmArrival(id, j.helpers[1].key) == false)
  sim:Run(20)
  check("helper sees arrival", mira.D.Job(id).items[1].arrived == 10)
  check("watcher sees arrival", grimm.D.Job(id).items[1].done == 10)
  local ok, kept = mira.D.Withdraw(id, 100)
  check("withdraw keeps what arrived", ok and kept and mira.D.Job(id).items[1].mine == 10, mira.D.Job(id).items[1].mine)
  sim:Run(20)
  check("withdraw at creator", anna.D.Job(id).items[1].have == 10, anna.D.Job(id).items[1].have)
  check("chat", mira.D.Chat(id, "Rest kommt morgen") and not mira.D.Chat(id, "   "))
  sim:Run(20)
  check("chat arrives", anna.D.Job(id).chat[2].text == "Rest kommt morgen" and anna.D.Job(id).chat[2].who == "Mira")
  check("only creator closes", mira.D.CloseJob(id) == false)
  check("close", anna.D.CloseJob(id))
  sim:Run(20)
  check("moves to done", #mira.D.Jobs() == 0 and mira.D.Jobs({ filter = "done" })[1].id == id)
  check("closed job has no button", mira.D.Jobs({ filter = "done" })[1].offer == nil and not mira.D.Job(id).open)
end

-- several items, enchantments, gifts, leader rights, mail
do
  local sim = Sim.New(4)
  local anna, mira = Client(sim, "Anna"), Client(sim, "Mira")
  sim:Run(60)
  local two = mira.D.Publish({ kind = "item", method = "mail", lines = { { itemId = 100, qty = 5, name = NAMES[100] },
    { itemId = 102, qty = 2, name = NAMES[102] } } })
  sim:Run(20)
  local j = anna.D.Job(two)
  check("two items", #j.items == 2 and j.title == "5 × Große Manatränke, 2 × Überzogene Klinge", j.title)
  check("several items need the detail view", anna.D.Jobs()[1].offer == nil and anna.D.Jobs()[1].need == 7)
  check("promise second item", anna.D.Pledge(two, 102, 1))
  sim:Run(20)
  check("counted for the right item", mira.D.Job(two).items[2].have == 1 and mira.D.Job(two).items[1].have == 0)
  check("deliver by mail", anna.D.Deliver(two, 102, 1))
  sim:Run(20)
  check("confirm mail", mira.D.ConfirmArrival(two, mira.D.Job(two).helpers[1].key))
  sim:Run(20)
  check("arrived at helper", anna.D.Job(two).items[2].arrived == 1)

  local due = sim:Wall() + 86400
  local ench = mira.D.Publish({ kind = "ench", title = "Waffe: Kreuzfahrer", recipeId = 900, dueAt = due })
  sim:Run(20)
  j = anna.D.Job(ench)
  check("enchantment", j.title == "Waffe: Kreuzfahrer" and #j.items == 0 and j.due ~= nil and not j.late and j.where == nil)
  check("join", anna.D.Join(ench))
  sim:Run(20)
  check("joined", anna.D.Job(ench).joined and not anna.D.Job(ench).pending and #mira.D.Job(ench).helpers == 1)
  check("leave", (anna.D.Withdraw(ench)))
  sim:Run(20)
  check("left", #mira.D.Job(ench).helpers == 0 and not anna.D.Job(ench).joined)

  check("leader", anna.D.IsLeader() and not mira.D.IsLeader())
  check("raid order only for the leader", select(2, mira.D.Publish({ kind = "raid", title = "MC", lines = {} })) == "V2_NEW_LEADER_ONLY")
  check("raid mark only for the leader", mira.D.SetRaid(two, true) == false)
  check("raid mark", anna.D.SetRaid(two, true))
  sim:Run(20)
  check("raid mark arrives", mira.D.Job(two).raid)
  check("strangers cannot remove", (function()
    local own = anna.D.Publish({ kind = "standing", title = "Kräuter sammeln" })
    sim:Run(20)
    return own and mira.D.Job(own) and mira.D.RemoveJob(own) == false
  end)())
  check("leader removes", anna.D.RemoveJob(ench))
  sim:Run(20)
  check("gone everywhere", mira.D.Job(ench) == nil and mira.D.Pledge(ench, nil, 1) == false and not mira.D.Chat(ench, "x"))
  local raid = anna.D.Publish({ kind = "raid", title = "Feuerschutz", lines = { { itemId = 100, qty = 3, name = NAMES[100] } } })
  sim:Run(20)
  check("raid order first, with its own title", mira.D.Jobs()[1].id == raid and mira.D.Jobs()[1].title == "Feuerschutz")
  local gift = mira.D.Publish({ kind = "give", lines = { { itemId = 101, qty = 4, name = NAMES[101] } } })
  sim:Run(20)
  check("gift", anna.D.Job(gift).give and anna.D.Pledge(gift, 101, 2))

  -- what is missing in a form
  local P = anna.D.FormProblem
  check("needs item", P({ kind = "item", lines = {} }) == "V2_NEW_NEED_ITEM" and P({ kind = "item", lines = { { qty = 3, name = "x" } } }) == "V2_NEW_NEED_ITEM")
  check("needs amount", P({ kind = "item", lines = { { itemId = 100, qty = 0, name = "x" } } }) == "V2_NEW_NEED_QTY")
  check("too much", P({ kind = "item", lines = { { itemId = 1, qty = 1000000, name = "x" }, { itemId = 1, qty = 5, name = "x" } } }) == "V2_NEW_TOO_MUCH")
  check("needs enchantment", P({ kind = "ench", title = " " }) == "V2_NEW_NEED_ENCHANT")
  check("needs title", P({ kind = "standing", title = "" }) == "V2_NEW_NEED_TITLE")
  local long = anna.D.Publish({ kind = "standing", title = ("ü"):rep(70) })
  local title = anna.D.Job(long).title
  check("long title is cut between letters", #title <= 80 and #title % 2 == 0 and title:byte(-2) == 0xC3)
  anna.D.Chat(long, ("ä"):rep(150))
  local text = anna.D.Job(long).chat[1].text
  check("long message is cut between letters", #text <= 200 and text:byte(-2) == 0xC3, #text)
end

-- first names shared by two members stay neutral
do
  local sim = Sim.New(5)
  local anna = Client(sim, "Anna")
  GUILD[4], GUILD[5] = { "Tarka Eins-Realm", 3 }, { "Tarka Zwei-Realm", 3 }
  anna.GR.GuildRoster.Refresh()
  local id = anna.D.Publish({ kind = "item", lines = { { itemId = 100, qty = 3, name = "x" } } })
  anna.GR.WorkshopLogic.ApplyAction(anna.GR:GetModule("WorkshopSync"):GetBag(),
    { op = "confirm_pledge", id = id, memberKey = "Tarka Eins-Realm", pledged = 1, itemId = 100 }, "Anna-Realm", nil, sim:Wall())
  check("ambiguous helper", anna.D.Job(id).helpers[1].display == "Tarka", anna.D.Job(id).helpers[1].display)
  GUILD[4], GUILD[5] = nil, nil
end

-- recipes, picking items, search
do
  local sim = Sim.New(6)
  local anna = Client(sim, "Anna")
  local D = anna.D
  check("no recipes", #D.RecipeRows() == 0 and #D.RecipeProfs() == 0 and #D.Pick("item", "mana") == 0)
  Recipes(anna, "Mira-Realm", "alch", { 900, 901 })
  Recipes(anna, "Grimm-Realm", "alch", { 900 })
  Recipes(anna, "Grimm-Realm", "ench", { 903 })
  Recipes(anna, "Weg-Realm", "bs", { 902 })
  Meta(anna, 900, { name = "Große Manatränke", outputItemID = 100, categoryId = 7, categoryName = "Tränke",
    reagents = { { itemID = 200, qty = 3, name = "Traumblatt" } }, reagentsResolved = true })
  Meta(anna, 902, { name = "Überzogene Klinge", outputItemID = 102 })
  Meta(anna, 903, { name = "Waffe: Kreuzfahrer", isEnchant = true })
  local rows, n = D.RecipeRows()
  check("all: closed headings", n == 4 and #rows == 3 and rows[1].head ~= nil and not rows[1].open, #rows)
  rows = D.RecipeRows({ prof = "alch" })
  check("profession: open categories", #rows == 4 and rows[1].head == "Tränke" and rows[2].recipeId == 900, #rows)
  check("heading folds up", #D.RecipeRows({ prof = "alch", toggled = { [rows[1].key] = true } }) == 3)
  check("unknown recipe has a name", rows[4].name:find("901") ~= nil, rows[4].name)
  rows, n = D.RecipeRows({ text = "GROSSE mana" })
  check("search ignores case and sharp s", n == 1 and rows[2].recipeId == 900, n)
  check("search ignores umlauts", select(2, D.RecipeRows({ text = "überz" })) == 1 and select(2, D.RecipeRows({ text = "Überz" })) == 1)
  check("crafters", #D.Crafters(D.Recipe(900)) == 2 and D.Crafters(D.Recipe(900))[1].online)
  check("who left the guild is not offered", #D.Crafters(D.Recipe(902)) == 0)
  local mats = D.Materials(D.Recipe(900))
  check("materials", mats and mats[1].name == "Traumblatt" and mats[1].need == 3 and mats[1].have == 1)
  check("materials unknown", D.Materials(D.Recipe(901)) == nil)
  check("who crafts", #D.Crafting() == 2 and #D.Crafting("ench") == 1)

  check("pick what can be made first", D.Pick("item", "mana")[1].itemId == 100)
  check("pick material", D.Pick("item", "traum")[1].itemId == 200)
  check("pick by link", D.Pick("item", "|cffffffff|Hitem:101::::|h[x]|h|r")[1].itemId == 101)
  check("pick enchantment", D.Pick("ench", "kreuz")[1].recipeId == 903 and #D.Pick("item", "kreuz") == 0)

  local scope = anna.GR.Util.GetScopeDB()
  scope.bank = anna.GR.BankLog.Ensure(scope.bank or {})
  local now = sim:Wall()
  anna.GR.BankLog.Add(scope.bank, { t = now - 60, tab = 1, kind = "deposit", who = "Mira", item = 100, name = "[Große Manatränke]", count = 5 })
  anna.GR.BankLog.Add(scope.bank, { t = now - 30, tab = 1, kind = "withdraw", who = "Geheimer", item = 100, name = "[Große Manatränke]", count = 5 })
  D.Publish({ kind = "item", lines = { { itemId = 100, qty = 3, name = NAMES[100] } } })
  local function Kinds(text)
    local out = {}
    for _, h in ipairs(D.Search(text)) do out[#out + 1] = h.page .. (h.arg.view and ":" .. h.arg.view or "") end
    return table.concat(out, " ")
  end
  anna.env.IsGuildLeader = function() return false end
  check("tab not visible: no bank hit", Kinds("manatr") == "workshop:job workshop:recipes", Kinds("manatr"))
  scope.bank.rights = { Rang = { t = now, tabs = "10" } }
  anna.GR.BankStock.Put(scope.bank, 1, anna.GR.BankStock.Record(now, { [100] = 7 }))
  anna.GR.BankStock.Put(scope.bank, 2, anna.GR.BankStock.Record(now, { [100] = 9 }))
  anna.env.IsGuildLeader = function() return true end
  check("guild master sees every tab", Kinds("manatr") == "workshop:job workshop:recipes bank:stock bank:stock bank bank", Kinds("manatr"))
  anna.env.IsGuildLeader = function() return false end
  check("visible tab: contents and log", Kinds("manatr") == "workshop:job workshop:recipes bank:stock bank bank", Kinds("manatr"))
  check("search member", Kinds("grim") == "profile", Kinds("grim"))
  scope.wanted["Edwin-Fremd"] = { origins = {}, lastUpdate = now }
  check("search wanted", Kinds("edwi") == "wanted", Kinds("edwi"))
  check("one letter is not enough", #D.Search("m") == 0 and #D.Search("  ") == 0)
  check("patterns are plain text", #D.Search("%a+(") == 0)
end

-- a lot of everything
do
  local sim = Sim.New(7)
  local anna = Client(sim, "Anna")
  local ids = {}
  for i = 1, 3000 do ids[i] = 5000 + i end
  Recipes(anna, "Mira-Realm", "alch", ids)
  for i = 1, 3000 do anna.GR:GetModule("ProfRecipes").StoreMeta(5000 + i, { name = "Rezept Nummer " .. i, outputItemID = 7000 + i }) end
  anna.GR:SendMessage("PROF_RECIPE_META_CHANGED")
  for i = 1, 150 do anna.D.Publish({ kind = "item", lines = { { itemId = 7000 + i, qty = 3, name = "N" .. i } } }) end
  local t0 = os.clock()
  anna.D.Search("nummer 29") anna.D.RecipeRows({ text = "nummer" }) anna.D.Jobs({ prof = "alch" })
  check("first search fast", os.clock() - t0 < 0.3, os.clock() - t0)
  t0 = os.clock()
  for _ = 1, 10 do anna.D.Search("nummer 29") end
  check("typing stays fast", (os.clock() - t0) / 10 < 0.05, (os.clock() - t0) / 10)
  check("hits are limited", #anna.D.Search("nummer") <= 80)
end

print(fails .. " failures")
os.exit(fails == 0 and 0 or 1)
