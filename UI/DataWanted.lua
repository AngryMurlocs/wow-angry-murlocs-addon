-- What the Wanted page shows. Counting and merging stay in Core/WantedLogic.lua.
local GR = AngryMurlocs
local U, D, WL = GR.Util, GR.Data, GR.WantedLogic

local function Wanted() return GR:GetModule("Wanted") end

local function ClassName(classFile)
  return classFile and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classFile]) or nil
end

D.ClassName = ClassName

local function Filled(text) return type(text) == "string" and text ~= "" and text or nil end

-- { at, zone, by, fresh } of the last sighting (fresh: under five minutes), or nil.
local function Sight(e)
  local at = tonumber(e.lastSeenTime) or 0
  if at <= 0 then return nil end
  local tier = WL.SightTier(e, Wanted():Now())
  return { at = at, zone = Filled(e.lastSeenZone), by = Filled(e.lastSeenBy) and U.DisplayCharName(e.lastSeenBy),
    fresh = tier == "fresh" or tier == "warm" }
end

local function Basics(key, e, level)
  return { key = key, display = U.DisplayCharName(key), kills = level, rank = WL.RankFromLevel(level).key,
    class = ClassName(e.classFile), seen = Sight(e) }
end

-- opts: { text, sort = "level"|"seen" }. Second value: how many there are without the search.
function D.WantedList(opts)
  local out, all = {}, 0
  if not D.Ready() then return out, all end
  local words = {}
  for w in D.Fold(opts.text):gmatch("%S+") do words[#words + 1] = w end
  for _, w in ipairs((WL.Sorted(Wanted():State(), Wanted():Now(), { sortBy = opts.sort }))) do
    all = all + 1
    local hit = true
    if #words > 0 then
      local name = D.Fold(U.DisplayCharName(w.key))
      for _, word in ipairs(words) do hit = hit and name:find(word, 1, true) ~= nil end
    end
    if hit then out[#out + 1] = Basics(w.key, w.entry, w.level) end
  end
  return out, all
end

-- The exact place of the last sighting, or nil and the text key that says why not.
local function Place(key, e)
  if (tonumber(e.lastSeenTime) or 0) <= 0 then return nil, "V2_MAP_UNSEEN" end
  if Wanted():Now() - e.lastSeenTime >= Wanted().SIGHT_PIN_GONE_SEC then return nil, "V2_MAP_TOO_OLD" end
  local pin = Wanted():GetSightPins()[key]
  if not pin or pin.ts < e.lastSeenTime then return nil, "V2_MAP_NO_PLACE" end
  local map = GR.db.map or {}
  if map.showPins == false or map.showSightPins == false then return nil, "V2_MAP_OFF" end
  return pin
end

-- The poster: basics plus last kill, victims (most first) and the map, or nil when gone.
function D.WantedOne(key)
  local e = key and D.Ready() and Wanted():State().wanted[key]
  if not e then return nil end
  local w = Basics(key, e, WL.Level(e))
  if (tonumber(e.lastKillTime) or 0) > 0 then
    w.kill = { at = e.lastKillTime, victim = Filled(e.lastVictim), zone = Filled(e.lastZone) }
  end
  w.victims = {}
  for _, o in pairs(e.origins or {}) do
    w.victims[#w.victims + 1] = { name = Filled(o.name) or "?", n = tonumber(o.n) or 0 }
  end
  table.sort(w.victims, function(a, b)
    if a.n ~= b.n then return a.n > b.n end
    return a.name < b.name
  end)
  local old = tonumber(e.legacy) or 0
  if old > 0 then w.victims[#w.victims + 1] = { name = U.L("V2_WANTED_EARLIER"), n = old } end
  local pin, why = Place(key, e)
  w.canMap, w.whyNot = pin ~= nil, why
  return w
end

-- Opens the world map where the player was last seen; the pin is drawn by MapPins.
function D.WantedOnMap(key)
  local e = D.Ready() and Wanted():State().wanted[key]
  local pin = e and Place(key, e)
  if not pin then return false end
  D.OpenMap(pin.mapId)
  return true
end

return D
