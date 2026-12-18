-- Regression for R1–R11 / V1–V3 deep-fix acceptance (b07a29d follow-up).
-- From repo root: luajit Tests/WorkshopDeepFix_sim_test.lua
local Sim = dofile("Tests/sim.lua")
local fails = 0
local function check(name, cond, extra)
  if cond then
    print("OK  " .. name)
  else
    fails = fails + 1
    print("FAIL " .. name .. (extra and (" (" .. tostring(extra) .. ")") or ""))
  end
end
local function count(t)
  local n = 0
  if type(t) == "table" then for _ in pairs(t) do n = n + 1 end end
  return n
end
local function workshop(n)
  local s = Sim.New(n or 50)
  local function add(name, env)
    local c = s:AddClient(name, {
      env = env,
      extraFiles = {
        "Modules/WorkshopSync.lua",
        "Modules/WorkshopMailTrack.lua",
        "Modules/WorkshopGuildBankTrack.lua",
      },
    })
    c.GR.db.privacy.shareWorkshop = true
    c.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
    c.GR:GetModule("WorkshopSync"):OnEnable()
    return c.GR:GetModule("WorkshopSync"), c
  end
  local a, alice = add("Alice", { IsGuildLeader = function() return true end })
  local b, bob = add("Bob")
  local c, carol = add("Carol")
  return s, a, b, c, alice, bob, carol
end

-- R1: leather delivery must not credit potions.
do
  local s, a, b, c, alice, bob = workshop()
  local WL = alice.GR.WorkshopLogic
  local e = assert(a:Publish({
    kind = "help", title = "Material", deliveryMethod = "manual",
    items = { { itemId = 118, targetQty = 20 }, { itemId = 2318, targetQty = 10 } },
  }))
  s:Run(5)
  assert(b:ProposePledge(e.id, 4, nil, 2318))
  s:Run(5)
  local d = assert(b:Ship(e.id, 4, { method = "manual", itemId = 2318 }))
  s:Run(5)
  local remote = a:GetBag().deliveries[d.id]
  check("R1 itemId on creator delivery", remote and tonumber(remote.itemId) == 2318, remote and remote.itemId)
  assert(a:CreditDelivery(d.id, 4, 2318))
  s:Run(5)
  check("R1 creator leather 4", WL.SumConfirmed(e, 2318) == 4)
  check("R1 creator pots 0", WL.SumConfirmed(e, 118) == 0)
  check("R1 helper leather 4", WL.SumConfirmed(b:GetBag().entries[e.id], 2318) == 4)
  check("R1 carol leather 4", WL.SumConfirmed(c:GetBag().entries[e.id], 2318) == 4)
  check("R1 carol pots 0", WL.SumConfirmed(c:GetBag().entries[e.id], 118) == 0)
end

-- Partial credit 6 then 10; duplicate credit does not double.
do
  local s, a, b, c, alice = workshop()
  local WL = alice.GR.WorkshopLogic
  local e = assert(a:Publish({
    kind = "help", title = "Partial", deliveryMethod = "manual",
    items = { { itemId = 118, targetQty = 10 } },
  }))
  s:Run(4)
  assert(b:ProposePledge(e.id, 10, nil, 118))
  s:Run(4)
  local d = assert(b:Ship(e.id, 10, { method = "manual", itemId = 118 }))
  s:Run(4)
  assert(a:CreditDelivery(d.id, 6))
  s:Run(4)
  check("partial credit 6", WL.SumConfirmed(e, 118) == 6)
  assert(a:CreditDelivery(d.id, 4))
  s:Run(4)
  check("partial then remainder to 10", WL.SumConfirmed(e, 118) == 10)
  assert(a:CreditDelivery(d.id, 10))
  s:Run(4)
  check("duplicate credit stays 10", WL.SumConfirmed(e, 118) == 10)
end

