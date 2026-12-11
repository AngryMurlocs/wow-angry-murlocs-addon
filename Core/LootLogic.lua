-- Loot master core logic (no WoW APIs). Safe for CLI unit tests.
--
-- One raid evening:
--   { id = "<master>-<start>", master, start, ending, instance, counter,
--     bosses = { { encounterId, name, t } },
--     entries = { entry, ... } }               -- in drop order
-- One item to hand out:
--   { id = "<master>-<unix>-<counter>", itemId, name, link, quality, droppedAt,
--     encounterId, state, round, rollEndsAt, eligible = { names } | nil,
--     rolls = { { player, roll, t, round } }, equipped = { [player] = itemId },
--     candidate = { player, roll } | nil,
--     awards = { { winner, t, kind, roll, prevId, prevName } },
--     deliveries = { { to, t, via } } }
-- States: open -> rolling -> confirm -> awarded -> delivered.
-- A tie in the highest roll starts a re-roll among the tied players (same entry,
-- next round); every roll stays in `rolls`, so the export carries extra L lines.
local GR = AngryMurlocs or {}
AngryMurlocs = GR
local LL = {}
GR.LootLogic = LL

LL.ROLL_SECONDS = 20
LL.ROLL_GRACE = 1        -- chat lag after the countdown hits zero
LL.COUNTDOWN_MIN = 5
LL.COUNTDOWN_MAX = 120
LL.COUNTDOWN_TICKS = { 10, 5 }  -- seconds left announced in raid chat
LL.ROLL_MIN = 1
LL.ROLL_MAX = 100
LL.TRADE_WINDOW = 14400  -- bound raid loot can be traded for four hours (estimate when
                         -- the item tooltip cannot be read)
LL.TRADE_WARN = 900      -- warn 15 minutes before that ends
LL.MAX_EVENINGS = 20
LL.BOSS_DEDUP_SEC = 600

LL.STATES = { open = 1, rolling = 2, confirm = 3, awarded = 4, delivered = 5 }
LL.KINDS = { roll = true, manual = true, trade = true, disenchant = true, bank = true }

local function DefaultSame(a, b)
  if type(a) ~= "string" or type(b) ~= "string" then return false end
  return a:lower() == b:lower()
end
LL.DefaultSame = DefaultSame

-- Roll chat parsing -------------------------------------------------------

