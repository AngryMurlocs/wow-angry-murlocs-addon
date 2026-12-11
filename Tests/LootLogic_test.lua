-- From repo root: luajit Tests/LootLogic_test.lua
AngryMurlocs = AngryMurlocs or {}
dofile("Core/LootLogic.lua")

local LL = AngryMurlocs.LootLogic

local fails = 0
local function check(name, cond)
  if cond then
    print("OK  " .. name)
  else
    fails = fails + 1
    print("FAIL " .. name)
  end
end

-- Roll parsing: the format comes from the client's RANDOM_ROLL_RESULT.
local EN = "%s rolls %d (%d-%d)"
local DE = "%s würfelt. Ergebnis: %d (%d-%d)"
local rpEn = LL.BuildRollPattern(EN)
local rpDe = LL.BuildRollPattern(DE)
check("pattern en built", rpEn ~= nil)
check("pattern de built", rpDe ~= nil)

local n, r, lo, hi = LL.ParseRoll("Mira rolls 87 (1-100)", rpEn)
check("en parse", n == "Mira" and r == 87 and lo == 1 and hi == 100)
n, r, lo, hi = LL.ParseRoll("Jörn Äxtebrecher würfelt. Ergebnis: 12 (1-100)", rpDe)
check("de parse with space and umlauts", n == "Jörn Äxtebrecher" and r == 12 and lo == 1 and hi == 100)
n, r = LL.ParseRoll("Mira-Realm rolls 5 (1-50)", rpEn)
check("en parse other range", n == "Mira-Realm" and r == 5)
check("en pattern ignores de text", LL.ParseRoll("Mira würfelt. Ergebnis: 12 (1-100)", rpEn) == nil)
check("garbage", LL.ParseRoll("Mira says hi", rpEn) == nil)
check("non-string", LL.ParseRoll(nil, rpEn) == nil)
local rpPos = LL.BuildRollPattern("%2$d (%3$d-%4$d) : %1$s")
n, r, lo, hi = LL.ParseRoll("42 (1-100) : Tok", rpPos)
check("positional format", n == "Tok" and r == 42 and lo == 1 and hi == 100)
check("bad format rejected", LL.BuildRollPattern("%s rolls") == nil)
check("magic chars escaped", LL.BuildRollPattern("%s [rolls]. %d (%d-%d)?") ~= nil
  and select(2, LL.ParseRoll("A [rolls]. 3 (1-100)?", LL.BuildRollPattern("%s [rolls]. %d (%d-%d)?"))) == 3)

