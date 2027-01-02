-- Requests for items in the guild bank (pure rules, no WoW APIs).
--
--   open -> approved -> given          declined (whoever may take it out) and canceled (requester) end it too
--
--   BKR|1|<live>|<id>|<who>|<item>|<count>|<tab>|<t>|<note>|<status>|<by>|<at>|<reason>|<giver>|<given>
--     live = 1: sent by the person who just did it; 0: passed on to somebody who was away
--   BKA|1|<q>|<sums>    checksums of 32 groups of requests (by time); q = 1 asks for what differs
--
-- Saved: store.requests[id] = { id, who, item, count, tab, t, note, s, by, at, reason, giver, given }
--   by, at = who approved, declined or canceled it and when; giver, given = who handed it over
local GR = AngryMurlocs or {}
AngryMurlocs = GR
local Req = {}
GR.BankRequests = Req

Req.MAX_OPEN = 10 -- per person
Req.KEEP_CLOSED = 1000
Req.MAX_NOTE = 80 -- bytes
Req.MAX_COUNT = 100000
local GROUPS, WIDTH, SPAN = 32, 5, 2 * 86400
local MAX_SKEW = 300
local STAGE = { open = 1, approved = 2, given = 3, declined = 3, canceled = 3 }

function Req.Closed(r) return STAGE[r.s] == 3 end
function Req.Last(r) return r.given or r.at or r.t end

local function All(store)
  store.requests = store.requests or {}
  return store.requests
end

local function Clean(s, max)
  s = tostring(s or ""):gsub("[|%c]", " ")
  if #s <= max then return s end
  s = s:sub(1, max)
  -- do not cut a letter in half
  return (s:gsub("[\192-\255][\128-\191]*$", ""))
end

function Req.OpenOf(store, who, same)
  local n = 0
  for _, r in pairs(All(store)) do
    if not Req.Closed(r) and same(r.who, who) then n = n + 1 end
  end
  return n
end

-- Approved but not handed over yet: { [tab] = { [item] = count } }.
function Req.Reserved(store)
  local out = {}
  for _, r in pairs(All(store)) do
    if r.s == "approved" then
      out[r.tab] = out[r.tab] or {}
      out[r.tab][r.item] = (out[r.tab][r.item] or 0) + r.count
    end
  end
  return out
end

-- want = { who, item, count, tab, note }
function Req.New(store, want, now, random, same)
  if Req.OpenOf(store, want.who, same) >= Req.MAX_OPEN then return nil, "many" end
  local r = { id = now .. "-" .. random, who = want.who, item = want.item, count = want.count, tab = want.tab,
    t = now, note = Clean(want.note, Req.MAX_NOTE), s = "open" }
  All(store)[r.id] = r
  return r
end

-- what: "approve" | "decline" | "give" | "cancel". Returns the changed request or nil, reason.
function Req.Act(store, id, what, actor, now, reason, same)
  local r = All(store)[id]
  if not r then return nil, "gone" end
  if Req.Closed(r) or what == "approve" and r.s ~= "open" then return nil, "done" end
  local mine = same(r.who, actor)
  if (what == "cancel") ~= mine then return nil, "own" end
  now = math.max(now, Req.Last(r))
  if what == "give" then
    if r.s == "open" then r.by, r.at = actor, now end
    r.s, r.giver, r.given = "given", actor, now
  else
    r.s = what == "approve" and "approved" or what == "decline" and "declined" or "canceled"
    r.by, r.at = actor, now
    r.reason = what == "decline" and Clean(reason, Req.MAX_NOTE) or nil
  end
  return r
end

function Req.Encode(r, live)
  return string.format("BKR|1|%d|%s|%s|%d|%d|%d|%d|%s|%s|%s|%s|%s|%s|%s", live and 1 or 0, r.id, Clean(r.who, 96), r.item,
    r.count, r.tab, r.t, r.note or "", r.s, Clean(r.by, 96), r.at or "", r.reason or "", Clean(r.giver, 96), r.given or "")
end

local function Whole(s, min, max)
  local n = type(s) == "string" and s:match("^%d+$") and tonumber(s)
  return n and n >= min and n <= max and n or nil
end