-- fmt: the client's RANDOM_ROLL_RESULT, e.g. "%s rolls %d (%d-%d)" or
-- "%s würfelt. Ergebnis: %d (%d-%d)". Positional "%1$s" forms work too.
-- Returns { pattern, order } where order[i] is the argument index of capture i.
function LL.BuildRollPattern(fmt)
  if type(fmt) ~= "string" or fmt == "" then return nil end
  local parts = { "^" }
  local order = {}
  local nextArg = 0
  local pos = 1
  while pos <= #fmt do
    local s, e, argNo, kind = fmt:find("%%(%d*)%$?([sd])", pos)
    if not s then
      parts[#parts + 1] = (fmt:sub(pos):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
      break
    end
    parts[#parts + 1] = (fmt:sub(pos, s - 1):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
    local idx
    if argNo ~= "" then
      idx = tonumber(argNo)
    else
      nextArg = nextArg + 1
      idx = nextArg
    end
    order[#order + 1] = idx
    parts[#parts + 1] = kind == "s" and "(.+)" or "(%d+)"
    pos = e + 1
  end
  parts[#parts + 1] = "$"
  if #order ~= 4 then return nil end
  return { pattern = table.concat(parts), order = order }
end

-- Own loot from chat. formats: the client's LOOT_ITEM_SELF and
-- LOOT_ITEM_SELF_MULTIPLE, e.g. "You receive loot: %s." / "Ihr erhaltet Beute: %s.".
-- Only a whole-line match with an item link counts, so group loot roll lines
-- ("X has selected Greed for: ...", "X won: ...") and other players' loot never do.
local function FormatToPattern(fmt)
  local parts = { "^" }
  local pos = 1
  while pos <= #fmt do
    local s, e, kind = fmt:find("%%%d*%$?([sd])", pos)
    if not s then
      parts[#parts + 1] = (fmt:sub(pos):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
      break
    end
    parts[#parts + 1] = (fmt:sub(pos, s - 1):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
    parts[#parts + 1] = kind == "s" and ".+" or "%d+"
    pos = e + 1
  end
  parts[#parts + 1] = "$"
  return table.concat(parts)
end

function LL.IsSelfLoot(msg, formats)
  if type(msg) ~= "string" or not msg:find("|Hitem:", 1, true) then return false end
  for _, fmt in ipairs(formats or {}) do
    if type(fmt) == "string" and fmt ~= "" and msg:find(FormatToPattern(fmt)) then
      return true
    end
  end
  return false
end

-- Group loot winners from chat. formats: { { fmt = LOOT_ROLL_WON, ... },
-- { fmt = LOOT_ROLL_YOU_WON, self = true }, ... }, also the forms with the roll
-- ("%1$s won: %3$s |cff818181(Need - %2$d)|r"). Returns winner, link, roll|nil.
local function BuildWonPattern(fmt)
  local parts = { "^" }
  local caps = {}
  local nextArg = 0
  local pos = 1
  while pos <= #fmt do
    local s, e, argNo, kind = fmt:find("%%(%d*)%$?([sd])", pos)
    if not s then
      parts[#parts + 1] = (fmt:sub(pos):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
      break
    end
    parts[#parts + 1] = (fmt:sub(pos, s - 1):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
    caps[#caps + 1] = kind
    parts[#parts + 1] = kind == "s" and "(.+)" or "(%d+)"
    pos = e + 1
  end
  parts[#parts + 1] = "$"
  return table.concat(parts), caps
end

function LL.ParseRollWon(msg, formats, selfName)
  if type(msg) ~= "string" or not msg:find("|Hitem:", 1, true) then return nil end
  -- Most specific first, by fixed text length: "You won: %s" before "%s won: %s",
  -- the forms with "(Need - %d)" before the plain ones. Otherwise "You" or
  -- "Mira won: [item] (Need - 87)" would match the plain form.
  local list = {}
  for _, f in ipairs(formats or {}) do
    if type(f.fmt) == "string" and f.fmt ~= "" then
      local pattern, caps = BuildWonPattern(f.fmt)
      local fixed = #(f.fmt:gsub("%%%d*%$?[sd]", ""))
      list[#list + 1] = { pattern = pattern, caps = caps, self = f.self, fixed = fixed, n = #list }
    end
  end
  table.sort(list, function(a, b)
    if a.fixed ~= b.fixed then return a.fixed > b.fixed end
    return a.n < b.n
  end)
  for _, f in ipairs(list) do
    local got = { msg:match(f.pattern) }
    if #got > 0 and #got == #f.caps then
      local winner, link, roll = f.self and selfName or nil, nil, nil
      for i, v in ipairs(got) do
        if f.caps[i] == "d" then
          roll = tonumber(v)
        elseif v:find("|Hitem:", 1, true) then
          link = v
        elseif not f.self then
          winner = v
        end
      end
      if winner and winner ~= "" and link then return winner, link, roll end
    end
  end
  return nil
end

-- A group loot win: the open entry of that item from the loot window (at most
-- 10 minutes old, no award yet) gets the winner, otherwise the item is added.
-- The game already gave it to the winner, so the entry ends delivered.
-- Returns entry, created.
LL.GROUP_WIN_MATCH = 600
function LL.RecordGroupWin(ev, item, winner, roll, t)
  local e
  for _, x in ipairs(ev.entries) do
    if x.itemId == tonumber(item.itemId) and x.state == "open" and #x.awards == 0
      and t - (x.droppedAt or 0) <= LL.GROUP_WIN_MATCH then
      e = x
      break
    end
  end
  local created = e == nil
  if created then e = LL.AddItem(ev, item, t) end
  LL.Award(e, winner, "roll", t, { roll = roll, keep = true })
  return e, created
end

-- Returns name, roll, lo, hi (numbers) or nil.
function LL.ParseRoll(msg, rp)
  if type(msg) ~= "string" or not rp then return nil end
  local caps = { msg:match(rp.pattern) }
  if #caps ~= 4 then return nil end
  local args = {}
  for i = 1, 4 do args[rp.order[i]] = caps[i] end
  local name = args[1]
  local roll, lo, hi = tonumber(args[2]), tonumber(args[3]), tonumber(args[4])
  if not name or name == "" or not roll or not lo or not hi then return nil end
  return name, roll, lo, hi
end

-- Evenings ----------------------------------------------------------------

function LL.NewEvening(master, start, instance)
  return {
    id = tostring(master) .. "-" .. tostring(start),
    master = master,
    start = start,
    ending = nil,
    instance = instance or "",
    counter = 0,
    bosses = {},
    entries = {},
  }
end

function LL.EndEvening(ev, t)
  if ev and not ev.ending then ev.ending = t end
end

-- Same boss twice within a few minutes (ENCOUNTER_END seen twice) counts once.
function LL.AddBoss(ev, encounterId, name, t)
  encounterId = tonumber(encounterId)
  if not ev or not encounterId then return nil end
  for _, b in ipairs(ev.bosses) do
    if b.encounterId == encounterId and math.abs((b.t or 0) - t) < LL.BOSS_DEDUP_SEC then
      return nil
    end
  end
  local b = { encounterId = encounterId, name = name or "", t = t }
  ev.bosses[#ev.bosses + 1] = b
  return b
end

-- Latest boss killed at most `window` seconds before t (drops belong to it).
function LL.RecentEncounter(ev, t, window)
  local best
  for _, b in ipairs(ev and ev.bosses or {}) do
    if b.t <= t and (t - b.t) <= (window or 600) and (not best or b.t >= best.t) then
      best = b
    end
  end
  return best and best.encounterId or nil
end

function LL.AddItem(ev, item, t)
  ev.counter = (ev.counter or 0) + 1
  local e = {
    id = string.format("%s-%d-%d", tostring(ev.master), t, ev.counter),
    itemId = tonumber(item.itemId),
    name = item.name or "",
    link = item.link,
    quality = tonumber(item.quality) or 0,
    droppedAt = t,
    encounterId = item.encounterId,
    state = "open",
    round = 0,
    rolls = {},
    equipped = {},
    awards = {},
    deliveries = {},
  }
  ev.entries[#ev.entries + 1] = e
  return e
end

function LL.FindEntry(ev, id)
  for _, e in ipairs(ev and ev.entries or {}) do
    if e.id == id then return e end
  end
  return nil
end

-- Rolls -------------------------------------------------------------------

-- Countdown length from the settings: whole seconds, COUNTDOWN_MIN..MAX.
function LL.ClampCountdown(s)
  s = tonumber(s)
  if not s then return LL.ROLL_SECONDS end
  s = math.floor(s + 0.5)
  return math.max(LL.COUNTDOWN_MIN, math.min(LL.COUNTDOWN_MAX, s))
end

-- Which "seconds left" mark to announce now, if any: each tick once (done[tick]),
-- only ticks shorter than the whole countdown, never at zero.
function LL.CountdownTick(seconds, left, done)
  if not left or left <= 0 then return nil end
  for _, tick in ipairs(LL.COUNTDOWN_TICKS) do
    if tick < (seconds or 0) and left <= tick and left > tick - 5 and not (done and done[tick]) then
      return tick
    end
  end
  return nil
end

-- seconds: countdown length; 0 = open roll that runs until the loot master
-- ends it (rollEndsAt nil). eligible: names for a re-roll, nil = every raid member.
function LL.StartRoll(e, now, seconds, eligible)
  if not e then return false, "no_entry" end
  if e.state == "delivered" then return false, "delivered" end
  seconds = seconds or LL.ROLL_SECONDS
  e.round = (e.round or 0) + 1
  e.state = "rolling"
  e.rollSeconds = seconds
  e.rollEndsAt = seconds > 0 and (now + seconds) or nil
  e.eligible = eligible
  e.candidate = nil
  return true
end

local function InList(list, name, same)
  for _, n in ipairs(list) do
    if same(n, name) then return true end
  end
  return false
end

-- opts: { isRaider = bool, same = fn(a, b) }
-- Only the first roll per player per round counts, only exactly 1-100, only
-- while the window is open, only from raid members (and the tied ones on a re-roll).
function LL.AddRoll(e, player, roll, lo, hi, now, opts)
  opts = opts or {}
  local same = opts.same or DefaultSame
  if not e or e.state ~= "rolling" then return false, "not_rolling" end
  if e.rollEndsAt and now > e.rollEndsAt + LL.ROLL_GRACE then return false, "late" end
  if lo ~= LL.ROLL_MIN or hi ~= LL.ROLL_MAX then return false, "range" end
  roll = tonumber(roll)
  if not roll or roll < lo or roll > hi or math.floor(roll) ~= roll then return false, "range" end
  if opts.isRaider == false then return false, "not_raider" end
  if e.eligible and not InList(e.eligible, player, same) then return false, "not_eligible" end
  for _, r in ipairs(e.rolls) do
    if r.round == e.round and same(r.player, player) then return false, "duplicate" end
  end
  local r = { player = player, roll = roll, t = now, round = e.round }
  e.rolls[#e.rolls + 1] = r
  return true, r
end

function LL.SetEquipped(e, player, itemId)
  itemId = tonumber(itemId)
  if not e or not player or not itemId or itemId <= 0 then return false end
  e.equipped = e.equipped or {}
  e.equipped[player] = itemId
  return true
end

function LL.EquippedFor(e, player, same)
  same = same or DefaultSame
  for name, id in pairs(e and e.equipped or {}) do
    if same(name, player) then return id end
  end
  return nil
end

-- Rolls of the current round, highest first (earlier roll first on equal value).
function LL.RoundRolls(e)
  local list = {}
  for i, r in ipairs(e and e.rolls or {}) do
    if r.round == e.round then list[#list + 1] = { r = r, i = i } end
  end
  table.sort(list, function(a, b)
    if a.r.roll ~= b.r.roll then return a.r.roll > b.r.roll end
    return a.i < b.i
  end)
  local out = {}
  for i, x in ipairs(list) do out[i] = x.r end
  return out
end

-- Closes the current round. Returns
--   { kind = "winner", player, roll }  -> state confirm, candidate set
--   { kind = "tie", players, roll }    -> caller starts a re-roll among players
--   { kind = "none" }                  -> nobody rolled, state back to open
function LL.FinishRoll(e)
  if not e or e.state ~= "rolling" then return nil end
  local rolls = LL.RoundRolls(e)
  if #rolls == 0 then
    e.state = "open"
    e.rollEndsAt = nil
    return { kind = "none" }
  end
  local top = rolls[1].roll
  local tied = {}
  for _, r in ipairs(rolls) do
    if r.roll == top then tied[#tied + 1] = r.player end
  end
  if #tied > 1 then
    e.rollEndsAt = nil
    return { kind = "tie", players = tied, roll = top }
  end
  e.state = "confirm"
  e.rollEndsAt = nil
  e.candidate = { player = rolls[1].player, roll = top }
  return { kind = "winner", player = rolls[1].player, roll = top }
end

-- Awards and delivery ------------------------------------------------------

-- opts: { roll, prevId, prevName, keep = true when the item stays with the
-- loot master (bank, disenchant by the master): nothing left to hand over }
function LL.Award(e, winner, kind, now, opts)
  opts = opts or {}
  if not e or not winner or winner == "" then return nil, "no_winner" end
  if not LL.KINDS[kind] then return nil, "bad_kind" end
  local w = {
    winner = winner,
    t = now,
    kind = kind,
    roll = opts.roll,
    prevId = tonumber(opts.prevId),
    prevName = opts.prevName,
  }
  e.awards[#e.awards + 1] = w
  e.candidate = nil
  e.rollEndsAt = nil
  e.eligible = nil
  e.state = opts.keep and "delivered" or "awarded"
  return w
end

function LL.LastAward(e)
  local list = e and e.awards
  return list and list[#list] or nil
end

function LL.Deliver(e, to, via, now)
  if not e or not to then return nil end
  local d = { to = to, t = now, via = via == "master" and "master" or "trade" }
  e.deliveries[#e.deliveries + 1] = d
  e.state = "delivered"
  return d
end

-- Entries awarded to name and not yet handed over, oldest first.
function LL.OwedTo(ev, name, same)
  same = same or DefaultSame
  local out = {}
  for _, e in ipairs(ev and ev.entries or {}) do
    local w = e.state == "awarded" and LL.LastAward(e)
    if w and same(w.winner, name) then out[#out + 1] = e end
  end
  return out
end

-- A completed trade: partner received itemIds from the loot master.
-- Each item settles at most one entry (oldest first):
--   awarded to partner          -> D trade                ("delivered")
--   any other undelivered entry -> W trade + D trade       ("traded")
-- Returns { { entry, action } }.
function LL.MatchTrade(ev, partner, itemIds, now, same)
  same = same or DefaultSame
  local results = {}
  local used = {}
  for _, rawId in ipairs(itemIds or {}) do
    local id = tonumber(rawId)
    local hit, action
    for _, e in ipairs(ev and ev.entries or {}) do
      if not used[e] and e.itemId == id and e.state == "awarded" then
        local w = LL.LastAward(e)
        if w and same(w.winner, partner) then
          hit, action = e, "delivered"
          break
        end
      end
    end
    if not hit then
      for _, e in ipairs(ev and ev.entries or {}) do
        if not used[e] and e.itemId == id and e.state ~= "delivered" then
          hit, action = e, "traded"
          break
        end
      end
    end
    if hit then
      used[hit] = true
      if action == "traded" then
        LL.Award(hit, partner, "trade", now)
      end
      LL.Deliver(hit, partner, "trade", now)
      results[#results + 1] = { entry = hit, action = action }
    end
  end
  return results
end

-- Seconds left to trade e: from the item tooltip when known, else estimated
-- from the drop time.
function LL.TradeTimeLeft(e, now, fromTooltip)
  if type(fromTooltip) == "number" then return fromTooltip end
  return (e and e.droppedAt or 0) + LL.TRADE_WINDOW - now
end

-- Undelivered entries whose trade window ends within TRADE_WARN.
-- leftFn(e) may return the seconds left read from the item tooltip.
-- Each entry is returned once (e.tradeWarned is set).
function LL.TradeWarnings(ev, now, leftFn)
  local out = {}
  for _, e in ipairs(ev and ev.entries or {}) do
    if e.state ~= "delivered" and not e.tradeWarned then
      local left = LL.TradeTimeLeft(e, now, leftFn and leftFn(e))
      if left <= LL.TRADE_WARN and left > 0 then
        e.tradeWarned = true
        out[#out + 1] = { entry = e, left = left }
      end
    end
  end
  return out
end

-- Tooltip line of a tradeable bound item, e.g. "... for the next 1 hour 55 min."
-- fmt: the client's BIND_TRADE_TIME_REMAINING. Returns seconds or nil.
local UNIT_SECONDS = { h = 3600, st = 3600, m = 60, s = 1 }

function LL.ParseTradeTimeLeft(line, fmt)
  if type(line) ~= "string" or type(fmt) ~= "string" then return nil end
  local s, e = fmt:find("%s", 1, true)
  if not s then return nil end
  local function Esc(x) return (x:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
  local pattern = "^" .. Esc(fmt:sub(1, s - 1)) .. "(.-)" .. Esc(fmt:sub(e + 1)) .. "$"
  local text = line:match(pattern)
  if not text then return nil end
  local total, found = 0, false
  for n, unit in text:gmatch("(%d+)%s*([^%d%s]*)") do
    unit = unit:lower()
    local mult = UNIT_SECONDS[unit:sub(1, 2)] or UNIT_SECONDS[unit:sub(1, 1)]
    if unit:sub(1, 1) == "s" and unit:sub(1, 2) ~= "st" then mult = 1 end
    if not mult then return nil end
    total = total + tonumber(n) * mult
    found = true
  end
  return found and total or nil
end

-- Authority ----------------------------------------------------------------
-- Every client decides this from its own game state: the raid leader, or the
-- loot master the raid leader appointed (LMA, accepted only from the current
-- leader). With master loot as the loot method the game's master looter counts too.

-- o: { name, leader, designated = name | "" | nil, masterLooter, same }
function LL.IsAuthority(o)
  o = o or {}
  local same = o.same or DefaultSame
  local name = o.name
  if type(name) ~= "string" or name == "" then return false end
  if o.masterLooter and same(name, o.masterLooter) then return true end
  if type(o.designated) == "string" and o.designated ~= "" then
    return same(name, o.designated)
  end
  return o.leader ~= nil and same(name, o.leader)
end

-- Guild ranks that may track loot in a raid without being the loot master:
-- they open the window, record into their own evening and export it, but
-- cannot start rolls or hand out items.
LL.TRACKER_RANKS = { Gezeitenorakel = true, Orakel = true, Gezeitenlord = true }

function LL.IsTrackerRank(rankName)
  if type(rankName) ~= "string" then return false end
  local name = rankName:match("^%s*(.-)%s*$")
  return LL.TRACKER_RANKS[name] == true
end

-- Only the authority and trackers open the loot master window, and only in a
-- raid. Everyone else still gets the roll popup.
-- o: { inRaid, isAuthority, isTracker }
function LL.CanOpenWindow(o)
  o = o or {}
  return (o.inRaid and (o.isAuthority or o.isTracker)) and true or false
end

-- Message checks ------------------------------------------------------------
-- Each client checks every loot message against its own game state and drops
-- what does not fit. Names that are secret values arrive as nil (U.Plain) and
-- count as unverified.

LL.SEQ_WINDOW = 16       -- slightly late sequence numbers still count, once
LL.AUTHORITY_TAGS = { LMA = "leader", LMS = "authority", LME = "authority", LMW = "authority" }

-- Next own sequence number: rises from the stored one (SavedVariables) and
-- never falls below the wall clock, so it keeps rising even if the store is lost.
function LL.NextSeq(stored, now)
  local n = (tonumber(stored) or 0) + 1
  now = tonumber(now) or 0
  if now > n then n = now end
  return n
end

-- seqs: { [senderKey] = { max, seen = { [seq] = true } } }.
-- Accepts a sequence number once; drops duplicates and ones far behind the newest.
function LL.AcceptSeq(seqs, key, seq)
  if type(seqs) ~= "table" or key == nil or type(seq) ~= "number" then return false end
  local st = seqs[key]
  if not st then
    st = { max = 0, seen = {} }
    seqs[key] = st
  end
  if st.seen[seq] or seq <= st.max - LL.SEQ_WINDOW then return false end
  st.seen[seq] = true
  if seq > st.max then
    st.max = seq
    for k in pairs(st.seen) do
      if k <= seq - LL.SEQ_WINDOW then st.seen[k] = nil end
    end
  end
  return true
end

-- tag: LMA / LMS / LME / LMW; data: decoded message with `from` and `seq`.
-- ctx: { sender (plain name or nil), same, senderIsLeader, senderIsAuthority, seqs, key }
-- Returns true, or false + reason: unknown, unverified, spoofed, not_leader,
-- not_authority, replay. The sequence number is used up only when all else fits.
function LL.CheckAuthorityMessage(tag, data, ctx)
  ctx = ctx or {}
  local need = LL.AUTHORITY_TAGS[tag]
  if not need or type(data) ~= "table" then return false, "unknown" end
  local sender = ctx.sender
  if type(sender) ~= "string" or sender == "" or ctx.key == nil then return false, "unverified" end
  local same = ctx.same or DefaultSame
  if not same(data.from, sender) then return false, "spoofed" end
  if need == "leader" and not ctx.senderIsLeader then return false, "not_leader" end
  if need == "authority" and not ctx.senderIsAuthority then return false, "not_authority" end
  if not LL.AcceptSeq(ctx.seqs, ctx.key, data.seq) then return false, "replay" end
  return true
end

-- Equipped-item reply from a raider: any raid member, only for the entry that
-- is rolling right now.
-- ctx: { sender (plain name or nil), inRaid, activeEntryId }
function LL.CheckRaiderMessage(data, ctx)
  ctx = ctx or {}
  if type(ctx.sender) ~= "string" or ctx.sender == "" then return false, "unverified" end
  if not ctx.inRaid then return false, "not_raider" end
  if type(data) ~= "table" or not ctx.activeEntryId or data.entryId ~= ctx.activeEntryId then
    return false, "inactive"
  end
  return true
end

-- Keeps the newest `max` evenings (list is oldest first).
function LL.PruneEvenings(list, max)
  max = max or LL.MAX_EVENINGS
  while #list > max do
    table.remove(list, 1)
  end
  return list
end

return LL
