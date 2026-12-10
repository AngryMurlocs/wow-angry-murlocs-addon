-- Guild Workshop sync: apply local actions, queue outbox, send/receive wire (Stage 2).
local GR = AngryMurlocs
local U = GR.Util
local WL = GR.WorkshopLogic
local Comm = GR.Comm

local Sync = GR:NewModule("WorkshopSync")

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

local function TrySend(payload)
  if not Sync:Allowed() then return false end
  if not Comm or not Comm.Send then return false end
  return Comm:Send(payload, "data", "workshop") and true or false
end

function Sync:Publish(fields)
  local ws = Bag()
  if not ws then return nil, "no_scope" end
  if not self:Allowed() then return nil, "privacy" end
  local actor = PlayerKey()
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
  TrySend(EncodePublish(e))
  GR:SendMessage("WORKSHOP_CHANGED")
  return e, nil
end

function Sync:SetRaidPin(entryId, pinned)
  local ws = Bag()
  if not ws then return nil, "no_scope" end
  if not self:Allowed() then return nil, "privacy" end
  local actor = PlayerKey()
  local roster = RosterSnapshot()
  local soft = false
  local okOff = WL.IsOfficer(roster, actor)
  if not okOff and not (U.IsGuildOfficer and U.IsGuildOfficer()) then
    if IsInRaid and IsInRaid() and UnitIsGroupLeader and UnitIsGroupLeader("player") then
      soft = true
    else
      return nil, "not_officer"
    end
  end
  local op = pinned and "raid_pin" or "raid_unpin"
  local e, err = WL.ApplyAction(ws, {
    op = op,
    id = entryId,
    softTrust = soft or nil,
  }, actor, roster, Wall())
  if not e then return nil, err end
  TrySend(EncodeRaidPin(entryId, e.revision, pinned))
  GR:SendMessage("WORKSHOP_CHANGED")
  return e, nil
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
  local reqId = string.format("%s~%d~%d", actor, Wall(), ws.nextSeq)
  ws.nextSeq = ws.nextSeq + 1
  ws.outbox[reqId] = {
    kind = "pledge",
    entryId = entryId,
    pledged = pledged,
    itemId = itemId,
    baseRevision = baseRev,
    at = Wall(),
  }
  TrySend(EncodePledgeReq(entryId, actor, pledged, baseRev, itemId))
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
  itemId = itemId and WL.ResolvePledgeItemId(e0, itemId) or nil
  local minP = WL.MinPledge(ws, entryId, actor, itemId)
  local baseRev = tonumber(e0.revision) or 0
  -- Logic withdraw clears assignee when minP==0, else clamps to reserved.
  local e, err = WL.ApplyAction(ws, {
    op = "withdraw",
    id = entryId,
    itemId = itemId,
  }, actor, RosterSnapshot(), Wall())
  if not e then return nil, err, false end
  if WL.Same(e.creatorKey, actor) then
    TrySend(EncodeConfirm(entryId, actor, minP, e.revision, true, itemId))
  else
    local reqId = string.format("%s~%d~%d", actor, Wall(), ws.nextSeq)
    ws.nextSeq = ws.nextSeq + 1
    ws.outbox[reqId] = {
      kind = "pledge",
      entryId = entryId,
      pledged = minP,
      itemId = itemId,
      baseRevision = baseRev,
      at = Wall(),
    }
    TrySend(EncodePledgeReq(entryId, actor, minP, baseRev, itemId))
  end
  GR:SendMessage("WORKSHOP_CHANGED")
  -- clamped=true when reserved qty remains (cannot fully clear).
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
    TrySend(EncodeDelivery(d, "ship"))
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
  }, actor, RosterSnapshot(), Wall())
  if not d then return nil, err end
  TrySend(EncodeDelivery(d, "recv"))
  -- Creator auto-credits when possible.
  local e = ws.entries[d.entryId]
  if e and WL.Same(e.creatorKey, actor) then
    local credited, cerr = WL.ApplyAction(ws, { op = "credit", deliveryId = d.id }, actor, RosterSnapshot(), Wall())
    if credited and cerr ~= "noop" then
      TrySend(EncodeCredit(credited, e.revision))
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

function Sync:CreditDelivery(deliveryId, manualQty)
  local ws = Bag()
  if not ws then return nil, "no_scope" end
  if not self:Allowed() then return nil, "privacy" end
  local actor = PlayerKey()
  local d, err = WL.ApplyAction(ws, {
    op = "credit",
    deliveryId = deliveryId,
    manualQty = manualQty,
  }, actor, RosterSnapshot(), Wall())
  if not d then return nil, err end
  if err ~= "noop" then
    local e = ws.entries[d.entryId]
    TrySend(EncodeCredit(d, e and e.revision or 0))
  end
  GR:SendMessage("WORKSHOP_CHANGED")
  return d, err
end

