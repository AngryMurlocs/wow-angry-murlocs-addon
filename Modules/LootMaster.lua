-- Loot master: need rolls (1-100), awards, hand-over (master loot or trade),
-- raid evening log and the AML1 export string for www.murlocs.eu.
--
-- The loot master is the raid leader, or the raid member the leader names
-- (LMA on the RAID addon channel). Everyone else only sees: a roll popup when a
-- roll starts and the awards in the window. Rules live in Core/LootLogic.lua,
-- the export format in Core/LootExport.lua (contract: docs/loot-export.md).
local GR = AngryMurlocs
local U = GR.Util
local T = GR.Theme
local P = GR.Protocol
local LL = GR.LootLogic
local LX = GR.LootExport

local LM = GR:NewModule("LootMaster")

local ROW_H = 22
local ROLL_ROWS = 8
local TRADE_SNAPSHOT_TTL = 5
local INSPECT_TTL = 5
local LMA_RESEND_SEC = 10

local eventFrame
local frame, popup, exportFrame
local listChild, listRows = nil, {}
local rollRows = {}
local detail = {}
local ticker
local rollPattern
local designated          -- loot master named by the leader ("" / nil = leader)
local selectedId          -- selected entry id in the window
local viewIndex           -- evening shown in the window (nil = newest)
local observed            -- non-master view: session-only evening from LMS/LMW
local popupEntry          -- { entryId, itemId, endsAt, slot } on the raider side
local tradePartner, tradeSnapshot, tradeClosedAt
local pendingMaster = {}  -- loot slot -> entry waiting for LOOT_SLOT_CLEARED
local windowLoot = {}     -- itemId -> count added from the loot window (skip own-loot echo)
local seenLootSources = {}
local inspectWant         -- { unit, name, entry, slot, at }
local ticksDone = {}      -- entry id -> { [10] = true, [5] = true } countdown marks said
local secretWarned = false
local lastLmaSent = 0

-- Helpers -----------------------------------------------------------------

local function Now()
  return U.WallTime()
end

local function ItemIdFromLink(link)
  if type(link) ~= "string" then return nil end
  return tonumber(link:match("item:(%d+)"))
end

local function NameFromLink(link)
  if type(link) ~= "string" then return nil end
  return link:match("%[(.-)%]")
end

local function ItemLinkFor(itemId)
  if not itemId then return nil end
  if C_Item and C_Item.GetItemInfo then
    local _, link = C_Item.GetItemInfo(itemId)
    if link then return link end
  end
  return nil
end

local function ItemNameFor(itemId)
  if not itemId or itemId <= 0 then return nil end
  if C_Item and C_Item.GetItemNameByID then
    local name = C_Item.GetItemNameByID(itemId)
    if name and name ~= "" then return name end
  end
  if C_Item and C_Item.RequestLoadItemDataByID then
    pcall(C_Item.RequestLoadItemDataByID, itemId)
  end
  return nil
end

local function ItemLabel(e)
  return e.link or ItemLinkFor(e.itemId) or ("[" .. (e.name ~= "" and e.name or tostring(e.itemId)) .. "]")
end

local EQUIP_SLOTS = {
  INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_BODY = 4,
  INVTYPE_CHEST = 5, INVTYPE_ROBE = 5, INVTYPE_WAIST = 6, INVTYPE_LEGS = 7,
  INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10, INVTYPE_FINGER = 11,
  INVTYPE_TRINKET = 13, INVTYPE_CLOAK = 15, INVTYPE_WEAPON = 16,
  INVTYPE_2HWEAPON = 16, INVTYPE_WEAPONMAINHAND = 16, INVTYPE_WEAPONOFFHAND = 17,
  INVTYPE_SHIELD = 17, INVTYPE_HOLDABLE = 17, INVTYPE_RANGED = 16,
  INVTYPE_RANGEDRIGHT = 16, INVTYPE_THROWN = 16, INVTYPE_RELIC = 18,
}

local function EquipSlotFor(itemId)
  if not itemId or not C_Item or not C_Item.GetItemInfoInstant then return nil end
  local _, _, _, equipLoc = C_Item.GetItemInfoInstant(itemId)
  return equipLoc and EQUIP_SLOTS[equipLoc] or nil
end

local function Settings()
  GR.db.loot = GR.db.loot or {}
  local s = GR.db.loot
  s.minQuality = tonumber(s.minQuality) or 3
  s.useCountdown = s.useCountdown == true
  s.countdown = LL.ClampCountdown(s.countdown)
  return s
end

-- Evenings live in the guild scope (last LL.MAX_EVENINGS).
local function Store()
  local scope = U.GetScopeDB and U.GetScopeDB()
  if not scope then return nil end
  scope.loot = type(scope.loot) == "table" and scope.loot or {}
  scope.loot.evenings = type(scope.loot.evenings) == "table" and scope.loot.evenings or {}
  return scope.loot
end

