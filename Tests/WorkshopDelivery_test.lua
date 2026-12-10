-- Stage 3 delivery math, mail/gbank match, continuity + competitor.
-- From repo root: luajit Tests/WorkshopDelivery_test.lua
dofile("Core/WorkshopLogic.lua")
local WL = AngryMurlocs.WorkshopLogic

local fails = 0
local function check(name, cond, extra)
  if cond then
    print("OK  " .. name)
  else
    fails = fails + 1
    print("FAIL " .. name .. (extra and (" (" .. tostring(extra) .. ")") or ""))
  end
end

local function setupQty()
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "Tranke",
    targetQty = 40, itemId = 118, deliveryMethod = "mail",
  }, "Alice-Realm", nil, 100)
  WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 15,
  }, "Alice-Realm", nil, 101)
  return ws, e
end

-- Continuity: 15 → ship 10 → recv/credit 6 → min 10 → redetect +0 → recv 10 → +4
do
  local ws, e = setupQty()
  local d = WL.ApplyAction(ws, {
    op = "ship", entryId = e.id, shippedQty = 10, deliveryId = "bob~1~1",
  }, "Bob-Realm", nil, 102)
  check("shipped 10", d and d.shippedQty == 10)
  WL.ApplyAction(ws, { op = "receive", deliveryId = "bob~1~1", receivedQty = 6 }, "Alice-Realm", nil, 103)
  local c1, e1 = WL.ApplyAction(ws, { op = "credit", deliveryId = "bob~1~1" }, "Alice-Realm", nil, 104)
  check("credit 6", c1 and c1.creditedQty == 6 and e1 ~= "noop")
  local a = e.assignees[WL.CharKey("Bob-Realm")]
  check("confirmed 6", a.confirmed == 6)
  check("min pledge 10 (6+4)", WL.MinPledge(ws, e.id, "Bob-Realm") == 10)
  local c2, e2 = WL.ApplyAction(ws, { op = "credit", deliveryId = "bob~1~1" }, "Alice-Realm", nil, 105)
  check("redetect same 6 → +0", e2 == "noop" and c2.creditedQty == 6)
  WL.ApplyAction(ws, { op = "receive", deliveryId = "bob~1~1", receivedQty = 10 }, "Alice-Realm", nil, 106)
  local c3, e3 = WL.ApplyAction(ws, { op = "credit", deliveryId = "bob~1~1" }, "Alice-Realm", nil, 107)
  check("proven 10 → +4", e3 ~= "noop" and c3.creditedQty == 10 and a.confirmed == 10)
  check("min pledge still 10", WL.MinPledge(ws, e.id, "Bob-Realm") == 10)
end

-- Manual then auto same deliveryId
do
  local ws, e = setupQty()
  WL.ApplyAction(ws, { op = "ship", entryId = e.id, shippedQty = 10, deliveryId = "d-man" }, "Bob-Realm", nil, 110)
  WL.ApplyAction(ws, { op = "receive", deliveryId = "d-man", receivedQty = 10 }, "Alice-Realm", nil, 111)
  WL.ApplyAction(ws, { op = "credit", deliveryId = "d-man", manualQty = 10 }, "Alice-Realm", nil, 112)
  local _, err = WL.ApplyAction(ws, { op = "credit", deliveryId = "d-man" }, "Alice-Realm", nil, 113)
  check("manual then auto noop", err == "noop")
  check("confirmed once", e.assignees[WL.CharKey("Bob-Realm")].confirmed == 10)
end

-- Same evidenceKey / two local delivery ids → one credit path
do
  local ws, e = setupQty()
  e.deliveryMethod = "guildbank"
  e.destination = { tabIndex = 2 }
  local d1 = WL.ApplyAction(ws, {
    op = "ship", entryId = e.id, shippedQty = 5, deliveryId = "local-a",
    evidenceKey = "gb:2:118:5:1",
  }, "Bob-Realm", nil, 120)
  local d2, err2 = WL.ApplyAction(ws, {
    op = "ship", entryId = e.id, shippedQty = 5, deliveryId = "local-b",
    evidenceKey = "gb:2:118:5:1",
  }, "Bob-Realm", nil, 121)
  check("second local id merges evidence", err2 == "dup_evidence" and d2.id == d1.id)
  WL.ApplyAction(ws, {
    op = "receive", deliveryId = d1.id, evidenceKey = "gb:2:118:5:1", receivedQty = 5,
  }, "Alice-Realm", nil, 122)
  WL.ApplyAction(ws, { op = "credit", deliveryId = d1.id }, "Alice-Realm", nil, 123)
  check("one credit for evidence", e.assignees[WL.CharKey("Bob-Realm")].confirmed == 5)
