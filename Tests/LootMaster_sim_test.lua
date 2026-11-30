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
      if r then return r[1], r[2] end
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
  c.env.C_ChatInfo.SendChatMessage = function(msg, channel)
    c.chat[#c.chat + 1] = channel .. ":" .. msg
  end
  c.LM = c.GR:GetModule("LootMaster")
  clients[r[1]] = c
end

local grubb, mira, tok, jorn = clients.Grubb, clients.Mira, clients.Tok, clients.Jorn
local LL = grubb.GR.LootLogic

check("leader is loot master", grubb.LM:IsMaster() and not mira.LM:IsMaster())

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
mira.GR.Comm:OnAddonMessage("GildenRadar", grubb.GR.Protocol.EncodeLMW(e.id, "Tok", "manual", 0), "GUILD", "Grubb-Realm")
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
mira.GR.Comm:OnAddonMessage("GildenRadar", grubb.GR.Protocol.EncodeLMA("Mira", 1), "RAID", "Tok-Realm")
check("LMA from non-leader ignored", mira.LM:MasterName() == "Jorn")
grubb.LM:SetMaster("")
sim:Run(1)
check("back to leader", grubb.LM:IsMaster())

-- Officer-note gate: [AM:RL] in the officer note.
local NOTES = { Grubb = "Raidlead", Mira = "", Tok = "heal [am:rl]", Jorn = "" }
local function GuildEnv(c, canView)
  c.env.C_GuildInfo = {
    GuildRoster = function() end,
    CanViewOfficerNote = function() return canView end,
  }
  c.env.GetNumGuildMembers = function() return #ROSTER end
  c.env.GetGuildRosterInfo = function(i)
    local n = ROSTER[i][1]
    return n .. "-Realm", "", 0, 60, "", "", "", NOTES[n]
  end
  c.LM._test.RefreshGuildTags()
end
GuildEnv(grubb, true)
check("untagged leader is not loot master while a tag exists", not grubb.LM:IsMaster())
check("untagged leader cannot start an evening", grubb.LM:StartEvening() == nil)
local function LastPrint(c) return c.prints[#c.prints] or "" end
check("untagged leader cannot open the window", grubb.LM:Toggle() == false
  and LastPrint(grubb):find("only for the raid lead and the loot master", 1, true) ~= nil)
check("raider without notes cannot open the window", mira.LM:Toggle() == false)
GuildEnv(tok, true)
check("tagged raider may open the window", tok.LM:Toggle() == true)
NOTES.Grubb = "Raidlead [AM:RL] main"
grubb.LM._test.RefreshGuildTags()
check("tagged leader is loot master", grubb.LM:IsMaster())
grubb.LM:SetMaster("Mira")
check("cannot appoint untagged member", grubb.LM:MasterName() == "Grubb")
NOTES.Grubb = "Raidlead"
GuildEnv(mira, true)
local printsBefore = #mira.prints
mira.GR.Comm:OnAddonMessage("GildenRadar", grubb.GR.Protocol.EncodeLMA("", 2), "RAID", "Grubb-Realm")
mira.GR.Comm:OnAddonMessage("GildenRadar", grubb.GR.Protocol.EncodeLMA("", 3), "RAID", "Grubb-Realm")
local warns = 0
for i = printsBefore + 1, #mira.prints do
  if mira.prints[i]:find("Grubb is not a registered loot master", 1, true) then warns = warns + 1 end
end
check("officer warned once about untagged sender", warns == 1, warns)
GuildEnv(grubb, false)
check("notes unreadable: leader decides as before", grubb.LM:IsMaster())
check("notes unreadable: leader may open the window", grubb.LM:Toggle() == true)
NOTES.Tok = ""
GuildEnv(grubb, true)
check("no tag in guild: leader decides as before", grubb.LM:IsMaster())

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
local g2 = sim:Reload(grubb)
local scope2 = g2.GR.Util.GetScopeDB()
check("survives reload", scope2.loot and scope2.loot.evenings[1].entries[1].state == "delivered")

print(string.format("\n%d failures", fails))
if fails > 0 then
  error(fails .. " test failures")
end
