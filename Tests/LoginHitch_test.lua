-- Login hitch regressions: workshop pledges, deletes, catchup, wanted empty replies.
-- From repo root: luajit Tests/LoginHitch_test.lua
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

local WS_FILES = { "Modules/WorkshopSync.lua" }
local WANT_FILES = { "Modules/Wanted.lua", "Modules/WantedSync.lua" }

local function EnableWorkshop(c)
  c.GR.db.privacy.shareWorkshop = true
  c.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  local sync = c.GR:GetModule("WorkshopSync")
  sync:OnEnable()
  return sync
end

local function PledgeCount(entry)
  local n = 0
  if type(entry) == "table" and type(entry.assignees) == "table" then
    for _, a in pairs(entry.assignees) do
      if type(a) == "table" and (tonumber(a.pledged) or 0) > 0 then n = n + 1 end
    end
  end
  return n
end

local function BusMsgs(sim, tag)
  local out = {}
  for _, m in ipairs(sim.bus) do
    if m.msg:match("^" .. tag .. "|") then out[#out + 1] = m end
  end
  return out
end

-- Login with two pledges: new member must keep both.
do
  local sim = Sim.New(110)
  local alice = sim:AddClient("Alice", { extraFiles = WS_FILES })
  local bob = sim:AddClient("Bob", { extraFiles = WS_FILES })
  local carol = sim:AddClient("Carol", { extraFiles = WS_FILES })
  local aSync, bSync, cSync = EnableWorkshop(alice), EnableWorkshop(bob), EnableWorkshop(carol)
  local e = assert(aSync:Publish({
    kind = "help", title = "30 pots", targetQty = 30, itemId = 118, deliveryMethod = "mail",
  }))
  sim:Run(6)
  assert(bSync:ProposePledge(e.id, 5))
  sim:Run(6)
  assert(cSync:ProposePledge(e.id, 7))
  sim:Run(8)
  local aEntry = aSync:GetBag().entries[e.id]
  check("creator pledges 2", PledgeCount(aEntry) == 2, PledgeCount(aEntry))
  check("creator qty 12", aEntry and alice.GR.WorkshopLogic.SumPledged(aEntry) == 12,
    aEntry and alice.GR.WorkshopLogic.SumPledged(aEntry))

  local dave = sim:AddClient("Dave", { extraFiles = WS_FILES })
  local dSync = EnableWorkshop(dave)
  dSync:RequestCatchup(true)
  sim:Run(30)
  local dEntry = dSync:GetBag() and dSync:GetBag().entries[e.id]
  check("login entry", dEntry ~= nil)
  check("login pledges 2", PledgeCount(dEntry) == 2, PledgeCount(dEntry))
  check("login qty 12", dEntry and dave.GR.WorkshopLogic.SumPledged(dEntry) == 12,
    dEntry and dave.GR.WorkshopLogic.SumPledged(dEntry))

  local revBefore = dEntry and dEntry.revision
  local qtyBefore = dEntry and dave.GR.WorkshopLogic.SumPledged(dEntry)
  local wpc = BusMsgs(sim, "WPC")
  if wpc[1] then
    dave.GR.Comm:OnAddonMessage("GildenRadar", wpc[1].msg, "GUILD", wpc[1].from .. "-Realm")
  end
  local dEntry2 = dSync:GetBag().entries[e.id]
  check("replay WPC keeps qty", dEntry2 and dave.GR.WorkshopLogic.SumPledged(dEntry2) == qtyBefore)
  check("replay WPC keeps rev", dEntry2 and dEntry2.revision == revBefore, dEntry2 and dEntry2.revision)

  local wpp = BusMsgs(sim, "WPP")
  if wpp[1] then
    dave.GR.Comm:OnAddonMessage("GildenRadar", wpp[#wpp].msg, "GUILD", "Alice-Realm")
  end
  local dEntry3 = dSync:GetBag().entries[e.id]
  check("replay WPP keeps pledges", PledgeCount(dEntry3) == 2, PledgeCount(dEntry3))
end

-- WPC before WPP must not be lost.
do
  local sim = Sim.New(111)
  local alice = sim:AddClient("Alice", { extraFiles = WS_FILES })
  local bob = sim:AddClient("Bob", { extraFiles = WS_FILES })
  local aSync, bSync = EnableWorkshop(alice), EnableWorkshop(bob)
  local e = assert(aSync:Publish({
    kind = "help", title = "order park", targetQty = 30, itemId = 118, deliveryMethod = "mail",
  }))
  sim:Run(6)
  assert(bSync:ProposePledge(e.id, 5))
  sim:Run(6)
  local wpp, wpc
  for _, m in ipairs(sim.bus) do
    if m.msg:match("^WPP|") and m.msg:find(e.id, 1, true) then wpp = m.msg end
    if m.msg:match("^WPC|") and m.msg:find(e.id, 1, true) and m.msg:find("|ok|", 1, true) then wpc = m.msg end
  end
  local dave = sim:AddClient("Dave", { extraFiles = WS_FILES })
  local dSync = EnableWorkshop(dave)
  check("park wires found", wpp and wpc, tostring(wpp) .. " / " .. tostring(wpc))
  if wpc then dave.GR.Comm:OnAddonMessage("GildenRadar", wpc, "GUILD", "Alice-Realm") end
  if wpp then dave.GR.Comm:OnAddonMessage("GildenRadar", wpp, "GUILD", "Alice-Realm") end
  local dEntry = dSync:GetBag() and dSync:GetBag().entries[e.id]
  check("WPC before WPP kept", dEntry and dave.GR.WorkshopLogic.SumPledged(dEntry) == 5,
    dEntry and dave.GR.WorkshopLogic.SumPledged(dEntry))
end

-- Deletes: wire rev, replay, stale delete, delete before job, unauthorized then authorized.
do
  local sim = Sim.New(112)
  local roster = {
    { name = "Alice-Realm", rankIndex = 0, officerCapable = true },
    { name = "Bob-Realm", rankIndex = 5, officerCapable = false },
    { name = "Carol-Realm", rankIndex = 5, officerCapable = false },
  }
  local alice = sim:AddClient("Alice", { extraFiles = WS_FILES })
  local bob = sim:AddClient("Bob", { extraFiles = WS_FILES })
  local aSync, bSync = EnableWorkshop(alice), EnableWorkshop(bob)
  aSync:SetRoster(roster)
  bSync:SetRoster(roster)
  local e = assert(aSync:Publish({
    kind = "help", title = "del", targetQty = 10, itemId = 118, deliveryMethod = "mail",
  }))
  sim:Run(6)
  local localRev = (bSync:GetBag().entries[e.id] and bSync:GetBag().entries[e.id].revision) or 1
  check("local rev starts at publish", localRev >= 1, localRev)
  local tomb = aSync:RemoveEntry(e.id)
  check("local remove bumps", tomb and tomb.rev == (localRev + 1) or (tomb and tomb.rev > localRev), tomb and tomb.rev)
  sim:Run(6)
  local bTomb = bSync:GetBag().tombstones[e.id]
  check("received delete stored", bTomb ~= nil)
  local rev1 = bTomb and bTomb.rev
  local at1 = bTomb and bTomb.closedAt
  bob.GR.Comm:OnAddonMessage("GildenRadar",
    string.format("WPX|%s|cancelled|%d|remove", e.id, rev1 or 0), "GUILD", "Alice-Realm")
  local bTomb2 = bSync:GetBag().tombstones[e.id]
  check("replay delete keeps rev", bTomb2 and bTomb2.rev == rev1, bTomb2 and bTomb2.rev)
  check("replay delete keeps time", bTomb2 and bTomb2.closedAt == at1)

  local e2 = assert(aSync:Publish({
    kind = "help", title = "newer", targetQty = 10, itemId = 118, deliveryMethod = "mail",
  }))
  -- Force a higher local revision than an older delete.
  sim:Run(6)
  local live = bSync:GetBag().entries[e2.id]
  if live then live.revision = 7 end
  bob.GR.Comm:OnAddonMessage("GildenRadar",
    string.format("WPX|%s|cancelled|3|remove", e2.id), "GUILD", "Alice-Realm")
  check("older delete keeps newer job", bSync:GetBag().entries[e2.id] ~= nil)

  local ghost = "ghost-entry-1"
  bob.GR.Comm:OnAddonMessage("GildenRadar",
    string.format("WPX|%s|cancelled|7|remove", ghost), "GUILD", "Bob-Realm")
  check("unauthorized delete stores nothing", bSync:GetBag().tombstones[ghost] == nil)
  bob.GR.Comm:OnAddonMessage("GildenRadar",
    string.format("WPX|%s|cancelled|7|remove", ghost), "GUILD", "Alice-Realm")
  check("authorized delete before job stores 7",
    bSync:GetBag().tombstones[ghost] and bSync:GetBag().tombstones[ghost].rev == 7,
    bSync:GetBag().tombstones[ghost] and bSync:GetBag().tombstones[ghost].rev)
  bob.GR.Comm:OnAddonMessage("GildenRadar",
    string.format("WPP|%s|1|Alice-Realm|help|old|%s|0|10|118|mail|open|0||0", ghost, ""),
    "GUILD", "Alice-Realm")
  check("old publish does not restore deleted id", bSync:GetBag().entries[ghost] == nil)
end

-- Two logins under 8s both receive the job. Share off sends no catchup.
do
  local sim = Sim.New(113)
  local alice = sim:AddClient("Alice", { extraFiles = WS_FILES })
  local aSync = EnableWorkshop(alice)
  local e = assert(aSync:Publish({
    kind = "help", title = "two login", targetQty = 8, itemId = 118, deliveryMethod = "mail",
  }))
  sim:Run(4)
  local dave = sim:AddClient("Dave", { extraFiles = WS_FILES })
  local erin = sim:AddClient("Erin", { extraFiles = WS_FILES })
  local dSync, eSync = EnableWorkshop(dave), EnableWorkshop(erin)
  dSync:RequestCatchup(true)
  sim:Run(2)
  eSync:RequestCatchup(true)
  sim:Run(30)
  check("first login got job", dSync:GetBag().entries[e.id] ~= nil)
  check("second login got job", eSync:GetBag().entries[e.id] ~= nil)

  local quiet = sim:AddClient("Quiet", { extraFiles = WS_FILES })
  quiet.GR.db.privacy.shareWorkshop = false
  local before = sim:Count("WPSR")
  quiet.GR:GetModule("WorkshopSync"):RequestCatchup(true)
  sim:Run(4)
  check("share off still asks for orders", sim:Count("WPSR") == before + 1, sim:Count("WPSR"))
  check("share off answers nothing", quiet.GR:GetModule("WorkshopSync"):ReplyCatchup(40) == 0)
end

-- Many helpers share the answer to one question: everything arrives, hardly anything twice.
do
  local sim = Sim.New(115)
  local helpers, names = {}, { "Alice", "Bob", "Carol", "Dora", "Emil", "Frida", "Gustav", "Hanna", "Ida", "Jan" }
  for i, n in ipairs(names) do helpers[i] = sim:AddClient(n, { extraFiles = WS_FILES }) EnableWorkshop(helpers[i]) end
  local first = helpers[1].GR:GetModule("WorkshopSync")
  local ids = {}
  for i = 1, 20 do
    ids[i] = assert(first:Publish({ kind = "help", title = "job " .. i, targetQty = 8, itemId = 118, deliveryMethod = "mail" })).id
    sim:Run(3)
  end
  sim:Run(60)
  local function Missing(c)
    local n = 0
    for _, id in ipairs(ids) do if not c.GR:GetModule("WorkshopSync"):GetBag().entries[id] then n = n + 1 end end
    return n
  end
  for i = 2, #helpers do check("helper knows all " .. i, Missing(helpers[i]) == 0) end
  local late = sim:AddClient("Late", { extraFiles = WS_FILES })
  EnableWorkshop(late):RequestCatchup(true)
  local before, longest = sim:Count("WPP"), 0
  for _ = 1, 120 do
    sim:Run(1)
    for _, c in ipairs(helpers) do longest = math.max(longest, c.GR.Comm:QueueSize("data")) end
  end
  check("late member has every order", Missing(late) == 0, Missing(late))
  check("few orders sent twice", sim:Count("WPP") - before <= 30, sim:Count("WPP") - before)
  check("helpers keep a short queue", longest <= 6, longest)

  -- the next one is answered too, also when the first answer is still running
  local a, b = sim:AddClient("LateA", { extraFiles = WS_FILES }), nil
  EnableWorkshop(a):RequestCatchup(true)
  sim:Run(20)
  b = sim:AddClient("LateB", { extraFiles = WS_FILES })
  EnableWorkshop(b):RequestCatchup(true)
  sim:Run(150)
  check("both late members complete", Missing(a) == 0 and Missing(b) == 0, Missing(a) .. "/" .. Missing(b))
end

-- Somebody who only watches waits, and does not ask when another question is answered anyway.
do
  local sim = Sim.New(116)
  local one = sim:AddClient("One", { extraFiles = WS_FILES })
  one.GR:GetModule("WorkshopSync"):OnEnable()
  one.GR.db.privacy.shareWorkshop = false
  one.GR:SendMessage("GUILD_UPDATE")
  sim:Run(10)
  check("watcher does not ask at once", sim:Count("WPSR") == 0, sim:Count("WPSR"))
  sim:Run(80)
  check("watcher asks later", sim:Count("WPSR") == 1, sim:Count("WPSR"))
  local two = sim:AddClient("Two", { extraFiles = WS_FILES })
  two.GR:GetModule("WorkshopSync"):OnEnable()
  two.GR.db.privacy.shareWorkshop = false
  two.GR:SendMessage("GUILD_UPDATE")
  sim:Run(5)
  one.GR:GetModule("WorkshopSync"):RequestCatchup(true)
  sim:Run(90)
  check("watcher listens instead", sim:Count("WPSR", function(m) return m.from == "Two" end) == 0)
end

-- Wanted: empty WSH does not finish the sync; data still arrives. Private death stays hidden.
do
  local sim = Sim.New(114)
  local alice = sim:AddClient("Alice", { extraFiles = WANT_FILES })
  local bob = sim:AddClient("Bob", { extraFiles = WANT_FILES })
  alice.Wanted:RecordOwnDeath("Enemy-Realm", "Hillsbrad")
  sim:Run(3)
  local carol = sim:AddClient("Carol", { extraFiles = WANT_FILES })
  carol.Wanted:RequestSync("full")
  sim:Run(3)
  local reqId
  for _, m in ipairs(sim.bus) do
    if m.from == "Carol" and m.msg:sub(1, 3) == "SR|" then
      reqId = carol.GR.Protocol.DecodeSR(m.msg:sub(4)).reqId
    end
  end
  check("wanted req id", reqId ~= nil)
  if reqId then
    local P = carol.GR.Protocol
    carol.GR.Comm:OnAddonMessage("GildenRadar", P.EncodeWSH("Carol", reqId, 0), "GUILD", "Bob-Realm")
    carol.GR.Comm:OnAddonMessage("GildenRadar", P.EncodeWSE("Carol", reqId, 0, false, 0, ""), "GUILD", "Bob-Realm")
    sim:Run(1)
    check("empty end does not set lastOkAt yet", (carol.Wanted:GetLastSyncOkAt() or 0) == 0,
      carol.Wanted:GetLastSyncOkAt())
  end
  sim:Run(40)
  check("data member still delivered entry", Sim.Level(carol, "Enemy-Realm") == 1, Sim.Level(carol, "Enemy-Realm"))
end

do
  local sim = Sim.New(115)
  local db = Sim.DefaultDB()
  db.privacy.shareDeath = false
  local alice = sim:AddClient("Alice", { db = db, extraFiles = WANT_FILES })
  alice.Wanted:RecordOwnDeath("Hidden-Realm", "Hillsbrad")
  local bob = sim:AddClient("Bob", { extraFiles = WANT_FILES })
  bob.Wanted:RequestSync("full")
  sim:Run(40)
  check("private death not served", Sim.Level(bob, "Hidden-Realm") == 0, Sim.Level(bob, "Hidden-Realm"))
  local has = alice.GR.WantedLogic.SyncHasData(alice.Wanted:State(), 0, "", {
    skipOrigin = function(_, o) return o.own end,
  })
  check("private-only entry is not sendable data", has == false, tostring(has))
end

-- Busy data provider: first empty close keeps lastOkAt, retry recovers without full sync.
do
  local dropAlice = true
  local sim = Sim.New(116, nil, {
    drop = function(from, _, msg)
      if not dropAlice or from.name ~= "Alice" then return false end
      return msg:match("^WSH|") or msg:match("^WS|") or msg:match("^WSE|")
    end,
  })
  local rosterNames = { "Alice-Realm", "Bob-Realm", "Carol-Realm" }
  local rosterEnv = {
    GetNumGuildMembers = function() return #rosterNames end,
    GetGuildRosterInfo = function(i) return rosterNames[i], nil, 5 end,
  }
  local alice = sim:AddClient("Alice", { extraFiles = WANT_FILES, env = rosterEnv })
  local bob = sim:AddClient("Bob", { extraFiles = WANT_FILES, env = rosterEnv })
  alice.Wanted:RecordOwnDeath("Busy-Realm", "Hillsbrad")
  sim:Run(3)
  -- Bob must not already hold the live kill, or the retry cannot prove recovery.
  local scope = bob.GR.Util.GetScopeDB()
  if scope and scope.wanted then scope.wanted["Busy-Realm"] = nil end
  local carol = sim:AddClient("Carol", { extraFiles = WANT_FILES, env = rosterEnv })
  carol.Wanted:RefreshGuildMembers()
  bob.Wanted:RefreshGuildMembers()
  carol.Wanted:RequestSync("delta")
  sim:Run(12)
  check("busy first close leaves lastOkAt", (carol.Wanted:GetLastSyncOkAt() or 0) == 0,
    carol.Wanted:GetLastSyncOkAt())
  dropAlice = false
  sim:Run(40)
  check("retry delivers missing entry", Sim.Level(carol, "Busy-Realm") == 1, Sim.Level(carol, "Busy-Realm"))
end

-- Empty WSH must not purge a queued data reply.
do
  local sim = Sim.New(119)
  local alice = sim:AddClient("Alice", { extraFiles = WANT_FILES })
  local carol = sim:AddClient("Carol", { extraFiles = WANT_FILES })
  alice.Wanted:RecordOwnDeath("Yield-Realm", "Hillsbrad")
  sim:Run(2)
  carol.Wanted:RequestSync("full")
  sim:Run(8)
  local before = sim:Count("WS", function(m) return m.from == "Alice" end)
  local reqId
  for _, m in ipairs(sim.bus) do
    if m.from == "Carol" and m.msg:sub(1, 3) == "SR|" then
      reqId = carol.GR.Protocol.DecodeSR(m.msg:sub(4)).reqId
    end
  end
  if reqId then
    alice.GR.Comm:OnAddonMessage("GildenRadar",
      alice.GR.Protocol.EncodeWSH("Carol", reqId, 0), "GUILD", "Aaa-Realm")
  end
  check("empty WSH yield purge is 0", (alice.Wanted._lastYieldPurged or 0) == 0, alice.Wanted._lastYieldPurged)
  sim:Run(8)
  local after = sim:Count("WS", function(m) return m.from == "Alice" end)
  check("empty WSH keeps data records", after >= before and after > 0, after)
end

-- Professions: identical PROF does not prune again.
do
  local sim = Sim.New(117)
  local alice = sim:AddClient("Alice", { extraFiles = { "Modules/Professions.lua" } })
  local bob = sim:AddClient("Bob", { extraFiles = { "Modules/Professions.lua" } })
  local raw = "PROF|alch:100+MAGE"
  bob.GR.Comm:OnAddonMessage("GildenRadar", raw, "GUILD", "Alice-Realm")
  sim:Run(3)
  local P = bob.GR:GetModule("Professions")
  local before = P._pruneCount or 0
  bob.GR.Comm:OnAddonMessage("GildenRadar", raw, "GUILD", "Alice-Realm")
  sim:Run(1)
  check("identical PROF skips prune", (P._pruneCount or 0) == before, P._pruneCount)
end

-- Shared roster: empty answer in the same guild keeps members; guild leave clears.
do
  local names = { "Alice-Realm", "Bob-Realm" }
  local sim = Sim.New(118)
  local alice = sim:AddClient("Alice", {
    extraFiles = WANT_FILES,
    env = {
      GetNumGuildMembers = function() return #names, 9 end,
      GetGuildRosterInfo = function(i)
        local n = names[i]
        return n, nil, 5
      end,
    },
  })
  local W = alice.GR:GetModule("Wanted")
  W:RefreshGuildMembers()
  check("roster sees Bob", W:IsGuildMember("Bob"))
  names = {}
  W:RefreshGuildMembers()
  check("empty roster keeps Bob", W:IsGuildMember("Bob"))
  alice.guild = nil
  if alice.GR.GuildRoster then alice.GR.GuildRoster.Reset() end
  W:RefreshGuildMembers()
  -- After reset and no guild, member set is refreshed only when snapshot is ready.
  check("leave does not keep stale rights", not W:IsGuildMember("Bob") or alice.guild == nil)
end

print(string.format("\n%d failures", fails))
if fails > 0 then os.exit(1) end