end

-- Competing helper cannot take reserved
do
  local ws, e = setupQty()
  WL.ApplyAction(ws, { op = "ship", entryId = e.id, shippedQty = 10, deliveryId = "bob-ship" }, "Bob-Realm", nil, 130)
  -- Bob still pledged 15; free = 25. Carol wants 30 → over_target
  local _, err = WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Carol-Realm", pledged = 30,
  }, "Alice-Realm", nil, 131)
  check("carol 30 rejected while bob holds 15", err == "over_target", err)
  local _, errOk = WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Carol-Realm", pledged = 25,
  }, "Alice-Realm", nil, 132)
  check("carol 25 ok", errOk == nil)
end

-- Reverse order: pledge reduce then ship (offline creator)
do
  local ws, e = setupQty()
  -- Before ship known, reduce to 10 is allowed (min=0 confirmed)
  WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 10,
  }, "Alice-Realm", nil, 140)
  WL.ApplyAction(ws, {
    op = "ship", entryId = e.id, shippedQty = 10, deliveryId = "late-ship",
  }, "Bob-Realm", nil, 141)
  check("after late ship min 10", WL.MinPledge(ws, e.id, "Bob-Realm") == 10)
  check("pledged bumped to reserved", e.assignees[WL.CharKey("Bob-Realm")].pledged == 10)
  local _, err = WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 5,
  }, "Alice-Realm", nil, 142)
  check("cannot free below in-transit", err == "below_reserved", err)
end

-- Mail match rules
do
  local ws, e = setupQty()
  local d = WL.ApplyAction(ws, {
    op = "ship", entryId = e.id, shippedQty = 8, deliveryId = "mail-1",
  }, "Bob-Realm", nil, 150)
  local m, err = WL.MatchMail(e, {
    subject = "Stuff " .. d.orderCode,
    sender = "Bob-Realm",
    recipient = "Alice-Realm",
    itemId = 118,
    qty = 8,
  })
  check("mail match ok", m and m.deliveryId == "mail-1", err)
  local _, errCod = WL.MatchMail(e, {
    orderCode = d.orderCode, sender = "Bob-Realm", recipient = "Alice-Realm",
    itemId = 118, qty = 8, cod = 100,
  })
  check("mail COD blocked", errCod == "cod")
  local _, errFail = WL.MatchMail(e, {
    orderCode = d.orderCode, sender = "Bob-Realm", recipient = "Alice-Realm",
    itemId = 118, qty = 8, failed = true,
  })
  check("mail failed blocked", errFail == "blocked")
end

-- Guild bank designated tab + ambiguous
do
  local ws = WL.Ensure({})
  local e1 = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "A",
    targetQty = 20, itemId = 50, deliveryMethod = "guildbank",
    destination = { tabIndex = 1 },
  }, "Alice-Realm", nil, 160)
  local e2 = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "B",
    targetQty = 20, itemId = 50, deliveryMethod = "guildbank",
    destination = { tabIndex = 1 },
  }, "Alice-Realm", nil, 161)
  local deposit = { type = "deposit", depositor = "Bob-Realm", itemId = 50, qty = 5, tabIndex = 1, evidenceKey = "ev1" }
  local entry, match, err = WL.AssignBankDeposit({ e1, e2 }, deposit, nil)
  check("ambiguous two orders", err == "ambiguous" and not entry)
  entry, match, err = WL.AssignBankDeposit({ e1, e2 }, deposit, e1.id)
  check("preferred assign", entry and entry.id == e1.id and match, err)
  local _, errMove = WL.MatchGuildBankDeposit(e1, { type = "move", depositor = "Bob-Realm", itemId = 50, qty = 5, tabIndex = 1, evidenceKey = "ev2" })
  check("move ignored", errMove == "not_deposit")
  local _, errTab = WL.MatchGuildBankDeposit(e1, { type = "deposit", depositor = "Bob-Realm", itemId = 50, qty = 5, tabIndex = 3, evidenceKey = "ev3" })
  check("wrong tab rejected", errTab == "tab")
end

print(string.format("%d failures", fails))
if fails > 0 then os.exit(1) end
