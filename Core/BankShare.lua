-- The guild-bank log on the wire (pure rules, no WoW APIs).
--
--   BKD|1|<record>;<record>;...   what somebody read or received
--     item record:  <k>,<t>,<tab>,<item>,<count>,<who>,<n>   k = i in, o out, m moved
--     gold record:  <k>,<t>,<copper>,<who>,<n>               k = g in, w out, r repair, b tab bought, f for a tab
--     n = how many equal ones (five equal stacks put in together are n = 5)
--   BKQ|1|<q>|<day>|<sums>        checksums of the 30 days up to <day>; q = 1 asks for what differs
--
-- Everything is passed on; the pages show each member only the tabs they may see.
local GR = AngryMurlocs or {}
AngryMurlocs = GR
local Share = {}
GR.BankShare = Share

Share.KEEP = 30 * 86400
Share.DAYS = 30
local DAY, WIDTH = 86400, 5
local MAX_BYTES = 230
local MAX_SKEW = 300
local MAX_EQUAL = 100

local ITEM = { i = "deposit", o = "withdraw", m = "move" }
local GOLD = { g = "depositMoney", w = "withdrawMoney", r = "repair", b = "buyTab", f = "withdrawForTab" }
local LETTER = {}
for k, kind in pairs(ITEM) do LETTER[kind] = k end
for k, kind in pairs(GOLD) do LETTER[kind] = k end

-- One record as it is sent, without the number; nil when it cannot be sent.
function Share.Text(r)
  local who, k = type(r.who) == "string" and r.who or "", LETTER[r.kind]
  if not k or who == "" or #who > 48 or who:find("[|;,%c]") then return nil end
  if ITEM[k] then return string.format("%s,%d,%d,%d,%d,%s", k, r.t, r.tab or 0, r.item, r.count, who) end
  return string.format("%s,%d,%.0f,%s", k, r.t, r.money, who)
end

