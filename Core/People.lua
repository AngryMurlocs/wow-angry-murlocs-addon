-- Role and main of guild members (pure rules, no WoW APIs).
--
--   ME|1|role|main|t|role2|said    a member describes the character they are playing
--   MEQ|1                          asks everyone online for their own ME
--   MEO|1|entry;entry...           entries made by officers, passed on by everyone
--                                  entry = name,role,role2,main,by,t
--   MEI|1|asking|sum,sum,...       checksums of the officer entries, asking = 1 or 0
--
-- Saved per guild: scope.people[charKey] = { role, role2, main, said, t }
--   role = "TANK" | "HEAL" | "DPS" | ""     main = full character name or ""
--   role2 = what they also play             said = true: the question about the main was answered
-- scope.peopleSet[charKey] = { name, role, role2, main, by, t }
-- What somebody entered themselves always counts; officers only fill what is still open.
local GR = AngryMurlocs or {}
AngryMurlocs = GR
local P = {}
GR.People = P

P.ROLES = { "TANK", "HEAL", "DPS" }
local VALID = { TANK = true, HEAL = true, DPS = true, [""] = true }
local MAX_NAME = 96 -- bytes; Cyrillic letters take two
local MAX_T = 2147483647

function P.ValidRole(role)
  return VALID[role or ""] == true
end

function P.Encode(role, main, t, role2, said)
  role = role or ""
  if not VALID[role] then role = "" end
  return string.format("ME|1|%s|%s|%d|%s|%s", role, GR.Protocol.Clean(main, MAX_NAME), t or 0, P.Second(role, role2), said and "1" or "")
end

-- The second role, or "" when it makes no sense.
function P.Second(role, role2)
  return role ~= "" and role2 ~= role and VALID[role2 or ""] and role2 or ""
end

-- Fields after the seventh are ignored so later versions can add some.
function P.Decode(rest)
  local p = GR.Protocol.Split(rest)
  local ver, t = tonumber(p[1]), tonumber(p[4])
  local role, main = p[2], p[3]
  if not ver or ver < 1 or not role or not VALID[role] then return nil end
  if not main or #main > MAX_NAME or main:find("%c") then return nil end
  if not t or t < 1 or t > MAX_T or t ~= math.floor(t) then return nil end
  return { role = role, main = main, t = t, role2 = P.Second(role, p[5]), said = main ~= "" or p[6] == "1" or nil }
end

-- Newest statement wins. Returns true when something visible changed.
function P.Put(store, key, rec)
  if type(store) ~= "table" or not key or type(rec) ~= "table" then return false end
  local old = store[key]
  if old and (old.t or 0) > rec.t then return false end
  local role2, said = P.Second(rec.role, rec.role2), rec.said and true or nil
  store[key] = { role = rec.role, main = rec.main, t = rec.t, role2 = role2, said = said }
  return not old or old.role ~= rec.role or old.main ~= rec.main or (old.role2 or "") ~= role2 or old.said ~= said
end

-- What counts for one character: { role, role2, main, ownRole, ownMain, roleBy, mainBy }.
-- own... = entered by themselves, ...By = the officer who filled it in.
function P.Effective(store, set, key)
  local own, by = store and store[key] or {}, set and set[key] or {}
  local out = { role = own.role or "", role2 = own.role2 or "", main = own.main or "" }
  out.ownRole = out.role ~= ""
  out.ownMain = out.main ~= "" or own.said == true
  if not out.ownRole and (by.role or "") ~= "" then
    out.role, out.role2, out.roleBy = by.role, by.role2 or "", by.by
  end
  if not out.ownMain and (by.main or "") ~= "" then out.main, out.mainBy = by.main, by.by end
  return out
end

-- Main to display, or nil. Chains, circles and mains outside the guild show nothing.
function P.MainOf(store, key, charKey, isMember, set)
  if not key or not store then return nil end
  local rec = P.Effective(store, set, key)
  if rec.main == "" then return nil end
  local mainKey = charKey(rec.main)
  if not mainKey or mainKey == key or not isMember(mainKey) then return nil end
  if P.Effective(store, set, mainKey).main ~= "" then return nil end
  return rec.main
end

-- Entries by officers ----------------------------------------------------------

P.PARTS = 16
local MAX_TEXT = 240

local function ValidName(s)
  return type(s) == "string" and #s <= MAX_NAME and not s:find("[|;,%c]")
end

local function SetText(r)
  return table.concat({ r.name, r.role, r.role2, r.main, r.by, string.format("%d", r.t) }, ",")
end

-- The newest entry wins; at the same second the same one on every client.
-- Returns true when it was taken over.
function P.PutSet(set, key, rec)
  if not key or not ValidName(rec.name) or rec.name == "" or not ValidName(rec.main) then return false end
  if not ValidName(rec.by) or rec.by == "" or not P.ValidRole(rec.role) then return false end
  local new = { name = rec.name, role = rec.role, role2 = P.Second(rec.role, rec.role2), main = rec.main, by = rec.by, t = rec.t }
  local old = set[key]
  if old and (old.t > new.t or old.t == new.t and SetText(old) >= SetText(new)) then return false end
  set[key] = new
  return true
end

-- List of messages for these entries.
function P.EncodeSet(list)
  local out, line = {}, nil
  for _, r in ipairs(list) do
    local text = SetText(r)
    if line and #line + #text < MAX_TEXT then
      line = line .. ";" .. text
    else
      out[#out + 1] = line
      line = "MEO|1|" .. text
    end
  end
  out[#out + 1] = line
  return out
end

-- Broken entries are left out.
function P.DecodeSet(rest)
  local out = {}
  for one in (tostring(rest or ""):match("^1|(.*)$") or ""):gmatch("[^;]+") do
    local name, role, role2, main, by, t = one:match("^([^,]+),(%a*),(%a*),([^,]*),([^,]+),(%d+)$")
    t = tonumber(t)
    if t and t >= 1 and t <= MAX_T and VALID[role] and VALID[role2] then
      out[#out + 1] = { name = name, role = role, role2 = role2, main = main, by = by, t = t }
    end
  end
  return out
end

-- The part an entry belongs to; parts are compared by checksum and sent one by one.
function P.Part(key) return GR.BankStock.Sum(key) % P.PARTS + 1 end

function P.SetSums(set)
  local parts, out = {}, {}
  for i = 1, P.PARTS do parts[i] = {} end
  for key, r in pairs(set) do table.insert(parts[P.Part(key)], key .. "," .. SetText(r)) end
  for i, list in ipairs(parts) do
    table.sort(list)
    out[i] = #list == 0 and 0 or GR.BankStock.Sum(table.concat(list, ";"))
  end
  return out
end

function P.EncodeSums(sums, asking)
  return string.format("MEI|1|%d|%s", asking and 1 or 0, table.concat(sums, ","))
end

-- sums, asking or nil
function P.DecodeSums(rest)
  local asking, body = tostring(rest or ""):match("^1|([01])|([%d,]+)$")
  local out = {}
  for n in (body or ""):gmatch("%d+") do out[#out + 1] = tonumber(n) end
  if #out ~= P.PARTS then return nil end
  return out, asking == "1"
end

-- { [part] = true } or nil when equal
function P.Differ(a, b)
  local out
  for i = 1, P.PARTS do
    if a[i] ~= b[i] then out = out or {} out[i] = true end
  end
  return out
end

return P
