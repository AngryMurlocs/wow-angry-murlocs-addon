-- Pure WorkshopLogic Stage 2 tests (+ Reserved helpers for Stage 3).
-- From repo root: luajit Tests/WorkshopLogic_test.lua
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

do
  local ws = WL.Ensure({})
  local e, err = WL.ApplyAction(ws, {
    op = "publish",
    kind = "help",
    title = "40 Heiltranke bis Freitag",
    targetQty = 40,
    itemId = 118,
    deliveryMethod = "mail",
  }, "Alice-Realm", nil, 100)
  check("publish qty entry", e and e.targetQty == 40 and e.itemId == 118, err)
  check("publish id stable", e and e.id:match("^Alice"), e and e.id)
end

do
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "offer", title = "Verzaubern Do 19 Uhr",
  }, "Alice-Realm", nil, 100)
  check("publish appointment without targetQty", e and e.targetQty == nil, e and e.targetQty)
end

do
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "Tranke",
    targetQty = 40, itemId = 1, deliveryMethod = "mail",
  }, "Alice-Realm", nil, 100)
  local _, err = WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 15,
  }, "Alice-Realm", nil, 101)
  check("creator confirms pledge", err == nil)
  local a = e.assignees[WL.CharKey("Bob-Realm")]
  check("pledged 15", a and a.pledged == 15 and a.confirmed == 0)
  check("free slots 25", WL.FreePledgeSlots(e) == 25)
end

do
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "T",
    targetQty = 40, itemId = 1, deliveryMethod = "mail",
  }, "Alice-Realm", nil, 100)
  WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 30,
  }, "Alice-Realm", nil, 101)
  do
    local a = e.assignees[WL.CharKey("Bob-Realm")]
    a.confirmed = 10
    if a.byItem and a.byItem[1] then a.byItem[1].confirmed = 10 end
  end
  check("progress confirmed 10 pledged 30", WL.SumConfirmed(e) == 10 and WL.SumPledged(e) == 30)
  local _, err = WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 15,
  }, "Alice-Realm", nil, 102)
  check("reduce pledge to 15 after 10 confirmed", err == nil)
  check("still pledged 15", e.assignees[WL.CharKey("Bob-Realm")].pledged == 15)
  local _, err2 = WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 5,
  }, "Alice-Realm", nil, 103)
  -- MinPledge with confirmed 10 and no deliveries = 10
  check("cannot go below confirmed", err2 == "below_reserved", err2)
end

do
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "T",
    targetQty = 40, itemId = 1, deliveryMethod = "mail",
  }, "Alice-Realm", nil, 100)
  WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 15,
  }, "Alice-Realm", nil, 101)
  ws.deliveries.d1 = {
    entryId = e.id, memberKey = "Bob-Realm",
    shippedQty = 10, creditedQty = 0, clarifiedOrReversedQty = 0, receivedQty = 0,
  }
  check("min pledge 10 when 10 shipped", WL.MinPledge(ws, e.id, "Bob-Realm") == 10)
  local _, err = WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 9,
  }, "Alice-Realm", nil, 102)
  check("15 pledged 10 shipped: reject release below 10", err == "below_reserved", err)
  local _, errOk = WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 10,
  }, "Alice-Realm", nil, 103)
  check("may release at most 5", errOk == nil and e.assignees[WL.CharKey("Bob-Realm")].pledged == 10)
end

do
  local d = { shippedQty = 10, creditedQty = 6, receivedQty = 6, clarifiedOrReversedQty = 0 }
  check("unresolved rem 4 after 6 credited", WL.UnresolvedShipRem(d) == 4)
  check("auto delta 0 on redetect 6", WL.AutoCreditDelta(d, 15, 6, 34) == 0)
  d.receivedQty = 10
  check("auto delta +4 when proven 10", WL.AutoCreditDelta(d, 15, 6, 34) == 4)
end

