-- Recipe knowledge scan + guild share (Forever C_TradeSkillUI).
-- Documented APIs: GetProfessionSpells, GetRecipeInfo, GetRecipeSchematic, OpenTradeSkill.
-- No GetAllRecipeIDs on Forever dumps. Scan completeness client-confirmed only with open
-- trade skill + successful GetProfessionSpells. Do not OpenTradeSkill unsolicited.
local GR = AngryMurlocs
local U = GR.Util
local Comm = GR.Comm

local ProfRecipes = GR:NewModule("ProfRecipes")

-- PROFR knowledge wire: v2 adds owner epoch. Decode still accepts legacy v1 (epoch=0).
-- PROFRQ request wire stays version 1 (Comm rejects other request vers).
local PROFR_WIRE_VER = 2
local PROFR_WIRE_VER_LEGACY = 1
local PROFRQ_WIRE_VER = 1
local WIRE_VER = PROFR_WIRE_VER -- export alias for tests / diagnostics
local FLAG_COMPLETE = 1
local MAX_RECIPES = 500
local MAX_RECIPE_ID = 2147483647
local MAX_QTY = 999
local PROFRQ_SEND_CD = 30
local PROFRQ_REPLY_CD = 15
local PROFRMQ_SEND_CD = 20
local PROFRMQ_REPLY_CD = 12
local MAX_META_REQ_IDS = 24
local MAX_META_NAME = 64
local MAX_META_REAGENTS = 12
local META_WIRE_VER = 1
local CAT_WIRE_VER = 1
local META_MAX_ATTEMPTS = 3
local META_BUDGET_SEC = 90
-- Must fit 3 attempts inside META_BUDGET_SEC (spacing ≈ expire, with send CD 20).
local META_PENDING_EXPIRE = 25
local CHAT_SOFT_LIMIT = 240
local REFRESH_MIN_COLLECT = 6
local REFRESH_QUIET = 2.5
-- Hard ceiling: own + staggered relays (24×0.55s) + peer jitter + FRAG drain.
local REFRESH_MAX = 45
local REFRESH_SUMMARY_HOLD = 8
local RELAY_MAX = 24
local RELAY_STAGGER = 0.55
-- Match UI "online" window (Modules/UI.lua PROF_ONLINE_SEC).
local PROF_ONLINE_SEC = 600
local RELAY_OWNER_MAX = 64
-- Rotation cursor: [scopeKey .. "\0" .. profFilter] -> next index (1-based into sorted list).
local relayCursor = {}
local SCAN_INITIAL_DELAY = 0.5
local SCAN_RETRY_DELAY = 0.8
local SCAN_MAX_EXTRA = 2
local INDEX_CACHE = nil
local INDEX_CACHE_SCOPE = nil
local INDEX_CACHE_GEN = 0
local lastMetaReqSend = nil -- nil = never sent
local lastMetaReqReply = nil -- nil = never replied
local pendingMetaReq = {} -- id -> expireAt
local metaQueue = {} -- ordered recipe IDs awaiting peer request
local metaQueueSet = {} -- id -> true
local metaAttempt = {} -- id -> { n = attemptsSent, firstSentAt = number|nil }
-- Independent category request queue (PROFRCQ); timers start on send-ack.
local lastCatReqSend = nil -- nil = never sent
local lastCatReqReply = nil -- nil = never replied
local pendingCatReq = {}
local catQueue = {}
local catQueueSet = {}
local catAttempt = {}
local catGiveUp = {}
local catDrainGen = 0
local catDrainScheduled = false
local catInFlightOp = nil
local replyPolicy = GR.MetaReplyPolicy and GR.MetaReplyPolicy.New() or nil
local replyPolicyGen = 0
local replyDrainScheduled = false
local catReplyOpIds = {} -- operationId -> true (queued category replies)
local metaGiveUp = {} -- id -> true (session)
local metaDrainGen = 0
local metaDrainScheduled = false
local metaInFlightOp = nil -- one logical PROFRMQ while waiting send-ack
local recipeRefreshBusyUntil = 0
local recipeRefreshWhy = nil
local recipeRefreshGen = 0
local recipeRefreshSession = nil -- active settle session
local recipeRefreshSummary = nil -- sticky UI summary after settle
local scanOps = {} -- profKey -> { gen, triesLeft, open }
local pendingLearn = {} -- recipeId -> profKey or true
local pendingLearnGen = 0

local GATHERING_KEYS = {
  herb = true,
  mine = true,
  skin = true,
  fish = true,
  arch = true,
}

local lastReqSend = nil -- nil = never sent
local lastReqReply = nil -- nil = never replied
local lastSentFp = {} -- profKey -> content fingerprint (excludes scanAt)
local emptyFallback = nil -- { gen, playerName, canonKey, used }
local emptyFallbackGen = 0
local catalogOpen = nil -- { playerName, profKey }

local function ProfMod()
  return GR:GetModule("Professions")
end

local function CanonProfKey(key)
  local prof = ProfMod()
  if prof and prof.CanonicalProfKey then
    return prof.CanonicalProfKey(key)
  end
  return key
end

local function Cache()
  local scope = U.GetScopeDB()
  return scope and scope.prof.cache or {}
end

local function EnsureMetaDB()
  if not GR.db then return nil end
  GR.db.prof = GR.db.prof or {}
  GR.db.prof.recipeMeta = GR.db.prof.recipeMeta or {}
  return GR.db.prof.recipeMeta
end

function ProfRecipes.IsGathering(key)
  if key == nil then return false end
  return GATHERING_KEYS[CanonProfKey(key)] == true
end

function ProfRecipes.ClampQty(n)
  n = math.floor(tonumber(n) or 0)
  if n < 1 then return 1 end
  if n > MAX_QTY then return MAX_QTY end
  return n
end

-- Fixed output: crafts = ceil(desired / qtyPer), yield = crafts * qtyPer.
-- Variable/unknown: treat desired as craft count; yield range if min~=max.
function ProfRecipes.ComputeCrafts(desired, qtyMin, qtyMax)
  desired = ProfRecipes.ClampQty(desired)
  qtyMin = tonumber(qtyMin)
  qtyMax = tonumber(qtyMax)
  if qtyMin and qtyMax and qtyMin > 0 and qtyMin == qtyMax then
    local crafts = math.ceil(desired / qtyMin)
    if crafts < 1 then crafts = 1 end
    if crafts > MAX_QTY then crafts = MAX_QTY end
    return {
      mode = "fixed",
      desired = desired,
      crafts = crafts,
      qtyPer = qtyMin,
      yieldMin = crafts * qtyMin,
      yieldMax = crafts * qtyMin,
    }
  end
  local crafts = desired
  local yMin = (qtyMin and qtyMin > 0) and (crafts * qtyMin) or nil
  local yMax = (qtyMax and qtyMax > 0) and (crafts * qtyMax) or yMin
  return {
    mode = (qtyMin and qtyMax and qtyMin > 0) and "range" or "crafts",
    desired = desired,
    crafts = crafts,
    qtyPer = nil,
    yieldMin = yMin,
    yieldMax = yMax,
  }
end

function ProfRecipes.IdsEqual(a, b)
  if a == b then return true end
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  if #a ~= #b then return false end
  for i = 1, #a do
    if tonumber(a[i]) ~= tonumber(b[i]) then return false end
  end
  return true
end