-- R9: full withdraw frees leather everywhere.
do
  local s, a, b, c, alice = workshop()
  local WL = alice.GR.WorkshopLogic
  local e = assert(a:Publish({
    kind = "help", title = "Material", deliveryMethod = "manual",
    items = { { itemId = 118, targetQty = 20 }, { itemId = 2318, targetQty = 10 } },
  }))
  s:Run(5)
  assert(b:ProposePledge(e.id, 4, nil, 2318))
  s:Run(5)
  assert(b:Withdraw(e.id))
  s:Run(5)
  check("R9 helper pledged 0", WL.SumPledged(b:GetBag().entries[e.id], 2318) == 0)
  check("R9 creator pledged 0", WL.SumPledged(e, 2318) == 0)
  check("R9 free leather 10", WL.FreePledgeSlots(e, 2318) == 10)
end

-- R2: bare MAIL_SEND_SUCCESS does not ship.
do
  local s, a, b, c, alice, bob = workshop()
  local e = assert(a:Publish({
    kind = "help", title = "Mail", deliveryMethod = "mail",
    items = { { itemId = 118, targetQty = 20 } },
  }))
  s:Run(5)
  assert(b:ProposePledge(e.id, 3, nil, 118))
  s:Run(5)
  local m = bob.GR:GetModule("WorkshopMailTrack")
  local draft = assert(m:PrepareDraft(e.id, 118, 3, e.creatorKey))
  assert(m:BeginSend())
  m:OnSendSuccess({ recipient = "Carol", itemId = 118, qty = 3 })
  check("R2 mismatch recipient no ship", count(b:GetBag().deliveries) == 0)
  m:OnSendSuccess(nil)
  s:Run(5)
  check("R2 bare success no ship helper", count(b:GetBag().deliveries) == 0)
  check("R2 bare success no ship creator", count(a:GetBag().deliveries) == 0)
  m:ConfirmSend({ recipient = e.creatorKey, itemId = 118, qty = 3, orderCode = draft.orderCode })
  s:Run(5)
  check("R2 confirm ships once", count(b:GetBag().deliveries) == 1)
end