do
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "T",
  }, "Alice-Realm", nil, 100)
  local roster = {
    { name = "Bob-Realm", rankIndex = 5, officerCapable = false },
    { name = "Officer-Realm", rankIndex = 1, officerCapable = true },
  }
  local _, err = WL.ApplyAction(ws, { op = "remove", id = e.id }, "Bob-Realm", roster, 101)
  check("non-officer cannot remove", err == "not_officer", err)
  local tomb, err2 = WL.ApplyAction(ws, { op = "remove", id = e.id }, "Officer-Realm", roster, 102)
  check("officer remove only", tomb and ws.entries[e.id] == nil and ws.tombstones[e.id], err2)
end

do
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "mine",
  }, "Alice-Realm", nil, 400)
  local tomb, err = WL.ApplyAction(ws, { op = "remove", id = e.id }, "Alice-Realm", nil, 401)
  check("creator can remove own", tomb and tomb.reason == "creator_remove" and ws.entries[e.id] == nil, err)
end

do
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "T",
    targetQty = 40, itemId = 1, deliveryMethod = "mail",
  }, "Alice-Realm", nil, 410)
  WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 15,
  }, "Alice-Realm", nil, 411)
  local out, werr = WL.ApplyAction(ws, { op = "withdraw", id = e.id }, "Bob-Realm", nil, 412)
  check("withdraw clears assignee", out and e.assignees[WL.CharKey("Bob-Realm")] == nil, werr)
  WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 15,
  }, "Alice-Realm", nil, 413)
  WL.ApplyAction(ws, {
    op = "ship", entryId = e.id, shippedQty = 10, deliveryId = "bob-w",
  }, "Bob-Realm", nil, 414)
  local out2 = WL.ApplyAction(ws, { op = "withdraw", id = e.id }, "Bob-Realm", nil, 415)
  local a = e.assignees[WL.CharKey("Bob-Realm")]
  check("withdraw respects minPledge", a and a.pledged == 10, a and a.pledged)
end

do
  local ws = WL.Ensure({ entries = { keep = { id = "keep", title = "x" } }, nextSeq = 5 })
  local again = WL.Ensure(ws)
  check("ensure preserves entries", again.entries.keep ~= nil and again.nextSeq == 5)
end

do
  local items, err, first, sum = WL.NormalizeItems({
    { itemId = 118, targetQty = 10 },
    { itemId = 2447, targetQty = 5 },
    { itemId = 118, targetQty = 15 },
  })
  check("normalize merge", err == nil and #items == 2 and items[1].targetQty == 25)
  check("normalize sum first", first == 118 and sum == 30)
  local ws = WL.Ensure({})
  local e, perr = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "mats",
    items = {
      { itemId = 118, targetQty = 20 },
      { itemId = 2447, targetQty = 10 },
    },
    deliveryMethod = "mail",
  }, "Alice-Realm", nil, 200)
  check("publish multi items", e and #e.items == 2 and e.targetQty == 30 and e.itemId == 118, perr)
  check("accepts second item", WL.EntryAcceptsItemId(e, 2447) == true)
  check("rejects other item", WL.EntryAcceptsItemId(e, 999) == false)
  local ok, merr = WL.MatchMail(e, {
    orderCode = "AMW:abc", sender = "Bob-Realm", recipient = "Alice-Realm",
    itemId = 2447, qty = 3,
  })
  check("mail matches any listed item", ok and ok.itemId == 2447, merr)
end

do
  local rosterOff = {
    { name = "Alice-Realm", rankIndex = 0, officerCapable = true },
    { name = "Bob-Realm", rankIndex = 5, officerCapable = false },
  }
  local ws = WL.Ensure({})
  local normal = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "normal job",
    targetQty = 5, itemId = 1, deliveryMethod = "mail",
  }, "Bob-Realm", rosterOff, 300)
  local raid = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "raid pots",
    targetQty = 40, itemId = 118, deliveryMethod = "mail",
    raidPin = true,
  }, "Alice-Realm", rosterOff, 301)
  check("officer raid publish", raid and raid.raidPin == true)
  local autoPin = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "fake raid",
    raidPin = true,
  }, "Bob-Realm", rosterOff, 302)
  check("non-officer new publish does not pin", autoPin and not autoPin.raidPin)
  local list = WL.List(ws, "all", "Alice-Realm", 310)
  check("raid pin sorts before normal", list[1] and list[1].raidPin == true)
  check("unpinned after raid pin", list[2] and not list[2].raidPin)
  local _, perr = WL.ApplyAction(ws, { op = "raid_pin", id = normal.id }, "Bob-Realm", rosterOff, 311)
  check("non-officer cannot pin", perr == "not_officer", perr)
  local pinned = WL.ApplyAction(ws, { op = "raid_pin", id = normal.id }, "Alice-Realm", rosterOff, 312)
  check("officer pins other entry", pinned and pinned.raidPin == true)
  local soft, serr = WL.ApplyAction(ws, {
    op = "raid_unpin", id = raid.id, softTrust = true,
  }, "Bob-Realm", rosterOff, 313)
  check("softTrust does not grant unpin", soft == nil and serr == "not_officer", serr)
  local officerUnpin = WL.ApplyAction(ws, {
    op = "raid_unpin", id = raid.id,
  }, "Alice-Realm", rosterOff, 314)
  check("officer can unpin", officerUnpin and not officerUnpin.raidPin)