local function SortIds(ids)
  local out = {}
  for i = 1, #(ids or {}) do
    local id = tonumber(ids[i])
    if id and id > 0 and id <= MAX_RECIPE_ID then
      out[#out + 1] = id
    end
  end
  table.sort(out)
  -- dedupe
  local dedup = {}
  local prev
  for i = 1, #out do
    if out[i] ~= prev then
      dedup[#dedup + 1] = out[i]
      prev = out[i]
    end
  end
  return dedup
end

-- Owner generation for PROFR. Survives content rev resets after SV wipe
-- because a wiped DB gets a new WallTime epoch (usually higher).
function ProfRecipes.EnsureOwnerEpoch()
  if not GR.db then return 1 end
  GR.db.prof = GR.db.prof or {}
  local e = tonumber(GR.db.prof.recipeEpoch)
  if not e or e < 1 then
    e = math.floor(tonumber(U.WallTime()) or 0)
    if e < 1 then e = 1 end
    GR.db.prof.recipeEpoch = e
  end
  return e
end

function ProfRecipes.GetOwnerEpoch()
  if not GR.db or not GR.db.prof then return 0 end
  return tonumber(GR.db.prof.recipeEpoch) or 0
end

-- Persisted last published (epoch,rev) per owner/prof so unlearn/relearn cannot
-- republish a weaker PROFR version than peers already hold. Lives under
-- scope.prof.recipeSync.catalogVersions (additive migration via EnsureScopeTable).
local function CatalogEpochBag()
  if not GR.db or not U.GetScopeDB then return nil end
  local scope = U.GetScopeDB()
  if not scope or not scope.prof or not scope.prof.recipeSync then return nil end
  local bag = scope.prof.recipeSync.catalogVersions
  if type(bag) ~= "table" then
    bag = {}
    scope.prof.recipeSync.catalogVersions = bag
  end
  return bag
end

local function CacheOwnerKey(name)
  if not name or name == "" then return nil end
  local prof = GR:GetModule("Professions")
  if prof and prof.ResolveCacheOwner then
    local resolved = prof:ResolveCacheOwner(name)
    if resolved then return resolved end
  end
  return U.NormalizeName(name)
end

-- Highest remembered (epoch,rev) across all catalogVersions keys with the same CharIdentity.
local function MaxCatalogFloor(owner, profKey)
  local bag = CatalogEpochBag()
  if type(bag) ~= "table" or not owner or type(profKey) ~= "string" then return nil end
  local id = U.CharIdentity and U.CharIdentity(owner)
  local bestE, bestR = 0, 0
  local found = false
  for key, perProf in pairs(bag) do
    if type(key) == "string" and type(perProf) == "table" then
      local same = key == owner
        or (id and U.CharIdentity(key) == id)
        or (U.NormalizeName(key) == U.NormalizeName(owner))
      if same then
        local ver = perProf[profKey]
        if type(ver) == "table" then
          local e, r = tonumber(ver.epoch) or 0, tonumber(ver.rev) or 0
          if not found or e > bestE or (e == bestE and r > bestR) then
            bestE, bestR = e, r
            found = true
          end
        end
      end
    end
  end
  if not found then return nil end
  return { epoch = bestE, rev = bestR }
end

function ProfRecipes.RememberCatalogEpoch(owner, profKey, epoch, rev)
  owner = CacheOwnerKey(owner) or U.NormalizeName(owner)
  if not owner or type(profKey) ~= "string" or profKey == "" then return end
  local bag = CatalogEpochBag()
  if not bag then return end
  -- Raise floor from any alias keys, then store under resolved owner.
  local floor = MaxCatalogFloor(owner, profKey)
  epoch = tonumber(epoch) or 0
  rev = tonumber(rev) or 0
  if floor then
    local fe, fr = tonumber(floor.epoch) or 0, tonumber(floor.rev) or 0
    if fe > epoch or (fe == epoch and fr > rev) then
      epoch, rev = fe, fr
    end
  end
  bag[owner] = bag[owner] or {}
  local prev = bag[owner][profKey]
  local pe, pr = 0, 0
  if prev then
    pe = tonumber(prev.epoch) or 0
    pr = tonumber(prev.rev) or 0
  end
  if epoch > pe or (epoch == pe and rev > pr) then
    bag[owner][profKey] = { epoch = epoch, rev = rev }
  end
  -- Collapse alias floors onto the resolved owner.
  local id = U.CharIdentity and U.CharIdentity(owner)
  if id then
    local toDrop = {}
    for key in pairs(bag) do
      if type(key) == "string" and key ~= owner and U.CharIdentity(key) == id then
        toDrop[#toDrop + 1] = key
      end
    end
    for i = 1, #toDrop do
      local lk = toDrop[i]
      local per = bag[lk]
      if type(per) == "table" then
        for pk, ver in pairs(per) do
          if type(pk) == "string" and type(ver) == "table" then
            local cur = bag[owner][pk]
            local ce, cr = tonumber(cur and cur.epoch) or 0, tonumber(cur and cur.rev) or 0
            local ve, vr = tonumber(ver.epoch) or 0, tonumber(ver.rev) or 0
            if ve > ce or (ve == ce and vr > cr) then
              bag[owner][pk] = { epoch = ve, rev = vr }
            end
          end
        end
      end
      bag[lk] = nil
    end
  end
end

function ProfRecipes.BumpCatalogEpochForUnlearn(owner, profKey, prevRec)
  local Logic = GR.RecipeSyncLogic
  local e0 = prevRec and tonumber(prevRec.epoch) or 0
  local r0 = prevRec and tonumber(prevRec.rev) or 0
  local remembered = MaxCatalogFloor(owner, profKey)
  if remembered then
    e0 = math.max(e0, tonumber(remembered.epoch) or 0)
    r0 = math.max(r0, tonumber(remembered.rev) or 0)
  end
  local e1, r1 = 0, 1
  if Logic and Logic.BumpCatalogEpoch then
    e1, r1 = Logic.BumpCatalogEpoch(e0, r0)
  else
    e1, r1 = e0 + 1, 1
  end
  ProfRecipes.RememberCatalogEpoch(owner, profKey, e1, r1)
  return e1, r1
end

-- Drop recipe ownership for professions no longer on a confirmed non-empty list.
-- Empty/missing list does not prove unlearning (incomplete broadcast).
function ProfRecipes.PruneRecipesToProfessionList(recipes, list, owner)
  if type(recipes) ~= "table" then return recipes end
  if type(list) ~= "table" or #list == 0 then return recipes end
  local keep = {}
  for i = 1, #list do
    local p = list[i]
    local key = p and p.key
    if type(key) == "string" and key ~= "" then
      keep[CanonProfKey(key)] = true
    end
  end
  if not next(keep) then return recipes end
  local out = {}
  local removed = false
  for key, rec in pairs(recipes) do
    local canon = CanonProfKey(key)
    if keep[canon] then
      -- Prefer already-canonical bucket key when both exist.
      if out[canon] and key ~= canon then
        -- keep existing canon entry
      else
        out[canon] = rec
      end
      if key ~= canon then removed = true end
    else
      removed = true
      if owner then
        ProfRecipes.BumpCatalogEpochForUnlearn(owner, key, rec)
      end
    end
  end
  if removed then
    ProfRecipes.InvalidateGuildRecipeIndex()
  end
  return out
end

local function ProfessionKeysFromList(list)
  local keys = {}
  if type(list) ~= "table" then return keys end
  for i = 1, #list do
    local key = list[i] and list[i].key
    if type(key) == "string" and key ~= "" then
      keys[CanonProfKey(key)] = true
    end
  end
  return keys
end

local function CurrentScopeKey()
  local guild = U.GuildScopeKey and U.GuildScopeKey()
  if guild then return guild end
  local realm = U.RealmKey and U.RealmKey()
  if realm then return realm .. "::__none__" end
  return nil
end

-- epoch optional; defaults to EnsureOwnerEpoch().
function ProfRecipes.Encode(profKey, rev, scanAt, complete, ids, epoch)
  profKey = tostring(profKey or ""):gsub("[^%w_]", "")
  if profKey == "" then return nil end
  ids = SortIds(ids)
  if #ids > MAX_RECIPES then return nil end
  rev = math.floor(tonumber(rev) or 1)
  if rev < 1 then rev = 1 end
  scanAt = math.floor(tonumber(scanAt) or 0)
  if scanAt < 0 then scanAt = 0 end
  epoch = math.floor(tonumber(epoch) or ProfRecipes.EnsureOwnerEpoch() or 0)
  if epoch < 0 then epoch = 0 end
  local flags = complete and FLAG_COMPLETE or 0
  local parts = {}
  for i = 1, #ids do
    parts[i] = tostring(ids[i])
  end
  -- v2: ver|profKey|epoch|rev|scanAt|flags|count|ids
  return string.format(
    "%d|%s|%d|%d|%d|%d|%d|%s",
    PROFR_WIRE_VER,
    profKey,
    epoch,
    rev,
    scanAt,
    flags,
    #ids,
    table.concat(parts, "+")
  )
end

function ProfRecipes.Decode(rest)
  rest = tostring(rest or ""):gsub("[%c]", "")
  local verNum = tonumber(rest:match("^(%d+)"))
  local ver, profKey, epoch, rev, scanAt, flags, count, idPart
  if verNum == PROFR_WIRE_VER then
    ver, profKey, epoch, rev, scanAt, flags, count, idPart =
      rest:match("^(%d+)|([%w_]+)|(%d+)|(%d+)|(%d+)|(%d+)|(%d+)|(.*)$")
    epoch = tonumber(epoch)
  elseif verNum == PROFR_WIRE_VER_LEGACY then
    ver, profKey, rev, scanAt, flags, count, idPart =
      rest:match("^(%d+)|([%w_]+)|(%d+)|(%d+)|(%d+)|(%d+)|(.*)$")
    epoch = 0
  else
    return nil, "ver"
  end
  if not ver then
    return nil, "format"
  end
  ver = tonumber(ver)
  rev = tonumber(rev)
  scanAt = tonumber(scanAt)
  flags = tonumber(flags) or 0
  count = tonumber(count) or -1
  if not rev or rev < 1 or not scanAt or scanAt < 0 then
    return nil, "fields"
  end
  if not epoch or epoch < 0 then
    epoch = 0
  end
  local ids = {}
  if idPart and idPart ~= "" then
    for piece in string.gmatch(idPart, "([^+]+)") do
      local id = tonumber(piece)
      if not id or id < 1 or id > MAX_RECIPE_ID or id ~= math.floor(id) then
        return nil, "bad_id"
      end
      ids[#ids + 1] = id
      if #ids > MAX_RECIPES then
        return nil, "too_many"
      end
    end
  end
  ids = SortIds(ids)
  if count ~= #ids then
    return nil, "count"
  end
  -- FLAG_COMPLETE is bit0; avoid depending on bit.* for LuaJIT tests.
  local complete = (flags % 2) == 1
  if not complete then
    return nil, "incomplete"
  end
  return {
    ver = ver,
    profKey = CanonProfKey(profKey),
    epoch = epoch,
    rev = rev,
    scanAt = scanAt,
    complete = true,
    ids = ids,
  }
end

function ProfRecipes.GetEntry(playerName, profKey)
  if not playerName or not profKey then return nil end
  local owner = CacheOwnerKey(playerName)
  local entry = owner and Cache()[owner]
  if not entry or type(entry.recipes) ~= "table" then return nil end
  local canon = CanonProfKey(profKey)
  return entry.recipes[canon] or entry.recipes[profKey]
end

function ProfRecipes.GetStatus(playerName, profKey)
  if ProfRecipes.IsGathering(profKey) then
    return "gathering"
  end
  local rec = ProfRecipes.GetEntry(playerName, profKey)
  if not rec then
    return "none"
  end
  -- Failed/partial refresh must stay visible even when a prior confirmed list is kept.
  if rec.partialSeenAt then
    return "partial"
  end
  if rec.complete then
    if not rec.ids or #rec.ids == 0 then
      return "empty"
    end
    return "complete"
  end
  return "partial"
end

local function ReagentHasSlotShape(r)
  if type(r) ~= "table" then return false end
  if tonumber(r.slotId) then return true end
  if type(r.alts) == "table" and #r.alts > 0 then return true end
  return false
end

local function ReagentsHaveSlotShape(reagents)
  if type(reagents) ~= "table" or #reagents == 0 then return false end
  for i = 1, #reagents do
    if ReagentHasSlotShape(reagents[i]) then return true end
  end
  return false
end

local function CopyAlt(a)
  if type(a) ~= "table" then return nil end
  return { itemID = tonumber(a.itemID), name = a.name }
end

local function CopyReagent(r)
  if type(r) ~= "table" then return nil end
  local alts
  if type(r.alts) == "table" then
    alts = {}
    for i = 1, #r.alts do
      local c = CopyAlt(r.alts[i])
      if c and c.itemID then alts[#alts + 1] = c end
    end
  end
  return {
    itemID = tonumber(r.itemID),
    qty = tonumber(r.qty),
    name = r.name,
    slotId = tonumber(r.slotId),
    alts = alts,
    incomplete = r.incomplete and true or nil,
  }
end

local function CopyReagentList(reagents)
  if type(reagents) ~= "table" then return nil end
  local out = {}
  for i = 1, #reagents do
    out[i] = CopyReagent(reagents[i]) or {}
  end
  return out
end

-- Legacy flat SV: reagentsResolved without matsConfirmed / slot shape → provisional.
local function NormalizeMetaMatsFlags(meta)
  if type(meta) ~= "table" then return meta end
  if meta.matsConfirmed == true or meta.matsConfirmed == false then
    return meta
  end
  if meta.reagentsResolved == true then
    if type(meta.reagents) == "table" and #meta.reagents == 0 then
      meta.matsConfirmed = true
    elseif ReagentsHaveSlotShape(meta.reagents) then
      meta.matsConfirmed = true
    else
      meta.matsConfirmed = false
      meta.matsProvisional = true
    end
  end
  return meta
end

function ProfRecipes.GetMeta(recipeId)
  local meta = EnsureMetaDB()
  if not meta then return nil end
  local m = meta[tonumber(recipeId)]
  if m then NormalizeMetaMatsFlags(m) end
  return m
end

local function PickMetaField(new, old)
  if new == nil then return old end
  if type(new) == "string" and new == "" then return old end
  if type(new) == "table" and next(new) == nil and type(old) == "table" and next(old) ~= nil then
    return old
  end
  return new
end

function ProfRecipes.IsMatsConfirmed(meta)
  if type(meta) ~= "table" then return false end
  NormalizeMetaMatsFlags(meta)
  return meta.matsConfirmed == true
end

function ProfRecipes.IsMatsProvisional(meta)
  if type(meta) ~= "table" then return false end
  NormalizeMetaMatsFlags(meta)
  if meta.matsConfirmed == true then return false end
  if meta.matsProvisional == true then return true end
  if type(meta.reagents) == "table" and #meta.reagents > 0 then return true end
  return false
end

-- source: "local" (validated scan) | "peer" | nil (generic / name cache)
function ProfRecipes.StoreMeta(recipeId, info)
  local meta = EnsureMetaDB()
  if not meta or not recipeId or type(info) ~= "table" then return end
  recipeId = tonumber(recipeId)
  if not recipeId then return end
  local prev = meta[recipeId] or {}
  NormalizeMetaMatsFlags(prev)

  local source = info.source
  local incomingConfirmed = info.matsConfirmed == true or info.reagentsResolved == true
  local incomingProvisional = info.matsProvisional == true
    or info.matsConfirmed == false
    or (info.reagentsResolved == false)

  -- Peer provisional must not overwrite confirmed local/peer mats.
  local blockPeerReagents = source == "peer" and incomingProvisional and prev.matsConfirmed == true

  local reagents = info.reagents
  if blockPeerReagents then
    reagents = prev.reagents
  elseif type(reagents) == "table" and #reagents == 0 and type(prev.reagents) == "table" and #prev.reagents > 0
      and not incomingConfirmed then
    reagents = prev.reagents
  elseif reagents == nil then
    reagents = prev.reagents
  elseif type(reagents) == "table" then
    reagents = CopyReagentList(reagents)
  end

  local matsConfirmed = prev.matsConfirmed == true
  local matsProvisional = prev.matsProvisional == true
  if blockPeerReagents then
    -- keep previous confirmation
  elseif source == "local" and incomingConfirmed then
    matsConfirmed = true
    matsProvisional = false
  elseif source == "local" and incomingProvisional then
    matsConfirmed = false
    matsProvisional = true
  elseif source == "peer" and incomingConfirmed then
    matsConfirmed = true
    matsProvisional = false
  elseif source == "peer" and incomingProvisional then
    if not matsConfirmed then
      matsConfirmed = false
      matsProvisional = true
    end
  elseif incomingConfirmed then
    matsConfirmed = true
    matsProvisional = false
  elseif incomingProvisional then
    if not matsConfirmed then
      matsConfirmed = false
      matsProvisional = true
    end
  end

  -- reagentsResolved mirrors matsConfirmed for older call sites / wire fingerprints.
  local reagentsResolved = matsConfirmed and true or nil

  local categoryId = info.categoryId
  if categoryId ~= nil then
    categoryId = tonumber(categoryId)
    if not categoryId or categoryId <= 0 then categoryId = nil end
  else
    categoryId = prev.categoryId
  end
  meta[recipeId] = {
    name = PickMetaField(info.name, prev.name),
    icon = PickMetaField(info.icon, prev.icon),
    qtyMin = info.qtyMin ~= nil and info.qtyMin or prev.qtyMin,
    qtyMax = info.qtyMax ~= nil and info.qtyMax or prev.qtyMax,
    outputItemID = info.outputItemID ~= nil and info.outputItemID or prev.outputItemID,
    recipeType = PickMetaField(info.recipeType, prev.recipeType),
    reagents = reagents,
    reagentsResolved = reagentsResolved,
    matsConfirmed = matsConfirmed and true or false,
    matsProvisional = (not matsConfirmed and matsProvisional) and true or nil,
    hyperlink = PickMetaField(info.hyperlink, prev.hyperlink),
    isEnchant = info.isEnchant ~= nil and info.isEnchant or prev.isEnchant,
    locale = PickMetaField(info.locale, prev.locale),
    categoryId = categoryId,
    categoryName = PickMetaField(info.categoryName, prev.categoryName),
  }
end

-- Complete: name + confirmed mats (empty OK only when matsConfirmed).
function ProfRecipes.IsMetaComplete(meta)
  if type(meta) ~= "table" then return false end
  if not meta.name or meta.name == "" then return false end
  return ProfRecipes.IsMatsConfirmed(meta)
end

-- Desired-amount label for fixed yield; crafts label for range/unknown.
function ProfRecipes.QtyLabelKey(qtyMin, qtyMax)
  qtyMin = tonumber(qtyMin)
  qtyMax = tonumber(qtyMax)
  if qtyMin and qtyMax and qtyMin > 0 and qtyMin == qtyMax then
    return "PROF_RECIPE_QTY"
  end
  return "PROF_RECIPE_CRAFTS"
end

function ProfRecipes.IsItemHyperlink(link)
  return type(link) == "string" and link:find("|Hitem:", 1, true) ~= nil
end

function ProfRecipes.IsEnchantRecipe(meta)
  if type(meta) ~= "table" then return false end
  if meta.isEnchant == true then return true end
  local rt = meta.recipeType
  return rt == 3 or rt == "Enchant"
end

function ProfRecipes.HasCraftedItem(meta)
  if type(meta) ~= "table" then return false end
  if ProfRecipes.IsItemHyperlink(meta.hyperlink) then return true end
  local id = tonumber(meta.outputItemID)
  return id ~= nil and id > 0
end

local hoverActive = nil
local hoverGen = 0
local spellLoadRequestCount = 0
local spellHoverEventFrame = nil

function ProfRecipes.GetSpellLoadRequestCount()
  return spellLoadRequestCount
end

function ProfRecipes.ResetSpellLoadRequestCount()
  spellLoadRequestCount = 0
end

-- opts: owner, appendLines, recipeId, selections
function ProfRecipes.BeginHover(kind, key, opts)
  opts = opts or {}
  hoverGen = hoverGen + 1
  hoverActive = {
    gen = hoverGen,
    kind = kind,
    key = tostring(key or ""),
    owner = opts.owner,
    appendLines = opts.appendLines,
    recipeId = tonumber(opts.recipeId) or tonumber(key),
    selections = opts.selections,
    dataInstanceID = nil,
    loadRequested = false,
  }
  return hoverGen
end

function ProfRecipes.EndHover(gen)
  if hoverActive and hoverActive.gen == gen then
    hoverActive = nil
  end
end

function ProfRecipes.ClearHover()
  hoverActive = nil
end

function ProfRecipes.HoverMatches(gen, kind, key)
  return hoverActive ~= nil
    and hoverActive.gen == gen
    and hoverActive.kind == kind
    and hoverActive.key == tostring(key or "")
end

local function HoverStillValid(h)
  return h ~= nil and hoverActive == h and hoverActive.gen == h.gen
end

local function AppendTooltipLines(lines)
  if type(lines) ~= "table" or not GameTooltip then return end
  local seen = {}
  local n = GameTooltip.NumLines and GameTooltip:NumLines() or 0
  for i = 1, n do
    local fs = _G["GameTooltipTextLeft" .. i]
    local t = fs and fs.GetText and fs:GetText()
    if type(t) == "string" and t ~= "" then seen[t] = true end
  end
  for i = 1, #lines do
    local line = lines[i]
    if type(line) == "string" and line ~= "" and not seen[line] then
      GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true)
      seen[line] = true
    end
  end
end

local function TooltipLineTexts()
  local out = {}
  if not GameTooltip or not GameTooltip.NumLines then return out end
  local n = GameTooltip:NumLines() or 0
  for i = 1, n do
    local fs = _G["GameTooltipTextLeft" .. i]
    local t = fs and fs.GetText and fs:GetText()
    if type(t) == "string" and t ~= "" then out[#out + 1] = t end
  end
  return out
end

local function TooltipContainsText(needle)
  if type(needle) ~= "string" or needle == "" then return false end
  local lines = TooltipLineTexts()
  for i = 1, #lines do
    if lines[i] == needle or lines[i]:find(needle, 1, true) then return true end
  end
  return false
end

local function GetSpellDescriptionText(spellId)
  spellId = tonumber(spellId)
  if not spellId then return nil end
  local cSpell = _G.C_Spell
  if type(cSpell) == "table" and type(cSpell.GetSpellDescription) == "function" then
    local ok, desc = pcall(cSpell.GetSpellDescription, spellId)
    if ok and type(desc) == "string" and desc ~= "" then return desc end
  end
  return nil
end

local function CaptureTooltipDataInstanceID()
  if not GameTooltip then return nil end
  if type(GameTooltip.GetPrimaryTooltipData) == "function" then
    local ok, data = pcall(GameTooltip.GetPrimaryTooltipData, GameTooltip)
    if ok and type(data) == "table" then return data.dataInstanceID end
  end
  if type(GameTooltip.GetTooltipData) == "function" then
    local ok, data = pcall(GameTooltip.GetTooltipData, GameTooltip)
    if ok and type(data) == "table" then return data.dataInstanceID end
  end
  return nil
end

local function RequestSpellLoadOnce(spellId)
  spellId = tonumber(spellId)
  local h = hoverActive
  if not spellId or not h then return false end
  if h.loadRequested then return false end
  local cSpell = _G.C_Spell
  if type(cSpell) ~= "table" or type(cSpell.RequestLoadSpellData) ~= "function" then
    return false
  end
  -- Mark before call so an immediate result cannot double-request.
  h.loadRequested = true
  spellLoadRequestCount = spellLoadRequestCount + 1
  pcall(cSpell.RequestLoadSpellData, spellId)
  return true
end

local RedrawSpellHover -- forward decl

local function EnsureSpellHoverEvents()
  if spellHoverEventFrame then return end
  local f = CreateFrame("Frame")
  spellHoverEventFrame = f
  local onEvent = function(_, event, a1, a2)
    local h = hoverActive
    if not h or h.kind ~= "recipe" then return end
    if event == "SPELL_DATA_LOAD_RESULT" then
      local spellID, success = tonumber(a1), a2
      if not success then return end
      if spellID ~= tonumber(h.recipeId) then return end
      if not HoverStillValid(h) then return end
      if h.owner and GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner() ~= h.owner then
        return
      end
      RedrawSpellHover(h)
    elseif event == "TOOLTIP_DATA_UPDATE" then
      local dataInstanceID = a1
      if h.dataInstanceID == nil or dataInstanceID == nil then return end
      if dataInstanceID ~= h.dataInstanceID then return end
      if not HoverStillValid(h) then return end
      RedrawSpellHover(h)
    end
  end
  f:SetScript("OnEvent", onEvent)
  ProfRecipes._spellHoverOnEvent = onEvent
  if U.SafeRegisterEvent then
    U.SafeRegisterEvent(f, "SPELL_DATA_LOAD_RESULT")
    U.SafeRegisterEvent(f, "TOOLTIP_DATA_UPDATE")
  else
    pcall(function() f:RegisterEvent("SPELL_DATA_LOAD_RESULT") end)
    pcall(function() f:RegisterEvent("TOOLTIP_DATA_UPDATE") end)
  end
end

-- Content fingerprint for send dedup (excludes scanAt).
function ProfRecipes.ContentFingerprint(profKey, ids, complete, epoch)
  ids = SortIds(ids or {})
  local parts = {}
  for i = 1, #ids do parts[i] = tostring(ids[i]) end
  return string.format(
    "%s|%d|%s|%s",
    tostring(profKey or ""),
    complete and 1 or 0,
    tostring(tonumber(epoch) or 0),
    table.concat(parts, "+")
  )
end

local function SkillForPlayer(playerName, profKey)
  local owner = CacheOwnerKey(playerName)
  local entry = owner and Cache()[owner]
  if not entry or type(entry.list) ~= "table" then return nil, nil end
  for i = 1, #entry.list do
    local p = entry.list[i]
    if p and p.key == profKey then
      return p.skill, p.name
    end
  end
  return nil, nil
end

function ProfRecipes.GetSkill(playerName, profKey)
  return SkillForPlayer(playerName, profKey)
end

-- Bag count via GetItemCount / C_Item when present (Forever/Classic).
-- Returns number on success. nil only when no counting API works (unknown — not zero).
-- Successful API with non-number → 0 (item absent / uncached), not "?".
function ProfRecipes.GetBagCount(itemID)
  itemID = tonumber(itemID)
  if not itemID or itemID <= 0 then return nil end

  local function normalize(n)
    if type(n) ~= "number" then return nil end
    if n < 0 then return 0 end
    return n
  end

  local anyApi = false
  local anyOk = false

  local function tryCount(fn, ...)
    if type(fn) ~= "function" then return nil end
    anyApi = true
    local ok, n = pcall(fn, ...)
    if ok then
      anyOk = true
      return normalize(n)
    end
    return nil
  end

  local fn = _G.GetItemCount
  if type(fn) == "function" then
    -- Forever/Classic: numeric id; some builds want includeBank; some accept item:id.
    local v = tryCount(fn, itemID)
    if v ~= nil then return v end
    v = tryCount(fn, itemID, false)
    if v ~= nil then return v end
    v = tryCount(fn, "item:" .. tostring(itemID))
    if v ~= nil then return v end
  end

  local cItem = _G.C_Item
  if type(cItem) == "table" and type(cItem.GetItemCount) == "function" then
    local v = tryCount(cItem.GetItemCount, itemID)
    if v ~= nil then return v end
    v = tryCount(cItem.GetItemCount, itemID, false)
    if v ~= nil then return v end
  end

  -- API answered but without a number → 0 (not in bags), not "?".
  if anyOk then return 0 end
  -- No usable counter, or every call errored.
  return nil
end

-- Resolve display name for an item. Calls GetItemInfo even when uncached so the
-- client queues data; GET_ITEM_INFO_RECEIVED can refresh the UI afterward.
-- knownName: optional previously stored reagent.name from recipeMeta.
function ProfRecipes.ResolveItemName(itemID, knownName)
  itemID = tonumber(itemID)
  if knownName and knownName ~= "" then
    return knownName, true
  end
  if not itemID or itemID <= 0 then
    return nil, false
  end
  local cItem = _G.C_Item
  if type(cItem) == "table" and type(cItem.GetItemNameByID) == "function" then
    local ok, name = pcall(cItem.GetItemNameByID, itemID)
    if ok and type(name) == "string" and name ~= "" then
      return name, true
    end
  end
  if _G.GetItemInfo then
    -- Always call: uncached returns nil but queues GET_ITEM_INFO_RECEIVED.
    local ok, name = pcall(_G.GetItemInfo, itemID)
    if ok and type(name) == "string" and name ~= "" then
      return name, true
    end
  end
  return nil, false
end

-- Persist resolved reagent names into recipeMeta so later opens skip placeholders.
-- Preserves slotId / alts / flags; only fills missing names.
function ProfRecipes.CacheReagentName(recipeId, itemID, name)
  recipeId = tonumber(recipeId)
  itemID = tonumber(itemID)
  if not recipeId or not itemID or not name or name == "" then return end
  local meta = ProfRecipes.GetMeta(recipeId)
  if not meta or type(meta.reagents) ~= "table" then return end
  local changed = false
  local reagents = {}
  for i = 1, #meta.reagents do
    local copy = CopyReagent(meta.reagents[i]) or {}
    if tonumber(copy.itemID) == itemID and (not copy.name or copy.name == "") then
      copy.name = name
      changed = true
    end
    if type(copy.alts) == "table" then
      for j = 1, #copy.alts do
        local a = copy.alts[j]
        if a and tonumber(a.itemID) == itemID and (not a.name or a.name == "") then
          a.name = name
          changed = true
        end
      end
    end
    reagents[i] = copy
  end
  if changed then
    ProfRecipes.StoreMeta(recipeId, { reagents = reagents })
  end
end

-- True when slot has multiple alts and no valid selection yet.
function ProfRecipes.SlotNeedsSelection(r, selections)
  if type(r) ~= "table" then return false end
  local alts = r.alts
  if type(alts) ~= "table" or #alts <= 1 then return false end
  local sid = tonumber(r.slotId)
  local pick = sid and selections and tonumber(selections[sid])
  if not pick then return true end
  for i = 1, #alts do
    if tonumber(alts[i].itemID) == pick then return false end
  end
  return true
end

function ProfRecipes.ResolveSlotItemID(r, selections)
  if type(r) ~= "table" then return nil end
  local alts = r.alts
  local sid = tonumber(r.slotId)
  local pick = sid and selections and tonumber(selections[sid])
  if pick and type(alts) == "table" then
    for i = 1, #alts do
      if tonumber(alts[i].itemID) == pick then return pick, alts[i].name end
    end
  end
  if type(alts) == "table" and #alts > 1 then
    return nil, nil -- multi-alt, unselected
  end
  local itemID = tonumber(r.itemID)
  if itemID then
    local name = r.name
    if type(alts) == "table" and alts[1] then
      name = name or alts[1].name
    end
    return itemID, name
  end
  if type(alts) == "table" and alts[1] then
    return tonumber(alts[1].itemID), alts[1].name
  end
  return nil, nil
end

-- Drop session picks that are no longer valid for current reagents.
function ProfRecipes.SanitizeMatSelections(reagents, selections)
  if type(selections) ~= "table" then return {} end
  local out = {}
  if type(reagents) ~= "table" then return out end
  local bySlot = {}
  for i = 1, #reagents do
    local r = reagents[i]
    local sid = tonumber(r and r.slotId)
    if sid then bySlot[sid] = r end
  end
  for sid, itemID in pairs(selections) do
    sid = tonumber(sid)
    itemID = tonumber(itemID)
    local r = sid and bySlot[sid]
    if r and itemID and not ProfRecipes.SlotNeedsSelection(
      { slotId = sid, alts = r.alts, itemID = r.itemID },
      { [sid] = itemID }
    ) then
      -- valid if pick is in alts or single-item slot
      local ok = false
      if type(r.alts) == "table" then
        for i = 1, #r.alts do
          if tonumber(r.alts[i].itemID) == itemID then ok = true break end
        end
      elseif tonumber(r.itemID) == itemID then
        ok = true
      end
      if ok then out[sid] = itemID end
    end
  end
  return out
end

-- need/bag/missing rows for UI + short missing summary.
-- Aggregates identical itemIDs across slots; selections map dataSlotIndex → itemID.
-- bag nil = unknown inventory (never treat as 0 for "all mats present").
-- Returns rows, missingTotal, firstMissingName, firstMissingQty, allKnown, anyUnknown, selectionPending
function ProfRecipes.ComputeMaterialRows(reagents, crafts, getCountFn, selections)
  crafts = math.max(1, math.floor(tonumber(crafts) or 1))
  getCountFn = getCountFn or ProfRecipes.GetBagCount
  local rows = {}
  local missingTotal = 0
  local firstMissingName
  local firstMissingQty
  local allKnown = true
  local anyUnknown = false
  local selectionPending = false
  if type(reagents) ~= "table" then
    return rows, missingTotal, nil, nil, true, false, false
  end

  local agg = {} -- itemID -> { qty, name, slotIds }
  local order = {}
  for i = 1, #reagents do
    local r = reagents[i]
    if ProfRecipes.SlotNeedsSelection(r, selections) then
      selectionPending = true
      allKnown = false
      anyUnknown = true
    else
      local itemID, knownName = ProfRecipes.ResolveSlotItemID(r, selections)
      local per = tonumber(r and r.qty)
      if r and r.incomplete then
        allKnown = false
        anyUnknown = true
      elseif not itemID or per == nil or per < 0 then
        allKnown = false
        anyUnknown = true
      else
        local e = agg[itemID]
        if not e then
          e = { itemID = itemID, qty = 0, name = knownName }
          agg[itemID] = e
          order[#order + 1] = itemID
        else
          if (not e.name or e.name == "") and knownName then e.name = knownName end
        end
        e.qty = e.qty + per
      end
    end
  end

  if selectionPending then
    -- Still list chosen/default singles for display, but summary stays incomplete.
  end

  for oi = 1, #order do
    local itemID = order[oi]
    local e = agg[itemID]
    local per = e.qty
    local need = per * crafts
    local bag = nil
    if getCountFn then
      local raw = getCountFn(itemID)
      if raw == nil then
        bag = nil
      else
        bag = tonumber(raw)
        if bag and bag < 0 then bag = 0 end
      end
    end
    if bag == nil then
      allKnown = false
      anyUnknown = true
    end
    local missing = nil
    if bag ~= nil then
      missing = need - bag
      if missing < 0 then missing = 0 end
    end
    local name = select(1, ProfRecipes.ResolveItemName(itemID, e.name))
    rows[#rows + 1] = {
      itemID = itemID,
      need = need,
      bag = bag,
      missing = missing,
      name = name,
      unknown = bag == nil,
      selectionPending = selectionPending,
    }
    if missing and missing > 0 then
      missingTotal = missingTotal + missing
      if not firstMissingName then
        firstMissingName = name
        firstMissingQty = missing
      end
    end
  end
  if selectionPending then
    allKnown = false
    anyUnknown = true
  end
  return rows, missingTotal, firstMissingName, firstMissingQty, allKnown, anyUnknown, selectionPending
end

-- Build CraftingReagentInfo list for GetRecipeOutputItemData; nil if any slot lacks real dataSlotIndex.
function ProfRecipes.BuildOutputReagentInfos(reagents, selections)
  if type(reagents) ~= "table" then return nil end
  local list = {}
  for i = 1, #reagents do
    local r = reagents[i]
    local sid = tonumber(r and r.slotId)
    if not sid then return nil end
    if ProfRecipes.SlotNeedsSelection(r, selections) then return nil end
    local itemID = ProfRecipes.ResolveSlotItemID(r, selections)
    local qty = tonumber(r and r.qty)
    if not itemID or not qty or qty < 0 then return nil end
    list[#list + 1] = {
      itemID = itemID,
      dataSlotIndex = sid,
      quantity = qty,
    }
  end
  return list
end

-- Prefer selection-aware GetRecipeOutputItemData.hyperlink; else plain output; else itemID preview.
function ProfRecipes.ResolveOutputHyperlink(recipeId, reagents, selections, meta)
  recipeId = tonumber(recipeId)
  meta = meta or (recipeId and ProfRecipes.GetMeta(recipeId))
  local api = _G.C_TradeSkillUI
  if api and type(api.GetRecipeOutputItemData) == "function" and recipeId then
    local infos = ProfRecipes.BuildOutputReagentInfos(reagents or (meta and meta.reagents), selections)
    if infos and #infos > 0 then
      local ok, out = pcall(api.GetRecipeOutputItemData, recipeId, infos)
      if ok and type(out) == "table" and ProfRecipes.IsItemHyperlink(out.hyperlink) then
        return out.hyperlink, tonumber(out.itemID)
      end
    end
    local ok2, out2 = pcall(api.GetRecipeOutputItemData, recipeId)
    if ok2 and type(out2) == "table" and ProfRecipes.IsItemHyperlink(out2.hyperlink) then
      return out2.hyperlink, tonumber(out2.itemID)
    end
    if ok2 and type(out2) == "table" and tonumber(out2.itemID) then
      -- fall through to ID preview below with this ID
      meta = meta or {}
      if not meta.outputItemID then
        meta = { outputItemID = out2.itemID, hyperlink = out2.hyperlink }
      end
    end
  end
  if meta and ProfRecipes.IsItemHyperlink(meta.hyperlink) then
    return meta.hyperlink, tonumber(meta.outputItemID)
  end
  local outId = meta and tonumber(meta.outputItemID)
  if outId and outId > 0 then
    local cItem = _G.C_Item
    if type(cItem) == "table" and type(cItem.GetItemLink) == "function" then
      local ok, link = pcall(cItem.GetItemLink, outId)
      if ok and ProfRecipes.IsItemHyperlink(link) then return link, outId end
    end
    if type(_G.GetItemInfo) == "function" then
      local ok2, _, itemLink = pcall(_G.GetItemInfo, outId)
      if ok2 and ProfRecipes.IsItemHyperlink(itemLink) then return itemLink, outId end
    end
    return "item:" .. tostring(outId), outId
  end
  return nil, outId
end

-- Show native item tooltip via SetHyperlink; optional appendLines after Show content.
function ProfRecipes.ShowItemTooltip(owner, link, appendLines)
  if not owner or not GameTooltip then return false end
  if not ProfRecipes.IsItemHyperlink(link) and type(link) == "string" and link:match("^item:%d+") then
    link = link -- SetHyperlink accepts item:id
  elseif not ProfRecipes.IsItemHyperlink(link) and type(link) ~= "string" then
    return false
  elseif type(link) == "string" and not ProfRecipes.IsItemHyperlink(link) and not link:match("^item:%d+") then
    return false
  end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, link)
  if not ok then
    GameTooltip_Hide()
    return false
  end
  AppendTooltipLines(appendLines)
  GameTooltip:Show()
  return true
end

-- Native spell tooltip: SetSpellByID first; ProcessInfo only with { tooltipData = data }.
-- Returns true if a tooltip was shown. May request spell load once for the active hover.
function ProfRecipes.ShowSpellTooltip(owner, spellId, appendLines)
  spellId = tonumber(spellId)
  if not owner or not spellId or not GameTooltip then return false end
  EnsureSpellHoverEvents()

  local drawn = false
  if type(GameTooltip.SetSpellByID) == "function" then
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local ok = pcall(GameTooltip.SetSpellByID, GameTooltip, spellId)
    drawn = ok and true or false
    if not ok then GameTooltip_Hide() end
  end

  if not drawn then
    local tipInfo = _G.C_TooltipInfo
    if tipInfo and type(tipInfo.GetSpellByID) == "function" and type(GameTooltip.ProcessInfo) == "function" then
      local ok, data = pcall(tipInfo.GetSpellByID, spellId)
      if ok and type(data) == "table" then
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        -- Forever ProcessInfo expects a wrapper, not bare TooltipData.
        local okProc = pcall(GameTooltip.ProcessInfo, GameTooltip, { tooltipData = data })
        drawn = okProc and true or false
        if not okProc then GameTooltip_Hide() end
        if drawn and hoverActive and tonumber(hoverActive.recipeId) == spellId then
          hoverActive.dataInstanceID = data.dataInstanceID or CaptureTooltipDataInstanceID()
        end
      end
    end
  elseif hoverActive and tonumber(hoverActive.recipeId) == spellId then
    hoverActive.dataInstanceID = CaptureTooltipDataInstanceID()
  end

  if not drawn then
    return false
  end

  -- If native tooltip is name-only but client already has description, add once.
  local linesNow = TooltipLineTexts()
  local nameOnly = #linesNow <= 1
  local desc = GetSpellDescriptionText(spellId)
  if nameOnly and desc and not TooltipContainsText(desc) then
    GameTooltip:AddLine(desc, 1, 1, 1, true)
  elseif nameOnly and not desc then
    RequestSpellLoadOnce(spellId)
  end

  AppendTooltipLines(appendLines)
  GameTooltip:Show()
  return true
end

RedrawSpellHover = function(h)
  if not HoverStillValid(h) or not h.owner or not h.recipeId then return end
  ProfRecipes.ShowSpellTooltip(h.owner, h.recipeId, h.appendLines)
end

local function ShowNameMatsFallback(owner, recipeId, meta, appendLines)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:AddLine((meta and meta.name) or tostring(recipeId), 1, 1, 1)
  AppendTooltipLines(appendLines)
  if meta and type(meta.reagents) == "table" then
    for i = 1, #meta.reagents do
      local r = meta.reagents[i]
      local nm = r and (r.name or tostring(r.itemID or "?"))
      local qty = r and r.qty
      if nm and qty then
        GameTooltip:AddLine(string.format("%dx %s", qty, nm), 0.7, 0.7, 0.7)
      end
    end
  end
  GameTooltip:Show()
  return true
end

function ProfRecipes.ShowRecipeResultTooltip(owner, recipeId, selections, appendLines)
  recipeId = tonumber(recipeId)
  if not owner or not recipeId or not GameTooltip then return false end
  local meta = ProfRecipes.GetMeta(recipeId)

  -- Keep redraw context on the active hover for this recipe.
  if hoverActive and hoverActive.kind == "recipe" and hoverActive.key == tostring(recipeId) then
    hoverActive.owner = owner
    hoverActive.selections = selections
    hoverActive.appendLines = appendLines
    hoverActive.recipeId = recipeId
  end

  if ProfRecipes.IsEnchantRecipe(meta) then
    if ProfRecipes.ShowSpellTooltip(owner, recipeId, appendLines) then
      return true
    end
    return ShowNameMatsFallback(owner, recipeId, meta, appendLines)
  end

  if ProfRecipes.HasCraftedItem(meta) then
    local link = select(1, ProfRecipes.ResolveOutputHyperlink(
      recipeId,
      meta and meta.reagents,
      selections,
      meta
    ))
    if link and ProfRecipes.ShowItemTooltip(owner, link, appendLines) then
      return true
    end
  end

  -- Thin guild meta / no crafted item: spell fallback by recipeId.
  if ProfRecipes.ShowSpellTooltip(owner, recipeId, appendLines) then
    return true
  end

  return ShowNameMatsFallback(owner, recipeId, meta, appendLines)
end

function ProfRecipes.InvalidateGuildRecipeIndex()
  INDEX_CACHE = nil
  INDEX_CACHE_SCOPE = nil
  INDEX_CACHE_GEN = INDEX_CACHE_GEN + 1
end

function ProfRecipes.IndexGeneration()
  return INDEX_CACHE_GEN
end

-- Search normalize: lowercase, collapse spaces, fold German umlauts (display unchanged).
function ProfRecipes.NormalizeSearchText(s)
  s = tostring(s or "")
  s = string.lower(s)
  -- German umlauts + ß (including already-upper folded via lower)
  s = s:gsub("ä", "ae"):gsub("ö", "oe"):gsub("ü", "ue"):gsub("ß", "ss")
  s = s:gsub("%s+", " ")
  s = s:match("^%s*(.-)%s*$") or s
  return s
end

local function ParseItemIdFromQuery(token)
  if not token then return nil end
  local id = token:match("^item:(%d+)$")
  if id then return tonumber(id) end
  id = token:match("item:(%d+)")
  if id then return tonumber(id) end
  return nil
end

local function ParseRecipeIdFromQuery(token)
  if not token then return nil end
  local id = token:match("^recipe:(%d+)$")
  return id and tonumber(id) or nil
end

-- Match recipe against user query. Plain text (no Lua patterns). Multi-word = AND.
-- Returns matched, rank (0 exact name/id, 1 other).
function ProfRecipes.MatchRecipeQuery(query, opts)
  opts = opts or {}
  local recipeId = tonumber(opts.recipeId)
  local name = opts.name or ""
  local outputItemID = tonumber(opts.outputItemID)
  local outputName = opts.outputName or ""
  local q = ProfRecipes.NormalizeSearchText(query)
  if q == "" then
    return true, 1
  end

  local exactRecipe = ParseRecipeIdFromQuery(q)
  if exactRecipe then
    if recipeId and recipeId == exactRecipe then
      return true, 0
    end
    return false, 1
  end

  local exactItem = ParseItemIdFromQuery(q)
  if exactItem and not q:find(" ", 1, true) then
    if outputItemID and outputItemID == exactItem then
      return true, 0
    end
    return false, 1
  end

  local tokens = {}
  for tok in string.gmatch(q, "%S+") do
    tokens[#tokens + 1] = tok
  end
  if #tokens == 0 then
    return true, 1
  end

  local nameN = ProfRecipes.NormalizeSearchText(name)
  local outN = ProfRecipes.NormalizeSearchText(outputName)
  local idStr = recipeId and tostring(recipeId) or ""

  for i = 1, #tokens do
    local tok = tokens[i]
    local itemTok = ParseItemIdFromQuery(tok)
    local recipeTok = ParseRecipeIdFromQuery(tok)
    local ok = false
    if recipeTok and recipeId and recipeId == recipeTok then
      ok = true
    elseif itemTok and outputItemID and outputItemID == itemTok then
      ok = true
    elseif tok == idStr then
      ok = true
    elseif nameN:find(tok, 1, true) then
      ok = true
    elseif outN ~= "" and outN:find(tok, 1, true) then
      ok = true
    elseif tonumber(tok) and (idStr:find(tok, 1, true) or (outputItemID and tostring(outputItemID):find(tok, 1, true))) then
      ok = true
    end
    if not ok then
      return false, 1
    end
  end

  local rank = 1
  if nameN == q or idStr == q or (outputItemID and tostring(outputItemID) == q) then
    rank = 0
  end
  return true, rank
end

function ProfRecipes.CountCoverage()
  local cache = Cache()
  local chars, completeCats = {}, 0
  local nChars = 0
  for playerName, entry in pairs(cache) do
    if type(entry) == "table" and type(entry.recipes) == "table" then
      local has = false
      for profKey, rec in pairs(entry.recipes) do
        if type(rec) == "table" and type(rec.ids) == "table" and not ProfRecipes.IsGathering(profKey) then
          has = true
          if rec.complete and not rec.partialSeenAt then
            completeCats = completeCats + 1
          end
        end
      end
      if has and not chars[playerName] then
        chars[playerName] = true
        nChars = nChars + 1
      end
    end
  end
  return nChars, completeCats
end

-- Wall-clock date+time for scan age (not clock-only).
function ProfRecipes.FormatScanStamp(ts)
  ts = tonumber(ts)
  if not ts or ts <= 0 then return "?" end
  if date then
    return date("%Y-%m-%d %H:%M", ts)
  end
  return tostring(ts)
end

-- Snapshot key for request drafts (recipe/receiver/qty/mats).
function ProfRecipes.RequestDraftFingerprint(opts)
  opts = opts or {}
  local player = opts.player and U.NormalizeName(opts.player) or ""
  return table.concat({
    tostring(tonumber(opts.recipeId) or ""),
    tostring(player),
    tostring(opts.profKey or ""),
    tostring(ProfRecipes.ClampQty(opts.desired or 1)),
    (opts.matsBring ~= false) and "1" or "0",
  }, "|")
end

function ProfRecipes.PlayerKnowsRecipe(playerName, profKey, recipeId)
  local rec = ProfRecipes.GetEntry(playerName, profKey)
  if not rec or type(rec.ids) ~= "table" then return false end
  recipeId = tonumber(recipeId)
  for i = 1, #rec.ids do
    if tonumber(rec.ids[i]) == recipeId then return true end
  end
  return false
end

-- Guild-wide unique recipes from received/scanned cache only.
-- Returns sorted list: { recipeId, profKey, crafters = { names... } }
-- Cached until InvalidateGuildRecipeIndex or guild/scope change (not on every keystroke).
function ProfRecipes.BuildGuildRecipeIndex()
  local scopeKey = CurrentScopeKey()
  if INDEX_CACHE and INDEX_CACHE_SCOPE == scopeKey then
    return INDEX_CACHE
  end
  INDEX_CACHE = nil
  INDEX_CACHE_SCOPE = nil
  local cache = Cache()
  local byId = {}
  for playerName, entry in pairs(cache) do
    if type(entry) == "table" and type(entry.recipes) == "table" then
      local active = ProfessionKeysFromList(entry.list)
      local restrict = next(active) ~= nil
      for profKey, rec in pairs(entry.recipes) do
        if type(profKey) == "string"
            and not ProfRecipes.IsGathering(profKey)
            and (not restrict or active[profKey])
            and type(rec) == "table"
            and type(rec.ids) == "table" then
          for i = 1, #rec.ids do
            local id = tonumber(rec.ids[i])
            if id and id > 0 then
              local row = byId[id]
              if not row then
                row = { recipeId = id, profKey = profKey, crafters = {}, _seen = {} }
                byId[id] = row
              elseif not row.profKey then
                row.profKey = profKey
              end
              if not row._seen[playerName] then
                row._seen[playerName] = true
                row.crafters[#row.crafters + 1] = playerName
              end
            end
          end
        end
      end
    end
  end
  local out = {}
  for _, row in pairs(byId) do
    row._seen = nil
    table.sort(row.crafters, function(a, b)
      return string.lower(tostring(a)) < string.lower(tostring(b))
    end)
    out[#out + 1] = row
  end
  table.sort(out, function(a, b)
    local na = ProfRecipes.GetMeta(a.recipeId)
    local nb = ProfRecipes.GetMeta(b.recipeId)
    local sa = string.lower((na and na.name) or tostring(a.recipeId))
    local sb = string.lower((nb and nb.name) or tostring(b.recipeId))
    if sa ~= sb then return sa < sb end
    return (a.recipeId or 0) < (b.recipeId or 0)
  end)
  INDEX_CACHE = out
  INDEX_CACHE_SCOPE = scopeKey
  return out
end

local function SetSelfRecipes(profKey, ids, complete, scanAt)
  local me = U.NormalizeName(U.PlayerName())
  local cache = Cache()
  local entry = cache[me]
  if not entry then
    entry = { list = {}, classFile = U.PlayerClassFile(), time = U.WallTime() }
    cache[me] = entry
  end
  entry.recipes = entry.recipes or {}
  local prev = entry.recipes[profKey]
  ids = SortIds(ids)
  local nowScan = scanAt or U.WallTime()
  local rev = (prev and tonumber(prev.rev) or 0) + 1
  -- A partial mark from an incomplete scan in between (e.g. while crafting to
  -- level a profession) does not make the same list new content.
  if prev and ProfRecipes.IdsEqual(prev.ids, ids) and prev.complete == complete then
    -- Same content: keep rev; only advance scanAt when newer/valid.
    rev = prev.rev or rev
    local prevScan = tonumber(prev.scanAt) or 0
    if nowScan < prevScan then
      nowScan = prevScan
    end
  end
  if not complete and prev and prev.complete and prev.ids then
    -- Incomplete scan must not wipe a confirmed list.
    entry.recipes[profKey] = {
      ids = prev.ids,
      rev = prev.rev or 1,
      scanAt = prev.scanAt,
      recvAt = prev.recvAt,
      complete = true,
      epoch = prev.epoch or ProfRecipes.EnsureOwnerEpoch(),
      partialSeenAt = nowScan,
    }
    ProfRecipes.InvalidateGuildRecipeIndex()
    return entry.recipes[profKey], false
  end
  local epoch = ProfRecipes.EnsureOwnerEpoch()
  local bag = CatalogEpochBag()
  local remembered = bag and bag[me] and bag[me][profKey]
  if remembered then
    local re = tonumber(remembered.epoch) or 0
    if re > epoch then
      epoch = re
      -- New content under a bumped unlearn epoch may restart rev at 1.
      if not (prev and ProfRecipes.IdsEqual(prev.ids, ids) and prev.complete == complete) then
        rev = math.max(rev, tonumber(remembered.rev) or 1)
        if re > (prev and tonumber(prev.epoch) or 0) then
          rev = math.max(1, tonumber(remembered.rev) or 1)
        end
      end
    end
  end
  entry.recipes[profKey] = {
    ids = ids,
    rev = rev,
    scanAt = nowScan,
    recvAt = U.WallTime(),
    complete = complete and true or false,
    epoch = epoch,
    -- Successful write clears prior partial marker.
  }
  ProfRecipes.RememberCatalogEpoch(me, profKey, epoch, rev)
  ProfRecipes.InvalidateGuildRecipeIndex()
  return entry.recipes[profKey], true
end

-- Returns reagents, matsConfirmed, hadSchematicList.
-- Confirmed empty only when reagentSlotSchematics is a valid table with zero required mats.
local function ReagentListFromSchematic(schematic)
  local out = {}
  if not schematic or type(schematic.reagentSlotSchematics) ~= "table" then
    return out, false, false
  end
  local incomplete = false
  for i = 1, #schematic.reagentSlotSchematics do
    local slot = schematic.reagentSlotSchematics[i]
    if slot and slot.required ~= false then
      local qty = tonumber(slot.quantityRequired) or 0
      local reagents = slot.reagents
      local alts = {}
      if type(reagents) == "table" then
        for j = 1, #reagents do
          local rid = reagents[j] and tonumber(reagents[j].itemID)
          if rid and rid > 0 then
            local name = select(1, ProfRecipes.ResolveItemName(rid))
            alts[#alts + 1] = { itemID = rid, name = name }
          end
        end
      end
      local slotId = tonumber(slot.dataSlotIndex)
      if #alts == 0 or qty <= 0 then
        incomplete = true
        out[#out + 1] = {
          slotId = slotId,
          itemID = nil,
          qty = qty > 0 and qty or nil,
          name = nil,
          alts = alts,
          incomplete = true,
        }
      else
        out[#out + 1] = {
          slotId = slotId,
          itemID = alts[1].itemID,
          qty = qty,
          name = alts[1].name,
          alts = alts,
        }
      end
    end
  end
  return out, not incomplete, true
end

local QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local function ValidIcon(icon)
  if icon == nil or icon == false or icon == 0 or icon == "" then return nil end
  if icon == QUESTION_ICON then return nil end
  return icon
end

local function ItemIconFromID(itemID)
  itemID = tonumber(itemID)
  if not itemID or itemID <= 0 then return nil end
  if GetItemIcon then
    local ok, tex = pcall(GetItemIcon, itemID)
    if ok then
      local v = ValidIcon(tex)
      if v then return v end
    end
  end
  if GetItemInfo then
    local ok, _, _, _, _, _, _, _, _, texture = pcall(GetItemInfo, itemID)
    if ok then
      local v = ValidIcon(texture)
      if v then return v end
    end
  end
  return nil
end

-- Resolve display icon for a recipe (Forever: prefer output item / spell texture).
-- Returns icon, outputItemID (outputItemID may be nil).
function ProfRecipes.ResolveRecipeIcon(recipeId, recipeInfo, schematic)
  recipeId = tonumber(recipeId)
  local outputItemID = schematic and schematic.outputItemID
  local icon = ValidIcon(recipeInfo and recipeInfo.icon)
    or ValidIcon(schematic and schematic.icon)

  local api = _G.C_TradeSkillUI
  if (not icon or not outputItemID) and api and api.GetRecipeOutputItemData and recipeId then
    local ok, out = pcall(api.GetRecipeOutputItemData, recipeId)
    if ok and type(out) == "table" then
      if not outputItemID then outputItemID = out.itemID end
      icon = icon or ValidIcon(out.icon) or ItemIconFromID(out.itemID)
    end
  end

  if not icon and outputItemID then
    icon = ItemIconFromID(outputItemID)
  end

  if not icon and recipeId and GetSpellTexture then
    local ok, tex = pcall(GetSpellTexture, recipeId)
    if ok then icon = ValidIcon(tex) end
  end

  return icon or QUESTION_ICON, outputItemID
end

local function CaptureMeta(recipeId, recipeInfo, schematic, opts)
  opts = opts or {}
  local isEnchant = false
  if recipeInfo then
    isEnchant = recipeInfo.isEnchantingRecipe and true or false
  end
  local recipeType = schematic and schematic.recipeType
  if recipeType == 3 or recipeType == "Enchant" then
    isEnchant = true
  end
  local icon, outputItemID = ProfRecipes.ResolveRecipeIcon(recipeId, recipeInfo, schematic)
  if not outputItemID and schematic then
    outputItemID = schematic.outputItemID
  end
  local outputLink = nil
  local apiOut = _G.C_TradeSkillUI
  if apiOut and type(apiOut.GetRecipeOutputItemData) == "function" and recipeId then
    local okOut, outData = pcall(apiOut.GetRecipeOutputItemData, recipeId)
    if okOut and type(outData) == "table" then
      if not outputItemID then outputItemID = outData.itemID end
      if ProfRecipes.IsItemHyperlink(outData.hyperlink) then
        outputLink = outData.hyperlink
      end
    end
  end
  local categoryId = recipeInfo and tonumber(recipeInfo.categoryID)
  if categoryId and categoryId <= 0 then categoryId = nil end
  local categoryName = nil
  if categoryId then
    local api = _G.C_TradeSkillUI
    if api and type(api.GetCategoryInfo) == "function" then
      local ok, cinfo = pcall(api.GetCategoryInfo, categoryId)
      if ok and type(cinfo) == "table" and type(cinfo.name) == "string" and cinfo.name ~= "" then
        categoryName = cinfo.name
      end
    end
  end
  local reagents, matsConfirmed, hadList = {}, false, false
  if opts.schematicOk == true then
    reagents, matsConfirmed, hadList = ReagentListFromSchematic(schematic)
    if not hadList then
      matsConfirmed = false
    end
  elseif schematic then
    reagents = select(1, ReagentListFromSchematic(schematic))
    matsConfirmed = false
  end
  -- Prefer crafted item link; ignore recipe-plan / non-item hyperlinks from recipeInfo.
  local hyperlink = outputLink
  if not hyperlink and recipeInfo and ProfRecipes.IsItemHyperlink(recipeInfo.hyperlink) then
    hyperlink = recipeInfo.hyperlink
  end
  ProfRecipes.StoreMeta(recipeId, {
    source = "local",
    name = (schematic and schematic.name) or (recipeInfo and recipeInfo.name),
    icon = icon,
    qtyMin = schematic and schematic.quantityMin,
    qtyMax = schematic and schematic.quantityMax,
    outputItemID = outputItemID,
    recipeType = recipeType,
    reagents = reagents,
    matsConfirmed = matsConfirmed and true or false,
    matsProvisional = (not matsConfirmed) and true or false,
    reagentsResolved = matsConfirmed and true or false,
    hyperlink = hyperlink,
    isEnchant = isEnchant,
    categoryId = categoryId,
    categoryName = categoryName,
  })
end

local function TS()
  return _G.C_TradeSkillUI
end

local function LookupCategoryName(categoryId)
  categoryId = tonumber(categoryId)
  if not categoryId or categoryId <= 0 then return nil end
  local api = TS()
  if not api or type(api.GetCategoryInfo) ~= "function" then return nil end
  local ok, info = pcall(api.GetCategoryInfo, categoryId)
  if not ok or type(info) ~= "table" then return nil end
  local name = info.name
  if type(name) == "string" and name ~= "" then return name end
  return nil
end

-- Iterate GetProfessions() slots without ipairs holes (nil primary slots).
local function EachProfessionIndex(fn)
  if not GetProfessions or not GetProfessionInfo then return end
  local a, b, c, d, e, f = GetProfessions()
  local slots = { a, b, c, d, e, f }
  for i = 1, 6 do
    if slots[i] then fn(slots[i]) end
  end
end

local function ResolveKeyOrdered(name, parentId, childId, skillLine)
  local prof = ProfMod()
  if not prof then return nil end
  -- Parent first, then child, then skillLine — each probed separately (0 is not valid).
  local ids = {}
  local function push(id)
    id = tonumber(id)
    if id and id > 0 then ids[#ids + 1] = id end
  end
  push(parentId)
  push(childId)
  push(skillLine)
  if prof.ResolveProfessionKey then
    return prof.ResolveProfessionKey(name, ids)
  end
  if prof.KeyFromSkillName then
    return prof.KeyFromSkillName(name)
  end
  return nil
end

local function KeyFromProfessionIndex(idx)
  local name, _, _, _, _, _, skillLine = GetProfessionInfo(idx)
  local key = ResolveKeyOrdered(name, nil, nil, skillLine)
  return key, name, skillLine
end

-- Resolve current open trade skill → profKey + professionID.
local function CurrentProfessionContext()
  local api = TS()
  if not api then return nil end
  local info
  if api.GetChildProfessionInfo then
    local ok, v = pcall(api.GetChildProfessionInfo)
    if ok and type(v) == "table" then info = v end
  end
  if (not info or not info.professionID or info.professionID == 0) and api.GetBaseProfessionInfo then
    local ok, v = pcall(api.GetBaseProfessionInfo)
    if ok and type(v) == "table" then info = v end
  end
  if not info then return nil end
  local name = info.professionName or info.parentProfessionName
  local parentId = info.parentProfessionID
  local childId = info.professionID
  -- Preserve original IDs for GetProfessionSpells / OpenTradeSkill.
  local professionID = (childId and childId > 0 and childId)
    or (parentId and parentId > 0 and parentId)
    or nil
  local key = ResolveKeyOrdered(name, parentId, childId, nil)
  if not key or not professionID then return nil end
  local skillLineID
  if parentId and parentId > 0 and childId and childId > 0 and childId ~= parentId then
    skillLineID = childId
  end
  return {
    profKey = key,
    professionID = professionID,
    skillLineID = skillLineID,
    name = name,
  }
end

local function ContextFromSkillLineList(profKey)
  local api = TS()
  if not api or not api.GetAllProfessionTradeSkillLines or not api.GetProfessionInfoBySkillLineID then
    return nil
  end
  local okLines, lines = pcall(api.GetAllProfessionTradeSkillLines)
  if not okLines or type(lines) ~= "table" then return nil end
  local prof = ProfMod()
  for i = 1, #lines do
    local skillLine = tonumber(lines[i])
    if skillLine and skillLine > 0 then
      local ok, info = pcall(api.GetProfessionInfoBySkillLineID, skillLine)
      if ok and type(info) == "table" then
        local name = info.professionName or info.parentProfessionName
        local key = ResolveKeyOrdered(
          name,
          info.parentProfessionID,
          info.professionID,
          skillLine
        )
        if key == profKey then
          local professionID = (info.professionID and info.professionID > 0 and info.professionID)
            or (info.parentProfessionID and info.parentProfessionID > 0 and info.parentProfessionID)
            or nil
          return {
            profKey = key,
            professionID = professionID,
            skillLineID = skillLine,
            name = name,
          }
        end
      end
    end
  end
  return nil
end

-- Build scan context for a profession key without requiring open UI.
local function ContextForKey(profKey)
  if not profKey then return nil end
  local open = CurrentProfessionContext()
  if open and open.profKey == profKey then
    return open
  end
  local api = TS()
  local found
  EachProfessionIndex(function(idx)
    if found then return end
    local key, name, skillLine = KeyFromProfessionIndex(idx)
    if key ~= profKey then return end
    local professionID
    if api and api.GetProfessionInfoBySkillLineID and skillLine and skillLine > 0 then
      local ok, info = pcall(api.GetProfessionInfoBySkillLineID, skillLine)
      if ok and type(info) == "table" then
        professionID = info.professionID or info.parentProfessionID
        if not skillLine or skillLine == 0 then
          -- keep skillLine from GetProfessionInfo when present
        end
      end
    end
    found = {
      profKey = key,
      professionID = professionID,
      skillLineID = skillLine,
      name = name,
    }
  end)
  if found and ((found.professionID and found.professionID > 0) or (found.skillLineID and found.skillLineID > 0)) then
    return found
  end
  return ContextFromSkillLineList(profKey) or found
end

-- Skip empty tables: Forever often returns {} from GetProfessionSpells.
local function FetchProfessionSpells(api, ctx)
  if not api or not api.GetProfessionSpells or not ctx then return nil end
  local attempts = {}
  if ctx.professionID and ctx.professionID > 0 then
    attempts[#attempts + 1] = { ctx.professionID, ctx.skillLineID }
    attempts[#attempts + 1] = { ctx.professionID }
  end
  if ctx.skillLineID and ctx.skillLineID > 0 then
    attempts[#attempts + 1] = { ctx.skillLineID }
  end
  for i = 1, #attempts do
    local a = attempts[i]
    local ok, spells = pcall(api.GetProfessionSpells, a[1], a[2])
    if ok and type(spells) == "table" and #spells > 0 then
      return spells
    end
  end
  return nil
end

local function SnapshotTradeSkillFilters(api)
  if not api then return nil end
  local snap = {}
  if api.GetShowLearned then
    local ok, v = pcall(api.GetShowLearned)
    if ok then snap.showLearned = v end
  end
  if api.GetShowUnlearned then
    local ok, v = pcall(api.GetShowUnlearned)
    if ok then snap.showUnlearned = v end
  end
  if api.GetOnlyShowMakeableRecipes then
    local ok, v = pcall(api.GetOnlyShowMakeableRecipes)
    if ok then snap.onlyMakeable = v end
  end
  if api.GetOnlyShowSkillUpRecipes then
    local ok, v = pcall(api.GetOnlyShowSkillUpRecipes)
    if ok then snap.onlySkillUp = v end
  end
  if api.GetRecipeItemNameFilter then
    local ok, v = pcall(api.GetRecipeItemNameFilter)
    if ok then snap.nameFilter = v end
  end
  return snap
end

local function RestoreTradeSkillFilters(api, snap)
  if not api or not snap then return false end
  local okAll = true
  local function restore(setter, value)
    if value == nil or not setter then return true end
    local ok = pcall(setter, value)
    if not ok then okAll = false end
    return ok
  end
  restore(api.SetShowLearned, snap.showLearned)
  restore(api.SetShowUnlearned, snap.showUnlearned)
  restore(api.SetOnlyShowMakeableRecipes, snap.onlyMakeable)
  restore(api.SetOnlyShowSkillUpRecipes, snap.onlySkillUp)
  restore(api.SetRecipeItemNameFilter, snap.nameFilter)
  return okAll
end

-- True when every filter we intend to change can be snapshotted for restore.
-- Setter without a readable getter is not mutated silently — refuse filtered complete.
local function CanSafelyMutateFilters(api, snap)
  if not api or not snap then return false end
  if api.SetShowLearned and (not api.GetShowLearned or snap.showLearned == nil) then return false end
  if api.SetShowUnlearned and (not api.GetShowUnlearned or snap.showUnlearned == nil) then return false end
  if api.SetOnlyShowMakeableRecipes and (not api.GetOnlyShowMakeableRecipes or snap.onlyMakeable == nil) then
    return false
  end
  if api.SetOnlyShowSkillUpRecipes and (not api.GetOnlyShowSkillUpRecipes or snap.onlySkillUp == nil) then
    return false
  end
  if api.SetRecipeItemNameFilter and (not api.GetRecipeItemNameFilter or snap.nameFilter == nil) then
    return false
  end
  return true
end

-- Align with Blizzard Forever Professions.SetDefaultFilters (feature-detect only).
-- Returns ok, why. On failure restores snap when possible and does not claim cleared.
local function ApplyScanFilters(api, snap)
  if not api then return false, "no_api" end
  if not CanSafelyMutateFilters(api, snap) then
    return false, "no_snap"
  end

  local function set(fn, ...)
    if not fn then return true end
    local ok = pcall(fn, ...)
    return ok
  end

  if not set(api.SetShowLearned, true) then
    RestoreTradeSkillFilters(api, snap)
    return false, "set_fail"
  end
  if not set(api.SetRecipeItemNameFilter, "") then
    RestoreTradeSkillFilters(api, snap)
    return false, "set_fail"
  end
  if not set(api.SetOnlyShowMakeableRecipes, false) then
    RestoreTradeSkillFilters(api, snap)
    return false, "set_fail"
  end
  if not set(api.SetOnlyShowSkillUpRecipes, false) then
    RestoreTradeSkillFilters(api, snap)
    return false, "set_fail"
  end
  if api.ClearRecipeCategoryFilter then
    if not set(api.ClearRecipeCategoryFilter) then
      RestoreTradeSkillFilters(api, snap)
      return false, "set_fail"
    end
  end

  -- Verify cleared state via getters when present.
  if api.GetShowLearned then
    local ok, v = pcall(api.GetShowLearned)
    if not ok or v ~= true then
      RestoreTradeSkillFilters(api, snap)
      return false, "verify_fail"
    end
  end
  if api.GetRecipeItemNameFilter then
    local ok, v = pcall(api.GetRecipeItemNameFilter)
    if not ok or (type(v) == "string" and v ~= "") then
      RestoreTradeSkillFilters(api, snap)
      return false, "verify_fail"
    end
  end
  if api.GetOnlyShowMakeableRecipes then
    local ok, v = pcall(api.GetOnlyShowMakeableRecipes)
    if not ok or v then
      RestoreTradeSkillFilters(api, snap)
      return false, "verify_fail"
    end
  end
  if api.GetOnlyShowSkillUpRecipes then
    local ok, v = pcall(api.GetOnlyShowSkillUpRecipes)
    if not ok or v then
      RestoreTradeSkillFilters(api, snap)
      return false, "verify_fail"
    end
  end
  return true, "ok"
end

-- Only positively confirmed learned recipes. Missing GetRecipeInfo / learned field
-- is unknown — never treated as learned. Returns ids, unknownCount.
local function CollectLearnedFromIds(api, recipeIds)
  local ids = {}
  local unknown = 0
  if type(recipeIds) ~= "table" then return ids, 0 end
  for i = 1, #recipeIds do
    local recipeId = tonumber(recipeIds[i])
    if recipeId and recipeId > 0 then
      local info
      local infoOk = false
      if api and api.GetRecipeInfo then
        local okInfo, ri = pcall(api.GetRecipeInfo, recipeId)
        if okInfo then
          infoOk = true
          info = ri
        end
      end
      if not infoOk or info == nil then
        unknown = unknown + 1
      elseif info.isDummyRecipe or info.isGatheringRecipe then
        -- skip non-craft entries
      elseif info.learned == true then
        ids[#ids + 1] = recipeId
        local schematic
        local schematicOk = false
        if api.GetRecipeSchematic then
          local okSch, sch = pcall(api.GetRecipeSchematic, recipeId, false)
          if okSch and sch ~= nil then
            schematic = sch
            schematicOk = true
          end
        end
        CaptureMeta(recipeId, info, schematic, { schematicOk = schematicOk })
      elseif info.learned == false then
        -- confirmed unlearned
      else
        -- learned field absent → unknown
        unknown = unknown + 1
      end
    end
  end
  return SortIds(ids), unknown
end

ProfRecipes.CollectLearnedFromIds = function(api, recipeIds)
  return CollectLearnedFromIds(api, recipeIds)
end

-- Forever Blizzard UI uses GetFilteredRecipeIDs when the profession window is open.
-- Second return true only when filters were safely cleared and verified.
local function FetchFilteredRecipeIDs(api)
  if not api or not api.GetFilteredRecipeIDs then return nil, false, "no_api" end
  local snap = SnapshotTradeSkillFilters(api)
  local okApply, whyApply = ApplyScanFilters(api, snap)
  if not okApply then
    return nil, false, whyApply or "filters_fail"
  end
  local ok, recipeIds = pcall(api.GetFilteredRecipeIDs)
  RestoreTradeSkillFilters(api, snap)
  if not ok or type(recipeIds) ~= "table" then
    return nil, false, "fetch_fail"
  end
  return recipeIds, true, "ok"
end

-- Decide whether an empty result may be stored as a confirmed complete list.
function ProfRecipes.ShouldAcceptEmptyComplete(opts)
  opts = opts or {}
  if opts.allowEmptyComplete == true then return true end
  if opts.windowOpen and opts.usedFiltered and opts.filtersCleared then
    return true
  end
  return false
end

-- Scan learned recipes for the currently open trade skill (or given ctx).
-- Returns ids, complete, why.
function ProfRecipes.ScanOpenTradeSkill(ctx)
  local api = TS()
  if not api then
    return nil, false, "no_api"
  end
  if not api.GetProfessionSpells and not api.GetFilteredRecipeIDs then
    return nil, false, "no_api"
  end
  ctx = ctx or CurrentProfessionContext()
  if not ctx then
    return nil, false, "no_ctx"
  end
  if ProfRecipes.IsGathering(ctx.profKey) then
    return {}, true, "gathering"
  end
  if (not ctx.professionID or ctx.professionID == 0) and (not ctx.skillLineID or ctx.skillLineID == 0) then
    return nil, false, "no_ctx"
  end

  local openNow = CurrentProfessionContext()
  local windowOpen = openNow and openNow.profKey == ctx.profKey
  local usedFiltered = false
  local filtersCleared = false
  local filtersFailed = false
  local rawIds

  if windowOpen and api.GetFilteredRecipeIDs then
    local recipeIds, okFiltered = FetchFilteredRecipeIDs(api)
    if okFiltered then
      usedFiltered = true
      filtersCleared = true
      rawIds = recipeIds
    else
      filtersFailed = true
    end
  end

  if not rawIds then
    rawIds = FetchProfessionSpells(api, ctx)
  end

  if not rawIds then
    return nil, false, filtersFailed and "filters_unverified" or "spells_fail"
  end

  local ids, unknown = CollectLearnedFromIds(api, rawIds)

  -- Missing recipe info must not produce a confirmed complete catalogue.
  if unknown and unknown > 0 then
    if #ids == 0 then
      return nil, false, "info_unknown"
    end
    return ids, false, "partial_unknown"
  end

  if filtersFailed then
    -- Unverified filter state: never replace a confirmed list with a subset.
    if #ids == 0 then
      return nil, false, "filters_unverified"
    end
    return ids, false, "filters_unverified"
  end

  if #ids == 0 then
    if ProfRecipes.ShouldAcceptEmptyComplete({
      windowOpen = windowOpen,
      usedFiltered = usedFiltered,
      filtersCleared = filtersCleared,
    }) then
      return ids, true, "ok_empty"
    end
    -- Do not fake a confirmed empty list while Alchemy UI clearly has recipes.
    return nil, false, "empty_suspect"
  end

  return ids, true, usedFiltered and "ok_filtered" or "ok"
end

local function ClearPendingLearnForCatalog(profKey, ids, complete)
  if not complete or not profKey then return end
  local have = {}
  for i = 1, #(ids or {}) do
    local id = tonumber(ids[i])
    if id then have[id] = true end
  end
  for id, key in pairs(pendingLearn) do
    if (key == true or key == profKey) and have[id] then
      pendingLearn[id] = nil
    end
  end
end

local function PendingLearnMissing(profKey, ids)
  local have = {}
  for i = 1, #(ids or {}) do
    local id = tonumber(ids[i])
    if id then have[id] = true end
  end
  for id, key in pairs(pendingLearn) do
    if (key == true or key == profKey) and not have[id] then
      return true
    end
  end
  return false
end

function ProfRecipes.NotePendingLearn(recipeId, profKey)
  recipeId = tonumber(recipeId)
  if not recipeId or recipeId <= 0 then return end
  pendingLearn[recipeId] = profKey or true
end

function ProfRecipes.HasPendingLearn(recipeId)
  recipeId = tonumber(recipeId)
  return recipeId and pendingLearn[recipeId] ~= nil
end

function ProfRecipes.IsConfirmedCompleteWhy(why)
  return why == "ok" or why == "ok_filtered" or why == "ok_empty" or why == "gathering"
end

function ProfRecipes:ApplyLocalScan(profKey, ids, complete, opts)
  if not profKey or ProfRecipes.IsGathering(profKey) then return end
  opts = opts or {}
  -- The game lists recipes in its own order; the stored list is sorted by ID.
  -- Compare like with like, or every scan looks like new content.
  ids = SortIds(ids or {})
  -- Never commit an empty "complete" list unless explicitly allowed (true empty after filtered clear).
  if complete and (not ids or #ids == 0) and not opts.allowEmptyComplete then
    complete = false
  end
  local prev = ProfRecipes.GetEntry(U.NormalizeName(U.PlayerName()), profKey)
  -- Ignore the partial mark here: incomplete and complete scans alternate while
  -- crafting, and the same confirmed list must not count as a new capture.
  local prevComplete = prev and prev.complete
  local prevIds = prev and prev.ids
  local contentChanged = not prev
      or (prevComplete ~= (complete and true or false))
      or not ProfRecipes.IdsEqual(prevIds, ids or {})
  local firstCapture = complete and (not prevComplete)
  local entry = SetSelfRecipes(profKey, ids or {}, complete and true or false, U.WallTime())
  if complete then
    ClearPendingLearnForCatalog(profKey, ids or {}, true)
  end
  GR:SendMessage("PROF_RECIPES_CHANGED", U.NormalizeName(U.PlayerName()), profKey)
  if complete and ids and #ids > 0 and not opts.skipBroadcast then
    self:BroadcastProfession(profKey, false)
  end
  -- Status log on first complete capture or real content change (not every list event).
  -- Manual refresh with unchanged data is handled by ProfRecipePanel refresh messages.
  if complete and (firstCapture or contentChanged) then
    if ids and #ids > 0 then
      U.Status(string.format(U.L("PROF_RECIPE_CAPTURED"), #ids))
    elseif opts.allowEmptyComplete and (firstCapture or contentChanged) then
      U.Status(U.L("PROF_RECIPE_REFRESH_OK_EMPTY"))
    end
  end
  return entry, contentChanged, firstCapture
end

local function ApplyScanResult(self, profKey, ids, complete, why, opts)
  opts = opts or {}
  if ids == nil then return false, why, profKey, false end
  if complete and #ids == 0 and why ~= "gathering" and why ~= "ok_empty" then
    return false, "empty_suspect", profKey, false
  end
  self:ApplyLocalScan(profKey, ids, complete, {
    allowEmptyComplete = (why == "ok_empty" or why == "gathering"),
    skipBroadcast = opts.skipBroadcast,
    manualRefresh = opts.manualRefresh,
  })
  local confirmed = complete and ProfRecipes.IsConfirmedCompleteWhy(why)
  return true, why, profKey, confirmed
end

-- Scan currently open trade skill (event path).
function ProfRecipes:ScanAndStore(opts)
  local ctx = CurrentProfessionContext()
  if not ctx then return false, "no_ctx" end
  local ids, complete, why = ProfRecipes.ScanOpenTradeSkill(ctx)
  return ApplyScanResult(self, ctx.profKey, ids, complete, why, opts)
end

-- Scan a specific profession key (catalog refresh). Prefer open-window filtered list.
function ProfRecipes:ScanProfession(profKey, opts)
  if not profKey then return false, "no_key" end
  if ProfRecipes.IsGathering(profKey) then
    return false, "gathering"
  end
  local open = CurrentProfessionContext()
  local ctx
  if open and open.profKey == profKey then
    ctx = open
  else
    ctx = ContextForKey(profKey)
  end
  if not ctx then return false, "no_ctx" end
  if ctx.profKey ~= profKey then
    return false, "wrong_prof"
  end
  local ids, complete, why = ProfRecipes.ScanOpenTradeSkill(ctx)
  return ApplyScanResult(self, profKey, ids, complete, why, opts)
end

function ProfRecipes:BroadcastProfession(profKey, force, opts)
  opts = opts or {}
  local db = GR.db
  if not db or not db.privacy.shareProfessions then return false, "privacy" end
  if not IsInGuild or not IsInGuild() then return false, "no_guild" end
  if not profKey or ProfRecipes.IsGathering(profKey) then return false, "gathering" end
  local me = U.NormalizeName(U.PlayerName())
  local rec = ProfRecipes.GetEntry(me, profKey)
  if not rec or not rec.complete then return false, "incomplete" end
  local epoch = tonumber(rec.epoch) or ProfRecipes.EnsureOwnerEpoch()
  local encoded = ProfRecipes.Encode(profKey, rec.rev, rec.scanAt, true, rec.ids, epoch)
  if not encoded then return false, "encode" end
  local fp = ProfRecipes.ContentFingerprint(profKey, rec.ids, true, epoch)
  if not force and lastSentFp[profKey] == fp then return false, "unchanged" end
  local sendOpts = nil
  if opts.scopeKey ~= nil then
    sendOpts = { scopeKey = opts.scopeKey }
  end
  if Comm:Send("PROFR|" .. encoded, "data", "prof", sendOpts) then
    lastSentFp[profKey] = fp
    return true, "sent"
  end
  return false, "send_fail"
end

-- Relay a cached peer catalog as PROFRO. Always pass epoch or 0 (never omit).
function ProfRecipes:RelayProfession(owner, profKey, opts)
  opts = opts or {}
  local db = GR.db
  if not db or not db.privacy.shareProfessions then return false, "privacy" end
  if not IsInGuild or not IsInGuild() then return false, "no_guild" end
  if not owner or U.IsSelfName(owner) then return false, "self" end
  if not profKey or ProfRecipes.IsGathering(profKey) then return false, "gathering" end
  local rec = ProfRecipes.GetEntry(owner, profKey)
  if not rec or not rec.complete then return false, "incomplete" end
  local epoch = tonumber(rec.epoch) or 0
  local encoded = ProfRecipes.Encode(profKey, rec.rev, rec.scanAt, true, rec.ids, epoch)
  if not encoded then return false, "encode" end
  local ownerWire = tostring(owner):gsub("|", "")
  if ownerWire == "" or #ownerWire > RELAY_OWNER_MAX then return false, "owner" end
  local payload = "PROFRO|" .. ownerWire .. "|" .. encoded
  local sendOpts = nil
  if opts.scopeKey ~= nil then
    sendOpts = { scopeKey = opts.scopeKey }
  end
  if Comm:Send(payload, "data", "prof", sendOpts) then
    return true, "sent"
  end
  return false, "send_fail"
end

function ProfRecipes:ListCompleteProfessionKeys()
  local me = U.NormalizeName(U.PlayerName())
  local entry = Cache()[me]
  local out = {}
  if not entry or type(entry.recipes) ~= "table" then return out end
  local active = ProfessionKeysFromList(entry.list)
  local restrict = next(active) ~= nil
  local order = ProfMod() and ProfMod().ProfessionKeys and ProfMod().ProfessionKeys() or {}
  local seen = {}
  for i = 1, #order do
    local key = order[i]
    local rec = entry.recipes[key]
    if rec and rec.complete and not ProfRecipes.IsGathering(key)
        and (not restrict or active[key]) then
      out[#out + 1] = key
      seen[key] = true
    end
  end
  for key, rec in pairs(entry.recipes) do
    if not seen[key] and rec and rec.complete and not ProfRecipes.IsGathering(key)
        and (not restrict or active[key]) then
      out[#out + 1] = key
    end
  end
  return out
end

function ProfRecipes:BroadcastAll(force, opts)
  local keys = self:ListCompleteProfessionKeys()
  for i = 1, #keys do
    self:BroadcastProfession(keys[i], force, opts)
  end
  return #keys
end

local function ScopeStillValid(scopeKey)
  if not scopeKey or scopeKey == "" then return false end
  local cur = U.GuildScopeKey and U.GuildScopeKey()
  return cur == scopeKey
end

-- Push each complete profession list with delay so Comm queue drains cleanly.
-- Returns number of professions scheduled. opts.scopeKey required for reply waves.
function ProfRecipes:BroadcastAllStaggered(force, interval, opts)
  opts = opts or {}
  local keys = self:ListCompleteProfessionKeys()
  if #keys == 0 then return 0 end
  interval = tonumber(interval) or 0.55
  if interval < 0.5 then interval = 0.5 end
  local scopeKey = opts.scopeKey
  for i = 1, #keys do
    local key = keys[i]
    local delay = (i - 1) * interval
    local function sendOne()
      if not ProfRecipes.enabled then return end
      if scopeKey and not ScopeStillValid(scopeKey) then return end
      ProfRecipes:BroadcastProfession(key, force, opts)
    end
    if delay <= 0 then
      sendOne()
    else
      C_Timer.After(delay, sendOne)
    end
  end
  return #keys
end

-- After own reply: stagger PROFRO for rotated offline peer catalogs.
function ProfRecipes:ScheduleRelayWave(profKeyFilter, scopeKey, startDelay)
  if not scopeKey or not ScopeStillValid(scopeKey) then return 0 end
  if not GR.db or not GR.db.privacy.shareProfessions then return 0 end
  local candidates = ProfRecipes.ListRelayCandidates(profKeyFilter)
  local window = ProfRecipes.TakeRelayWindow(candidates, scopeKey, profKeyFilter)
  if #window == 0 then return 0 end
  startDelay = tonumber(startDelay) or 0
  if startDelay < 0 then startDelay = 0 end
  for i = 1, #window do
    local item = window[i]
    local delay = startDelay + (i - 1) * RELAY_STAGGER
    local owner, profKey = item.owner, item.profKey
    local function sendOne()
      if not ProfRecipes.enabled then return end
      if not ScopeStillValid(scopeKey) then return end
      if not GR.db or not GR.db.privacy.shareProfessions then return end
      if ProfRecipes.IsPeerOnlineForRelay(owner) then return end
      ProfRecipes:RelayProfession(owner, profKey, { scopeKey = scopeKey })
    end
    if delay <= 0 then
      sendOne()
    else
      C_Timer.After(delay, sendOne)
    end
  end
  return #window
end

function ProfRecipes:NoteCatalogOpen(playerName, profKey)
  if not playerName or not profKey then
    catalogOpen = nil
    return
  end
  catalogOpen = {
    playerName = U.NormalizeName(playerName),
    profKey = CanonProfKey(profKey),
  }
end

function ProfRecipes:NoteCatalogClose()
  catalogOpen = nil
  emptyFallbackGen = emptyFallbackGen + 1
  emptyFallback = nil
end

function ProfRecipes:CancelEmptyFallback()
  emptyFallbackGen = emptyFallbackGen + 1
  emptyFallback = nil
end

local function CatalogStillOpen(playerName, canonKey)
  if not catalogOpen then return false end
  if catalogOpen.profKey ~= canonKey then return false end
  if playerName and catalogOpen.playerName ~= U.NormalizeName(playerName) then
    return false
  end
  return true
end

local function ScheduleEmptyFallback(playerName, canonKey)
  if not playerName or not canonKey or canonKey == "" then return end
  if emptyFallback and emptyFallback.used then return end
  emptyFallbackGen = emptyFallbackGen + 1
  local gen = emptyFallbackGen
  emptyFallback = {
    gen = gen,
    playerName = U.NormalizeName(playerName),
    canonKey = canonKey,
    used = false,
  }
  C_Timer.After(PROFRQ_SEND_CD + 0.05, function()
    local pend = emptyFallback
    if not pend or pend.gen ~= gen or pend.used then return end
    if not ProfRecipes.enabled then return end
    if not CatalogStillOpen(pend.playerName, pend.canonKey) then return end
    local rec = ProfRecipes.GetEntry(pend.playerName, pend.canonKey)
    if rec and rec.complete then
      emptyFallback = nil
      return
    end
    pend.used = true
    lastReqSend = U.Now()
    Comm:Send("PROFRQ|" .. tostring(PROFRQ_WIRE_VER) .. "|", "ctrl", "sync")
  end)
end

-- Test hooks (CLI only).
function ProfRecipes:_ScheduleEmptyFallbackForTest(playerName, canonKey)
  ScheduleEmptyFallback(playerName, CanonProfKey(canonKey))
end

function ProfRecipes:_HasEmptyFallbackForTest()
  return emptyFallback ~= nil
end

function ProfRecipes:RequestAll(profKey, force, opts)
  opts = opts or {}
  if not IsInGuild or not IsInGuild() then return false, "no_guild" end
  local now = U.Now()
  if not force and lastReqSend and (now - lastReqSend) < PROFRQ_SEND_CD then
    return false, "cooldown"
  end
  local wireKey = ""
  local canon = nil
  if profKey and tostring(profKey) ~= "" then
    canon = CanonProfKey(profKey)
    wireKey = canon
    local playerName = opts.playerName
    if playerName then
      local owner = CacheOwnerKey(playerName)
      local entry = owner and Cache()[owner]
      local prof = ProfMod()
      if prof and prof.WireRequestKey then
        wireKey = prof.WireRequestKey(entry, canon) or canon
      end
      if opts.noteOpen ~= false then
        ProfRecipes:NoteCatalogOpen(playerName, canon)
      end
    end
  end
  lastReqSend = now
  local body = tostring(PROFRQ_WIRE_VER) .. "|" .. tostring(wireKey or "")
  local ok = Comm:Send("PROFRQ|" .. body, "ctrl", "sync")
  if ok and canon and opts.playerName and wireKey ~= "" then
    ScheduleEmptyFallback(opts.playerName, canon)
  end
  return ok and true or false, ok and "sent" or "send_fail"
end

function ProfRecipes:RequestProfession(profKey, force, opts)
  if type(force) == "table" then
    opts = force
    force = opts.force
  end
  opts = opts or {}
  return self:RequestAll(profKey, force, opts)
end

-- User-clicked "Refresh recipes". Opens trade skill if needed for self.
-- Returns ok, why (for UI feedback).
function ProfRecipes:RefreshProfession(profKey, opts)
  opts = opts or {}
  if not profKey then return false, "no_key" end
  if ProfRecipes.IsGathering(profKey) then return false, "gathering" end

  -- Prefer explicit remote flag; never treat self as remote.
  local remote = opts.remote == true
  if opts.playerName and U.IsSelfName(opts.playerName) then
    remote = false
  end

  if remote then
    local ok, why = self:RequestProfession(profKey, true, {
      playerName = opts.playerName,
    })
    return ok, why
  end

  local scanOpts = { skipBroadcast = true, manualRefresh = true }
  local ok, why, _, confirmed = self:ScanProfession(profKey, scanOpts)
  if ok then
    if why == "ok_empty" then
      return true, "ok_empty"
    end
    if confirmed and why ~= "ok_empty" then
      -- One send path for manual refresh (fingerprint-gated).
      self:BroadcastProfession(profKey, false)
    end
    return true, why
  end

  local function DelayedRescan(delay)
    C_Timer.After(delay or 0.8, function()
      if not ProfRecipes.enabled then return end
      local ok2, why2, _, conf2 = ProfRecipes:ScanProfession(profKey, scanOpts)
      if ok2 and conf2 and why2 ~= "ok_empty" then
        ProfRecipes:BroadcastProfession(profKey, false)
      end
      GR:SendMessage("PROF_RECIPE_REFRESH_DONE", profKey, ok2, why2 or why)
    end)
  end

  -- Window already open but scan empty/failed: wait a tick for filter list rebuild.
  if why == "empty_suspect" or why == "spells_fail" then
    local open = CurrentProfessionContext()
    if open and open.profKey == profKey then
      DelayedRescan(0.6)
      return true, "retrying"
    end
  end

  -- Solicited refresh: open profession window, then scan after list loads.
  if why == "no_ctx" or why == "spells_fail" or why == "no_api" or why == "empty_suspect" then
    local opened = self:TryOpenTradeSkillForKey(profKey)
    if not opened then
      if why == "empty_suspect" then
        return false, "empty_suspect"
      end
      return false, why == "no_api" and "no_api" or "open_fail"
    end
    DelayedRescan(0.8)
    return true, "opening"
  end
  return false, why
end

-- provenance: "direct" (live PROFR, wire sender == owner) or "relay" (PROFRO).
function ProfRecipes:OnRecipeUpdate(sender, data, provenance)
  if not data or not data.profKey or not data.complete then return end
  data.profKey = CanonProfKey(data.profKey)
  if ProfRecipes.IsGathering(data.profKey) then return end
  provenance = provenance or "direct"
  local cache = Cache()
  local profMod = GR:GetModule("Professions")
  local owner = (profMod and profMod.ResolveCacheOwner and profMod:ResolveCacheOwner(sender)) or sender
  local entry = cache[owner]
  if not entry then
    entry = { list = {}, time = U.WallTime() }
    cache[owner] = entry
  end
  -- Confirmed non-empty profession list: reject ownership for dropped professions.
  local active = ProfessionKeysFromList(entry.list)
  if next(active) and not active[data.profKey] then
    return
  end
  entry.recipes = entry.recipes or {}
  local prev = entry.recipes[data.profKey]
  local incomingEpoch = tonumber(data.epoch) or 0
  if incomingEpoch < 0 then incomingEpoch = 0 end
  local incomingRev = tonumber(data.rev) or 0
  -- Floor from unlearn/relearn (or prior accept) even when the cache row was cleared.
  -- Max across CharIdentity aliases so ResolveCacheOwner cannot bypass the floor.
  do
    local floor = MaxCatalogFloor(owner, data.profKey)
    local Logic = GR.RecipeSyncLogic
    if floor and Logic and Logic.CompareVersion then
      if Logic.CompareVersion(floor, { epoch = incomingEpoch, rev = incomingRev }) > 0 then
        return -- older than remembered minimum generation
      end
    end
  end
  local prevEpoch = prev and tonumber(prev.epoch) or 0
  if prev and prev.complete and incomingEpoch < prevEpoch then
    return -- older owner generation
  end
  local newerEpoch = incomingEpoch > prevEpoch
  if prev and prev.complete and not newerEpoch and tonumber(prev.rev) and tonumber(data.rev)
      and data.rev < prev.rev then
    return -- stale revision within same generation
  end
  local incomingScan = tonumber(data.scanAt)
  if incomingScan and incomingScan < 0 then incomingScan = nil end
  if prev and prev.complete and not newerEpoch and ProfRecipes.IdsEqual(prev.ids, data.ids)
      and tonumber(prev.rev) == tonumber(data.rev) then
    -- Same content/rev/epoch: advance scanAt when newer; never roll it back.
    if incomingScan then
      local stored = tonumber(prev.scanAt) or 0
      if incomingScan > stored then
        prev.scanAt = incomingScan
      end
    end
    prev.epoch = prevEpoch
    prev.recvAt = U.WallTime()
    -- Receipt only. Content did not change, so the guild index stays valid.
    GR:SendMessage("PROF_RECIPES_ACK", owner, data.profKey)
    if ProfRecipes.QueueCatalogResolve then
      ProfRecipes.QueueCatalogResolve(data.ids, owner)
    end
    return
  end
  -- Same epoch+rev, divergent IDs: owner-direct may correct; relay keeps existing.
  if prev and prev.complete and not newerEpoch
      and tonumber(prev.rev) == tonumber(data.rev)
      and not ProfRecipes.IdsEqual(prev.ids, data.ids) then
    if provenance == "relay" then
      return
    end
  end
  entry.recipes[data.profKey] = {
    ids = data.ids,
    rev = data.rev,
    scanAt = incomingScan or data.scanAt or 0,
    recvAt = U.WallTime(),
    complete = true,
    epoch = incomingEpoch,
  }
  ProfRecipes.RememberCatalogEpoch(owner, data.profKey, incomingEpoch, incomingRev)
  if emptyFallback and emptyFallback.canonKey == data.profKey then
    local open = catalogOpen
    local pend = emptyFallback.playerName
    local sameOwner = pend and (
      pend == owner
      or pend == U.NormalizeName(owner)
      or (U.CharIdentity(pend) ~= nil and U.CharIdentity(pend) == U.CharIdentity(owner))
    )
    if open and open.profKey == data.profKey
        and sameOwner
        and open.playerName == pend then
      ProfRecipes:CancelEmptyFallback()
    end
  end
  ProfRecipes.InvalidateGuildRecipeIndex()
  GR:SendMessage("PROF_RECIPES_CHANGED", owner, data.profKey)
  if ProfRecipes.QueueCatalogResolve then
    ProfRecipes.QueueCatalogResolve(data.ids, owner)
  end
end

-- Raw PROFRO owner field before NormalizeName.
function ProfRecipes.ParseRelayOwner(raw)
  raw = tostring(raw or "")
  if raw == "" or #raw > RELAY_OWNER_MAX then
    return nil, "owner"
  end
  if raw:find("[%c|]") then
    return nil, "owner"
  end
  local owner = U.NormalizeName(raw)
  if not owner or owner == "" then
    return nil, "owner"
  end
  return owner
end

function ProfRecipes.IsPeerOnlineForRelay(owner)
  if not owner or U.IsSelfName(owner) then return true end
  if not Comm or not Comm.PeerAge then return false end
  local age = Comm:PeerAge(owner)
  return age ~= nil and age <= PROF_ONLINE_SEC
end

local function RelayCursorKey(scopeKey, profKey)
  return tostring(scopeKey or "") .. "\0" .. tostring(profKey or "")
end

-- Sorted list of { owner, profKey, rec } for offline peers' complete catalogs.
function ProfRecipes.ListRelayCandidates(profKeyFilter)
  local cache = Cache()
  local out = {}
  local filter = (profKeyFilter and profKeyFilter ~= "") and CanonProfKey(profKeyFilter) or nil
  for owner, entry in pairs(cache) do
    if type(owner) == "string" and entry and type(entry.recipes) == "table"
        and not U.IsSelfName(owner)
        and not ProfRecipes.IsPeerOnlineForRelay(owner) then
      for profKey, rec in pairs(entry.recipes) do
        local canon = CanonProfKey(profKey)
        if rec and rec.complete and not ProfRecipes.IsGathering(canon)
            and (not filter or canon == filter) then
          out[#out + 1] = { owner = owner, profKey = canon, rec = rec }
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.owner ~= b.owner then return a.owner < b.owner end
    return a.profKey < b.profKey
  end)
  return out
end

function ProfRecipes.TakeRelayWindow(candidates, scopeKey, profKeyFilter)
  local n = #candidates
  if n == 0 then return {} end
  local key = RelayCursorKey(scopeKey, profKeyFilter)
  local start = relayCursor[key] or 1
  if start < 1 or start > n then start = 1 end
  local take = math.min(RELAY_MAX, n)
  local window = {}
  for i = 0, take - 1 do
    local idx = ((start - 1 + i) % n) + 1
    window[#window + 1] = candidates[idx]
  end
  relayCursor[key] = ((start - 1 + take) % n) + 1
  return window
end

-- Build whisper/request text (no auto-send).
-- opts.L optional override for tests; defaults to U.L.
function ProfRecipes.BuildRequestText(opts)
  opts = opts or {}
  local L = opts.L or function(key) return U.L(key) end
  local qty = ProfRecipes.ClampQty(opts.desired or 1)
  local meta = opts.meta or {}
  local calc = ProfRecipes.ComputeCrafts(qty, meta.qtyMin, meta.qtyMax)
  local itemLabel = opts.link or meta.hyperlink or meta.name or opts.name or "?"
  local matsBring = opts.matsBring ~= false
  local matsPhrase
  if matsBring then
    matsPhrase = opts.matsBringPhrase or L("PROF_RECIPE_MATS_BRING")
  else
    matsPhrase = opts.matsOfferPhrase or L("PROF_RECIPE_MATS_OFFER")
  end

  local body
  if meta.isEnchant then
    body = string.format(L("PROF_RECIPE_REQ_CRAFTS"), calc.crafts, itemLabel, matsPhrase)
  elseif calc.mode == "fixed" then
    if calc.yieldMin ~= calc.desired then
      body = string.format(
        L("PROF_RECIPE_REQ_CRAFTS_YIELD"),
        calc.crafts, itemLabel, calc.yieldMin, matsPhrase
      )
    else
      body = string.format(L("PROF_RECIPE_REQ_FIXED"), calc.desired, itemLabel, matsPhrase)
    end
  elseif calc.mode == "range" and calc.yieldMin and calc.yieldMax then
    body = string.format(
      L("PROF_RECIPE_REQ_RANGE"),
      calc.crafts, itemLabel, calc.yieldMin, calc.yieldMax, matsPhrase
    )
  else
    body = string.format(L("PROF_RECIPE_REQ_CRAFTS"), calc.crafts, itemLabel, matsPhrase)
  end

  -- Soft trim without breaking |H links
  if #body > CHAT_SOFT_LIMIT then
    local linkStart, linkEnd = body:find("|H.-|h.-|h")
    if not (linkStart and linkEnd and linkEnd < CHAT_SOFT_LIMIT) then
      local nameOnly = meta.name or opts.name or "?"
      if calc.mode == "fixed" and calc.yieldMin == calc.desired then
        body = string.format(L("PROF_RECIPE_REQ_FIXED"), calc.desired, nameOnly, matsPhrase)
      else
        body = string.format(L("PROF_RECIPE_REQ_CRAFTS"), calc.crafts, nameOnly, matsPhrase)
      end
    end
    if #body > CHAT_SOFT_LIMIT then
      body = body:sub(1, CHAT_SOFT_LIMIT)
    end
  end
  return body, calc
end

function ProfRecipes:TryOpenTradeSkillForKey(profKey)
  local api = TS()
  if not api or not api.OpenTradeSkill then return false end
  local skillLine
  EachProfessionIndex(function(idx)
    if skillLine then return end
    local key, _, sl = KeyFromProfessionIndex(idx)
    if key == profKey and sl and sl > 0 then
      skillLine = sl
    end
  end)
  if not skillLine then
    local ctx = ContextFromSkillLineList(profKey)
    skillLine = ctx and ctx.skillLineID
  end
  if not skillLine or skillLine <= 0 then return false end
  local ok, result = pcall(api.OpenTradeSkill, skillLine)
  -- Some clients return nil on success; treat non-false as opened.
  return ok and result ~= false
end

local function AbortScanOps()
  for key, op in pairs(scanOps) do
    if op then op.gen = (op.gen or 0) + 1 end
    scanOps[key] = nil
  end
end

local function AbortRefreshSession()
  recipeRefreshGen = recipeRefreshGen + 1
  recipeRefreshSession = nil
  recipeRefreshBusyUntil = 0
  if recipeRefreshWhy == "requesting" then
    recipeRefreshWhy = nil
  end
end

local function AbortMetaDrain()
  metaDrainGen = metaDrainGen + 1
  metaDrainScheduled = false
  if metaInFlightOp and Comm and Comm.PurgeByOperation then
    Comm:PurgeByOperation(metaInFlightOp)
  end
  metaInFlightOp = nil
end

local function AbortCategoryDrain()
  catDrainGen = catDrainGen + 1
  catDrainScheduled = false
  if catInFlightOp and Comm and Comm.PurgeByOperation then
    Comm:PurgeByOperation(catInFlightOp)
  end
  catInFlightOp = nil
  for opId in pairs(catReplyOpIds) do
    if Comm and Comm.PurgeByOperation then Comm:PurgeByOperation(opId) end
  end
  wipe(catReplyOpIds)
  if replyPolicy and GR.MetaReplyPolicy then
    GR.MetaReplyPolicy.Reset(replyPolicy)
  end
  replyPolicyGen = replyPolicyGen + 1
  replyDrainScheduled = false
end

function ProfRecipes.AbortAllBackgroundWork()
  AbortScanOps()
  AbortRefreshSession()
  AbortMetaDrain()
  AbortCategoryDrain()
  wipe(pendingMetaReq)
  wipe(metaQueue)
  wipe(metaQueueSet)
  wipe(metaAttempt)
  wipe(metaGiveUp)
  wipe(pendingCatReq)
  wipe(catQueue)
  wipe(catQueueSet)
  wipe(catAttempt)
  wipe(catGiveUp)
  wipe(pendingLearn)
  ProfRecipes.AbortResolveQueue()
end

local INCOMPLETE_SCAN_WHY = {
  empty_suspect = true,
  partial_unknown = true,
  info_unknown = true,
  spells_fail = true,
  filters_unverified = true,
}

local function ScanOpStillOpen(profKey)
  local open = CurrentProfessionContext()
  return open and open.profKey == profKey
end

local function FinishScanOpIfDone(profKey, gen, ok, why, ids, confirmed)
  local op = scanOps[profKey]
  if not op or op.gen ~= gen then return end
  local pendingMissing = PendingLearnMissing(profKey, ids)
  if confirmed and not pendingMissing then
    scanOps[profKey] = nil
    return
  end
  if not ScanOpStillOpen(profKey) then
    scanOps[profKey] = nil
    return
  end
  if (op.triesLeft or 0) <= 0 then
    scanOps[profKey] = nil
    return
  end
  -- Keep retrying for incomplete OR complete-but-missing-pending.
  if not ok or INCOMPLETE_SCAN_WHY[why] or (confirmed and pendingMissing) or not confirmed then
    op.triesLeft = op.triesLeft - 1
    local nextGen = gen
    C_Timer.After(SCAN_RETRY_DELAY, function()
      local cur = scanOps[profKey]
      if not ProfRecipes.enabled or not cur or cur.gen ~= nextGen then return end
      if not ScanOpStillOpen(profKey) then
        scanOps[profKey] = nil
        return
      end
      local ok2, why2, _, conf2 = ProfRecipes:ScanAndStore()
      local ctx = CurrentProfessionContext()
      local ids2 = nil
      if ctx and ctx.profKey == profKey then
        local rec = ProfRecipes.GetEntry(U.NormalizeName(U.PlayerName()), profKey)
        ids2 = rec and rec.ids
      end
      FinishScanOpIfDone(profKey, nextGen, ok2, why2, ids2, conf2)
    end)
    return
  end
  scanOps[profKey] = nil
end

function ProfRecipes:BeginScanOp(profKey, opts)
  opts = opts or {}
  if not profKey then return end
  local prev = scanOps[profKey]
  local gen = (prev and prev.gen or 0) + 1
  scanOps[profKey] = {
    gen = gen,
    triesLeft = opts.triesLeft or SCAN_MAX_EXTRA,
  }
  local delay = opts.delay or SCAN_INITIAL_DELAY
  C_Timer.After(delay, function()
    local cur = scanOps[profKey]
    if not ProfRecipes.enabled or not cur or cur.gen ~= gen then return end
    if not ScanOpStillOpen(profKey) then
      scanOps[profKey] = nil
      return
    end
    local ok, why, _, confirmed = ProfRecipes:ScanAndStore()
    local rec = ProfRecipes.GetEntry(U.NormalizeName(U.PlayerName()), profKey)
    FinishScanOpIfDone(profKey, gen, ok, why, rec and rec.ids, confirmed)
  end)
end

local function NoteRefreshPair(session, sender, profKey)
  if not session or not sender or not profKey then return end
  local key = tostring(sender) .. "\0" .. tostring(profKey)
  if session.pairSet[key] then return end
  session.pairSet[key] = true
  session.pairs[#session.pairs + 1] = key
  if not session.memberSet[sender] then
    session.memberSet[sender] = true
    session.nMembers = (session.nMembers or 0) + 1
  end
  session.nCats = (session.nCats or 0) + 1
end

local function CatalogTransferInFlight()
  return Comm and Comm.HasOpenFrag and Comm:HasOpenFrag()
end

local function ScheduleRefreshSettleCheck(gen)
  local function tick()
    local sess = recipeRefreshSession
    if not sess or sess.gen ~= gen or recipeRefreshWhy ~= "requesting" then return end
    local now = U.Now()
    local elapsed = now - sess.startedAt
    local quiet = (sess.lastRecv > 0) and (now - sess.lastRecv) or 0
    local have = (sess.nCats or 0) > 0
    local fragOpen = CatalogTransferInFlight()
    local done = false
    if elapsed >= REFRESH_MAX then
      done = true
    elseif fragOpen then
      -- Defer early no_response / quiet settle while a FRAG catalog is reassembling.
      done = false
    elseif have and elapsed >= REFRESH_MIN_COLLECT and quiet >= REFRESH_QUIET then
      done = true
    elseif (not have) and elapsed >= REFRESH_MIN_COLLECT then
      -- No replies and no open FRAG → no_response at min collect.
      done = true
    end
    if done then
      if have then
        ProfRecipes:MarkRecipeRefreshDone("done", {
          members = sess.nMembers or 0,
          catalogs = sess.nCats or 0,
        })
      else
        ProfRecipes:MarkRecipeRefreshDone("no_response")
      end
      return
    end
    local nextIn = 0.5
    local untilMax = REFRESH_MAX - elapsed
    if fragOpen then
      nextIn = math.max(0.1, math.min(0.5, untilMax))
    elseif have then
      local untilQuiet = REFRESH_QUIET - quiet
      local untilMin = REFRESH_MIN_COLLECT - elapsed
      nextIn = math.max(0.1, math.min(untilMax, math.max(untilQuiet, untilMin)))
    else
      nextIn = math.max(0.1, math.min(untilMax, REFRESH_MIN_COLLECT - elapsed))
    end
    C_Timer.After(nextIn, tick)
  end
  C_Timer.After(0.5, tick)
end

function ProfRecipes:OnEnable()
  if self.enabled then return end
  self.enabled = true
  EnsureMetaDB()

  GR:BindMessage(self, "PROF_RECIPE_UPDATE", function(_, sender, data, provenance)
    if U.IsSelfName(sender) then return end
    local sess = recipeRefreshSession
    local filterKey = sess and sess.profKey
    local accept = true
    if filterKey and filterKey ~= "" and data and data.profKey and data.profKey ~= filterKey then
      accept = false
    end
    ProfRecipes:OnRecipeUpdate(sender, data, provenance)
    if accept and recipeRefreshWhy == "requesting" and sess and data and data.profKey and data.complete then
      -- Count only after accept into cache (OnRecipeUpdate may reject).
      local owner = CacheOwnerKey(sender) or sender
      local entry = Cache()[owner]
      local rec = entry and entry.recipes and entry.recipes[data.profKey]
      if rec and rec.complete then
        NoteRefreshPair(sess, owner, data.profKey)
        sess.lastRecv = U.Now()
      end
    end
  end)

  GR:BindMessage(self, "PROF_RECIPE_REQUEST", function(_, sender, profKey)
    local now = U.Now()
    if lastReqReply and (now - lastReqReply) < PROFRQ_REPLY_CD then return end
    local scopeKey = U.GuildScopeKey and U.GuildScopeKey()
    if not scopeKey or scopeKey == "" then return end
    if not GR.db or not GR.db.privacy.shareProfessions then return end
    lastReqReply = now
    -- Old peers may request legacy keys (couture); reply with canonical catalogs.
    local filter = (profKey and profKey ~= "") and CanonProfKey(profKey) or nil
    C_Timer.After(1 + math.random() * 4, function()
      if not ProfRecipes.enabled then return end
      if not ScopeStillValid(scopeKey) then return end
      if not GR.db or not GR.db.privacy.shareProfessions then return end
      local opts = { scopeKey = scopeKey }
      local ownN = 0
      if filter then
        if ProfRecipes:BroadcastProfession(filter, true, opts) then
          ownN = 1
        end
      else
        ownN = ProfRecipes:BroadcastAllStaggered(true, RELAY_STAGGER, opts) or 0
      end
      -- Relays after own block (ownN * stagger), still scoped to request guild.
      local relayStart = ownN > 0 and (ownN * RELAY_STAGGER) or 0
      ProfRecipes:ScheduleRelayWave(filter, scopeKey, relayStart)
    end)
  end)

  GR:BindMessage(self, "PROF_RECIPE_META_REQUEST", function(_, sender, ids)
    if U.IsSelfName(sender) then return end
    local scopeKey = U.GuildScopeKey and U.GuildScopeKey()
    local gen = replyPolicyGen
    C_Timer.After(0.4 + math.random() * 1.2, function()
      if not ProfRecipes.enabled then return end
      if gen ~= replyPolicyGen then return end
      if U.GuildScopeKey and U.GuildScopeKey() ~= scopeKey then return end
      ProfRecipes:OnMetaRequest(sender, ids)
    end)
  end)

  GR:BindMessage(self, "PROF_RECIPE_CATEGORY_REQUEST", function(_, sender, ids)
    if U.IsSelfName(sender) then return end
    local scopeKey = U.GuildScopeKey and U.GuildScopeKey()
    local gen = replyPolicyGen
    C_Timer.After(0.4 + math.random() * 1.2, function()
      if not ProfRecipes.enabled then return end
      if gen ~= replyPolicyGen then return end
      if U.GuildScopeKey and U.GuildScopeKey() ~= scopeKey then return end
      ProfRecipes:OnCategoryRequest(sender, ids)
    end)
  end)

  GR:BindMessage(self, "PROF_RECIPE_META_UPDATE", function(_, sender, entries)
    if U.IsSelfName(sender) then return end
    ProfRecipes:OnMetaUpdate(sender, entries)
  end)

  GR:BindMessage(self, "PROF_RECIPE_CATEGORY_UPDATE", function(_, sender, entries)
    if U.IsSelfName(sender) then return end
    ProfRecipes:OnCategoryUpdate(sender, entries)
  end)

  GR:BindMessage(self, "SHARE_PROF_CHANGED", function()
    -- Privacy off: PurgeDisallowed drops prof replies; requests stay (foundation §3).
    if Comm and Comm.PurgeDisallowed then Comm:PurgeDisallowed() end
    if GR.db and GR.db.privacy.shareProfessions then
      ProfRecipes:BroadcastAll(true)
    end
  end)

  GR:BindMessage(self, "PRIVACY_CHANGED", function()
    if Comm and Comm.PurgeDisallowed then Comm:PurgeDisallowed() end
  end)

  GR:BindMessage(self, "GUILD_UPDATE", function()
    wipe(lastSentFp)
    wipe(relayCursor)
    ProfRecipes:CancelEmptyFallback()
    ProfRecipes:NoteCatalogClose()
    local prof = ProfMod()
    if prof and prof.MigrateActiveScopeKeys then
      prof:MigrateActiveScopeKeys()
    end
    ProfRecipes.AbortAllBackgroundWork()
    -- Derived index must not outlive the active guild scope.
    ProfRecipes.InvalidateGuildRecipeIndex()
  end)

  local f = CreateFrame("Frame")
  self._eventFrame = f
  U.SafeRegisterEvent(f, "TRADE_SKILL_SHOW")
  U.SafeRegisterEvent(f, "TRADE_SKILL_LIST_UPDATE")
  U.SafeRegisterEvent(f, "TRADE_SKILL_CLOSE")
  U.SafeRegisterEvent(f, "NEW_RECIPE_LEARNED")
  f:SetScript("OnEvent", function(_, event, arg1)
    if not ProfRecipes.enabled then return end
    if event == "TRADE_SKILL_CLOSE" then
      AbortScanOps()
      return
    end
    if event == "NEW_RECIPE_LEARNED" then
      local recipeId = tonumber(arg1)
      local ctx = CurrentProfessionContext()
      ProfRecipes.NotePendingLearn(recipeId, ctx and ctx.profKey)
    end
    local ctx = CurrentProfessionContext()
    if not ctx or not ctx.profKey then return end
    -- Profession switch: bump other ops.
    for key, op in pairs(scanOps) do
      if key ~= ctx.profKey and op then
        op.gen = (op.gen or 0) + 1
        scanOps[key] = nil
      end
    end
    -- Coalesce into one op per profession.
    if scanOps[ctx.profKey] then return end
    ProfRecipes:BeginScanOp(ctx.profKey)
  end)
end

function ProfRecipes:OnDisable()
  if not self.enabled then return end
  self.enabled = false
  ProfRecipes.AbortAllBackgroundWork()
  GR:UnbindMessages(self)
  GR:ReleaseEventFrame(self._eventFrame)
  self._eventFrame = nil
end

local function SanitizeMetaName(s)
  s = tostring(s or ""):gsub("[%c|;^=!]", "")
  if #s > MAX_META_NAME then s = s:sub(1, MAX_META_NAME) end
  return s
end

-- Soft per-recipe reagents budget inside the 20k PROFRM batch.
local MAX_REAGENT_WIRE_CHARS = 1800

local function EncodeSlotExt(reagents, wireComplete)
  local flag = wireComplete and "1" or "0"
  local parts = {}
  for i = 1, #reagents do
    local r = reagents[i]
    local sid = tonumber(r and r.slotId)
    local qty = tonumber(r and r.qty) or 0
    local ids = {}
    if type(r.alts) == "table" and #r.alts > 0 then
      for j = 1, #r.alts do
        local id = tonumber(r.alts[j].itemID)
        if id and id > 0 then ids[#ids + 1] = tostring(id) end
      end
    else
      local id = tonumber(r and r.itemID)
      if id and id > 0 then ids[1] = tostring(id) end
    end
    if #ids > 0 and qty > 0 and not (r and r.incomplete) then
      parts[#parts + 1] = string.format(
        "%s:%d:%s",
        sid and tostring(sid) or "",
        qty,
        table.concat(ids, "/")
      )
    end
  end
  -- Use + between slots (batch records already use ;).
  return "~slots=" .. flag .. "|" .. table.concat(parts, "+")
end

local function EncodeFlatReagents(reagents)
  local parts = {}
  for i = 1, #reagents do
    local r = reagents[i]
    local itemID = tonumber(r and r.itemID) or 0
    local qty = tonumber(r and r.qty) or 0
    local name = SanitizeMetaName(r and r.name)
    if itemID > 0 and qty > 0 and not (r and r.incomplete) then
      parts[#parts + 1] = string.format("%d:%d:%s", itemID, qty, name)
    end
  end
  return parts
end

-- opts.confirmed: local mats are confirmed complete (scan).
-- Full flats only when confirmed and under budget; else provisional ~slots only (no false-complete flats).
local function EncodeReagents(reagents, opts)
  opts = opts or {}
  if type(reagents) ~= "table" then return "" end
  local confirmed = opts.confirmed == true

  if #reagents == 0 then
    if confirmed then return "~empty" end
    return ""
  end

  -- Never emit complete-looking flats from unconfirmed / legacy data.
  if not confirmed then
    if ReagentsHaveSlotShape(reagents) then
      return EncodeSlotExt(reagents, false)
    end
    return ""
  end

  local flats = EncodeFlatReagents(reagents)
  local canFull = #flats <= MAX_META_REAGENTS and #flats == #reagents
  if canFull then
    local flatStr = table.concat(flats, "!")
    local ext = EncodeSlotExt(reagents, true)
    local combined = (#flatStr > 0) and (flatStr .. "!" .. ext) or ext
    if #combined <= MAX_REAGENT_WIRE_CHARS then
      return combined
    end
  end
  -- Truncated outbound: omit flats so old clients do not see a false-complete list.
  return EncodeSlotExt(reagents, false)
end

local function DecodeSlotExt(body)
  local out = {}
  local flag, rest = body:match("^(%d)|(.*)$")
  if not flag then return out, false end
  local complete = flag == "1"
  if rest and rest ~= "" then
    for slotPiece in string.gmatch(rest, "([^+]+)") do
      local sid, qty, ids = slotPiece:match("^([^:]*):(%d+):(.*)$")
      qty = tonumber(qty)
      sid = (sid and sid ~= "") and tonumber(sid) or nil
      local alts = {}
      if ids then
        for id in string.gmatch(ids, "([^/]+)") do
          local n = tonumber(id)
          if n and n > 0 then alts[#alts + 1] = { itemID = n } end
        end
      end
      if #alts > 0 and qty and qty > 0 then
        out[#out + 1] = {
          slotId = sid,
          itemID = alts[1].itemID,
          qty = qty,
          alts = alts,
        }
      end
    end
  end
  return out, complete
end

-- Returns reagents, flags { matsConfirmed=, matsProvisional= }
local function DecodeReagents(part)
  local out = {}
  local flags = { matsConfirmed = false, matsProvisional = false }
  if not part or part == "" then return out, flags end
  local flatRows = {}
  local slotRows = nil
  local slotComplete = false
  local sawEmpty = false
  for piece in string.gmatch(part, "([^!]+)") do
    if piece == "~empty" then
      sawEmpty = true
      flags.matsConfirmed = true
    elseif piece:sub(1, 7) == "~slots=" then
      slotRows, slotComplete = DecodeSlotExt(piece:sub(8))
      if slotComplete then
        flags.matsConfirmed = true
      else
        flags.matsProvisional = true
      end
    else
      local itemID, qty, name = piece:match("^(%d+):(%d+):(.*)$")
      itemID, qty = tonumber(itemID), tonumber(qty)
      if itemID and qty and itemID > 0 and qty > 0 then
        flatRows[#flatRows + 1] = {
          itemID = itemID,
          qty = qty,
          name = (name and name ~= "") and name or nil,
        }
      end
    end
  end
  if sawEmpty and (not slotRows or #slotRows == 0) and #flatRows == 0 then
    return out, flags
  end
  if slotRows then
    out = slotRows
    -- Merge flat names onto matching itemIDs / alts.
    local nameById = {}
    for i = 1, #flatRows do
      if flatRows[i].name then nameById[flatRows[i].itemID] = flatRows[i].name end
    end
    for i = 1, #out do
      local r = out[i]
      if nameById[r.itemID] then r.name = nameById[r.itemID] end
      if type(r.alts) == "table" then
        for j = 1, #r.alts do
          local a = r.alts[j]
          if a and nameById[a.itemID] then a.name = nameById[a.itemID] end
        end
      end
    end
  else
    out = flatRows
    -- Old-client flats: usable as provisional display, never confirmed.
    if #out > 0 then
      flags.matsConfirmed = false
      flags.matsProvisional = true
    end
  end
  return out, flags
end

-- Wire: ver|id|name|icon|out|qmin|qmax|enchant|locale|reags  (records joined by ;)
function ProfRecipes.EncodeMetaBatch(entries)
  if type(entries) ~= "table" or #entries == 0 then return nil end
  local parts = {}
  local n = math.min(#entries, MAX_META_REQ_IDS)
  for i = 1, n do
    local e = entries[i]
    local id = tonumber(e and e.recipeId or e and e.id)
    if id and id > 0 then
      local name = SanitizeMetaName(e.name)
      local icon = tonumber(e.icon) or 0
      local out = tonumber(e.outputItemID) or 0
      local qmin = tonumber(e.qtyMin) or 0
      local qmax = tonumber(e.qtyMax) or 0
      local ench = e.isEnchant and 1 or 0
      local locale = SanitizeMetaName(e.locale or "")
      if #locale > 8 then locale = locale:sub(1, 8) end
      local confirmed = e.matsConfirmed == true
      parts[#parts + 1] = string.format(
        "%d|%s|%d|%d|%d|%d|%d|%s|%s",
        id, name, icon, out, qmin, qmax, ench, locale,
        EncodeReagents(e.reagents, { confirmed = confirmed })
      )
    end
  end
  if #parts == 0 then return nil end
  return tostring(META_WIRE_VER) .. "|" .. table.concat(parts, ";")
end

function ProfRecipes.DecodeMetaBatch(rest)
  rest = tostring(rest or ""):gsub("[%c]", "")
  if #rest > 20000 then return nil, "too_long" end
  local ver, body = rest:match("^(%d+)|(.*)$")
  ver = tonumber(ver)
  if ver ~= META_WIRE_VER then return nil, "ver" end
  if not body or body == "" then return nil, "empty" end
  local out = {}
  for record in string.gmatch(body, "([^;]+)") do
    local id, name, icon, outItem, qmin, qmax, ench, locale, reags =
      record:match("^(%d+)|([^|]*)|(%d+)|(%d+)|(%d+)|(%d+)|(%d+)|([^|]*)|(.*)$")
    id = tonumber(id)
    if id and id > 0 then
      local reagents, flags = DecodeReagents(reags)
      out[#out + 1] = {
        recipeId = id,
        name = (name and name ~= "") and name or nil,
        icon = tonumber(icon),
        outputItemID = tonumber(outItem),
        qtyMin = tonumber(qmin),
        qtyMax = tonumber(qmax),
        isEnchant = tonumber(ench) == 1,
        locale = (locale and locale ~= "") and locale or nil,
        reagents = reagents,
        matsConfirmed = flags.matsConfirmed and true or false,
        matsProvisional = flags.matsProvisional and true or nil,
      }
      if #out > MAX_META_REQ_IDS then
        return nil, "too_many"
      end
    end
  end
  if #out == 0 then return nil, "empty" end
  return out
end

-- Test / diagnostics hooks
ProfRecipes._EncodeReagents = EncodeReagents
ProfRecipes._DecodeReagents = DecodeReagents
ProfRecipes.MAX_META_REAGENTS = MAX_META_REAGENTS
ProfRecipes.MAX_REAGENT_WIRE_CHARS = MAX_REAGENT_WIRE_CHARS

function ProfRecipes.EncodeMetaRequest(ids)
  ids = SortIds(ids)
  if #ids == 0 then return nil end
  if #ids > MAX_META_REQ_IDS then
    local trimmed = {}
    for i = 1, MAX_META_REQ_IDS do trimmed[i] = ids[i] end
    ids = trimmed
  end
  local parts = {}
  for i = 1, #ids do parts[i] = tostring(ids[i]) end
  return tostring(META_WIRE_VER) .. "|" .. table.concat(parts, "+")
end

function ProfRecipes.DecodeMetaRequest(rest)
  rest = tostring(rest or ""):gsub("[%c]", "")
  if #rest > 4000 then return nil, "too_long" end
  local ver, idPart = rest:match("^(%d+)|(.*)$")
  ver = tonumber(ver)
  if ver ~= META_WIRE_VER then return nil, "ver" end
  local ids = {}
  if idPart and idPart ~= "" then
    for piece in string.gmatch(idPart, "([^+]+)") do
      local id = tonumber(piece)
      if id and id > 0 and id <= MAX_RECIPE_ID then
        ids[#ids + 1] = id
        if #ids > MAX_META_REQ_IDS then return nil, "too_many" end
      end
    end
  end
  ids = SortIds(ids)
  if #ids == 0 then return nil, "empty" end
  return ids
end

-- Same ID-list wire as meta requests; separate tag PROFRCQ.
function ProfRecipes.EncodeCategoryRequest(ids)
  return ProfRecipes.EncodeMetaRequest(ids)
end

function ProfRecipes.DecodeCategoryRequest(rest)
  return ProfRecipes.DecodeMetaRequest(rest)
end

-- Wire PROFRC: ver|id|catId|catName;…  (category only; older clients ignore tag)
function ProfRecipes.EncodeCategoryBatch(entries)
  if type(entries) ~= "table" or #entries == 0 then return nil end
  local parts = {}
  local n = math.min(#entries, MAX_META_REQ_IDS)
  for i = 1, n do
    local e = entries[i]
    local id = tonumber(e and e.recipeId or e and e.id)
    local catId = tonumber(e and e.categoryId)
    local catName = SanitizeMetaName(e and e.categoryName)
    if id and id > 0 and catId and catId > 0 and catName ~= "" then
      parts[#parts + 1] = string.format("%d|%d|%s", id, catId, catName)
    end
  end
  if #parts == 0 then return nil end
  return tostring(CAT_WIRE_VER) .. "|" .. table.concat(parts, ";")
end

function ProfRecipes.DecodeCategoryBatch(rest)
  rest = tostring(rest or ""):gsub("[%c]", "")
  if #rest > 20000 then return nil, "too_long" end
  local ver, body = rest:match("^(%d+)|(.*)$")
  ver = tonumber(ver)
  if ver ~= CAT_WIRE_VER then return nil, "ver" end
  if not body or body == "" then return nil, "empty" end
  local out = {}
  for record in string.gmatch(body, "([^;]+)") do
    local id, catId, catName = record:match("^(%d+)|(%d+)|([^|]*)$")
    id, catId = tonumber(id), tonumber(catId)
    if id and id > 0 and catId and catId > 0 and catName and catName ~= "" then
      out[#out + 1] = {
        recipeId = id,
        categoryId = catId,
        categoryName = catName,
      }
      if #out > MAX_META_REQ_IDS then
        return nil, "too_many"
      end
    end
  end
  if #out == 0 then return nil, "empty" end
  return out
end

local function MetaShouldGiveUp(id, now)
  if metaGiveUp[id] then return true end
  local att = metaAttempt[id]
  if not att then return false end
  if (att.n or 0) >= META_MAX_ATTEMPTS then return true end
  if att.firstSentAt and (now - att.firstSentAt) >= META_BUDGET_SEC then return true end
  return false
end

local function EnqueueMetaIds(ids)
  for i = 1, #(ids or {}) do
    local id = tonumber(ids[i])
    if id and not metaQueueSet[id] and not metaGiveUp[id] and not pendingMetaReq[id] then
      if #metaQueue >= MAX_RECIPES then
        break -- drop newest overflow
      end
      metaQueue[#metaQueue + 1] = id
      metaQueueSet[id] = true
    end
  end
end

local function DequeueMetaId(id)
  if not metaQueueSet[id] then return end
  metaQueueSet[id] = nil
  for i = 1, #metaQueue do
    if metaQueue[i] == id then
      table.remove(metaQueue, i)
      break
    end
  end
end

local function ScheduleMetaDrain(delay)
  if metaDrainScheduled then return end
  metaDrainScheduled = true
  local gen = metaDrainGen
  C_Timer.After(delay or 0.05, function()
    metaDrainScheduled = false
    if not ProfRecipes.enabled or gen ~= metaDrainGen then return end
    ProfRecipes._DrainMetaQueue()
  end)
end

-- Resolve metadata for recipe IDs via local client APIs (no knowledge grant).
-- Returns meta, complete (IsMetaComplete).
function ProfRecipes.EnsureMetaResolved(recipeId)
  recipeId = tonumber(recipeId)
  if not recipeId or recipeId <= 0 then return nil, false end
  local existing = ProfRecipes.GetMeta(recipeId)
  if existing and ProfRecipes.IsMetaComplete(existing) then
    return existing, true
  end
  local api = TS()
  if not api or not api.GetRecipeInfo then
    return existing, false
  end
  local okInfo, info = pcall(api.GetRecipeInfo, recipeId)
  if not okInfo or not info then
    return existing, false
  end
  local schematic
  local schematicOk = false
  if api.GetRecipeSchematic then
    local okSch, sch = pcall(api.GetRecipeSchematic, recipeId, false)
    if okSch and sch ~= nil then
      schematic = sch
      schematicOk = true
    end
  end
  CaptureMeta(recipeId, info, schematic, { schematicOk = schematicOk })
  local meta = ProfRecipes.GetMeta(recipeId)
  return meta, ProfRecipes.IsMetaComplete(meta)
end

-- Category-only resolve: never loads schematics / reagents / PROFRMQ.
-- Returns true when both categoryId and localized categoryName are cached.
function ProfRecipes.EnsureCategoryResolved(recipeId)
  recipeId = tonumber(recipeId)
  if not recipeId or recipeId <= 0 then return false end
  local meta = ProfRecipes.GetMeta(recipeId)
  local catId = meta and tonumber(meta.categoryId)
  local catName = meta and meta.categoryName
  if catId and catId > 0 and type(catName) == "string" and catName ~= "" then
    return true
  end
  local api = TS()
  if (not catId or catId <= 0) and api and type(api.GetRecipeInfo) == "function" then
    local okInfo, info = pcall(api.GetRecipeInfo, recipeId)
    if okInfo and type(info) == "table" then
      catId = tonumber(info.categoryID)
    end
  end
  if not catId or catId <= 0 then return false end
  if not catName or catName == "" then
    catName = LookupCategoryName(catId)
  end
  if type(catName) ~= "string" or catName == "" then
    ProfRecipes.StoreMeta(recipeId, { categoryId = catId })
    return false
  end
  ProfRecipes.StoreMeta(recipeId, { categoryId = catId, categoryName = catName })
  return true
end

-- Returns categoryKey, categoryName, resolved.
-- Unknown / incomplete → "other", localized Sonstiges, false.
function ProfRecipes.ResolveRecipeCategory(recipeId, profKey)
  recipeId = tonumber(recipeId)
  local otherName = U.L("PROF_RECIPE_CAT_OTHER")
  if not recipeId or recipeId <= 0 then
    return "other", otherName, false
  end
  ProfRecipes.EnsureCategoryResolved(recipeId)
  local meta = ProfRecipes.GetMeta(recipeId)
  local catId = meta and tonumber(meta.categoryId)
  local catName = meta and meta.categoryName
  if catId and catId > 0 and type(catName) == "string" and catName ~= "" then
    return tostring(catId), catName, true
  end
  return "other", otherName, false
end

local function CatShouldGiveUp(id, now)
  if catGiveUp[id] then return true end
  local att = catAttempt[id]
  if not att or not att.firstSentAt then return false end
  if (att.n or 0) >= META_MAX_ATTEMPTS then return true end
  return (now - att.firstSentAt) >= META_BUDGET_SEC
end

local function DequeueCatId(id)
  if not catQueueSet[id] then return end
  catQueueSet[id] = nil
  for i = #catQueue, 1, -1 do
    if catQueue[i] == id then table.remove(catQueue, i) end
  end
end

local function EnqueueCatIds(ids)
  if type(ids) ~= "table" then return end
  for i = 1, #ids do
    local id = tonumber(ids[i])
    if id and not catQueueSet[id] and not catGiveUp[id] and not pendingCatReq[id] then
      if ProfRecipes.EnsureCategoryResolved(id) then
        -- already local
      else
        catQueueSet[id] = true
        catQueue[#catQueue + 1] = id
      end
    end
  end
end

local function ScheduleCatDrain(delay)
  if catDrainScheduled then return end
  catDrainScheduled = true
  local gen = catDrainGen
  C_Timer.After(math.max(0, delay or 0), function()
    catDrainScheduled = false
    if not ProfRecipes.enabled or gen ~= catDrainGen then return end
    ProfRecipes._DrainCategoryQueue()
  end)
end

function ProfRecipes._DrainCategoryQueue()
  if not IsInGuild or not IsInGuild() then return false, "no_guild" end
  if not Comm or not Comm.Send then return false, "no_comm" end
  if catInFlightOp then return false, "in_flight" end
  local now = U.Now()
  if lastCatReqSend and (now - lastCatReqSend) < PROFRMQ_SEND_CD then
    ScheduleCatDrain(PROFRMQ_SEND_CD - (now - lastCatReqSend) + 0.05)
    return false, "cooldown"
  end
  for id, exp in pairs(pendingCatReq) do
    if exp <= now then pendingCatReq[id] = nil end
  end
  local want = {}
  local i = 1
  while i <= #catQueue and #want < MAX_META_REQ_IDS do
    local id = catQueue[i]
    local att = catAttempt[id]
    if CatShouldGiveUp(id, now) or (att and (att.n or 0) >= META_MAX_ATTEMPTS) then
      catGiveUp[id] = true
      DequeueCatId(id)
    elseif pendingCatReq[id] then
      i = i + 1
    elseif ProfRecipes.EnsureCategoryResolved(id) then
      DequeueCatId(id)
    else
      want[#want + 1] = id
      i = i + 1
    end
  end
  if #want == 0 then
    if #catQueue > 0 then ScheduleCatDrain(PROFRMQ_SEND_CD) end
    return false, "none"
  end
  local body = ProfRecipes.EncodeCategoryRequest(want)
  if not body then return false, "encode" end
  local opId = "catreq-" .. tostring(now) .. "-" .. tostring(want[1])
  local scopeKey = U.GuildScopeKey and U.GuildScopeKey()
  -- Stamp in-flight before Send so sync onAck (instant success) can clear it.
  catInFlightOp = opId
  local ok = Comm:Send("PROFRCQ|" .. body, "ctrl", "sync", {
    scopeKey = scopeKey,
    operationId = opId,
    onAck = function(success)
      if catInFlightOp == opId then catInFlightOp = nil end
      if not ProfRecipes.enabled then return end
      if not success then
        ScheduleCatDrain(1)
        return
      end
      -- Attempt budget / pending window start only after full send-ack.
      local t = U.Now()
      lastCatReqSend = t
      local expire = t + META_PENDING_EXPIRE
      for j = 1, #want do
        local id = want[j]
        pendingCatReq[id] = expire
        local att = catAttempt[id] or { n = 0 }
        att.n = (att.n or 0) + 1
        if not att.firstSentAt then att.firstSentAt = t end
        catAttempt[id] = att
      end
      local gen = catDrainGen
      C_Timer.After(META_PENDING_EXPIRE, function()
        if gen ~= catDrainGen then return end
        local now2 = U.Now()
        for id, exp in pairs(pendingCatReq) do
          if exp <= now2 then
            pendingCatReq[id] = nil
            if CatShouldGiveUp(id, now2) then
              catGiveUp[id] = true
              DequeueCatId(id)
            end
          end
        end
        ScheduleCatDrain(0.05)
      end)
      if #catQueue > 0 then ScheduleCatDrain(PROFRMQ_SEND_CD + 0.05) end
    end,
  })
  if not ok then
    if catInFlightOp == opId then catInFlightOp = nil end
    -- Queue reject: retry soon; do not burn attempt budget (no onAck).
    ScheduleCatDrain(1)
    return false, "send_fail"
  end
  return true, "queued"
end

-- Shared resolve queue. One frame does a bounded amount of TradeSkill work.
local resolveQueue = {}
local resolveSet = {}
local resolvePeerHint = nil
local resolveGen = 0
local resolveScheduled = false
local resolveEpoch = nil
local RESOLVE_PER_FRAME = 8
local RESOLVE_FRAME_DELAY = 0.05
ProfRecipes.RESOLVE_PER_FRAME = RESOLVE_PER_FRAME

local function ResolveEpoch()
  if Comm and Comm.GuildEpoch then return Comm:GuildEpoch() end
  return 0
end

local function CategoryCached(recipeId)
  local meta = ProfRecipes.GetMeta(recipeId)
  local catId = meta and tonumber(meta.categoryId)
  local catName = meta and meta.categoryName
  return catId and catId > 0 and type(catName) == "string" and catName ~= ""
end

local function EnqueueResolve(ids, peerHint, wantMeta, wantCat)
  if type(ids) ~= "table" then return end
  if peerHint then resolvePeerHint = peerHint end
  for i = 1, #ids do
    local id = tonumber(ids[i])
    if id and id > 0 then
      local job = resolveSet[id]
      if job then
        if wantMeta then job.meta = true end
        if wantCat then job.cat = true end
      else
        job = { id = id, meta = wantMeta and true or false, cat = wantCat and true or false }
        resolveSet[id] = job
        resolveQueue[#resolveQueue + 1] = job
      end
    end
  end
end

local function ScheduleResolveFrame()
  if resolveScheduled then return end
  if #resolveQueue == 0 then return end
  resolveScheduled = true
  local gen = resolveGen
  local epoch = resolveEpoch
  C_Timer.After(RESOLVE_FRAME_DELAY, function()
    resolveScheduled = false
    if not ProfRecipes.enabled or gen ~= resolveGen then return end
    if epoch ~= nil and epoch ~= ResolveEpoch() then return end
    ProfRecipes.ProcessResolveFrame()
  end)
end

function ProfRecipes.ResolveQueueLength()
  return #resolveQueue
end

function ProfRecipes.AbortResolveQueue()
  resolveGen = resolveGen + 1
  resolveScheduled = false
  resolvePeerHint = nil
  resolveEpoch = nil
  for i = #resolveQueue, 1, -1 do resolveQueue[i] = nil end
  for id in pairs(resolveSet) do resolveSet[id] = nil end
end

-- Process up to RESOLVE_PER_FRAME unfinished recipe ids. Cache hits are free.
-- Returns how many API resolves ran.
function ProfRecipes.ProcessResolveFrame()
  if resolveEpoch == nil then resolveEpoch = ResolveEpoch() end
  if resolveEpoch ~= ResolveEpoch() then
    ProfRecipes.AbortResolveQueue()
    return 0
  end
  local api = TS()
  local budgeted = api and type(api.GetRecipeInfo) == "function"
  local budget = RESOLVE_PER_FRAME
  local worked = 0
  local missingMeta, missingCat = {}, {}
  local metaChanged, catChanged = false, false
  while #resolveQueue > 0 and (not budgeted or budget > 0) do
    local job = table.remove(resolveQueue, 1)
    resolveSet[job.id] = nil
    local id = job.id
    if job.meta then
      local meta = ProfRecipes.GetMeta(id)
      if not (meta and ProfRecipes.IsMetaComplete(meta)) then
        ProfRecipes.EnsureMetaResolved(id)
        if budgeted then budget = budget - 1 end
        worked = worked + 1
        meta = ProfRecipes.GetMeta(id)
        if meta and ProfRecipes.IsMetaComplete(meta) then
          metaChanged = true
          DequeueMetaId(id)
        elseif not metaGiveUp[id] then
          missingMeta[#missingMeta + 1] = id
        end
      end
    end
    if job.cat and (not budgeted or budget > 0) then
      if not CategoryCached(id) then
        local ok = ProfRecipes.EnsureCategoryResolved(id)
        if budgeted then budget = budget - 1 end
        worked = worked + 1
        if ok then
          catChanged = true
          DequeueCatId(id)
          pendingCatReq[id] = nil
        elseif not catGiveUp[id] then
          missingCat[#missingCat + 1] = id
        end
      end
    elseif job.cat and not CategoryCached(id) then
      -- Budget spent on meta this frame; keep the category job.
      EnqueueResolve({ id }, nil, false, true)
    end
  end
  if #missingMeta > 0 then
    ProfRecipes._RequestMetaFromPeers(missingMeta, resolvePeerHint)
  end
  if #missingCat > 0 then
    EnqueueCatIds(missingCat)
    ProfRecipes._DrainCategoryQueue()
  end
  if metaChanged then
    GR:SendMessage("PROF_RECIPE_META_CHANGED")
  end
  if catChanged then
    GR:SendMessage("PROF_RECIPE_CATEGORY_CHANGED")
  end
  if #resolveQueue > 0 then
    ScheduleResolveFrame()
  else
    resolvePeerHint = nil
  end
  return worked
end

function ProfRecipes.QueueCatalogResolve(ids, owner)
  EnqueueResolve(ids, owner, true, true)
  ProfRecipes.ProcessResolveFrame()
end

function ProfRecipes.EnsureCategoriesForIds(ids)
  EnqueueResolve(ids, nil, false, true)
  ProfRecipes.ProcessResolveFrame()
  return 0, {}
end

function ProfRecipes.RetryCategoriesForIds(ids)
  if type(ids) ~= "table" then return end
  for i = 1, #ids do
    local id = tonumber(ids[i])
    if id then
      catGiveUp[id] = nil
      catAttempt[id] = nil
    end
  end
  return ProfRecipes.EnsureCategoriesForIds(ids)
end

-- Collect recipe ids from guild cache (optional profession filter).
function ProfRecipes.CollectKnownRecipeIds(profKey)
  local out, seen = {}, {}
  local cache = Cache()
  for _, entry in pairs(cache) do
    if type(entry) == "table" and type(entry.recipes) == "table" then
      for pk, rec in pairs(entry.recipes) do
        if (not profKey or profKey == "" or pk == profKey)
            and type(rec) == "table" and type(rec.ids) == "table" then
          for i = 1, #rec.ids do
            local id = tonumber(rec.ids[i])
            if id and id > 0 and not seen[id] then
              seen[id] = true
              out[#out + 1] = id
            end
          end
        end
      end
    end
  end
  return out
end

function ProfRecipes.EnsureCategoriesForPlayerProf(playerName, profKey)
  local rec = ProfRecipes.GetEntry(playerName, profKey)
  if not rec or type(rec.ids) ~= "table" then return 0, {} end
  return ProfRecipes.EnsureCategoriesForIds(rec.ids)
end

-- Manual refresh / search backfill: optionally clear give-up without resetting attempts.
function ProfRecipes.EnsureCategoriesForKnownRecipes(profKey, opts)
  opts = opts or {}
  local ids = ProfRecipes.CollectKnownRecipeIds(profKey)
  if opts.clearGiveUp then
    for i = 1, #ids do
      catGiveUp[ids[i]] = nil
    end
  end
  return ProfRecipes.EnsureCategoriesForIds(ids)
end

local function CanonicalCategory(meta)
  if not meta then return nil end
  local catId = tonumber(meta.categoryId)
  local catName = meta.categoryName
  if catId and catId > 0 and type(catName) == "string" and catName ~= "" then
    return string.format("%d|%s", catId, catName)
  end
  return nil
end

-- Wire-aligned fingerprint for meta replies (locale + reagents + alts/complete).
local function CanonicalMeta(meta)
  if not meta or type(meta.name) ~= "string" or meta.name == "" then return nil end
  if not ProfRecipes.IsMatsConfirmed(meta) then return nil end
  local name = SanitizeMetaName(meta.name)
  local icon = tonumber(meta.icon) or 0
  local out = tonumber(meta.outputItemID) or 0
  local qmin = tonumber(meta.qtyMin) or 0
  local qmax = tonumber(meta.qtyMax) or 0
  local ench = meta.isEnchant and 1 or 0
  local locale = SanitizeMetaName(meta.locale or "")
  if #locale > 8 then locale = locale:sub(1, 8) end
  return string.format(
    "%s|%d|%d|%d|%d|%d|%s|%s",
    name, icon, out, qmin, qmax, ench, locale,
    EncodeReagents(meta.reagents, { confirmed = true })
  )
end

local function CanonicalMetaFromEntry(e)
  if not e or type(e.name) ~= "string" or e.name == "" then return nil end
  if type(e.reagents) ~= "table" then return nil end
  local confirmed = e.matsConfirmed == true
  local name = SanitizeMetaName(e.name)
  local icon = tonumber(e.icon) or 0
  local out = tonumber(e.outputItemID) or 0
  local qmin = tonumber(e.qtyMin) or 0
  local qmax = tonumber(e.qtyMax) or 0
  local ench = e.isEnchant and 1 or 0
  local locale = SanitizeMetaName(e.locale or "")
  if #locale > 8 then locale = locale:sub(1, 8) end
  return string.format(
    "%s|%d|%d|%d|%d|%d|%s|%s",
    name, icon, out, qmin, qmax, ench, locale,
    EncodeReagents(e.reagents, { confirmed = confirmed })
  )
end

local BuildMetaEntries, SendMetaReply, DrainReplyPolicy, ScheduleReplyDrain

function ScheduleReplyDrain(delay)
  delay = math.max(0, tonumber(delay) or 0)
  if replyDrainScheduled then return end
  -- Immediate drain when not in cooldown path; deferred drains set the flag.
  if delay <= 0 then
    DrainReplyPolicy(U.Now())
    return
  end
  replyDrainScheduled = true
  local gen = replyPolicyGen
  C_Timer.After(delay, function()
    replyDrainScheduled = false
    if not ProfRecipes.enabled or gen ~= replyPolicyGen then return end
    DrainReplyPolicy(U.Now())
  end)
end

local function SendCategoryReply(ids)
  local entries = {}
  for i = 1, math.min(#ids, MAX_META_REQ_IDS) do
    local id = tonumber(ids[i])
    local meta = id and ProfRecipes.GetMeta(id)
    ProfRecipes.EnsureCategoryResolved(id)
    meta = ProfRecipes.GetMeta(id)
    if meta and tonumber(meta.categoryId) and meta.categoryName and meta.categoryName ~= "" then
      entries[#entries + 1] = {
        recipeId = id,
        categoryId = meta.categoryId,
        categoryName = meta.categoryName,
      }
    end
  end
  if #entries == 0 then return false end
  local catBody = ProfRecipes.EncodeCategoryBatch(entries)
  if not catBody then return false end
  local opId = "catrep-" .. tostring(U.Now()) .. "-" .. tostring(entries[1].recipeId)
  catReplyOpIds[opId] = true
  local ok = Comm:Send("PROFRC|" .. catBody, "data", "prof", {
    scopeKey = U.GuildScopeKey and U.GuildScopeKey(),
    operationId = opId,
    onAck = function()
      catReplyOpIds[opId] = nil
    end,
  })
  if not ok then catReplyOpIds[opId] = nil end
  return ok
end

local function ReplyPolicyStillOpen()
  if not replyPolicy then return false end
  for _ in pairs(replyPolicy.open) do return true end
  return false
end

function DrainReplyPolicy(now)
  if not replyPolicy or not GR.MetaReplyPolicy then return end
  if not GR.db or not GR.db.privacy or not GR.db.privacy.shareProfessions then return end
  now = tonumber(now) or U.Now()
  local lastReply = lastCatReqReply
  if lastMetaReqReply and (not lastReply or lastMetaReqReply > lastReply) then
    lastReply = lastMetaReqReply
  end
  if lastReply and (now - lastReply) < PROFRMQ_REPLY_CD then
    ScheduleReplyDrain(PROFRMQ_REPLY_CD - (now - lastReply) + 0.05)
    return
  end
  local candidates = {}
  for id, row in pairs(replyPolicy.open) do
    local meta = ProfRecipes.GetMeta(id)
    candidates[id] = {
      meta = row.meta and CanonicalMeta(meta) or nil,
      category = row.category and CanonicalCategory(meta) or nil,
    }
  end
  local batch = GR.MetaReplyPolicy.Due(replyPolicy, now, candidates)
  if #batch == 0 then return end
  local catIds, metaIds = {}, {}
  for i = 1, #batch do
    if batch[i].category then catIds[#catIds + 1] = batch[i].id end
    if batch[i].meta then metaIds[#metaIds + 1] = batch[i].id end
  end
  local anyOk, anyFail = false, false
  local piggySet = {}
  if #metaIds > 0 then
    local ok, piggyIds = SendMetaReply(BuildMetaEntries(metaIds))
    if ok then
      anyOk = true
      GR.MetaReplyPolicy.Resolve(replyPolicy, metaIds, "meta", "queued", now)
      lastMetaReqReply = now
      for i = 1, #(piggyIds or {}) do
        local pid = piggyIds[i]
        piggySet[pid] = true
      end
      if piggyIds and #piggyIds > 0 then
        GR.MetaReplyPolicy.Resolve(replyPolicy, piggyIds, "category", "queued", now)
        lastCatReqReply = now
      end
    else
      anyFail = true
      GR.MetaReplyPolicy.Resolve(replyPolicy, metaIds, "meta", "retry", now)
    end
  end
  local remainCat = {}
  for i = 1, #catIds do
    if not piggySet[catIds[i]] then
      remainCat[#remainCat + 1] = catIds[i]
    end
  end
  if #remainCat > 0 then
    if SendCategoryReply(remainCat) then
      anyOk = true
      GR.MetaReplyPolicy.Resolve(replyPolicy, remainCat, "category", "queued", now)
      lastCatReqReply = now
    else
      anyFail = true
      GR.MetaReplyPolicy.Resolve(replyPolicy, remainCat, "category", "retry", now)
    end
  end
  if ReplyPolicyStillOpen() and (anyOk or anyFail) then
    ScheduleReplyDrain(PROFRMQ_REPLY_CD + 0.05)
  end
end

function ProfRecipes._DrainMetaQueue()
  if not IsInGuild or not IsInGuild() then return false, "no_guild" end
  if not Comm or not Comm.Send then return false, "no_comm" end
  if metaInFlightOp then return false, "in_flight" end
  local now = U.Now()
  if lastMetaReqSend and (now - lastMetaReqSend) < PROFRMQ_SEND_CD then
    ScheduleMetaDrain(PROFRMQ_SEND_CD - (now - lastMetaReqSend) + 0.05)
    return false, "cooldown"
  end
  -- Expire stale pending markers.
  for id, exp in pairs(pendingMetaReq) do
    if exp <= now then pendingMetaReq[id] = nil end
  end
  local want = {}
  local i = 1
  while i <= #metaQueue and #want < MAX_META_REQ_IDS do
    local id = metaQueue[i]
    local att = metaAttempt[id]
    if MetaShouldGiveUp(id, now) or (att and (att.n or 0) >= META_MAX_ATTEMPTS) then
      metaGiveUp[id] = true
      DequeueMetaId(id)
      -- do not advance i: remove shifts list
    elseif pendingMetaReq[id] then
      i = i + 1
    else
      want[#want + 1] = id
      i = i + 1
    end
  end
  if #want == 0 then
    if #metaQueue > 0 then
      ScheduleMetaDrain(PROFRMQ_SEND_CD)
    end
    return false, "none"
  end
  local body = ProfRecipes.EncodeMetaRequest(want)
  if not body then return false, "encode" end
  local opId = "metareq-" .. tostring(now) .. "-" .. tostring(want[1])
  local scopeKey = U.GuildScopeKey and U.GuildScopeKey()
  -- Stamp in-flight before Send so sync onAck (instant success) can clear it.
  metaInFlightOp = opId
  local ok = Comm:Send("PROFRMQ|" .. body, "ctrl", "sync", {
    scopeKey = scopeKey,
    operationId = opId,
    onAck = function(success)
      if metaInFlightOp == opId then metaInFlightOp = nil end
      if not ProfRecipes.enabled then return end
      if not success then
        ScheduleMetaDrain(1)
        return
      end
      -- Attempt budget / pending window start only after full send-ack.
      local t = U.Now()
      lastMetaReqSend = t
      local expire = t + META_PENDING_EXPIRE
      for j = 1, #want do
        local id = want[j]
        pendingMetaReq[id] = expire
        local att = metaAttempt[id] or { n = 0 }
        att.n = (att.n or 0) + 1
        if not att.firstSentAt then att.firstSentAt = t end
        metaAttempt[id] = att
      end
      local gen = metaDrainGen
      C_Timer.After(META_PENDING_EXPIRE, function()
        if gen ~= metaDrainGen then return end
        local now2 = U.Now()
        for id, exp in pairs(pendingMetaReq) do
          if exp <= now2 then
            pendingMetaReq[id] = nil
            if MetaShouldGiveUp(id, now2) then
              metaGiveUp[id] = true
              DequeueMetaId(id)
            end
          end
        end
        ScheduleMetaDrain(0.05)
      end)
      if #metaQueue > 0 then
        ScheduleMetaDrain(PROFRMQ_SEND_CD + 0.05)
      end
    end,
  })
  if not ok then
    if metaInFlightOp == opId then metaInFlightOp = nil end
    ScheduleMetaDrain(1)
    return false, "send_fail"
  end
  return true, "queued"
end

-- Compat: enqueue missing IDs then drain (only marks pending for IDs actually sent).
function ProfRecipes._RequestMetaFromPeers(ids, peerHint)
  EnqueueMetaIds(ids)
  local ok, why = ProfRecipes._DrainMetaQueue()
  return ok, why, peerHint
end

function ProfRecipes.EnsureMetaForIds(ids, peerHint)
  EnqueueResolve(ids, peerHint, true, false)
  ProfRecipes.ProcessResolveFrame()
  return 0, {}
end

function BuildMetaEntries(ids)
  local entries = {}
  for i = 1, math.min(#ids, MAX_META_REQ_IDS) do
    local id = tonumber(ids[i])
    local meta = id and ProfRecipes.GetMeta(id)
    -- Only share confirmed local mats (encode may still emit provisional wire if truncated).
    if meta and meta.name and meta.name ~= "" and ProfRecipes.IsMatsConfirmed(meta) then
      entries[#entries + 1] = {
        recipeId = id,
        name = meta.name,
        icon = meta.icon,
        outputItemID = meta.outputItemID,
        qtyMin = meta.qtyMin,
        qtyMax = meta.qtyMax,
        isEnchant = meta.isEnchant,
        locale = meta.locale or (GetLocale and GetLocale()) or nil,
        reagents = meta.reagents,
        matsConfirmed = true,
      }
    end
  end
  return entries
end

function SendMetaReply(entries)
  if #entries == 0 then return false, {} end
  local encoded = ProfRecipes.EncodeMetaBatch(entries)
  if not encoded then return false, {} end
  local opId = "metarep-" .. tostring(U.Now()) .. "-" .. tostring(entries[1].recipeId)
  catReplyOpIds[opId] = true
  local ok = Comm:Send("PROFRM|" .. encoded, "data", "prof", {
    scopeKey = U.GuildScopeKey and U.GuildScopeKey(),
    operationId = opId,
    onAck = function() catReplyOpIds[opId] = nil end,
  })
  if not ok then
    catReplyOpIds[opId] = nil
    return false, {}
  end
  -- Piggyback categories for the same recipes when known.
  local catEntries = {}
  for i = 1, #entries do
    local id = tonumber(entries[i].recipeId)
    local meta = id and ProfRecipes.GetMeta(id)
    if meta and tonumber(meta.categoryId) and meta.categoryName and meta.categoryName ~= "" then
      catEntries[#catEntries + 1] = {
        recipeId = id,
        categoryId = meta.categoryId,
        categoryName = meta.categoryName,
      }
    end
  end
  local piggyOk = {}
  if #catEntries > 0 then
    local ids = {}
    for i = 1, #catEntries do ids[i] = catEntries[i].recipeId end
    if SendCategoryReply(ids) then
      piggyOk = ids
    end
  end
  return true, piggyOk
end

function ProfRecipes:OnMetaRequest(sender, ids)
  if sender ~= "__policy__" and U.IsSelfName(sender) then return end
  if type(ids) ~= "table" or #ids == 0 then return end
  if not GR.db or not GR.db.privacy or not GR.db.privacy.shareProfessions then return end
  local now = U.Now()
  if not replyPolicy and GR.MetaReplyPolicy then
    replyPolicy = GR.MetaReplyPolicy.New()
  end
  if replyPolicy and GR.MetaReplyPolicy and sender ~= "__policy__" then
    GR.MetaReplyPolicy.Add(replyPolicy, ids, now, { meta = true, category = true })
    ScheduleReplyDrain(0)
    return
  end
  if lastMetaReqReply and (now - lastMetaReqReply) < PROFRMQ_REPLY_CD then return end
  lastMetaReqReply = now
  SendMetaReply(BuildMetaEntries(ids))
end

function ProfRecipes:OnCategoryRequest(sender, ids)
  if U.IsSelfName(sender) then return end
  if type(ids) ~= "table" or #ids == 0 then return end
  if not GR.db or not GR.db.privacy or not GR.db.privacy.shareProfessions then return end
  local now = U.Now()
  if not replyPolicy and GR.MetaReplyPolicy then
    replyPolicy = GR.MetaReplyPolicy.New()
  end
  -- Category-only: never schedule material replies.
  if replyPolicy and GR.MetaReplyPolicy then
    GR.MetaReplyPolicy.Add(replyPolicy, ids, now, { meta = false, category = true })
    ScheduleReplyDrain(0)
    return
  end
  if lastCatReqReply and (now - lastCatReqReply) < PROFRMQ_REPLY_CD then return end
  lastCatReqReply = now
  SendCategoryReply(ids)
end

function ProfRecipes:OnMetaUpdate(sender, entries)
  if U.IsSelfName(sender) then return end
  if type(entries) ~= "table" then return end
  local myLocale = GetLocale and GetLocale() or nil
  local changed = false
  for i = 1, #entries do
    local e = entries[i]
    local id = e and tonumber(e.recipeId)
    if id then
      local prev = ProfRecipes.GetMeta(id)
      local localCanon = CanonicalMeta(prev)
      local peerCanon = CanonicalMetaFromEntry(e)
      local peerConfirmed = e.matsConfirmed == true
      local peerProvisional = (not peerConfirmed) and (
        e.matsProvisional == true
        or (type(e.reagents) == "table" and #e.reagents > 0)
        or (type(e.reagents) == "table" and #e.reagents == 0 and e.matsConfirmed == false)
      )

      -- Provisional peer must not clear pending fetch / treat as complete.
      if peerConfirmed then
        pendingMetaReq[id] = nil
      end

      local name = e.name
      if prev and prev.name and prev.name ~= "" then
        name = prev.name
      elseif name and e.locale and myLocale and e.locale ~= myLocale then
        -- keep as fallback with locale marker
      end
      local icon = e.icon
      if type(icon) == "number" and icon <= 0 then icon = nil end
      local out = e.outputItemID
      if type(out) == "number" and out <= 0 then out = nil end
      local qmin = e.qtyMin
      if type(qmin) == "number" and qmin <= 0 then qmin = nil end
      local qmax = e.qtyMax
      if type(qmax) == "number" and qmax <= 0 then qmax = nil end

      local reagents = e.reagents
      if peerConfirmed and type(reagents) == "table" then
        -- confirmed including empty
      elseif type(reagents) == "table" and #reagents > 0 then
        -- provisional display data
      else
        reagents = nil -- old empty / unknown
      end

      ProfRecipes.StoreMeta(id, {
        source = "peer",
        name = name,
        icon = icon,
        outputItemID = out,
        qtyMin = qmin,
        qtyMax = qmax,
        isEnchant = e.isEnchant,
        locale = e.locale,
        reagents = reagents,
        matsConfirmed = peerConfirmed and true or false,
        matsProvisional = peerProvisional and true or false,
        reagentsResolved = peerConfirmed and true or false,
      })
      if peerConfirmed and ProfRecipes.IsMetaComplete(ProfRecipes.GetMeta(id)) then
        DequeueMetaId(id)
        metaAttempt[id] = nil
        metaGiveUp[id] = nil
        if replyPolicy and GR.MetaReplyPolicy and peerCanon then
          GR.MetaReplyPolicy.Observe(replyPolicy, id, "meta", peerCanon, U.Now(), localCanon)
        end
      end
      changed = true
    end
  end
  if changed then
    ProfRecipes.InvalidateGuildRecipeIndex()
    GR:SendMessage("PROF_RECIPE_META_CHANGED", sender)
    ScheduleMetaDrain(0.05)
  end
end

function ProfRecipes:OnCategoryUpdate(sender, entries)
  if U.IsSelfName(sender) then return end
  if type(entries) ~= "table" then return end
  local changed = false
  for i = 1, #entries do
    local e = entries[i]
    local id = e and tonumber(e.recipeId)
    local catId = e and tonumber(e.categoryId)
    local catName = e and e.categoryName
    if id and catId and catId > 0 and type(catName) == "string" and catName ~= "" then
      pendingCatReq[id] = nil
      DequeueCatId(id)
      catAttempt[id] = nil
      catGiveUp[id] = nil
      local prev = ProfRecipes.GetMeta(id)
      local localCanon = CanonicalCategory(prev)
      local canon = string.format("%d|%s", catId, catName)
      if replyPolicy and GR.MetaReplyPolicy then
        GR.MetaReplyPolicy.Observe(replyPolicy, id, "category", canon, U.Now(), localCanon)
      end
      local had = prev and tonumber(prev.categoryId) and prev.categoryName and prev.categoryName ~= ""
      if not had then
        -- Prefer locally resolved name when EnsureCategoryResolved can fill it.
        ProfRecipes.EnsureCategoryResolved(id)
        local localMeta = ProfRecipes.GetMeta(id)
        if localMeta and tonumber(localMeta.categoryId) == catId and localMeta.categoryName and localMeta.categoryName ~= "" then
          changed = true
        else
          ProfRecipes.StoreMeta(id, { categoryId = catId, categoryName = catName })
          changed = true
        end
      elseif tonumber(prev.categoryId) == catId then
        -- Keep existing complete pair; identical peer is a no-op for UI.
      else
        -- Do not arbitrarily replace a complete local pair with a conflicting peer.
      end
    end
  end
  if changed then
    GR:SendMessage("PROF_RECIPE_CATEGORY_CHANGED", sender)
  end
end

function ProfRecipes:IsRecipeRefreshBusy()
  return U.Now() < (recipeRefreshBusyUntil or 0)
end

function ProfRecipes:GetRecipeRefreshStatus()
  if self:IsRecipeRefreshBusy() then
    return "busy", recipeRefreshWhy or "requesting"
  end
  return "idle", recipeRefreshWhy
end

-- Sticky settle summary for search UI (nil when expired / none).
function ProfRecipes:GetRecipeRefreshSummary()
  local s = recipeRefreshSummary
  if not s then return nil end
  if U.Now() >= (s.untilAt or 0) then
    recipeRefreshSummary = nil
    return nil
  end
  return s
end

function ProfRecipes:ClearRecipeRefreshSummary()
  recipeRefreshSummary = nil
end

-- Guild-wide / filtered recipe catalogue refresh (search UI button).
function ProfRecipes:RequestRecipeDataRefresh(profKey, force)
  if not IsInGuild or not IsInGuild() then
    return false, "no_guild"
  end
  if profKey and profKey ~= "" and ProfRecipes.IsGathering(profKey) then
    return false, "gathering"
  end
  if self:IsRecipeRefreshBusy() and not force then
    return false, "busy"
  end
  local ok, why
  if profKey and profKey ~= "" then
    ok, why = self:RequestProfession(profKey, force)
  else
    ok, why = self:RequestAll(nil, force)
  end
  if ok and why == "sent" then
    recipeRefreshGen = recipeRefreshGen + 1
    local gen = recipeRefreshGen
    local untilAt = U.Now() + REFRESH_MAX
    recipeRefreshBusyUntil = untilAt
    recipeRefreshWhy = "requesting"
    recipeRefreshSummary = nil
    recipeRefreshSession = {
      gen = gen,
      profKey = (profKey and profKey ~= "") and profKey or nil,
      startedAt = U.Now(),
      lastRecv = 0,
      pairSet = {},
      pairs = {},
      memberSet = {},
      nMembers = 0,
      nCats = 0,
    }
    -- Backfill missing categories without resetting active attempt counters.
    ProfRecipes.EnsureCategoriesForKnownRecipes(
      (profKey and profKey ~= "") and profKey or nil,
      { clearGiveUp = true }
    )
    ScheduleRefreshSettleCheck(gen)
    GR:SendMessage("PROF_RECIPE_REFRESH_STATUS", "requesting", profKey)
  elseif why == "cooldown" then
    recipeRefreshWhy = "cooldown"
  end
  return ok, why
end

function ProfRecipes:MarkRecipeRefreshDone(why, stats)
  local gen = recipeRefreshSession and recipeRefreshSession.gen
  recipeRefreshBusyUntil = 0
  recipeRefreshWhy = why or "done"
  recipeRefreshSession = nil
  local members = stats and stats.members or 0
  local catalogs = stats and stats.catalogs or 0
  if why == "done" then
    recipeRefreshSummary = {
      why = "done",
      members = members,
      catalogs = catalogs,
      untilAt = U.Now() + REFRESH_SUMMARY_HOLD,
    }
  elseif why == "no_response" then
    recipeRefreshSummary = {
      why = "no_response",
      members = 0,
      catalogs = 0,
      untilAt = U.Now() + REFRESH_SUMMARY_HOLD,
    }
  end
  GR:SendMessage("PROF_RECIPE_REFRESH_STATUS", recipeRefreshWhy, members, catalogs)
  return gen
end

ProfRecipes.MAX_QTY = MAX_QTY
ProfRecipes.MAX_RECIPES = MAX_RECIPES
ProfRecipes.MAX_META_REQ_IDS = MAX_META_REQ_IDS
ProfRecipes.META_MAX_ATTEMPTS = META_MAX_ATTEMPTS
ProfRecipes.META_BUDGET_SEC = META_BUDGET_SEC
ProfRecipes.REFRESH_MIN_COLLECT = REFRESH_MIN_COLLECT
ProfRecipes.REFRESH_QUIET = REFRESH_QUIET
ProfRecipes.REFRESH_MAX = REFRESH_MAX
ProfRecipes.REFRESH_SUMMARY_HOLD = REFRESH_SUMMARY_HOLD
ProfRecipes.RELAY_MAX = RELAY_MAX
ProfRecipes.RELAY_STAGGER = RELAY_STAGGER
ProfRecipes.PROF_ONLINE_SEC = PROF_ONLINE_SEC
ProfRecipes.RELAY_OWNER_MAX = RELAY_OWNER_MAX
ProfRecipes._relayCursor = relayCursor
ProfRecipes.WIRE_VER = WIRE_VER
ProfRecipes.PROFR_WIRE_VER = PROFR_WIRE_VER
ProfRecipes.PROFR_WIRE_VER_LEGACY = PROFR_WIRE_VER_LEGACY
ProfRecipes.META_WIRE_VER = META_WIRE_VER
ProfRecipes.CAT_WIRE_VER = CAT_WIRE_VER
ProfRecipes.FLAG_COMPLETE = FLAG_COMPLETE
ProfRecipes.GATHERING_KEYS = GATHERING_KEYS
ProfRecipes._metaQueue = metaQueue
ProfRecipes._metaGiveUp = metaGiveUp
ProfRecipes._catQueue = catQueue
ProfRecipes._catGiveUp = catGiveUp
ProfRecipes._catAttempt = catAttempt
ProfRecipes._pendingLearn = pendingLearn
ProfRecipes._lastSentFp = lastSentFp
ProfRecipes._replyPolicy = function() return replyPolicy end
ProfRecipes._replyDrainScheduled = function() return replyDrainScheduled end
ProfRecipes._replyPolicyGen = function() return replyPolicyGen end
ProfRecipes.PROFRMQ_REPLY_CD = PROFRMQ_REPLY_CD
ProfRecipes.PROFRMQ_SEND_CD = PROFRMQ_SEND_CD
