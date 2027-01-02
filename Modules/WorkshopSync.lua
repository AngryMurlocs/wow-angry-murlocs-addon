-- Guild Workshop sync: apply local actions, queue outbox, send/receive wire (Stage 2).
--
-- Wire compatibility (post-1.0.0):
--   Classic WPP/WPD/WPA/WPC keep their exact 1.0.0 shapes (no trailing fields).
--   Extra data uses companion opcodes ignored by 1.0.0: WPRE (recipe), WPD2
--   (multi-item delivery with itemId), WPDI (item bind), WPW (full withdraw),
--   WPQ (request id for confirm correlation).
--   Multi-item ships never emit classic WPD (would book item#1 on old clients).
--   Ambiguous multi-item ops never invent PrimaryItemId.
local GR = AngryMurlocs
local U = GR.Util
local WL = GR.WorkshopLogic
local Comm = GR.Comm

local Sync = GR:NewModule("WorkshopSync")

local OUTBOX_TTL = 600 -- seconds; stale requests are dropped on reload sweep
local pendingSendState -- { [entryId] = { status="queued"|"sent"|"failed", at=n } }

local function Bag()
  local scope = U.GetScopeDB and U.GetScopeDB()
  if not scope then return nil end
  U.EnsureScopeTable(scope)
  return WL.Ensure(scope.workshop)
end

local function PlayerKey()
  return U.NormalizeName and U.NormalizeName(U.PlayerName and U.PlayerName() or "") or ""
end

local function Wall()
  return (U.WallTime and U.WallTime()) or (time and time()) or 0
end

local function RosterSnapshot()
  if Sync._roster then return Sync._roster end
  local roster = GR.GuildRoster
  if roster and roster.Refresh then
    local snap = roster.Refresh()
    if snap and snap.ready then return snap.members end
  end
  return Sync._roster
end

function Sync:SetRoster(roster)
  self._roster = roster
end

function Sync:GetBag()
  return Bag()
end

function Sync:Allowed()
  return Comm and Comm.Allowed and Comm:Allowed("workshop")
end

local function EncodePublish(e)
  local due = tonumber(e.dueAt) or 0
  local tq = tonumber(e.targetQty) or 0
  local item = tonumber(e.itemId) or 0
  local method = e.deliveryMethod or ""
  local tab = 0
  if e.deliveryMethod == "guildbank" and type(e.destination) == "table" then
    tab = math.floor(tonumber(e.destination.tabIndex) or 0)
  end
  local WIS = GR.WorkshopItemSearch
  local spec = ""
  if WIS and WIS.EncodeItemSpec then
    spec = WIS.EncodeItemSpec(e.items)
  elseif type(e.items) == "table" then
    local parts = {}
    for i = 1, #e.items do
      local it = e.items[i]
      if it and tonumber(it.itemId) and tonumber(it.targetQty) then
        parts[#parts + 1] = string.format("%d:%d", tonumber(it.itemId), tonumber(it.targetQty))
      end
    end
    spec = table.concat(parts, ",")
  end
  local raid = e.raidPin and 1 or 0
  -- WPP|…|status|tabIndex|itemSpec|raid
  return string.format(
    "WPP|%s|%d|%s|%s|%s|%s|%d|%d|%d|%s|%s|%d|%s|%d",
    tostring(e.id),
    tonumber(e.revision) or 1,
    WL.CleanText(e.creatorKey, 48),
    e.kind or "help",
    WL.CleanText(e.title, WL.MAX_TITLE),
    WL.CleanText(e.profKey or "", 32),
    due, tq, item, method,
    e.status or "open",
    tab,
    spec,
    raid
  )
end

local function EncodeRaidPin(entryId, rev, pinned)
  return string.format(
    "WPR|%s|%d|%d|%s",
    tostring(entryId),
    math.floor(tonumber(rev) or 0),
    pinned and 1 or 0,
    pinned and "pin" or "unpin"
  )
end

local function EncodePledgeReq(entryId, memberKey, pledged, baseRev, itemId)
  itemId = math.floor(tonumber(itemId) or 0)
  return string.format(
    "WPA|%s|%s|%d|%d|%d",
    tostring(entryId),
    WL.CleanText(memberKey, 48),
    math.floor(tonumber(pledged) or 0),
    math.floor(tonumber(baseRev) or 0),
    itemId
  )
end

local function EncodeConfirm(entryId, memberKey, pledged, rev, ok, itemId)
  itemId = math.floor(tonumber(itemId) or 0)
  return string.format(
    "WPC|%s|%s|%d|%d|%s|%d",
    tostring(entryId),
    WL.CleanText(memberKey, 48),
    math.floor(tonumber(pledged) or 0),
    math.floor(tonumber(rev) or 0),
    ok and "ok" or "reject",
    itemId
  )
end

local function EncodeClose(entryId, status, rev)
  return string.format(
    "WPX|%s|%s|%d|close",
    tostring(entryId),
    status or "closed",
    math.floor(tonumber(rev) or 0)
  )
end

local function EncodeRemove(entryId, rev)
  return string.format(
    "WPX|%s|cancelled|%d|remove",
    tostring(entryId),
    math.floor(tonumber(rev) or 0)
  )
end

local function TrySend(payload, opts)
  if not Sync:Allowed() then return false, "privacy" end
  if not Comm or not Comm.Send then return false, "no_comm" end
  local ok = Comm:Send(payload, "data", "workshop", opts)
  if ok then return true end
  return false, "queue_full"
end

local function EncodeRecipeExt(entryId, rev, recipeId)
  recipeId = math.floor(tonumber(recipeId) or 0)
  if recipeId < 1 then return nil end
  return string.format(
    "WPRE|%s|%d|%d",
    tostring(entryId),
    math.floor(tonumber(rev) or 0),
    recipeId
  )
end

local function EncodeDeliveryV2(d, layer)
  -- Multi-item safe: includes itemId. Old 1.0.0 clients ignore this tag.
  return string.format(
    "WPD2|%s|%s|%s|%s|%d|%d|%d|%s|%s|%d",
    layer or "ship",
    tostring(d.id),
    tostring(d.entryId),
    WL.CleanText(d.memberKey, 48),
    math.floor(tonumber(d.shippedQty) or 0),
    math.floor(tonumber(d.receivedQty) or 0),
    math.floor(tonumber(d.creditedQty) or 0),
    WL.CleanText(tostring(d.evidenceKey or ""), 64),
    tostring(d.method or ""),
    math.floor(tonumber(d.itemId) or 0)
  )
end

local function EncodeDeliveryItem(d)
  local itemId = math.floor(tonumber(d.itemId) or 0)
  if itemId < 1 then return nil end
  return string.format(
    "WPDI|%s|%s|%d",
    tostring(d.id),
    tostring(d.entryId),
    itemId
  )
end

local function EncodeFullWithdraw(entryId, memberKey, baseRev)
  return string.format(
    "WPW|%s|%s|%d",
    tostring(entryId),
    WL.CleanText(memberKey, 48),
    math.floor(tonumber(baseRev) or 0)
  )
end

local function EncodeReqMeta(reqId, phase, entryId, memberKey, pledged, baseRev, itemId)
  return string.format(
    "WPQ|%s|%s|%s|%s|%d|%d|%d",
    WL.CleanText(tostring(reqId), 64),
    phase or "req",
    tostring(entryId),
    WL.CleanText(memberKey, 48),
    math.floor(tonumber(pledged) or 0),
    math.floor(tonumber(baseRev) or 0),
    math.floor(tonumber(itemId) or 0)
  )
end

local function NewReqId(actor, ws)
  local reqId = string.format("%s~%d~%d", actor, Wall(), ws.nextSeq)
  ws.nextSeq = (tonumber(ws.nextSeq) or 1) + 1
  return reqId
end

local function ClearOutboxMatching(ws, entryId, memberKey, itemId, reqId)
  if type(ws.outbox) ~= "table" then return end
  local drop = {}
  for id, row in pairs(ws.outbox) do
    if type(row) == "table" then
      local matchReq = reqId and id == reqId
      local matchMeta = WL.Same(tostring(row.entryId), entryId)
        and (not memberKey or WL.Same(row.memberKey or id:match("^([^~]+)"), memberKey))
        and ((itemId == nil and row.itemId == nil)
          or (tonumber(itemId) or 0) == (tonumber(row.itemId) or 0))
      if matchReq or (not reqId and matchMeta and row.kind == "pledge") then
        -- Only clear when reqId matches; meta-only clear is for explicit caller.
        if matchReq then drop[#drop + 1] = id end
      end
    end
  end
  for i = 1, #drop do ws.outbox[drop[i]] = nil end
end

function Sync:SweepOutbox()
  local ws = Bag()
  if not ws or type(ws.outbox) ~= "table" then return 0 end
  local now = Wall()
  local n = 0
  local drop = {}
  for id, row in pairs(ws.outbox) do
    if type(row) ~= "table" or (tonumber(row.at) or 0) + OUTBOX_TTL < now then
      drop[#drop + 1] = id
    end
  end
  for i = 1, #drop do
    ws.outbox[drop[i]] = nil
    n = n + 1
  end
  return n
end

function Sync:GetSendState(entryId)
  pendingSendState = pendingSendState or {}
  return pendingSendState[tostring(entryId or "")]
end

function Sync:Publish(fields)
  local ws = Bag()
  if not ws then return nil, "no_scope" end
  if not self:Allowed() then return nil, "privacy" end
  local actor = PlayerKey()
  -- Mark send state before Comm:Send so early onAck cannot be overwritten by return.
  local e, err = WL.ApplyAction(ws, {
    op = "publish",
    kind = fields.kind,
    title = fields.title,
    body = fields.body,
    profKey = fields.profKey,
    recipeId = fields.recipeId,
    dueAt = fields.dueAt,
    items = fields.items,
    targetQty = fields.targetQty,
    itemId = fields.itemId,
    deliveryMethod = fields.deliveryMethod,
    destination = fields.destination,
    raidPin = fields.raidPin and true or nil,
  }, actor, RosterSnapshot(), Wall())
  if not e then return nil, err end
  pendingSendState = pendingSendState or {}
  local state = { status = "queued", at = Wall() }
  pendingSendState[e.id] = state
  local sent, serr = TrySend(EncodePublish(e), {
    onAck = function(ok)
      if state.status == "failed" then return end
      state.status = ok and "sent" or "failed"
      state.at = Wall()
      GR:SendMessage("WORKSHOP_CHANGED")
    end,
  })
  if not sent then
    state.status = "failed"
    state.err = serr or "queue_full"
    e.pendingSend = true
    GR:SendMessage("WORKSHOP_CHANGED")
    return e, "not_sent"
  end
  local recipeWire = EncodeRecipeExt(e.id, e.revision, e.recipeId)
  if recipeWire then TrySend(recipeWire) end
  e.pendingSend = nil
  GR:SendMessage("WORKSHOP_CHANGED")
  return e, nil
end

-- The note of an order is its first message. Members who got the order later, or only
-- after sending it again, missed it; everybody else drops the known message id.
local function SendNote(ws, e)
  if not WL.Same(e.creatorKey, PlayerKey()) then return end
  local m = ((ws.chat and ws.chat[e.id]) or {}).msgs
  m = m and m[1]
  if not m or not WL.Same(m.author, e.creatorKey) then return end
  if math.abs((tonumber(m.t) or 0) - (tonumber(e.createdAt) or 0)) > 10 then return end
  TrySend(string.format("WPM|%s|%s|%s|%d|%s", tostring(e.id), tostring(m.id), WL.CleanText(m.author, 48),
    math.floor(tonumber(m.t) or 0), WL.CleanText(m.text, WL.MAX_CHAT_MSG)))
end

-- The creator's client turned my promise down because the order had changed meanwhile.
local function TellRejected(e, member)
  if not WL.Same(member, PlayerKey()) then return end
  U.Print(string.format(U.L("V2_PLEDGE_REJECTED"), U.DisplayCharName(e.creatorKey)))
end

--- Retry a locally stored publish that failed transport (same entry id).
function Sync:RetryPublish(entryId)
  local ws = Bag()
  if not ws then return nil, "no_scope" end
  if not self:Allowed() then return nil, "privacy" end
  local e = ws.entries[entryId]
  if not e then return nil, "missing" end
  pendingSendState = pendingSendState or {}
  local state = { status = "queued", at = Wall() }
  pendingSendState[e.id] = state
  local sent, serr = TrySend(EncodePublish(e), {
    onAck = function(ok)
      if state.status == "failed" then return end
      state.status = ok and "sent" or "failed"
      state.at = Wall()
      GR:SendMessage("WORKSHOP_CHANGED")
    end,
  })
  if not sent then
    state.status = "failed"
    state.err = serr or "queue_full"
    e.pendingSend = true
    return e, "not_sent"
  end
  local recipeWire = EncodeRecipeExt(e.id, e.revision, e.recipeId)
  if recipeWire then TrySend(recipeWire) end
  SendNote(ws, e)
  e.pendingSend = nil
  GR:SendMessage("WORKSHOP_CHANGED")
  return e, nil
end

function Sync:RefreshRoster()
  local roster
  if GR.GuildRoster and GR.GuildRoster.Refresh then
    local snap = GR.GuildRoster.Refresh()
    if snap and snap.ready then roster = snap.members end
  elseif type(GetNumGuildMembers) == "function" and type(GetGuildRosterInfo) == "function" then
    local n = tonumber((GetNumGuildMembers())) or 0
    if n >= 1 then
      roster = {}
      for i = 1, n do
        local name, _, rankIndex = GetGuildRosterInfo(i)
        if name and name ~= "" then
          roster[#roster + 1] = {
            name = name,
            rankIndex = tonumber(rankIndex) or 99,
            officerCapable = false,
          }
        end
      end
    end
  end
  if roster and #roster > 0 then
    self._roster = roster
    -- Drop tentative pins whose sender is now a known non-officer.
    local ws = Bag()
    if ws and type(ws._pendingRaidAuth) == "table" then
      for id, meta in pairs(ws._pendingRaidAuth) do
        local ok, why = WL.CanRaidPin(roster, meta.sender, nil)
        if not ok and why == "not_officer" then
          local e = ws.entries[id]
          if e then
            e.raidPin, e.raidPinnedAt, e.raidPinnedBy = nil, nil, nil
            GR:SendMessage("WORKSHOP_CHANGED")
          end
          ws._pendingRaidAuth[id] = nil
        elseif ok then
          ws._pendingRaidAuth[id] = nil
        end
      end
    end
  end
  return self._roster
end

function Sync:SetRaidPin(entryId, pinned)
  local ws = Bag()
  if not ws then return nil, "no_scope" end
  if not self:Allowed() then return nil, "privacy" end
  local actor = PlayerKey()
  self:RefreshRoster()
  local roster = RosterSnapshot()
  local can, why = WL.CanRaidPin(roster, actor, nil)
  if not can then
    if why == "defer" and U.IsGuildOfficer and U.IsGuildOfficer() then
      -- Live officer API is positive; roster not loaded yet — seed a one-shot
      -- snapshot so ApplyAction uses the same rule without softTrust.
      can = true
      roster = { { name = actor, rankIndex = 0, officerCapable = true } }
    else
      return nil, why or "not_officer"
    end
  end
  local op = pinned and "raid_pin" or "raid_unpin"
  local e, err = WL.ApplyAction(ws, {
    op = op,
    id = entryId,
  }, actor, roster, Wall())
  if not e then return nil, err end
  if err ~= "noop" then
    TrySend(EncodeRaidPin(entryId, e.revision, pinned))
  end
  GR:SendMessage("WORKSHOP_CHANGED")
  return e, err
end

function Sync:ProposePledge(entryId, pledged, role, itemId)
  local ws = Bag()
  if not ws then return nil, "no_scope" end
  if not self:Allowed() then return nil, "privacy" end
  local actor = PlayerKey()
  local e = ws.entries[entryId]
  if not e then return nil, "missing" end
  itemId = WL.ResolvePledgeItemId(e, itemId)
  local baseRev = tonumber(e.revision) or 0
  if WL.Same(e.creatorKey, actor) then
    local confirmed, cerr = WL.ApplyAction(ws, {
      op = "confirm_pledge",
      id = entryId,
      memberKey = actor,
      pledged = pledged,
      role = role,
      itemId = itemId,
    }, actor, RosterSnapshot(), Wall())
    if not confirmed then return nil, cerr end
    local a = confirmed.assignees and confirmed.assignees[WL.CharKey(actor)]
    if a then
      a.pending = nil
      if itemId and type(a.byItem) == "table" and a.byItem[itemId] then
        a.byItem[itemId].pending = nil
        a.byItem[itemId].priorPledged = nil
        if WL.SyncAssigneeAggregates then WL.SyncAssigneeAggregates(a) end
      end
    end
    TrySend(EncodeConfirm(entryId, actor, pledged, confirmed.revision, true, itemId))
    GR:SendMessage("WORKSHOP_CHANGED")
    return confirmed, nil
  end
  local res, err = WL.ApplyAction(ws, {
    op = "pledge",
    id = entryId,
    pledged = pledged,
    role = role,
    itemId = itemId,
  }, actor, RosterSnapshot(), Wall())
  if not res and err then return nil, err end
  local reqId = NewReqId(actor, ws)
  ws.outbox[reqId] = {
    kind = "pledge",
    entryId = entryId,
    memberKey = actor,
    pledged = pledged,
    itemId = itemId,
    baseRevision = baseRev,
    at = Wall(),
  }
  TrySend(EncodePledgeReq(entryId, actor, pledged, baseRev, itemId))
  TrySend(EncodeReqMeta(reqId, "req", entryId, actor, pledged, baseRev, itemId))
  GR:SendMessage("WORKSHOP_CHANGED")
  return res, err
end

function Sync:Withdraw(entryId, itemId)
  local ws = Bag()
  if not ws then return nil, "no_scope" end
  if not self:Allowed() then return nil, "privacy" end
  local actor = PlayerKey()
  local e0 = ws.entries[entryId]
  if not e0 then return nil, "missing" end
  local fullWithdraw = itemId == nil
  itemId = itemId and WL.ResolvePledgeItemId(e0, itemId) or nil
  local minP = WL.MinPledge(ws, entryId, actor, itemId)
  local baseRev = tonumber(e0.revision) or 0
  -- Snapshot per-item mins + prior pledged before local withdraw (reject restore).
  local perItem = {}
  local priorSingle = nil
  local aSnap = e0.assignees and e0.assignees[WL.CharKey(actor)]
  if fullWithdraw then
    if aSnap and type(aSnap.byItem) == "table" then
      for iid, slot in pairs(aSnap.byItem) do
        perItem[#perItem + 1] = {
          itemId = tonumber(iid),
          minP = WL.MinPledge(ws, entryId, actor, tonumber(iid)),
          prior = math.max(0, math.floor(tonumber(slot.pledged) or 0)),
          confirmed = math.max(0, math.floor(tonumber(slot.confirmed) or 0)),
        }
      end
    end
  elseif itemId and aSnap then
    local slot = aSnap.byItem and aSnap.byItem[itemId]
    priorSingle = slot and math.max(0, math.floor(tonumber(slot.pledged) or 0)) or math.max(0, math.floor(tonumber(aSnap.pledged) or 0))
  end
  local e, err = WL.ApplyAction(ws, {
    op = "withdraw",
    id = entryId,
    itemId = itemId,
  }, actor, RosterSnapshot(), Wall())
  if not e then return nil, err, false end
  if WL.Same(e.creatorKey, actor) then
    if fullWithdraw then
      TrySend(EncodeFullWithdraw(entryId, actor, baseRev))
      for i = 1, #perItem do
        local row = perItem[i]
        TrySend(EncodeConfirm(entryId, actor, row.minP, e.revision, true, row.itemId))
      end
    else
      TrySend(EncodeConfirm(entryId, actor, minP, e.revision, true, itemId))
    end
  else
    local reqId = NewReqId(actor, ws)
    ws.outbox[reqId] = {
      kind = fullWithdraw and "withdraw_all" or "pledge",
      entryId = entryId,
      memberKey = actor,
      pledged = minP,
      itemId = itemId,
      baseRevision = baseRev,
      perItem = perItem,
      priorPledged = priorSingle,
      at = Wall(),
    }
    if fullWithdraw then
      TrySend(EncodeFullWithdraw(entryId, actor, baseRev))
      TrySend(EncodeReqMeta(reqId, "withdraw_all", entryId, actor, minP, baseRev, 0))
      -- Per-position classic WPA so 1.0.0 creators update each slot (not only item#1).
      for i = 1, #perItem do
        local row = perItem[i]
        TrySend(EncodePledgeReq(entryId, actor, row.minP, baseRev, row.itemId))
      end
      if #perItem == 0 then
        TrySend(EncodePledgeReq(entryId, actor, minP, baseRev, 0))
      end
    else
      TrySend(EncodePledgeReq(entryId, actor, minP, baseRev, itemId))
      TrySend(EncodeReqMeta(reqId, "req", entryId, actor, minP, baseRev, itemId))
    end
  end
  GR:SendMessage("WORKSHOP_CHANGED")
  return e, err, minP > 0
end

function Sync:Close(entryId, status)
  local ws = Bag()
  if not ws then return nil, "no_scope" end
  if not self:Allowed() then return nil, "privacy" end
  local actor = PlayerKey()
  local e, err = WL.ApplyAction(ws, { op = "close", id = entryId, status = status }, actor, RosterSnapshot(), Wall())
  if not e then return nil, err end
  TrySend(EncodeClose(entryId, e.status, e.revision))
  GR:SendMessage("WORKSHOP_CHANGED")
  return e, nil
end

--- Creator or officer tombstone-remove.
function Sync:RemoveEntry(entryId)
  local ws = Bag()
  if not ws then return nil, "no_scope" end
  if not self:Allowed() then return nil, "privacy" end
  local actor = PlayerKey()
  local tomb, err = WL.ApplyAction(ws, { op = "remove", id = entryId }, actor, RosterSnapshot(), Wall())
  if not tomb then return nil, err end
  TrySend(EncodeRemove(entryId, tomb.rev))
  GR:SendMessage("WORKSHOP_CHANGED")
  return tomb, nil
end

function Sync:OfficerRemove(entryId)
  return self:RemoveEntry(entryId)
end

local function EncodeDelivery(d, layer)
  -- WPD|layer|deliveryId|entryId|member|shipped|received|credited|evidence|method
  return string.format(
    "WPD|%s|%s|%s|%s|%d|%d|%d|%s|%s",
    layer or "ship",
    tostring(d.id),
    tostring(d.entryId),
    WL.CleanText(d.memberKey, 48),
    math.floor(tonumber(d.shippedQty) or 0),
    math.floor(tonumber(d.receivedQty) or 0),
    math.floor(tonumber(d.creditedQty) or 0),
    WL.CleanText(tostring(d.evidenceKey or ""), 64),
    tostring(d.method or "")
  )
end

local function EncodeCredit(d, rev)
  return string.format(
    "WPC|%s|%s|%d|%d|credit",
    tostring(d.entryId),
    tostring(d.id),
    math.floor(tonumber(d.creditedQty) or 0),
    math.floor(tonumber(rev) or 0)
  )
end

local function SendDeliveryWire(ws, d, layer)
  local e = ws.entries[d.entryId]
  local multi = e and WL.IsMultiItem(e)
  if multi then
    -- Never emit classic WPD for multi-item: 1.0.0 would book PrimaryItemId.
    TrySend(EncodeDeliveryV2(d, layer))
  else
    TrySend(EncodeDelivery(d, layer))
    local di = EncodeDeliveryItem(d)
    if di then TrySend(di) end
  end
end

function Sync:Ship(entryId, shippedQty, opts)
  local ws = Bag()
  if not ws then return nil, "no_scope" end
  if not self:Allowed() then return nil, "privacy" end
  opts = opts or {}
  local actor = PlayerKey()
  local d, err = WL.ApplyAction(ws, {
    op = "ship",
    entryId = entryId,
    shippedQty = shippedQty,
    deliveryId = opts.deliveryId,
    evidenceKey = opts.evidenceKey,
    method = opts.method,
    failed = opts.failed,
    cod = opts.cod,
    itemId = opts.itemId,
  }, actor, RosterSnapshot(), Wall())
  if not d then return nil, err end
  if err ~= "dup" and err ~= "dup_evidence" then
    SendDeliveryWire(ws, d, "ship")
  end
  GR:SendMessage("WORKSHOP_CHANGED")
  return d, err
end

function Sync:NoteReceipt(fields)
  local ws = Bag()
  if not ws then return nil, "no_scope" end
  if not self:Allowed() then return nil, "privacy" end
  local actor = PlayerKey()
  local d, err = WL.ApplyAction(ws, {
    op = "receive",
    deliveryId = fields.deliveryId,
    evidenceKey = fields.evidenceKey,
    receivedQty = fields.receivedQty,
    entryId = fields.entryId,
    memberKey = fields.memberKey,
    shippedQty = fields.shippedQty,
    method = fields.method,
    itemId = fields.itemId,
  }, actor, RosterSnapshot(), Wall())
  if not d then return nil, err end
  SendDeliveryWire(ws, d, "recv")
  local e = ws.entries[d.entryId]
  if e and WL.Same(e.creatorKey, actor) then
    local credited, cerr = WL.ApplyAction(ws, {
      op = "credit",
      deliveryId = d.id,
      itemId = d.itemId or fields.itemId,
    }, actor, RosterSnapshot(), Wall())
    if credited and cerr ~= "noop" then
      TrySend(EncodeCredit(credited, e.revision))
      local di = EncodeDeliveryItem(credited)
      if di then TrySend(di) end
    end
  end
  GR:SendMessage("WORKSHOP_CHANGED")
  return d, err
end

function Sync:PostChat(entryId, text)
  local ws = Bag()
  if not ws then return nil, "no_scope" end
  if not self:Allowed() then return nil, "privacy" end
  local actor = PlayerKey()
  local msg, err = WL.ApplyAction(ws, {
    op = "chat",
    entryId = entryId,
    text = text,
  }, actor, RosterSnapshot(), Wall())
  if not msg then return nil, err end
  if err ~= "dup" then
    local payload = string.format(
      "WPM|%s|%s|%s|%d|%s",
      tostring(entryId),
      tostring(msg.id),
      WL.CleanText(msg.author, 48),
      math.floor(tonumber(msg.t) or 0),
      WL.CleanText(msg.text, WL.MAX_CHAT_MSG)
    )
    TrySend(payload)
  end
  GR:SendMessage("WORKSHOP_CHANGED")
  return msg, err
end

function Sync:CreditDelivery(deliveryId, manualQty, itemId)
  local ws = Bag()
  if not ws then return nil, "no_scope" end
  if not self:Allowed() then return nil, "privacy" end
  local actor = PlayerKey()
  local existing = ws.deliveries[deliveryId]
  if existing and not tonumber(existing.itemId) and itemId then
    existing.itemId = WL.ResolveDeliveryItemId(ws.entries[existing.entryId], itemId)
  end
  local d, err = WL.ApplyAction(ws, {
    op = "credit",
    deliveryId = deliveryId,
    manualQty = manualQty,
    itemId = itemId or (existing and existing.itemId),
  }, actor, RosterSnapshot(), Wall())
  if not d then return nil, err end
  if err ~= "noop" then
    local e = ws.entries[d.entryId]
    TrySend(EncodeCredit(d, e and e.revision or 0))
    local di = EncodeDeliveryItem(d)
    if di then TrySend(di) end
  end
  GR:SendMessage("WORKSHOP_CHANGED")
  return d, err
end

--- Manual credit without a prior ship notice (mail/bank confirmation).
function Sync:ConfirmInbound(fields)
  local ws = Bag()
  if not ws then return nil, "no_scope" end
  if not self:Allowed() then return nil, "privacy" end
  local actor = PlayerKey()
  fields = fields or {}
  local entryId = tostring(fields.entryId or "")
  local e = ws.entries[entryId]
  if not e then return nil, "missing" end
  if not WL.Same(e.creatorKey, actor) then return nil, "not_creator" end
  local memberKey = fields.memberKey
  local qty = math.floor(tonumber(fields.qty) or 0)
  local itemId = WL.ResolveDeliveryItemId(e, fields.itemId)
  if qty < 1 then return nil, "bad_qty" end
  if WL.IsMultiItem(e) and not itemId then return nil, "need_item" end
  local evidenceKey = fields.evidenceKey
  if evidenceKey then
    local byEv = WL.FindDeliveryByEvidenceKey(ws, evidenceKey)
    if byEv then
      return self:CreditDelivery(byEv.id, qty, itemId or byEv.itemId)
    end
  end
  local deliveryId = fields.deliveryId
  local d, err
  if deliveryId and ws.deliveries[deliveryId] then
    d = ws.deliveries[deliveryId]
  else
    d, err = WL.ApplyAction(ws, {
      op = "ship",
      entryId = entryId,
      shippedQty = qty,
      deliveryId = deliveryId,
      evidenceKey = evidenceKey,
      method = fields.method or e.deliveryMethod or "manual",
      itemId = itemId,
    }, memberKey, RosterSnapshot(), Wall())
    if not d then return nil, err end
  end
  WL.ApplyAction(ws, {
    op = "receive",
    deliveryId = d.id,
    receivedQty = math.max(qty, tonumber(d.receivedQty) or 0),
    entryId = entryId,
    memberKey = memberKey or d.memberKey,
    shippedQty = qty,
    method = d.method,
    itemId = itemId or d.itemId,
    evidenceKey = evidenceKey,
  }, actor, RosterSnapshot(), Wall())
  return self:CreditDelivery(d.id, qty, itemId or d.itemId)
end

local PARK_MAX = 64
local parked = { pledges = {}, deliveries = {}, credits = {}, n = 0 }
local catchup = nil -- the answer being sent: { scope, list, i, again }
local catchupSeen = {} -- what went over the channel since the newest question
local catchupAskedAt = {}
local lastQuestionHeard = 0

local function NoteCatchup(key)
  if key and catchup then catchupSeen[key] = true end
end

local function CatchupCovered(key)
  return key and catchupSeen[key] == true
end

local function ParkPush(bucket, row)
  if parked.n >= PARK_MAX then return end
  bucket[#bucket + 1] = row
  parked.n = parked.n + 1
end

local function PledgedQty(e, member, itemId)
  if type(e) ~= "table" or type(e.assignees) ~= "table" then return 0, 0 end
  local a = e.assignees[WL.CharKey(member)]
  if type(a) ~= "table" then return 0, 0 end
  itemId = tonumber(itemId)
  if itemId and itemId > 0 and type(a.byItem) == "table" and a.byItem[itemId] then
    local slot = a.byItem[itemId]
    return tonumber(slot.pledged) or 0, tonumber(slot.confirmRev) or 0
  end
  return tonumber(a.pledged) or 0, tonumber(a.confirmRev) or 0
end

local function MarkConfirmRev(e, member, itemId, rev)
  if type(e) ~= "table" then return end
  e.assignees = e.assignees or {}
  local key = WL.CharKey(member)
  local a = e.assignees[key]
  if type(a) ~= "table" then return end
  itemId = tonumber(itemId)
  if itemId and itemId > 0 and type(a.byItem) == "table" and a.byItem[itemId] then
    a.byItem[itemId].confirmRev = rev
  else
    a.confirmRev = rev
  end
end

local function ApplyDeliveryLayer(ws, layer, deliveryId, entryId, member, shipped, received, credited, evidence, method, itemId, sender)
  itemId = tonumber(itemId)
  if itemId and itemId < 1 then itemId = nil end
  local e = ws.entries[entryId]
  if e and WL.IsMultiItem(e) and not itemId then
    -- Ambiguous multi-item classic WPD: store ship shell without item binding.
    -- Do not invent PrimaryItemId; credit waits for WPDI / manual confirm.
    if layer == "ship" then
      local d = ws.deliveries[deliveryId]
      if not d then
        d = {
          id = deliveryId,
          entryId = entryId,
          memberKey = WL.CharKey(member) or member,
          shippedQty = tonumber(shipped) or 0,
          shippedAt = Wall(),
          receivedQty = 0,
          creditedQty = 0,
          clarifiedOrReversedQty = 0,
          evidenceKey = (evidence ~= "" and evidence) or nil,
          method = method,
          status = "sent",
          orderCode = WL.OrderCode(deliveryId),
          needsItem = true,
        }
        ws.deliveries[deliveryId] = d
      end
    end
    return
  end
  local before = ws.deliveries[deliveryId]
  local bShip = before and tonumber(before.shippedQty) or -1
  local bRecv = before and tonumber(before.receivedQty) or -1
  local bCred = before and tonumber(before.creditedQty) or -1
  if layer == "ship" then
    WL.ApplyAction(ws, {
      op = "ship",
      entryId = entryId,
      deliveryId = deliveryId,
      shippedQty = tonumber(shipped),
      evidenceKey = (evidence ~= "" and evidence) or nil,
      method = method,
      itemId = itemId,
    }, member, RosterSnapshot(), Wall())
  end
  if tonumber(received) and tonumber(received) > 0 then
    WL.ApplyAction(ws, {
      op = "receive",
      deliveryId = deliveryId,
      evidenceKey = (evidence ~= "" and evidence) or nil,
      receivedQty = tonumber(received),
      entryId = entryId,
      memberKey = member,
      shippedQty = tonumber(shipped),
      method = method,
      itemId = itemId,
    }, sender, RosterSnapshot(), Wall())
  end
  local after = ws.deliveries[deliveryId]
  local changed = (not before and after) or (after and (
    (tonumber(after.shippedQty) or 0) ~= bShip
    or (tonumber(after.receivedQty) or 0) ~= bRecv
    or (tonumber(after.creditedQty) or 0) ~= bCred
  ))
  NoteCatchup("del|" .. tostring(deliveryId) .. "|" .. tostring(tonumber(shipped) or 0)
    .. "|" .. tostring(tonumber(received) or 0) .. "|" .. tostring(tonumber(credited) or 0))
  local e2 = ws.entries[entryId]
  if e2 and WL.Same(e2.creatorKey, PlayerKey()) and Sync:Allowed() then
    local d = ws.deliveries[deliveryId]
    if d and (tonumber(d.receivedQty) or 0) > (tonumber(d.creditedQty) or 0) then
      local creditedD, cerr = WL.ApplyAction(ws, {
        op = "credit",
        deliveryId = deliveryId,
        itemId = itemId or d.itemId,
      }, PlayerKey(), RosterSnapshot(), Wall())
      if creditedD and cerr ~= "noop" then
        TrySend(EncodeCredit(creditedD, e2.revision))
        changed = true
      end
    end
  end
  return changed and true or false
end

local OnWire

local function DrainParked(ws, entryId)
  local keepP, keepD, keepC = {}, {}, {}
  for i = 1, #parked.pledges do
    local row = parked.pledges[i]
    if row.id == entryId and ws.entries[entryId] then
      OnWire("WPC", row.sender, row.rest)
      parked.n = math.max(0, parked.n - 1)
    else
      keepP[#keepP + 1] = row
    end
  end
  for i = 1, #parked.deliveries do
    local row = parked.deliveries[i]
    if row.entryId == entryId and ws.entries[entryId] then
      OnWire(row.tag, row.sender, row.rest)
      parked.n = math.max(0, parked.n - 1)
    else
      keepD[#keepD + 1] = row
    end
  end
  for i = 1, #parked.credits do
    local row = parked.credits[i]
    if row.entryId == entryId and ws.entries[entryId] then
      OnWire("WPC", row.sender, row.rest)
      parked.n = math.max(0, parked.n - 1)
    else
      keepC[#keepC + 1] = row
    end
  end
  parked.pledges, parked.deliveries, parked.credits = keepP, keepD, keepC
end

-- Watching needs no sign-up: orders are received with sharing off. Everything
-- sent about oneself stays behind Sync:Allowed() and the Comm gate.
OnWire = function(tag, sender, rest)
  local ws = Bag()
  if not ws then return end
  sender = U.NormalizeName and U.NormalizeName(sender) or sender
  rest = rest or ""

  if tag == "WPRE" then
    local id, rev, recipeId = rest:match("^([^|]+)|(%d+)|(%d+)$")
    if not id then return end
    recipeId = tonumber(recipeId)
    if not recipeId or recipeId < 1 then return end
    local e = ws.entries[id]
    if e then
      e.recipeId = recipeId
      GR:SendMessage("WORKSHOP_CHANGED")
    else
      ws._pendingRecipe = ws._pendingRecipe or {}
      ws._pendingRecipe[id] = recipeId
    end
    return
  end

  if tag == "WPDI" then
    local deliveryId, entryId, itemId = rest:match("^([^|]+)|([^|]+)|(%d+)$")
    if not deliveryId then return end
    itemId = tonumber(itemId)
    local d = ws.deliveries[deliveryId]
    local e = ws.entries[entryId]
    if d and itemId and itemId >= 1 then
      local bind = e and WL.ResolveDeliveryItemId(e, itemId) or itemId
      if bind then
        d.itemId = bind
        d.needsItem = nil
        GR:SendMessage("WORKSHOP_CHANGED")
      end
    end
    return
  end

  if tag == "WPW" then
    local id, member, baseRev = rest:match("^([^|]+)|([^|]+)|(%d+)$")
    if not id then return end
    local e = ws.entries[id]
    if not e then return end
    -- Only the creator accepts remote full withdraw (same gate as WPA).
    if not WL.Same(e.creatorKey, PlayerKey()) or not Sync:Allowed() then return end
    baseRev = tonumber(baseRev) or 0
    if (tonumber(e.revision) or 0) ~= baseRev then
      TrySend(EncodeConfirm(id, member, 0, e.revision, false, 0))
      TrySend(EncodeReqMeta("reject", "reject", id, member, 0, e.revision, 0))
      return
    end
    local applied = WL.ApplyAction(ws, {
      op = "withdraw",
      id = id,
    }, member, RosterSnapshot(), Wall())
    if applied then
      TrySend(EncodeConfirm(id, member, 0, applied.revision, true, 0))
      GR:SendMessage("WORKSHOP_CHANGED")
    end
    return
  end

  if tag == "WPQ" then
    -- Correlation meta; store reqId on outbox match for confirms. Creator side
    -- uses reqId when emitting confirms via companion after WPA handling.
    local reqId, phase, id, member, pledged, baseRev, itemId =
      rest:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)|(%d+)|(%d+)|(%d+)$")
    if not reqId then return end
    if phase == "ok" or phase == "reject" then
      local e = ws.entries[id]
      if not e then return end
      itemId = tonumber(itemId)
      if itemId and itemId < 1 then itemId = nil end
      local row = ws.outbox and ws.outbox[reqId]
      if phase == "ok" then
        if row then ws.outbox[reqId] = nil end
      elseif phase == "reject" then
        if WL.RestorePendingPledge(e, member, itemId) then
          GR:SendMessage("WORKSHOP_CHANGED")
          TellRejected(e, member)
        end
        -- Full withdraw reject: restore every pending byItem slot.
        if row and row.kind == "withdraw_all" then
          WL.RestorePendingPledge(e, member, nil)
        end
        if row then ws.outbox[reqId] = nil end
      end
    elseif phase == "req" or phase == "withdraw_all" then
      -- Remember peer req for debugging; creator still keys off WPA/WPW.
      ws._peerReqs = ws._peerReqs or {}
      ws._peerReqs[reqId] = {
        phase = phase,
        entryId = id,
        member = member,
        pledged = tonumber(pledged),
        baseRev = tonumber(baseRev),
        itemId = tonumber(itemId),
        at = Wall(),
      }
    end
    return
  end

  if tag == "WPD2" then
    local layer, deliveryId, entryId, member, shipped, received, credited, evidence, method, itemId =
      rest:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)|(%d+)|(%d+)|(%d+)|([^|]*)|([^|]*)|(%d+)$")
    if not deliveryId then return end
    if not ws.entries[entryId] then
      ParkPush(parked.deliveries, { tag = "WPD2", sender = sender, rest = rest, entryId = entryId })
      return
    end
    if ApplyDeliveryLayer(ws, layer, deliveryId, entryId, member, shipped, received, credited, evidence, method, itemId, sender) then
      GR:SendMessage("WORKSHOP_CHANGED")
    end
    return
  end

  if tag == "WPP" then
    local id, rev, creator, kind, title, profKey, due, tq, item, method, status, tab, spec, raid =
      rest:match("^([^|]+)|(%d+)|([^|]+)|([^|]+)|([^|]+)|([^|]*)|(%d+)|(%d+)|(%d+)|([^|]*)|([^|]+)|(%d+)|([^|]*)|(%d+)$")
    if not id then
      id, rev, creator, kind, title, profKey, due, tq, item, method, status, tab, spec =
        rest:match("^([^|]+)|(%d+)|([^|]+)|([^|]+)|([^|]+)|([^|]*)|(%d+)|(%d+)|(%d+)|([^|]*)|([^|]+)|(%d+)|([^|]*)$")
      raid = "0"
    end
    if not id then
      id, rev, creator, kind, title, profKey, due, tq, item, method, status, tab =
        rest:match("^([^|]+)|(%d+)|([^|]+)|([^|]+)|([^|]+)|([^|]*)|(%d+)|(%d+)|(%d+)|([^|]*)|([^|]+)|(%d+)$")
      spec, raid = "", "0"
    end
    if not id then
      id, rev, creator, kind, title, profKey, due, tq, item, method, status =
        rest:match("^([^|]+)|(%d+)|([^|]+)|([^|]+)|([^|]+)|([^|]*)|(%d+)|(%d+)|(%d+)|([^|]*)|([^|]+)$")
      tab, spec, raid = "0", "", "0"
    end
    if not id then return end
    rev = tonumber(rev) or 0
    NoteCatchup("job|" .. tostring(id) .. "|" .. tostring(rev))
    local existing = ws.entries[id]
    if ws.tombstones[id] then return end
    if existing and (tonumber(existing.revision) or 0) >= rev then
      DrainParked(ws, id)
      return
    end
    local fields = {
      op = "publish",
      id = id,
      kind = kind,
      title = title,
      profKey = (profKey ~= "" and profKey) or nil,
      dueAt = tonumber(due),
      created = existing and existing.createdAt or Wall(),
      seq = 0,
    }
    local WIS = GR.WorkshopItemSearch
    local decoded = WIS and WIS.DecodeItemSpec and WIS.DecodeItemSpec(spec) or {}
    if #decoded > 0 then
      fields.items = decoded
      fields.deliveryMethod = method ~= "" and method or "manual"
      local tabN = tonumber(tab) or 0
      if fields.deliveryMethod == "guildbank" and tabN >= 1 then
        fields.destination = { tabIndex = tabN }
      end
    elseif tonumber(tq) and tonumber(tq) > 0 then
      fields.targetQty = tonumber(tq)
      fields.itemId = tonumber(item)
      fields.deliveryMethod = method ~= "" and method or "manual"
      local tabN = tonumber(tab) or 0
      if fields.deliveryMethod == "guildbank" and tabN >= 1 then
        fields.destination = { tabIndex = tabN }
      end
    end
    if tonumber(raid) == 1 then
      -- Pin only when the actual sender is a known officer/leader.
      if WL.CanRaidPin(RosterSnapshot(), sender, nil) then
        fields.raidPin = true
      end
    end
    local e = WL.ApplyAction(ws, fields, creator, RosterSnapshot(), Wall())
    if e then
      e.revision = rev
      e.status = status or e.status
      e.creatorKey = creator
      if existing and existing.assignees then e.assignees = existing.assignees end
      if existing and existing.raidPin and not fields.raidPin then
        e.raidPin = existing.raidPin
        e.raidPinnedAt = existing.raidPinnedAt
        e.raidPinnedBy = existing.raidPinnedBy
      end
      -- Pending recipe from WPRE that arrived early.
      if ws._pendingRecipe and ws._pendingRecipe[id] then
        e.recipeId = ws._pendingRecipe[id]
        ws._pendingRecipe[id] = nil
      end
      GR:SendMessage("WORKSHOP_CHANGED")
      DrainParked(ws, id)
    end
    return
  end

  if tag == "WPR" then
    local id, rev, pinned, _op = rest:match("^([^|]+)|(%d+)|(%d+)|([^|]+)$")
    if not id then return end
    rev = tonumber(rev) or 0
    local e = ws.entries[id]
    if not e then return end
    if (tonumber(e.revision) or 0) > rev then return end
    -- Authority is the real sender rank. Known non-officers are rejected.
    -- unknown_rank/defer: apply tentatively with a synthetic roster for the
    -- sender, then re-check when the live roster arrives (RefreshRoster).
    local roster = RosterSnapshot()
    local can, why = WL.CanRaidPin(roster, sender, nil)
    if not can then
      if why == "not_officer" then return end
      if why == "unknown_rank" or why == "defer" then
        roster = { { name = sender, rankIndex = 0, officerCapable = true } }
        ws._pendingRaidAuth = ws._pendingRaidAuth or {}
        ws._pendingRaidAuth[id] = { sender = sender, rev = rev, pinned = tonumber(pinned) == 1 }
      else
        return
      end
    end
    local op = (tonumber(pinned) == 1) and "raid_pin" or "raid_unpin"
    local updated, uerr = WL.ApplyAction(ws, {
      op = op,
      id = id,
    }, sender, roster, Wall())
    if updated and uerr ~= "noop" then
      updated.revision = math.max(tonumber(updated.revision) or 0, rev)
      GR:SendMessage("WORKSHOP_CHANGED")
    elseif updated and uerr == "noop" then
      GR:SendMessage("WORKSHOP_CHANGED")
    end
    return
  end

  if tag == "WPA" then
    local id, member, pledged, baseRev, itemId = rest:match("^([^|]+)|([^|]+)|(%d+)|(%d+)|(%d+)$")
    if not id then
      id, member, pledged, baseRev = rest:match("^([^|]+)|([^|]+)|(%d+)|(%d+)$")
    end
    if not id then return end
    itemId = tonumber(itemId)
    if itemId and itemId < 1 then itemId = nil end
    local e = ws.entries[id]
    -- With sharing off no answer could be sent, so nothing is booked either.
    if not e or not WL.Same(e.creatorKey, PlayerKey()) or not Sync:Allowed() then return end
    itemId = WL.ResolvePledgeItemId(e, itemId)
    baseRev = tonumber(baseRev) or 0
    if (tonumber(e.revision) or 0) ~= baseRev then
      TrySend(EncodeConfirm(id, member, 0, e.revision, false, itemId))
      return
    end
    local confirmed = WL.ApplyAction(ws, {
      op = "confirm_pledge",
      id = id,
      memberKey = member,
      pledged = tonumber(pledged),
      itemId = itemId,
    }, PlayerKey(), RosterSnapshot(), Wall())
    if confirmed then
      local a = confirmed.assignees and confirmed.assignees[WL.CharKey(member)]
      if a then
        a.pending = nil
        if itemId and type(a.byItem) == "table" and a.byItem[itemId] then
          a.byItem[itemId].pending = nil
          a.byItem[itemId].priorPledged = nil
          if WL.SyncAssigneeAggregates then WL.SyncAssigneeAggregates(a) end
        end
      end
      TrySend(EncodeConfirm(id, member, tonumber(pledged), confirmed.revision, true, itemId))
      GR:SendMessage("WORKSHOP_CHANGED")
    else
      TrySend(EncodeConfirm(id, member, 0, e.revision, false, itemId))
    end
    return
  end

  if tag == "WPC" then
    local creditEntry, creditDelivery, creditedQty, creditRev = rest:match("^([^|]+)|([^|]+)|(%d+)|(%d+)|credit$")
    if creditDelivery then
      local ce = ws.entries[creditEntry]
      if not ce then
        ParkPush(parked.credits, { sender = sender, rest = rest, entryId = creditEntry })
        return
      end
      local d0 = ws.deliveries[creditDelivery]
      if d0 and (tonumber(d0.creditedQty) or 0) >= (tonumber(creditedQty) or 0) then
        NoteCatchup("cred|" .. tostring(creditDelivery) .. "|" .. tostring(creditedQty))
        return
      end
      local d = ws.deliveries[creditDelivery]
      local qty = tonumber(creditedQty) or 0
      -- Credit arrived before ship notice: build shell from credit fields.
      if not d then
        d = {
          id = creditDelivery,
          entryId = creditEntry,
          memberKey = "unknown",
          shippedQty = qty,
          shippedAt = Wall(),
          receivedQty = qty,
          creditedQty = 0,
          clarifiedOrReversedQty = 0,
          status = "received",
          orderCode = WL.OrderCode(creditDelivery),
          pendingCredit = qty,
        }
        ws.deliveries[creditDelivery] = d
      end
      -- Prefer known helper from existing delivery; keep shell until ship fills member.
      WL.ApplyAction(ws, {
        op = "receive",
        deliveryId = creditDelivery,
        receivedQty = math.max(qty, tonumber(d.receivedQty) or 0),
        entryId = creditEntry,
        memberKey = d.memberKey,
        itemId = d.itemId,
      }, ce.creatorKey, RosterSnapshot(), Wall())
      -- Only credit when we know the assignee (ship may fill member later).
      if d.memberKey and d.memberKey ~= "unknown" then
        local already = math.floor(tonumber(d.creditedQty) or 0)
        local target = math.max(already, qty)
        local delta = target - already
        if delta > 0 then
          WL.ApplyAction(ws, {
            op = "credit",
            deliveryId = creditDelivery,
            manualQty = delta,
            itemId = d.itemId,
          }, ce.creatorKey, RosterSnapshot(), Wall())
        end
      else
        d.pendingCredit = math.max(tonumber(d.pendingCredit) or 0, qty)
      end
      ce.revision = math.max(tonumber(ce.revision) or 0, tonumber(creditRev) or 0)
      NoteCatchup("cred|" .. tostring(creditDelivery) .. "|" .. tostring(creditedQty))
      GR:SendMessage("WORKSHOP_CHANGED")
      return
    end
    local id, member, pledged, rev, ok, itemId = rest:match("^([^|]+)|([^|]+)|(%d+)|(%d+)|([^|]+)|(%d+)$")
    if not id then
      id, member, pledged, rev, ok = rest:match("^([^|]+)|([^|]+)|(%d+)|(%d+)|([^|]+)$")
    end
    if not id then return end
    itemId = tonumber(itemId)
    if itemId and itemId < 1 then itemId = nil end
    local e = ws.entries[id]
    if not e then
      if ok == "ok" or rest:find("|ok|", 1, true) or rest:match("|ok$") then
        ParkPush(parked.pledges, { id = id, sender = sender, rest = rest })
      end
      return
    end
    -- itemId 0 on full-withdraw confirm: do not resolve to PrimaryItemId.
    if itemId then
      itemId = WL.ResolvePledgeItemId(e, itemId)
    end
    rev = tonumber(rev) or 0
    local function clearMatchingOutbox()
      if type(ws.outbox) ~= "table" then return end
      local drop = {}
      for oid, row in pairs(ws.outbox) do
        if type(row) == "table"
          and tostring(row.entryId) == tostring(id)
          and (tonumber(row.itemId) or 0) == (tonumber(itemId) or 0)
          and (tonumber(row.baseRevision) or -1) < rev then
          -- Confirm for this request only when pledged matches or withdraw_all.
          if row.kind == "withdraw_all"
            or (tonumber(row.pledged) or 0) == (tonumber(pledged) or 0)
            or ok == "reject" then
            drop[#drop + 1] = oid
          end
        end
      end
      for i = 1, #drop do ws.outbox[drop[i]] = nil end
    end
    local function clearPendingIfCurrent()
      -- Only clear pending when this confirm is for the active pending change.
      local a0 = e.assignees and e.assignees[WL.CharKey(member)]
      if not a0 then return end
      if itemId and type(a0.byItem) == "table" and a0.byItem[itemId] then
        local slot = a0.byItem[itemId]
        if not slot.pending then return end
        -- Stale confirm (older rev / different pledged) must not clear newer pending.
        if ok == "ok" and (tonumber(e.revision) or 0) > rev then return end
        if ok == "ok" and slot.pending and (tonumber(pledged) or 0) ~= (tonumber(slot.pledged) or 0)
          and (tonumber(e.revision) or 0) >= rev then
          -- Confirm is for a previous pledged amount while a newer edit is pending.
          if (tonumber(slot.priorPledged) or 0) == (tonumber(pledged) or 0)
            or (tonumber(pledged) or 0) ~= (tonumber(slot.pledged) or 0) then
            -- If confirm pledged equals prior (old value), ignore for pending clear.
            local confirmIsOld = (tonumber(pledged) or 0) ~= (tonumber(slot.pledged) or 0)
            if confirmIsOld and (tonumber(e.revision) or 0) >= rev then
              return
            end
          end
        end
        a0.pending = nil
        slot.pending = nil
        slot.priorPledged = nil
        if WL.SyncAssigneeAggregates then WL.SyncAssigneeAggregates(a0) end
      elseif a0.pending then
        if ok == "ok" and (tonumber(e.revision) or 0) > rev then return end
        if ok == "ok" and (tonumber(pledged) or 0) ~= (tonumber(a0.pledged) or 0)
          and (tonumber(e.revision) or 0) >= rev then
          return
        end
        a0.pending = nil
      end
    end
    if ok == "ok" then
      local incoming = tonumber(pledged) or 0
      local cur, seenRev = PledgedQty(e, member, itemId)
      if seenRev > rev then return end
      if cur == incoming then
        local already = seenRev >= rev and (tonumber(e.revision) or 0) >= rev
        if not already then
          e.revision = math.max(tonumber(e.revision) or 0, rev)
        end
        MarkConfirmRev(e, member, itemId, math.max(seenRev, rev))
        NoteCatchup("pl|" .. tostring(id) .. "|" .. tostring(WL.CharKey(member) or member) .. "|" .. tostring(itemId or 0)
          .. "|" .. tostring(incoming) .. "|" .. tostring(rev))
        clearPendingIfCurrent()
        clearMatchingOutbox()
        if not already then GR:SendMessage("WORKSHOP_CHANGED") end
        return
      end
      -- Older confirm must not overwrite a newer local amount.
      if rev < (tonumber(e.revision) or 0) and cur > 0 then return end
      local beforeRev = tonumber(e.revision) or 0
      local applied = WL.ApplyAction(ws, {
        op = "confirm_pledge",
        id = id,
        memberKey = member,
        pledged = incoming,
        itemId = itemId,
      }, e.creatorKey, RosterSnapshot(), Wall())
      if applied then
        e.revision = math.max(beforeRev, rev)
        MarkConfirmRev(e, member, itemId, rev)
        NoteCatchup("pl|" .. tostring(id) .. "|" .. tostring(WL.CharKey(member) or member) .. "|" .. tostring(itemId or 0)
          .. "|" .. tostring(incoming) .. "|" .. tostring(rev))
        clearPendingIfCurrent()
        clearMatchingOutbox()
        GR:SendMessage("WORKSHOP_CHANGED")
      end
    elseif ok ~= "credit" then
      -- Prefer outbox snapshot for withdraw restores (withdraw clears pending flags).
      local restored = false
      if type(ws.outbox) == "table" then
        for oid, row in pairs(ws.outbox) do
          if type(row) == "table" and tostring(row.entryId) == tostring(id)
            and WL.Same(row.memberKey or oid:match("^([^~]+)"), member) then
            if row.kind == "withdraw_all" and type(row.perItem) == "table" then
              e.assignees = e.assignees or {}
              local a = e.assignees[WL.CharKey(member)] or { pledged = 0, confirmed = 0, byItem = {} }
              for i = 1, #row.perItem do
                local p = row.perItem[i]
                if p.itemId and (tonumber(p.prior) or 0) > 0 then
                  a.byItem = a.byItem or {}
                  a.byItem[p.itemId] = {
                    pledged = tonumber(p.prior) or 0,
                    confirmed = tonumber(p.confirmed) or 0,
                  }
                end
              end
              if WL.SyncAssigneeAggregates then WL.SyncAssigneeAggregates(a) end
              e.assignees[WL.CharKey(member)] = a
              restored = true
            elseif row.priorPledged and itemId then
              e.assignees = e.assignees or {}
              local a = e.assignees[WL.CharKey(member)] or { pledged = 0, confirmed = 0, byItem = {} }
              a.byItem = a.byItem or {}
              a.byItem[itemId] = {
                pledged = tonumber(row.priorPledged) or 0,
                confirmed = (a.byItem[itemId] and a.byItem[itemId].confirmed) or 0,
              }
              if WL.SyncAssigneeAggregates then WL.SyncAssigneeAggregates(a) end
              e.assignees[WL.CharKey(member)] = a
              restored = true
            end
          end
        end
      end
      if not restored then
        restored = WL.RestorePendingPledge(e, member, itemId)
      end
      if restored then
        GR:SendMessage("WORKSHOP_CHANGED")
        TellRejected(e, member)
      end
      clearMatchingOutbox()
    end
    return
  end

  if tag == "WPD" then
    local layer, deliveryId, entryId, member, shipped, received, credited, evidence, method =
      rest:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)|(%d+)|(%d+)|(%d+)|([^|]*)|([^|]*)$")
    if not deliveryId then return end
    if not ws.entries[entryId] then
      ParkPush(parked.deliveries, { tag = "WPD", sender = sender, rest = rest, entryId = entryId })
      return
    end
    local changed = ApplyDeliveryLayer(ws, layer, deliveryId, entryId, member, shipped, received, credited, evidence, method, nil, sender)
    -- Late ship fills member on a credit-first shell.
    local d = ws.deliveries[deliveryId]
    if d and d.pendingCredit and d.memberKey and d.memberKey ~= "unknown" then
      local e = ws.entries[entryId]
      if e then
        local already = math.floor(tonumber(d.creditedQty) or 0)
        local target = math.max(already, tonumber(d.pendingCredit) or 0)
        local delta = target - already
        if delta > 0 then
          WL.ApplyAction(ws, {
            op = "credit",
            deliveryId = deliveryId,
            manualQty = delta,
            itemId = d.itemId,
          }, e.creatorKey, RosterSnapshot(), Wall())
        end
        d.pendingCredit = nil
        changed = true
      end
    end
    if changed then GR:SendMessage("WORKSHOP_CHANGED") end
    return
  end

  if tag == "WPM" then
    local entryId, msgId, author, t, text = rest:match("^([^|]+)|([^|]+)|([^|]+)|(%d+)|(.*)$")
    if not entryId or not msgId then return end
    -- Author must match wire sender (no spoof).
    if not WL.Same(author, sender) then return end
    WL.ApplyAction(ws, {
      op = "chat",
      entryId = entryId,
      msgId = msgId,
      text = text,
      created = tonumber(t),
    }, author, RosterSnapshot(), Wall())
    GR:SendMessage("WORKSHOP_CHANGED")
    return
  end

  if tag == "WPX" then
    local id, status, rev, mode = rest:match("^([^|]+)|([^|]+)|(%d+)|([^|]+)$")
    if not id then return end
    if mode == "remove" then
      local e0 = ws.entries[id]
      local isCreator = e0 and WL.Same(e0.creatorKey, sender)
      if not isCreator then
        local okOff, why = WL.IsOfficer(RosterSnapshot(), sender)
        if why == "unknown_rank" or not okOff then return end
      end
      local tomb, err = WL.ApplyAction(ws, {
        op = "remove", id = id, wireRev = tonumber(rev) or 0, received = true,
      }, sender, RosterSnapshot(), Wall())
      if tomb then NoteCatchup("tomb|" .. tostring(id) .. "|" .. tostring(tomb.rev or rev)) end
      if tomb and err ~= "noop" then
        GR:SendMessage("WORKSHOP_CHANGED")
      end
      return
    end
    local e = ws.entries[id]
    if not e then return end
    if not WL.Same(e.creatorKey, sender) then return end
    if (tonumber(e.revision) or 0) > (tonumber(rev) or 0) then return end
    WL.ApplyAction(ws, { op = "close", id = id, status = status }, sender, RosterSnapshot(), Wall())
    GR:SendMessage("WORKSHOP_CHANGED")
    return
  end

  if tag == "WPSR" then
    -- Catchup request from a peer who was offline. Absence of an entry in an
    -- incomplete reply never means deletion — only explicit WPX tombstones do.
    if WL.Same(sender, PlayerKey()) then return end
    local now = Wall()
    lastQuestionHeard = now
    local who = string.lower(sender or "")
    if not Sync:Allowed() or (catchupAskedAt[who] or 0) + 8 > now then return end
    catchupAskedAt[who] = now
    -- Whoever asks now has missed what was sent before.
    catchupSeen = {}
    if catchup then
      catchup.again = true
      return
    end
    catchup = { scope = U.GuildScopeKey(), again = true }
    Sync:AnswerLater(2 + math.random() * 28)
    return
  end

end

local CATCHUP_COOLDOWN = 45
local CATCHUP_REPLY_CAP = 40 -- max open entries answered per request
local lastCatchupAt = 0

local function EncodeCatchupReq()
  return string.format("WPSR|%d|0", Wall())
end

local function EncodePledgeSnap(entryId, memberKey, pledged, rev, itemId)
  return EncodeConfirm(entryId, memberKey, pledged, rev, true, itemId)
end

-- Sends one thing unless it already went over the channel. Returns 1 if it was sent.
local function SendOnce(key, ...)
  if CatchupCovered(key) then return 0 end
  catchupSeen[key] = true
  for i = 1, select("#", ...) do
    local wire = select(i, ...)
    if wire then TrySend(wire) end
  end
  return 1
end

-- One open order with its promises and deliveries.
local function SendOrder(ws, id)
  local e = ws.entries[id]
  if type(e) ~= "table" or e.status ~= "open" or e.pendingSend then return 0 end
  local n = SendOnce("job|" .. tostring(id) .. "|" .. tostring(e.revision or 0),
    EncodePublish(e), EncodeRecipeExt(e.id, e.revision, e.recipeId))
  if not CatchupCovered("note|" .. tostring(id)) then
    catchupSeen["note|" .. tostring(id)] = true
    SendNote(ws, e)
  end
  local function Pledge(mk, itemId, qty)
    if (tonumber(qty) or 0) <= 0 then return end
    n = n + SendOnce("pl|" .. tostring(id) .. "|" .. tostring(mk) .. "|" .. tostring(itemId) .. "|" .. tostring(qty)
      .. "|" .. tostring(e.revision or 0), EncodePledgeSnap(id, mk, qty, e.revision, itemId))
  end
  for mk, a in pairs(type(e.assignees) == "table" and e.assignees or {}) do
    if type(a) == "table" and type(a.byItem) == "table" then
      for iid, slot in pairs(a.byItem) do
        if type(slot) == "table" then Pledge(mk, tonumber(iid) or 0, slot.pledged) end
      end
    elseif type(a) == "table" then
      Pledge(mk, 0, a.pledged)
    end
  end
  for _, d in pairs(ws.deliveries or {}) do
    if type(d) == "table" and d.entryId == id then
      local multi = WL.IsMultiItem(e)
      local received, credited = tonumber(d.receivedQty) or 0, tonumber(d.creditedQty) or 0
      local back = received > 0 or credited > 0
      local encode = multi and EncodeDeliveryV2 or EncodeDelivery
      n = n + SendOnce("del|" .. tostring(d.id) .. "|" .. tostring(d.shippedQty or 0) .. "|" .. received .. "|" .. credited,
        encode(d, "ship"), not multi and EncodeDeliveryItem(d) or nil, back and encode(d, "recv") or nil)
      if credited > 0 then
        n = n + SendOnce("cred|" .. tostring(d.id) .. "|" .. credited, EncodeCredit(d, e.revision))
      end
    end
  end
  return n
end

-- What there is to tell, in random order: several helpers then start at different
-- ends and share the work.
local function CatchupList(ws, limit)
  local list = {}
  for id, e in pairs(ws.entries) do
    if type(e) == "table" and e.status == "open" and not e.pendingSend and #list < limit then list[#list + 1] = id end
  end
  local tombs = 0
  for id, tomb in pairs(ws.tombstones or {}) do
    if tombs >= 20 then break end
    if type(tomb) == "table" then
      tombs = tombs + 1
      list[#list + 1] = { id = id, rev = tomb.rev or 0 }
    end
  end
  for i = #list, 2, -1 do
    local j = math.random(i)
    list[i], list[j] = list[j], list[i]
  end
  return list
end

--- Answer a question: one order at a time, and only what nobody else has sent
-- meanwhile. Returns how many things there are to tell.
function Sync:ReplyCatchup(limit)
  local ws = self:Allowed() and Bag()
  if not ws then
    catchup = nil
    return 0
  end
  catchup = { scope = U.GuildScopeKey(), i = 0,
    list = CatchupList(ws, math.min(tonumber(limit) or CATCHUP_REPLY_CAP, CATCHUP_REPLY_CAP)) }
  local n = #catchup.list
  self:AnswerNext()
  return n
end

function Sync:AnswerLater(delay)
  local mine = catchup
  C_Timer.After(delay, function()
    if catchup == mine and mine then Sync:AnswerNext() end
  end)
end

function Sync:AnswerNext()
  if not catchup then return end
  local ws = self:Allowed() and catchup.scope == U.GuildScopeKey() and Bag()
  if not ws then
    catchup = nil
    return
  end
  if catchup.again then return self:ReplyCatchup(CATCHUP_REPLY_CAP) end
  -- own promises and everything else waiting go first
  if Comm:QueueSize("data") > 0 then return self:AnswerLater(1) end
  while catchup.i < #catchup.list do
    catchup.i = catchup.i + 1
    local one = catchup.list[catchup.i]
    local sent
    if type(one) == "table" then
      sent = SendOnce("tomb|" .. tostring(one.id) .. "|" .. tostring(one.rev), EncodeRemove(one.id, one.rev))
    else
      sent = SendOrder(ws, one)
    end
    if sent > 0 then return self:AnswerLater(0.6 + math.random() * 1.2) end
  end
  catchup = nil
end

function Sync:RequestCatchup(force)
  if not U.GuildScopeKey or not U.GuildScopeKey() then return false, "no_scope" end
  local now = Wall()
  if not force and lastCatchupAt + CATCHUP_COOLDOWN > now then return false, "cooldown" end
  lastCatchupAt = now
  -- Only a question, so not in the gated "workshop" category.
  return Comm:Send(EncodeCatchupReq(), "data", "misc")
end

function Sync:OnEnable()
  GR:BindMessage(self, "WORKSHOP_WIRE", function(_, tag, sender, rest)
    OnWire(tag, sender, rest)
  end)
  GR:BindMessage(self, "GUILD_UPDATE", function()
    self._roster = nil
    if GR.GuildRoster and GR.GuildRoster.Reset then GR.GuildRoster.Reset() end
    self:RefreshRoster()
    self:SweepOutbox()
    local mail = GR:GetModule("WorkshopMailTrack")
    if mail and mail.CancelDraft then mail:CancelDraft() end
    if U.GuildScopeKey and U.GuildScopeKey() then
      -- Who only watches can wait, and the answer to somebody else's question is
      -- heard by everybody.
      local since, watching = Wall(), not self:Allowed()
      C_Timer.After(watching and 20 + math.random() * 40 or 2, function()
        if not watching or lastQuestionHeard < since then Sync:RequestCatchup() end
      end)
    end
  end)
  GR:BindMessage(self, "SHARE_WORKSHOP_CHANGED", function()
    if not self:Allowed() then
      local mail = GR:GetModule("WorkshopMailTrack")
      if mail and mail.CancelDraft then mail:CancelDraft() end
    end
    -- Catchup runs on GUILD_UPDATE (scope ready). Avoid SHARE storms that
    -- re-broadcast every open entry during short sim windows.
  end)
  self:RefreshRoster()
  self:SweepOutbox()
  if type(C_GuildInfo) == "table" and type(C_GuildInfo.GuildRoster) == "function" then
    pcall(C_GuildInfo.GuildRoster)
  elseif type(GuildRoster) == "function" then
    pcall(GuildRoster)
  end
  if not self._rosterFrame then
    local f = CreateFrame and CreateFrame("Frame")
    if f then
      f:SetScript("OnEvent", function(_, event)
        if event == "GUILD_ROSTER_UPDATE" or event == "GUILD_RANKS_UPDATE" then
          Sync:RefreshRoster()
        end
      end)
      if U.SafeRegisterEvent then
        U.SafeRegisterEvent(f, "GUILD_ROSTER_UPDATE")
        U.SafeRegisterEvent(f, "GUILD_RANKS_UPDATE")
      elseif f.RegisterEvent then
        f:RegisterEvent("GUILD_ROSTER_UPDATE")
        f:RegisterEvent("GUILD_RANKS_UPDATE")
      end
      self._rosterFrame = f
    end
  end
end

function Sync:OnDisable()
  GR:UnbindMessages(self)
  self._rosterFrame = nil
  parked = { pledges = {}, deliveries = {}, credits = {}, n = 0 }
  catchup, catchupSeen = nil, {}
end