end

do
  -- Acceptance: 20 need, 8 pledged; deliver 5 → 3 outstanding pledged, 5 delivered, 12 free
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "Teilbelieferung",
    targetQty = 20, itemId = 118, deliveryMethod = "mail",
  }, "Alice-Realm", nil, 400)
  WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 8,
  }, "Alice-Realm", nil, 401)
  check("pre: free 12", WL.FreePledgeSlots(e) == 12)
  local d = WL.ApplyAction(ws, {
    op = "ship", entryId = e.id, shippedQty = 5, deliveryId = "bob-part",
    method = "mail",
  }, "Bob-Realm", nil, 402)
  check("shipped 5", d and d.shippedQty == 5)
  WL.ApplyAction(ws, { op = "credit", deliveryId = "bob-part", manualQty = 5 }, "Alice-Realm", nil, 403)
  local a = e.assignees[WL.CharKey("Bob-Realm")]
  local conf = WL.SumConfirmed(e)
  local pled = WL.SumPledged(e)
  local free = WL.FreePledgeSlots(e)
  local still = pled - conf
  check("part: confirmed 5", conf == 5, conf)
  check("part: pledged still 8", pled == 8, pled)
  check("part: outstanding pledged 3", still == 3, still)
  check("part: free 12", free == 12, free)
  -- Double credit / re-apply must not change numbers
  WL.ApplyAction(ws, { op = "credit", deliveryId = "bob-part", manualQty = 5 }, "Alice-Realm", nil, 404)
  check("part: idempotent confirmed", WL.SumConfirmed(e) == 5)
  check("part: idempotent free", WL.FreePledgeSlots(e) == 12)
end

