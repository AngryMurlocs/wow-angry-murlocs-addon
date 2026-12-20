-- Pure Guild Workshop board logic (no WoW APIs). Safe for CLI tests.
-- ApplyAction(ws, action, actor, roster, now) is the single mutation entry for
-- publish / pledge / close / officer remove / ship / receive / credit / clarify.
local GR = AngryMurlocs or {}
AngryMurlocs = GR
local WL = {}
GR.WorkshopLogic = WL

WL.MAX_TITLE = 80
WL.MAX_BODY = 400
WL.MAX_ENTRIES = 200 -- open entries only (see CountOpenEntries)
WL.MAX_ARCHIVE = 500 -- closed/cancelled kept separately from the open cap
WL.MAX_PLEDGE = 1000000
WL.MAX_DUE_AT = 2147483647 -- unix wall times (not qty-capped)
WL.MAX_CHAT_MSG = 200
WL.MAX_CHAT_HISTORY = 50
WL.MAX_ITEMS = 8

local function CharKey(name)
  if type(name) ~= "string" then return nil end
  local first = name:match("^[^%s%-]+")
  if not first or first == "" then return nil end
  return string.lower(first)
end
WL.CharKey = CharKey

local function Same(a, b)
  local ka, kb = CharKey(a), CharKey(b)
  return ka ~= nil and ka == kb
end
WL.Same = Same

local function CleanText(s, maxLen)
  s = tostring(s or ""):gsub("|", ""):gsub("[%c]", ""):gsub("\124", "")
  s = s:gsub("\\124", ""):gsub("\\n", " ")
  if maxLen and #s > maxLen then
    s = s:sub(1, maxLen)
  end
  return s
end
WL.CleanText = CleanText

function WL.Ensure(ws)
  ws = type(ws) == "table" and ws or {}
  ws.schema = tonumber(ws.schema) or 1
  ws.entries = type(ws.entries) == "table" and ws.entries or {}
  ws.tombstones = type(ws.tombstones) == "table" and ws.tombstones or {}
  ws.outbox = type(ws.outbox) == "table" and ws.outbox or {}
  ws.chat = type(ws.chat) == "table" and ws.chat or {}
  ws.deliveries = type(ws.deliveries) == "table" and ws.deliveries or {}
  ws.ui = type(ws.ui) == "table" and ws.ui or {}
  ws.readIds = type(ws.readIds) == "table" and ws.readIds or {}
  ws.nextSeq = math.max(1, math.floor(tonumber(ws.nextSeq) or 1))
  -- First introduction of the unread counter: treat every already-known entry as read
  -- so only jobs that arrive later (live or catchup) can appear as unread.
  if not ws.readSeeded then
    for id, e in pairs(ws.entries) do
      if type(e) == "table" then
        ws.readIds[tostring(id)] = true
      end
    end
    ws.readSeeded = true
  end
  return ws
end

--- Mark a workshop entry as read. Returns true when the set changed.
function WL.MarkWorkshopRead(ws, entryId)
  ws = WL.Ensure(ws)
  entryId = tostring(entryId or "")
  if entryId == "" or entryId == "demo" then return false end
  if ws.readIds[entryId] then return false end
  ws.readIds[entryId] = true
  return true
end

--- Open foreign jobs the viewer has not opened in detail yet.
function WL.CountUnreadWorkshop(ws, viewerKey)
  ws = WL.Ensure(ws)
  viewerKey = CharKey(viewerKey)
  local n = 0
  for id, e in pairs(ws.entries) do
    if type(e) == "table" and e.status == "open" then
      if not viewerKey or not Same(e.creatorKey, viewerKey) then
        if not ws.readIds[tostring(id)] then
          n = n + 1
        end
      end
    end
  end
  return n
end

function WL.MakeId(creator, created, seq)
  creator = CleanText(creator, 48)
  created = math.floor(tonumber(created) or 0)
  seq = math.floor(tonumber(seq) or 0)
  return string.format("%s~%d~%d", creator, created, seq)
end

function WL.MakeDeliveryId(memberKey, created, seq)
  return WL.MakeId(memberKey, created, seq)
end

--- Compact token embedded in mail subject/body for matching.
function WL.OrderCode(deliveryId)
  return "AMW:" .. CleanText(tostring(deliveryId or ""), 72)
end

function WL.ParseOrderCode(text)
  local s = tostring(text or "")
  local id = s:match("[Aa][Mm][Ww]:([%w%~%-%._]+)")
  return id
end

function WL.FindDeliveryByEvidenceKey(ws, evidenceKey)
  ws = WL.Ensure(ws)
  evidenceKey = tostring(evidenceKey or "")
  if evidenceKey == "" then return nil end
  for id, d in pairs(ws.deliveries) do
    if type(d) == "table" and tostring(d.evidenceKey or "") == evidenceKey then
      return d, id
    end
  end
  return nil
end

function WL.FindDelivery(ws, deliveryId)
  ws = WL.Ensure(ws)
  deliveryId = tostring(deliveryId or "")
  local d = ws.deliveries[deliveryId]
  if type(d) == "table" then return d, deliveryId end
  return nil
end

function WL.IsOfficer(roster, name)
  if type(roster) ~= "table" or not name then return false, "unknown_rank" end
  for i = 1, #roster do
    local m = roster[i]
    if type(m) == "table" and Same(m.name, name) then
      if tonumber(m.rankIndex) == 0 or m.officerCapable then
        return true, nil
      end
      return false, nil
    end
  end
  return false, "unknown_rank"
end

local function Int(v, lo, hi)
  local n = tonumber(v)
  if not n or n ~= n or math.floor(n) ~= n then return nil end
  if lo and n < lo then return nil end
  if hi and n > hi then return nil end
  return n
end

