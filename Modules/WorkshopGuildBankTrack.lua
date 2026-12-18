-- Workshop guild-bank deposit tracking (Stage 3). Books only unambiguous
-- deposits into the designated tab; Forever distinguishability is client-probed.
local GR = AngryMurlocs
local U = GR.Util
local WL = GR.WorkshopLogic

local Bank = GR:NewModule("WorkshopGuildBankTrack")

local function Sync()
  return GR:GetModule("WorkshopSync")
end

local function Allowed()
  local s = Sync()
  return s and s:Allowed()
end

local function OpenBankEntries()
  local s = Sync()
  local ws = s and s:GetBag()
  if not ws then return {} end
  local out = {}
  for _, e in pairs(ws.entries) do
    if type(e) == "table" and e.status == "open" and e.deliveryMethod == "guildbank" and e.targetQty then
      out[#out + 1] = e
    end
  end
  return out
end

--- deposit = { type="deposit", depositor, itemId, qty, tabIndex, evidenceKey }
--- preferredEntryId from prior UI selection when ambiguous.
function Bank:ProcessDeposit(deposit, preferredEntryId)
  if not Allowed() then return nil, "privacy" end
  if not deposit or (deposit.type and deposit.type ~= "deposit") then
    return nil, "not_deposit"
  end
  local s = Sync()
  local entries = OpenBankEntries()
  local e, match, err = WL.AssignBankDeposit(entries, deposit, preferredEntryId)
  if not e then return nil, err end
  -- evidenceKey dedupe across local delivery ids
  local ws = s:GetBag()
  local itemId = tonumber(deposit.itemId) or (match and tonumber(match.itemId))
  local existing = WL.FindDeliveryByEvidenceKey(ws, match.evidenceKey)
  if existing then
    return s:NoteReceipt({
      deliveryId = existing.id,
      evidenceKey = match.evidenceKey,
      receivedQty = math.max(tonumber(existing.receivedQty) or 0, match.qty),
      entryId = e.id,
      memberKey = match.depositor,
      shippedQty = math.max(tonumber(existing.shippedQty) or 0, match.qty),
      method = "guildbank",
      itemId = itemId or existing.itemId,
    })
  end
  -- Always attribute ship to depositor (observer A must not take B's credit).
  local d, lerr = WL.ApplyAction(ws, {
    op = "ship",
    entryId = e.id,
    shippedQty = match.qty,
    evidenceKey = match.evidenceKey,
    method = "guildbank",
    itemId = itemId,
  }, match.depositor, nil, (U.WallTime and U.WallTime()) or 0)
  if not d then return nil, lerr end
  return s:NoteReceipt({
    deliveryId = d.id,
    evidenceKey = match.evidenceKey,
    receivedQty = match.qty,
    entryId = e.id,
    memberKey = match.depositor,
    shippedQty = match.qty,
    method = "guildbank",
    itemId = itemId or d.itemId,
  })
end

--- Creator manual confirm for a bank deposit without a prior ship notice.
function Bank:ConfirmDeposit(fields)
  local s = Sync()
  if not s or not s.ConfirmInbound then return nil, "no_sync" end
  fields = fields or {}
  fields.method = fields.method or "guildbank"
  return s:ConfirmInbound(fields)
end

function Bank:OnEnable()
  if self._frame then return end
  local f = CreateFrame("Frame")
  f:SetScript("OnEvent", function(_, event)
    if not Allowed() then return end
    if event == "GUILDBANKLOG_UPDATE" then
      -- Client checklist: read GetGuildBankTransaction after QueryGuildBankLog.
      -- Auto path disabled until Forever probe confirms distinguishable deposits.
    end
  end)
  if U.SafeRegisterEvent then
    U.SafeRegisterEvent(f, "GUILDBANKLOG_UPDATE")
    U.SafeRegisterEvent(f, "GUILDBANKFRAME_OPENED")
  else
    f:RegisterEvent("GUILDBANKLOG_UPDATE")
    f:RegisterEvent("GUILDBANKFRAME_OPENED")
  end
  self._frame = f
end

function Bank:OnDisable()
  self._frame = nil
end
