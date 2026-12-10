-- Two-client workshop publish + pledge confirm (Stage 2).
-- From repo root: luajit Tests/WorkshopSync_sim_test.lua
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

do
  local sim = Sim.New(41)
  local files = { "Modules/WorkshopSync.lua" }
  local alice = sim:AddClient("Alice", { extraFiles = files })
  local bob = sim:AddClient("Bob", { extraFiles = files })
  alice.GR.db.privacy.shareWorkshop = true
  bob.GR.db.privacy.shareWorkshop = true
  alice.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  bob.GR:SendMessage("SHARE_WORKSHOP_CHANGED")

  local aSync = alice.GR:GetModule("WorkshopSync")
  local bSync = bob.GR:GetModule("WorkshopSync")
  check("modules loaded", aSync and bSync)

  aSync:OnEnable()
  bSync:OnEnable()

  local e, err = aSync:Publish({
    kind = "help",
    title = "40 potions",
    targetQty = 40,
    itemId = 118,
    deliveryMethod = "mail",
  })
  check("alice publish", e and e.id, err)
  sim:Run(5)

  local bBag = bSync:GetBag()
  check("bob received entry", bBag and bBag.entries[e.id] ~= nil,
    bBag and bBag.entries[e.id] and "yes" or "no")
  if bBag and bBag.entries[e.id] then
    check("bob sees targetQty", bBag.entries[e.id].targetQty == 40)
  end

  local pe, perr = bSync:ProposePledge(e.id, 20)
  check("bob propose pledge", pe ~= nil, perr)
  sim:Run(5)

  local aBag = aSync:GetBag()
  local aEntry = aBag and aBag.entries[e.id]
  local bobKey = alice.GR.WorkshopLogic.CharKey("Bob")
  -- PlayerName in sim may be "Bob" without realm
  local found
  if aEntry and aEntry.assignees then
    for k, a in pairs(aEntry.assignees) do
      if a.pledged == 20 and not a.pending then found = k end
    end
  end
  check("alice confirmed bob pledge", found ~= nil, found)

  -- Privacy off blocks send
  bob.GR.db.privacy.shareWorkshop = false
  bob.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  check("workshop gate off", bob.GR.Comm:Allowed("workshop") == false)
  check("prof still allowed", bob.GR.Comm:Allowed("prof") == true)
end

do
  local sim = Sim.New(42)
  local alice = sim:AddClient("Alice")
  local U = alice.GR.Util
  local scope = U.GetScopeDB()
  U.EnsureScopeTable(scope)
  scope.workshop.entries.keepme = { id = "keepme", title = "stay" }
  U.EnsureScopeTable(scope)
  check("ensure preserves workshop entries", scope.workshop.entries.keepme ~= nil)
  check("shareWorkshop default false", alice.GR.db.privacy.shareWorkshop == false)
end

-- Offline creator: ship then receipt credit once; competing pledge respects reserved.
do
  local sim = Sim.New(43)
  local files = { "Modules/WorkshopSync.lua" }
  local alice = sim:AddClient("Alice", { extraFiles = files })
  local bob = sim:AddClient("Bob", { extraFiles = files })
  local carol = sim:AddClient("Carol", { extraFiles = files })
  for _, c in ipairs({ alice, bob, carol }) do
    c.GR.db.privacy.shareWorkshop = true
    c.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
    c.GR:GetModule("WorkshopSync"):OnEnable()
  end
  local aSync = alice.GR:GetModule("WorkshopSync")
  local bSync = bob.GR:GetModule("WorkshopSync")
  local cSync = carol.GR:GetModule("WorkshopSync")
  local e = aSync:Publish({
    kind = "help", title = "pots", targetQty = 40, itemId = 118, deliveryMethod = "mail",
  })
  sim:Run(3)
  bSync:ProposePledge(e.id, 15)
  sim:Run(5)
  local d = bSync:Ship(e.id, 10)
  check("bob ship", d and d.shippedQty == 10)
  sim:Run(3)
  -- Carol tries to take more than free (25) while bob holds 15
  cSync:ProposePledge(e.id, 30)
  sim:Run(5)
  local aBag = aSync:GetBag()
  local ae = aBag.entries[e.id]
  local carolPledged = 0
  if ae and ae.assignees then
    for k, a in pairs(ae.assignees) do
      if tostring(k):lower():find("carol") then carolPledged = a.pledged end
    end
  end
  check("carol not confirmed at 30", carolPledged ~= 30, carolPledged)
  -- Creator notes receipt of 6 then 10
  aSync:NoteReceipt({ deliveryId = d.id, entryId = e.id, memberKey = "Bob", receivedQty = 6, shippedQty = 10 })
  sim:Run(2)
  local bobKey
  for k, a in pairs(ae.assignees or {}) do
    if (tonumber(a.confirmed) or 0) > 0 then bobKey = k end
  end
  check("alice credited 6", bobKey and ae.assignees[bobKey].confirmed == 6)
  aSync:NoteReceipt({ deliveryId = d.id, entryId = e.id, memberKey = "Bob", receivedQty = 6, shippedQty = 10 })
  sim:Run(1)
  check("repeat receipt no double", ae.assignees[bobKey].confirmed == 6)
  aSync:NoteReceipt({ deliveryId = d.id, entryId = e.id, memberKey = "Bob", receivedQty = 10, shippedQty = 10 })
  sim:Run(2)
  check("receipt 10 credits to 10", ae.assignees[bobKey].confirmed == 10)