-- List of messages, each short enough for one addon message.
function Share.Encode(records)
  local out, line = {}, nil
  local times, order = {}, {}
  for _, r in ipairs(records) do
    local s = Share.Text(r)
    if s then
      if not times[s] then order[#order + 1] = s end
      times[s] = (times[s] or 0) + 1
    end
  end
  for _, one in ipairs(order) do
    for left = times[one], 1, -MAX_EQUAL do
      local s = one .. "," .. math.min(left, MAX_EQUAL)
      if line and #line + #s + 1 > MAX_BYTES then out[#out + 1], line = line, nil end
      line = line and line .. ";" .. s or "BKD|1|" .. s
    end
  end
  out[#out + 1] = line
  return out
end

local function Whole(s, min, max)
  local n = type(s) == "string" and s:match("^%d+$") and tonumber(s)
  return n and n >= min and n <= max and n or nil
end

-- Records of a BKD message (without the tag); broken, old and future ones are left out.
function Share.Decode(rest, now)
  local body = tostring(rest or ""):match("^1|(.+)$")
  local out = {}
  for s in (body or ""):gmatch("[^;]+") do
    local r
    local k, t, tab, item, count, who, n = s:match("^([iom]),(%d+),(%d+),(%d+),(%d+),([^,|%c]+),(%d+)$")
    if t then
      r = { kind = ITEM[k], t = Whole(t, 1, now + MAX_SKEW), tab = Whole(tab, 0, 20), item = Whole(item, 1, 2^31 - 1),
        count = Whole(count, 1, 100000), name = "", who = who }
      if not (r.tab and r.item and r.count) then r = nil end
    else
      local money
      k, t, money, who, n = s:match("^([gwrbf]),(%d+),(%d+),([^,|%c]+),(%d+)$")
      if t then
        r = { kind = GOLD[k], t = Whole(t, 1, now + MAX_SKEW), money = Whole(money, 1, 1e12), who = who }
        if not r.money then r = nil end
      end
    end
    if r and r.t and r.t >= now - Share.KEEP and #who <= 48 and Whole(n, 1, MAX_EQUAL) then
      for _ = 1, tonumber(n) do out[#out + 1] = r end
    end
  end
  return out
end

-- Everything that can be sent and is younger than KEEP, newest first. days (optional):
-- only these, { [day number] = true }.
function Share.Recent(store, now, days)
  local out = {}
  for _, bucket in ipairs({ "items", "gold" }) do
    for _, r in ipairs(store[bucket] or {}) do
      if r.t >= now - Share.KEEP and (not days or days[math.floor(r.t / DAY)]) then out[#out + 1] = r end
    end
  end
  table.sort(out, function(a, b)
    if a.t ~= b.t then return a.t > b.t end
    return a.who < b.who
  end)
  return out
end

-- The given records plus all equal ones around the same time. Receivers pair equal
-- records one by one, so they have to get them together.
function Share.WithEqual(all, records)
  local times, out = {}, {}
  for _, r in ipairs(records) do
    local key = GR.BankLog.Key(r)
    times[key] = times[key] or {}
    table.insert(times[key], r.t)
  end
  for _, r in ipairs(all) do
    for _, t in ipairs(times[GR.BankLog.Key(r)] or {}) do
      if math.abs(t - r.t) <= 7200 then out[#out + 1] = r break end
    end
  end
  return out
end

-- Of the records of these days everything that was not heard yet ({ [text] = how many }).
function Share.Missing(store, now, days, heard)
  local left, missing = {}, {}
  for _, r in ipairs(Share.Recent(store, now, days)) do
    local text = Share.Text(r)
    if text then
      left[text] = left[text] or heard[text] or 0
      if left[text] > 0 then left[text] = left[text] - 1 else missing[#missing + 1] = r end
    end
  end
  return Share.WithEqual(Share.Recent(store, now), missing)
end

-- Checksums ----------------------------------------------------------------

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local sumOf = setmetatable({}, { __mode = "k" }) -- [record] = { t, checksum }

local function Sum(r)
  local known = sumOf[r]
  if known and known[1] == r.t then return known[2] end
  local text = Share.Text(r)
  local sum = text and 1 + GR.BankStock.Sum(text) or 0
  sumOf[r] = { r.t, sum }
  return sum
end

-- Today's number and one checksum per day, oldest first.
function Share.Sums(store, now)
  local today, sums = math.floor(now / DAY), {}
  for i = 1, Share.DAYS do sums[i] = 0 end
  for _, bucket in ipairs({ "items", "gold" }) do
    for _, r in ipairs(store[bucket] or {}) do
      local i = math.floor(r.t / DAY) - today + Share.DAYS
      if sums[i] then sums[i] = (sums[i] + Sum(r)) % 36 ^ WIDTH end
    end
  end
  for i, n in ipairs(sums) do
    local s = ""
    for _ = 1, WIDTH do
      local d = n % 36
      s, n = DIGITS:sub(d + 1, d + 1) .. s, (n - d) / 36
    end
    sums[i] = s
  end
  return { day = today, sums = table.concat(sums) }
end

function Share.EncodeSums(mine, asking) return string.format("BKQ|1|%d|%d|%s", asking and 1 or 0, mine.day, mine.sums) end

-- { day, sums }, asking
function Share.DecodeSums(rest)
  local q, day, sums = tostring(rest or ""):match("^1|([01])|(%d+)|(%w+)$")
  if not q or #sums ~= Share.DAYS * WIDTH or #day > 9 then return nil end
  return { day = tonumber(day), sums = sums }, q == "1"
end

-- { [day number] = true } of the days both cover and that differ, or nil.
function Share.Differ(a, b)
  local out
  for day = math.max(a.day, b.day) - Share.DAYS + 1, math.min(a.day, b.day) do
    local i, j = (day - a.day + Share.DAYS - 1) * WIDTH + 1, (day - b.day + Share.DAYS - 1) * WIDTH + 1
    if a.sums:sub(i, i + WIDTH - 1) ~= b.sums:sub(j, j + WIDTH - 1) then
      out = out or {}
      out[day] = true
    end
  end
  return out
end

return Share
