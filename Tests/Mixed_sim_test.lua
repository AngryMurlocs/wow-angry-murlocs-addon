-- One guild, two versions: two members with this version and one with the real 1.0.8,
-- whose files come from the tag. Then the way back: 1.0.8 starts with data of this version.
-- From repo root: luajit Tests/Mixed_sim_test.lua
local Sim = dofile("Tests/sim.lua")
local OLD = "v1.0.8"
local fails = 0
local function check(name, cond, extra)
  if cond then print("OK  " .. name) else
    fails = fails + 1
    print("FAIL " .. name .. (extra ~= nil and (" (" .. tostring(extra) .. ")") or ""))
  end
end

local sources = {}
local function ReadOld(path)
  if sources[path] == nil then
    local p = io.popen("git show " .. OLD .. ":" .. path .. " 2>&1", "r")
    local s = p:read("*a")
    p:close()
    sources[path] = not s:match("^fatal:") and s or false
  end
  return sources[path] or nil
end
if not ReadOld("Core/Comm.lua") then
  print("skipped: tag " .. OLD .. " is not in this checkout")
  print("0 failures")
  os.exit(0)
end

local SHARED = { "Modules/Positions.lua", "Modules/Professions.lua", "Modules/ProfRecipes.lua", "Modules/Death.lua",
  "Modules/Wanted.lua", "Modules/WantedSync.lua", "Modules/LevelUp.lua", "Modules/WorkshopSync.lua" }