do
  local ws = WL.Ensure({})
  local e1 = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "A",
    targetQty = 10, itemId = 1, deliveryMethod = "mail",
  }, "Alice-Realm", nil, 500)
  local e2 = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "B",
    targetQty = 10, itemId = 2, deliveryMethod = "mail",
  }, "Alice-Realm", nil, 501)
  WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e1.id, memberKey = "Bob-Realm", pledged = 5,
  }, "Alice-Realm", nil, 502)
  WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e2.id, memberKey = "Bob-Realm", pledged = 3,
  }, "Alice-Realm", nil, 503)
  local forBob = WL.ListForYou(ws, "Bob-Realm")
  local forAlice = WL.ListForYou(ws, "Alice-Realm")
  check("ListForYou bob has 2", #forBob == 2)
  check("ListForYou alice creator not listed", #forAlice == 0)
  check("ListForYou ids distinct", forBob[1].id ~= forBob[2].id)
end

do
  local ws = WL.Ensure({})
  local qty = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "Pots",
    targetQty = 10, itemId = 118, deliveryMethod = "mail",
  }, "Alice-Realm", nil, 600)
  local stand = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "Herb run",
    profKey = "herb",
  }, "Alice-Realm", nil, 601)
  local rosterLead = { { name = "Alice-Realm", rankIndex = 0, officerCapable = true } }
  local raid = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "MC mats",
    targetQty = 20, itemId = 17010, deliveryMethod = "mail",
    raidPin = true,
  }, "Alice-Realm", rosterLead, 602)
  check("overview raid publish pinned", raid and raid.raidPin == true)
  local guild = WL.ListOverviewGuild(ws)
  check("ListOverviewGuild has 2", #guild == 2, #guild)
  local ids = {}
  for i = 1, #guild do ids[guild[i].id] = true end
  check("ListOverviewGuild has standing", ids[stand.id] == true)
  check("ListOverviewGuild has raid", ids[raid.id] == true)
  check("ListOverviewGuild skips qty", ids[qty.id] ~= true)
  check("ListOverviewGuild raid first", guild[1].id == raid.id)
  check("ListForYou still empty for creator", #WL.ListForYou(ws, "Alice-Realm") == 0)
end

do
  check("general appointment", WL.IsGeneralJob({ title = "meet", kind = "help" }))
  check("qty is not general", not WL.IsGeneralJob({ targetQty = 5, itemId = 1 }))
  check("enchant recipe not general", not WL.IsGeneralJob({ recipeId = 99, title = "ench" }))
  check("profKey only is general standing", WL.IsGeneralJob({ profKey = "herb", title = "herbs" }))
  check("profKey+qty not general", not WL.IsGeneralJob({ profKey = "alch", title = "pots", targetQty = 5, itemId = 1 }))

  local alch = { alch = true }
  local lw = { lw = true }
  local itemMap = { [118] = "alch", [2318] = { lw = true } }
  local pots = { title = "pots", targetQty = 10, itemId = 118, deliveryMethod = "mail" }
  local leather = { title = "leather", targetQty = 5, itemId = 2318, deliveryMethod = "mail" }
  local meet = { title = "raid meet" }
  local ench = { title = "ench cloak", recipeId = 13421, profKey = "ench" }
  check("alch sees pots", WL.RelevantToViewer(pots, alch, itemMap))
  check("alch misses leather", not WL.RelevantToViewer(leather, alch, itemMap))
  check("lw sees leather", WL.RelevantToViewer(leather, lw, itemMap))
  check("everyone sees meet", WL.RelevantToViewer(meet, alch, itemMap))
  check("ench sees recipe job", WL.RelevantToViewer(ench, { ench = true }, itemMap))
  check("alch misses ench", not WL.RelevantToViewer(ench, alch, itemMap))
  check("profKey match", WL.RelevantToViewer({ profKey = "alch", title = "x" }, alch, {}))
  local raidJob = {
    title = "raid pots", raidPin = true, targetQty = 40, itemId = 118, deliveryMethod = "mail",
  }
  check("everyone sees raid job", WL.RelevantToViewer(raidJob, lw, itemMap))
  check("alch sees raid job", WL.RelevantToViewer(raidJob, alch, itemMap))

  local ws = WL.Ensure({})
  local ePots = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "pots",
    targetQty = 10, itemId = 118, deliveryMethod = "mail", profKey = "alch",
  }, "Alice-Realm", nil, 600)
  local eLw = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "leather",
    targetQty = 5, itemId = 2318, deliveryMethod = "mail", profKey = "lw",
  }, "Alice-Realm", nil, 601)
  local eMeet = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "meet thu",
  }, "Alice-Realm", nil, 602)
  local opts = { viewerProfs = { alch = true }, itemProfById = itemMap }
  local openBob = WL.List(ws, "open", "Bob-Realm", 610, opts)
  local ids = {}
  for i = 1, #openBob do ids[openBob[i].id] = true end
  check("open bob sees pots", ids[ePots.id] == true)
  check("open bob hides leather", ids[eLw.id] ~= true)
  check("open bob sees meet", ids[eMeet.id] == true)
  local allBob = WL.List(ws, "all", "Bob-Realm", 610, opts)
  check("all bob sees leather too", #allBob >= 3)
  local openAlice = WL.List(ws, "open", "Alice-Realm", 610, opts)
  check("creator sees own leather in open", #openAlice >= 3)
end

do
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "Raid mats",
    items = {
      { itemId = 118, targetQty = 20 },
      { itemId = 2318, targetQty = 10 },
    },
    deliveryMethod = "mail",
  }, "Alice-Realm", nil, 700)
  check("multi publish sum target", e and e.targetQty == 30, e and e.targetQty)
  WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Bob-Realm", pledged = 8, itemId = 118,
  }, "Alice-Realm", nil, 701)
  WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Carol-Realm", pledged = 4, itemId = 2318,
  }, "Alice-Realm", nil, 702)
  check("free pots 12", WL.FreePledgeSlots(e, 118) == 12)
  check("free leather 6", WL.FreePledgeSlots(e, 2318) == 6)
  check("free total 18", WL.FreePledgeSlots(e) == 18)
  local _, errOver = WL.ApplyAction(ws, {
    op = "confirm_pledge", id = e.id, memberKey = "Dave-Realm", pledged = 15, itemId = 118,
  }, "Alice-Realm", nil, 703)
  check("over target per item", errOver == "over_target", errOver)
  check("bob help primary", WL.NextPrimaryForItem(e, "Bob-Realm", ws, 2318) == "help")
  check("bob prepare pots", WL.NextPrimaryForItem(e, "Bob-Realm", ws, 118) == "prepare")
  local bob = e.assignees[WL.CharKey("Bob-Realm")]
  check("bob aggregate pledged 8", bob and bob.pledged == 8)
  check("bob byItem 118", bob and bob.byItem and bob.byItem[118] and bob.byItem[118].pledged == 8)
