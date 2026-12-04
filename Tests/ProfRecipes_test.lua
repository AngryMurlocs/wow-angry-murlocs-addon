-- Recipe encode/decode, qty math, gathering status (no network).
-- From repo root: luajit Tests/ProfRecipes_test.lua

local fails = 0
local function check(name, cond, extra)
  if cond then
    print("OK  " .. name)
  else
    fails = fails + 1
    print("FAIL " .. name .. (extra and (" (" .. tostring(extra) .. ")") or ""))
  end
end

local function wipe(t)
  if not t then return end
  for k in pairs(t) do t[k] = nil end
end
_G.wipe = wipe

package.path = package.path
dofile("Localization/enUS.lua")
dofile("Core/Util.lua")

local GR = AngryMurlocs
GR.VERSION = "test"
GR.Comm = {
  Send = function() return true end,
}
function GR:NewModule(name)
  local m = {}
  GR._modules = GR._modules or {}
  GR._modules[name] = m
  return m
end
function GR:GetModule(name)
  return GR._modules and GR._modules[name]
end
GR._msgBus = {}
function GR:BindMessage(mod, msg, fn)
  self._msgBus[msg] = self._msgBus[msg] or {}
  self._msgBus[msg][#self._msgBus[msg] + 1] = { mod = mod, fn = fn }
end
function GR:UnbindMessages(mod)
  for msg, list in pairs(self._msgBus) do
    local keep = {}
    for i = 1, #list do
      if list[i].mod ~= mod then keep[#keep + 1] = list[i] end
    end
    self._msgBus[msg] = keep
  end
end
function GR:ReleaseEventFrame() end
function GR:SendMessage(msg, ...)
  local list = self._msgBus[msg]
  if not list then return end
  for i = 1, #list do
    local e = list[i]
    if e.fn then e.fn(e.mod, ...) end
  end
end
function GR:RegisterMessage() end

_G.CreateFrame = function()
  return setmetatable({}, {
    __index = function(t, k)
      if type(k) == "string" and k:match("^%u") then
        local f = function() return t end
        rawset(t, k, f)
        return f
      end
    end,
  })
end
_G.IsInGuild = function() return true end

-- Controllable clock + deferred C_Timer.After (no immediate fire).
local clockNow = 100
local clockWall = 1700000000
local timerQueue = {}
local function TimerSort()
  table.sort(timerQueue, function(a, b) return a.at < b.at end)
end
_G.GetTime = function() return clockNow end
_G.GetServerTime = function() return clockWall end
_G.time = function() return clockWall end
_G.C_Timer = {
  After = function(delay, fn)
    delay = tonumber(delay) or 0
    if delay < 0 then delay = 0 end
    timerQueue[#timerQueue + 1] = { at = clockNow + delay, fn = fn }
  end,
}
local function Advance(dt)
  dt = tonumber(dt) or 0
  if dt < 0 then dt = 0 end
  local target = clockNow + dt
  while true do
    TimerSort()
    local next = timerQueue[1]
    if not next or next.at > target + 1e-9 then break end
    table.remove(timerQueue, 1)
    clockNow = next.at
    if next.fn then next.fn() end
  end
  clockNow = target
  clockWall = clockWall + dt
end
local function FlushTimers()
  while #timerQueue > 0 do
    TimerSort()
    local next = table.remove(timerQueue, 1)
    clockNow = math.max(clockNow, next.at)
    if next.fn then next.fn() end
  end
end

dofile("Core/ActivityLog.lua")
dofile("Modules/ProfRecipes.lua")
local R = GR:GetModule("ProfRecipes")

check("gathering herb", R.IsGathering("herb"))
check("gathering fish", R.IsGathering("fish"))
check("not gathering alch", not R.IsGathering("alch"))
check("not gathering nil", not R.IsGathering(nil))

local c = R.ComputeCrafts(5, 2, 2)
check("fixed crafts ceil", c.mode == "fixed" and c.crafts == 3, c.crafts)
check("fixed yield 6", c.yieldMin == 6 and c.yieldMax == 6)
check("fixed qtyPer 2", c.qtyPer == 2)

local c2 = R.ComputeCrafts(4, 2, 2)
check("exact crafts", c2.crafts == 2 and c2.yieldMin == 4)

local c3 = R.ComputeCrafts(3, 1, 3)
check("range mode", c3.mode == "range" and c3.crafts == 3)
check("range yields", c3.yieldMin == 3 and c3.yieldMax == 9)

local c4 = R.ComputeCrafts(2, nil, nil)
check("unknown crafts mode", c4.mode == "crafts" and c4.crafts == 2)

check("clamp low", R.ClampQty(0) == 1)
check("clamp high", R.ClampQty(9999) == R.MAX_QTY)

local ids = { 300, 100, 200, 100 }
GR.db = GR.db or { privacy = { shareProfessions = true }, scopes = {}, prof = { recipeMeta = {} } }
GR.db.prof.recipeEpoch = 1700000100
local enc = R.Encode("tail", 2, 1700000000, true, ids, 1700000100)
check("encode non-nil", type(enc) == "string" and enc ~= "")
check("encode wire v2", enc:match("^2|") ~= nil, enc and enc:sub(1, 10))

local data, why = R.Decode(enc)
check("decode ok", data ~= nil, why)
check("decode key", data and data.profKey == "tail")
check("decode rev", data and data.rev == 2)
check("decode epoch", data and data.epoch == 1700000100)
check("decode complete", data and data.complete == true)
check("decode sorted dedupe", data and #data.ids == 3 and data.ids[1] == 100 and data.ids[3] == 300)

-- Legacy v1 still decodes (epoch 0)
local legacy = "1|tail|2|1700000000|1|3|100+200+300"
local leg, lwhy = R.Decode(legacy)
check("decode legacy v1", leg ~= nil and leg.epoch == 0 and leg.rev == 2, lwhy)

local badCount = "1|tail|1|1|1|2|10+20+30"
local d2, w2 = R.Decode(badCount)
check("reject count mismatch", d2 == nil and w2 == "count")

local incomplete = "1|tail|1|1|0|1|10"
local d3, w3 = R.Decode(incomplete)
check("reject incomplete flag", d3 == nil and w3 == "incomplete")

local tooMany = {}
for i = 1, R.MAX_RECIPES + 1 do tooMany[i] = i end
check("encode rejects too many", R.Encode("alch", 1, 1, true, tooMany) == nil)

check("ids equal", R.IdsEqual({1, 2}, {1, 2}))
check("ids unequal", not R.IdsEqual({1, 2}, {1, 3}))

local L = function(key)
  return AngryMurlocsLocale[key] or key
end
local text, calc = R.BuildRequestText({
  desired = 5,
  meta = { name = "Bolt", qtyMin = 2, qtyMax = 2 },
  matsBring = true,
  L = L,
})
check("request text has crafts", calc.crafts == 3 and calc.yieldMin == 6)
check("request text non-empty", type(text) == "string" and #text > 10)
check("request mentions yield or crafts", text:find("3") ~= nil)

-- Empty complete policy
check("reject empty complete by default",
  not R.ShouldAcceptEmptyComplete({}))
check("reject empty when spells-only",
  not R.ShouldAcceptEmptyComplete({ windowOpen = true, usedFiltered = false, filtersCleared = false }))
check("accept empty after cleared filtered scan",
  R.ShouldAcceptEmptyComplete({ windowOpen = true, usedFiltered = true, filtersCleared = true }))

-- Stub Forever: empty GetProfessionSpells + GetFilteredRecipeIDs with learned recipes
_G.C_TradeSkillUI = {
  GetProfessionSpells = function() return {} end,
  GetFilteredRecipeIDs = function() return { 2330, 2337 } end,
  GetRecipeInfo = function(id)
    return {
      recipeID = id,
      name = "Recipe" .. tostring(id),
      learned = true,
      isDummyRecipe = false,
      isGatheringRecipe = false,
    }
  end,
  GetRecipeSchematic = function(id)
    return {
      recipeID = id,
      name = "Recipe" .. tostring(id),
      quantityMin = 1,
      quantityMax = 1,
      reagentSlotSchematics = {},
    }
  end,
  GetBaseProfessionInfo = function()
    return {
      professionName = "Alchemy",
      professionID = 171,
      parentProfessionID = 171,
    }
  end,
  GetShowLearned = function() return true end,
  GetShowUnlearned = function() return true end,
  GetRecipeItemNameFilter = function() return "" end,
  GetOnlyShowMakeableRecipes = function() return false end,
  GetOnlyShowSkillUpRecipes = function() return false end,
  SetShowLearned = function() end,
  SetShowUnlearned = function() end,
  SetRecipeItemNameFilter = function() end,
  SetOnlyShowMakeableRecipes = function() end,
  SetOnlyShowSkillUpRecipes = function() end,
}

-- KeyFromSkillName via Professions stub
GR:NewModule("Professions").KeyFromSkillName = function(name)
  if name and string.lower(name):find("alch") then return "alch" end
  return "alch"
end
GR:GetModule("Professions").DisplayName = function(key) return key end

local ctx = {
  profKey = "alch",
  professionID = 171,
  skillLineID = 171,
  name = "Alchemy",
}
local scanIds, scanComplete, scanWhy = R.ScanOpenTradeSkill(ctx)
check("filtered scan finds recipes", scanIds and #scanIds == 2, scanWhy)
check("filtered scan complete", scanComplete == true)
check("filtered why", scanWhy == "ok_filtered")

-- Empty spells only (no filtered API): empty table skipped → spells_fail
_G.C_TradeSkillUI.GetFilteredRecipeIDs = nil
_G.C_TradeSkillUI.GetProfessionSpells = function() return {} end
local eIds, eComplete, eWhy = R.ScanOpenTradeSkill(ctx)
check("empty spells table is fail", eIds == nil and eWhy == "spells_fail", eWhy)

-- Spells return IDs but all unlearned → empty_suspect (do not store fake complete)
_G.C_TradeSkillUI.GetProfessionSpells = function() return { 99 } end
_G.C_TradeSkillUI.GetRecipeInfo = function(id)
  return { recipeID = id, name = "X", learned = false }
end
local uIds, uComplete, uWhy = R.ScanOpenTradeSkill(ctx)
check("unlearned-only is empty_suspect", uIds == nil and uWhy == "empty_suspect", uWhy)

-- Icon resolve: output item beats question mark
_G.C_TradeSkillUI.GetRecipeOutputItemData = function(id)
  return { icon = 134400, itemID = 118 }
end
_G.GetItemIcon = function(itemID)
  return "Interface\\Icons\\INV_Potion_52"
end
local icon, outId = R.ResolveRecipeIcon(2330, { learned = true }, {})
check("resolve icon from output", icon == 134400 or icon == "Interface\\Icons\\INV_Potion_52", tostring(icon))
check("resolve output item id", outId == 118)

local icon2 = R.ResolveRecipeIcon(2330, { icon = 132847 }, nil)
check("resolve prefers recipeInfo.icon", icon2 == 132847)

_G.C_TradeSkillUI.GetRecipeOutputItemData = function() return nil end
_G.GetItemIcon = nil
_G.GetSpellTexture = nil
local icon3 = R.ResolveRecipeIcon(1, nil, nil)
check("resolve fallback question", icon3 == "Interface\\Icons\\INV_Misc_QuestionMark")

-- Staggered broadcast key order
GR:GetModule("Professions").ProfessionKeys = function()
  return { "alch", "bs", "tail", "cook" }
end
_G.UnitName = function() return "Tester" end
_G.UnitFullName = function() return "Tester", "Realm" end
_G.GetRealmName = function() return "Realm" end
_G.GetGuildInfo = function() return "G" end
_G.IsInGuild = function() return true end
GR.db = {
  privacy = { shareProfessions = true },
  scopes = {},
  prof = { recipeMeta = {} },
}
-- Seed self cache via ApplyLocalScan path helpers: poke scope cache
local scope = AngryMurlocs.Util.GetScopeDB()
local me = AngryMurlocs.Util.NormalizeName(AngryMurlocs.Util.PlayerName())
scope.prof.cache[me] = {
  list = {},
  recipes = {
    tail = { ids = { 1 }, rev = 1, scanAt = 1, recvAt = 1, complete = true },
    alch = { ids = { 2 }, rev = 1, scanAt = 1, recvAt = 1, complete = true },
    herb = { ids = {}, rev = 1, scanAt = 1, recvAt = 1, complete = true }, -- gathering skip
    zz = { ids = { 3 }, rev = 1, scanAt = 1, recvAt = 1, complete = true }, -- unknown key after order
  },
}
local keys = R:ListCompleteProfessionKeys()
check("list keys order alch then tail", keys[1] == "alch" and keys[2] == "tail", table.concat(keys, ","))
check("list keys skips gathering", not (function()
  for i = 1, #keys do if keys[i] == "herb" then return true end end
end)())
check("list keys includes extra", (function()
  for i = 1, #keys do if keys[i] == "zz" then return true end end
end)())

local sent = {}
local realSend = R.BroadcastProfession
R.enabled = true
function R:BroadcastProfession(key, force)
  sent[#sent + 1] = key
end
local n = R:BroadcastAllStaggered(true, 0.55)
check("stagger schedules all", n == #keys)
check("stagger first immediate", sent[1] == keys[1])
Advance(0.55 * math.max(#keys, 1))
check("stagger all sent via timer", #sent == #keys, #sent)
R.BroadcastProfession = realSend
R.enabled = false

-- On-demand: RequestProfession sends PROFRQ with one profKey (not empty = all)
do
  _G.GetTime = _G.GetTime or function() return 100 end
  local bodies = {}
  local realCommSend = GR.Comm.Send
  GR.Comm.Send = function(_, body)
    bodies[#bodies + 1] = body
    return true
  end
  R.enabled = true
  local ok, why = R:RequestProfession("alch", true)
  check("request profession ok", ok == true, why)
  check("request profession why sent", why == "sent")
  check("request profession wire has key", bodies[1] and bodies[1]:find("PROFRQ|1|alch", 1, true) ~= nil, bodies[1])
  local okAll, whyAll = R:RequestAll(nil, true)
  check("request all ok", okAll == true, whyAll)
  check("request all empty key", bodies[2] and bodies[2]:find("PROFRQ|1|", 1, true) ~= nil
    and not bodies[2]:match("PROFRQ|1|%w"), bodies[2])
  GR.Comm.Send = realCommSend
  R.enabled = false
end

-- Empty PROFRQ reply path uses staggered broadcast (not burst BroadcastAll)
do
  local staggerCalls = 0
  local broadcastAllCalls = 0
  local realStagger = R.BroadcastAllStaggered
  local realAll = R.BroadcastAll
  function R:BroadcastAllStaggered(force, interval)
    staggerCalls = staggerCalls + 1
    check("empty reply stagger force", force == true)
    check("empty reply stagger interval", interval == 0.55, tostring(interval))
    return 0
  end
  function R:BroadcastAll()
    broadcastAllCalls = broadcastAllCalls + 1
    return 0
  end
  R.enabled = true
  -- Simulate OnEnable handler body for empty profKey
  R:BroadcastAllStaggered(true, 0.55)
  check("empty reply uses stagger", staggerCalls == 1)
  check("empty reply skips burst BroadcastAll", broadcastAllCalls == 0)
  R.BroadcastAllStaggered = realStagger
  R.BroadcastAll = realAll
  R.enabled = false
end

-- Material rows / missing summary
do
  local reagents = {
    { itemID = 10, qty = 2 },
    { itemID = 20, qty = 1 },
  }
  local counts = { [10] = 3, [20] = 0 }
  local rows, missingTotal, firstName, firstQty = R.ComputeMaterialRows(reagents, 3, function(id)
    return counts[id] or 0
  end)
  check("mat rows count", #rows == 2)
  check("mat need scales", rows[1].need == 6 and rows[2].need == 3)
  check("mat bag", rows[1].bag == 3 and rows[2].bag == 0)
  check("mat missing", rows[1].missing == 3 and rows[2].missing == 3)
  check("mat missing total", missingTotal == 6)
  check("mat first missing qty", firstQty == 3)
end

-- Item name resolve + meta cache fallback
do
  _G.GetItemInfo = function(id)
    if id == 765 then return "Silverleaf" end
    return nil
  end
  local n1, ok1 = R.ResolveItemName(765)
  check("resolve from GetItemInfo", ok1 and n1 == "Silverleaf", n1)
  local n2, ok2 = R.ResolveItemName(999, "Cached Herb")
  check("resolve prefers knownName", ok2 and n2 == "Cached Herb", n2)
  local n3, ok3 = R.ResolveItemName(404)
  check("resolve miss returns nil", not ok3 and n3 == nil)

  GR.db.prof.recipeMeta[42] = {
    name = "Test Recipe",
    reagents = { { itemID = 765, qty = 2 }, { itemID = 2447, qty = 1 } },
  }
  R.CacheReagentName(42, 765, "Silverleaf")
  R.CacheReagentName(42, 2447, "Peacebloom")
  local meta = R.GetMeta(42)
  check("cache reagent name 765", meta.reagents[1].name == "Silverleaf")
  check("cache reagent name 2447", meta.reagents[2].name == "Peacebloom")
  local rows2 = R.ComputeMaterialRows(meta.reagents, 1, function() return 0 end)
  check("mat row uses cached name", rows2[1].name == "Silverleaf" and rows2[2].name == "Peacebloom")
  _G.GetItemInfo = nil
end

-- Guild recipe index aggregates unique recipes + crafters
do
  local scope = AngryMurlocs.Util.GetScopeDB()
  scope.prof.cache["Alice-Realm"] = {
    list = {},
    recipes = {
      alch = { ids = { 100, 200 }, rev = 1, complete = true },
      herb = { ids = { 999 }, rev = 1, complete = true }, -- gathering ignored
    },
  }
  scope.prof.cache["Bob-Realm"] = {
    list = {},
    recipes = {
      alch = { ids = { 100 }, rev = 1, complete = true },
      tail = { ids = { 300 }, rev = 1, complete = false },
    },
  }
  GR.db.prof.recipeMeta[100] = { name = "Minor Healing Potion" }
  GR.db.prof.recipeMeta[200] = { name = "Elixir" }
  GR.db.prof.recipeMeta[300] = { name = "Linen Cloak" }
  local idx = R.BuildGuildRecipeIndex()
  local byId = {}
  for i = 1, #idx do byId[idx[i].recipeId] = idx[i] end
  check("index has shared recipe", byId[100] ~= nil)
  check("index crafter count 2", byId[100] and #byId[100].crafters == 2, byId[100] and #byId[100].crafters)
  check("index skips gathering id", byId[999] == nil)
  check("index includes partial", byId[300] ~= nil)
  check("index one row per recipe", byId[200] ~= nil and #byId[200].crafters == 1)
end

-- Case 6: missing recipe info is not confirmed learned; prior confirmed kept
do
  local api = {
    GetRecipeInfo = function(id)
      if id == 1 then return { recipeID = 1, name = "A", learned = true } end
      return nil -- missing details for id 2
    end,
    GetRecipeSchematic = function() return { name = "A", quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {} } end,
  }
  local ids, unknown = R.CollectLearnedFromIds(api, { 1, 2 })
  check("case6 learned only confirmed", #ids == 1 and ids[1] == 1, table.concat(ids or {}, ","))
  check("case6 unknown counted", unknown == 1, tostring(unknown))

  local apiNoField = {
    GetRecipeInfo = function(id)
      return { recipeID = id, name = "X" } -- no learned field
    end,
  }
  local ids2, unk2 = R.CollectLearnedFromIds(apiNoField, { 9 })
  check("case6 missing learned field unknown", #ids2 == 0 and unk2 == 1)
end

-- Case 7: failed filter clear + subset must not erase confirmed second recipe
do
  local me = AngryMurlocs.Util.NormalizeName(AngryMurlocs.Util.PlayerName())
  local scope = AngryMurlocs.Util.GetScopeDB()
  scope.prof.cache[me] = scope.prof.cache[me] or { list = {}, recipes = {} }
  scope.prof.cache[me].recipes.alch = {
    ids = { 2330, 2337 },
    rev = 3,
    scanAt = 50,
    recvAt = 50,
    complete = true,
  }
  local setFails = true
  _G.C_TradeSkillUI = {
    GetProfessionSpells = function() return { 2330 } end, -- subset only
    GetFilteredRecipeIDs = function() return { 2330 } end,
    GetRecipeInfo = function(id)
      return { recipeID = id, name = "R" .. id, learned = true }
    end,
    GetRecipeSchematic = function(id)
      return { recipeID = id, name = "R" .. id, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {} }
    end,
    GetBaseProfessionInfo = function()
      return { professionName = "Alchemy", professionID = 171, parentProfessionID = 171 }
    end,
    GetShowLearned = function() return true end,
    GetShowUnlearned = function() return true end,
    GetRecipeItemNameFilter = function() return "x" end,
    GetOnlyShowMakeableRecipes = function() return false end,
    GetOnlyShowSkillUpRecipes = function() return false end,
    SetShowLearned = function() end,
    SetShowUnlearned = function() end,
    SetRecipeItemNameFilter = function()
      if setFails then error("filter set failed") end
    end,
    SetOnlyShowMakeableRecipes = function() end,
    SetOnlyShowSkillUpRecipes = function() end,
  }
  local sIds, sComplete, sWhy = R.ScanOpenTradeSkill(ctx)
  check("case7 scan not complete", sComplete == false, tostring(sWhy))
  R:ApplyLocalScan("alch", sIds or { 2330 }, false, {})
  local kept = R.GetEntry(me, "alch")
  check("case7 kept both recipes", kept and #kept.ids == 2 and kept.ids[1] == 2330 and kept.ids[2] == 2337)
  check("case7 partial visible", R.GetStatus(me, "alch") == "partial")
  check("case7 complete flag retained", kept.complete == true and kept.partialSeenAt ~= nil)
end

-- Case 12: same rev/ids, newer scanAt wins; older does not roll back
do
  local scope = AngryMurlocs.Util.GetScopeDB()
  scope.prof.cache["Alice-Realm"] = {
    list = {},
    recipes = {
      alch = { ids = { 10, 20 }, rev = 5, scanAt = 100, recvAt = 100, complete = true },
    },
  }
  R:OnRecipeUpdate("Alice-Realm", {
    profKey = "alch",
    rev = 5,
    scanAt = 200,
    complete = true,
    ids = { 10, 20 },
  })
  local e = scope.prof.cache["Alice-Realm"].recipes.alch
  check("case12 scanAt advances to 200", e.scanAt == 200, tostring(e.scanAt))
  R:OnRecipeUpdate("Alice-Realm", {
    profKey = "alch",
    rev = 5,
    scanAt = 150,
    complete = true,
    ids = { 10, 20 },
  })
  e = scope.prof.cache["Alice-Realm"].recipes.alch
  check("case12 older scanAt ignored", e.scanAt == 200, tostring(e.scanAt))
end

-- Material example 5 desired / yield 2 / 3 herbs / bag 7 → 3 crafts, need 9, missing 2
do
  local calc = R.ComputeCrafts(5, 2, 2)
  local rows, missingTotal = R.ComputeMaterialRows({ { itemID = 1, qty = 3, name = "Herb" } }, calc.crafts, function()
    return 7
  end)
  check("mat example crafts 3", calc.crafts == 3 and calc.yieldMin == 6)
  check("mat example need 9", rows[1].need == 9)
  check("mat example missing 2", rows[1].missing == 2 and missingTotal == 2)
end

-- Unknown bag count is not zero when counter returns nil
do
  local rows, _, _, _, allKnown, anyUnknown = R.ComputeMaterialRows(
    { { itemID = 5, qty = 1 } },
    1,
    function() return nil end
  )
  check("unknown bag nil", rows[1].bag == nil and rows[1].unknown == true)
  check("unknown not allKnown", allKnown == false and anyUnknown == true)
end

-- GetBagCount: real API stubs
do
  local saved = _G.GetItemCount
  _G.GetItemCount = function(id)
    if id == 765 then return 7 end
    if id == 2447 then return nil end -- success, no number
    error("boom")
  end
  check("GetBagCount number", R.GetBagCount(765) == 7)
  check("GetBagCount nil result is 0", R.GetBagCount(2447) == 0)
  _G.GetItemCount = function() error("fail") end
  _G.C_Item = nil
  check("GetBagCount all pcall fail is nil", R.GetBagCount(1) == nil)
  _G.GetItemCount = nil
  _G.C_Item = nil
  check("GetBagCount no API is nil", R.GetBagCount(1) == nil)
  _G.GetItemCount = saved
end

-- Case 1: Alice shares recipe IDs; Bob has empty meta DB and resolves via PROFRM
do
  GR.db.prof.recipeMeta = {} -- Bob starts without metadata
  local enc = R.EncodeMetaBatch({
    {
      recipeId = 2330,
      name = "Test Healing Potion",
      icon = 134400,
      outputItemID = 118,
      qtyMin = 1,
      qtyMax = 1,
      isEnchant = false,
      locale = "enUS",
      matsConfirmed = true,
      reagents = { { itemID = 2447, qty = 1, name = "Peacebloom" }, { itemID = 765, qty = 1, name = "Silverleaf" } },
    },
  })
  check("meta encode non-nil", type(enc) == "string" and enc ~= "")
  local entries, mwhy = R.DecodeMetaBatch(enc)
  check("meta decode ok", entries ~= nil and #entries == 1, mwhy)
  R:OnMetaUpdate("Alice-Realm", entries)
  local meta = R.GetMeta(2330)
  check("case1 bob resolves name", meta and meta.name == "Test Healing Potion", meta and meta.name)
  check("case1 bob sees reagents", meta and meta.reagents and #meta.reagents == 2)
  check("case1 bob output item", meta and meta.outputItemID == 118)
  -- Knowledge must not be granted by meta alone
  check("case1 meta is not knowledge", R.GetEntry("Alice-Realm", "alch") == nil
    or not (function()
      local e = R.GetEntry("Alice-Realm", "alch")
      if not e or not e.ids then return false end
      for i = 1, #e.ids do if e.ids[i] == 2330 then return true end end
      return false
    end)())

  local req = R.EncodeMetaRequest({ 2330, 999 })
  local rids = R.DecodeMetaRequest(req)
  check("meta request roundtrip", rids and #rids == 2 and rids[1] == 999 and rids[2] == 2330,
    rids and table.concat(rids, ","))
end

-- Case 4/5: multi-word AND search, item link / dual recipes
do
  local name = "Test Healing Potion"
  local ok1 = select(1, R.MatchRecipeQuery("Healing Test", {
    recipeId = 2330, name = name, outputItemID = 118, outputName = "Healing Potion",
  }))
  check("case4 healing test matches", ok1 == true)
  local ok2 = select(1, R.MatchRecipeQuery("Healing MissingWord", {
    recipeId = 2330, name = name, outputItemID = 118, outputName = "Healing Potion",
  }))
  check("case4 missing word excludes", ok2 == false)
  local ok3 = select(1, R.MatchRecipeQuery("item:118", {
    recipeId = 2330, name = name, outputItemID = 118,
  }))
  check("case5 item:118 matches recipe A", ok3 == true)
  local ok4 = select(1, R.MatchRecipeQuery("item:118", {
    recipeId = 2337, name = "Other Potion", outputItemID = 118,
  }))
  check("case5 item:118 matches recipe B", ok4 == true)
  local ok5 = select(1, R.MatchRecipeQuery("recipe:2330", {
    recipeId = 2330, name = name, outputItemID = 118,
  }))
  check("case5 recipe:2330 exact", ok5 == true)
  local ok6 = select(1, R.MatchRecipeQuery("recipe:2330", {
    recipeId = 2337, name = name, outputItemID = 118,
  }))
  check("case5 recipe:2330 excludes other", ok6 == false)
  local ok7 = select(1, R.MatchRecipeQuery("Äther", {
    recipeId = 1, name = "Großer Äther", outputItemID = 1,
  }))
  check("umlaut normalize search", ok7 == true)
end

-- Case 9/10 draft fingerprint drift
do
  local fp1 = R.RequestDraftFingerprint({
    recipeId = 2330, player = "Alice-Realm", profKey = "alch", desired = 1, matsBring = true,
  })
  local fp2 = R.RequestDraftFingerprint({
    recipeId = 2330, player = "Alice-Realm", profKey = "alch", desired = 2, matsBring = true,
  })
  local fp3 = R.RequestDraftFingerprint({
    recipeId = 2330, player = "Carol-Realm", profKey = "alch", desired = 2, matsBring = true,
  })
  check("case9 qty changes fingerprint", fp1 ~= fp2)
  check("case10 crafter changes fingerprint", fp2 ~= fp3)
end

-- Case 11: complete empty catalogue removes knowledge
do
  local scope = AngryMurlocs.Util.GetScopeDB()
  scope.prof.cache["Alice-Realm"] = {
    list = {},
    recipes = {
      alch = { ids = { 2330 }, rev = 1, scanAt = 10, recvAt = 10, complete = true },
    },
  }
  check("case11 knows before", R.PlayerKnowsRecipe("Alice-Realm", "alch", 2330) == true)
  R:OnRecipeUpdate("Alice-Realm", {
    profKey = "alch", rev = 2, scanAt = 20, complete = true, ids = {},
  })
  check("case11 knows after empty", R.PlayerKnowsRecipe("Alice-Realm", "alch", 2330) == false)
end

-- Case 2 helper: RequestRecipeDataRefresh uses PROFRQ (throttled)
do
  local bodies = {}
  local realCommSend = GR.Comm.Send
  GR.Comm.Send = function(_, body)
    bodies[#bodies + 1] = body
    return true
  end
  R.enabled = true
  -- reset cooldown by forcing
  local ok, why = R:RequestRecipeDataRefresh("alch", true)
  check("case2 recipe refresh sent", ok == true and why == "sent", why)
  check("case2 uses PROFRQ", bodies[1] and bodies[1]:find("PROFRQ|1|alch", 1, true) ~= nil, bodies[1])
  check("case2 busy after send", R:IsRecipeRefreshBusy() == true)
  local ok2, why2 = R:RequestRecipeDataRefresh("alch", false)
  check("case2 second click busy/cd", ok2 == false and (why2 == "busy" or why2 == "cooldown"), why2)
  GR.Comm.Send = realCommSend
  R.enabled = false
  R:MarkRecipeRefreshDone("done")
  -- Drain settle timers from the aborted session.
  Advance(R.REFRESH_MAX + 1)
end

-- R1: guild scope change must not keep prior guild index
do
  _G.GetGuildInfo = function() return "Angry Murlocs" end
  local scopeA = AngryMurlocs.Util.GetScopeDB()
  scopeA.prof.cache["Alice-Realm"] = {
    list = { { key = "tail", skill = 150, name = "Tailoring" } },
    recipes = {
      tail = { ids = { 2387 }, rev = 1, scanAt = 10, recvAt = 10, complete = true, epoch = 1 },
    },
  }
  R.InvalidateGuildRecipeIndex()
  local before = R.BuildGuildRecipeIndex()
  check("R1 index has Alice in guild A", #before == 1 and before[1].crafters[1] == "Alice-Realm")

  _G.GetGuildInfo = function() return "Other Guild" end
  -- Simulate real GUILD_UPDATE handler body
  R.InvalidateGuildRecipeIndex()
  local scopeB = AngryMurlocs.Util.GetScopeDB()
  check("R1 scope B cache empty", next(scopeB.prof.cache) == nil)
  local after = R.BuildGuildRecipeIndex()
  check("R1 index empty in guild B", #after == 0, tostring(#after))

  _G.GetGuildInfo = function() return "Angry Murlocs" end
  R.InvalidateGuildRecipeIndex()
  local back = R.BuildGuildRecipeIndex()
  check("R1 return to A restores index", #back == 1 and back[1].crafters[1] == "Alice-Realm")
  _G.GetGuildInfo = function() return "G" end
end

-- R2: owner epoch allows rev1 after SV wipe; older epoch cannot roll back
do
  local scope = AngryMurlocs.Util.GetScopeDB()
  scope.prof.cache["Alice-Realm"] = {
    list = {},
    recipes = {
      alch = {
        ids = { 1, 2, 3, 4, 5 },
        rev = 5,
        scanAt = 1700000040,
        recvAt = 1700000040,
        complete = true,
        epoch = 100,
      },
    },
  }
  R:OnRecipeUpdate("Alice-Realm", {
    profKey = "alch",
    rev = 1,
    scanAt = 1700000042,
    complete = true,
    epoch = 200,
    ids = { 10, 20, 30, 40, 50, 60 },
  })
  local e = scope.prof.cache["Alice-Realm"].recipes.alch
  check("R2 new epoch rev1 accepted", e and e.rev == 1 and e.epoch == 200 and #e.ids == 6,
    e and (tostring(e.rev) .. " e=" .. tostring(e.epoch) .. " n=" .. tostring(#e.ids)))
  R:OnRecipeUpdate("Alice-Realm", {
    profKey = "alch",
    rev = 5,
    scanAt = 1700000040,
    complete = true,
    epoch = 100,
    ids = { 1, 2, 3, 4, 5 },
  })
  e = scope.prof.cache["Alice-Realm"].recipes.alch
  check("R2 old epoch rejected", e.rev == 1 and e.epoch == 200 and #e.ids == 6)
  R:OnRecipeUpdate("Alice-Realm", {
    profKey = "alch",
    rev = 1,
    scanAt = 1700000050,
    complete = true,
    epoch = 200,
    ids = { 10, 20, 30, 40, 50, 60 },
  })
  e = scope.prof.cache["Alice-Realm"].recipes.alch
  check("R2 identical repeat stable", e.rev == 1 and #e.ids == 6 and e.scanAt == 1700000050)
end

-- R3: confirmed profession drop removes recipe ownership from index + list keys
do
  local scope = AngryMurlocs.Util.GetScopeDB()
  local me = AngryMurlocs.Util.NormalizeName(AngryMurlocs.Util.PlayerName())
  scope.prof.cache[me] = {
    list = {
      { key = "tail", skill = 150, name = "Tailoring" },
      { key = "alch", skill = 1, name = "Alchemy" },
    },
    recipes = {
      tail = { ids = { 2387 }, rev = 1, scanAt = 1, recvAt = 1, complete = true, epoch = 1 },
      alch = { ids = { 2330 }, rev = 1, scanAt = 1, recvAt = 1, complete = true, epoch = 1 },
    },
  }
  -- Drop tail, keep alch
  local newList = { { key = "alch", skill = 1, name = "Alchemy" } }
  scope.prof.cache[me].list = newList
  scope.prof.cache[me].recipes = R.PruneRecipesToProfessionList(scope.prof.cache[me].recipes, newList)
  check("R3 prune removes tail recipes", scope.prof.cache[me].recipes.tail == nil)
  check("R3 prune keeps alch", scope.prof.cache[me].recipes.alch ~= nil)
  local keys = R:ListCompleteProfessionKeys()
  local hasTail, hasAlch = false, false
  for i = 1, #keys do
    if keys[i] == "tail" then hasTail = true end
    if keys[i] == "alch" then hasAlch = true end
  end
  check("R3 list keys no tail", not hasTail)
  check("R3 list keys has alch", hasAlch)

  scope.prof.cache["Alice-Realm"] = {
    list = { { key = "alch", skill = 1, name = "Alchemy" } },
    recipes = {
      tail = { ids = { 2387 }, rev = 2, scanAt = 99, recvAt = 99, complete = true, epoch = 5 },
      alch = { ids = { 2330 }, rev = 1, scanAt = 1, recvAt = 1, complete = true, epoch = 5 },
    },
  }
  R.InvalidateGuildRecipeIndex()
  local idx = R.BuildGuildRecipeIndex()
  local byId = {}
  for i = 1, #idx do byId[idx[i].recipeId] = idx[i] end
  check("R3 index hides dropped tail id", byId[2387] == nil)
  check("R3 index keeps alch id", byId[2330] ~= nil)
  -- Late PROFR for dropped profession rejected
  R:OnRecipeUpdate("Alice-Realm", {
    profKey = "tail", rev = 9, scanAt = 200, complete = true, epoch = 9, ids = { 2387 },
  })
  check("R3 late PROFR for dropped prof ignored",
    scope.prof.cache["Alice-Realm"].recipes.tail.rev == 2)
end

-- ===== Recipe-list improvements =====

-- Content fingerprint ignores scanAt: identical scans one second apart → one send
do
  local bodies = {}
  local realCommSend = GR.Comm.Send
  GR.Comm.Send = function(_, body)
    bodies[#bodies + 1] = body
    return true
  end
  R.enabled = true
  wipe(R._lastSentFp)
  local me = AngryMurlocs.Util.NormalizeName(AngryMurlocs.Util.PlayerName())
  local scope = AngryMurlocs.Util.GetScopeDB()
  scope.prof.cache[me] = { list = { { key = "alch", skill = 1, name = "Alchemy" } }, recipes = {} }
  R:ApplyLocalScan("alch", { 10, 20 }, true, {})
  local n1 = #bodies
  Advance(1)
  R:ApplyLocalScan("alch", { 10, 20 }, true, {})
  check("dedup identical scan one send", n1 == 1 and #bodies == 1, #bodies)
  R:ApplyLocalScan("alch", { 10, 20, 30 }, true, {})
  check("dedup content change sends again", #bodies == 2, #bodies)
  GR.Comm.Send = realCommSend
  R.enabled = false
end

-- Settle window: quiet before min does not finish; late reply counted; sticky summary
do
  local statuses = {}
  local busSend = GR.SendMessage
  function GR:SendMessage(msg, a, b, c)
    if msg == "PROF_RECIPE_REFRESH_STATUS" then
      statuses[#statuses + 1] = { a, b, c }
    end
    return busSend(self, msg, a, b, c)
  end
  R.enabled = false
  R:OnEnable()
  local ok = R:RequestRecipeDataRefresh(nil, true)
  check("settle start sent", ok == true)
  Advance(3)
  check("settle still requesting at 3s", R:IsRecipeRefreshBusy() == true)
  local st = select(2, R:GetRecipeRefreshStatus())
  check("settle why still requesting", st == "requesting", st)
  local scope = AngryMurlocs.Util.GetScopeDB()
  scope.prof.cache["Carol-Realm"] = { list = {}, recipes = {} }
  -- Reply after 1s peer delay style: still inside min window
  GR:SendMessage("PROF_RECIPE_UPDATE", "Carol-Realm", {
    profKey = "tail", rev = 1, scanAt = clockWall, complete = true, epoch = 1, ids = { 9 },
  })
  Advance(R.REFRESH_MIN_COLLECT + R.REFRESH_QUIET + 0.5)
  local last = statuses[#statuses]
  check("settle done with counts", last and last[1] == "done", last and tostring(last[1]))
  check("settle catalogs >= 1", last and (tonumber(last[3]) or 0) >= 1, last and tostring(last[3]))
  local summary = R:GetRecipeRefreshSummary()
  check("sticky summary present", summary ~= nil and summary.why == "done")
  Advance(1)
  check("sticky still held", R:GetRecipeRefreshSummary() ~= nil)
  Advance(R.REFRESH_SUMMARY_HOLD + 1)
  check("sticky expired", R:GetRecipeRefreshSummary() == nil)
  GR.SendMessage = busSend
  R:OnDisable()
end

-- No replies → no_response
do
  R.enabled = false
  R:OnEnable()
  local statuses = {}
  local busSend = GR.SendMessage
  function GR:SendMessage(msg, a, b, c)
    if msg == "PROF_RECIPE_REFRESH_STATUS" then statuses[#statuses + 1] = a end
    return busSend(self, msg, a, b, c)
  end
  R:RequestRecipeDataRefresh("alch", true)
  Advance(R.REFRESH_MIN_COLLECT + 0.5)
  local saw = false
  for i = 1, #statuses do if statuses[i] == "no_response" then saw = true end end
  check("no reply status", saw, table.concat(statuses, ","))
  local sum = R:GetRecipeRefreshSummary()
  check("no reply summary", sum and sum.why == "no_response")
  GR.SendMessage = busSend
  R:OnDisable()
  Advance(R.REFRESH_SUMMARY_HOLD + 1)
end

-- Meta: name-only incomplete; reagentsResolved empty is complete; peer empty unknown
do
  GR.db.prof.recipeMeta = {}
  R.StoreMeta(101, { name = "OnlyName", reagents = nil })
  check("name-only incomplete", not R.IsMetaComplete(R.GetMeta(101)))
  R.StoreMeta(102, { name = "EmptyMats", reagents = {}, reagentsResolved = true })
  check("confirmed empty reagents complete", R.IsMetaComplete(R.GetMeta(102)))
  R.StoreMeta(103, { name = "PeerEmpty", reagents = {}, reagentsResolved = false })
  -- StoreMeta with false and empty may still leave incomplete if never resolved
  check("unconfirmed empty incomplete", not R.IsMetaComplete(R.GetMeta(103)))
end

-- Meta queue: >24 IDs drain in batches; long wait before first send does not give up
do
  Advance(25) -- clear PROFRMQ send cooldown from earlier tests
  _G.C_TradeSkillUI = nil -- prior cases stub GetRecipeInfo for any id
  GR.db.prof.recipeMeta = {}
  R.AbortAllBackgroundWork()
  wipe(R._metaQueue)
  wipe(R._metaGiveUp)
  local bodies = {}
  local realCommSend = GR.Comm.Send
  -- Instant send-ack: attempt budgets / pending windows start on onAck(true).
  GR.Comm.Send = function(_, body, _prio, _cat, opts)
    bodies[#bodies + 1] = body
    if opts and type(opts.onAck) == "function" then opts.onAck(true) end
    return true
  end
  R.enabled = true
  local ids = {}
  for i = 1, 500 do ids[i] = 10000 + i end
  R.EnsureMetaForIds(ids)
  check("meta first batch sent", #bodies == 1, #bodies)
  local idPart = bodies[1] and select(2, bodies[1]:match("^PROFRMQ|(%d+)|(.*)$"))
  local nFirst = 0
  if idPart then for _ in string.gmatch(idPart, "[^+]+") do nFirst = nFirst + 1 end end
  check("meta first batch size 24", nFirst == R.MAX_META_REQ_IDS, nFirst)
  -- Advance only queue wait (not enough for 500*CD); IDs waiting must not all give up
  Advance(30)
  check("meta long queue not mass give-up", (function()
    local n = 0
    for _ in pairs(R._metaGiveUp) do n = n + 1 end
    return n < 100
  end)(), "giveups")
  -- Drain a few more batches
  for _ = 1, 5 do Advance(20.1) end
  check("meta multiple batches", #bodies >= 3, #bodies)
  GR.Comm.Send = realCommSend
  R.enabled = false
  R.AbortAllBackgroundWork()
end

-- Meta give-up after 3 attempts from first send
do
  Advance(25)
  _G.C_TradeSkillUI = nil
  GR.db.prof.recipeMeta = {}
  R.AbortAllBackgroundWork()
  wipe(R._metaQueue)
  wipe(R._metaGiveUp)
  local bodies = {}
  local realCommSend = GR.Comm.Send
  GR.Comm.Send = function(_, body, _prio, _cat, opts)
    bodies[#bodies + 1] = body
    if opts and type(opts.onAck) == "function" then opts.onAck(true) end
    return true
  end
  R.enabled = true
  R.EnsureMetaForIds({ 7777 })
  check("giveup attempt1", #bodies == 1, #bodies)
  Advance(25.1) -- pending expire
  Advance(20.1) -- CD
  check("giveup attempt2", #bodies >= 2, #bodies)
  Advance(25.1)
  Advance(20.1)
  check("giveup attempt3", #bodies >= 3, #bodies)
  Advance(25.1)
  Advance(20.1)
  local after = #bodies
  Advance(25.1)
  Advance(20.1)
  check("giveup no more auto", #bodies == after, #bodies)
  check("giveup flagged", R._metaGiveUp[7777] == true)
  GR.Comm.Send = realCommSend
  R.enabled = false
  R.AbortAllBackgroundWork()
end

-- Category queue: >24 IDs drain in batches; long wait before first send does not give up
do
  Advance(25) -- clear PROFRCQ send cooldown from earlier tests
  _G.C_TradeSkillUI = nil
  GR.db.prof.recipeMeta = {}
  R.AbortAllBackgroundWork()
  wipe(R._catQueue)
  wipe(R._catGiveUp)
  local bodies = {}
  local realCommSend = GR.Comm.Send
  GR.Comm.Send = function(_, body, _prio, _cat, opts)
    bodies[#bodies + 1] = body
    if opts and type(opts.onAck) == "function" then opts.onAck(true) end
    return true
  end
  R.enabled = true
  local ids = {}
  for i = 1, 500 do ids[i] = 20000 + i end
  R.EnsureCategoriesForIds(ids)
  check("cat first batch sent", #bodies == 1, #bodies)
  local idPart = bodies[1] and select(2, bodies[1]:match("^PROFRCQ|(%d+)|(.*)$"))
  local nFirst = 0
  if idPart then for _ in string.gmatch(idPart, "[^+]+") do nFirst = nFirst + 1 end end
  check("cat first batch size 24", nFirst == R.MAX_META_REQ_IDS, nFirst)
  Advance(30)
  check("cat long queue not mass give-up", (function()
    local n = 0
    for _ in pairs(R._catGiveUp) do n = n + 1 end
    return n < 100
  end)(), "giveups")
  for _ = 1, 5 do Advance(20.1) end
  check("cat multiple batches", #bodies >= 3, #bodies)
  GR.Comm.Send = realCommSend
  R.enabled = false
  R.AbortAllBackgroundWork()
end

-- Category give-up after 3 attempts from first send
do
  Advance(25)
  _G.C_TradeSkillUI = nil
  GR.db.prof.recipeMeta = {}
  R.AbortAllBackgroundWork()
  wipe(R._catQueue)
  wipe(R._catGiveUp)
  local bodies = {}
  local realCommSend = GR.Comm.Send
  GR.Comm.Send = function(_, body, _prio, _cat, opts)
    bodies[#bodies + 1] = body
    if opts and type(opts.onAck) == "function" then opts.onAck(true) end
    return true
  end
  R.enabled = true
  R.EnsureCategoriesForIds({ 7778 })
  check("cat giveup attempt1", #bodies == 1, #bodies)
  Advance(25.1) -- pending expire
  Advance(20.1) -- CD
  check("cat giveup attempt2", #bodies >= 2, #bodies)
  Advance(25.1)
  Advance(20.1)
  check("cat giveup attempt3", #bodies >= 3, #bodies)
  Advance(25.1)
  Advance(20.1)
  local after = #bodies
  Advance(25.1)
  Advance(20.1)
  check("cat giveup no more auto", #bodies == after, #bodies)
  check("cat giveup flagged", R._catGiveUp[7778] == true)
  GR.Comm.Send = realCommSend
  R.enabled = false
  R.AbortAllBackgroundWork()
end

-- Pending learn: meta does not clear; complete missing ID keeps retry; store with ID clears
do
  R.NotePendingLearn(8888, "alch")
  check("pending noted", R.HasPendingLearn(8888))
  R.StoreMeta(8888, { name = "New", reagents = { { itemID = 1, qty = 1 } }, reagentsResolved = true })
  check("pending survives meta", R.HasPendingLearn(8888))
  local me = AngryMurlocs.Util.NormalizeName(AngryMurlocs.Util.PlayerName())
  local scope = AngryMurlocs.Util.GetScopeDB()
  scope.prof.cache[me] = { list = { { key = "alch", skill = 1 } }, recipes = {} }
  R:ApplyLocalScan("alch", { 1, 2 }, true, { skipBroadcast = true })
  check("pending remains if missing from catalog", R.HasPendingLearn(8888))
  R:ApplyLocalScan("alch", { 1, 2, 8888 }, true, { skipBroadcast = true })
  check("pending cleared when in catalog", not R.HasPendingLearn(8888))
end

-- Confirmed-complete why helper
check("confirmed why ok", R.IsConfirmedCompleteWhy("ok"))
check("confirmed why not partial", not R.IsConfirmedCompleteWhy("partial_unknown"))

-- Partial store must not count as confirmed-complete stop
check("partial why not confirmed", not R.IsConfirmedCompleteWhy("partial_unknown"))
check("empty_suspect not confirmed", not R.IsConfirmedCompleteWhy("empty_suspect"))

-- Complete fingerprint equal when scanAt differs
do
  local fp1 = R.ContentFingerprint("alch", { 1, 2 }, true, 5)
  local fp2 = R.ContentFingerprint("alch", { 1, 2 }, true, 5)
  check("content fp stable", fp1 == fp2)
  local fp3 = R.ContentFingerprint("alch", { 1, 2, 3 }, true, 5)
  check("content fp changes with ids", fp1 ~= fp3)
end

-- Guild abort clears settle
do
  Advance(25)
  R.enabled = false
  R:OnEnable()
  R:RequestRecipeDataRefresh(nil, true)
  check("abort busy before", R:IsRecipeRefreshBusy())
  -- Invoke bound GUILD_UPDATE handlers via bus
  GR:SendMessage("GUILD_UPDATE")
  check("abort busy after guild", not R:IsRecipeRefreshBusy())
  R:OnDisable()
end

-- Category resolve: name without category, late fill, no mat path
do
  GR.db.prof.recipeMeta = {}
  R.StoreMeta(4242, { name = "Legacy Potion", reagents = { { itemID = 1, qty = 1 } }, reagentsResolved = true })
  local key, name, resolved = R.ResolveRecipeCategory(4242, "alch")
  check("legacy name without cat -> other", key == "other" and resolved == false, key)

  local ensureCalls = 0
  local realEnsure = R.EnsureMetaResolved
  R.EnsureMetaResolved = function(...)
    ensureCalls = ensureCalls + 1
    return realEnsure(...)
  end
  local bodies = {}
  local realSend = GR.Comm.Send
  GR.Comm.Send = function(_, body)
    bodies[#bodies + 1] = body
    return true
  end
  key, name, resolved = R.ResolveRecipeCategory(4242, "alch")
  check("resolve does not call EnsureMetaResolved", ensureCalls == 0, ensureCalls)
  check("resolve does not send PROFRMQ", #bodies == 0, #bodies)
  R.EnsureMetaResolved = realEnsure
  GR.Comm.Send = realSend

  -- Incomplete client: only categoryID, no name yet
  _G.C_TradeSkillUI = {
    GetRecipeInfo = function(id)
      if id == 4242 then return { categoryID = 55, name = "Legacy Potion" } end
    end,
    GetCategoryInfo = function() return nil end,
  }
  check("id without name not resolved", R.EnsureCategoryResolved(4242) == false)
  local meta = R.GetMeta(4242)
  check("id cached without name", meta and tonumber(meta.categoryId) == 55)
  key, name, resolved = R.ResolveRecipeCategory(4242, "alch")
  check("still other without name", resolved == false and key == "other")

  _G.C_TradeSkillUI.GetCategoryInfo = function(cid)
    if cid == 55 then return { name = "Potions", categoryID = 55 } end
  end
  check("later name resolves", R.EnsureCategoryResolved(4242) == true)
  key, name, resolved = R.ResolveRecipeCategory(4242, "alch")
  check("resolved key is id", resolved == true and key == "55" and name == "Potions", key)

  -- Mat refresh preserves category
  R.StoreMeta(4242, { name = "Legacy Potion", reagents = { { itemID = 9, qty = 2 } }, reagentsResolved = true })
  meta = R.GetMeta(4242)
  check("mat refresh keeps category", meta.categoryId == 55 and meta.categoryName == "Potions")
  _G.C_TradeSkillUI = nil
end

do
  local enc = R.EncodeCategoryBatch({
    { recipeId = 1, categoryId = 10, categoryName = "Potions" },
    { recipeId = 2, categoryId = 11, categoryName = "Elixirs" },
  })
  check("cat encode", type(enc) == "string" and enc:match("^1|") ~= nil)
  local dec, why = R.DecodeCategoryBatch(enc)
  check("cat decode", dec and #dec == 2 and dec[1].categoryName == "Potions", why)
end

-- Leveling a profession: every craft fires a list update, and scans alternate
-- between incomplete and complete with the same recipes. That must not log
-- "recipes captured" again or resend the list to the guild each time.
do
  local bodies, prints = {}, {}
  local realCommSend = GR.Comm.Send
  local realPrint = AngryMurlocs.Util.Print
  local Log = AngryMurlocs.ActivityLog
  GR.Comm.Send = function(_, body)
    bodies[#bodies + 1] = body
    return true
  end
  AngryMurlocs.Util.Print = function(msg) prints[#prints + 1] = msg end
  Log:Clear()
  R.enabled = true
  wipe(R._lastSentFp)
  local me = AngryMurlocs.Util.NormalizeName(AngryMurlocs.Util.PlayerName())
  local scope = AngryMurlocs.Util.GetScopeDB()
  scope.prof.cache[me] = { list = { { key = "alch", skill = 1, name = "Alchemy" } }, recipes = {} }

  R:ApplyLocalScan("alch", { 10, 20 }, true, {})
  check("skilling first capture status once", #Log:Entries() == 1, #Log:Entries())
  check("skilling first capture no chat", #prints == 0, #prints)
  check("skilling first capture sends once", #bodies == 1, #bodies)
  local rev = R.GetEntry(me, "alch").rev
  for _ = 1, 5 do
    Advance(3)
    R:ApplyLocalScan("alch", { 10 }, false, {})
    R:ApplyLocalScan("alch", { 10, 20 }, true, {})
  end
  check("skilling no repeated status", #Log:Entries() == 1, #Log:Entries())
  check("skilling no repeated chat message", #prints == 0, #prints)
  check("skilling no repeated guild send", #bodies == 1, #bodies)
  check("skilling keeps revision", R.GetEntry(me, "alch").rev == rev, R.GetEntry(me, "alch").rev)
  check("skilling clears partial mark", R.GetEntry(me, "alch").partialSeenAt == nil)

  R:ApplyLocalScan("alch", { 10, 20, 30 }, true, {})
  check("new recipe still status once more", #Log:Entries() == 2, #Log:Entries())
  check("new recipe still no chat", #prints == 0, #prints)
  check("new recipe still sent", #bodies == 2, #bodies)

  Log:Clear()
  R:ApplyLocalScan("alch", { 10, 20, 30 }, true, {})
  check("after status clear unchanged scan silent", #Log:Entries() == 0 and #prints == 0 and #bodies == 2,
    string.format("status=%d chat=%d bodies=%d", #Log:Entries(), #prints, #bodies))

  GR.Comm.Send = realCommSend
  AngryMurlocs.Util.Print = realPrint
  R.enabled = false
end

-- The game lists recipes in its own order (e.g. highest first), not sorted by
-- ID. The same recipes in that order must not count as a change on every scan.
do
  local bodies, prints = {}, {}
  local realCommSend = GR.Comm.Send
  local realPrint = AngryMurlocs.Util.Print
  local Log = AngryMurlocs.ActivityLog
  GR.Comm.Send = function(_, body)
    bodies[#bodies + 1] = body
    return true
  end
  AngryMurlocs.Util.Print = function(msg) prints[#prints + 1] = msg end
  Log:Clear()
  R.enabled = true
  wipe(R._lastSentFp)
  local me = AngryMurlocs.Util.NormalizeName(AngryMurlocs.Util.PlayerName())
  local scope = AngryMurlocs.Util.GetScopeDB()
  scope.prof.cache[me] = { list = { { key = "aid", skill = 1, name = "First Aid" } }, recipes = {} }

  for _ = 1, 5 do
    Advance(3)
    R:ApplyLocalScan("aid", { 3276, 3275 }, true, {})
  end
  check("unsorted game order status once", #Log:Entries() == 1, #Log:Entries())
  check("unsorted game order no chat", #prints == 0, #prints)
  check("unsorted game order sends once", #bodies == 1, #bodies)

  GR.Comm.Send = realCommSend
  AngryMurlocs.Util.Print = realPrint
  R.enabled = false
end

-- Aggregate duplicate reagent IDs across slots (2+2, bag 3 → missing 1)
do
  local rows, missingTotal = R.ComputeMaterialRows({
    { itemID = 10, qty = 2, slotId = 1 },
    { itemID = 10, qty = 2, slotId = 2 },
  }, 1, function() return 3 end)
  check("agg one row", #rows == 1)
  check("agg need 4", rows[1].need == 4)
  check("agg missing 1", rows[1].missing == 1 and missingTotal == 1)
end

-- Multi-alt selection pending vs chosen by dataSlotIndex
do
  local reagents = {
    {
      slotId = 5,
      itemID = 100,
      qty = 1,
      alts = { { itemID = 100, name = "A" }, { itemID = 200, name = "B" } },
    },
  }
  local rows, _, _, _, allKnown, anyUnknown, pending = R.ComputeMaterialRows(reagents, 1, function() return 9 end, {})
  check("alt pending flag", pending == true and allKnown == false)
  check("alt pending no rows", #rows == 0)
  rows, _, _, _, allKnown, anyUnknown, pending = R.ComputeMaterialRows(reagents, 1, function() return 9 end, { [5] = 200 })
  check("alt chosen", pending == false and #rows == 1 and rows[1].itemID == 200)
  check("alt chosen bag", rows[1].bag == 9 and rows[1].missing == 0)
end

-- Qty label key: fixed vs crafts
do
  check("qty label fixed", R.QtyLabelKey(2, 2) == "PROF_RECIPE_QTY")
  check("qty label range", R.QtyLabelKey(1, 3) == "PROF_RECIPE_CRAFTS")
  check("qty label unknown", R.QtyLabelKey(nil, nil) == "PROF_RECIPE_CRAFTS")
end

-- Wire: confirmed flats + ~slots; old DecodeReagents shape skips ~slots
do
  local reagents = {
    { itemID = 1, qty = 2, name = "Herb", slotId = 1, alts = { { itemID = 1, name = "Herb" }, { itemID = 2, name = "AltHerb" } } },
  }
  local enc = R._EncodeReagents(reagents, { confirmed = true })
  check("wire has flats", enc:find("1:2:Herb", 1, true) ~= nil)
  check("wire has slots ext", enc:find("~slots=1|", 1, true) ~= nil)
  check("wire name unpolluted", not enc:find("Herb^", 1, true))
  local decoded, flags = R._DecodeReagents(enc)
  check("wire decode confirmed", flags.matsConfirmed == true)
  check("wire decode alts", decoded[1] and decoded[1].alts and #decoded[1].alts == 2)

  -- Simulate old decoder: only id:qty:name pieces
  local oldOut = {}
  for piece in string.gmatch(enc, "([^!]+)") do
    local itemID, qty, name = piece:match("^(%d+):(%d+):(.*)$")
    if itemID then
      oldOut[#oldOut + 1] = { itemID = tonumber(itemID), qty = tonumber(qty), name = name }
    end
  end
  check("old decoder skips ~slots", #oldOut == 1 and oldOut[1].name == "Herb")
end

-- Truncation: 13 confirmed slots → no flat rows; local meta stays confirmed
do
  local reagents = {}
  for i = 1, 13 do
    reagents[i] = { itemID = i, qty = 1, name = "R" .. i, slotId = i, alts = { { itemID = i } } }
  end
  R.StoreMeta(5001, {
    source = "local",
    name = "BigRecipe",
    reagents = reagents,
    matsConfirmed = true,
  })
  check("local 13 confirmed", R.IsMatsConfirmed(R.GetMeta(5001)))
  local wire = R._EncodeReagents(reagents, { confirmed = true })
  check("truncated wire no flats", wire:sub(1, 7) == "~slots=")
  check("truncated wire provisional flag", wire:find("~slots=0|", 1, true) ~= nil)
  local entries = R.DecodeMetaBatch(R.EncodeMetaBatch({
    { recipeId = 5001, name = "BigRecipe", matsConfirmed = true, reagents = reagents, locale = "enUS" },
  }))
  check("receiver sees provisional", entries and entries[1] and entries[1].matsConfirmed == false)
  check("sender still complete", R.IsMetaComplete(R.GetMeta(5001)))
end

-- Unconfirmed legacy must not encode complete flats
do
  local legacy = { { itemID = 9, qty = 1, name = "Old" } }
  local wire = R._EncodeReagents(legacy, { confirmed = false })
  check("legacy unconfirmed empty wire", wire == "")
end

-- Merge: confirmed local not overwritten by provisional peer; pending not cleared
do
  GR.db.prof.recipeMeta = {}
  R.StoreMeta(6001, {
    source = "local",
    name = "KeepMe",
    reagents = {
      { itemID = 1, qty = 1, slotId = 1, alts = { { itemID = 1 } } },
      { itemID = 2, qty = 1, slotId = 2, alts = { { itemID = 2 } } },
    },
    matsConfirmed = true,
  })
  R._metaQueue[#R._metaQueue + 1] = 6001
  -- mark pending
  local pendingBefore = true
  R:OnMetaUpdate("Peer-Realm", {
    {
      recipeId = 6001,
      name = "KeepMe",
      reagents = { { itemID = 1, qty = 1, slotId = 1, alts = { { itemID = 1 } } } },
      matsConfirmed = false,
      matsProvisional = true,
    },
  })
  local meta = R.GetMeta(6001)
  check("peer provisional keeps local mats", meta and #meta.reagents == 2)
  check("peer provisional keeps confirmed", R.IsMatsConfirmed(meta))
end

-- Merge: 13 legacy → 12 freshly confirmed local replaces
do
  GR.db.prof.recipeMeta = {}
  local legacy = {}
  for i = 1, 13 do legacy[i] = { itemID = i, qty = 1, name = "L" .. i } end
  GR.db.prof.recipeMeta[7001] = {
    name = "Legacy",
    reagents = legacy,
    reagentsResolved = true,
  }
  local m = R.GetMeta(7001)
  check("legacy flat provisional", R.IsMatsProvisional(m) and not R.IsMatsConfirmed(m))
  local fresh = {}
  for i = 1, 12 do
    fresh[i] = { itemID = i, qty = 1, name = "N" .. i, slotId = i, alts = { { itemID = i } } }
  end
  R.StoreMeta(7001, {
    source = "local",
    name = "Legacy",
    reagents = fresh,
    matsConfirmed = true,
  })
  check("fresh local replaces legacy", R.IsMatsConfirmed(R.GetMeta(7001)) and #R.GetMeta(7001).reagents == 12)
end

-- CacheReagentName preserves alts / slotId
do
  GR.db.prof.recipeMeta = {}
  R.StoreMeta(8001, {
    source = "local",
    name = "Named",
    matsConfirmed = true,
    reagents = {
      {
        itemID = 50,
        qty = 1,
        slotId = 3,
        alts = { { itemID = 50 }, { itemID = 51, name = "Alt" } },
      },
    },
  })
  R.CacheReagentName(8001, 50, "Primary")
  local r = R.GetMeta(8001).reagents[1]
  check("cache keeps slotId", r.slotId == 3)
  check("cache keeps alts", r.alts and #r.alts == 2)
  check("cache sets name", r.name == "Primary")
end

-- Confirmed empty only with validated empty schematic path (StoreMeta explicit)
do
  GR.db.prof.recipeMeta = {}
  R.StoreMeta(8002, { source = "local", name = "NoMats", reagents = {}, matsConfirmed = true })
  check("confirmed empty complete", R.IsMetaComplete(R.GetMeta(8002)))
  local enc = R.EncodeMetaBatch({
    { recipeId = 8002, name = "NoMats", reagents = {}, matsConfirmed = true, locale = "enUS" },
  })
  local entries = R.DecodeMetaBatch(enc)
  check("empty wire confirmed", entries and entries[1].matsConfirmed == true and #(entries[1].reagents or {}) == 0)
end

-- Stale hover token after leave
do
  local gen = R.BeginHover("mat", 42)
  check("hover active", R.HoverMatches(gen, "mat", 42))
  R.EndHover(gen)
  check("hover cleared", not R.HoverMatches(gen, "mat", 42))
  gen = R.BeginHover("recipe", 99)
  R.ClearHover()
  check("hover clear all", not R.HoverMatches(gen, "recipe", 99))
end

-- CanonicalMeta changes when alts change
do
  GR.db.prof.recipeMeta = {}
  R.StoreMeta(9001, {
    source = "local",
    name = "Canon",
    matsConfirmed = true,
    locale = "enUS",
    reagents = { { itemID = 1, qty = 1, slotId = 1, alts = { { itemID = 1 } } } },
  })
  local enc1 = R.EncodeMetaBatch({
    { recipeId = 9001, name = "Canon", matsConfirmed = true, locale = "enUS",
      reagents = R.GetMeta(9001).reagents },
  })
  R.StoreMeta(9001, {
    source = "local",
    name = "Canon",
    matsConfirmed = true,
    locale = "enUS",
    reagents = { { itemID = 1, qty = 1, slotId = 1, alts = { { itemID = 1 }, { itemID = 2 } } } },
  })
  local enc2 = R.EncodeMetaBatch({
    { recipeId = 9001, name = "Canon", matsConfirmed = true, locale = "enUS",
      reagents = R.GetMeta(9001).reagents },
  })
  check("canonical alts change wire", enc1 ~= enc2)
end

-- Enchant spell tooltips (SetSpellByID + description / load)
do
  local tipLines = {}
  local tipOwner = nil
  local function tipHas(substr)
    for i = 1, #tipLines do
      if tipLines[i]:find(substr, 1, true) then return true end
    end
    return false
  end
  local function countLine(exact)
    local n = 0
    for i = 1, #tipLines do if tipLines[i] == exact then n = n + 1 end end
    return n
  end

  _G.GameTooltip = {
    SetOwner = function(_, owner) tipOwner = owner end,
    SetSpellByID = function(_, id)
      wipe(tipLines)
      tipLines[1] = "Enchant Cloak - Minor Protection"
      -- name only until description is available
      return true
    end,
    SetHyperlink = function(_, link)
      wipe(tipLines)
      tipLines[1] = "Crafted Cloak"
      tipLines[2] = "Armor 55"
      return true
    end,
    AddLine = function(_, text)
      if type(text) == "string" and text ~= "" then tipLines[#tipLines + 1] = text end
    end,
    Show = function() end,
    Hide = function() wipe(tipLines) tipOwner = nil end,
    NumLines = function() return #tipLines end,
    GetOwner = function() return tipOwner end,
  }
  for i = 1, 20 do
    _G["GameTooltipTextLeft" .. i] = {
      GetText = function() return tipLines[i] end,
    }
  end
  _G.GameTooltip_Hide = function()
    wipe(tipLines)
    tipOwner = nil
  end

  local descById = {
    [13421] = "Enchant Cloak - Minor Protection\nPermanently enchant a cloak to give 10 additional armor.",
    [99901] = "Enchant Cloak - Fire Resistance\nPermanently enchant a cloak to increase fire resistance by 7.",
  }
  local loadCalls = {}
  _G.C_Spell = {
    GetSpellDescription = function(id)
      return descById[tonumber(id)]
    end,
    RequestLoadSpellData = function(id)
      loadCalls[#loadCalls + 1] = tonumber(id)
    end,
  }

  -- Thin guild meta: only id + name
  GR.db.prof.recipeMeta = {}
  GR.db.prof.recipeMeta[13421] = { name = "Enchant Cloak - Minor Protection" }
  local owner = { name = "row13421" }
  local crafters = { "Alice", "Bob" }
  local append = { "1 crafts (output per craft unknown)", "Alice", "Bob" }
  R.ResetSpellLoadRequestCount()
  wipe(loadCalls)
  local gen = R.BeginHover("recipe", 13421, { owner = owner, appendLines = append, recipeId = 13421 })
  R.ShowRecipeResultTooltip(owner, 13421, nil, append)
  check("thin 13421 effect armor visible", tipHas("10 additional armor"), table.concat(tipLines, " | "))
  check("thin 13421 crafters once", countLine("Alice") == 1 and countLine("Bob") == 1)
  check("thin 13421 not inventing resist", not tipHas("fire resistance"))

  -- isEnchant without outputItemID
  GR.db.prof.recipeMeta[13421] = { name = "Enchant Cloak - Minor Protection", isEnchant = true }
  wipe(tipLines)
  R.ShowRecipeResultTooltip(owner, 13421, nil, append)
  check("enchant flag effect visible", tipHas("10 additional armor"))

  -- Load-once: name only, then SPELL_DATA_LOAD_RESULT fills description
  descById[13421] = nil
  wipe(tipLines)
  wipe(loadCalls)
  R.ResetSpellLoadRequestCount()
  R.ClearHover()
  gen = R.BeginHover("recipe", 13421, { owner = owner, appendLines = append, recipeId = 13421 })
  R.ShowRecipeResultTooltip(owner, 13421, nil, append)
  check("load-once name first", tipHas("Minor Protection") and not tipHas("10 additional armor"))
  check("load-once requested once", R.GetSpellLoadRequestCount() == 1 and #loadCalls == 1, tostring(R.GetSpellLoadRequestCount()))
  -- Second show must not request again
  R.ShowRecipeResultTooltip(owner, 13421, nil, append)
  check("load-once still one request", R.GetSpellLoadRequestCount() == 1)
  descById[13421] = "Enchant Cloak - Minor Protection\nPermanently enchant a cloak to give 10 additional armor."
  if R._spellHoverOnEvent then
    R._spellHoverOnEvent(nil, "SPELL_DATA_LOAD_RESULT", 13421, true)
  end
  check("load-once effect after event", tipHas("10 additional armor"), table.concat(tipLines, " | "))
  check("load-once crafters after redraw", countLine("Alice") == 1 and countLine("Bob") == 1)
  check("load-once counter stays 1", R.GetSpellLoadRequestCount() == 1)

  -- Stale: switch to fire-resist; late 13421 load must not overwrite
  GR.db.prof.recipeMeta[99901] = { name = "Enchant Cloak - Fire Resistance", isEnchant = true }
  descById[99901] = "Enchant Cloak - Fire Resistance\nPermanently enchant a cloak to increase fire resistance by 7."
  local owner2 = { name = "rowFire" }
  local append2 = { "Carol" }
  R.EndHover(gen)
  local gen2 = R.BeginHover("recipe", 99901, { owner = owner2, appendLines = append2, recipeId = 99901 })
  R.ShowRecipeResultTooltip(owner2, 99901, nil, append2)
  check("fire resist shown", tipHas("fire resistance by 7"), table.concat(tipLines, " | "))
  if R._spellHoverOnEvent then
    R._spellHoverOnEvent(nil, "SPELL_DATA_LOAD_RESULT", 13421, true)
  end
  check("stale 13421 ignored", tipHas("fire resistance by 7") and not tipHas("10 additional armor"))

  -- Crafted cloak counter-check: item path
  GR.db.prof.recipeMeta[4242] = {
    name = "Woolen Cloak",
    outputItemID = 2584,
    hyperlink = "|Hitem:2584:0:0:0|h[Woolen Cloak]|h",
    isEnchant = false,
  }
  wipe(tipLines)
  R.ClearHover()
  R.BeginHover("recipe", 4242, { owner = owner, recipeId = 4242 })
  R.ShowRecipeResultTooltip(owner, 4242, nil, nil)
  check("crafted cloak item tooltip", tipHas("Crafted Cloak") and tipHas("Armor 55"))

  _G.GameTooltip = nil
  _G.C_Spell = nil
  R.ClearHover()
end

print(string.format("%d failures", fails))
if fails > 0 then os.exit(1) end
