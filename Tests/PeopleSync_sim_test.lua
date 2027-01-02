-- Role/main exchange between clients, and orders visible without sign-up.
-- From repo root: luajit Tests/PeopleSync_sim_test.lua
local Sim = dofile("Tests/sim.lua")
local fails = 0
local function check(name, cond, extra)
  if cond then print("OK  " .. name) else
    fails = fails + 1
    print("FAIL " .. name .. (extra ~= nil and (" (" .. tostring(extra) .. ")") or ""))
  end
end
local files = { "Core/BankStock.lua", "Modules/People.lua", "Modules/PeopleSync.lua", "Modules/WorkshopSync.lua" }
local function Add(sim, name, opts)
  opts = opts or {}
  opts.extraFiles = files
  local c = sim:AddClient(name, opts)
  c.People = c.GR:GetModule("People")
  c.Sync = c.GR:GetModule("WorkshopSync")
  return c
end
local function Ready(c) c.GR:SendMessage("GUILD_UPDATE") end

do
  local sim = Sim.New(3)
  local a = Add(sim, "Anna")
  check("set own", a.People:SetMine("TANK", ""))
  check("bad role refused", not a.People:SetMine("KING", ""))
  Ready(a)
  sim:Run(30)
  local b = Add(sim, "Bert")
  check("unknown before login sync", b.People:Get("Anna-Realm").role == "")
  Ready(b)
  sim:Run(60)
  check("late joiner learns role", b.People:Get("Anna-Realm").role == "TANK")
  check("nothing entered, nothing sent", sim:Count("ME", function(m) return m.from == "Bert" end) == 0)
  check("twink set", b.People:SetMine("HEAL", "Anna-Realm"))
  sim:Run(5)
  check("main known", a.People:Get("Bert-Realm").main == "Anna-Realm", a.People:Get("Bert-Realm").main)
  check("cannot choose a twink as main", not a.People:SetMine("TANK", "Bert-Realm"))
  check("own name means main", b.People:SetMine("HEAL", "Bert-Realm") and b.People:Mine().main == "")
  sim:Run(5)
  check("cleared", b.People:SetMine("", ""))
  sim:Run(5)
  check("clearing reaches others", a.People:Get("Bert-Realm").role == "")

  local before = sim:Count("ME", function(m) return m.from == "Anna" end)
  for _ = 1, 10 do a.GR:SendMessage("PEOPLE_WIRE", "MEQ", "Carl-Realm", "1") end
  sim:Run(40)
  check("one answer for many questions",
    sim:Count("ME", function(m) return m.from == "Anna" end) - before == 1)

  a.GR:SendMessage("PEOPLE_WIRE", "ME", "Carl-Realm", "1|KING|x|5")
  a.GR:SendMessage("PEOPLE_WIRE", "ME", "Carl-Realm", "")
  check("broken message ignored", a.People:Get("Carl-Realm").role == "")
  a.GR:SendMessage("PEOPLE_WIRE", "ME", "Carl-Realm", "1|DPS||" .. (sim:Wall() + 99999))
  check("future time refused", a.People:Get("Carl-Realm").role == "")

  local again = sim:Reload(a)
  again.People = again.GR:GetModule("People")
  check("saved over reload", again.People:Mine().role == "TANK")
end

do
  local sim = Sim.New(4)
  local a = Add(sim, "Anna", { guildClubId = "1" })
  local x = Add(sim, "Xaver", { guildClubId = "2" })
  a.People:SetMine("TANK", "")
  Ready(a) Ready(x)
  sim:Run(40)
  check("other guild receives nothing", x.People:Get("Anna-Realm").role == "")
end

do
  local sim = Sim.New(5)
  local a = Add(sim, "Anna")
  a.GR.db.privacy.shareWorkshop = true
  a.Sync:Publish({ kind = "help", title = "Tränke", targetQty = 10, itemId = 100,
    items = { { itemId = 100, targetQty = 10 } }, deliveryMethod = "mail" })
  sim:Run(5)
  local b = Add(sim, "Bert")
  Ready(b)
  sim:Run(100)
  local n = 0
  for _ in pairs(b.Sync:GetBag().entries) do n = n + 1 end
  check("orders visible without sign-up", n == 1, n)
  local id = next(b.Sync:GetBag().entries)
  check("pledge still needs consent", b.Sync:ProposePledge(id, 5) == nil)
  -- A creator who stopped sharing books nothing behind the helpers' backs.
  b.GR.db.privacy.shareWorkshop = true
  a.GR.db.privacy.shareWorkshop = false
  local rev = a.Sync:GetBag().entries[id].revision
  b.Sync:ProposePledge(id, 5)
  sim:Run(5)
  check("silent creator books nothing", a.Sync:GetBag().entries[id].revision == rev)
  b.GR.db.privacy.shareWorkshop = false
  local mark = #sim.bus
  b.Sync:ReplyCatchup(40)
  sim:Run(5)
  local leaked = 0
  for i = mark + 1, #sim.bus do if sim.bus[i].from == "Bert" then leaked = leaked + 1 end end
  check("watcher answers nothing", leaked == 0)
