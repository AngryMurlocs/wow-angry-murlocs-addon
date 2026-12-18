-- Easy UX: NextPrimary, reject restore, dueAt, offer mail, draft id.
local fails = 0
local function check(name, cond, extra)
  if cond then
    print("OK  " .. name)
  else
    fails = fails + 1
    print("FAIL " .. name .. (extra and (" (" .. tostring(extra) .. ")") or ""))
  end
end

dofile("Core/WorkshopLogic.lua")
local WL = AngryMurlocs.WorkshopLogic

do
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "pots",
    targetQty = 20, itemId = 118, deliveryMethod = "mail",
  }, "Alice-Realm", nil, 100)
  check("next help", WL.NextPrimary(e, "Bob-Realm", ws) == "help")
  WL.ApplyAction(ws, { op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 5 }, "Alice-Realm", nil, 101)
  check("next prepare", WL.NextPrimary(e, "Bob-Realm", ws) == "prepare")
  check("next manage", WL.NextPrimary(e, "Alice-Realm", ws) == "manage")
end

do
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "offer", title = "flasks",
    targetQty = 10, itemId = 1, deliveryMethod = "mail",
  }, "Alice-Realm", nil, 200)
  check("next claim offer", WL.NextPrimary(e, "Bob-Realm", ws) == "claim")
end

do
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "meet", dueAt = 1800000000,
  }, "Alice-Realm", nil, 300)
  check("dueAt stored", tonumber(e.dueAt) == 1800000000, e.dueAt)
  check("next join appt", WL.NextPrimary(e, "Bob-Realm", ws) == "join_appt")
end

do
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "t",
    targetQty = 40, itemId = 118, deliveryMethod = "mail",
  }, "Alice-Realm", nil, 400)
  WL.ApplyAction(ws, { op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 5 }, "Alice-Realm", nil, 401)
  WL.ApplyAction(ws, { op = "pledge", id = e.id, pledged = 3 }, "Bob-Realm", nil, 402)
  local a = e.assignees[WL.CharKey("Bob-Realm")]
  check("pending has prior", a and a.pending and a.priorPledged == 5, a and a.priorPledged)
  WL.RestorePendingPledge(e, "Bob-Realm")
  a = e.assignees[WL.CharKey("Bob-Realm")]
  check("restore prior 5", a and a.pledged == 5 and not a.pending, a and a.pledged)
end

do
  local e = {
    kind = "offer", creatorKey = "Alice-Realm", deliveryMethod = "mail",
    assignees = { [WL.CharKey("Bob-Realm")] = { pledged = 2 } },
    itemId = 118,
  }
  local m, err = WL.MatchMail(e, {
    orderCode = "AMW:x~1~1", sender = "Alice-Realm", recipient = "Bob-Realm",
    itemId = 118, qty = 2,
  })
  check("offer mail to claimant", m ~= nil, err)
  local m2, err2 = WL.MatchMail(e, {
    orderCode = "AMW:x~1~1", sender = "Bob-Realm", recipient = "Alice-Realm",
    itemId = 118, qty = 2,
  })
  check("offer mail wrong dir rejected", m2 == nil, err2)
end

do
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "t",
    targetQty = 10, itemId = 1, deliveryMethod = "mail",
  }, "Alice-Realm", nil, 500)
  WL.ApplyAction(ws, { op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 5 }, "Alice-Realm", nil, 501)
  WL.ApplyAction(ws, {
    op = "ship", entryId = e.id, shippedQty = 4, deliveryId = "bob-ship-1",
  }, "Bob-Realm", nil, 502)
  local minP = WL.MinPledge(ws, e.id, "Bob-Realm")
  local open = WL.OpenToDeliver(ws, e.id, "Bob-Realm")
  check("minPledge after ship", minP >= 4, minP)
  check("open to deliver", open == 5 - minP or open == 1, open)
end

-- Mail draft module (no Ship on prepare)
do
  local Sim = dofile("Tests/sim.lua")
  local sim = Sim.New(90)
  local files = { "Modules/WorkshopSync.lua", "Modules/WorkshopMailTrack.lua" }
  local alice = sim:AddClient("Alice", { extraFiles = files })
  alice.GR.db.privacy.shareWorkshop = true
  alice.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  local aSync = alice.GR:GetModule("WorkshopSync")
  local Mail = alice.GR:GetModule("WorkshopMailTrack")
  aSync:OnEnable()
  Mail:OnEnable()
  local e = aSync:Publish({
    kind = "help", title = "mailtest", targetQty = 10, itemId = 118, deliveryMethod = "mail",
  })
  aSync:ProposePledge(e.id, 5) -- alice as creator confirms self? need bob
  -- confirm bob via logic
  local ws = aSync:GetBag()
  alice.GR.WorkshopLogic.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Bob", pledged = 5,
  }, "Alice", nil, 10)
  -- Switch actor: prepare as Bob
  local bob = sim:AddClient("Bob", { extraFiles = files })
  bob.GR.db.privacy.shareWorkshop = true
  bob.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  local bSync = bob.GR:GetModule("WorkshopSync")
  local bMail = bob.GR:GetModule("WorkshopMailTrack")
  bSync:OnEnable()
  bMail:OnEnable()
  sim:Run(3)
  -- copy entry to bob bag via publish already? WPP from alice
  local be = bSync:GetBag() and bSync:GetBag().entries[e.id]
  if not be then
    -- inject
    local bws = bSync:GetBag()
    bws.entries[e.id] = ws.entries[e.id]
  end
  alice.GR.WorkshopLogic.ApplyAction(bSync:GetBag(), {
    op = "confirm_pledge", id = e.id, memberKey = "Bob", pledged = 5,
  }, "Alice", nil, 11)
  local draft, err = bMail:PrepareDraft(e.id, 118, 2, "Alice")
  check("prepare draft no ship", draft and draft.deliveryId and not bSync:GetBag().deliveries[draft.deliveryId], err)
  local d2, err2 = bMail:PrepareDraft(e.id, 118, 1, "Alice")
  check("second prepare blocked", d2 == nil and (err2 == "draft_active" or err2 == "in_flight"), err2)
  bMail:CancelDraft()
  local before = 0
  for _ in pairs(bSync:GetBag().deliveries or {}) do before = before + 1 end
  draft = bMail:PrepareDraft(e.id, 118, 2, "Alice")
  bMail:BeginSend()
  -- Bare MAIL_SEND_SUCCESS must not book; explicit confirm with match does.
  bMail:OnSendSuccess(nil)
  local mid = 0
  for _ in pairs(bSync:GetBag().deliveries or {}) do mid = mid + 1 end
  check("bare success does not ship", mid == before, mid)
  bMail:ConfirmSend({
    recipient = "Alice",
    itemId = 118,
    qty = 2,
    orderCode = draft.orderCode,
  })
  local after = 0
  for _ in pairs(bSync:GetBag().deliveries or {}) do after = after + 1 end
  check("ship once on confirm", after == before + 1, after)
end

print(string.format("%d failures", fails))
if fails > 0 then os.exit(1) end
