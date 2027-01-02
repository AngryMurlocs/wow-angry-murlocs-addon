-- Guild news shown on the overview (pure rules, no WoW APIs). Kept per guild on
-- this computer only, newest first: scope.feed = { { kind, player, at, ... } }.
-- Bank withdrawals are not a kind on purpose: only officers may see those.
local GR = AngryMurlocs or {}
AngryMurlocs = GR
local F = {}
GR.Feed = F

F.MAX = 300
F.KEEP = 7 * 86400
local SAME_WINDOW = 10
local KINDS = { lvl = true, death = true, sight = true, wanted = true }

function F.Prune(store, now)
  for i = #store, 1, -1 do
    if i > F.MAX or now - (tonumber(store[i].at) or 0) > F.KEEP then table.remove(store, i) end
  end
end

local function Same(a, b)
  if a.kind ~= b.kind or a.player ~= b.player then return false end
  if a.eventId or b.eventId then return a.eventId == b.eventId end
  return a.level == b.level and a.zone == b.zone and a.origin == b.origin
    and math.abs((a.at or 0) - (b.at or 0)) <= SAME_WINDOW
end

function F.Add(store, entry, now)
  if type(store) ~= "table" or type(entry) ~= "table" or not KINDS[entry.kind] then return false end
  entry.at = entry.at or now
  for i = 1, #store do
    if Same(store[i], entry) then return false end
  end
  local pos = 1
  while store[pos] and (store[pos].at or 0) > entry.at do pos = pos + 1 end
  table.insert(store, pos, entry)
  F.Prune(store, now)
  return true
end

return F
