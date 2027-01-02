-- Workshop part of the page queries: orders, their details and actions,
-- recipes, items to pick from and the search over everything.
local GR = AngryMurlocs
local U = GR.Util
local WL = GR.WorkshopLogic
local WIS = GR.WorkshopItemSearch
local D = GR.Data

local function Sync() return GR:GetModule("WorkshopSync") end
local function Recipes() return GR:GetModule("ProfRecipes") end
local function Workshop()
  local sync = Sync()
  return sync and sync:GetBag()
end

-- Lower case without umlauts, for comparing typed text.
function D.Fold(text)
  text = tostring(text or ""):gsub("Ä", "ae"):gsub("Ö", "oe"):gsub("Ü", "ue")
  return WIS.Normalize(text)
end

-- Cut to max bytes without leaving half a letter.
local function Cut(text, max)
  if #text <= max then return text end
  while max > 0 and text:byte(max + 1) >= 0x80 and text:byte(max + 1) < 0xC0 do max = max - 1 end
  return text:sub(1, max)
end

-- Items --------------------------------------------------------------------

-- The game only knows items it has loaded. Ask once; the window redraws on arrival.
local asked = {}
local function LoadItem(itemId)
  if asked[itemId] or not (C_Item and C_Item.RequestLoadItemDataByID) then return end
  asked[itemId] = true
  pcall(C_Item.RequestLoadItemDataByID, itemId)
end

local function KnownItemName(itemId)
  local name = itemId and C_Item and C_Item.GetItemNameByID and U.Plain(C_Item.GetItemNameByID(itemId))
  return type(name) == "string" and name ~= "" and name or nil
end

-- Name of an item, or nil while the game is still loading it.
function D.ItemName(itemId)
  local name = KnownItemName(itemId)
  if not name and itemId then LoadItem(itemId) end
  return name
end

function D.ItemIcon(itemId)
  return itemId and C_Item and C_Item.GetItemIconByID and U.Plain(C_Item.GetItemIconByID(itemId)) or nil
end

local function Stack(itemId)
  local n = C_Item and C_Item.GetItemMaxStackSizeByID and U.Plain(C_Item.GetItemMaxStackSizeByID(itemId))
  return math.max(1, tonumber(n) or 20)
end

function D.ProfName(key)
  local prof = GR:GetModule("Professions")
  return prof and prof.DisplayName and prof.DisplayName(key) or key
end

function D.ProfIcon(key)
  local prof = GR:GetModule("Professions")
  return key and prof and prof.IconPath and prof.IconPath(key) or nil
end

-- People in orders ----------------------------------------------------------

-- Helpers are stored by first name only. Show the full name when it is clear who is meant.
local function NamesByFirst()
  local out = {}
  for _, m in ipairs(GR.GuildRoster.Snapshot().members) do
    local key = WL.CharKey(m.name)
    if key then out[key] = out[key] == nil and m or false end
  end
  return out
end

local function HelperName(key, names)
  local m = names[WL.CharKey(key) or ""]
  if m then return U.DisplayCharName(m.name), m end
  return (tostring(key):gsub("^%l", string.upper)), nil
end

-- Recipes -------------------------------------------------------------------

local cache, cacheScope, cacheGen
local function Forget() cache = nil end
for _, msg in ipairs({ "PROF_RECIPES_CHANGED", "PROF_RECIPE_META_CHANGED", "PROF_RECIPE_CATEGORY_CHANGED",
  "PROF_CACHE_CHANGED" }) do
  GR:RegisterMessage(msg, Forget)
end

local function SpellName(id)
  local name = C_Spell and C_Spell.GetSpellName and U.Plain(C_Spell.GetSpellName(id))
  return type(name) == "string" and name ~= "" and name or nil
end