end

do
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, {
    op = "publish", kind = "help", title = "Unread job",
  }, "Alice-Realm", nil, 800)
  check("unread: creator sees 0", WL.CountUnreadWorkshop(ws, "Alice-Realm") == 0)
  check("unread: other sees 1", WL.CountUnreadWorkshop(ws, "Bob-Realm") == 1, WL.CountUnreadWorkshop(ws, "Bob-Realm"))
  e.revision = (tonumber(e.revision) or 1) + 3
  check("unread: revision bump stays 1", WL.CountUnreadWorkshop(ws, "Bob-Realm") == 1)
  check("unread: mark read changes", WL.MarkWorkshopRead(ws, e.id) == true)
  check("unread: after detail 0", WL.CountUnreadWorkshop(ws, "Bob-Realm") == 0)
  check("unread: mark again noop", WL.MarkWorkshopRead(ws, e.id) == false)

  local existing = WL.ApplyAction(WL.Ensure({}), {
    op = "publish", kind = "help", title = "Old job",
  }, "Alice-Realm", nil, 801)
  local seeded = {
    schema = 1,
    entries = { [existing.id] = existing },
    readIds = {},
  }
  WL.Ensure(seeded)
  check("unread: first seed marks existing read", WL.CountUnreadWorkshop(seeded, "Bob-Realm") == 0)
  local neu = WL.ApplyAction(seeded, {
    op = "publish", kind = "help", title = "Catchup new",
  }, "Alice-Realm", nil, 802)
  check("unread: new after seed counts", WL.CountUnreadWorkshop(seeded, "Bob-Realm") == 1)
  WL.ApplyAction(seeded, { op = "close", id = neu.id }, "Alice-Realm", nil, 803)
  check("unread: closed drops count", WL.CountUnreadWorkshop(seeded, "Bob-Realm") == 0)
end

print(string.format("%d failures", fails))
if fails > 0 then os.exit(1) end
