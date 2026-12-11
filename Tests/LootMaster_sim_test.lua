-- Loot master end to end in the simulator: roll start over the RAID addon
-- channel, roll parsing from system chat, tie re-roll, award, equipped item via
-- addon message, trade tracking and the export string.
-- From repo root: luajit Tests/LootMaster_sim_test.lua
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

local ROSTER = {
  { "Grubb", 2 },  -- raid leader, loot master
  { "Mira", 0 },
  { "Tok", 0 },
  { "Jorn", 1 },
}
local HELM = 18870
local HELM_LINK = "|cffa335ee|Hitem:18870::::::::60:::::|h[Helm der Lavawut]|h|r"
local WORN = { Mira = 16866 }

local sim = Sim.New(7)
local clients = {}

local function RaidEnv(name)
  local c = {}
  c.chat, c.rolled, c.trade = {}, 0, {}
  c.env = {
    IsInRaid = function() return true end,
    GetNumGroupMembers = function() return #ROSTER end,
    GetRaidRosterInfo = function(i)
      local r = ROSTER[i]
      if r then return r[1], r[2], 1, 60, "", "", "", true, false, "", r[3] end
    end,
    UnitIsGroupLeader = function(unit) return unit == "player" and name == "Grubb" end,
    UnitIsGroupAssistant = function() return false end,
    GetInstanceInfo = function() return "Geschmolzener Kern" end,
    RANDOM_ROLL_RESULT = "%s rolls %d (%d-%d)",
    ERR_TRADE_COMPLETE = "Trade complete.",
    RandomRoll = function() c.rolled = c.rolled + 1 end,
    GetInventoryItemID = function(unit, slot)
      if unit == "player" and slot == 1 then return WORN[name] end
    end,
    GetInventoryItemLink = function() return nil end,
    IsMasterLooter = function() return false end,
    GetNumLootItems = function() return 0 end,
    GetTradePlayerItemLink = function(i) return c.trade[i] end,
    UISpecialFrames = {},
    tinsert = table.insert,
    C_Item = {
      GetItemInfo = function(id) if id == HELM then return "Helm der Lavawut", HELM_LINK, 4 end end,
      GetItemNameByID = function(id) if id == 16866 then return "Helm des Wildherzens" end end,
      GetItemInfoInstant = function(id) return id, "Armor", "Plate", "INVTYPE_HEAD" end,
      GetItemIconByID = function() return 1 end,
      GetItemQualityByID = function() return 4 end,
    },
    C_Container = {
      GetContainerNumSlots = function() return 0 end,
    },
  }
  return c
end

