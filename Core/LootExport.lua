-- Loot export string AML1 for www.murlocs.eu (no WoW APIs). Safe for CLI unit tests.
-- Contract: docs/loot-export.md (identical copy in the website repo).
--
--   !AML1!<base64 of UTF-8 payload>!<adler32 hex of payload>
--
-- Payload lines (fields split by "|", lines by "\n", no trailing newline):
--   H|1|exportId|master|exportedAt|addonVersion
--   R|start|end|instance
--   B|encounterId|boss|t
--   I|entryId|itemId|itemName|quality|droppedAt|encounterId
--   L|entryId|player|roll|t|equippedItemId
--   W|entryId|winner|t|kind|roll|prevItemId|prevName
--   D|entryId|recipient|t|via
--
-- Base64 and Adler-32 use plain arithmetic, so this runs on Lua 5.1 without `bit`.
local GR = AngryMurlocs or {}
AngryMurlocs = GR
local X = {}
GR.LootExport = X

X.FORMAT = "AML1"

-- Fields never contain "|" or control characters: the writer strips them.
local function Field(v)
  if v == nil then return "" end
  if type(v) == "number" then
    return string.format("%d", v)
  end
  return (tostring(v):gsub("[|%c]", ""))
end
X.Field = Field

local function Line(...)
  local n = select("#", ...)
  local parts = {}
  for i = 1, n do
    parts[i] = Field((select(i, ...)))
  end
  return table.concat(parts, "|")
end
X.Line = Line

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

function X.Base64(s)
  local out = {}
  local len = #s
  local i = 1
  while i <= len do
    local a, b, c = s:byte(i, i + 2)
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    local c1 = math.floor(n / 262144) % 64
    local c2 = math.floor(n / 4096) % 64
    local c3 = math.floor(n / 64) % 64
    local c4 = n % 64
    out[#out + 1] = B64:sub(c1 + 1, c1 + 1) .. B64:sub(c2 + 1, c2 + 1)
      .. (b and B64:sub(c3 + 1, c3 + 1) or "=")
      .. (c and B64:sub(c4 + 1, c4 + 1) or "=")
    i = i + 3
  end
  return table.concat(out)
end

local B64_INDEX = {}
for i = 1, #B64 do B64_INDEX[B64:sub(i, i)] = i - 1 end

-- For tests and the in-game self check. Returns nil on bad input.
function X.Base64Decode(s)
  s = tostring(s or ""):gsub("%s", "")
  if #s % 4 ~= 0 then return nil end
  local out = {}
  for i = 1, #s, 4 do
    local q = s:sub(i, i + 3)
    local pad = select(2, q:gsub("=", ""))
    local n = 0
    for j = 1, 4 do
      local ch = q:sub(j, j)
      local v = ch == "=" and 0 or B64_INDEX[ch]
      if not v then return nil end
      n = n * 64 + v
    end
    local b1 = math.floor(n / 65536) % 256
    local b2 = math.floor(n / 256) % 256
    local b3 = n % 256
    out[#out + 1] = string.char(b1)
    if pad < 2 then out[#out + 1] = string.char(b2) end
    if pad < 1 then out[#out + 1] = string.char(b3) end
  end
  return table.concat(out)
end

-- Adler-32 as 8 lowercase hex chars (two halves keep string.format in int range).
function X.Adler32(s)
  local a, b = 1, 0
  for i = 1, #s do
    a = (a + s:byte(i)) % 65521
    b = (b + a) % 65521
  end
  return string.format("%04x%04x", b, a)
end

function X.Envelope(payload)
  return "!" .. X.FORMAT .. "!" .. X.Base64(payload) .. "!" .. X.Adler32(payload)
end

-- Reverse of Envelope (tests / self check). Returns payload or nil, reason.
function X.Open(str)
  str = tostring(str or ""):gsub("%s", "")
  local b64, sum = str:match("^!AML1!([A-Za-z0-9+/=]*)!(%x+)$")
  if not b64 then return nil, "shape" end
  local payload = X.Base64Decode(b64)
  if not payload then return nil, "base64" end
  if X.Adler32(payload) ~= sum:lower() then return nil, "checksum" end
  return payload
end

local function SortedByT(list, key)
  local copy = {}
  for i = 1, #(list or {}) do copy[i] = list[i] end
  -- Stable: equal times keep insertion order.
  for i = 1, #copy do copy[i]._xi = i end
  table.sort(copy, function(x, y)
    local tx, ty = tonumber(x[key]) or 0, tonumber(y[key]) or 0
    if tx ~= ty then return tx < ty end
    return x._xi < y._xi
  end)
  for i = 1, #copy do copy[i]._xi = nil end
  return copy
end

-- evening: LootLogic evening table (see Core/LootLogic.lua).
-- meta: { exportedAt, version, equipped = fn(entry, roll) -> itemId|nil (optional) }
-- Order: H, R, B (by time), then per entry in drop order I, its L, W, D lines.
function X.BuildPayload(evening, meta)
  meta = meta or {}
  local lines = {}
  lines[#lines + 1] = Line("H", 1, evening.id, evening.master, meta.exportedAt, meta.version)
  lines[#lines + 1] = Line("R", evening.start, evening.ending, evening.instance)
  for _, b in ipairs(SortedByT(evening.bosses, "t")) do
    lines[#lines + 1] = Line("B", b.encounterId, b.name, b.t)
  end
  for _, e in ipairs(evening.entries or {}) do
    lines[#lines + 1] = Line("I", e.id, e.itemId, e.name, e.quality, e.droppedAt, e.encounterId)
    for _, r in ipairs(e.rolls or {}) do
      local eq = r.equipped or (e.equipped and e.equipped[r.player])
      lines[#lines + 1] = Line("L", e.id, r.player, r.roll, r.t, eq)
    end
    for _, w in ipairs(e.awards or {}) do
      lines[#lines + 1] = Line("W", e.id, w.winner, w.t, w.kind, w.roll, w.prevId, w.prevName)
    end
    for _, d in ipairs(e.deliveries or {}) do
      lines[#lines + 1] = Line("D", e.id, d.to, d.t, d.via)
    end
  end
  return table.concat(lines, "\n")
end

function X.Build(evening, meta)
  return X.Envelope(X.BuildPayload(evening, meta))
end

return X