-- R5: recipeId via WPRE companion.
do
  local s, a, b, c, alice, bob = workshop()
  local e = assert(a:Publish({ kind = "help", title = "Enchant", profKey = "ench", recipeId = 7418 }))
  s:Run(5)
  local other = b:GetBag().entries[e.id]
  local WL = bob.GR.WorkshopLogic
  check("R5 recipe at peer", other and tonumber(other.recipeId) == 7418, other and other.recipeId)
  check("R5 not general", other and WL.IsGeneralJob(other) == false)
  check("R5 alch open empty", #WL.List(b:GetBag(), "open", "Bob", 0, { viewerProfs = { alch = true } }) == 0)
  check("R5 ench open 1", #WL.List(b:GetBag(), "open", "Bob", 0, { viewerProfs = { ench = true } }) == 1)
  check("R5 not in guild overview", #WL.ListOverviewGuild(b:GetBag()) == 0)
end

-- R6: outbox cleared after confirm.
do
  local s, a, b, c, alice, bob = workshop()
  local e = assert(a:Publish({
    kind = "help", title = "Outbox", deliveryMethod = "manual",
    items = { { itemId = 118, targetQty = 20 } },
  }))
  s:Run(5)
  assert(b:ProposePledge(e.id, 4, nil, 118))
  s:Run(5)
  check("R6 outbox empty after confirm", count(b:GetBag().outbox) == 0)
end

-- R7: 200 closed do not block new open.
do
  local s, a, b, c, alice = workshop()
  local WL = alice.GR.WorkshopLogic
  local ws = WL.Ensure({})
  for i = 1, WL.MAX_ENTRIES do
    local e = assert(WL.ApplyAction(ws, { op = "publish", kind = "help", title = "T" .. i }, "Alice", nil, i))
    assert(WL.ApplyAction(ws, { op = "close", id = e.id }, "Alice", nil, i))
  end
  check("R7 no open after closes", WL.CountOpenEntries(ws) == 0)
  local e2, err = WL.ApplyAction(ws, { op = "publish", kind = "help", title = "Neu" }, "Alice", nil, 999)
  check("R7 publish after 200 closed", e2 ~= nil and err == nil, err)
end

-- R10: queue full → not_sent.
do
  local s, a, b, c, alice = workshop()
  local comm = alice.GR.Comm
  local cap = alice.GR.SendQueue.CAPS.data
  for i = 1, cap + 2 do
    if comm:QueueSize("data") == cap then break end
    assert(comm:Send("TEST|" .. i, "data", "workshop"))
  end
  check("R10 queue full", comm:QueueSize("data") == cap)
  local e, err = a:Publish({ kind = "help", title = "Queued" })
  check("R10 local entry kept", e ~= nil)
  check("R10 reports not_sent", err == "not_sent" or (e and e.pendingSend), err)
end

-- Compat: trailing field on WPP/WPD must not be how we send (probe shape).
do
  local s, a, b, c, alice = workshop()
  local api = alice.env.C_ChatInfo
  local send = api.SendAddonMessage
  local sawBad = false
  api.SendAddonMessage = function(prefix, msg, channel)
    if msg:match("^WPP|") and msg:match("|%d+$") then
      -- classic WPP ends with raid 0/1; a recipe suffix would add another |digits
      local parts = 0
      for _ in msg:gmatch("|") do parts = parts + 1 end
      -- WPP has 14 pipes in classic form; trailing recipe would be 15.
      if parts > 14 then sawBad = true end
    end
    if msg:match("^WPD|") and msg:match("|%d+$") and select(2, msg:gsub("|", "")) >= 10 then
      sawBad = true
    end
    return send(prefix, msg, channel)
  end
  local e = assert(a:Publish({ kind = "help", title = "Enchant", profKey = "ench", recipeId = 7418 }))
  s:Run(3)
  assert(b:ProposePledge(e.id, 1, nil, nil) or true)
  check("compat no trailing recipe on WPP", sawBad == false)
end

-- V1: offline Bob receives catchup.
do
  local s, a, b, c, alice, bob = workshop(80)
  -- Drain any enable-time catchup chatter first.
  s:Run(10)
  bob.online = false
  local e = assert(a:Publish({
    kind = "help", title = "Catchup", deliveryMethod = "manual",
    items = { { itemId = 118, targetQty = 5 } },
  }))
  s:Run(5)
  local fresh = s:Reload(bob)
  fresh.GR.db.privacy.shareWorkshop = true
  fresh.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  fresh.GR:GetModule("WorkshopSync"):OnEnable()
  -- Explicit request after enable; Alice replies with open entries.
  local ok = fresh.GR:GetModule("WorkshopSync"):RequestCatchup(true)
  if not ok then
    -- Queue may still be draining; wait and retry once.
    s:Run(20)
    ok = fresh.GR:GetModule("WorkshopSync"):RequestCatchup(true)
  end
  check("V1 catchup request accepted", ok == true)
  s:Run(40)
  local bag = fresh.GR:GetModule("WorkshopSync"):GetBag()
  check("V1 catchup entry visible", bag.entries[e.id] ~= nil, e.id)
end

-- R4: ConfirmInbound without prior ship.
do
  local s, a, b, c, alice = workshop()
  local WL = alice.GR.WorkshopLogic
  local e = assert(a:Publish({
    kind = "help", title = "Bank", deliveryMethod = "guildbank",
    items = { { itemId = 118, targetQty = 10 } },
  }))
  s:Run(4)
  assert(b:ProposePledge(e.id, 4, nil, 118))
  s:Run(4)
  local d, err = a:ConfirmInbound({
    entryId = e.id,
    memberKey = "Bob",
    qty = 4,
    itemId = 118,
    method = "guildbank",
    evidenceKey = "dep-1",
  })
  check("R4 manual inbound", d ~= nil, err)
  s:Run(4)
  check("R4 credited 4", WL.SumConfirmed(e, 118) == 4)
  -- Same evidence again: no double.
  a:ConfirmInbound({
    entryId = e.id, memberKey = "Bob", qty = 4, itemId = 118,
    method = "guildbank", evidenceKey = "dep-1",
  })
  s:Run(4)
  check("R4 no double credit", WL.SumConfirmed(e, 118) == 4)
end

print(string.format("%d failures", fails))
if fails > 0 then os.exit(1) end