local function OnWire(tag, sender, rest)
  if not Sync:Allowed() then return end
  local ws = Bag()
  if not ws then return end
  sender = U.NormalizeName and U.NormalizeName(sender) or sender
  rest = rest or ""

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
    local existing = ws.entries[id]
    if existing and (tonumber(existing.revision) or 0) >= rev then return end
    if ws.tombstones[id] then return end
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
      fields.raidPin = true
      fields.softTrust = true -- peer may lack roster rank for creator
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
      GR:SendMessage("WORKSHOP_CHANGED")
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
    local soft = true
    local okOff = WL.IsOfficer(RosterSnapshot(), sender)
    if okOff then soft = nil end
    local op = (tonumber(pinned) == 1) and "raid_pin" or "raid_unpin"
    local updated = WL.ApplyAction(ws, {
      op = op,
      id = id,
      softTrust = soft,
    }, sender, RosterSnapshot(), Wall())
    if updated then
      updated.revision = math.max(tonumber(updated.revision) or 0, rev)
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
    if not e or not WL.Same(e.creatorKey, PlayerKey()) then return end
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
      if not ce then return end
      local d = ws.deliveries[creditDelivery]
      if not d then return end
      WL.ApplyAction(ws, {
        op = "receive",
        deliveryId = creditDelivery,
        receivedQty = math.max(tonumber(creditedQty) or 0, tonumber(d.receivedQty) or 0),
        entryId = creditEntry,
        memberKey = d.memberKey,
      }, ce.creatorKey, RosterSnapshot(), Wall())
      WL.ApplyAction(ws, { op = "credit", deliveryId = creditDelivery }, ce.creatorKey, RosterSnapshot(), Wall())
      ce.revision = math.max(tonumber(ce.revision) or 0, tonumber(creditRev) or 0)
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
    if not e then return end
    itemId = WL.ResolvePledgeItemId(e, itemId)
    rev = tonumber(rev) or 0
    if ok == "ok" then
      -- Skip if we already have this confirm (avoid double +1 rev on every peer).
      if (tonumber(e.revision) or 0) >= rev then
        local a0 = e.assignees and e.assignees[WL.CharKey(member)]
        if a0 then
          a0.pending = nil
          if itemId and type(a0.byItem) == "table" and a0.byItem[itemId] then
            a0.byItem[itemId].pending = nil
            a0.byItem[itemId].priorPledged = nil
            if WL.SyncAssigneeAggregates then WL.SyncAssigneeAggregates(a0) end
          end
        end
        return
      end
      local applied = WL.ApplyAction(ws, {
        op = "confirm_pledge",
        id = id,
        memberKey = member,
        pledged = tonumber(pledged),
        itemId = itemId,
      }, e.creatorKey, RosterSnapshot(), Wall())
      if applied then
        e.revision = rev
        local a = e.assignees and e.assignees[WL.CharKey(member)]
        if a then
          a.pending = nil
          if itemId and type(a.byItem) == "table" and a.byItem[itemId] then
            a.byItem[itemId].pending = nil
            a.byItem[itemId].priorPledged = nil
            if WL.SyncAssigneeAggregates then WL.SyncAssigneeAggregates(a) end
          end
        end
        GR:SendMessage("WORKSHOP_CHANGED")
      end
    elseif ok ~= "credit" then
      -- Reject: restore prior confirmed pledge (do not wipe helper to nil).
      if WL.RestorePendingPledge(e, member, itemId) then
        GR:SendMessage("WORKSHOP_CHANGED")
      end
    end
    return
  end

  if tag == "WPD" then
    local layer, deliveryId, entryId, member, shipped, received, credited, evidence, method =
      rest:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)|(%d+)|(%d+)|(%d+)|([^|]*)|([^|]*)$")
    if not deliveryId then return end
    if layer == "ship" then
      WL.ApplyAction(ws, {
        op = "ship",
        entryId = entryId,
        deliveryId = deliveryId,
        shippedQty = tonumber(shipped),
        evidenceKey = (evidence ~= "" and evidence) or nil,
        method = method,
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
      }, sender, RosterSnapshot(), Wall())
    end
    local e = ws.entries[entryId]
    if e and WL.Same(e.creatorKey, PlayerKey()) then
      local d = ws.deliveries[deliveryId]
      if d and (tonumber(d.receivedQty) or 0) > (tonumber(d.creditedQty) or 0) then
        local creditedD, cerr = WL.ApplyAction(ws, { op = "credit", deliveryId = deliveryId }, PlayerKey(), RosterSnapshot(), Wall())
        if creditedD and cerr ~= "noop" then
          TrySend(EncodeCredit(creditedD, e.revision))
        end
      end
    end
    GR:SendMessage("WORKSHOP_CHANGED")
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
      WL.ApplyAction(ws, { op = "remove", id = id }, sender, RosterSnapshot(), Wall())
      GR:SendMessage("WORKSHOP_CHANGED")
      return
    end
    local e = ws.entries[id]
    if not e then return end
    if not WL.Same(e.creatorKey, sender) then return end
    if (tonumber(e.revision) or 0) > (tonumber(rev) or 0) then return end
    WL.ApplyAction(ws, { op = "close", id = id, status = status }, sender, RosterSnapshot(), Wall())
    GR:SendMessage("WORKSHOP_CHANGED")
  end

end

function Sync:OnEnable()
  GR:BindMessage(self, "WORKSHOP_WIRE", function(_, tag, sender, rest)
    OnWire(tag, sender, rest)
  end)
end

function Sync:OnDisable()
  GR:UnbindMessages(self)
end