-- All recipes known in the guild: { list, byId, profs = { key, ... }, itemProf = { [itemId] = { [prof] = true } } }
local function Book()
  local scope = U.GuildScopeKey and U.GuildScopeKey()
  local R = Recipes()
  local gen = R and R.IndexGeneration()
  if cache and cacheScope == scope and cacheGen == gen then return cache end
  cache, cacheScope, cacheGen = { list = {}, byId = {}, profs = {}, itemProf = {} }, scope, gen
  local seen = {}
  for _, row in ipairs(R and R.BuildGuildRecipeIndex() or {}) do
    local meta = R.GetMeta(row.recipeId) or {}
    local itemId = tonumber(meta.outputItemID)
    if itemId and itemId < 1 then itemId = nil end
    local name = meta.name ~= "" and meta.name or KnownItemName(itemId) or SpellName(row.recipeId)
    local r = {
      recipeId = row.recipeId, prof = row.profKey, crafters = row.crafters, itemId = itemId, icon = meta.icon,
      name = name or string.format(U.L("V2_RECIPE_UNKNOWN"), row.recipeId), unknown = not name or nil,
      enchant = not itemId and (R.IsEnchantRecipe(meta) or row.profKey == "ench") or nil,
      catId = meta.categoryName and meta.categoryName ~= "" and tonumber(meta.categoryId) or nil,
      catName = meta.categoryName,
    }
    r.fold = D.Fold(r.name)
    cache.list[#cache.list + 1] = r
    cache.byId[r.recipeId] = r
    if not seen[r.prof] then
      seen[r.prof] = true
      cache.profs[#cache.profs + 1] = r.prof
    end
    if itemId then
      cache.itemProf[itemId] = cache.itemProf[itemId] or {}
      cache.itemProf[itemId][r.prof] = true
    end
  end
  table.sort(cache.list, function(a, b)
    if a.fold ~= b.fold then return a.fold < b.fold end
    return a.recipeId < b.recipeId
  end)
  table.sort(cache.profs, function(a, b) return D.Fold(D.ProfName(a)) < D.Fold(D.ProfName(b)) end)
  return cache
end

function D.Recipe(id)
  return Book().byId[tonumber(id)]
end

-- Professions somebody in the guild has recipes for.
function D.RecipeProfs()
  return Book().profs
end

-- Every word has to appear. Returns nil or the position of the first one.
local function Match(fold, words)
  local first
  for _, w in ipairs(words) do
    local at = fold:find(w, 1, true)
    if not at then return nil end
    first = first or at
  end
  return first or 1
end

local function Words(text)
  local out = {}
  for w in D.Fold(text):gmatch("%S+") do out[#out + 1] = w end
  return out
end

-- Rows of the recipe list: headings { head, key, count, open } and recipes.
-- opts: { prof, text, toggled = { [key] = true } }. Headings start open once a profession
-- is chosen and closed otherwise; toggled flips that. Searching opens everything.
function D.RecipeRows(opts)
  opts = opts or {}
  local words = Words(opts.text)
  local searching = #words > 0
  local hits = {}
  for _, r in ipairs(Book().list) do
    if not opts.prof or r.prof == opts.prof then
      local at = Match(r.fold, words)
      if at then
        r.rank = at == 1 and 0 or 1
        hits[#hits + 1] = r
      end
    end
  end
  local Cat = GR.RecipeCategories
  local groups = Cat.Group(hits, function(r)
    if not opts.prof then return r.prof, D.ProfName(r.prof) end
    if r.catId then return r.catId, r.catName end
    return nil, U.L("V2_RECIPE_OTHER")
  end)
  Cat.SortGroupRecipes(groups, searching)
  local open = {}
  for _, g in ipairs(groups) do
    local base = opts.prof ~= nil
    if opts.toggled and opts.toggled[(opts.prof or "") .. ":" .. g.key] then base = not base end
    open[g.key] = base
  end
  local out = {}
  for _, row in ipairs(Cat.Flatten(groups, open, searching)) do
    if row.kind == "category" then
      out[#out + 1] = { head = row.name, key = (opts.prof or "") .. ":" .. row.key, count = row.count, open = row.expanded }
    else
      out[#out + 1] = row.recipe
    end
  end
  return out, #hits
end

-- Recipes one member can make, by name. Second value: how many without the search.
function D.MemberRecipes(name, prof, text)
  local book, key = Book(), U.CharKey(name)
  if not book.by then
    book.by = {}
    for _, r in ipairs(book.list) do
      for _, who in ipairs(r.crafters) do
        local k = U.CharKey(who)
        if k then
          book.by[k] = book.by[k] or {}
          if book.by[k][#book.by[k]] ~= r then table.insert(book.by[k], r) end
        end
      end
    end
  end
  local words, out, all = Words(text), {}, 0
  for _, r in ipairs(key and book.by[key] or {}) do
    if not prof or r.prof == prof then
      all = all + 1
      if Match(r.fold, words) then out[#out + 1] = r end
    end
  end
  return out, all
end

-- Asks the game and the guild for names, materials and categories still missing.
function D.LoadRecipes()
  local ids = {}
  for _, r in ipairs(Book().list) do ids[#ids + 1] = r.recipeId end
  if #ids > 0 then Recipes().QueueCatalogResolve(ids) end
end

-- Asks the guild for its recipes again. Returns true when the question went out.
function D.RefreshRecipes()
  return Recipes():RequestRecipeDataRefresh(nil, false) == true
end

function D.RecipesBusy()
  return Recipes():IsRecipeRefreshBusy()
end

-- People who can make a recipe, online first.
function D.Crafters(recipe)
  local snap = GR.GuildRoster.Snapshot()
  local out = {}
  for _, name in ipairs(recipe.crafters) do
    local m = snap.byKey[U.CharKey(name) or ""]
    if m or not snap.complete then
      out[#out + 1] = { name = m and m.name or name, display = U.DisplayCharName(m and m.name or name),
        online = m and m.online or false, classFile = m and m.classFile, isSelf = U.IsSelfName(name) }
    end
  end
  table.sort(out, function(a, b)
    if a.online ~= b.online then return a.online end
    return a.display < b.display
  end)
  return out
end

-- Materials for one piece: { name, need, have, icon }, or nil while unknown.
function D.Materials(recipe)
  local R = Recipes()
  local meta = R.GetMeta(recipe.recipeId)
  if not meta or type(meta.reagents) ~= "table" then return nil end
  if #meta.reagents == 0 then return R.IsMatsConfirmed(meta) and {} or nil end
  local out = {}
  for _, row in ipairs((R.ComputeMaterialRows(meta.reagents, 1))) do
    out[#out + 1] = { itemId = row.itemID, need = row.need, have = row.bag,
      name = row.name or D.ItemName(row.itemID) or string.format(U.L("V2_ITEM_NUMBER"), row.itemID),
      icon = D.ItemIcon(row.itemID) }
  end
  return #out > 0 and out or nil
end

-- Members with a crafting profession, online first. prof = nil: everybody.
function D.Crafting(prof)
  local R, P = Recipes(), GR:GetModule("Professions")
  local out, seen = {}, {}
  local snap = GR.GuildRoster.Snapshot()
  for name, entry in pairs(P and P:GetAll() or {}) do
    local key = U.CharKey(name)
    local m = key and snap.byKey[key]
    if key and not seen[key] and (m or not snap.complete) and type(entry) == "table" then
      local best
      for _, p in ipairs(type(entry.list) == "table" and entry.list or {}) do
        if type(p) == "table" and p.key and not R.IsGathering(p.key)
            and (prof and p.key == prof or not prof and p.key ~= "cook" and p.key ~= "aid")
            and (not best or (p.skill or 0) > (best.skill or 0)) then
          best = p
        end
      end
      if best then
        seen[key] = true
        out[#out + 1] = { name = m and m.name or name, display = U.DisplayCharName(m and m.name or name),
          online = m and m.online or false, isSelf = U.IsSelfName(name), skill = tonumber(best.skill) or 0,
          prof = D.ProfName(best.key) }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.online ~= b.online then return a.online end
    if a.skill ~= b.skill then return a.skill > b.skill end
    return a.display < b.display
  end)
  return out
end

-- Orders -------------------------------------------------------------------

-- createdAt of a received order is the time of receipt; its id holds the real one.
function D.JobTime(e)
  local t = tonumber(tostring(e.id):match("~(%d+)~%d+$")) or tonumber(e.createdAt) or 0
  return math.min(t, U.WallTime())
end

local function Lines(e)
  if type(e.items) == "table" and #e.items > 0 then return e.items end
  local id, qty = tonumber(e.itemId), tonumber(e.targetQty)
  return id and qty and { { itemId = id, targetQty = qty } } or {}
end

function D.JobTitle(e)
  local lines = Lines(e)
  local stored = tostring(e.title or "")
  if #lines == 0 or (e.raidPin and stored ~= "") then return stored ~= "" and stored or "?" end
  if #lines == 1 then
    return D.ItemName(tonumber(lines[1].itemId)) or stored ~= "" and stored
      or string.format(U.L("V2_ITEM_NUMBER"), tonumber(lines[1].itemId) or 0)
  end
  local parts = {}
  for i, l in ipairs(lines) do
    local name = D.ItemName(tonumber(l.itemId))
    if not name and stored ~= "" then return stored end
    parts[i] = string.format("%d × %s", tonumber(l.targetQty) or 0, name or "?")
  end
  return table.concat(parts, ", ")
end

local function JobIcon(e)
  local r = e.recipeId and Book().byId[tonumber(e.recipeId)]
  return D.ItemIcon(WL.PrimaryItemId(e)) or r and r.icon or D.ProfIcon(e.recipeId and "ench" or e.profKey)
end

local function NeedsProf(e, prof)
  local map, known = Book().itemProf, false
  for _, l in ipairs(Lines(e)) do
    local profs = map[tonumber(l.itemId)]
    if profs then
      known = true
      if profs[prof] then return true end
    end
  end
  if known then return false end
  return e.profKey == prof or (e.recipeId ~= nil and prof == "ench")
end

local function MyPledge(e, me)
  local a = e.assignees and e.assignees[WL.CharKey(me)]
  return a and math.max(1, tonumber(a.pledged) or 0) or 0
end

-- opts: { limit, filter = "open"|"mine"|"done", prof }
-- Open: first the ones I promised to help with, raid orders, then the newest, my own last.
-- offer = amount the button suggests, or nil when the order needs a closer look.
function D.Jobs(opts)
  opts = opts or {}
  local filter = opts.filter or "open"
  local ws, me = Workshop(), U.PlayerName()
  local out, stats = {}, { open = 0, mine = 0 }
  for _, e in pairs(ws and ws.entries or {}) do
    if type(e) == "table" and not e.removed then
      local open = (e.status or "open") == "open"
      local own = U.SameCharacter(e.creatorKey, me)
      local pledged = MyPledge(e, me)
      if open then
        stats.open = stats.open + 1
        if pledged > 0 then stats.mine = stats.mine + 1 end
      end
      if (filter == "done") == not open and (filter ~= "mine" or own or pledged > 0)
          and (not opts.prof or NeedsProf(e, opts.prof)) then
        out[#out + 1] = { e = e, pledged = pledged, own = own,
          at = filter == "done" and (tonumber(e.updatedAt) or 0) or D.JobTime(e),
          rank = filter == "done" and 0 or pledged > 0 and 1 or own and 4 or e.raidPin and 2 or 3 }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    if a.at ~= b.at then return a.at > b.at end
    return tostring(a.e.id) < tostring(b.e.id)
  end)
  for i = #out, (opts.limit or #out) + 1, -1 do out[i] = nil end
  for _, j in ipairs(out) do
    local e = j.e
    j.e = nil
    j.id, j.by, j.title, j.icon = e.id, U.DisplayCharName(e.creatorKey), D.JobTitle(e), JobIcon(e)
    j.raid, j.give, j.closed = e.raidPin and true or false, e.kind == "offer", filter == "done"
    j.itemId, j.recipeId = WL.PrimaryItemId(e), e.recipeId
    local need = tonumber(e.targetQty)
    if need and need > 0 then
      j.need, j.have = need, math.min(need, WL.SumPledged(e))
      local free = need - j.have
      if j.itemId and not WL.IsMultiItem(e) and free > 0 and not j.own and not j.closed and j.pledged == 0
          and not j.give then
        j.offer = math.min(free, Stack(j.itemId))
      end
    end
  end
  return out, stats
end

-- Open orders of one member and those this member helps with: { id, title, icon, own, pledged, give }.
function D.MemberJobs(name)
  local out = {}
  for _, e in pairs((Workshop() or {}).entries or {}) do
    if type(e) == "table" and not e.removed and (e.status or "open") == "open" then
      local own, pledged = U.SameCharacter(e.creatorKey, name), MyPledge(e, name)
      if own or pledged > 0 then
        out[#out + 1] = { id = e.id, title = D.JobTitle(e), icon = JobIcon(e), own = own, pledged = pledged,
          give = e.kind == "offer", at = D.JobTime(e), by = U.DisplayCharName(e.creatorKey),
          itemId = WL.PrimaryItemId(e), recipeId = e.recipeId }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.own ~= b.own then return a.own end
    if a.at ~= b.at then return a.at > b.at end
    return tostring(a.id) < tostring(b.id)
  end)
  return out
end

function D.UnreadJobs()
  local ws = Workshop()
  return ws and WL.CountUnreadWorkshop(ws, U.PlayerName()) or 0
end

function D.MarkRead(id)
  local ws = Workshop()
  if ws and WL.MarkWorkshopRead(ws, id) then GR:SendMessage("WORKSHOP_READ") end
end

-- Only the guild leader may mark raid orders and remove orders of others.
function D.IsLeader()
  return (WL.IsOfficer(GR.GuildRoster.Snapshot().members, U.PlayerName())) == true
end

-- Standing orders are for officers too.
function D.MayStanding() return D.IsLeader() or U.IsGuildOfficer() == true end

function D.BankTab(tab)
  local name = GetGuildBankTabInfo and U.Plain((GetGuildBankTabInfo(tab)))
  if type(name) == "string" and name ~= "" then return name end
  return string.format(U.L("V2_BANK_TAB"), tab)
end

function D.BankTabs()
  local n = GetNumGuildBankTabs and tonumber(U.Plain((GetNumGuildBankTabs()))) or 0
  return n >= 1 and math.min(8, n) or 6
end

local function Where(e, by)
  if not e.targetQty then return nil end
  if e.deliveryMethod == "guildbank" then
    return string.format(U.L("V2_WHERE_BANK"), D.BankTab(tonumber(e.destination and e.destination.tabIndex) or 1))
  end
  if e.kind == "offer" then
    return string.format(U.L(e.deliveryMethod == "mail" and "V2_WHERE_MAIL_GIVE" or "V2_WHERE_HAND_GIVE"), by)
  end
  return string.format(U.L(e.deliveryMethod == "mail" and "V2_WHERE_MAIL" or "V2_WHERE_HAND"), by)
end

-- Amount of a delivery the creator has not confirmed yet.
local function Waiting(d)
  return math.max(0, math.max(tonumber(d.shippedQty) or 0, tonumber(d.receivedQty) or 0) - (tonumber(d.creditedQty) or 0))
end

-- Everything the detail view shows, or nil when the order is gone.
function D.Job(id)
  local ws, me = Workshop(), U.PlayerName()
  local e = ws and ws.entries[id]
  if type(e) ~= "table" or e.removed then return nil end
  local by = U.DisplayCharName(e.creatorKey)
  local mine = e.assignees and e.assignees[WL.CharKey(me)]
  local j = {
    id = id, title = D.JobTitle(e), icon = JobIcon(e), by = by, creator = e.creatorKey, at = D.JobTime(e),
    own = U.SameCharacter(e.creatorKey, me), give = e.kind == "offer", raid = e.raidPin and true or false,
    open = (e.status or "open") == "open", where = Where(e, by), method = e.deliveryMethod,
    note = e.body ~= "" and e.body or nil, itemId = WL.PrimaryItemId(e), recipeId = e.recipeId,
    recipe = e.recipeId and Book().byId[tonumber(e.recipeId)],
    joined = mine ~= nil, pending = mine ~= nil and mine.pending == true, items = {}, helpers = {},
  }
  local due, tone = WL.FormatDueAt(e.dueAt, U.WallTime())
  j.due, j.late = due, tone == "overdue"
  local send = Sync():GetSendState(id)
  j.unsent = j.own and j.open and (e.pendingSend == true or send ~= nil and send.status == "failed")
  local seen = {}
  for _, l in ipairs(Lines(e)) do
    local itemId = tonumber(l.itemId)
    if itemId and not seen[itemId] then
      seen[itemId] = true
      local need = tonumber(l.targetQty) or 0
      local slot = mine and WL.EnsureAssigneeByItem(mine, e).byItem[itemId] or {}
      local it = {
        itemId = itemId, need = need, have = math.min(need, WL.SumPledged(e, itemId)), done = WL.SumConfirmed(e, itemId),
        name = D.ItemName(itemId) or string.format(U.L("V2_ITEM_NUMBER"), itemId), icon = D.ItemIcon(itemId),
        mine = tonumber(slot.pledged) or 0, arrived = tonumber(slot.confirmed) or 0, pending = slot.pending == true,
        floor = WL.MinPledge(ws, id, me, itemId), toSend = WL.OpenToDeliver(ws, id, me, itemId),
      }
      it.free = math.max(0, need - it.have)
      it.suggest = math.min(it.free, Stack(itemId))
      j.items[#j.items + 1] = it
    end
  end
  local waiting = {}
  for _, d in pairs(ws.deliveries) do
    if type(d) == "table" and d.entryId == id and d.status ~= "failed" then
      local key = WL.CharKey(d.memberKey)
      if key then waiting[key] = (waiting[key] or 0) + Waiting(d) end
    end
  end
  local names = NamesByFirst()
  for key, a in pairs(e.assignees or {}) do
    local display, m = HelperName(key, names)
    j.helpers[#j.helpers + 1] = { key = key, display = display, name = m and m.name, online = m and m.online or false,
      pledged = tonumber(a.pledged) or 0, arrived = tonumber(a.confirmed) or 0, pending = a.pending == true,
      waiting = waiting[key] or 0, isSelf = WL.Same(key, me) }
  end
  table.sort(j.helpers, function(a, b) return a.display < b.display end)
  j.chat = {}
  for i, m in ipairs((ws.chat[id] or {}).msgs or {}) do
    j.chat[i] = { who = U.DisplayCharName(m.author), text = m.text or "", at = tonumber(m.t) or 0, n = i, own = WL.Same(m.author, me) }
  end
  table.sort(j.chat, function(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return a.n < b.n
  end)
  return j
end

-- Actions. Each returns true, or false when the order changed meanwhile.

function D.Pledge(id, itemId, amount)
  return (Sync():ProposePledge(id, amount, nil, itemId)) ~= nil
end

function D.Join(id)
  return (Sync():ProposePledge(id, 1)) ~= nil
end

-- Second result: true when something already sent stays promised.
function D.Withdraw(id, itemId)
  local e, _, kept = Sync():Withdraw(id, itemId)
  return e ~= nil, kept == true
end

function D.Deliver(id, itemId, amount)
  local e = (Workshop() or { entries = {} }).entries[id]
  if not e then return false end
  return (Sync():Ship(id, amount, { method = e.deliveryMethod, itemId = itemId })) ~= nil
end

-- The creator confirms everything this helper reported as delivered.
function D.ConfirmArrival(id, helperKey)
  local due = {}
  for did, d in pairs((Workshop() or { deliveries = {} }).deliveries) do
    if type(d) == "table" and d.entryId == id and WL.Same(d.memberKey, helperKey) and d.status ~= "failed"
        and Waiting(d) > 0 then
      due[#due + 1] = { id = did, qty = Waiting(d), itemId = d.itemId }
    end
  end
  local ok = #due > 0
  for _, d in ipairs(due) do
    local res, why = Sync():CreditDelivery(d.id, d.qty, d.itemId)
    if not res or why == "noop" then ok = false end
  end
  return ok
end

function D.Chat(id, text)
  text = Cut(tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""), WL.MAX_CHAT_MSG)
  return text ~= "" and (Sync():PostChat(id, text)) ~= nil
end

function D.CloseJob(id) return (Sync():Close(id, "closed")) ~= nil end
function D.RemoveJob(id) return (Sync():RemoveEntry(id)) ~= nil end
function D.SetRaid(id, on) return (Sync():SetRaidPin(id, on)) ~= nil end
function D.SendAgain(id)
  local e, why = Sync():RetryPublish(id)
  return e ~= nil and why == nil
end

-- New order ----------------------------------------------------------------

-- Things to pick from while typing: what the guild can make, its materials and bank deposits.
-- kind "ench": enchantments. Returns { itemId|recipeId, name, icon }.
function D.Pick(kind, text, limit)
  local words = Words(text)
  local out, seen = {}, {}
  if #words == 0 then return out end
  local function Add(itemId, name, icon, recipeId, makes)
    local id = itemId or recipeId
    if seen[id] or not name or name == "" then return end
    seen[id] = true -- also without a hit: materials repeat in many recipes
    local fold = D.Fold(name)
    local at = Match(fold, words)
    if not at then return end
    out[#out + 1] = { itemId = itemId, recipeId = recipeId, name = name, icon = icon, fold = fold,
      rank = (at == 1 and 0 or 2) + (makes and 0 or 1) }
  end
  for _, r in ipairs(Book().list) do
    if not r.unknown then
      if kind == "ench" then
        if r.enchant then Add(nil, r.name, r.icon, r.recipeId, true) end
      elseif r.itemId then
        Add(r.itemId, KnownItemName(r.itemId) or r.name, r.icon, nil, true)
      end
    end
  end
  if kind ~= "ench" then
    local R = Recipes()
    for _, r in ipairs(Book().list) do
      for _, m in ipairs((R.GetMeta(r.recipeId) or {}).reagents or {}) do
        if m.itemID and not seen[m.itemID] then Add(m.itemID, KnownItemName(m.itemID) or m.name) end
      end
    end
    local scope = U.GetScopeDB() or {}
    for _, b in ipairs(scope.bank and GR.BankLog.Filter(scope.bank, { see = D.TabFilter() }) or {}) do
      if b.item and not seen[b.item] then Add(b.item, KnownItemName(b.item) or tostring(b.name or ""):match("%[(.-)%]") or b.name) end
    end
    local id = WIS.ParseItemId(text)
    if id then
      for i = #out, 1, -1 do if out[i].itemId == id then table.remove(out, i) end end
      table.insert(out, { itemId = id, name = D.ItemName(id) or string.format(U.L("V2_ITEM_NUMBER"), id), fold = "", rank = -1 })
    end
  end
  table.sort(out, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    if a.fold ~= b.fold then return a.fold < b.fold end
    return (a.itemId or a.recipeId) < (b.itemId or b.recipeId)
  end)
  for i = #out, (limit or 6) + 1, -1 do out[i] = nil end
  for _, o in ipairs(out) do o.icon = o.itemId and D.ItemIcon(o.itemId) or o.icon end
  return out
end

D.MAX_LINES = WL.MAX_ITEMS
D.MAX_AMOUNT = WL.MAX_PLEDGE

-- form: { kind = "item"|"ench"|"give"|"raid"|"standing", lines = { { itemId, qty, name } }, title, recipeId,
--   prof, note, method, tab, dueAt }. Returns the text key of what is missing, or nil.
function D.FormProblem(form)
  local withItems = form.kind == "item" or form.kind == "give" or form.kind == "raid"
  if form.kind == "raid" and not D.IsLeader() or form.kind == "standing" and not D.MayStanding() then
    return "V2_NEW_LEADER_ONLY"
  end
  if not withItems or form.kind == "raid" then
    if WL.CleanText(form.title or ""):match("^%s*$") then
      return form.kind == "ench" and "V2_NEW_NEED_ENCHANT" or "V2_NEW_NEED_TITLE"
    end
  end
  if withItems then
    local rows = {}
    for i, l in ipairs(form.lines or {}) do rows[i] = { itemId = l.itemId, qty = l.qty, text = l.name } end
    local _, why = WL.ValidateCreateItemRows(rows)
    if why == "need_qty" then return "V2_NEW_NEED_QTY" end
    if why == "qty_overflow" then return "V2_NEW_TOO_MUCH" end
    if why then return "V2_NEW_NEED_ITEM" end
    if #rows > WL.MAX_ITEMS then return "V2_NEW_TOO_MANY" end
  end
  return nil
end

-- Returns the id of the new order and whether it already went out, or nil and a text key.
function D.Publish(form)
  local problem = D.FormProblem(form)
  if problem then return nil, problem end
  local withItems = form.kind == "item" or form.kind == "give" or form.kind == "raid"
  local items, title, prof = {}, form.title, form.kind == "ench" and "ench" or form.prof
  if withItems then
    local parts, profs = {}, {}
    for _, l in ipairs(form.lines) do
      items[#items + 1] = { itemId = l.itemId, targetQty = l.qty }
      parts[#parts + 1] = string.format("%d × %s", l.qty, l.name)
      for p in pairs(Book().itemProf[l.itemId] or {}) do profs[#profs + 1] = p end
    end
    if form.kind ~= "raid" then title = table.concat(parts, ", ") end
    for i = 2, #profs do if profs[i] ~= profs[1] then profs = {} break end end
    prof = profs[1]
  end
  local fields, why = WIS.BuildPublishFields({
    kind = form.kind == "give" and "offer" or "help", title = Cut(WL.CleanText(title), WL.MAX_TITLE), body = "",
    profKey = prof, recipeId = form.kind == "ench" and form.recipeId or nil, items = items,
    deliveryMethod = withItems and (form.method or "mail") or nil, tabIndex = form.tab,
    raidPin = form.kind == "raid", dueAt = form.dueAt,
  })
  if not fields then return nil, why == "qty_overflow" and "V2_NEW_TOO_MUCH" or "V2_NEW_FAILED" end
  local sync = Sync()
  if fields.raidPin then sync:RefreshRoster() end
  local e, err = sync:Publish(fields)
  if not e then return nil, err == "full" and "V2_NEW_FULL" or "V2_NEW_FAILED" end
  if form.note and form.note:find("%S") then D.Chat(e.id, form.note) end
  return e.id, err ~= "not_sent"
end

-- End of the day `days` from today.
function D.DueIn(days)
  local t = date("*t", U.WallTime())
  local noon = time({ year = t.year, month = t.month, day = t.day, hour = 12, min = 0, sec = 0 })
  t = date("*t", noon + days * 86400)
  return time({ year = t.year, month = t.month, day = t.day, hour = 23, min = 59, sec = 0 })
end

-- Search -------------------------------------------------------------------

local PER_KIND = 40

-- Hits over everything. Each: { title, sub, where, icon, page, arg }.
function D.Search(text)
  local words = Words(text)
  local out = {}
  if #D.Fold(text) < 2 then return out end
  local function Collect(add)
    local hits = {}
    add(function(name, extra, make, fold)
      fold = fold or D.Fold(name)
      local at = Match(extra and (fold .. " " .. D.Fold(extra)) or fold, words)
      if at then hits[#hits + 1] = { at = at == 1 and 0 or 1, fold = fold, n = #hits, make = make } end
    end)
    table.sort(hits, function(a, b)
      if a.at ~= b.at then return a.at < b.at end
      if a.fold ~= b.fold then return a.fold < b.fold end
      return a.n < b.n
    end)
    for i = 1, math.min(PER_KIND, #hits) do out[#out + 1] = hits[i].make() end
  end

  Collect(function(check)
    for _, e in pairs((Workshop() or { entries = {} }).entries) do
      if type(e) == "table" and e.status == "open" and not e.removed then
        local title = D.JobTitle(e)
        check(title, e.title, function()
          return { title = title, sub = string.format(U.L("V2_FOUND_JOB"), U.DisplayCharName(e.creatorKey)),
            where = U.L("V2_NAV_WORKSHOP"), icon = JobIcon(e), page = "workshop",
            itemId = WL.PrimaryItemId(e), recipeId = e.recipeId, arg = { view = "job", id = e.id } }
        end)
      end
    end
  end)
  Collect(function(check)
    for _, r in ipairs(Book().list) do
      check(r.name, nil, function()
        local n = #D.Crafters(r)
        return { title = r.name, sub = n == 1 and string.format(U.L("V2_FOUND_RECIPE_ONE"), D.ProfName(r.prof))
          or string.format(U.L("V2_FOUND_RECIPE"), D.ProfName(r.prof), n),
          where = U.L("V2_TAB_RECIPES"), icon = r.icon or D.ItemIcon(r.itemId) or D.ProfIcon(r.prof),
          itemId = r.itemId, recipeId = r.recipeId, page = "workshop", arg = { view = "recipes", recipe = r.recipeId } }
      end, r.fold)
    end
  end)
  Collect(function(check)
    for _, m in ipairs(GR.GuildRoster.Snapshot().members) do
      local display = U.DisplayCharName(m.name)
      check(display, nil, function()
        local sub = m.level and string.format(U.L("V2_LEVEL"), m.level) or ""
        return { title = display, sub = sub .. ", " .. (m.online and (m.zone or U.L("V2_FILTER_ONLINE")) or U.L("V2_OFFLINE")),
          where = U.L("V2_NAV_GUILD"), symbol = "Gilde", page = "profile", arg = { name = m.name } }
      end)
    end
  end)
  local wanted = GR:GetModule("Wanted")
  if wanted then
    Collect(function(check)
      for _, w in ipairs((GR.WantedLogic.Sorted(wanted:State(), wanted:Now()))) do
        local display = U.DisplayCharName(w.key)
        check(display, nil, function()
          return { title = display, sub = string.format(U.L("V2_FOUND_WANTED"), D.Kills(w.level)),
            where = U.L("V2_NAV_WANTED"), symbol = "Wanted", page = "wanted", arg = { name = w.key } }
        end)
      end
    end)
  end
  local bank = (U.GetScopeDB() or {}).bank
  if bank then
    Collect(function(check)
      for _, s in ipairs(D.BankStock("")) do
        check(s.name, nil, function()
          return { title = s.name, sub = string.format(U.L("V2_FOUND_STOCK"), s.count, s.tabName), where = U.L("V2_NAV_BANK"),
            icon = D.ItemIcon(s.item), itemId = s.item, symbol = "Bank", page = "bank", arg = { view = "stock", name = s.name } }
        end)
      end
    end)
    local seen = {}
    Collect(function(check)
      for _, b in ipairs(GR.BankLog.Filter(bank, { see = D.TabFilter() })) do
        local name = KnownItemName(b.item) or tostring(b.name or ""):match("%[(.-)%]") or b.name or ""
        local key = name .. "|" .. tostring(b.kind) .. "|" .. tostring(b.who)
        if (b.kind == "deposit" or b.kind == "withdraw") and name ~= "" and not seen[key] then
          seen[key] = true
          check(name, nil, function()
            return { title = name, sub = string.format(U.L(b.kind == "deposit" and "V2_FOUND_IN" or "V2_FOUND_OUT"),
              U.DisplayCharName(b.who), D.Ago(b.t)), where = U.L("V2_NAV_BANK"), icon = D.ItemIcon(b.item),
              itemId = b.item, symbol = "Bank", page = "bank", arg = { name = name } }
          end)
        end
      end
    end)
  end
  return out
end

return D