for _, r in ipairs(ROSTER) do
  local x = RaidEnv(r[1])
  local c = sim:AddClient(r[1], { env = x.env, extraFiles = { "Modules/LootMaster.lua" } })
  c.chat, c.trade = x.chat, x.trade
  c.x = x
  c.env.C_ChatInfo.SendChatMessage = function(msg, channel, _, target)
    c.chat[#c.chat + 1] = channel .. ":" .. msg .. (target and ("@" .. target) or "")
  end
  c.LM = c.GR:GetModule("LootMaster")
  clients[r[1]] = c
end

local grubb, mira, tok, jorn = clients.Grubb, clients.Mira, clients.Tok, clients.Jorn
local LL = grubb.GR.LootLogic

check("leader is loot master", grubb.LM:IsMaster() and not mira.LM:IsMaster())
check("no countdown by default", not grubb.GR.db.loot.useCountdown)
grubb.LM:Slash("countdown 500")
check("countdown clamped and on", grubb.GR.db.loot.countdown == 120 and grubb.GR.db.loot.useCountdown == true)
grubb.LM:Slash("countdown 20")
check("countdown set", grubb.GR.db.loot.countdown == 20)

-- Raiders hear the roll start on the RAID channel.
local seen = {}
for _, c in pairs(clients) do
  c.GR:RegisterMessage("LOOT_WIRE", function(_, tag, sender, data)
    seen[#seen + 1] = { to = c.name, tag = tag, sender = sender, data = data }
  end)
end

local ev = grubb.LM:StartEvening()
check("evening started", ev and ev.master == "Grubb" and ev.instance == "Geschmolzener Kern")
grubb.LM._test.OnEncounterEnd(663, "Lucifron", 0, 40, 1)
check("boss recorded", #ev.bosses == 1 and ev.bosses[1].encounterId == 663)
grubb.LM._test.OnEncounterEnd(664, "Wipe", 0, 40, 0)
check("failed encounter ignored", #ev.bosses == 1)

-- Group loot: every roll line carries the item link and often no looter name.
-- None of them may add the item again (seen live: one drop became 23 entries).
for _, m in ipairs({
  "Mira has selected Greed for: " .. HELM_LINK,
  "You have selected Need for: " .. HELM_LINK,
  "Greed Roll - 87 for " .. HELM_LINK .. " by Mira",
  "Mira receives loot: " .. HELM_LINK .. ".",
}) do
  grubb.LM._test.OnChatLoot(m, "")
end
check("group loot roll lines add nothing", #ev.entries == 0, #ev.entries)

grubb.LM._test.OnChatLoot("You receive loot: " .. HELM_LINK .. ".", "Grubb")
check("own loot added", #ev.entries == 1 and ev.entries[1].itemId == HELM and ev.entries[1].encounterId == 663)
mira.LM._test.OnChatLoot("You receive loot: " .. HELM_LINK .. ".", "Mira")
local e = ev.entries[1]

grubb.LM:StartRoll(e)
check("roll warning sent", grubb.chat[#grubb.chat]:match("^RAID_WARNING:Roll for") ~= nil, grubb.chat[#grubb.chat])
sim:Run(1)
local lms = 0
for _, s in ipairs(seen) do if s.tag == "LMS" then lms = lms + 1 end end
check("LMS reached the three raiders", lms == 3, lms)

-- Raiders click Roll: equipped item goes back to the master (L field 5).
mira.GR.Comm:SendRaid(mira.GR.Protocol.EncodeLMR(e.id, 16866))
sim:Run(1)
check("equipped item stored for Mira", LL.EquippedFor(e, "Mira") == 16866)

local function Roll(who, n)
  grubb.LM._test.OnSystemMessage(string.format("%s rolls %d (1-100)", who, n))
end
Roll("Mira", 87)
Roll("Tok", 42)
Roll("Jorn", 87)
Roll("Mira", 99)          -- second roll ignored
Roll("Stranger", 100)     -- not in raid
grubb.LM._test.OnSystemMessage("Tok rolls 50 (1-50)")
check("three valid rolls", #e.rolls == 3, #e.rolls)

sim:Run(25)
check("tie triggers re-roll", e.state == "rolling" and e.round == 2 and #e.eligible == 2)
local function ChatCount(c, needle)
  local n = 0
  for _, m in ipairs(c.chat) do if m:find(needle, 1, true) then n = n + 1 end end
  return n
end
check("countdown ticks at 10 and 5 s", ChatCount(grubb, "10 seconds left") == 1 and ChatCount(grubb, "5 seconds left") == 1)
check("roll closed announced", ChatCount(grubb, "is closed") == 1)
local lme = 0
for _, s in ipairs(seen) do if s.tag == "LME" then lme = lme + 1 end end
check("roll end broadcast", lme == 3, lme)
local reroll = false
for _, m in ipairs(grubb.chat) do if m:find("Tie for", 1, true) then reroll = true end end
check("re-roll announced", reroll)
Roll("Tok", 100)          -- not eligible
Roll("Mira", 95)
Roll("Jorn", 12)
sim:Run(25)
check("winner awaits confirmation", e.state == "confirm" and e.candidate.player == "Mira" and e.candidate.roll == 95)

grubb.LM:Award(e, e.candidate.player, "roll", e.candidate.roll)
check("awarded with previous item", e.state == "awarded" and LL.LastAward(e).prevId == 16866
  and LL.LastAward(e).prevName == "Helm des Wildherzens")
check("winner announced", grubb.chat[#grubb.chat] == "RAID:" .. HELM_LINK .. " goes to Mira (roll 95).", grubb.chat[#grubb.chat])
sim:Run(1)
local lmw = 0
for _, s in ipairs(seen) do if s.tag == "LMW" and s.data.winner == "Mira" then lmw = lmw + 1 end end
check("LMW broadcast", lmw == 3, lmw)

-- Trade without the addon buttons: snapshot + "Trade complete."
grubb.env.UnitName = function(unit)
  if unit == "NPC" then return "Mira" end
  if unit == "player" then return "Grubb" end
end
grubb.LM._test.OnTradeShow()
grubb.trade[1] = HELM_LINK
grubb.LM._test.SnapshotTrade()
grubb.LM._test.OnInfoMessage(0, "Trade complete.")
check("trade delivered the award", e.state == "delivered" and e.deliveries[1].via == "trade" and e.deliveries[1].to == "Mira")

-- A second item handed to someone without an award: W trade + D trade.
grubb.LM._test.OnChatLoot("You receive loot: |cffa335ee|Hitem:16800::::::::60:::::|h[Arkanistenstiefel]|h|r.", "Grubb")
local e2 = ev.entries[2]
grubb.env.UnitName = function(unit) if unit == "NPC" then return "Tok-Realm" end end
grubb.LM._test.OnTradeShow()
grubb.trade[1] = "|cffa335ee|Hitem:16800::::::::60:::::|h[Arkanistenstiefel]|h|r"
grubb.LM._test.SnapshotTrade()
grubb.LM._test.OnInfoMessage(0, "Trade complete.")
check("untracked trade recorded", e2.state == "delivered" and LL.LastAward(e2).kind == "trade"
  and LL.LastAward(e2).winner == "Tok", LL.LastAward(e2) and LL.LastAward(e2).winner)

-- Non-master cannot award, and wire from the guild channel is ignored.
mira.LM:Award(e2, "Mira", "manual")
check("raider cannot award", LL.LastAward(e2).winner == "Tok")
local before = #seen
mira.GR.Comm:OnAddonMessage("GildenRadar", grubb.GR.Protocol.EncodeLMW("Grubb", 1, e.id, "Tok", "manual", 0), "GUILD", "Grubb-Realm")
check("loot tag on guild channel ignored", #seen == before)
local wanted = 0
mira.GR:RegisterMessage("WANTED_V2", function() wanted = wanted + 1 end)
mira.GR.Comm:OnAddonMessage("GildenRadar", "WK|Evil|Grubb|1|1|1|Zone", "RAID", "Grubb-Realm")
check("guild tag on raid channel ignored", wanted == 0)

-- Leader names another loot master.
grubb.LM:SetMaster("Jorn")
sim:Run(1)
check("Jorn is loot master on all clients", jorn.LM:IsMaster() and not grubb.LM:IsMaster()
  and mira.LM:MasterName() == "Jorn")
mira.GR.Comm:OnAddonMessage("GildenRadar", grubb.GR.Protocol.EncodeLMA("Tok", 1, "Mira", 1), "RAID", "Tok-Realm")
check("LMA from non-leader ignored", mira.LM:MasterName() == "Jorn")
mira.GR.Comm:OnAddonMessage("GildenRadar", grubb.GR.Protocol.EncodeLMA("Grubb", 9e8, "Tok", 1), "RAID", "Tok-Realm")
check("LMA naming the leader as sender but sent by someone else ignored", mira.LM:MasterName() == "Jorn")
grubb.LM:SetMaster("")
sim:Run(1)
check("back to leader", grubb.LM:IsMaster())

-- Sender verification on every client.
do
  local P = grubb.GR.Protocol
  local function Wire(c, msg, from)
    c.GR.Comm:OnAddonMessage("GildenRadar", msg, "RAID", from)
  end
  local function Count(tag)
    local n = 0
    for _, x in ipairs(seen) do if x.tag == tag and x.to == "Mira" then n = n + 1 end end
    return n
  end
  -- Raider (not the authority) starts a roll: popup must not open on Mira.
  Wire(mira, P.EncodeLMS("Tok", 5, "fake-1", 18870, 2000000000, 20), "Tok-Realm")
  local obs = mira.LM._test.Dropped()
  check("roll start from non-authority dropped", (obs.not_authority or 0) >= 1)
  Wire(mira, P.EncodeLMS("Jorn", 5, "fake-2", 18870, 2000000000, 20), "Tok-Realm")
  check("roll start with someone else's name dropped", (obs.spoofed or 0) >= 1)
  Wire(mira, P.EncodeLMS("Outsider", 5, "fake-3", 18870, 2000000000, 20), "Outsider-Realm")
  check("message from outside the raid dropped", (obs.not_raider or 0) >= 1)
  -- Real authority message, then the same sequence number again.
  local seq = grubb.LM._test.NextSeq()
  Wire(mira, P.EncodeLMW("Grubb", seq, e.id, "Mira", "manual", 0), "Grubb-Realm")
  local replays = obs.replay or 0
  Wire(mira, P.EncodeLMW("Grubb", seq, e.id, "Mira", "manual", 0), "Grubb-Realm")
  check("replayed award dropped", (obs.replay or 0) == replays + 1)
  Wire(mira, P.EncodeLMW("Grubb", seq - 100, e.id, "Mira", "manual", 0), "Grubb-Realm")
  check("old sequence number dropped", (obs.replay or 0) == replays + 2)
  local before = #seen
  Wire(mira, "LMX|Jorn|1|whatever", "Jorn-Realm")
  Wire(mira, "LMW|Jorn|7|" .. e.id .. "|Mi||ra|manual|0", "Jorn-Realm")
  Wire(mira, "LMW|Jorn|7|" .. string.rep("x", 1100) .. "|Mira|manual|0", "Jorn-Realm")
  check("unknown type, pipe escape and oversized message dropped", #seen == before)
  -- Secret sender name: dropped before anything else.
  mira.env.issecretvalue = function(v) return v == "Grubb-Realm" end
  Wire(mira, P.EncodeLMW("Grubb", grubb.LM._test.NextSeq(), e.id, "Mira", "manual", 0), "Grubb-Realm")
  check("secret sender dropped", #seen == before)
  mira.env.issecretvalue = nil
end

-- Equipped-item replies: any raider, but only for the entry rolling right now.
do
  local P = grubb.GR.Protocol
  local roll = grubb.LM._test.ActiveEvening()
  local x = grubb.LM._test.OnChatLoot("You receive loot: |cffa335ee|Hitem:16801::::::::60:::::|h[Handschuhe]|h|r.", "Grubb")
  local ev2 = grubb.LM._test.ActiveEvening()
  local e3 = ev2.entries[#ev2.entries]
  grubb.GR.Comm:OnAddonMessage("GildenRadar", P.EncodeLMR(e3.id, 111), "RAID", "Tok-Realm")
  check("equipped item for an entry that is not rolling dropped", LL.EquippedFor(e3, "Tok") == nil)
  grubb.LM:StartRoll(e3)
  grubb.GR.Comm:OnAddonMessage("GildenRadar", P.EncodeLMR(e3.id, 111), "RAID", "Tok-Realm")
  check("equipped item for the rolling entry accepted", LL.EquippedFor(e3, "Tok") == 111)
  grubb.GR.Comm:OnAddonMessage("GildenRadar", P.EncodeLMR(e3.id, 222), "RAID", "Outsider-Realm")
  check("equipped item from outside the raid dropped", LL.EquippedFor(e3, "Outsider") == nil)
  sim:Run(25)

  -- Trade time read from the bag item tooltip: warn 15 minutes before the end.
  grubb.LM:Award(e3, "Tok", "manual")
  grubb.env.BIND_TRADE_TIME_REMAINING = "You may trade this item with players that were also eligible to loot this item for the next %s."
  grubb.env.C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end,
    GetContainerItemID = function(bag, slot) if bag == 0 and slot == 1 then return 16801 end end,
    GetContainerItemInfo = function() return { isLocked = false } end,
  }
  grubb.env.C_TooltipInfo = {
    GetBagItem = function() return { lines = {
      { leftText = "Handschuhe" },
      { leftText = "You may trade this item with players that were also eligible to loot this item for the next 10 min." },
    } } end,
  }
  local printed = #grubb.prints
  sim:Run(61)
  local warned = false
  for i = printed + 1, #grubb.prints do
    if grubb.prints[i]:find("10 more minutes", 1, true) then warned = true end
  end
  check("trade warning from the tooltip time", warned)

  -- Tok opens the trade himself: the item he is owed goes in, nothing is accepted.
  for i = 1, 7 do grubb.trade[i] = nil end
  local picked, clicked, accepted = {}, {}, 0
  grubb.env.C_Container.PickupContainerItem = function(bag, slot) picked[#picked + 1] = bag .. ":" .. slot end
  grubb.env.ClickTradeButton = function(i) clicked[#clicked + 1] = i end
  grubb.env.AcceptTrade = function() accepted = accepted + 1 end
  grubb.env.UnitName = function(unit) if unit == "NPC" then return "Tok" end end
  grubb.LM._test.OnTradeShow()
  check("owed item put into the trade", #picked == 1 and picked[1] == "0:1" and clicked[1] == 1, #picked)
  check("trade never accepted automatically", accepted == 0)
  -- Someone who is owed nothing: trade stays empty.
  picked, clicked = {}, {}
  grubb.env.UnitName = function(unit) if unit == "NPC" then return "Mira" end end
  grubb.LM._test.OnTradeShow()
  check("nothing put in for a player owed nothing", #picked == 0)

  -- "Give now" while the winner is out of trade range: whisper, rate-limited.
  local trades = 0
  grubb.env.InitiateTrade = function() trades = trades + 1 end
  grubb.env.CheckInteractDistance = function() return false end
  local function Whispers()
    local n = 0
    for _, m in ipairs(grubb.chat) do if m:find("^WHISPER:") then n = n + 1 end end
    return n
  end
  grubb.LM:GiveNow(e3)
  check("out of range: winner whispered instead of a trade", Whispers() == 1 and trades == 0
    and grubb.chat[#grubb.chat]:find("Handschuhe", 1, true) ~= nil, grubb.chat[#grubb.chat])
  grubb.LM:GiveNow(e3)
  check("whisper is rate-limited", Whispers() == 1)
  sim:Run(31)
  grubb.LM:GiveNow(e3)
  check("whisper again after the pause", Whispers() == 2)
  grubb.env.CheckInteractDistance = function() return true end
  grubb.LM:GiveNow(e3)
  check("in range: trade opens", trades == 1)
end

-- Own sequence number survives /reload and keeps rising.
do
  local before = grubb.GR.db.loot.seq
  check("sequence number stored", type(before) == "number" and before > 0)
end

-- Window access: only the authority (raid leader / appointed / master looter).
local function LastPrint(c) return c.prints[#c.prints] or "" end
check("raider cannot open the window", mira.LM:Toggle() == false
  and LastPrint(mira):find("only for the raid lead, the loot master and officers", 1, true) ~= nil)
check("leader may open the window", grubb.LM:Toggle() == true)
grubb.LM:Toggle()
grubb.LM:SetMaster("Jorn")
sim:Run(1)
check("appointed loot master may open the window", jorn.LM:Toggle() == true)
check("leader loses the window while someone else is appointed", grubb.LM:Toggle() == false)
jorn.LM:Toggle()
grubb.LM:SetMaster("")
sim:Run(1)

-- Master loot: the game's master looter counts too.
ROSTER[3][3] = true
for _, c in pairs(clients) do
  c.env.C_PartyInfo = { GetLootMethod = function() return 2 end }
  c.env.Enum = c.env.Enum or {}
  c.env.Enum.LootMethod = { Masterlooter = 2 }
end
check("master looter is an authority", tok.LM:IsMaster() and grubb.LM:IsMaster() and not mira.LM:IsMaster())
for _, c in pairs(clients) do c.env.C_PartyInfo.GetLootMethod = function() return 0 end end
check("master looter flag ignored without master loot", not tok.LM:IsMaster())
ROSTER[3][3] = nil

-- End and export
grubb.LM:EndEvening()
local str = grubb.GR.LootExport.Build(ev, { exportedAt = ev.ending, version = "t" })
local payload = grubb.GR.LootExport.Open(str)
check("export opens", payload ~= nil)
check("export has re-roll lines", select(2, payload:gsub("\nL|", "")) == 5)
check("export W roll with prev item", payload:find("|Mira|%d+|roll|95|16866|Helm des Wildherzens") ~= nil)
check("export W trade + D trade", payload:find("|Tok|%d+|trade|||\nD|[^\n]*|Tok|%d+|trade") ~= nil)
check("no realm suffix in names", not payload:find("%-Realm"))

-- Saved in the guild scope, survives reload.
local scope = grubb.GR.Util.GetScopeDB()
check("stored in guild scope", scope.loot and #scope.loot.evenings == 1)
local seqBefore = grubb.GR.db.loot.seq
local g2 = sim:Reload(grubb)
local scope2 = g2.GR.Util.GetScopeDB()
check("sequence number kept after reload", g2.GR.db.loot.seq == seqBefore)
check("survives reload", scope2.loot and scope2.loot.evenings[1].entries[1].state == "delivered")

-- Open roll (default, no countdown): stays open until the loot master ends it.
do
  local g = g2
  g.LM, g.chat = g.GR:GetModule("LootMaster"), {}
  g.env.C_ChatInfo.SendChatMessage = function(msg, channel)
    g.chat[#g.chat + 1] = channel .. ":" .. msg
  end
  g.LM:Slash("countdown off")
  check("countdown off", g.GR.db.loot.useCountdown == false and g.GR.db.loot.countdown == 20)
  local ev2 = g.LM:StartEvening()
  g.LM._test.OnChatLoot("You receive loot: " .. HELM_LINK .. ".", "Grubb")
  local o = ev2.entries[1]
  local lms
  g.GR:RegisterMessage("LOOT_WIRE", function() end)
  mira.GR:RegisterMessage("LOOT_WIRE", function(_, tag, _, data)
    if tag == "LMS" and data.entryId == o.id then lms = data end
  end)
  g.LM:StartRoll(o)
  local last = g.chat[#g.chat]
  check("open roll announced without seconds", last:find("^RAID_WARNING:Roll for") ~= nil
    and last:find("loot master ends", 1, true) ~= nil and not last:find("seconds"), last)
  sim:Run(1)
  check("raiders get an open roll", lms and lms.endsAt == 0 and mira.LM._test.PopupEntry()
    and mira.LM._test.PopupEntry().endsAt == 0)
  sim:Run(300)
  check("open roll still running", o.state == "rolling" and mira.LM._test.PopupEntry() ~= nil)
  g.LM._test.OnSystemMessage("Mira rolls 64 (1-100)")
  g.LM._test.OnSystemMessage("Tok rolls 12 (1-100)")
  check("late rolls count in an open roll", #o.rolls == 2)
  g.LM:EndRoll(o)
  check("ending goes to confirm", o.state == "confirm" and o.candidate.player == "Mira")
  check("end announced", g.chat[#g.chat - 0]:find("is closed", 1, true) ~= nil or g.chat[#g.chat - 1]:find("is closed", 1, true) ~= nil)
  sim:Run(1)
  check("raider popup closes on roll end", mira.LM._test.PopupEntry() == nil)
  g.LM:EndRoll(o)
  check("ending twice does nothing", o.state == "confirm")

  -- Award, then change your mind: chat says who now gets it.
  g.LM:Award(o, "Mira", "roll", 64)
  g.LM:Award(o, "Tok", "manual")
  check("re-assignment announced", g.chat[#g.chat]:find("now goes to Tok instead of Mira", 1, true) ~= nil, g.chat[#g.chat])

  -- Forged roll end from a raider is dropped.
  g.LM._test.OnChatLoot("You receive loot: |cffa335ee|Hitem:16802::::::::60:::::|h[Gürtel]|h|r.", "Grubb")
  g.LM:StartRoll(ev2.entries[2])
  sim:Run(2)
  check("second open roll reached Mira", mira.LM._test.PopupEntry() ~= nil)
  tok.GR.Comm:SendRaid(tok.GR.Protocol.EncodeLME("Tok", 1, ev2.entries[2].id))
  sim:Run(1)
  check("forged roll end ignored", mira.LM._test.PopupEntry() ~= nil and ev2.entries[2].state == "rolling")
end

-- Group loot without the addon: the game's "X won" line adds the item once with
-- its winner; "You won" plus "You receive loot" stays one entry; an item shown
-- in the loot window gets the winner instead of a second entry.
do
  local g = grubb
  local ev3 = g.LM:StartEvening()
  local CUFFS = "|cffa335ee|Hitem:16672::::::::60:::::|h[Stulpen der Elemente]|h|r"
  local before = #ev3.entries
  for _, m in ipairs({
    "Mira has selected Need for: " .. CUFFS,
    "Tok has selected Greed for: " .. CUFFS,
    "Need Roll - 87 for " .. CUFFS .. " by Mira",
    "Mira won: " .. CUFFS,
    "Mira receives loot: " .. CUFFS .. ".",
  }) do
    g.LM._test.OnChatLoot(m, "")
  end
  local e = ev3.entries[#ev3.entries]
  check("group loot win adds the item once", #ev3.entries == before + 1, #ev3.entries - before)
  check("group loot win records the winner", e.itemId == 16672 and LL.LastAward(e).winner == "Mira" and e.state == "delivered")

  g.LM._test.OnChatLoot("You won: " .. CUFFS, "")
  g.LM._test.OnChatLoot("You receive loot: " .. CUFFS .. ".", "Grubb")
  e = ev3.entries[#ev3.entries]
  check("own group loot win is one entry", #ev3.entries == before + 2 and LL.LastAward(e).winner == "Grubb")

  g.env.GetNumLootItems = function() return 1 end
  g.env.GetLootSlotLink = function() return CUFFS end
  g.env.GetLootSlotInfo = function() return 1, "Stulpen", 1, nil, 4 end
  g.env.GetLootSourceInfo = function() return "Creature-0-1-2-3-4-5" end
  g.LM._test.OnLootOpened()
  check("loot window adds the drop", #ev3.entries == before + 3 and ev3.entries[#ev3.entries].state == "open")
  g.LM._test.OnChatLoot("Tok won: " .. CUFFS, "")
  e = ev3.entries[#ev3.entries]
  check("win after the loot window fills that entry", #ev3.entries == before + 3 and LL.LastAward(e).winner == "Tok")
  g.env.GetNumLootItems = function() return 0 end
  g.LM._test.OnChatLoot("You receive loot: " .. CUFFS .. ".", "Grubb")
  check("own loot later is not swallowed by the window count", #ev3.entries == before + 4)
end

-- Officer ranks track loot on their own: they open the window, record items,
-- winners and bosses into their own evening and export it, but hand out nothing.
do
  local CUFFS = "|cffa335ee|Hitem:16672::::::::60:::::|h[Stulpen der Elemente]|h|r"
  tok.env.GetGuildInfo = function() return "Angry Murlocs", "Orakel", 2 end
  mira.env.GetGuildInfo = function() return "Angry Murlocs", "Murloc", 5 end
  check("officer rank tracks but is no loot master", tok.LM:IsTracker() and not tok.LM:IsMaster())
  check("other ranks do not track", not mira.LM:IsTracker())
  check("tracker may open the window", tok.LM:Toggle() == true)
  tok.LM:Toggle()
  check("raider still cannot open the window", mira.LM:Toggle() == false)

  check("tracker may start an own evening", tok.LM:StartEvening() ~= nil)
  tok.LM._test.OnEncounterEnd(3069, "General Drakkisath", 0, 10, 1)
  tok.LM._test.OnChatLoot("Mira won: " .. CUFFS .. " |cff818181(Need - 87)|r", "")
  local tev = tok.LM._test.ActiveEvening()
  local te = tev and tev.entries[#tev.entries]
  check("tracker records into an own evening", tev and tev.master == "Tok" and #tev.bosses == 1
    and te and te.itemId == 16672 and LL.LastAward(te).winner == "Mira" and te.encounterId == 3069)
  tok.LM:Award(te, "Tok", "manual")
  check("tracker cannot hand out", LL.LastAward(te).winner == "Mira" and #te.awards == 1)
  local tokChat = #tok.chat
  tok.LM:StartRoll(te)
  check("tracker cannot start rolls", te.state ~= "rolling" and #tok.chat == tokChat)

  tok.env.IsInRaid = function() return false end
  check("tracker outside a raid has no access", not tok.LM:IsTracker() and tok.LM:Toggle() == false)
  tok.env.IsInRaid = function() return true end
  tok.env.GetGuildInfo = function() return "Angry Murlocs" end
  mira.env.GetGuildInfo = function() return "Angry Murlocs" end
end

print(string.format("\n%d failures", fails))
if fails > 0 then
  error(fails .. " test failures")
end