-- Rules -------------------------------------------------------------------
local ev = LL.NewEvening("Grubb", 1000, "MC")
check("evening id", ev.id == "Grubb-1000")
local e = LL.AddItem(ev, { itemId = 5, name = "Thing", quality = 4 }, 1100)
check("entry open", e.state == "open")
check("roll before start rejected", select(2, LL.AddRoll(e, "A", 50, 1, 100, 1101, {})) == "not_rolling")
LL.StartRoll(e, 1200, 20)
check("state rolling", e.state == "rolling" and e.rollEndsAt == 1220)
check("range 1-50 rejected", select(2, LL.AddRoll(e, "A", 30, 1, 50, 1201, {})) == "range")
check("range 2-100 rejected", select(2, LL.AddRoll(e, "A", 30, 2, 100, 1201, {})) == "range")
check("non raider rejected", select(2, LL.AddRoll(e, "Stranger", 99, 1, 100, 1201, { isRaider = false })) == "not_raider")
check("first roll ok", LL.AddRoll(e, "A", 30, 1, 100, 1201, { isRaider = true }))
check("second roll same player ignored", select(2, LL.AddRoll(e, "a", 99, 1, 100, 1202, {})) == "duplicate")
check("custom same fn", select(2, LL.AddRoll(e, "A-Realm", 99, 1, 100, 1202, {
  same = function(x, y) return x:match("^[^-]+"):lower() == y:match("^[^-]+"):lower() end,
})) == "duplicate")
check("late roll rejected", select(2, LL.AddRoll(e, "B", 99, 1, 100, 1222, {})) == "late")
check("roll in grace ok", LL.AddRoll(e, "B", 60, 1, 100, 1221, {}))
check("only first roll stored", #e.rolls == 2)
local res = LL.FinishRoll(e)
check("winner B", res.kind == "winner" and res.player == "B" and res.roll == 60)
check("state confirm with candidate", e.state == "confirm" and e.candidate.player == "B")
-- Master picks someone else instead.
LL.Award(e, "A", "roll", 1230, { roll = 30 })
check("awarded other", e.state == "awarded" and LL.LastAward(e).winner == "A")

-- Nobody rolls
local e2 = LL.AddItem(ev, { itemId = 6, name = "Other" }, 1300)
check("counter increments", e2.id == "Grubb-1300-2")
LL.StartRoll(e2, 1300, 20)
check("no rolls -> none", LL.FinishRoll(e2).kind == "none" and e2.state == "open")
check("finish twice is nil", LL.FinishRoll(e2) == nil)

-- Three-way tie, then tie again among two, then winner
local e3 = LL.AddItem(ev, { itemId = 7 }, 1400)
LL.StartRoll(e3, 1400, 20)
LL.AddRoll(e3, "A", 70, 1, 100, 1401, {})
LL.AddRoll(e3, "B", 70, 1, 100, 1402, {})
LL.AddRoll(e3, "C", 70, 1, 100, 1403, {})
LL.AddRoll(e3, "D", 10, 1, 100, 1404, {})
res = LL.FinishRoll(e3)
check("three-way tie", res.kind == "tie" and #res.players == 3)
LL.StartRoll(e3, 1430, 20, res.players)
check("D not eligible on re-roll", select(2, LL.AddRoll(e3, "D", 100, 1, 100, 1431, {})) == "not_eligible")
check("A re-rolls (new round)", LL.AddRoll(e3, "A", 40, 1, 100, 1431, {}))
LL.AddRoll(e3, "B", 40, 1, 100, 1432, {})
res = LL.FinishRoll(e3)
check("C did not roll, A/B tie again", res.kind == "tie" and #res.players == 2)
LL.StartRoll(e3, 1460, 20, res.players)
LL.AddRoll(e3, "B", 3, 1, 100, 1461, {})
LL.AddRoll(e3, "A", 2, 1, 100, 1462, {})
res = LL.FinishRoll(e3)
check("B wins third round", res.kind == "winner" and res.player == "B" and res.roll == 3)
check("all rolls kept for export", #e3.rolls == 8)
check("round rolls sorted", LL.RoundRolls(e3)[1].player == "B")

-- Equipped item lookup
LL.SetEquipped(e3, "B", 123)
check("equipped lookup", LL.EquippedFor(e3, "b") == 123)
check("equipped rejects 0", not LL.SetEquipped(e3, "C", 0))

-- Trade matching ------------------------------------------------------------
local tv = LL.NewEvening("M", 0, "")
local a1 = LL.AddItem(tv, { itemId = 100 }, 10)
local a2 = LL.AddItem(tv, { itemId = 100 }, 11)
local a3 = LL.AddItem(tv, { itemId = 200 }, 12)
LL.Award(a1, "X", "roll", 20, { roll = 50 })
LL.Award(a2, "Y", "roll", 21, { roll = 60 })
local m = LL.MatchTrade(tv, "Y", { 100 }, 30)
check("trade picks the award for the partner", #m == 1 and m[1].entry == a2 and m[1].action == "delivered")
check("other award untouched", a1.state == "awarded")
m = LL.MatchTrade(tv, "Z", { 200 }, 31)
check("unawarded item -> W trade + D trade", #m == 1 and m[1].action == "traded"
  and LL.LastAward(a3).kind == "trade" and LL.LastAward(a3).winner == "Z" and a3.deliveries[1].via == "trade")
m = LL.MatchTrade(tv, "Q", { 100 }, 32)
check("item awarded to X given to Q -> trade", #m == 1 and m[1].entry == a1 and LL.LastAward(a1).winner == "Q")
check("unknown item ignored", #LL.MatchTrade(tv, "Q", { 999 }, 33) == 0)
check("delivered item not matched again", #LL.MatchTrade(tv, "Q", { 100 }, 34) == 0)

-- Two copies in one trade settle two entries
local tv2 = LL.NewEvening("M", 0, "")
local b1 = LL.AddItem(tv2, { itemId = 9 }, 1)
local b2 = LL.AddItem(tv2, { itemId = 9 }, 2)
m = LL.MatchTrade(tv2, "P", { 9, 9 }, 5)
check("two copies two entries", #m == 2 and b1.state == "delivered" and b2.state == "delivered")

-- Master loot delivery
local tv3 = LL.NewEvening("M", 0, "")
local c1 = LL.AddItem(tv3, { itemId = 1 }, 1)
LL.Award(c1, "P", "manual", 2)
LL.Deliver(c1, "P", "master", 3)
check("master delivery", c1.state == "delivered" and c1.deliveries[1].via == "master")
check("bad kind rejected", LL.Award(c1, "P", "greed", 4) == nil)

-- Trade window warnings
local wv = LL.NewEvening("M", 0, "")
local w1 = LL.AddItem(wv, { itemId = 1 }, 1000)
local w2 = LL.AddItem(wv, { itemId = 2 }, 1000)
LL.Award(w2, "P", "bank", 1001, { keep = true })
check("bound loot trade window is four hours", LL.TRADE_WINDOW == 4 * 3600)
check("no warning early", #LL.TradeWarnings(wv, 1000 + 14400 - 901) == 0)
local warn = LL.TradeWarnings(wv, 1000 + 14400 - 900)
check("warning at 15 min", #warn == 1 and warn[1].entry == w1)
check("warning once", #LL.TradeWarnings(wv, 1000 + 14400 - 100) == 0)
-- Time read from the item tooltip wins over the estimate from the drop time.
local tv = LL.NewEvening("M", 0, "")
local t1 = LL.AddItem(tv, { itemId = 1 }, 1000)
local fromTooltip = function(e) if e == t1 then return 600 end end
check("tooltip time used", LL.TradeTimeLeft(t1, 1001, 600) == 600 and LL.TradeTimeLeft(t1, 1001) == 14399)
local tw = LL.TradeWarnings(tv, 1001, fromTooltip)
check("warning from tooltip time", #tw == 1 and tw[1].left == 600)

-- Tooltip line "... for the next %s." (BIND_TRADE_TIME_REMAINING)
local EN_TRADE = "You may trade this item with players that were also eligible to loot this item for the next %s."
local DE_TRADE = "Ihr könnt diesen Gegenstand für die nächsten %s mit Spielern handeln, die ebenfalls berechtigt waren, diese Beute zu erhalten."
local TP = LL.ParseTradeTimeLeft
check("EN hours and minutes", TP(EN_TRADE:format("3 hours 59 min"), EN_TRADE) == 3 * 3600 + 59 * 60)
check("EN one hour", TP(EN_TRADE:format("1 hour"), EN_TRADE) == 3600)
check("EN minutes only", TP(EN_TRADE:format("12 min"), EN_TRADE) == 720)
check("EN seconds", TP(EN_TRADE:format("45 sec"), EN_TRADE) == 45)
check("DE Std. and Min.", TP(DE_TRADE:format("1 Std. 5 Min."), DE_TRADE) == 3900)
check("DE Sek.", TP(DE_TRADE:format("30 Sek."), DE_TRADE) == 30)
check("other tooltip line", TP("Soulbound", EN_TRADE) == nil and TP(nil, EN_TRADE) == nil)
check("no format", TP(EN_TRADE:format("1 hour"), nil) == nil)
check("unknown unit", TP(EN_TRADE:format("2 fortnights"), EN_TRADE) == nil)

-- Items owed to a player (awarded, not yet handed over), oldest first
local ov = LL.NewEvening("M", 0, "")
local o1 = LL.AddItem(ov, { itemId = 11 }, 10)
local o2 = LL.AddItem(ov, { itemId = 12 }, 20)
local o3 = LL.AddItem(ov, { itemId = 13 }, 30)
local o4 = LL.AddItem(ov, { itemId = 14 }, 40)
LL.Award(o1, "Tok", "roll", 11, { roll = 50 })
LL.Award(o2, "Mira", "manual", 21)
LL.Award(o3, "tok", "manual", 31)
LL.Award(o4, "Tok", "manual", 41)
LL.Deliver(o4, "Tok", "trade", 42)
local owed = LL.OwedTo(ov, "Tok")
check("owed items oldest first, delivered skipped", #owed == 2 and owed[1] == o1 and owed[2] == o3)
check("nothing owed", #LL.OwedTo(ov, "Jorn") == 0 and #LL.OwedTo(nil, "Tok") == 0)

-- Bosses
local bv = LL.NewEvening("M", 0, "")
LL.AddBoss(bv, 1, "A", 100)
LL.AddBoss(bv, 2, "B", 500)
check("recent encounter", LL.RecentEncounter(bv, 600) == 2)
check("encounter too old", LL.RecentEncounter(bv, 5000) == nil)
check("same boss later counts again", LL.AddBoss(bv, 1, "A", 100 + 3600) ~= nil)

-- Authority: raid leader, else the appointed loot master; master looter too
local A = function(o) o.same = o.same or LL.DefaultSame return LL.IsAuthority(o) end
check("leader without appointment", A({ name = "Grubb", leader = "Grubb" }))
check("raider is no authority", not A({ name = "Mira", leader = "Grubb" }))
check("appointed replaces leader", A({ name = "Jorn", leader = "Grubb", designated = "Jorn" })
  and not A({ name = "Grubb", leader = "Grubb", designated = "Jorn" }))
check("empty appointment = leader", A({ name = "Grubb", leader = "Grubb", designated = "" }))
check("master looter counts too", A({ name = "Tok", leader = "Grubb", designated = "Jorn", masterLooter = "Tok" }))
check("no name, no authority", not A({ name = nil, leader = "Grubb" }) and not A({ name = "Grubb" }))

-- Window access
local W = LL.CanOpenWindow
check("authority in raid opens", W({ inRaid = true, isAuthority = true }))
check("authority outside raid denied", not W({ inRaid = false, isAuthority = true }))
check("raider denied", not W({ inRaid = true, isAuthority = false }))
check("tracker in raid opens", W({ inRaid = true, isTracker = true }))
check("tracker outside raid denied", not W({ inRaid = false, isTracker = true }))

-- Guild ranks that may track loot without handing it out.
check("tracker ranks", LL.IsTrackerRank("Gezeitenorakel") and LL.IsTrackerRank("Orakel") and LL.IsTrackerRank("Gezeitenlord"))
check("tracker rank with spaces around", LL.IsTrackerRank(" Orakel "))
check("other ranks are no trackers", not LL.IsTrackerRank("Murloc") and not LL.IsTrackerRank("Orakelchen")
  and not LL.IsTrackerRank("") and not LL.IsTrackerRank(nil))

-- Sequence numbers (replay guard)
check("next seq rises from stored", LL.NextSeq(5, 3) == 6)
check("next seq never below wall time", LL.NextSeq(5, 1000) == 1000 and LL.NextSeq(nil, 0) == 1)
local seqs = {}
check("first seq accepted", LL.AcceptSeq(seqs, "grubb", 100))
check("duplicate dropped", not LL.AcceptSeq(seqs, "grubb", 100))
check("higher accepted", LL.AcceptSeq(seqs, "grubb", 105))
check("slightly late one inside the window accepted once", LL.AcceptSeq(seqs, "grubb", 103)
  and not LL.AcceptSeq(seqs, "grubb", 103))
check("old one outside the window dropped", not LL.AcceptSeq(seqs, "grubb", 105 - LL.SEQ_WINDOW))
check("other sender has its own counter", LL.AcceptSeq(seqs, "jorn", 1))
check("bad seq dropped", not LL.AcceptSeq(seqs, "grubb", nil) and not LL.AcceptSeq(seqs, nil, 200))

-- Authority messages: sender verified against this client's own state
local C = LL.CheckAuthorityMessage
local function Ctx(o)
  o.same = LL.DefaultSame
  o.seqs = o.seqs or {}
  o.key = o.key or (o.sender and o.sender:lower())
  return o
end
check("leader appointment ok", C("LMA", { from = "Grubb", seq = 1 }, Ctx({ sender = "Grubb", senderIsLeader = true })))
check("secret sender dropped", select(2, C("LMA", { from = "Grubb", seq = 1 }, Ctx({ sender = nil, senderIsLeader = true }))) == "unverified")
check("from must equal sender", select(2, C("LMS", { from = "Grubb", seq = 1 }, Ctx({ sender = "Tok", senderIsAuthority = true }))) == "spoofed")
check("appointment only from the leader", select(2, C("LMA", { from = "Jorn", seq = 1 }, Ctx({ sender = "Jorn", senderIsAuthority = true }))) == "not_leader")
check("roll start only from the authority", select(2, C("LMS", { from = "Tok", seq = 1 }, Ctx({ sender = "Tok", senderIsLeader = true }))) == "not_authority")
check("award from the authority ok", C("LMW", { from = "Jorn", seq = 1 }, Ctx({ sender = "Jorn", senderIsAuthority = true })))
check("unknown tag dropped", select(2, C("LMX", { from = "Grubb", seq = 1 }, Ctx({ sender = "Grubb", senderIsAuthority = true, senderIsLeader = true }))) == "unknown")
local shared = {}
check("replay dropped", C("LMW", { from = "Jorn", seq = 9 }, Ctx({ sender = "Jorn", senderIsAuthority = true, seqs = shared }))
  and select(2, C("LMW", { from = "Jorn", seq = 9 }, Ctx({ sender = "Jorn", senderIsAuthority = true, seqs = shared }))) == "replay")
check("rejected message does not use up its seq", not C("LMW", { from = "Jorn", seq = 10 }, Ctx({ sender = "Jorn", seqs = shared }))
  and C("LMW", { from = "Jorn", seq = 10 }, Ctx({ sender = "Jorn", senderIsAuthority = true, seqs = shared })))

-- Raider messages (equipped item): any raid member, only for the active entry
local R = LL.CheckRaiderMessage
check("raider for active entry ok", R({ entryId = "e1" }, { sender = "Mira", inRaid = true, activeEntryId = "e1" }))
check("raider secret sender dropped", select(2, R({ entryId = "e1" }, { sender = nil, inRaid = true, activeEntryId = "e1" })) == "unverified")
check("outsider dropped", select(2, R({ entryId = "e1" }, { sender = "Bob", inRaid = false, activeEntryId = "e1" })) == "not_raider")
check("other entry dropped", select(2, R({ entryId = "e0" }, { sender = "Mira", inRaid = true, activeEntryId = "e1" })) == "inactive"
  and select(2, R({ entryId = "e1" }, { sender = "Mira", inRaid = true })) == "inactive")

-- Prune
local list = {}
for i = 1, 25 do list[i] = { id = i } end
LL.PruneEvenings(list, 20)
check("prune keeps 20 newest", #list == 20 and list[1].id == 6 and list[20].id == 25)

-- Awards close an open roll and delivered entries cannot be rolled
local x = LL.AddItem(ev, { itemId = 8 }, 1500)
LL.StartRoll(x, 1500, 20)
LL.Award(x, "M", "disenchant", 1505, { keep = true })
check("disenchant by master closes entry", x.state == "delivered" and x.rollEndsAt == nil)
check("no roll on delivered", select(2, LL.StartRoll(x, 1510, 20)) == "delivered")

-- Open roll (no countdown) and countdown helpers.
do
  local o = { id = "o", state = "open", rolls = {}, awards = {}, deliveries = {} }
  check("open roll starts", LL.StartRoll(o, 5000, 0) and o.state == "rolling" and o.rollEndsAt == nil)
  check("open roll takes rolls much later", LL.AddRoll(o, "A", 50, 1, 100, 9000, {}))
  check("open roll finishes on demand", LL.FinishRoll(o).kind == "winner" and o.state == "confirm")
  local c = { id = "c", state = "open", rolls = {}, awards = {}, deliveries = {} }
  LL.StartRoll(c, 5000, 30)
  check("countdown roll has an end", c.rollEndsAt == 5030)

  check("countdown default", LL.ClampCountdown(nil) == 20 and LL.ClampCountdown("x") == 20)
  check("countdown clamped", LL.ClampCountdown(1) == 5 and LL.ClampCountdown(500) == 120
    and LL.ClampCountdown(45) == 45 and LL.ClampCountdown(12.6) == 13)

  local done = {}
  check("no tick early", LL.CountdownTick(20, 15, done) == nil)
  check("tick at 10", LL.CountdownTick(20, 10, done) == 10)
  done[10] = true
  check("tick 10 only once", LL.CountdownTick(20, 9, done) == nil)
  check("tick at 5", LL.CountdownTick(20, 4.5, done) == 5)
  done[5] = true
  check("no tick after 5", LL.CountdownTick(20, 1, done) == nil)
  check("no tick at zero", LL.CountdownTick(20, 0, {}) == nil)
  check("short countdown skips 10", LL.CountdownTick(8, 7.5, {}) == nil and LL.CountdownTick(8, 5, {}) == 5)
  check("10 s countdown: no tick at start", LL.CountdownTick(10, 10, {}) == nil)

  local seqs = {}
  local ctx = { sender = "Mira", seqs = seqs, key = "mira", senderIsAuthority = false }
  check("roll end needs the loot master",
    select(2, LL.CheckAuthorityMessage("LME", { from = "Mira", seq = 1 }, ctx)) == "not_authority")
  ctx.senderIsAuthority = true
  check("roll end from the loot master", LL.CheckAuthorityMessage("LME", { from = "Mira", seq = 1 }, ctx))
end

-- Own loot from chat: only the client's own-loot lines count. Group loot rolls
-- ("X has selected Greed", "Need Roll - 87 for ...", "X won: ...") must not.
do
  local LINK = "|cffa335ee|Hitem:16672::::::::60:::::|h[Stulpen der Elemente]|h|r"
  local EN = { "You receive loot: %s.", "You receive loot: %sx%d." }
  local DE = { "Ihr erhaltet Beute: %s.", "Ihr erhaltet Beute: %sx%d." }
  check("own loot en", LL.IsSelfLoot("You receive loot: " .. LINK .. ".", EN))
  check("own loot en multiple", LL.IsSelfLoot("You receive loot: " .. LINK .. "x2.", EN))
  check("own loot de", LL.IsSelfLoot("Ihr erhaltet Beute: " .. LINK .. ".", DE))
  local others = {
    "Mira receives loot: " .. LINK .. ".",
    "Mira won: " .. LINK,
    "You won: " .. LINK,
    "Mira has selected Greed for: " .. LINK,
    "You have selected Need for: " .. LINK,
    "Greed Roll - 87 for " .. LINK .. " by Mira",
    "Bananamixa erhält Beute: " .. LINK .. ".",
    "Bedarfswurf - 87 für " .. LINK .. " von Mira",
  }
  local leaked = 0
  for _, m in ipairs(others) do
    if LL.IsSelfLoot(m, EN) or LL.IsSelfLoot(m, DE) then leaked = leaked + 1 end
  end
  check("roll and other players' loot lines rejected", leaked == 0)
  check("no formats or no message", not LL.IsSelfLoot("You receive loot: " .. LINK .. ".", {}) and not LL.IsSelfLoot(nil, EN))
  check("format without a link rejected", not LL.IsSelfLoot("You receive loot: nothing.", EN))
end

-- Group loot winners from chat: classic ("%s won: %s") and the newer lines
-- with the roll ("%1$s won: %3$s |cff818181(Need - %2$d)|r").
do
  local LINK = "|cffa335ee|Hitem:16672::::::::60:::::|h[Stulpen der Elemente]|h|r"
  local F = {
    { fmt = "%s won: %s" },
    { fmt = "You won: %s", self = true },
    { fmt = "%1$s won: %3$s |cff818181(Need - %2$d)|r" },
    { fmt = "You won: %2$s |cff818181(Greed - %1$d)|r", self = true },
    { fmt = "%1$s gewinnt: %3$s |cff818181(Bedarf - %2$d)|r" },
  }
  local w, link, roll = LL.ParseRollWon("Mira won: " .. LINK, F, "Grubb")
  check("won classic", w == "Mira" and link == LINK and roll == nil)
  w, link = LL.ParseRollWon("You won: " .. LINK, F, "Grubb")
  check("you won classic", w == "Grubb" and link == LINK)
  w, link, roll = LL.ParseRollWon("Mira won: " .. LINK .. " |cff818181(Need - 87)|r", F, "Grubb")
  check("won with need roll", w == "Mira" and link == LINK and roll == 87)
  w, link, roll = LL.ParseRollWon("You won: " .. LINK .. " |cff818181(Greed - 12)|r", F, "Grubb")
  check("you won with greed roll", w == "Grubb" and link == LINK and roll == 12)
  w, link, roll = LL.ParseRollWon("Jörn Äxtebrecher gewinnt: " .. LINK .. " |cff818181(Bedarf - 5)|r", F, "Grubb")
  check("won de with space in the name", w == "Jörn Äxtebrecher" and link == LINK and roll == 5)
  check("won line without a link rejected", LL.ParseRollWon("Mira won: nothing", F, "Grubb") == nil)
  check("other loot lines are no win", LL.ParseRollWon("Mira has selected Greed for: " .. LINK, F, "Grubb") == nil)
  check("no message", LL.ParseRollWon(nil, F, "Grubb") == nil)

  -- Recording: an open entry from the loot window gets the winner, otherwise
  -- the item is added once. The winner already holds it (delivered).
  local ev = LL.NewEvening("Grubb", 1000, "UBRS")
  local fromWindow = LL.AddItem(ev, { itemId = 16672, name = "Stulpen" }, 1000)
  local e, created = LL.RecordGroupWin(ev, { itemId = 16672, name = "Stulpen" }, "Mira", 87, 1030)
  check("win fills the open window entry", e == fromWindow and not created and #ev.entries == 1)
  check("win is a delivered roll award", e.state == "delivered" and LL.LastAward(e).winner == "Mira"
    and LL.LastAward(e).kind == "roll" and LL.LastAward(e).roll == 87)
  e, created = LL.RecordGroupWin(ev, { itemId = 16672, name = "Stulpen" }, "Tok", nil, 1040)
  check("second drop of the same item is a new entry", created and #ev.entries == 2 and e.droppedAt == 1040)
  local old = LL.AddItem(ev, { itemId = 18047, name = "Flammen" }, 1000)
  e, created = LL.RecordGroupWin(ev, { itemId = 18047, name = "Flammen" }, "Tok", 50, 1000 + 601)
  check("open entry older than 10 minutes is not reused", created and old.state == "open")
end

print(string.format("\n%d failures", fails))
if fails > 0 then
  error(fails .. " test failures")
end