end

-- Guild bank destination.tabIndex: publish → peer reload via wire.
do
  local sim = Sim.New(44)
  local files = { "Modules/WorkshopSync.lua" }
  local alice = sim:AddClient("Alice", { extraFiles = files })
  local bob = sim:AddClient("Bob", { extraFiles = files })
  alice.GR.db.privacy.shareWorkshop = true
  bob.GR.db.privacy.shareWorkshop = true
  alice.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  bob.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  local aSync = alice.GR:GetModule("WorkshopSync")
  local bSync = bob.GR:GetModule("WorkshopSync")
  aSync:OnEnable()
  bSync:OnEnable()

  local e, err = aSync:Publish({
    kind = "help",
    title = "bank mats",
    targetQty = 20,
    itemId = 2447,
    deliveryMethod = "guildbank",
    destination = { tabIndex = 3 },
  })
  check("gbank publish", e and e.destination and e.destination.tabIndex == 3, err)
  sim:Run(5)
  local be = bSync:GetBag() and bSync:GetBag().entries[e.id]
  check("bob reloaded tabIndex", be and be.destination and be.destination.tabIndex == 3,
    be and be.destination and be.destination.tabIndex)

  -- empty items / mail after gbank must not leave delivery fields
  local WIS = alice.GR.WorkshopItemSearch
  local stripped = WIS.BuildPublishFields({
    kind = "offer",
    title = "Enchant night",
    items = {},
    deliveryMethod = "guildbank",
    tabIndex = 3,
  })
  check("empty items clears delivery leftovers", stripped
    and stripped.targetQty == nil
    and stripped.itemId == nil
    and stripped.deliveryMethod == nil
    and stripped.destination == nil)

  local mailOnly = WIS.BuildPublishFields({
    kind = "help",
    title = "mail after bank",
    items = { { itemId = 118, targetQty = 5 } },
    deliveryMethod = "mail",
    tabIndex = 3,
  })
  check("mail after gbank drops tab", mailOnly and mailOnly.destination == nil
    and mailOnly.deliveryMethod == "mail")

  -- Multi-item wire: publish items[] → peer sees both + sum
  local e2, err2 = aSync:Publish({
    kind = "help",
    title = "raid mats",
    items = {
      { itemId = 118, targetQty = 20 },
      { itemId = 2447, targetQty = 10 },
    },
    deliveryMethod = "mail",
  })
  check("multi publish", e2 and e2.items and #e2.items == 2 and e2.targetQty == 30, err2)
  sim:Run(5)
  local be2 = bSync:GetBag() and bSync:GetBag().entries[e2.id]
  check("bob multi items", be2 and be2.items and #be2.items == 2
    and be2.items[2].itemId == 2447 and be2.targetQty == 30)
end

-- Raid pin: officer publish + WPR toggle
do
  local sim = Sim.New(45)
  local files = { "Modules/WorkshopSync.lua" }
  local alice = sim:AddClient("Alice", { extraFiles = files })
  local bob = sim:AddClient("Bob", { extraFiles = files })
  alice.GR.db.privacy.shareWorkshop = true
  bob.GR.db.privacy.shareWorkshop = true
  alice.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  bob.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  local aSync = alice.GR:GetModule("WorkshopSync")
  local bSync = bob.GR:GetModule("WorkshopSync")
  aSync:OnEnable()
  bSync:OnEnable()
  local roster = {
    { name = "Alice", rankIndex = 0, officerCapable = true },
    { name = "Bob", rankIndex = 5, officerCapable = false },
  }
  aSync:SetRoster(roster)
  bSync:SetRoster(roster)

  local raidE, rerr = aSync:Publish({
    kind = "help",
    title = "raid flasks",
    targetQty = 20,
    itemId = 118,
    deliveryMethod = "mail",
    raidPin = true,
  })
  check("officer raid publish", raidE and raidE.raidPin == true, rerr)
  sim:Run(5)
  local bobRaid = bSync:GetBag() and bSync:GetBag().entries[raidE.id]
  check("bob sees raidPin from WPP", bobRaid and bobRaid.raidPin == true)

  local normal = aSync:Publish({
    kind = "help", title = "side job", targetQty = 5, itemId = 1, deliveryMethod = "mail",
  })
  sim:Run(3)
  local list = alice.GR.WorkshopLogic.List(aSync:GetBag(), "open", "Alice", 0)
  check("list raid before normal", list[1] and list[1].raidPin and list[2] and not list[2].raidPin)

  local pinned, perr = aSync:SetRaidPin(normal.id, true)
  check("officer pins via WPR", pinned and pinned.raidPin == true, perr)
  sim:Run(5)
  local bobNorm = bSync:GetBag() and bSync:GetBag().entries[normal.id]
  check("bob sees pin from WPR", bobNorm and bobNorm.raidPin == true)
end

-- Creator remove: WPX tombstone propagates to peer
do
  local sim = Sim.New(46)
  local files = { "Modules/WorkshopSync.lua" }
  local alice = sim:AddClient("Alice", { extraFiles = files })
  local bob = sim:AddClient("Bob", { extraFiles = files })
  alice.GR.db.privacy.shareWorkshop = true
  bob.GR.db.privacy.shareWorkshop = true
  alice.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  bob.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  local aSync = alice.GR:GetModule("WorkshopSync")
  local bSync = bob.GR:GetModule("WorkshopSync")
  aSync:OnEnable()
  bSync:OnEnable()

  local e, err = aSync:Publish({
    kind = "help",
    title = "delete me",
    targetQty = 10,
    itemId = 118,
    deliveryMethod = "mail",
  })
  check("creator remove publish", e and e.id, err)
  sim:Run(5)
  check("bob has entry before remove", bSync:GetBag() and bSync:GetBag().entries[e.id] ~= nil)

  local tomb, rerr = aSync:RemoveEntry(e.id)
  check("creator RemoveEntry", tomb and tomb.reason == "creator_remove", rerr)
  check("alice entry gone", aSync:GetBag().entries[e.id] == nil)
  sim:Run(5)
  local bBag = bSync:GetBag()
  check("bob entry tombstoned", bBag.entries[e.id] == nil and bBag.tombstones[e.id] ~= nil)
end

-- Per-item pledges: bob pots, carol leather on same multi-item entry.
do
  local sim = Sim.New(45)
  local files = { "Modules/WorkshopSync.lua" }
  local alice = sim:AddClient("Alice", { extraFiles = files })
  local bob = sim:AddClient("Bob", { extraFiles = files })
  local carol = sim:AddClient("Carol", { extraFiles = files })
  for _, c in ipairs({ alice, bob, carol }) do
    c.GR.db.privacy.shareWorkshop = true
    c.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
    c.GR:GetModule("WorkshopSync"):OnEnable()
  end
  local aSync = alice.GR:GetModule("WorkshopSync")
  local bSync = bob.GR:GetModule("WorkshopSync")
  local cSync = carol.GR:GetModule("WorkshopSync")
  local WL = alice.GR.WorkshopLogic
  local e = aSync:Publish({
    kind = "help",
    title = "raid mats",
    items = {
      { itemId = 118, targetQty = 20 },
      { itemId = 2318, targetQty = 10 },
    },
    deliveryMethod = "mail",
  })
  check("multi publish", e and e.targetQty == 30, e and e.targetQty)
  sim:Run(5)
  bSync:ProposePledge(e.id, 8, nil, 118)
  sim:Run(5)
  cSync:ProposePledge(e.id, 4, nil, 2318)
  sim:Run(5)
  local ae = aSync:GetBag().entries[e.id]
  local bobP, carolP = 0, 0
  if ae and ae.assignees then
    for k, a in pairs(ae.assignees) do
      local lk = tostring(k):lower()
      if lk:find("bob") then bobP = a.pledged end
      if lk:find("carol") then carolP = a.pledged end
    end
  end
  check("alice sees bob 8 on pots", bobP == 8, bobP)
  check("alice sees carol 4 on leather", carolP == 4, carolP)
  check("free pots 12", WL.FreePledgeSlots(ae, 118) == 12)
  check("free leather 6", WL.FreePledgeSlots(ae, 2318) == 6)
end

print(string.format("%d failures", fails))
if fails > 0 then os.exit(1) end