local function ActiveEvening()
  local st = Store()
  if not st then return nil end
  local last = st.evenings[#st.evenings]
  if last and not last.ending then return last end
  return nil
end

-- Raid roster -------------------------------------------------------------

local function Roster()
  local list = {}
  if not IsInRaid or not IsInRaid() then return list end
  for i = 1, GetNumGroupMembers() do
    local name, rank, _, _, _, _, _, _, _, _, isML = GetRaidRosterInfo(i)
    name = U.Plain(name)
    if name then
      list[#list + 1] = {
        name = U.DisplayCharName(name),
        full = name,
        unit = "raid" .. i,
        rank = tonumber(U.Plain(rank)) or 0,
        isML = U.Plain(isML) == true,
        id = U.CharIdentity(name),
      }
    end
  end
  return list
end

local function FindRaider(name)
  local id = U.CharIdentity(name)
  if not id then return nil end
  for _, r in ipairs(Roster()) do
    if r.id == id then return r end
  end
  return nil
end

local function Same(a, b)
  local ia, ib = U.CharIdentity(a), U.CharIdentity(b)
  return ia ~= nil and ia == ib
end

local function MyName()
  return U.DisplayCharName(U.PlayerName())
end

local function IsLeader()
  return UnitIsGroupLeader and UnitIsGroupLeader("player") and true or false
end

local function LeaderName()
  for _, r in ipairs(Roster()) do
    if r.rank == 2 then return r.name end
  end
  return nil
end

-- The game's master looter, only while master loot is the loot method.
local function MasterLooterName()
  if not C_PartyInfo or type(C_PartyInfo.GetLootMethod) ~= "function" then return nil end
  local method = U.Plain((C_PartyInfo.GetLootMethod()))
  if not Enum or not Enum.LootMethod or method ~= Enum.LootMethod.Masterlooter then return nil end
  for _, r in ipairs(Roster()) do
    if r.isML then return r.name end
  end
  return nil
end

-- Raid leader, appointed loot master or master looter, from this client's own
-- roster (rules: LL.IsAuthority).
local function IsAuthorityName(name)
  if not IsInRaid or not IsInRaid() then return false end
  return LL.IsAuthority({
    name = name,
    leader = LeaderName(),
    designated = designated,
    masterLooter = MasterLooterName(),
    same = Same,
  })
end

function LM:IsMaster()
  return IsAuthorityName(MyName())
end

-- Officer ranks (LL.TRACKER_RANKS) in a raid record loot into their own evening.
function LM:IsTracker()
  if not IsInRaid or not IsInRaid() or not GetGuildInfo then return false end
  local _, rankName = GetGuildInfo("player")
  return LL.IsTrackerRank(U.Plain(rankName))
end

-- Who writes loot down: the loot master and trackers.
function LM:IsRecorder()
  return self:IsMaster() or self:IsTracker()
end

-- Who may open the loot window (LL.CanOpenWindow). Raiders without access
-- still get the roll popup.
local function CanOpenWindow()
  local inRaid = IsInRaid and IsInRaid() and true or false
  return LL.CanOpenWindow({ inRaid = inRaid, isAuthority = LM:IsMaster(), isTracker = LM:IsTracker() })
end

function LM:MasterName()
  if designated and designated ~= "" then return designated end
  return LeaderName()
end

-- Own sequence number for authority messages; stored in SavedVariables so it
-- keeps rising after /reload (receivers drop old and repeated numbers).
local function NextSeq()
  local s = Settings()
  s.seq = LL.NextSeq(s.seq, Now())
  return s.seq
end

-- Chat --------------------------------------------------------------------

-- Raid warning needs leader or assist; otherwise plain raid chat. Not in a raid
-- or sending fails: local print, so the master still sees what would be said.
local function Say(msg, warning)
  if IsInRaid and IsInRaid() and C_ChatInfo and C_ChatInfo.SendChatMessage then
    local channel = "RAID"
    if warning and (IsLeader() or (UnitIsGroupAssistant and UnitIsGroupAssistant("player"))) then
      channel = "RAID_WARNING"
    end
    local ok = pcall(C_ChatInfo.SendChatMessage, msg, channel)
    if ok then return true end
  end
  U.Print(msg)
  return false
end

local function EnsureTicker()
  if ticker then return end
  ticker = C_Timer.NewTicker(0.5, function() LM:Tick() end)
end

-- Window refresh hook (defined with the UI below) ----------------------------

local Refresh
local function RequestRefresh()
  if Refresh and frame and frame:IsShown() then Refresh() end
end

-- Evening ---------------------------------------------------------------------

function LM:StartEvening()
  local st = Store()
  if not st then
    U.Print(U.L("LOOT_NO_STORE"))
    return nil
  end
  local ev = ActiveEvening()
  if ev then return ev end
  local instance = GetInstanceInfo and U.Plain((GetInstanceInfo())) or ""
  ev = LL.NewEvening(MyName(), Now(), instance or "")
  st.evenings[#st.evenings + 1] = ev
  LL.PruneEvenings(st.evenings, LL.MAX_EVENINGS)
  viewIndex = nil
  U.Print(U.L("LOOT_EVENING_STARTED"))
  EnsureTicker()
  RequestRefresh()
  return ev
end

function LM:EndEvening()
  local ev = ActiveEvening()
  if not ev then return end
  LL.EndEvening(ev, Now())
  U.Print(U.L("LOOT_EVENING_ENDED"))
  RequestRefresh()
end

local function EnsureEvening()
  return ActiveEvening() or LM:StartEvening()
end

-- Items -----------------------------------------------------------------------

local function AddItem(link, quality)
  local ev = EnsureEvening()
  if not ev then return nil end
  local itemId = ItemIdFromLink(link)
  if not itemId then return nil end
  local t = Now()
  local e = LL.AddItem(ev, {
    itemId = itemId,
    name = NameFromLink(link) or ItemNameFor(itemId) or "",
    link = link,
    quality = quality,
    encounterId = LL.RecentEncounter(ev, t),
  }, t)
  if not selectedId then selectedId = e.id end
  RequestRefresh()
  return e
end

local function QualityOf(link)
  if C_Item and C_Item.GetItemQualityByID then
    local q = C_Item.GetItemQualityByID(link)
    if q then return q end
  end
  return nil
end

local function OnLootOpened()
  if not LM:IsRecorder() then return end
  local minQ = Settings().minQuality
  for slot = 1, (GetNumLootItems() or 0) do
    local link = U.Plain(GetLootSlotLink(slot))
    local _, _, _, _, quality = GetLootSlotInfo(slot)
    quality = tonumber(U.Plain(quality)) or (link and QualityOf(link)) or 0
    local itemId = ItemIdFromLink(link)
    if itemId and quality >= minQ then
      local src = GetLootSourceInfo and U.Plain((GetLootSourceInfo(slot))) or "?"
      local key = tostring(src) .. ":" .. itemId .. ":" .. slot
      if not seenLootSources[key] then
        seenLootSources[key] = true
        local e = AddItem(link, quality)
        if e then
          e.lootSlot = slot
          windowLoot[itemId] = (windowLoot[itemId] or 0) + 1
        end
      end
    end
  end
end

-- Own loot: "You receive loot: [item]." Items already taken from the loot
-- window are skipped once. Only the client's own-loot lines count: group loot
-- rolls write many lines with the item link and an empty looter name.
local function SelfLootFormats()
  return {
    LOOT_ITEM_SELF or "You receive loot: %s.",
    LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d.",
  }
end

local function RollWonFormats()
  local list = {}
  local function add(fmt, self)
    if type(fmt) == "string" and fmt ~= "" then list[#list + 1] = { fmt = fmt, self = self } end
  end
  add(LOOT_ROLL_WON or "%s won: %s")
  add(LOOT_ROLL_YOU_WON or "You won: %s", true)
  for _, k in ipairs({ "NEED", "GREED", "DE", "TRANSMOG" }) do
    add(_G["LOOT_ROLL_WON_NO_SPAM_" .. k])
    add(_G["LOOT_ROLL_YOU_WON_NO_SPAM_" .. k], true)
  end
  return list
end

-- Group loot: "X won: [item]" adds the item once with its winner, or gives the
-- winner to the entry the loot window added.
local function OnRollWon(msg)
  local winner, link, roll = LL.ParseRollWon(msg, RollWonFormats(), MyName())
  if not winner then return false end
  local itemId = ItemIdFromLink(link)
  local ev = itemId and EnsureEvening()
  if not ev then return true end
  local name = U.DisplayCharName(winner)
  local e, created = LL.RecordGroupWin(ev, {
    itemId = itemId,
    name = NameFromLink(link) or ItemNameFor(itemId) or "",
    link = link,
    quality = QualityOf(link) or 0,
    encounterId = LL.RecentEncounter(ev, Now()),
  }, name, roll, Now())
  local mine = Same(name, MyName())
  if created and mine then
    -- "You receive loot" follows for this item: do not add it again.
    windowLoot[itemId] = (windowLoot[itemId] or 0) + 1
  elseif not created and not mine and e.lootSlot and (windowLoot[itemId] or 0) > 0 then
    -- Someone else got the window item: no own-loot line will come for it.
    windowLoot[itemId] = windowLoot[itemId] - 1
  end
  if not selectedId then selectedId = e.id end
  RequestRefresh()
  return true
end

local function OnChatLoot(msg)
  if not LM:IsRecorder() then return end
  msg = U.Plain(msg)
  if OnRollWon(msg) then return end
  if not LL.IsSelfLoot(msg, SelfLootFormats()) then return end
  local link = msg:match("(|c%x+|Hitem:.-|h.-|h|r)") or msg:match("(|Hitem:.-|h.-|h)")
  local itemId = ItemIdFromLink(link)
  if not itemId then return end
  if (windowLoot[itemId] or 0) > 0 then
    windowLoot[itemId] = windowLoot[itemId] - 1
    return
  end
  local quality = QualityOf(link) or 0
  if quality < Settings().minQuality then return end
  AddItem(link, quality)
end

local function OnEncounterEnd(encounterId, name, _, _, success)
  if U.Plain(success) ~= 1 then return end
  local ev = ActiveEvening()
  if not ev or not LM:IsRecorder() then return end
  LL.AddBoss(ev, U.Plain(encounterId), U.Plain(name) or "", Now())
  RequestRefresh()
end

-- Rolls -----------------------------------------------------------------------

local function RollingEntry(ev)
  for _, e in ipairs(ev and ev.entries or {}) do
    if e.state == "rolling" then return e end
  end
  return nil
end

local function ShowPopup(entryId, itemId, endsAt, eligible) end -- defined below

-- Countdown seconds for a new roll; 0 = open until "End roll".
local function RollSeconds()
  local s = Settings()
  return s.useCountdown and s.countdown or 0
end

-- seconds: nil = from the settings (re-rolls pass the first round's length).
function LM:StartRoll(e, eligible, seconds)
  local ev = ActiveEvening()
  if not ev or not e or not self:IsMaster() then return end
  if RollingEntry(ev) and RollingEntry(ev) ~= e then
    U.Print(U.L("LOOT_ROLL_BUSY"))
    return
  end
  seconds = seconds or RollSeconds()
  local ok = LL.StartRoll(e, Now(), seconds, eligible)
  if not ok then return end
  ticksDone[e.id] = {}
  if eligible then
    Say(string.format(U.L("LOOT_CHAT_REROLL"), ItemLabel(e), table.concat(eligible, ", ")), true)
  elseif seconds > 0 then
    Say(string.format(U.L("LOOT_CHAT_ROLL_START"), ItemLabel(e), seconds), true)
  else
    Say(string.format(U.L("LOOT_CHAT_ROLL_START_OPEN"), ItemLabel(e)), true)
  end
  GR.Comm:SendRaid(P.EncodeLMS(MyName(), NextSeq(), e.id, e.itemId, e.rollEndsAt or 0, seconds, eligible))
  -- The loot master may roll too.
  ShowPopup(e.id, e.itemId, e.rollEndsAt or 0, eligible)
  EnsureTicker()
  RequestRefresh()
end

local function TryInspect(e, name)
  if LL.EquippedFor(e, name, Same) then return end
  local r = FindRaider(name)
  if not r or not CanInspect or not CanInspect(r.unit) then return end
  if CheckInteractDistance and not CheckInteractDistance(r.unit, 1) then return end
  local slot = EquipSlotFor(e.itemId)
  if not slot then return end
  inspectWant = { unit = r.unit, name = r.name, entry = e, slot = slot, at = Now() }
  NotifyInspect(r.unit)
end

local function FinishRoll(e)
  if not e or e.state ~= "rolling" then return end
  Say(string.format(U.L("LOOT_CHAT_ROLL_END"), ItemLabel(e)), false)
  GR.Comm:SendRaid(P.EncodeLME(MyName(), NextSeq(), e.id))
  if popupEntry and popupEntry.entryId == e.id then
    if popup then popup:Hide() end
    popupEntry = nil
  end
  local res = LL.FinishRoll(e)
  if not res then return end
  if res.kind == "tie" then
    Say(string.format(U.L("LOOT_CHAT_TIE"), table.concat(res.players, ", "), res.roll), false)
    LM:StartRoll(e, res.players, e.rollSeconds)
  elseif res.kind == "none" then
    Say(string.format(U.L("LOOT_CHAT_NO_ROLLS"), ItemLabel(e)), false)
  else
    TryInspect(e, res.player)
  end
  RequestRefresh()
end

-- "End roll": closes a running roll now (open roll or countdown).
function LM:EndRoll(e)
  if not e or not self:IsMaster() or e.state ~= "rolling" then return end
  FinishRoll(e)
end

local function OnSystemMessage(msg)
  local ev = ActiveEvening()
  local e = ev and RollingEntry(ev)
  if not e or not LM:IsMaster() then return end
  local plain = U.Plain(msg)
  if plain == nil then
    if not secretWarned then
      secretWarned = true
      U.Print(U.L("LOOT_SECRET_CHAT"))
    end
    return
  end
  rollPattern = rollPattern or LL.BuildRollPattern(RANDOM_ROLL_RESULT)
  local name, roll, lo, hi = LL.ParseRoll(plain, rollPattern)
  if not name then return end
  local r = FindRaider(name)
  local ok = LL.AddRoll(e, r and r.name or U.DisplayCharName(name), roll, lo, hi, Now(), {
    isRaider = r ~= nil, same = Same,
  })
  if ok then RequestRefresh() end
end

-- Bags --------------------------------------------------------------------------

-- First unlocked copy of itemId in the bags; `skip` = { ["bag:slot"] = true }.
local function FindInBags(itemId, skip)
  if not C_Container then return nil end
  for bag = 0, 5 do
    local n = C_Container.GetContainerNumSlots(bag) or 0
    for slot = 1, n do
      if C_Container.GetContainerItemID(bag, slot) == itemId and not (skip and skip[bag .. ":" .. slot]) then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if not (info and info.isLocked) then return bag, slot end
      end
    end
  end
  return nil
end

-- Seconds left to trade itemId, read from the bag item tooltip
-- (BIND_TRADE_TIME_REMAINING). Lowest value over all copies; nil if unknown.
local function TooltipTradeLeft(itemId)
  if not C_Container or not C_TooltipInfo or type(C_TooltipInfo.GetBagItem) ~= "function" then return nil end
  local fmt = BIND_TRADE_TIME_REMAINING
  if type(fmt) ~= "string" then return nil end
  local best
  for bag = 0, 5 do
    for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
      if C_Container.GetContainerItemID(bag, slot) == itemId then
        local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
        for _, line in ipairs(ok and type(data) == "table" and data.lines or {}) do
          local left = LL.ParseTradeTimeLeft(U.Plain(line.leftText), fmt)
          if left and (not best or left < best) then best = left end
        end
      end
    end
  end
  return best
end

-- Tooltip reads are cached per entry for a minute.
local TOOLTIP_TTL = 60
local tradeLeftCache = {}  -- entry id -> { left, at }

local function TradeLeftFromTooltip(e)
  if not e or not e.itemId then return nil end
  local now = Now()
  local c = tradeLeftCache[e.id]
  if not c or now - c.at >= TOOLTIP_TTL then
    c = { left = TooltipTradeLeft(e.itemId), at = now }
    tradeLeftCache[e.id] = c
  end
  if not c.left then return nil end
  return c.left - (now - c.at)
end

function LM:Tick()
  local now = Now()
  local ev = ActiveEvening()
  local e = ev and RollingEntry(ev)
  if e and self:IsMaster() and e.rollEndsAt then
    ticksDone[e.id] = ticksDone[e.id] or {}
    local tick = LL.CountdownTick(e.rollSeconds, e.rollEndsAt - now, ticksDone[e.id])
    if tick then
      ticksDone[e.id][tick] = true
      Say(string.format(U.L("LOOT_CHAT_SECONDS_LEFT"), ItemLabel(e), tick), false)
    end
    if now > e.rollEndsAt + LL.ROLL_GRACE then
      FinishRoll(e)
    end
  end
  -- Popups of open rolls (endsAt 0) wait for the end message.
  if popupEntry and popupEntry.endsAt > 0 and now > popupEntry.endsAt + LL.ROLL_GRACE then
    if popup then popup:Hide() end
    popupEntry = nil
  end
  if inspectWant and now - inspectWant.at > INSPECT_TTL then
    inspectWant = nil
    if ClearInspectPlayer then ClearInspectPlayer() end
  end
  if ev and self:IsMaster() then
    for _, w in ipairs(LL.TradeWarnings(ev, now, TradeLeftFromTooltip)) do
      U.Print(string.format(U.L("LOOT_TRADE_WINDOW_WARN"), ItemLabel(w.entry), math.ceil(w.left / 60)))
    end
  end
  if frame and frame:IsShown() then Refresh() end
  -- Keeps running during an evening for the trade window warnings.
  if not e and not popupEntry and not inspectWant and not (frame and frame:IsShown()) and not ev then
    if ticker then ticker:Cancel() end
    ticker = nil
  end
end

local function OnInspectReady()
  local w = inspectWant
  if not w then return end
  inspectWant = nil
  local id = U.Plain(GetInventoryItemID(w.unit, w.slot))
  if id then LL.SetEquipped(w.entry, w.name, id) end
  if ClearInspectPlayer then ClearInspectPlayer() end
  RequestRefresh()
end

-- Awards ----------------------------------------------------------------------

local function TryDeliver(e) end -- defined below

function LM:Award(e, winner, kind, roll)
  if not e or not self:IsMaster() then return end
  -- Bank, disenchant or the loot master wins it: the item stays where it is.
  local keep = kind == "bank" or kind == "disenchant" or Same(winner, MyName())
  local before = LL.LastAward(e)
  local prevWinner = before and before.kind ~= "bank" and before.kind ~= "disenchant" and before.winner
  local prevId = LL.EquippedFor(e, winner, Same)
  LL.Award(e, winner, kind, Now(), {
    roll = roll, prevId = prevId, prevName = ItemNameFor(prevId), keep = keep,
  })
  local label = ItemLabel(e)
  if prevWinner and (kind == "roll" or kind == "manual") and not Same(prevWinner, winner) then
    Say(string.format(U.L("LOOT_CHAT_REASSIGN"), label, winner, prevWinner), false)
  elseif kind == "roll" then
    Say(string.format(U.L("LOOT_CHAT_WINNER"), label, winner, roll or 0), false)
  elseif kind == "manual" then
    Say(string.format(U.L("LOOT_CHAT_MANUAL"), label, winner), false)
  elseif kind == "disenchant" then
    Say(string.format(U.L("LOOT_CHAT_DISENCHANT"), label), false)
  elseif kind == "bank" then
    Say(string.format(U.L("LOOT_CHAT_BANK"), label), false)
  end
  GR.Comm:SendRaid(P.EncodeLMW(MyName(), NextSeq(), e.id, winner, kind, roll or 0))
  if not keep then TryDeliver(e) end
  RequestRefresh()
end

-- Delivery ------------------------------------------------------------------

local function LootSlotFor(itemId)
  for slot = 1, (GetNumLootItems() or 0) do
    if ItemIdFromLink(U.Plain(GetLootSlotLink(slot))) == itemId then return slot end
  end
  return nil
end

TryDeliver = function(e)
  local w = LL.LastAward(e)
  if not w or e.state ~= "awarded" then return false end
  if not (IsMasterLooter and IsMasterLooter()) then return false end
  local slot = LootSlotFor(e.itemId)
  if not slot then return false end
  for i = 1, 40 do
    local cand = U.Plain(GetMasterLootCandidate(slot, i))
    if cand and Same(cand, w.winner) then
      pendingMaster[slot] = e
      GiveMasterLoot(slot, i)
      return true
    end
  end
  return false
end

local function Delivered(e, to, via)
  LL.Deliver(e, to, via, Now())
  Say(string.format(U.L("LOOT_CHAT_DELIVERED"), ItemLabel(e), to), false)
  RequestRefresh()
end

local function OnLootSlotCleared(slot)
  local e = pendingMaster[slot]
  if not e then return end
  pendingMaster[slot] = nil
  local w = LL.LastAward(e)
  if w and e.state == "awarded" then
    windowLoot[e.itemId] = math.max(0, (windowLoot[e.itemId] or 1) - 1)
    Delivered(e, w.winner, "master")
  end
end

-- Trade distance (index 2). Unknown counts as in range: the game then says why.
local function InTradeRange(unit)
  if type(CheckInteractDistance) ~= "function" then return true end
  local ok, inRange = pcall(CheckInteractDistance, unit, 2)
  if not ok then return true end
  return U.Plain(inRange) and true or false
end

-- Winner too far away for a trade: whisper them, at most every WHISPER_GAP seconds each.
local WHISPER_GAP = 30
local whispered = {}      -- CharIdentity -> last whisper time

local function WhisperToTrade(r, e)
  local now = Now()
  if whispered[r.id] and now - whispered[r.id] < WHISPER_GAP then return end
  whispered[r.id] = now
  local msg = string.format(U.L("LOOT_WHISPER_COME_TRADE"), ItemLabel(e))
  local sent = C_ChatInfo and C_ChatInfo.SendChatMessage
    and pcall(C_ChatInfo.SendChatMessage, msg, "WHISPER", nil, r.full or r.name)
  U.Print(string.format(U.L(sent and "LOOT_WHISPERED" or "LOOT_TOO_FAR"), r.name))
end

-- "Give now": open the trade; TRADE_SHOW puts the owed items into free slots.
-- The trade is never accepted automatically.
function LM:GiveNow(e)
  local w = LL.LastAward(e)
  if not w or e.state ~= "awarded" then return end
  if TryDeliver(e) then return end
  local r = FindRaider(w.winner)
  if not r then
    U.Print(string.format(U.L("LOOT_NOT_IN_RAID"), w.winner))
    return
  end
  if not InTradeRange(r.unit) then
    WhisperToTrade(r, e)
    return
  end
  InitiateTrade(r.unit)
end


local function TradeItemIds()
  local ids = {}
  for i = 1, 6 do
    local id = ItemIdFromLink(U.Plain(GetTradePlayerItemLink(i)))
    if id then ids[#ids + 1] = id end
  end
  return ids
end

-- Puts every item owed to the trade partner into free trade slots (1-6).
-- Works for "Give now" and for trades the winner opens. Never accepts.
local function FillTrade(partner)
  local ev = ActiveEvening()
  if not ev or not LM:IsMaster() then return end
  local r = FindRaider(partner)
  local owed = LL.OwedTo(ev, r and r.name or U.DisplayCharName(partner), Same)
  local usedBag, usedSlot = {}, {}
  for _, e in ipairs(owed) do
    local free
    for i = 1, 6 do
      if not usedSlot[i] and not GetTradePlayerItemLink(i) then
        free = i
        break
      end
    end
    if not free then return end
    local bag, slot = FindInBags(e.itemId, usedBag)
    if bag then
      usedBag[bag .. ":" .. slot] = true
      usedSlot[free] = true
      C_Container.PickupContainerItem(bag, slot)
      ClickTradeButton(free)
    else
      U.Print(string.format(U.L("LOOT_ITEM_NOT_IN_BAGS"), ItemLabel(e)))
    end
  end
end

local function OnTradeShow()
  tradePartner = U.Plain(UnitName("NPC"))
  tradeSnapshot, tradeClosedAt = nil, nil
  if not tradePartner then return end
  FillTrade(tradePartner)
end

local function SnapshotTrade()
  if tradePartner then tradeSnapshot = TradeItemIds() end
end

local function OnTradeClosed()
  tradeClosedAt = Now()
end

local function OnInfoMessage(_, msg)
  if U.Plain(msg) ~= ERR_TRADE_COMPLETE then return end
  local partner, ids = tradePartner, tradeSnapshot
  tradePartner, tradeSnapshot = nil, nil
  if tradeClosedAt and Now() - tradeClosedAt > TRADE_SNAPSHOT_TTL then return end
  local ev = ActiveEvening()
  if not ev or not partner or not ids or #ids == 0 or not LM:IsMaster() then return end
  local r = FindRaider(partner)
  local name = r and r.name or U.DisplayCharName(partner)
  for _, m in ipairs(LL.MatchTrade(ev, name, ids, Now(), Same)) do
    Say(string.format(U.L("LOOT_CHAT_DELIVERED"), ItemLabel(m.entry), name), false)
  end
  RequestRefresh()
end

-- Loot master assignment ------------------------------------------------------

function LM:SetMaster(name)
  if not IsInRaid or not IsInRaid() or not IsLeader() then
    U.Print(U.L("LOOT_ONLY_LEADER"))
    return
  end
  local r = name and name ~= "" and FindRaider(name) or nil
  if name and name ~= "" and not r then
    U.Print(string.format(U.L("LOOT_NOT_IN_RAID"), name))
    return
  end
  designated = r and r.name or ""
  GR.Comm:SendRaid(P.EncodeLMA(MyName(), NextSeq(), designated, Now()))
  lastLmaSent = Now()
  U.Print(string.format(U.L("LOOT_MASTER_SET"), self:MasterName() or "?"))
  RequestRefresh()
end

-- Raider side -------------------------------------------------------------------

local function ObservedEvening()
  observed = observed or { id = "observed", entries = {}, bosses = {} }
  return observed
end

-- Every loot message is checked against this client's own raid roster
-- (LL.CheckAuthorityMessage / LL.CheckRaiderMessage); anything else is dropped.
local seqs = {}           -- sender identity -> seen sequence numbers
local dropped = {}        -- reason -> count (diagnostics)

local function Drop(why)
  dropped[why] = (dropped[why] or 0) + 1
  return false
end

local function VerifyAuthority(tag, sender, data)
  sender = U.Plain(sender)
  local r = sender and FindRaider(sender)
  if not r then return Drop(sender and "not_raider" or "unverified") end
  local ok, why = LL.CheckAuthorityMessage(tag, data, {
    sender = sender,
    same = Same,
    senderIsLeader = r.rank == 2,
    senderIsAuthority = IsAuthorityName(r.name),
    seqs = seqs,
    key = r.id,
  })
  if not ok then return Drop(why) end
  return true
end

local function VerifyRaider(sender, data)
  sender = U.Plain(sender)
  local r = sender and FindRaider(sender)
  local ev = ActiveEvening()
  local active = ev and RollingEntry(ev)
  local ok, why = LL.CheckRaiderMessage(data, {
    sender = sender,
    inRaid = r ~= nil,
    activeEntryId = active and active.id,
  })
  if not ok then return Drop(why) end
  return r, active
end

local function OnLootWire(_, tag, sender, data)
  if tag == "LMR" then
    if not LM:IsMaster() then return end
    local r, e = VerifyRaider(sender, data)
    if r and e and data.itemId > 0 then
      LL.SetEquipped(e, r.name, data.itemId)
      RequestRefresh()
    end
    return
  end
  if not VerifyAuthority(tag, sender, data) then return end
  if tag == "LMA" then
    designated = data.master
    RequestRefresh()
  elseif tag == "LME" then
    if popupEntry and popupEntry.entryId == data.entryId then
      if popup then popup:Hide() end
      popupEntry = nil
    end
    if not LM:IsMaster() then
      local e = LL.FindEntry(ObservedEvening(), data.entryId)
      if e and e.state == "rolling" then
        e.state, e.rollEndsAt = "confirm", nil
        RequestRefresh()
      end
    end
  elseif tag == "LMS" then
    if not LM:IsMaster() then
      local ov = ObservedEvening()
      local e = LL.FindEntry(ov, data.entryId)
      if not e then
        e = { id = data.entryId, itemId = data.itemId, name = ItemNameFor(data.itemId) or "",
          state = "rolling", rolls = {}, awards = {}, deliveries = {}, equipped = {} }
        ov.entries[#ov.entries + 1] = e
      end
      e.state, e.rollEndsAt = "rolling", data.endsAt > 0 and data.endsAt or nil
    end
    ShowPopup(data.entryId, data.itemId, data.endsAt, data.eligible)
  elseif tag == "LMW" then
    if popupEntry and popupEntry.entryId == data.entryId then
      if popup then popup:Hide() end
      popupEntry = nil
    end
    if not LM:IsMaster() then
      local e = LL.FindEntry(ObservedEvening(), data.entryId)
      if e then
        e.state = "awarded"
        e.awards[#e.awards + 1] = { winner = data.winner, kind = data.kind, roll = data.roll, t = Now() }
        RequestRefresh()
      end
    end
  end
end

local function OnRosterUpdate()
  if not IsInRaid or not IsInRaid() then
    designated = nil
    return
  end
  -- The leader repeats the assignment so late joiners know the loot master.
  if IsLeader() and designated and designated ~= "" and Now() - lastLmaSent >= LMA_RESEND_SEC then
    lastLmaSent = Now()
    GR.Comm:SendRaid(P.EncodeLMA(MyName(), NextSeq(), designated, Now()))
  end
end

-- UI: raider roll popup -----------------------------------------------------------

local function ItemTooltip(owner, link)
  if not link or not GameTooltip then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetHyperlink(link)
  GameTooltip:Show()
end

local function EnsurePopup()
  if popup then return popup end
  local s = Settings()
  popup = CreateFrame("Frame", "AngryMurlocsRollPopup", UIParent, "BasicFrameTemplateWithInset")
  popup:SetSize(340, 150)
  popup:SetFrameStrata("DIALOG")
  U.MakeMovable(popup, {
    getPoint = function() return s.popupPoint end,
    setPoint = function(pt) s.popupPoint = pt end,
    defaultFn = function(f) f:SetPoint("TOP", UIParent, "TOP", 0, -160) end,
  })
  popup.TitleText:SetText(U.L("LOOT_POPUP_TITLE"))

  local icon = CreateFrame("Button", nil, popup)
  icon:SetSize(36, 36)
  icon:SetPoint("TOPLEFT", 14, -32)
  icon.tex = icon:CreateTexture(nil, "ARTWORK")
  icon.tex:SetAllPoints()
  icon:SetScript("OnEnter", function(self) ItemTooltip(self, popup.link) end)
  icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
  popup.icon = icon

  popup.item = popup:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  popup.item:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -2)
  popup.item:SetWidth(270)
  popup.item:SetJustifyH("LEFT")

  popup.worn = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  popup.worn:SetPoint("TOPLEFT", popup.item, "BOTTOMLEFT", 0, -4)
  popup.worn:SetWidth(270)
  popup.worn:SetJustifyH("LEFT")

  popup.timer = popup:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  popup.timer:SetPoint("BOTTOMLEFT", 16, 14)

  local rollBtn = CreateFrame("Button", nil, popup, "UIPanelButtonTemplate")
  rollBtn:SetSize(100, 24)
  rollBtn:SetPoint("BOTTOMRIGHT", -16, 12)
  rollBtn:SetText(U.L("LOOT_POPUP_ROLL"))
  T.StylePrimaryButton(rollBtn)
  rollBtn:SetScript("OnClick", function()
    local pe = popupEntry
    if not pe then return end
    RandomRoll(1, 100)
    local worn = pe.slot and U.Plain(GetInventoryItemID("player", pe.slot)) or 0
    if LM:IsMaster() then
      local ev = ActiveEvening()
      local e = ev and LL.FindEntry(ev, pe.entryId)
      if e and worn and worn > 0 then LL.SetEquipped(e, MyName(), worn) end
    else
      GR.Comm:SendRaid(P.EncodeLMR(pe.entryId, worn or 0))
    end
    popup:Hide()
  end)

  local passBtn = CreateFrame("Button", nil, popup, "UIPanelButtonTemplate")
  passBtn:SetSize(80, 24)
  passBtn:SetPoint("RIGHT", rollBtn, "LEFT", -6, 0)
  passBtn:SetText(U.L("LOOT_POPUP_PASS"))
  if T and T.StyleButton then T.StyleButton(passBtn) end
  passBtn:SetScript("OnClick", function() popup:Hide() end)

  popup:SetScript("OnUpdate", function(self, elapsed)
    self._acc = (self._acc or 0) + elapsed
    if self._acc < 0.25 then return end
    self._acc = 0
    if not popupEntry then
      self:Hide()
      return
    end
    if popupEntry.endsAt > 0 then
      local left = math.max(0, popupEntry.endsAt - Now())
      self.timer:SetText(string.format(U.L("LOOT_SECONDS_LEFT"), left))
    else
      self.timer:SetText(U.L("LOOT_POPUP_OPEN"))
    end
    if not self.link then
      self.link = ItemLinkFor(popupEntry.itemId)
      if self.link then self.item:SetText(self.link) end
    end
  end)
  popup:Hide()
  return popup
end

ShowPopup = function(entryId, itemId, endsAt, eligible)
  if eligible then
    local me = MyName()
    local mine = false
    for _, n in ipairs(eligible) do
      if Same(n, me) then mine = true end
    end
    if not mine then return end
  end
  local slot = EquipSlotFor(itemId)
  popupEntry = { entryId = entryId, itemId = itemId, endsAt = endsAt, slot = slot }
  local p = EnsurePopup()
  p.link = ItemLinkFor(itemId)
  p.item:SetText(p.link or ("[" .. (ItemNameFor(itemId) or tostring(itemId)) .. "]"))
  local tex = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemId)
  p.icon.tex:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
  local worn = slot and U.Plain(GetInventoryItemLink("player", slot))
  if worn then
    p.worn:SetText(string.format(U.L("LOOT_POPUP_WORN"), worn))
  else
    p.worn:SetText(U.L("LOOT_POPUP_WORN_NONE"))
  end
  p:Show()
  EnsureTicker()
end

-- UI: export ----------------------------------------------------------------------

local function EnsureExport()
  if exportFrame then return exportFrame end
  exportFrame = CreateFrame("Frame", "AngryMurlocsLootExport", UIParent, "BasicFrameTemplateWithInset")
  exportFrame:SetSize(480, 220)
  exportFrame:SetFrameStrata("DIALOG")
  exportFrame:SetPoint("CENTER")
  U.MakeMovable(exportFrame, {})
  exportFrame.TitleText:SetText(U.L("LOOT_EXPORT_TITLE"))
  tinsert(UISpecialFrames, "AngryMurlocsLootExport")

  local hint = exportFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  hint:SetPoint("TOPLEFT", 14, -32)
  hint:SetWidth(450)
  hint:SetJustifyH("LEFT")
  hint:SetText(U.L("LOOT_EXPORT_HINT"))

  local scroll = CreateFrame("ScrollFrame", nil, exportFrame, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 14, -62)
  scroll:SetPoint("BOTTOMRIGHT", -34, 14)
  local edit = CreateFrame("EditBox", nil, scroll)
  edit:SetMultiLine(true)
  edit:SetFontObject(ChatFontNormal)
  edit:SetWidth(420)
  edit:SetAutoFocus(true)
  edit:SetScript("OnEscapePressed", function() exportFrame:Hide() end)
  -- Read only: typing restores the string.
  edit:SetScript("OnTextChanged", function(self, user)
    if user and exportFrame.text then
      self:SetText(exportFrame.text)
      self:HighlightText()
    end
  end)
  scroll:SetScrollChild(edit)
  exportFrame.edit = edit
  exportFrame:Hide()
  return exportFrame
end

function LM:ShowExport(ev)
  if not ev then
    U.Print(U.L("LOOT_NO_EVENING"))
    return
  end
  local text = LX.Build(ev, { exportedAt = Now(), version = GR.VERSION })
  local f = EnsureExport()
  f.text = text
  f:Show()
  f.edit:SetText(text)
  f.edit:SetFocus()
  f.edit:HighlightText()
end

-- UI: main window -------------------------------------------------------------------

local STATE_KEYS = {
  open = "LOOT_STATE_OPEN", rolling = "LOOT_STATE_ROLLING", confirm = "LOOT_STATE_CONFIRM",
  awarded = "LOOT_STATE_AWARDED", delivered = "LOOT_STATE_DELIVERED",
}

local function ShownEvening()
  if not LM:IsRecorder() and observed and not viewIndex then return observed, false end
  local st = Store()
  if not st or #st.evenings == 0 then return nil, false end
  local idx = viewIndex or #st.evenings
  if idx > #st.evenings then idx = #st.evenings end
  local ev = st.evenings[idx]
  return ev, ev and not ev.ending and LM:IsMaster()
end

local function SelectedEntry(ev)
  return ev and selectedId and LL.FindEntry(ev, selectedId) or nil
end

local function RaiderMenu(owner, onPick)
  local roster = Roster()
  if #roster == 0 then
    U.Print(U.L("LOOT_NOT_IN_RAID_SELF"))
    return
  end
  table.sort(roster, function(a, b) return a.name < b.name end)
  if MenuUtil and MenuUtil.CreateContextMenu then
    MenuUtil.CreateContextMenu(owner, function(_, root)
      for _, r in ipairs(roster) do
        root:CreateButton(r.name, function() onPick(r.name) end)
      end
    end)
  end
end

local function Button(parent, key, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22)
  b:SetText(U.L(key))
  b:SetScript("OnClick", onClick)
  if T and T.StyleButton then T.StyleButton(b) end
  return b
end

local function StateText(e)
  local text = U.L(STATE_KEYS[e.state] or "LOOT_STATE_OPEN")
  local w = LL.LastAward(e)
  if w and (e.state == "awarded" or e.state == "delivered") then
    text = text .. ": " .. w.winner
  end
  if e.state == "awarded" then
    text = text .. " · " .. U.L("LOOT_NOT_DELIVERED")
  end
  return text
end

local function EnsureFrame()
  if frame then return frame end
  local s = Settings()
  frame = CreateFrame("Frame", "AngryMurlocsLootFrame", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(640, 470)
  U.MakeMovable(frame, {
    getPoint = function() return s.point end,
    setPoint = function(pt) s.point = pt end,
    defaultFn = function(f) f:SetPoint("CENTER", UIParent, "CENTER", 0, 40) end,
  })
  tinsert(UISpecialFrames, "AngryMurlocsLootFrame")
  frame.TitleText:SetText(U.L("LOOT_WINDOW_TITLE"))

  frame.status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  frame.status:SetPoint("TOPLEFT", 14, -32)
  frame.status:SetWidth(330)
  frame.status:SetJustifyH("LEFT")

  frame.exportBtn = Button(frame, "LOOT_BTN_EXPORT", 120, function()
    LM:ShowExport((ShownEvening()))
  end)
  frame.exportBtn:SetPoint("TOPRIGHT", -12, -28)
  frame.eveningBtn = Button(frame, "LOOT_BTN_EVENING_START", 120, function()
    if ActiveEvening() then LM:EndEvening() else LM:StartEvening() end
  end)
  frame.eveningBtn:SetPoint("RIGHT", frame.exportBtn, "LEFT", -6, 0)
  frame.masterBtn = Button(frame, "LOOT_BTN_SET_MASTER", 110, function(self)
    RaiderMenu(self, function(name) LM:SetMaster(name) end)
  end)
  frame.masterBtn:SetPoint("TOPRIGHT", frame.exportBtn, "BOTTOMRIGHT", 0, -4)

  local prev = Button(frame, "LOOT_BTN_PREV", 26, function()
    local st = Store()
    if not st or #st.evenings == 0 then return end
    viewIndex = math.max(1, (viewIndex or #st.evenings) - 1)
    selectedId = nil
    Refresh()
  end)
  prev:SetPoint("TOPLEFT", 12, -52)
  local nextB = Button(frame, "LOOT_BTN_NEXT", 26, function()
    local st = Store()
    if not st then return end
    local idx = (viewIndex or #st.evenings) + 1
    viewIndex = idx < #st.evenings and idx or nil
    selectedId = nil
    Refresh()
  end)
  nextB:SetPoint("LEFT", prev, "RIGHT", 4, 0)
  frame.eveningLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  frame.eveningLabel:SetPoint("LEFT", nextB, "RIGHT", 8, 0)
  frame.eveningLabel:SetWidth(330)
  frame.eveningLabel:SetJustifyH("LEFT")

  -- Item list (left)
  local listBox = CreateFrame("Frame", nil, frame)
  listBox:SetPoint("TOPLEFT", 12, -84)
  listBox:SetSize(320, 372)
  T.ApplyPanelBackdrop(listBox, T.BG_ALT)
  local scroll = CreateFrame("ScrollFrame", nil, listBox, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 4, -4)
  scroll:SetPoint("BOTTOMRIGHT", -26, 4)
  listChild = CreateFrame("Frame", nil, scroll)
  listChild:SetSize(290, 10)
  scroll:SetScrollChild(listChild)
  frame.empty = listBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  frame.empty:SetPoint("CENTER")
  frame.empty:SetWidth(280)
  frame.empty:SetText(U.L("LOOT_EMPTY"))

  -- Detail (right)
  local box = CreateFrame("Frame", nil, frame)
  box:SetPoint("TOPLEFT", listBox, "TOPRIGHT", 8, 0)
  box:SetPoint("BOTTOMRIGHT", -12, 12)
  T.ApplyPanelBackdrop(box, T.BG_ALT)

  detail.box = box
  detail.item = CreateFrame("Button", nil, box)
  detail.item:SetPoint("TOPLEFT", 8, -8)
  detail.item:SetSize(270, 18)
  detail.item.text = detail.item:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  detail.item.text:SetAllPoints()
  detail.item.text:SetJustifyH("LEFT")
  detail.item:SetScript("OnEnter", function(self) ItemTooltip(self, self.link) end)
  detail.item:SetScript("OnLeave", function() GameTooltip:Hide() end)
  detail.state = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  detail.state:SetPoint("TOPLEFT", 8, -30)
  detail.state:SetWidth(270)
  detail.state:SetJustifyH("LEFT")
  detail.hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  detail.hint:SetPoint("TOPLEFT", 8, -46)
  detail.hint:SetWidth(270)
  detail.hint:SetJustifyH("LEFT")

  for i = 1, ROLL_ROWS do
    local row = CreateFrame("Button", nil, box)
    row:SetSize(270, 18)
    row:SetPoint("TOPLEFT", 8, -64 - (i - 1) * 19)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", 4, 0)
    row.name:SetWidth(170)
    row.name:SetJustifyH("LEFT")
    row.roll = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.roll:SetPoint("RIGHT", -4, 0)
    row:SetScript("OnClick", function(self)
      local ev = ShownEvening()
      local e = SelectedEntry(ev)
      if e and self.r and e.state == "confirm" and LM:IsMaster() then
        e.candidate = { player = self.r.player, roll = self.r.roll }
        Refresh()
      end
    end)
    T.ApplyRowChrome(row, i, false)
    rollRows[i] = row
  end

  -- Start roll / End roll (same button), countdown on or off with its length.
  detail.rollBtn = Button(box, "LOOT_BTN_START_ROLL", 134, function()
    local e = SelectedEntry(ShownEvening())
    if not e then return end
    if e.state == "rolling" then LM:EndRoll(e) else LM:StartRoll(e) end
  end)
  detail.rollBtn:SetPoint("BOTTOMLEFT", 8, 66)
  detail.countdownCb = CreateFrame("CheckButton", nil, box, "UICheckButtonTemplate")
  detail.countdownCb:SetSize(22, 22)
  detail.countdownCb:SetPoint("BOTTOMLEFT", detail.rollBtn, "TOPLEFT", -2, 4)
  detail.countdownCb:SetScript("OnClick", function(self)
    Settings().useCountdown = self:GetChecked() and true or false
    Refresh()
  end)
  local cdLabel = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  cdLabel:SetPoint("LEFT", detail.countdownCb, "RIGHT", 2, 0)
  cdLabel:SetText(U.L("LOOT_COUNTDOWN"))
  detail.countdownBox = CreateFrame("EditBox", nil, box, "InputBoxTemplate")
  detail.countdownBox:SetSize(36, 20)
  detail.countdownBox:SetPoint("LEFT", cdLabel, "RIGHT", 10, 0)
  detail.countdownBox:SetAutoFocus(false)
  detail.countdownBox:SetNumeric(true)
  detail.countdownBox:SetMaxLetters(3)
  local function SaveCountdown(self)
    Settings().countdown = LL.ClampCountdown(self:GetText())
    self:SetText(tostring(Settings().countdown))
    self:ClearFocus()
  end
  detail.countdownBox:SetScript("OnEnterPressed", SaveCountdown)
  detail.countdownBox:SetScript("OnEditFocusLost", SaveCountdown)
  local cdUnit = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  cdUnit:SetPoint("LEFT", detail.countdownBox, "RIGHT", 4, 0)
  cdUnit:SetText(U.L("LOOT_COUNTDOWN_UNIT"))
  detail.confirmBtn = Button(box, "LOOT_BTN_CONFIRM", 134, function()
    local e = SelectedEntry(ShownEvening())
    if e and e.candidate then LM:Award(e, e.candidate.player, "roll", e.candidate.roll) end
  end)
  detail.confirmBtn:SetPoint("LEFT", detail.rollBtn, "RIGHT", 4, 0)
  detail.manualBtn = Button(box, "LOOT_BTN_MANUAL", 134, function(self)
    local e = SelectedEntry(ShownEvening())
    if e then RaiderMenu(self, function(name) LM:Award(e, name, "manual") end) end
  end)
  detail.manualBtn:SetPoint("TOPLEFT", detail.rollBtn, "BOTTOMLEFT", 0, -4)
  detail.giveBtn = Button(box, "LOOT_BTN_GIVE", 134, function()
    local e = SelectedEntry(ShownEvening())
    if e then LM:GiveNow(e) end
  end)
  detail.giveBtn:SetPoint("LEFT", detail.manualBtn, "RIGHT", 4, 0)
  detail.deBtn = Button(box, "LOOT_BTN_DISENCHANT", 134, function()
    local e = SelectedEntry(ShownEvening())
    if e then LM:Award(e, MyName(), "disenchant") end
  end)
  detail.deBtn:SetPoint("TOPLEFT", detail.manualBtn, "BOTTOMLEFT", 0, -4)
  detail.bankBtn = Button(box, "LOOT_BTN_BANK", 134, function()
    local e = SelectedEntry(ShownEvening())
    if e then LM:Award(e, MyName(), "bank") end
  end)
  detail.bankBtn:SetPoint("LEFT", detail.deBtn, "RIGHT", 4, 0)

  frame:SetScript("OnShow", function()
    EnsureTicker()
    Refresh()
  end)
  frame:Hide()
  return frame
end

local function EntryRow(i)
  local row = listRows[i]
  if row then return row end
  row = CreateFrame("Button", nil, listChild)
  row:SetSize(290, ROW_H)
  row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(18, 18)
  row.icon:SetPoint("LEFT", 2, 0)
  row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.text:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
  row.text:SetWidth(160)
  row.text:SetJustifyH("LEFT")
  row.state = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  row.state:SetPoint("RIGHT", -4, 0)
  row.state:SetWidth(110)
  row.state:SetJustifyH("RIGHT")
  row:SetScript("OnClick", function(self)
    selectedId = self.entryId
    Refresh()
  end)
  row:SetScript("OnEnter", function(self)
    T.RowHoverEnter(self)
    ItemTooltip(self, self.link)
  end)
  row:SetScript("OnLeave", function(self)
    T.RowHoverLeave(self)
    GameTooltip:Hide()
  end)
  listRows[i] = row
  return row
end

local function SetEnabled(btn, on, visible)
  if visible == false then btn:Hide() return end
  btn:Show()
  if on then btn:Enable() else btn:Disable() end
end

Refresh = function()
  if not frame then return end
  -- Lost access (no longer leader / loot master): close.
  if frame:IsShown() and not CanOpenWindow() then
    frame:Hide()
    U.Print(U.L("LOOT_WINDOW_NO_ACCESS"))
    return
  end
  local ev, editable = ShownEvening()
  local master = LM:IsMaster()
  local s = Settings()
  detail.countdownCb:SetChecked(s.useCountdown)
  if not detail.countdownBox:HasFocus() then detail.countdownBox:SetText(tostring(s.countdown)) end
  if master then detail.countdownCb:Show() detail.countdownBox:Show() else detail.countdownCb:Hide() detail.countdownBox:Hide() end
  local masterName = LM:MasterName()
  if IsInRaid and IsInRaid() then
    frame.status:SetText(string.format(U.L("LOOT_STATUS_MASTER"), masterName or "?")
      .. (master and (" · " .. U.L("LOOT_STATUS_YOU")) or "")
      .. ((not master and LM:IsTracker()) and (" · " .. U.L("LOOT_STATUS_TRACKING")) or ""))
  else
    frame.status:SetText(U.L("LOOT_STATUS_NO_RAID"))
  end
  frame.eveningBtn:SetText(U.L(ActiveEvening() and "LOOT_BTN_EVENING_END" or "LOOT_BTN_EVENING_START"))
  local recorder = LM:IsRecorder()
  SetEnabled(frame.eveningBtn, recorder or ActiveEvening() ~= nil, recorder or ActiveEvening() ~= nil)
  local leads = IsLeader() and IsInRaid() and true or false
  SetEnabled(frame.masterBtn, leads, leads)
  SetEnabled(frame.exportBtn, ev ~= nil and ev ~= observed, true)

  if ev and ev ~= observed then
    local when = date and date("%d.%m. %H:%M", ev.start) or tostring(ev.start)
    frame.eveningLabel:SetText(string.format("%s · %s%s", when, ev.instance ~= "" and ev.instance or "?",
      ev.ending and "" or (" · " .. U.L("LOOT_EVENING_RUNNING"))))
  elseif ev then
    frame.eveningLabel:SetText(U.L("LOOT_EVENING_OBSERVED"))
  else
    frame.eveningLabel:SetText(U.L("LOOT_NO_EVENING"))
  end

  local entries = ev and ev.entries or {}
  for i, e in ipairs(entries) do
    local row = EntryRow(i)
    row.entryId = e.id
    row.link = e.link or ItemLinkFor(e.itemId)
    local tex = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(e.itemId)
    row.icon:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
    row.text:SetText(ItemLabel(e))
    row.state:SetText(StateText(e))
    if e.state == "awarded" then T.SetTextColor(row.state, T.WARN) else T.SetTextColor(row.state, T.MUTED) end
    T.ApplyRowChrome(row, i, e.id == selectedId)
    row:Show()
  end
  for i = #entries + 1, #listRows do listRows[i]:Hide() end
  listChild:SetHeight(math.max(10, #entries * ROW_H))
  if #entries == 0 then frame.empty:Show() else frame.empty:Hide() end

  local e = SelectedEntry(ev)
  local box = detail.box
  if not e then
    detail.item.text:SetText(U.L("LOOT_SELECT_ITEM"))
    detail.item.link = nil
    detail.state:SetText("")
    detail.hint:SetText("")
    for _, row in ipairs(rollRows) do row:Hide() end
    for _, b in ipairs({ detail.rollBtn, detail.confirmBtn, detail.manualBtn, detail.giveBtn, detail.deBtn, detail.bankBtn }) do
      SetEnabled(b, false, master)
    end
    return box
  end
  detail.item.link = e.link or ItemLinkFor(e.itemId)
  detail.item.text:SetText(ItemLabel(e))
  local stateText = StateText(e)
  if e.state == "rolling" and e.rollEndsAt then
    stateText = stateText .. " · " .. string.format(U.L("LOOT_SECONDS_LEFT"), math.max(0, e.rollEndsAt - Now()))
  elseif e.state == "rolling" then
    stateText = stateText .. " · " .. U.L("LOOT_ROLL_OPEN")
  end
  detail.state:SetText(stateText)
  local hint = ""
  if e.state == "confirm" and e.candidate then
    hint = string.format(U.L("LOOT_HINT_CONFIRM"), e.candidate.player, e.candidate.roll)
  elseif e.state == "awarded" and e.droppedAt then
    local left = LL.TradeTimeLeft(e, Now(), TradeLeftFromTooltip(e))
    if left > 0 then hint = string.format(U.L("LOOT_HINT_TRADE_LEFT"), math.ceil(left / 60)) end
  end
  detail.hint:SetText(hint)

  local rolls = e.rolls and LL.RoundRolls(e) or {}
  for i, row in ipairs(rollRows) do
    local r = rolls[i]
    if r then
      row.r = r
      local eq = e.equipped and LL.EquippedFor(e, r.player, Same)
      local eqName = eq and ItemNameFor(eq)
      row.name:SetText(r.player .. (eqName and ("  |cff9d9d9d" .. eqName .. "|r") or ""))
      row.roll:SetText(tostring(r.roll))
      T.ApplyRowChrome(row, i, e.candidate and e.candidate.player == r.player)
      row:Show()
    else
      row.r = nil
      row:Hide()
    end
  end

  local can = master and editable
  local rolling = RollingEntry(ev) ~= nil
  local open = e.state ~= "delivered"
  local isRolling = e.state == "rolling"
  detail.rollBtn:SetText(U.L(isRolling and "LOOT_BTN_END_ROLL" or "LOOT_BTN_START_ROLL"))
  SetEnabled(detail.rollBtn, can and (isRolling or (open and not rolling)), master)
  SetEnabled(detail.confirmBtn, can and e.state == "confirm" and e.candidate ~= nil, master)
  SetEnabled(detail.manualBtn, can and open and e.state ~= "rolling", master)
  SetEnabled(detail.giveBtn, can and e.state == "awarded", master)
  SetEnabled(detail.deBtn, can and open and e.state ~= "rolling", master)
  SetEnabled(detail.bankBtn, can and open and e.state ~= "rolling", master)
  return box
end

function LM:Toggle()
  if frame and frame:IsShown() then
    frame:Hide()
    return false
  end
  if not CanOpenWindow() then
    U.Print(U.L("LOOT_WINDOW_NO_ACCESS"))
    return false
  end
  EnsureFrame():Show()
  return true
end

-- Events ------------------------------------------------------------------------

local HANDLERS = {
  LOOT_OPENED = OnLootOpened,
  LOOT_CLOSED = function() wipe(pendingMaster) end,
  LOOT_SLOT_CLEARED = OnLootSlotCleared,
  CHAT_MSG_LOOT = OnChatLoot,
  CHAT_MSG_SYSTEM = OnSystemMessage,
  ENCOUNTER_END = OnEncounterEnd,
  GROUP_ROSTER_UPDATE = function()
    OnRosterUpdate()
    RequestRefresh()
  end,
  PARTY_LEADER_CHANGED = function() designated = nil RequestRefresh() end,
  INSPECT_READY = OnInspectReady,
  TRADE_SHOW = OnTradeShow,
  TRADE_PLAYER_ITEM_CHANGED = SnapshotTrade,
  TRADE_ACCEPT_UPDATE = SnapshotTrade,
  TRADE_CLOSED = OnTradeClosed,
  UI_INFO_MESSAGE = OnInfoMessage,
}

function LM:OnEnable()
  Settings()
  if not eventFrame then
    eventFrame = CreateFrame("Frame")
    eventFrame:SetScript("OnEvent", function(_, event, ...)
      local fn = HANDLERS[event]
      if fn then fn(...) end
    end)
  end
  for event in pairs(HANDLERS) do
    U.SafeRegisterEvent(eventFrame, event)
  end
  GR:BindMessage(self, "LOOT_WIRE", OnLootWire)
  if ActiveEvening() then EnsureTicker() end
end

-- /am loot [quality 0-5 | master <name> | countdown <seconds>|on|off]
function LM:Slash(arg)
  arg = arg or ""
  local cd = arg:match("^countdown%s*(%S*)$")
  if cd then
    local s = Settings()
    if cd == "off" then
      s.useCountdown = false
    elseif cd == "on" then
      s.useCountdown = true
    elseif tonumber(cd) then
      s.useCountdown, s.countdown = true, LL.ClampCountdown(cd)
    end
    U.Print(s.useCountdown and string.format(U.L("LOOT_COUNTDOWN_ON"), s.countdown) or U.L("LOOT_COUNTDOWN_OFF"))
    RequestRefresh()
    return
  end
  local q = arg:match("^quality%s+(%d)$")
  if q then
    Settings().minQuality = tonumber(q)
    U.Print(string.format(U.L("LOOT_MIN_QUALITY_SET"), tonumber(q)))
    return
  end
  local who = arg:match("^master%s*(.*)$")
  if who then
    self:SetMaster(who)
    return
  end
  self:Toggle()
end

function LM:OnDisable()
  GR:UnbindMessages(self)
  GR:ReleaseEventFrame(eventFrame)
  eventFrame = nil
  if ticker then ticker:Cancel() end
  ticker = nil
end

-- Test hooks (CLI): no WoW frames needed.
LM._test = {
  OnSystemMessage = OnSystemMessage,
  OnLootWire = OnLootWire,
  OnInfoMessage = OnInfoMessage,
  OnTradeShow = OnTradeShow,
  SnapshotTrade = SnapshotTrade,
  OnChatLoot = OnChatLoot,
  OnLootOpened = OnLootOpened,
  OnEncounterEnd = OnEncounterEnd,
  ActiveEvening = ActiveEvening,
  SetDesignated = function(n) designated = n end,
  Dropped = function() return dropped end,
  NextSeq = NextSeq,
  PopupEntry = function() return popupEntry end,
}