local NEW = { "Core/BankLog.lua", "Core/BankShare.lua", "Core/BankStock.lua", "Core/BankRequests.lua", unpack(SHARED) }
for _, f in ipairs({ "Modules/People.lua", "Modules/Feed.lua", "Modules/BankRights.lua", "Modules/BankRead.lua", "Modules/BankSync.lua", "Modules/BankRequests.lua" }) do NEW[#NEW + 1] = f end

local function Add(sim, name, old, db)
  local errors, events = {}, {}
  local c = sim:AddClient(name, { db = db, read = old and ReadOld or nil, extraFiles = old and SHARED or NEW, env = {
    UnitAffectingCombat = function() return false end, IsInInstance = function() return false, "none" end,
    UnitIsDeadOrGhost = function() return false end, UnitLevel = function() return 60 end, UnitExists = function() return false end,
    InCombatLockdown = function() return false end,
    geterrorhandler = function() return function(e) errors[#errors + 1] = e end end,
    C_Map = { GetBestMapForUnit = function() return 1413 end,
      GetPlayerMapPosition = function() return { GetXY = function() return 0.25, 0.75 end } end,
      GetMapInfo = function() return { name = "Brachland", mapType = 3 } end },
  } })
  c.errors, c.toasts, c.seen = errors, {}, {}
  c.GR.ToastQueue.Enqueue = function(item) c.toasts[#c.toasts + 1] = item return true end
  for _, m in ipairs({ "POS_UPDATE", "LVL_UPDATE", "DEATH_UPDATE", "WANTED_SIGHTING" }) do
    c.GR:RegisterMessage(m, function(_, who, data) c.seen[m .. ":" .. tostring(who)] = data or true end)
  end
  function c:Mod(n) return self.GR:GetModule(n) end
  return c
end
local function Clean(c)
  if c.errors[1] then return false, c.errors[1] end
  for _, t in ipairs(c.prints) do if t:lower():find("error", 1, true) then return false, t end end
  return true
end

local sim = Sim.New(11)
local anna, bert, olga = Add(sim, "Anna"), Add(sim, "Bert"), Add(sim, "Olga", true)
check("really the old version", olga.GR.People == nil and anna.GR.People ~= nil)
local all = { anna, bert, olga }
for _, c in ipairs(all) do
  c.GR.db.privacy.shareWorkshop = true
  c.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  c.GR:SendMessage("GUILD_UPDATE")
end
sim:Run(40)

-- every member does something, both others must know it
for _, me in ipairs(all) do
  local who = me.name .. " -> "
  local key = me.name .. "-Realm"
  me:Mod("Positions"):Broadcast(true)
  me.GR.Comm:Send("LVL|42", "ctrl", "lvl")
  me:Mod("Wanted"):RecordOwnDeath("Feind" .. me.name .. "-Realm", "Brachland")
  me:Mod("ProfRecipes"):ApplyLocalScan("alch", { 2329, 2330, 3170 }, true, {})
  local order = assert(me:Mod("WorkshopSync"):Publish({ kind = "help", title = "40 potions", targetQty = 40, itemId = 118, deliveryMethod = "mail" }))
  me.order = order
  sim:Run(40)
  for _, c in ipairs(all) do
    if c ~= me then
      local to = who .. c.name .. ": "
      local p = c.seen["POS_UPDATE:" .. key]
      check(to .. "position", p and p.mapId == 1413 and math.abs(p.x - 0.25) < 0.001)
      check(to .. "level", tonumber(c.seen["LVL_UPDATE:" .. key]) == 42, c.seen["LVL_UPDATE:" .. key])
      check(to .. "wanted", Sim.Level(c, "Feind" .. me.name .. "-Realm") == 1)
      local r = c:Mod("ProfRecipes").GetEntry(key, "alch")
      check(to .. "recipes", r and r.complete and r.ids and #r.ids == 3)
      check(to .. "order", c:Mod("WorkshopSync"):GetBag().entries[order.id] ~= nil)
    end
  end
end

-- promises in both directions
local function Sum(c, id)
  local n = 0
  for _, a in pairs(c:Mod("WorkshopSync"):GetBag().entries[id].assignees or {}) do
    if not a.pending then n = n + (tonumber(a.pledged) or 0) end
  end
  return n
end
local function Delivered(c, id) return c.GR.WorkshopLogic.SumConfirmed(c:Mod("WorkshopSync"):GetBag().entries[id]) end
for _, t in ipairs({ { anna, olga, 10 }, { olga, anna, 15 }, { bert, anna, 5 } }) do
  local owner, helper, n = unpack(t)
  check(helper.name .. " promises " .. owner.name, helper:Mod("WorkshopSync"):ProposePledge(owner.order.id, n))
  sim:Run(20)
  for _, c in ipairs(all) do check("  known to " .. c.name, Sum(c, owner.order.id) == n, Sum(c, owner.order.id)) end
end
-- sent and confirmed, old to new and new to old
for _, t in ipairs({ { olga, anna, 15 }, { bert, anna, 5 } }) do
  local owner, helper, n = unpack(t)
  local d, err = helper:Mod("WorkshopSync"):Ship(owner.order.id, n)
  check(helper.name .. " sends to " .. owner.name, d, err)
  sim:Run(20)
  local ok, why = owner:Mod("WorkshopSync"):CreditDelivery(d and (d.id or d.deliveryId), n)
  check(owner.name .. " confirms", ok, why)
  sim:Run(20)
  for _, c in ipairs(all) do check("  delivered for " .. c.name, Delivered(c, owner.order.id) == n, Delivered(c, owner.order.id)) end
end
check("taking a promise back", olga:Mod("WorkshopSync"):Withdraw(anna.order.id))
sim:Run(20)
for _, c in ipairs(all) do check("  known to " .. c.name, Sum(c, anna.order.id) == 0, Sum(c, anna.order.id)) end
anna:Mod("WorkshopSync"):Close(anna.order.id, "closed")
olga:Mod("WorkshopSync"):Close(olga.order.id, "closed")
sim:Run(20)
for _, c in ipairs(all) do
  local e = c:Mod("WorkshopSync"):GetBag().entries
  check("finished for " .. c.name, e[anna.order.id].status == "closed" and e[olga.order.id].status == "closed")
end

-- what only the new version knows
anna:Mod("People"):SetMine("TANK", "")
anna.GR:SendMessage("BANK_READ", { { t = sim:Wall() - 3600, kind = "deposit", who = "Anna", item = 118, name = "Trank", count = 5, tab = 1 } })
sim:Run(40)
check("new version learns the role", bert:Mod("People"):Get("Anna-Realm").role == "TANK")

-- sightings and a late login of each version
anna:Mod("Wanted"):ApplySighting("FeindAnna-Realm", "Brachland", "Anna-Realm", sim:Wall())
anna.GR.Comm:Send("SIGHT|FeindAnna-Realm|Brachland|" .. sim:Wall(), "kill", "sight")
sim:Run(5)
local newcomers = {}
for _, late in ipairs({ Add(sim, "Nina"), Add(sim, "Otto", true) }) do
  late.GR.db.privacy.shareWorkshop = true
  late.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  late.GR:SendMessage("GUILD_UPDATE")
  late:Mod("Wanted"):RequestSync("full")
  late:Mod("WorkshopSync"):RequestCatchup(true)
  sim:Run(90)
  for _, c in ipairs(all) do
    check(late.name .. " catches up on wanted of " .. c.name, Sim.Level(late, "Feind" .. c.name .. "-Realm") == 1)
  end
  check(late.name .. " catches up on orders", late:Mod("WorkshopSync"):GetBag().entries[bert.order.id] ~= nil)
  late.order = nil
  newcomers[#newcomers + 1] = late
end
for _, c in ipairs(newcomers) do all[#all + 1] = c end
for _, c in ipairs(all) do check("no errors at " .. c.name, Clean(c)) end

-- back to 1.0.8 with the data of this version, and forward again
local function Snapshot(c)
  return { Sim.Level(c, "FeindAnna-Realm"), Sim.Level(c, "FeindOlga-Realm"), Sum(c, bert.order.id) }
end
local before = Snapshot(anna)
local db = Sim.DeepCopy(anna.GR.db)
anna.online = false
local solo = Sim.New(5)
local back = Add(solo, "Anna", true, db)
back.GR:SendMessage("GUILD_UPDATE")
solo:Run(60)
local now = Snapshot(back)
check("1.0.8 works with the new data", Clean(back) and now[1] == before[1] and now[2] == before[2] and now[3] == before[3])
local again = Add(Sim.New(6), "Anna", false, Sim.DeepCopy(back.GR.db))
again.GR:SendMessage("GUILD_UPDATE")
check("role survives the way back", again:Mod("People"):Mine().role == "TANK")

print(fails .. " failures")
os.exit(fails == 0 and 0 or 1)