end

-- officers fill in role and main of others
do
  local sim = Sim.New(6)
  -- rank 1 = officer, 4 = member; Mona never uses the addon
  local ranks = { { "Chef", 1 }, { "Offi", 1 }, { "Anna", 4 }, { "Bert", 4 }, { "Mona", 4 }, { "Twink", 4 } }
  local function Member(name)
    local own = 4
    for _, r in ipairs(ranks) do if r[1] == name then own = r[2] end end
    local c = Add(sim, name, { env = {
      GetNumGuildMembers = function() return #ranks end,
      GetGuildRosterInfo = function(i) return ranks[i][1] .. "-Realm", "Rang", ranks[i][2], 60, "", "", "", "", true, 0, "MAGE" end,
      GetGuildInfo = function() return "Angry Murlocs", "Rang", own end,
      C_GuildInfo = { GuildControlGetRankFlags = function(order) local o = order <= 2 return { true, true, o, o } end },
    } })
    c.GR.GuildRoster.Refresh()
    return c
  end
  local function Role(c, name) local r = c.People:Get(name .. "-Realm") return r.role .. "/" .. r.role2 end
  local chef, anna = Member("Chef"), Member("Anna")
  Ready(chef) Ready(anna)
  sim:Run(60)
  check("member may not enter others", not anna.People:SetFor("Mona-Realm", "DPS", "", "TANK"))
  check("officer may", chef.People:SetFor("Mona-Realm", "DPS", "", "TANK") and chef.People:SetFor("Twink-Realm", "", "Mona-Realm", ""))
  check("nobody outside the guild", not chef.People:SetFor("Fremd-Realm", "DPS", "", ""))
  check("a twink cannot be a main", not chef.People:SetFor("Anna-Realm", "", "Twink-Realm", ""))
  sim:Run(10)
  check("others see it", Role(anna, "Mona") == "DPS/TANK" and anna.People:Get("Twink-Realm").main == "Mona-Realm")
  check("with the officer's name", anna.People:Get("Mona-Realm").roleBy:find("Chef") ~= nil)

  chef.online = false
  local bert = Member("Bert")
  Ready(bert)
  sim:Run(120)
  check("arrives while the officer is away", Role(bert, "Mona") == "DPS/TANK", Role(bert, "Mona"))

  -- the officer works on alone, the others learn it at the officer's next login
  anna.online, bert.online, chef.online = false, false, true
  sim:Run(120)
  chef.People:SetFor("Mona-Realm", "HEAL", "", "")
  sim:Run(60)
  anna.online, bert.online = true, true
  chef = sim:Reload(chef)
  chef.People = chef.GR:GetModule("People")
  chef.GR.GuildRoster.Refresh()
  Ready(chef)
  sim:Run(200)
  check("newer entry reaches those who missed it", Role(anna, "Mona") == "HEAL/" and Role(bert, "Mona") == "HEAL/", Role(anna, "Mona"))

  -- forged or broken entries
  local t = sim:Wall()
  anna.GR:SendMessage("PEOPLE_SET_WIRE", "MEO", "Bert-Realm", "1|Mona-Realm,TANK,,,Bert-Realm," .. t)
  anna.GR:SendMessage("PEOPLE_SET_WIRE", "MEO", "Chef-Realm", "1|Mona-Realm,TANK,,,Chef-Realm," .. (t + 99999))
  anna.GR:SendMessage("PEOPLE_SET_WIRE", "MEO", "Chef-Realm", "1|Fremd-Realm,TANK,,,Chef-Realm," .. t)
  check("entries by members, from the future or about strangers refused", Role(anna, "Mona") == "HEAL/" and Role(anna, "Fremd") == "/")

  check("own entry wins over the officer", anna.People:SetMine("DPS", "", "HEAL") and chef.People:SetFor("Anna-Realm", "TANK", "", ""))
  sim:Run(10)
  check("everywhere", Role(chef, "Anna") == "DPS/HEAL" and Role(bert, "Anna") == "DPS/HEAL")
  local before = #sim.bus
  Ready(Member("Offi"))
  sim:Run(200)
  local after = #sim.bus
  Ready(sim:Reload(bert))
  sim:Run(200)
  local entries = 0
  for i = after + 1, #sim.bus do if (sim.bus[i].msg or sim.bus[i].payload or ""):find("MEO") then entries = entries + 1 end end
  check("nothing new: no entries on the channel", entries == 0, entries)
  check("newcomer gets them from one member only", after - before < 25, after - before)
end
print(fails .. " failures")
os.exit(fails == 0 and 0 or 1)