--- Merge items by itemId (sum qtys). Returns list, err, firstId, sumQty.
function WL.NormalizeItems(raw)
  local byId = {}
  local order = {}
  local list = type(raw) == "table" and raw or nil
  if list then
    for i = 1, #list do
      local row = list[i]
      if type(row) == "table" then
        local id = Int(row.itemId, 1, WL.MAX_PLEDGE)
        local qty = Int(row.targetQty or row.qty, 1, WL.MAX_PLEDGE)
        if id and qty then
          if not byId[id] then
            byId[id] = qty
            order[#order + 1] = id
          else
            byId[id] = math.min(WL.MAX_PLEDGE, byId[id] + qty)
          end
        end
      end
    end
  end
  if #order == 0 then
    return nil, "empty_items"
  end
  if #order > WL.MAX_ITEMS then
    return nil, "too_many_items"
  end
  local items = {}
  local sum = 0
  for i = 1, #order do
    local id = order[i]
    local qty = byId[id]
    items[#items + 1] = { itemId = id, targetQty = qty }
    sum = sum + qty
  end
  return items, nil, order[1], sum
end

function WL.EntryAcceptsItemId(entry, itemId)
  itemId = tonumber(itemId)
  if not itemId or not entry then return false end
  if type(entry.items) == "table" then
    for i = 1, #entry.items do
      if tonumber(entry.items[i].itemId) == itemId then return true end
    end
  end
  return tonumber(entry.itemId) == itemId
end

local function ApplyQtyFields(entry, action)
  local items, err, firstId, sum
  if type(action.items) == "table" and #action.items > 0 then
    items, err, firstId, sum = WL.NormalizeItems(action.items)
    if not items then return nil, err end
  else
    local tq = Int(action.targetQty, 1, WL.MAX_PLEDGE)
    local itemId = Int(action.itemId, 1, WL.MAX_PLEDGE)
    if not tq then return nil, "bad_target" end
    if not itemId then return nil, "bad_item" end
    items = { { itemId = itemId, targetQty = tq } }
    firstId, sum = itemId, tq
  end
  local method = action.deliveryMethod
  if method ~= "mail" and method ~= "guildbank" and method ~= "manual" then
    return nil, "bad_method"
  end
  entry.items = items
  entry.itemId = firstId
  entry.targetQty = sum
  entry.deliveryMethod = method
  if method == "guildbank" then
    entry.destination = type(action.destination) == "table" and action.destination or entry.destination
  else
    entry.destination = nil
  end
  return entry
end

--- unresolvedShipRem(d) = max(0, shipped - credited - clarified)
function WL.UnresolvedShipRem(d)
  if type(d) ~= "table" then return 0 end
  local shipped = math.max(0, math.floor(tonumber(d.shippedQty) or 0))
  local credited = math.max(0, math.floor(tonumber(d.creditedQty) or 0))
  local clarified = math.max(0, math.floor(tonumber(d.clarifiedOrReversedQty) or 0))
  return math.max(0, shipped - credited - clarified)
end

function WL.PrimaryItemId(entry)
  if type(entry) ~= "table" then return nil end
  if type(entry.items) == "table" and entry.items[1] then
    return tonumber(entry.items[1].itemId)
  end
  return tonumber(entry.itemId)
end

--- Distinct item positions on an entry (1 = unambiguous for legacy wire).
function WL.EntryItemCount(entry)
  if type(entry) ~= "table" then return 0 end
  if type(entry.items) == "table" and #entry.items > 0 then
    local n, seen = 0, {}
    for i = 1, #entry.items do
      local id = entry.items[i] and tonumber(entry.items[i].itemId)
      if id and id >= 1 and not seen[id] then
        seen[id] = true
        n = n + 1
      end
    end
    return n
  end
  if tonumber(entry.itemId) and tonumber(entry.itemId) >= 1 then return 1 end
  return 0
end

function WL.IsMultiItem(entry)
  return WL.EntryItemCount(entry) > 1
end

--- Delivery/credit item: never invent PrimaryItemId on multi-item orders.
-- Missing/invalid id on a single-item order may fall back to that sole item.
function WL.ResolveDeliveryItemId(entry, itemId)
  itemId = tonumber(itemId)
  if itemId and itemId >= 1 then
    if WL.ItemTargetQty(entry, itemId) or WL.EntryAcceptsItemId(entry, itemId) then
      return itemId
    end
    return nil
  end
  if WL.IsMultiItem(entry) then return nil end
  return WL.PrimaryItemId(entry)
end

function WL.ItemTargetQty(entry, itemId)
  itemId = tonumber(itemId)
  if not itemId or type(entry) ~= "table" then return nil end
  if type(entry.items) == "table" then
    for i = 1, #entry.items do
      local it = entry.items[i]
      if it and tonumber(it.itemId) == itemId then
        return Int(it.targetQty, 1, WL.MAX_PLEDGE)
      end
    end
  end
  if tonumber(entry.itemId) == itemId then
    return Int(entry.targetQty, 1, WL.MAX_PLEDGE)
  end
  return nil
end

function WL.ResolvePledgeItemId(entry, itemId)
  itemId = tonumber(itemId)
  if itemId and itemId >= 1 then
    if WL.ItemTargetQty(entry, itemId) or WL.EntryAcceptsItemId(entry, itemId) then
      return itemId
    end
    return nil
  end
  return WL.PrimaryItemId(entry)
end

local function SyncAssigneeAggregates(a)
  if type(a) ~= "table" then return end
  local p, c = 0, 0
  local anyPending = false
  local priorMirror = nil
  if type(a.byItem) == "table" then
    for _, slot in pairs(a.byItem) do
      if type(slot) == "table" then
        p = p + math.max(0, math.floor(tonumber(slot.pledged) or 0))
        c = c + math.max(0, math.floor(tonumber(slot.confirmed) or 0))
        if slot.pending then
          anyPending = true
          if priorMirror == nil then
            priorMirror = math.max(0, math.floor(tonumber(slot.priorPledged) or 0))
          end
        end
      end
    end
  end
  a.pledged = p
  a.confirmed = c
  if anyPending then
    a.pending = true
    a.priorPledged = priorMirror
  else
    if type(a.byItem) == "table" then
      a.pending = nil
      a.priorPledged = nil
    end
  end
end
WL.SyncAssigneeAggregates = SyncAssigneeAggregates

--- Migrate legacy assignee (only aggregates) onto PrimaryItemId byItem slot.
function WL.EnsureAssigneeByItem(a, entry)
  if type(a) ~= "table" then return a end
  a.byItem = type(a.byItem) == "table" and a.byItem or {}
  local has = false
  for _ in pairs(a.byItem) do has = true break end
  if not has then
    local pid = WL.PrimaryItemId(entry)
    local pled = math.max(0, math.floor(tonumber(a.pledged) or 0))
    local conf = math.max(0, math.floor(tonumber(a.confirmed) or 0))
    if pid and (pled > 0 or conf > 0 or a.pending) then
      a.byItem[pid] = {
        pledged = pled,
        confirmed = conf,
        pending = a.pending and true or nil,
        priorPledged = a.priorPledged and math.max(0, math.floor(tonumber(a.priorPledged) or 0)) or nil,
      }
    end
  end
  SyncAssigneeAggregates(a)
  return a
end

local function GetByItemSlot(a, itemId)
  itemId = tonumber(itemId)
  if type(a) ~= "table" or not itemId then
    return { pledged = 0, confirmed = 0 }
  end
  a.byItem = type(a.byItem) == "table" and a.byItem or {}
  local slot = a.byItem[itemId]
  if type(slot) ~= "table" then
    return { pledged = 0, confirmed = 0 }
  end
  return {
    pledged = math.max(0, math.floor(tonumber(slot.pledged) or 0)),
    confirmed = math.max(0, math.floor(tonumber(slot.confirmed) or 0)),
    pending = slot.pending and true or nil,
    priorPledged = slot.priorPledged and math.max(0, math.floor(tonumber(slot.priorPledged) or 0)) or nil,
  }
end

local function SetByItemSlot(a, itemId, slot)
  itemId = tonumber(itemId)
  if type(a) ~= "table" or not itemId then return end
  a.byItem = type(a.byItem) == "table" and a.byItem or {}
  if not slot or ((tonumber(slot.pledged) or 0) <= 0 and (tonumber(slot.confirmed) or 0) <= 0 and not slot.pending) then
    a.byItem[itemId] = nil
  else
    a.byItem[itemId] = {
      pledged = math.max(0, math.floor(tonumber(slot.pledged) or 0)),
      confirmed = math.max(0, math.floor(tonumber(slot.confirmed) or 0)),
      pending = slot.pending and true or nil,
      priorPledged = slot.priorPledged and math.max(0, math.floor(tonumber(slot.priorPledged) or 0)) or nil,
    }
  end
  SyncAssigneeAggregates(a)
end

local function DeliveryItemId(d, entry)
  local id = d and tonumber(d.itemId)
  if id and id >= 1 then return id end
  return WL.ResolveDeliveryItemId(entry, nil)
end

--- Min pledge = confirmed + unresolved ship remainders (optionally per itemId).
function WL.MinPledge(ws, entryId, memberKey, itemId)
  ws = WL.Ensure(ws)
  entryId = tostring(entryId or "")
  memberKey = CharKey(memberKey)
  if entryId == "" or not memberKey then return 0 end
  local e = ws.entries[entryId]
  itemId = itemId and tonumber(itemId) or nil
  local confirmed = 0
  if e and type(e.assignees) == "table" then
    local a = e.assignees[memberKey]
    if a then
      WL.EnsureAssigneeByItem(a, e)
      if itemId then
        confirmed = GetByItemSlot(a, itemId).confirmed
      else
        confirmed = math.max(0, math.floor(tonumber(a.confirmed) or 0))
      end
    end
  end
  local rem = 0
  for _, d in pairs(ws.deliveries) do
    if type(d) == "table" and d.entryId == entryId and CharKey(d.memberKey) == memberKey then
      if not itemId or DeliveryItemId(d, e) == itemId then
        rem = rem + WL.UnresolvedShipRem(d)
      end
    end
  end
  return confirmed + rem
end

--- Sum pledged across assignees; optional itemId scopes to that item.
function WL.SumPledged(entry, itemId)
  local n = 0
  if type(entry) ~= "table" or type(entry.assignees) ~= "table" then return 0 end
  itemId = itemId and tonumber(itemId) or nil
  for _, a in pairs(entry.assignees) do
    if type(a) == "table" then
      WL.EnsureAssigneeByItem(a, entry)
      if itemId then
        n = n + GetByItemSlot(a, itemId).pledged
      else
        n = n + math.max(0, math.floor(tonumber(a.pledged) or 0))
      end
    end
  end
  return n
end

function WL.SumConfirmed(entry, itemId)
  local n = 0
  if type(entry) ~= "table" or type(entry.assignees) ~= "table" then return 0 end
  itemId = itemId and tonumber(itemId) or nil
  for _, a in pairs(entry.assignees) do
    if type(a) == "table" then
      WL.EnsureAssigneeByItem(a, entry)
      if itemId then
        n = n + GetByItemSlot(a, itemId).confirmed
      else
        n = n + math.max(0, math.floor(tonumber(a.confirmed) or 0))
      end
    end
  end
  return n
end

--- Free slots for whole entry or one itemId.
function WL.FreePledgeSlots(entry, itemId)
  itemId = itemId and tonumber(itemId) or nil
  if itemId then
    local target = WL.ItemTargetQty(entry, itemId)
    if not target then return nil end
    return math.max(0, target - WL.SumPledged(entry, itemId))
  end
  local target = Int(entry and entry.targetQty, 1, WL.MAX_PLEDGE)
  if not target then return nil end
  return math.max(0, target - WL.SumPledged(entry))
end

local function IsOpen(e)
  return e and e.status == "open" and not e.removed
end

local function SnapshotAssignee(a)
  if type(a) ~= "table" then return { pledged = 0, confirmed = 0, role = "helper" } end
  return {
    pledged = math.max(0, math.floor(tonumber(a.pledged) or 0)),
    confirmed = math.max(0, math.floor(tonumber(a.confirmed) or 0)),
    role = (a.role == "provider" or a.role == "helper") and a.role or "helper",
  }
end

local function AssigneeEmpty(a)
  if type(a) ~= "table" then return true end
  if (tonumber(a.pledged) or 0) > 0 or (tonumber(a.confirmed) or 0) > 0 then return false end
  if a.pending then return false end
  if type(a.byItem) == "table" then
    for _ in pairs(a.byItem) do return false end
  end
  return true
end

--- Appointment / standing without craft payload — visible to everyone.
-- profKey alone is a standing category icon, not a craft filter.
function WL.IsGeneralJob(e)
  if type(e) ~= "table" then return true end
  if tonumber(e.recipeId) then return false end
  if tonumber(e.targetQty) then return false end
  if tonumber(e.itemId) then return false end
  if type(e.items) == "table" then
    for i = 1, #e.items do
      if tonumber(e.items[i] and e.items[i].itemId) then return false end
    end
  end
  return true
end

local function ViewerHasProf(viewerProfs, key)
  if type(viewerProfs) ~= "table" or type(key) ~= "string" or key == "" then return false end
  return viewerProfs[key] == true
end

local function ItemMatchesViewer(itemId, viewerProfs, itemProfById)
  itemId = tonumber(itemId)
  if not itemId or type(itemProfById) ~= "table" then return false end
  local p = itemProfById[itemId]
  if type(p) == "string" then
    return ViewerHasProf(viewerProfs, p)
  end
  if type(p) == "table" then
    for k, v in pairs(p) do
      if v == true and ViewerHasProf(viewerProfs, k) then return true end
      if type(v) == "string" and ViewerHasProf(viewerProfs, v) then return true end
    end
  end
  return false
end

--- Craft/enchant job relevant to viewer's professions.
-- viewerProfs: { alch = true, ench = true, ... }
-- itemProfById: { [itemId] = "alch" } or { [itemId] = { alch = true } }
function WL.RelevantToViewer(e, viewerProfs, itemProfById)
  if type(e) ~= "table" then return false end
  if e.raidPin then return true end -- raid jobs visible to everyone
  if WL.IsGeneralJob(e) then return true end
  viewerProfs = viewerProfs or {}
  itemProfById = itemProfById or {}
  local pk = e.profKey
  if type(pk) == "string" and pk ~= "" and ViewerHasProf(viewerProfs, pk) then
    return true
  end
  if tonumber(e.recipeId) and ViewerHasProf(viewerProfs, "ench") then
    return true
  end
  if ItemMatchesViewer(e.itemId, viewerProfs, itemProfById) then return true end
  if type(e.items) == "table" then
    for i = 1, #e.items do
      if ItemMatchesViewer(e.items[i] and e.items[i].itemId, viewerProfs, itemProfById) then
        return true
      end
    end
  end
  return false
end

--- List entries for UI filter: open | all | mine | done
-- opts (optional): { viewerProfs = {...}, itemProfById = {...} }
-- "open" = open + (involved OR RelevantToViewer); "all" = every open entry.
function WL.List(ws, filter, viewer, now, opts)
  ws = WL.Ensure(ws)
  filter = filter or "open"
  viewer = CharKey(viewer)
  now = tonumber(now) or 0
  opts = type(opts) == "table" and opts or {}
  local out = {}
  for id, e in pairs(ws.entries) do
    if type(e) == "table" and not e.removed then
      local status = e.status or "open"
      local mine = viewer and (Same(e.creatorKey, viewer)
        or (type(e.assignees) == "table" and e.assignees[viewer] ~= nil))
      local include = false
      if filter == "open" then
        if status == "open" then
          include = mine
            or WL.RelevantToViewer(e, opts.viewerProfs, opts.itemProfById)
        end
      elseif filter == "all" then
        include = status == "open"
      elseif filter == "mine" then
        include = mine == true
      elseif filter == "done" then
        include = status == "closed" or status == "cancelled"
      else
        include = true
      end
      if include then
        out[#out + 1] = e
      end
    end
  end
  table.sort(out, function(a, b)
    local pa, pb = a.raidPin and true or false, b.raidPin and true or false
    if pa ~= pb then return pa end -- raid pins first
    local ta, tb = tonumber(a.updatedAt) or 0, tonumber(b.updatedAt) or 0
    if ta ~= tb then return ta > tb end
    return tostring(a.id) < tostring(b.id)
  end)
  return out
end

--- Open entries where viewer is an assignee (Overview "For you" cards).
function WL.ListForYou(ws, viewer)
  ws = WL.Ensure(ws)
  viewer = CharKey(viewer)
  local out = {}
  if not viewer then return out end
  for _, e in pairs(ws.entries) do
    if type(e) == "table" and not e.removed and (e.status or "open") == "open"
        and type(e.assignees) == "table" and e.assignees[viewer] ~= nil then
      out[#out + 1] = e
    end
  end
  table.sort(out, function(a, b)
    local ta, tb = tonumber(a.updatedAt) or 0, tonumber(b.updatedAt) or 0
    if ta ~= tb then return ta > tb end
    return tostring(a.id) < tostring(b.id)
  end)
  return out
end

--- Open raid-pinned or general (standing/appointment) jobs for Overview (all members).
function WL.ListOverviewGuild(ws)
  ws = WL.Ensure(ws)
  local out = {}
  for _, e in pairs(ws.entries) do
    if type(e) == "table" and not e.removed and (e.status or "open") == "open" then
      if e.raidPin or WL.IsGeneralJob(e) then
        out[#out + 1] = e
      end
    end
  end
  table.sort(out, function(a, b)
    local pa, pb = a.raidPin and true or false, b.raidPin and true or false
    if pa ~= pb then return pa end
    local ta, tb = tonumber(a.updatedAt) or 0, tonumber(b.updatedAt) or 0
    if ta ~= tb then return ta > tb end
    return tostring(a.id) < tostring(b.id)
  end)
  return out
end

local function SetRaidPin(entry, actor, now, on)
  if on then
    entry.raidPin = true
    entry.raidPinnedAt = now
    entry.raidPinnedBy = actor
  else
    entry.raidPin = nil
    entry.raidPinnedAt = nil
    entry.raidPinnedBy = nil
  end
end

--- Officer/leader only. softTrust no longer grants pin rights (1.0.0 rule).
-- unknown_rank → "defer" so UI can wait for roster; never treat as officer.
function WL.CanRaidPin(roster, actor, softTrust)
  local ok, why = WL.IsOfficer(roster, actor)
  if ok then return true, nil end
  if why == "unknown_rank" then return false, "defer" end
  return false, "not_officer"
end

function WL.CountOpenEntries(ws)
  ws = WL.Ensure(ws)
  local n = 0
  for _, e in pairs(ws.entries) do
    if type(e) == "table" and e.status == "open" then n = n + 1 end
  end
  return n
end

function WL.CountArchivedEntries(ws)
  ws = WL.Ensure(ws)
  local n = 0
  for _, e in pairs(ws.entries) do
    if type(e) == "table" and e.status ~= "open" then n = n + 1 end
  end
  return n
end

--- Move oldest archived entries out when over MAX_ARCHIVE (tombstone preserved).
function WL.PruneArchive(ws, now)
  ws = WL.Ensure(ws)
  local archived = {}
  for id, e in pairs(ws.entries) do
    if type(e) == "table" and e.status ~= "open" then
      archived[#archived + 1] = { id = id, t = tonumber(e.updatedAt) or tonumber(e.createdAt) or 0 }
    end
  end
  if #archived <= WL.MAX_ARCHIVE then return 0 end
  table.sort(archived, function(a, b) return a.t < b.t end)
  local drop = #archived - WL.MAX_ARCHIVE
  local removed = 0
  for i = 1, drop do
    local id = archived[i].id
    ws.entries[id] = nil
    ws.tombstones[id] = ws.tombstones[id] or { rev = 0, at = now or 0, reason = "archive_prune" }
    removed = removed + 1
  end
  return removed
end

function WL.EnsureChat(ws, entryId)
  ws = WL.Ensure(ws)
  entryId = tostring(entryId or "")
  ws.chat[entryId] = type(ws.chat[entryId]) == "table" and ws.chat[entryId] or { msgs = {} }
  local bag = ws.chat[entryId]
  bag.msgs = type(bag.msgs) == "table" and bag.msgs or {}
  return bag
end

function WL.ListChat(ws, entryId)
  local bag = WL.EnsureChat(ws, entryId)
  return bag.msgs
end

--[[
  action.op:
    publish / pledge / withdraw / close / remove / confirm_pledge
    ship / receive / credit / clarify / raid_pin / raid_unpin
    chat: entryId, text, msgId?, created?
]]
function WL.ApplyAction(ws, action, actor, roster, now)
  ws = WL.Ensure(ws)
  action = action or {}
  actor = tostring(actor or "")
  now = math.floor(tonumber(now) or 0)
  if actor == "" then return nil, "bad_actor" end
  local actorKey = CharKey(actor)
  if not actorKey then return nil, "bad_actor" end
  local op = action.op

  if op == "publish" then
    local kind = action.kind
    if kind ~= "help" and kind ~= "offer" then return nil, "bad_kind" end
    local title = CleanText(action.title, WL.MAX_TITLE)
    if title == "" then return nil, "empty_title" end
    local body = CleanText(action.body, WL.MAX_BODY)
    local created = math.floor(tonumber(action.created) or now)
    local seq = math.floor(tonumber(action.seq) or ws.nextSeq)
    if seq >= ws.nextSeq then ws.nextSeq = seq + 1 end
    local id = action.id or WL.MakeId(actor, created, seq)
    if ws.tombstones[id] then return nil, "tombstone" end
    local existing = ws.entries[id]
    if existing then
      if not Same(existing.creatorKey, actor) then return nil, "not_creator" end
      if existing.status ~= "open" then return nil, "closed" end
      existing.title = title
      existing.body = body
      existing.profKey = action.profKey and CleanText(action.profKey, 32) or existing.profKey
      existing.recipeId = Int(action.recipeId, 1, WL.MAX_PLEDGE) or existing.recipeId
      existing.dueAt = Int(action.dueAt, 0, WL.MAX_DUE_AT) or existing.dueAt
      if (type(action.items) == "table" and #action.items > 0)
        or action.targetQty ~= nil or action.itemId ~= nil then
        local ok, aerr = ApplyQtyFields(existing, action)
        if not ok then return nil, aerr end
      end
      if action.raidPin then
        local can = WL.CanRaidPin(roster, actor, nil)
        if can then SetRaidPin(existing, actor, now, true) end
        -- Non-officer / unknown rank: ignore raidPin, publish still succeeds.
      end
      existing.revision = (tonumber(existing.revision) or 0) + 1
      existing.updatedAt = now
      return existing, nil
    end
    WL.PruneArchive(ws, now)
    if WL.CountOpenEntries(ws) >= WL.MAX_ENTRIES then return nil, "full" end
    local entry = {
      id = id,
      creatorKey = actor,
      revision = 1,
      kind = kind,
      title = title,
      body = body,
      profKey = action.profKey and CleanText(action.profKey, 32) or nil,
      recipeId = Int(action.recipeId, 1, WL.MAX_PLEDGE),
      dueAt = Int(action.dueAt, 0, WL.MAX_DUE_AT),
      status = "open",
      createdAt = created,
      updatedAt = now,
      assignees = {},
    }
    if (type(action.items) == "table" and #action.items > 0)
      or action.targetQty ~= nil or action.itemId ~= nil then
      local ok, aerr = ApplyQtyFields(entry, action)
      if not ok then return nil, aerr end
    end
    -- Raid pin on create requires officer/leader (same rule as later pin ops).
    if action.raidPin then
      local can = WL.CanRaidPin(roster, actor, nil)
      if can then SetRaidPin(entry, actor, now, true) end
    end
    ws.entries[id] = entry
    return entry, nil
  end

  if op == "raid_pin" or op == "raid_unpin" then
    local id = tostring(action.id or "")
    local e = ws.entries[id]
    if not e or not IsOpen(e) then return nil, "missing" end
    local can, cerr = WL.CanRaidPin(roster, actor, nil)
    if not can then return nil, cerr or "not_officer" end
    local wantOn = (op == "raid_pin")
    local already = not not e.raidPin
    if already == wantOn then
      -- Duplicate pin/unpin from wire: no revision bump.
      return e, "noop"
    end
    SetRaidPin(e, actor, now, wantOn)
    e.revision = (tonumber(e.revision) or 0) + 1
    e.updatedAt = now
    return e, nil
  end

  if op == "confirm_pledge" then
    local id = tostring(action.id or "")
    local e = ws.entries[id]
    if not e or not IsOpen(e) then return nil, "missing" end
    if not Same(e.creatorKey, actor) then return nil, "not_creator" end
    local memberKey = CharKey(action.memberKey)
    if not memberKey then return nil, "bad_member" end
    local pledged = Int(action.pledged, 0, WL.MAX_PLEDGE)
    if pledged == nil then return nil, "bad_pledged" end
    local itemId = WL.ResolvePledgeItemId(e, action.itemId)
    if e.targetQty and not itemId then return nil, "bad_item" end
    e.assignees = e.assignees or {}
    local a = e.assignees[memberKey] or { role = "helper", byItem = {} }
    WL.EnsureAssigneeByItem(a, e)
    a.role = action.role or a.role or "helper"
    if itemId then
      local curSlot = GetByItemSlot(a, itemId)
      local minP = WL.MinPledge(ws, id, memberKey, itemId)
      if pledged < minP then return nil, "below_reserved" end
      local target = WL.ItemTargetQty(e, itemId)
      if target then
        local others = WL.SumPledged(e, itemId) - curSlot.pledged
        if others + pledged > target then return nil, "over_target" end
      end
      if pledged == 0 and curSlot.confirmed == 0 and minP == 0 then
        SetByItemSlot(a, itemId, nil)
      else
        SetByItemSlot(a, itemId, {
          pledged = pledged,
          confirmed = curSlot.confirmed,
        })
      end
    else
      -- Non-qty signup (appointment/standing): keep aggregate-only assignee.
      local minP = WL.MinPledge(ws, id, memberKey)
      if pledged < minP then return nil, "below_reserved" end
      if pledged == 0 and minP == 0 then
        e.assignees[memberKey] = nil
        e.revision = (tonumber(e.revision) or 0) + 1
        e.updatedAt = now
        return e, nil
      end
      a.pledged = pledged
      a.confirmed = math.max(0, math.floor(tonumber(a.confirmed) or 0))
      a.byItem = a.byItem or {}
    end
    if AssigneeEmpty(a) then
      e.assignees[memberKey] = nil
    else
      e.assignees[memberKey] = a
    end
    e.revision = (tonumber(e.revision) or 0) + 1
    e.updatedAt = now
    return e, nil
  end

  if op == "pledge" then
    -- Member proposes absolute pledge; stored as pending outbox by Sync.
    -- When applied locally as creator-path shortcut (tests), behave like confirm.
    local id = tostring(action.id or "")
    local e = ws.entries[id]
    if not e or not IsOpen(e) then return nil, "missing" end
    local pledged = Int(action.pledged, 0, WL.MAX_PLEDGE)
    if pledged == nil then return nil, "bad_pledged" end
    local itemId = WL.ResolvePledgeItemId(e, action.itemId)
    if e.targetQty and not itemId then return nil, "bad_item" end
    if Same(e.creatorKey, actor) or action.asCreator then
      return WL.ApplyAction(ws, {
        op = "confirm_pledge",
        id = id,
        memberKey = actor,
        pledged = pledged,
        role = action.role,
        itemId = itemId,
      }, e.creatorKey, roster, now)
    end
    e.assignees = e.assignees or {}
    local a = e.assignees[actorKey] or { role = "helper", byItem = {} }
    WL.EnsureAssigneeByItem(a, e)
    a.role = action.role or a.role or "helper"
    if itemId then
      local curSlot = GetByItemSlot(a, itemId)
      local minP = WL.MinPledge(ws, id, actor, itemId)
      if pledged < minP then return nil, "below_reserved" end
      local target = WL.ItemTargetQty(e, itemId)
      if target then
        local others = WL.SumPledged(e, itemId) - curSlot.pledged
        if others + pledged > target then return nil, "over_target" end
      end
      local prior = 0
      if curSlot.pending and curSlot.priorPledged then
        prior = curSlot.priorPledged
      elseif not curSlot.pending then
        prior = curSlot.pledged
      end
      SetByItemSlot(a, itemId, {
        pledged = pledged,
        confirmed = curSlot.confirmed,
        pending = true,
        priorPledged = prior,
      })
    else
      local minP = WL.MinPledge(ws, id, actor)
      if pledged < minP then return nil, "below_reserved" end
      local prior = 0
      if a.pending and tonumber(a.priorPledged) then
        prior = math.max(0, math.floor(tonumber(a.priorPledged) or 0))
      elseif not a.pending then
        prior = math.max(0, math.floor(tonumber(a.pledged) or 0))
      end
      a.pledged = pledged
      a.pending = true
      a.priorPledged = prior
    end
    e.assignees[actorKey] = a
    e.updatedAt = now
    return e, "pending"
  end

  if op == "withdraw" then
    local id = tostring(action.id or "")
    local e = ws.entries[id]
    if not e or not IsOpen(e) then return nil, "missing" end
    local itemId = tonumber(action.itemId)
    if e.targetQty and itemId then
      itemId = WL.ResolvePledgeItemId(e, itemId)
      if not itemId then return nil, "bad_item" end
      local minP = WL.MinPledge(ws, id, actor, itemId)
      if minP > 0 then
        return WL.ApplyAction(ws, {
          op = "pledge",
          id = id,
          pledged = minP,
          itemId = itemId,
          asCreator = Same(e.creatorKey, actor),
        }, actor, roster, now)
      end
      e.assignees = e.assignees or {}
      local a = e.assignees[actorKey]
      if a then
        WL.EnsureAssigneeByItem(a, e)
        SetByItemSlot(a, itemId, nil)
        if AssigneeEmpty(a) then
          e.assignees[actorKey] = nil
        else
          e.assignees[actorKey] = a
        end
      end
      e.revision = (tonumber(e.revision) or 0) + 1
      e.updatedAt = now
      return e, nil
    end
    -- Full withdraw (no itemId): clamp to total MinPledge or clear.
    local minP = WL.MinPledge(ws, id, actor)
    if minP > 0 then
      -- Clamp each byItem slot to its min; keep assignee.
      e.assignees = e.assignees or {}
      local a = e.assignees[actorKey]
      if a then
        WL.EnsureAssigneeByItem(a, e)
        if type(a.byItem) == "table" then
          local ids = {}
          for iid in pairs(a.byItem) do ids[#ids + 1] = iid end
          for i = 1, #ids do
            local iid = ids[i]
            local slotMin = WL.MinPledge(ws, id, actor, iid)
            local slot = GetByItemSlot(a, iid)
            if slotMin <= 0 then
              SetByItemSlot(a, iid, nil)
            elseif slot.pledged > slotMin then
              SetByItemSlot(a, iid, { pledged = slotMin, confirmed = slot.confirmed })
            end
          end
          if AssigneeEmpty(a) then
            e.assignees[actorKey] = nil
          else
            e.assignees[actorKey] = a
          end
        else
          return WL.ApplyAction(ws, {
            op = "pledge",
            id = id,
            pledged = minP,
            asCreator = Same(e.creatorKey, actor),
          }, actor, roster, now)
        end
      end
      e.revision = (tonumber(e.revision) or 0) + 1
      e.updatedAt = now
      return e, nil
    end
    e.assignees = e.assignees or {}
    e.assignees[actorKey] = nil
    e.revision = (tonumber(e.revision) or 0) + 1
    e.updatedAt = now
    return e, nil
  end

  if op == "close" then
    local id = tostring(action.id or "")
    local e = ws.entries[id]
    if not e then return nil, "missing" end
    if not Same(e.creatorKey, actor) then return nil, "not_creator" end
    local st = action.status
    if st ~= "closed" and st ~= "cancelled" then st = "closed" end
    e.status = st
    e.revision = (tonumber(e.revision) or 0) + 1
    e.updatedAt = now
    return e, nil
  end

  if op == "remove" then
    local id = tostring(action.id or "")
    local e = ws.entries[id]
    local tomb = ws.tombstones[id]
    local wireRev = tonumber(action.wireRev)
    local reason = "officer_remove"
    if e and Same(e.creatorKey, actor) then
      reason = "creator_remove"
    else
      local ok, why = WL.IsOfficer(roster, actor)
      if why == "unknown_rank" then return nil, "defer" end
      if not ok then return nil, "not_officer" end
    end
    -- Received delete stores the wire revision. Local delete still bumps by 1.
    if action.received and wireRev ~= nil then
      if e and (tonumber(e.revision) or 0) > wireRev then
        return nil, "stale"
      end
      if tomb and (tonumber(tomb.rev) or 0) >= wireRev then
        return tomb, "noop"
      end
      if not e and not tomb and reason ~= "officer_remove" then
        return nil, "missing"
      end
      if not e and not tomb then
        -- Officer delete before the job is known: remember the wire revision.
        ws.tombstones[id] = { rev = wireRev, closedAt = now, reason = reason }
        return ws.tombstones[id], nil
      end
      ws.tombstones[id] = { rev = wireRev, closedAt = now, reason = reason }
      if e then
        e.removed = true
        e.status = "cancelled"
        e.revision = wireRev
        e.updatedAt = now
      end
      ws.entries[id] = nil
      return ws.tombstones[id], nil
    end
    if not e and not tomb then return nil, "missing" end
    local rev = e and (tonumber(e.revision) or 0) or (tomb and tomb.rev) or 0
    ws.tombstones[id] = { rev = rev + 1, closedAt = now, reason = reason }
    if e then
      e.removed = true
      e.status = "cancelled"
      e.revision = rev + 1
      e.updatedAt = now
    end
    ws.entries[id] = nil
    return ws.tombstones[id], nil
  end

  if op == "ship" then
    local entryId = tostring(action.entryId or action.id or "")
    local e = ws.entries[entryId]
    if not e or not IsOpen(e) then return nil, "missing" end
    if not e.targetQty then return nil, "not_qty" end
    local qty = Int(action.shippedQty, 1, WL.MAX_PLEDGE)
    if not qty then return nil, "bad_qty" end
    if action.failed or action.cod then return nil, "blocked" end
    e.assignees = e.assignees or {}
    local a = e.assignees[actorKey]
    if not a then return nil, "not_assignee" end
    local seq = math.floor(tonumber(action.seq) or ws.nextSeq)
    if seq >= ws.nextSeq then ws.nextSeq = seq + 1 end
    local deliveryId = tostring(action.deliveryId or WL.MakeDeliveryId(actor, now, seq))
    local existing = ws.deliveries[deliveryId]
    if existing then
      if existing.status == "failed" then return nil, "failed" end
      -- Merge into a credit-first / ambiguous shell (fill member, item, qty).
      local shipItemId = WL.ResolveDeliveryItemId(e, action.itemId)
      if (not existing.memberKey or existing.memberKey == "unknown") and actorKey then
        existing.memberKey = actorKey
      end
      if not tonumber(existing.itemId) and shipItemId then
        existing.itemId = shipItemId
        existing.needsItem = nil
      end
      existing.shippedQty = math.max(math.floor(tonumber(existing.shippedQty) or 0), qty)
      if action.evidenceKey then
        existing.evidenceKey = tostring(action.evidenceKey)
      end
      if action.method then existing.method = action.method end
      if existing.status == "received" or (tonumber(existing.receivedQty) or 0) > 0 then
        -- keep received/credited; still a valid ship notice
      elseif existing.status ~= "credited" then
        existing.status = "sent"
      end
      existing.shippedAt = existing.shippedAt or now
      -- Ensure assignee floor for in-transit.
      WL.EnsureAssigneeByItem(a, e)
      local bindId = tonumber(existing.itemId) or shipItemId
      if bindId then
        local slot = GetByItemSlot(a, bindId)
        local minP = WL.MinPledge(ws, entryId, actorKey, bindId)
        if slot.pledged < minP then
          SetByItemSlot(a, bindId, { pledged = minP, confirmed = slot.confirmed })
        end
      end
      e.assignees[actorKey] = a
      e.updatedAt = now
      return existing, "dup"
    end
    -- evidenceKey merge: two local ids for same deposit → reuse first
    if action.evidenceKey then
      local byEv = WL.FindDeliveryByEvidenceKey(ws, action.evidenceKey)
      if byEv then return byEv, "dup_evidence" end
    end
    local shipItemId = WL.ResolveDeliveryItemId(e, action.itemId)
    if WL.IsMultiItem(e) and not shipItemId then
      return nil, "need_item"
    end
    local d = {
      id = deliveryId,
      entryId = entryId,
      memberKey = actorKey,
      itemId = shipItemId,
      shippedQty = qty,
      shippedAt = now,
      receivedQty = 0,
      creditedQty = 0,
      clarifiedOrReversedQty = 0,
      evidenceKey = action.evidenceKey and tostring(action.evidenceKey) or nil,
      method = action.method or e.deliveryMethod,
      status = "sent",
      orderCode = WL.OrderCode(deliveryId),
    }
    ws.deliveries[deliveryId] = d
    -- Keep pledge floor covering in-transit (per item when known).
    WL.EnsureAssigneeByItem(a, e)
    if shipItemId then
      local slot = GetByItemSlot(a, shipItemId)
      local minP = WL.MinPledge(ws, entryId, actorKey, shipItemId)
      if slot.pledged < minP then
        SetByItemSlot(a, shipItemId, { pledged = minP, confirmed = slot.confirmed })
      end
    else
      local minP = WL.MinPledge(ws, entryId, actorKey)
      if (tonumber(a.pledged) or 0) < minP then
        a.pledged = minP
      end
    end
    e.assignees[actorKey] = a
    e.updatedAt = now
    return d, nil
  end

  if op == "receive" then
    local deliveryId = action.deliveryId and tostring(action.deliveryId) or nil
    local d
    if action.evidenceKey then
      d = WL.FindDeliveryByEvidenceKey(ws, action.evidenceKey)
      if d then deliveryId = d.id end
    end
    if not d and deliveryId then
      d = ws.deliveries[deliveryId]
    end
    -- Create shell delivery from evidence if ship notice not yet seen (creator offline reorder).
    if not d then
      local entryId = tostring(action.entryId or "")
      local memberKey = CharKey(action.memberKey)
      local e = ws.entries[entryId]
      if not e or not memberKey then return nil, "missing" end
      local seq = math.floor(tonumber(action.seq) or ws.nextSeq)
      if seq >= ws.nextSeq then ws.nextSeq = seq + 1 end
      deliveryId = deliveryId or WL.MakeDeliveryId(memberKey, now, seq)
      if action.evidenceKey then
        local byEv = WL.FindDeliveryByEvidenceKey(ws, action.evidenceKey)
        if byEv then
          d = byEv
          deliveryId = byEv.id
        end
      end
      if not d then
        local recvItemId = WL.ResolveDeliveryItemId(e, action.itemId)
        d = {
          id = deliveryId,
          entryId = entryId,
          memberKey = memberKey,
          itemId = recvItemId,
          shippedQty = math.max(0, math.floor(tonumber(action.shippedQty) or tonumber(action.receivedQty) or 0)),
          shippedAt = now,
          receivedQty = 0,
          creditedQty = 0,
          clarifiedOrReversedQty = 0,
          evidenceKey = action.evidenceKey and tostring(action.evidenceKey) or nil,
          method = action.method or e.deliveryMethod,
          status = "sent",
          orderCode = WL.OrderCode(deliveryId),
        }
        ws.deliveries[deliveryId] = d
      end
    end
    if d.status == "failed" then return nil, "failed" end
    -- Attach itemId when a later message supplies it (credit-before-ship / WPDI).
    if action.itemId and not tonumber(d.itemId) then
      local bind = WL.ResolveDeliveryItemId(ws.entries[d.entryId], action.itemId)
      if bind then d.itemId = bind end
    end
    local recv = Int(action.receivedQty, 0, WL.MAX_PLEDGE)
    if recv == nil then return nil, "bad_qty" end
    -- Cumulative received: never decrease.
    d.receivedQty = math.max(math.floor(tonumber(d.receivedQty) or 0), recv)
    if action.evidenceKey then
      d.evidenceKey = tostring(action.evidenceKey)
    end
    if d.receivedQty > 0 then d.status = "received" end
    d.receivedAt = now
    return d, nil
  end

  if op == "credit" then
    local deliveryId = tostring(action.deliveryId or "")
    local d = ws.deliveries[deliveryId]
    if not d then return nil, "missing" end
    local e = ws.entries[d.entryId]
    if not e then return nil, "missing" end
    if not Same(e.creatorKey, actor) then return nil, "not_creator" end
    e.assignees = e.assignees or {}
    local mk = CharKey(d.memberKey)
    local a = e.assignees[mk]
    if not a then return nil, "not_assignee" end
    WL.EnsureAssigneeByItem(a, e)
    if action.itemId and not tonumber(d.itemId) then
      local bind = WL.ResolveDeliveryItemId(e, action.itemId)
      if bind then d.itemId = bind end
    end
    local creditItemId = DeliveryItemId(d, e)
    if WL.IsMultiItem(e) and not creditItemId then
      return nil, "need_item"
    end
    local slot = creditItemId and GetByItemSlot(a, creditItemId) or nil
    local pledged = slot and slot.pledged or (tonumber(a.pledged) or 0)
    local confirmed = slot and slot.confirmed or (tonumber(a.confirmed) or 0)
    local orderRem = nil
    if creditItemId and WL.ItemTargetQty(e, creditItemId) then
      orderRem = math.max(0, WL.ItemTargetQty(e, creditItemId) - WL.SumConfirmed(e, creditItemId))
    elseif e.targetQty then
      orderRem = math.max(0, (tonumber(e.targetQty) or 0) - WL.SumConfirmed(e))
    end
    local delta
    if action.manualQty ~= nil then
      delta = Int(action.manualQty, 0, WL.MAX_PLEDGE)
      if delta == nil then return nil, "bad_qty" end
      -- Manual still cannot exceed receipt when evidence exists.
      local recv = math.floor(tonumber(d.receivedQty) or 0)
      local already = math.floor(tonumber(d.creditedQty) or 0)
      if recv > 0 then
        delta = math.min(delta, math.max(0, recv - already))
      end
      delta = math.min(delta, WL.UnresolvedShipRem(d))
      delta = math.min(delta, math.max(0, pledged - confirmed))
      if orderRem then delta = math.min(delta, orderRem) end
    else
      delta = WL.AutoCreditDelta(d, pledged, confirmed, orderRem)
    end
    if delta <= 0 then return d, "noop" end
    d.creditedQty = math.floor(tonumber(d.creditedQty) or 0) + delta
    d.creditedAt = now
    d.status = "credited"
    if creditItemId then
      local newConf = confirmed + delta
      local minP = WL.MinPledge(ws, d.entryId, d.memberKey, creditItemId)
      local newPled = math.max(pledged, minP, newConf)
      SetByItemSlot(a, creditItemId, { pledged = newPled, confirmed = newConf })
    else
      a.confirmed = confirmed + delta
      local minP = WL.MinPledge(ws, d.entryId, d.memberKey)
      if (tonumber(a.pledged) or 0) < minP then a.pledged = minP end
    end
    e.assignees[mk] = a
    e.revision = (tonumber(e.revision) or 0) + 1
    e.updatedAt = now
    return d, nil
  end

  if op == "clarify" then
    local deliveryId = tostring(action.deliveryId or "")
    local d = ws.deliveries[deliveryId]
    if not d then return nil, "missing" end
    local e = ws.entries[d.entryId]
    if not e then return nil, "missing" end
    if not Same(e.creatorKey, actor) then return nil, "not_creator" end
    local q = Int(action.clarifiedQty, 0, WL.MAX_PLEDGE)
    if q == nil then return nil, "bad_qty" end
    d.clarifiedOrReversedQty = math.max(math.floor(tonumber(d.clarifiedOrReversedQty) or 0), q)
    if action.failed then d.status = "failed" end
    e.updatedAt = now
    return d, nil
  end

  if op == "chat" then
    local entryId = tostring(action.entryId or action.id or "")
    local e = ws.entries[entryId]
    if not e then return nil, "missing" end
    -- Closed entries still accept read; write only while open (or always allow chat?)
    -- Plan: chat per entry; allow while open. Closed: still append for coordination.
    local text = CleanText(action.text, WL.MAX_CHAT_MSG)
    if text == "" then return nil, "empty" end
    local created = math.floor(tonumber(action.created) or now)
    local seq = math.floor(tonumber(action.seq) or ws.nextSeq)
    if seq >= ws.nextSeq then ws.nextSeq = seq + 1 end
    local msgId = tostring(action.msgId or WL.MakeId(actor, created, seq))
    local bag = WL.EnsureChat(ws, entryId)
    for i = 1, #bag.msgs do
      if bag.msgs[i].id == msgId then
        return bag.msgs[i], "dup"
      end
    end
    local msg = {
      id = msgId,
      author = actor,
      t = created,
      text = text,
    }
    bag.msgs[#bag.msgs + 1] = msg
    while #bag.msgs > WL.MAX_CHAT_HISTORY do
      table.remove(bag.msgs, 1)
    end
    -- Chat never mutates pledges/qty/deliveries.
    return msg, nil
  end

  return nil, "bad_op"
end

--- Auto-credit delta: max(0, cumulativeReceived - credited) then clamps (Stage 3).
function WL.AutoCreditDelta(delivery, pledged, confirmed, orderRemaining)
  if type(delivery) ~= "table" then return 0 end
  local received = math.max(0, math.floor(tonumber(delivery.receivedQty) or 0))
  local credited = math.max(0, math.floor(tonumber(delivery.creditedQty) or 0))
  local delta = math.max(0, received - credited)
  local unresolved = WL.UnresolvedShipRem(delivery)
  if unresolved < delta then delta = unresolved end
  local room = math.max(0, math.floor(tonumber(pledged) or 0) - math.floor(tonumber(confirmed) or 0))
  if room < delta then delta = room end
  local ord = tonumber(orderRemaining)
  if ord and ord < delta then delta = math.max(0, math.floor(ord)) end
  return delta
end

--- Mail match: order code + sender + recipient(=creator) + itemId + qty. COD/fail/return blocked.
-- mail = { subject?, body?, orderCode?, sender, recipient, itemId, qty, cod?, failed?, returned? }
function WL.MatchMail(entry, mail)
  if type(entry) ~= "table" or type(mail) ~= "table" then return nil, "bad_args" end
  if entry.deliveryMethod ~= "mail" then return nil, "method" end
  if mail.failed or mail.returned then return nil, "blocked" end
  if (tonumber(mail.cod) or 0) > 0 then return nil, "cod" end
  local code = WL.ParseOrderCode(tostring(mail.orderCode or ""))
    or WL.ParseOrderCode(mail.subject)
    or WL.ParseOrderCode(mail.body)
  if not code and mail.orderCode and not tostring(mail.orderCode):find("[Aa][Mm][Ww]:") then
    code = tostring(mail.orderCode)
  end
  if not code then return nil, "no_code" end
  if not WL.EntryAcceptsItemId(entry, mail.itemId) then return nil, "item" end
  local qty = Int(mail.qty, 1, WL.MAX_PLEDGE)
  if not qty then return nil, "qty" end
  -- help: helper → creator. offer: creator → claimant (assignee).
  if entry.kind == "offer" then
    if Same(mail.sender, entry.creatorKey) then
      local claimKey = CharKey(mail.recipient)
      if not claimKey or not entry.assignees or not entry.assignees[claimKey] then
        return nil, "recipient"
      end
    else
      return nil, "sender"
    end
  else
    if not Same(mail.recipient, entry.creatorKey) then return nil, "recipient" end
    if type(mail.sender) ~= "string" or mail.sender == "" then return nil, "sender" end
  end
  return {
    orderCode = WL.OrderCode(code),
    deliveryId = code,
    sender = mail.sender,
    recipient = mail.recipient,
    itemId = tonumber(mail.itemId),
    qty = qty,
  }, nil
end

--- Restore assignee after rejected pending pledge change (optional itemId).
function WL.RestorePendingPledge(entry, memberKey, itemId)
  if type(entry) ~= "table" then return false end
  memberKey = CharKey(memberKey)
  if not memberKey or type(entry.assignees) ~= "table" then return false end
  local a = entry.assignees[memberKey]
  if type(a) ~= "table" then return false end
  WL.EnsureAssigneeByItem(a, entry)
  itemId = itemId and tonumber(itemId) or nil
  if itemId then
    local slot = GetByItemSlot(a, itemId)
    if not slot.pending then return false end
    local prior = slot.priorPledged or 0
    if prior > 0 then
      SetByItemSlot(a, itemId, { pledged = prior, confirmed = slot.confirmed })
    else
      SetByItemSlot(a, itemId, nil)
    end
    if AssigneeEmpty(a) then
      entry.assignees[memberKey] = nil
    else
      entry.assignees[memberKey] = a
    end
    return true
  end
  -- Restore any pending byItem slot, else legacy aggregate pending.
  local restored = false
  if type(a.byItem) == "table" then
    for iid, slot in pairs(a.byItem) do
      if type(slot) == "table" and slot.pending then
        local prior = math.max(0, math.floor(tonumber(slot.priorPledged) or 0))
        local conf = math.max(0, math.floor(tonumber(slot.confirmed) or 0))
        if prior > 0 then
          SetByItemSlot(a, iid, { pledged = prior, confirmed = conf })
        else
          SetByItemSlot(a, iid, nil)
        end
        restored = true
      end
    end
  end
  if restored then
    if AssigneeEmpty(a) then
      entry.assignees[memberKey] = nil
    else
      entry.assignees[memberKey] = a
    end
    return true
  end
  if not a.pending then return false end
  local prior = math.max(0, math.floor(tonumber(a.priorPledged) or 0))
  if prior > 0 then
    a.pledged = prior
    a.pending = nil
    a.priorPledged = nil
  else
    entry.assignees[memberKey] = nil
  end
  return true
end

--- Qty still free to prepare/ship for this member (pledged minus reserved).
function WL.OpenToDeliver(ws, entryId, memberKey, itemId)
  ws = WL.Ensure(ws)
  entryId = tostring(entryId or "")
  memberKey = CharKey(memberKey)
  local e = ws.entries[entryId]
  if not e or not memberKey then return 0 end
  local a = e.assignees and e.assignees[memberKey]
  if type(a) ~= "table" then return 0 end
  WL.EnsureAssigneeByItem(a, e)
  itemId = itemId and tonumber(itemId) or nil
  if itemId then
    local slot = GetByItemSlot(a, itemId)
    local minP = WL.MinPledge(ws, entryId, memberKey, itemId)
    return math.max(0, slot.pledged - minP)
  end
  local pledged = math.max(0, math.floor(tonumber(a.pledged) or 0))
  local minP = WL.MinPledge(ws, entryId, memberKey)
  return math.max(0, pledged - minP)
end

local function ItemIdsOnEntry(e)
  local ids = {}
  if type(e.items) == "table" and #e.items > 0 then
    for i = 1, #e.items do
      local id = tonumber(e.items[i] and e.items[i].itemId)
      if id then ids[#ids + 1] = id end
    end
  else
    local id = tonumber(e.itemId)
    if id then ids[1] = id end
  end
  return ids
end

--- Per-item primary action for detail row buttons.
function WL.NextPrimaryForItem(e, viewer, ws, itemId)
  if type(e) ~= "table" then return "none" end
  local st = e.status or "open"
  if st ~= "open" or e.removed then return "none" end
  if not e.targetQty then return "none" end
  viewer = CharKey(viewer)
  itemId = WL.ResolvePledgeItemId(e, itemId)
  if not itemId or not viewer then return "none" end
  if Same(e.creatorKey, viewer) then return "none" end
  local mine = e.assignees and e.assignees[viewer]
  if mine then WL.EnsureAssigneeByItem(mine, e) end
  local slot = mine and GetByItemSlot(mine, itemId) or { pledged = 0, confirmed = 0 }
  if slot.pending then return "pending" end
  local free = WL.FreePledgeSlots(e, itemId) or 0
  if slot.pledged <= 0 then
    if free < 1 then return "none" end
    return (e.kind == "offer") and "claim" or "help"
  end
  local bag = ws or { deliveries = {}, entries = { [e.id] = e } }
  local open = WL.OpenToDeliver(bag, e.id, viewer, itemId)
  if open > 0 then return "prepare" end
  if slot.confirmed >= slot.pledged then return "delivered_self" end
  if slot.pledged > slot.confirmed then return "in_transit" end
  return "none"
end

--- Next primary UI action id for viewer (pure; locale applied in Panel).
-- Returns: help|claim|prepare|pending|in_transit|delivered_self|join_appt|manage|take_standing|none
function WL.NextPrimary(e, viewer, ws)
  if type(e) ~= "table" then return "none" end
  local st = e.status or "open"
  if st ~= "open" or e.removed then return "none" end
  viewer = CharKey(viewer)
  local isCreator = viewer and Same(e.creatorKey, viewer)
  if isCreator then return "manage" end
  local mine = viewer and e.assignees and e.assignees[viewer]
  local isQty = e.targetQty ~= nil
  local hasDue = e.dueAt and tonumber(e.dueAt) and tonumber(e.dueAt) > 0

  if mine then WL.EnsureAssigneeByItem(mine, e) end
  if mine and mine.pending then return "pending" end

  if isQty then
    local bag = ws or { deliveries = {}, entries = { [e.id] = e } }
    local ids = ItemIdsOnEntry(e)
    local anyHelp, anyPrepare, anyTransit, anyDone = false, false, false, false
    for i = 1, #ids do
      local key = WL.NextPrimaryForItem(e, viewer, bag, ids[i])
      if key == "help" or key == "claim" then anyHelp = true
      elseif key == "prepare" then anyPrepare = true
      elseif key == "in_transit" then anyTransit = true
      elseif key == "delivered_self" then anyDone = true
      elseif key == "pending" then return "pending"
      end
    end
    if anyPrepare then return "prepare" end
    if anyHelp then return (e.kind == "offer") and "claim" or "help" end
    if anyTransit then return "in_transit" end
    if anyDone then return "delivered_self" end
    return "none"
  end

  if hasDue then
    if mine then return "none" end -- signed up; leave via more-menu
    return "join_appt"
  end

  -- Standing
  if mine then return "none" end
  return "take_standing"
end

--- Guild bank: only unambiguous deposits into designated tab.
-- deposit = { type, depositor, itemId, qty, tabIndex, evidenceKey }
-- candidates = optional list of open entry ids that already matched soft filters
function WL.MatchGuildBankDeposit(entry, deposit)
  if type(entry) ~= "table" or type(deposit) ~= "table" then return nil, "bad_args" end
  if entry.deliveryMethod ~= "guildbank" then return nil, "method" end
  if deposit.type and deposit.type ~= "deposit" then return nil, "not_deposit" end
  if deposit.type == "move" or deposit.type == "withdraw" then return nil, "not_deposit" end
  if not WL.EntryAcceptsItemId(entry, deposit.itemId) then return nil, "item" end
  local qty = Int(deposit.qty, 1, WL.MAX_PLEDGE)
  if not qty then return nil, "qty" end
  local wantTab = entry.destination and tonumber(entry.destination.tabIndex)
  local gotTab = tonumber(deposit.tabIndex)
  if wantTab and gotTab and wantTab ~= gotTab then return nil, "tab" end
  if not wantTab then return nil, "no_tab" end
  if type(deposit.depositor) ~= "string" or deposit.depositor == "" then return nil, "depositor" end
  if not deposit.evidenceKey or tostring(deposit.evidenceKey) == "" then return nil, "evidence" end
  return {
    evidenceKey = tostring(deposit.evidenceKey),
    depositor = deposit.depositor,
    itemId = tonumber(deposit.itemId),
    qty = qty,
    tabIndex = gotTab,
  }, nil
end

--- Pick single entry among candidates for a bank deposit; nil if ambiguous.
function WL.AssignBankDeposit(entries, deposit, preferredEntryId)
  if preferredEntryId and entries then
    for i = 1, #entries do
      if entries[i] and entries[i].id == preferredEntryId then
        local m, err = WL.MatchGuildBankDeposit(entries[i], deposit)
        if m then return entries[i], m, nil end
        return nil, nil, err or "preferred_mismatch"
      end
    end
  end
  local hits = {}
  for i = 1, #(entries or {}) do
    local e = entries[i]
    if e and e.status == "open" and e.targetQty then
      local m = WL.MatchGuildBankDeposit(e, deposit)
      if m then hits[#hits + 1] = { entry = e, match = m } end
    end
  end
  if #hits == 0 then return nil, nil, "none" end
  if #hits > 1 then return nil, nil, "ambiguous" end
  return hits[1].entry, hits[1].match, nil
end

--- Create-form helpers (pure; no WoW APIs). Used by WorkshopPanel create UI.

--- Display due time + tone for labels. Never returns raw unix in text.
-- tone: "overdue" | "today" | "future"
function WL.FormatDueAt(dueAt, now)
  dueAt = tonumber(dueAt)
  if not dueAt or dueAt <= 0 then return nil end
  now = tonumber(now) or 0
  if type(os) ~= "table" or type(os.date) ~= "function" then
    return nil
  end
  local text = os.date("%d.%m.%Y %H:%M", dueAt)
  local tone = "future"
  if now > 0 and dueAt < now then
    tone = "overdue"
  elseif now > 0 and os.date("%Y-%m-%d", dueAt) == os.date("%Y-%m-%d", now) then
    tone = "today"
  end
  return text, tone
end

--- Parse local date/time edit boxes → unix. dateStr TT.MM.JJJJ, timeStr H:MM / HH:M / HH:MM.
-- err: "bad_date" | "bad_time" | "invalid"
function WL.ParseLocalDateTime(dateStr, timeStr)
  dateStr = tostring(dateStr or "")
  timeStr = tostring(timeStr or "")
  local d, m, y = dateStr:match("^(%d%d)%.(%d%d)%.(%d%d%d%d)$")
  if not d then return nil, "bad_date" end
  local day, month, year = tonumber(d), tonumber(m), tonumber(y)
  if not day or not month or not year then return nil, "bad_date" end
  if month < 1 or month > 12 or day < 1 or day > 31 or year < 1970 then
    return nil, "bad_date"
  end
  local hs, ms = timeStr:match("^(%d+):(%d+)$")
  if not hs then return nil, "bad_time" end
  local hour, min = tonumber(hs), tonumber(ms)
  if hour == nil or min == nil then return nil, "bad_time" end
  if hour < 0 or hour > 23 or min < 0 or min > 59 then return nil, "bad_time" end
  if type(os) ~= "table" or type(os.time) ~= "function" then
    return nil, "invalid"
  end
  local t = os.time({
    year = year,
    month = month,
    day = day,
    hour = hour,
    min = min,
    sec = 0,
    isdst = false,
  })
  if type(t) ~= "number" or t ~= t then return nil, "invalid" end
  -- Reject calendar overflow (e.g. 31.02.2024 rolled by os.time).
  -- Hour/min are not compared: isdst=false can shift wall clock under DST.
  if type(os.date) == "function" then
    local back = os.date("*t", t)
    if not back or back.year ~= year or back.month ~= month or back.day ~= day then
      return nil, "invalid"
    end
  end
  return t, nil
end

--- Prefill parts for date/time edit boxes from a unix dueAt.
function WL.FormatLocalDateTimeParts(dueAt)
  dueAt = tonumber(dueAt)
  if not dueAt or dueAt <= 0 then return nil end
  if type(os) ~= "table" or type(os.date) ~= "function" then return nil end
  return os.date("%d.%m.%Y", dueAt), os.date("%H:%M", dueAt)
end

--- Parse create-form qty text. Does NOT clamp over MAX_PLEDGE (caller validates).
function WL.ParseCreateQty(text)
  if type(text) == "number" then
    if text ~= text or math.floor(text) ~= text then return nil end
    return text
  end
  local s = tostring(text or ""):match("^%s*(.-)%s*$")
  if not s or s == "" then return nil end
  local n = tonumber(s)
  if not n or n ~= n or math.floor(n) ~= n then return nil end
  return n
end

function WL.IsValidCreateQty(qty)
  return type(qty) == "number" and qty == qty and math.floor(qty) == qty
    and qty >= 1 and qty <= WL.MAX_PLEDGE
end

local function RowHasText(text)
  return type(text) == "string" and text:find("%S") ~= nil
end

local function RowHasQtyField(raw)
  if type(raw) == "number" then return true end
  if type(raw) == "string" and raw:find("%S") then return true end
  return false
end

--- Validate create-form item rows. Merges duplicate itemIds (sum); no silent max clamp.
-- rows = { { itemId=, qty=, text= }, ... }
-- ok → items { { itemId, targetQty }, ... }
-- err → nil, "need_item"|"need_qty"|"need_items"|"qty_overflow", rowIndex|itemId
function WL.ValidateCreateItemRows(rows)
  if type(rows) ~= "table" then return nil, "need_items" end
  local byId = {}
  local order = {}
  for i = 1, #rows do
    local row = rows[i]
    if type(row) == "table" then
      local hasText = RowHasText(row.text)
      local id = tonumber(row.itemId)
      if id and (id ~= id or id < 1 or math.floor(id) ~= id) then
        id = nil
      end
      local hasQtyField = RowHasQtyField(row.qty)
      local qty = nil
      if type(row.qty) == "number" then
        qty = row.qty
      elseif type(row.qty) == "string" then
        qty = WL.ParseCreateQty(row.qty)
      end
      if not hasText and not id and not hasQtyField then
        -- empty row: skip
      else
        if not id then return nil, "need_item", i end
        if not WL.IsValidCreateQty(qty) then return nil, "need_qty", i end
        if not byId[id] then
          byId[id] = qty
          order[#order + 1] = id
        else
          byId[id] = byId[id] + qty
        end
        if byId[id] > WL.MAX_PLEDGE then
          return nil, "qty_overflow", id
        end
      end
    end
  end
  if #order == 0 then return nil, "need_items" end
  local items = {}
  for i = 1, #order do
    local id = order[i]
    items[#items + 1] = { itemId = id, targetQty = byId[id] }
  end
  return items, nil
end

return WL