-- request, live; nil when anything does not fit together.
function Req.Decode(rest, now)
  local p = {}
  for f in (tostring(rest or "") .. "|"):gmatch("([^|]*)|") do p[#p + 1] = f end
  if #p < 15 or p[1] ~= "1" or rest:find("%c") then return nil end
  local max = now + MAX_SKEW
  local r = { id = p[3]:match("^%d+%-%d+$"), who = p[4], item = Whole(p[5], 1, 2^31 - 1), count = Whole(p[6], 1, Req.MAX_COUNT),
    tab = Whole(p[7], 1, 20), t = Whole(p[8], 1, max), note = p[9], s = p[10], by = p[11] ~= "" and p[11] or nil,
    at = Whole(p[12], 1, max), reason = p[13] ~= "" and p[13] or nil, giver = p[14] ~= "" and p[14] or nil,
    given = Whole(p[15], 1, max) }
  if not (r.id and r.item and r.count and r.tab and r.t) or r.who == "" or not STAGE[r.s] or #r.id > 24 then return nil end
  if #r.who > 96 or #r.note > Req.MAX_NOTE or #(r.reason or "") > Req.MAX_NOTE or #(r.by or "") > 96 or #(r.giver or "") > 96 then return nil end
  if r.s == "open" then
    r.by, r.at, r.reason = nil, nil, nil
  elseif not r.by or not r.at or r.at < r.t then
    return nil
  end
  if r.s ~= "given" then
    r.giver, r.given = nil, nil
  elseif not r.giver or not r.given or r.given < r.at then
    return nil
  end
  return r, p[2] == "1"
end

-- Later stage wins, in the same stage the earlier one, so everybody ends up with the same.
local function Better(new, old)
  local a, b = STAGE[new.s], STAGE[old.s]
  if a ~= b then return a > b end
  if Req.Last(new) ~= Req.Last(old) then return Req.Last(new) < Req.Last(old) end
  return Req.Encode(new) < Req.Encode(old)
end

local function Trim(all)
  local closed = {}
  for _, r in pairs(all) do if Req.Closed(r) then closed[#closed + 1] = r end end
  if #closed <= Req.KEEP_CLOSED then return end
  table.sort(closed, function(a, b)
    if Req.Last(a) ~= Req.Last(b) then return Req.Last(a) > Req.Last(b) end
    return a.id < b.id
  end)
  for i = Req.KEEP_CLOSED + 1, #closed do all[closed[i].id] = nil end
end

-- Takes over a received request. who = { sender, live, same(a, b), may(name, tab) -> true | false | nil }.
-- Returns the request when something changed.
function Req.Take(store, r, who)
  local all = All(store)
  local old = all[r.id]
  if old and not (who.same(old.who, r.who) and old.item == r.item and old.count == r.count and old.tab == r.tab and old.t == r.t) then
    return nil
  end
  local own = r.by ~= nil and who.same(r.by, r.who)
  if r.s ~= "open" and own ~= (r.s == "canceled") then return nil end
  if r.giver and who.same(r.giver, r.who) then return nil end
  if who.live then
    local actor = r.giver or r.by or r.who
    if not who.same(actor, who.sender) then return nil end
    if (r.s == "approved" or r.s == "declined" or r.s == "given") and who.may(actor, r.tab) == false then return nil end
  end
  if old and not Better(r, old) then return nil end
  -- passed on ones arrive in any order, a withdrawal maybe after the next request
  local max = who.live and Req.MAX_OPEN or 3 * Req.MAX_OPEN
  if not old and not Req.Closed(r) and Req.OpenOf(store, r.who, who.same) >= max then return nil end
  all[r.id] = r
  Trim(all)
  return all[r.id]
end

-- Checksums ----------------------------------------------------------------

local function State(r) return r.id .. r.s .. Req.Last(r) end
Req.State = State
-- Two days of requests share a group: whoever was away misses neighbours.
function Req.Group(id) return math.floor(tonumber(id:match("^%d+")) / SPAN) % GROUPS + 1 end

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
function Req.Sums(store)
  local sums = {}
  for i = 1, GROUPS do sums[i] = 0 end
  for id, r in pairs(All(store)) do
    local g = Req.Group(id)
    sums[g] = (sums[g] + 1 + GR.BankStock.Sum(State(r))) % 36 ^ WIDTH
  end
  for i, n in ipairs(sums) do
    local s = ""
    for _ = 1, WIDTH do
      local d = n % 36
      s, n = DIGITS:sub(d + 1, d + 1) .. s, (n - d) / 36
    end
    sums[i] = s
  end
  return table.concat(sums)
end

function Req.EncodeSums(store, asking) return string.format("BKA|1|%d|%s", asking and 1 or 0, Req.Sums(store)) end

function Req.DecodeSums(rest)
  local q, sums = tostring(rest or ""):match("^1|([01])|(%w+)$")
  if not q or #sums ~= GROUPS * WIDTH then return nil end
  return sums, q == "1"
end

-- { [group] = true } where the two differ, or nil when all is equal.
function Req.Differ(a, b)
  local out
  for g = 1, GROUPS do
    local from = (g - 1) * WIDTH + 1
    if a:sub(from, from + WIDTH - 1) ~= b:sub(from, from + WIDTH - 1) then
      out = out or {}
      out[g] = true
    end
  end
  return out
end

return Req
