-- Workshop mail delivery tracking. Draft ≠ Ship; one Ship on matched success.
local GR = AngryMurlocs
local U = GR.Util
local WL = GR.WorkshopLogic

local Mail = GR:NewModule("WorkshopMailTrack")

-- Active draft / in-flight send (single). Not replaced while active.
-- { entryId, deliveryId, orderCode, recipient, itemId, qty, attemptToken, inFlight }
local pendingDraft

local function Sync()
  return GR:GetModule("WorkshopSync")
end

local function Allowed()
  local s = Sync()
  return s and s:Allowed()
end

local function RelatedEntries()
  local s = Sync()
  local ws = s and s:GetBag()
  if not ws then return {} end
  local me = U.NormalizeName and U.NormalizeName(U.PlayerName and U.PlayerName() or "") or ""
  local out = {}
  for _, e in pairs(ws.entries) do
    if type(e) == "table" and e.status == "open" and e.deliveryMethod == "mail" and e.targetQty then
      local key = WL.CharKey(me)
      if WL.Same(e.creatorKey, me) or (e.assignees and key and e.assignees[key]) then
        out[#out + 1] = e
      end
    end
  end
  return out
end

function Mail:GetDraft()
  return pendingDraft
end

function Mail:ClearDraft()
  pendingDraft = nil
end

--- Allocate deliveryId + order code. Does NOT call Ship.
-- Returns draft or nil, err ("in_flight" if active draft must not be replaced).
function Mail:PrepareDraft(entryId, itemId, qty, recipient)
  if not Allowed() then return nil, "privacy" end
  if pendingDraft then
    -- Do not replace an active or in-flight draft; caller must CancelDraft first.
    return nil, pendingDraft.inFlight and "in_flight" or "draft_active"
  end
  local s = Sync()
  local ws = s and s:GetBag()
  local e = ws and ws.entries and ws.entries[entryId]
  if not e then return nil, "missing" end
  qty = math.floor(tonumber(qty) or 0)
  if qty < 1 then return nil, "bad_qty" end
  local resolvedItem = WL.ResolveDeliveryItemId(e, itemId)
  if WL.IsMultiItem(e) and not resolvedItem then return nil, "need_item" end
  local open = WL.OpenToDeliver(ws, entryId, U.PlayerName and U.PlayerName() or "", resolvedItem)
  if qty > open then return nil, "over_open" end
  local seq = math.floor(tonumber(ws.nextSeq) or 1)
  ws.nextSeq = seq + 1
  local actor = U.NormalizeName and U.NormalizeName(U.PlayerName and U.PlayerName() or "") or "player"
  local now = (U.WallTime and U.WallTime()) or 0
  local deliveryId = WL.MakeDeliveryId(actor, now, seq)
  local to = recipient
  if not to or to == "" then
    if e.kind == "offer" then
      to = actor -- creator prepares mail to claimant; caller should pass claimant
    else
      to = e.creatorKey
    end
  end
  pendingDraft = {
    entryId = entryId,
    deliveryId = deliveryId,
    orderCode = WL.OrderCode(deliveryId),
    recipient = to,
    itemId = resolvedItem or tonumber(itemId) or tonumber(e.itemId),
    qty = qty,
    attemptToken = string.format("%s~%d", deliveryId, now),
    inFlight = false,
    awaitingConfirm = false,
  }
  return pendingDraft, nil
end

--- Mark draft as send-in-progress (after user opens mail UI with code). No Ship.
function Mail:BeginSend()
  if not pendingDraft then return nil, "no_draft" end
  pendingDraft.inFlight = true
  return pendingDraft, nil
end

local function DraftMatchesSuccess(p, info)
  if not p or type(info) ~= "table" then return false end
  if info.failed or info.returned then return false end
  if (tonumber(info.cod) or 0) > 0 then return false end
  if info.recipient and not WL.Same(info.recipient, p.recipient) then return false end
  local code = WL.ParseOrderCode(info.orderCode or info.subject or info.body or "")
  if code and code ~= p.deliveryId then return false end
  if info.itemId and tonumber(info.itemId) ~= tonumber(p.itemId) then return false end
  if info.qty and math.floor(tonumber(info.qty) or 0) ~= p.qty then return false end
  return true
end

--- Commit Ship once for matching successful send.
-- Bare MAIL_SEND_SUCCESS (info=nil) does NOT auto-ship: require matched details
-- or an explicit ConfirmSend() from the player.
function Mail:OnSendSuccess(info)
  local p = pendingDraft
  if not p then return end
  if info == nil then
    -- Game event alone is not proof; wait for ConfirmSend or detailed info.
    p.awaitingConfirm = true
    GR:SendMessage("WORKSHOP_CHANGED")
    return
  end
  if not DraftMatchesSuccess(p, info) then
    -- Foreign / mismatched mail: keep draft; do not Ship.
    return
  end
  return Mail:CommitDraftShip()
end

function Mail:ConfirmSend(info)
  local p = pendingDraft
  if not p then return nil, "no_draft" end
  if info and not DraftMatchesSuccess(p, info) then
    return nil, "mismatch"
  end
  return Mail:CommitDraftShip()
end

function Mail:CommitDraftShip()
  local p = pendingDraft
  if not p then return nil, "no_draft" end
  pendingDraft = nil
  local s = Sync()
  if not s or not s.Ship then return nil, "no_sync" end
  local d, err = s:Ship(p.entryId, p.qty, {
    deliveryId = p.deliveryId,
    method = "mail",
    itemId = p.itemId,
  })
  GR:SendMessage("WORKSHOP_CHANGED")
  return d, err
end

function Mail:OnSendFailed()
  local p = pendingDraft
  pendingDraft = nil
  if not p then return end
  -- Pledge unchanged; no Ship was booked.
  GR:SendMessage("WORKSHOP_CHANGED")
end

function Mail:CancelDraft()
  pendingDraft = nil
  GR:SendMessage("WORKSHOP_CHANGED")
end

--- Inbox row: { subject, body, sender, recipient, itemId, qty, cod, failed, returned }
function Mail:ProcessInboxMail(mail)
  if not Allowed() then return nil, "privacy" end
  local entries = RelatedEntries()
  local s = Sync()
  for i = 1, #entries do
    local e = entries[i]
    local m, err = WL.MatchMail(e, mail)
    if m then
      local deliveryId = WL.ParseOrderCode(mail.subject) or WL.ParseOrderCode(mail.body) or m.deliveryId
      local ws = s:GetBag()
      if not ws.deliveries[deliveryId] then
        WL.ApplyAction(ws, {
          op = "ship",
          entryId = e.id,
          deliveryId = deliveryId,
          shippedQty = m.qty,
          method = "mail",
        }, mail.sender, nil, (U.WallTime and U.WallTime()) or 0)
      end
      return s:NoteReceipt({
        deliveryId = deliveryId,
        entryId = e.id,
        memberKey = mail.sender,
        receivedQty = m.qty,
        shippedQty = m.qty,
        method = "mail",
      })
    end
  end
  return nil, "no_match"
end

function Mail:OnEnable()
  if self._frame then return end
  local f = CreateFrame("Frame")
  f:SetScript("OnEvent", function(_, event)
    if not Allowed() then return end
    if event == "MAIL_SEND_SUCCESS" then
      Mail:OnSendSuccess(nil)
    elseif event == "MAIL_FAILED" then
      Mail:OnSendFailed()
    elseif event == "MAIL_INBOX_UPDATE" then
      -- Client checklist: full inbox scan needs Forever probe — not auto here.
    end
  end)
  if U.SafeRegisterEvent then
    U.SafeRegisterEvent(f, "MAIL_SEND_SUCCESS")
    U.SafeRegisterEvent(f, "MAIL_FAILED")
    U.SafeRegisterEvent(f, "MAIL_INBOX_UPDATE")
  else
    f:RegisterEvent("MAIL_SEND_SUCCESS")
    f:RegisterEvent("MAIL_FAILED")
    f:RegisterEvent("MAIL_INBOX_UPDATE")
  end
  self._frame = f
end

function Mail:OnDisable()
  self._frame = nil
  pendingDraft = nil
end
