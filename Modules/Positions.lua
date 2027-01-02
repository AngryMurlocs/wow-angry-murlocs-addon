local GR = AngryMurlocs
local U = GR.Util
local Comm = GR.Comm

local Positions = GR:NewModule("Positions")

local MOVE_DELTA = 0.005
local HEARTBEAT = 25
local TICK_MOVING = 2.5
local POSOFF_MAX = 3
local POSOFF_DELAY = 1

-- cache keys are original player names. byChar maps CharKey -> cache key.
local cache = {}
local byChar = {}
-- Members whose version tells when they stop sharing (POSOFF). 1.0.8 does not, so
-- its positions go after STALE seconds without news.
local saysOff = {}
local STALE = 60
local ROSTER_EVERY = 120
local cleaner = nil
local lastSent = { mapId = nil, x = nil, y = nil, t = 0 }
local ticker = nil
local movingTicker = nil
local cachedZoneMapId = nil
local offAttempt = nil
local offGen = 0

local function InvalidateZoneMapCache()
  cachedZoneMapId = nil
end

local function FindCacheKey(name)
  if type(name) ~= "string" or name == "" then return nil end
  if cache[name] then return name end
  local id = U.CharKey and U.CharKey(name)
  if id and byChar[id] and cache[byChar[id]] then
    return byChar[id]
  end
  local resolved = U.ResolveKeyedName and U.ResolveKeyedName(cache, name) or name
  if cache[resolved] then return resolved end
  return nil
end

local function RememberKey(name)
  local id = U.CharKey and U.CharKey(name)
  if id then byChar[id] = name end
end

local function ForgetKey(name)
  local id = U.CharKey and U.CharKey(name)
  if id and byChar[id] == name then byChar[id] = nil end
  if id then
    for k, v in pairs(byChar) do
      if v == name then byChar[k] = nil end
    end
  end
end

local function RemoveEntry(name)
  local key = FindCacheKey(name)
  if not key or not cache[key] then return false end
  cache[key] = nil
  ForgetKey(key)
  GR:SendMessage("POS_REMOVED", key)
  return true
end

function Positions:GetCache()
  return cache
end

function Positions:Get(name)
  local key = FindCacheKey(name)
  return key and cache[key] or nil
end

local function SharingPosition()
  return GR.db and GR.db.privacy.sharePosition
      and IsInGuild and IsInGuild()
end

local function StopHeartbeat()
  if ticker then
    ticker:Cancel()
    ticker = nil
  end
end

local function EnsureHeartbeat()
  if ticker then return end
  if not SharingPosition() then return end
  ticker = C_Timer.NewTicker(HEARTBEAT, function()
    if SharingPosition() then
      Positions:Broadcast(false)
    else
      StopHeartbeat()
    end
  end)
end

local function ShouldSuppressPos()
  local privacy = GR.db and GR.db.privacy
  if privacy and privacy.suppressInCombat ~= false and UnitAffectingCombat("player") then
    return true
  end
  local _, instanceType = IsInInstance()
  if privacy and privacy.suppressInInstance
      and (instanceType == "party" or instanceType == "raid") then
    return true
  end
  if privacy and privacy.suppressInBg ~= false
      and (instanceType == "pvp" or instanceType == "arena") then
    return true
  end
  return false
end

local function ResolveZoneMapId()
  if cachedZoneMapId then
    local pos = C_Map.GetPlayerMapPosition(cachedZoneMapId, "player")
    if pos then
      local x, y = pos:GetXY()
      if x and y and not (x == 0 and y == 0) and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        return cachedZoneMapId
      end
    end
    cachedZoneMapId = nil
  end

  local mapId = C_Map.GetBestMapForUnit("player")
  if not mapId then return end
  -- Prefer zone map over continent (1414 Kalimdor / 1415 EK hide zone detail)
  if C_Map.GetMapInfo then
    local info = C_Map.GetMapInfo(mapId)
    local mapType = info and info.mapType
    local isContinent = mapType == 2 or (Enum and Enum.UIMapType and mapType == Enum.UIMapType.Continent)
    if isContinent and C_Map.GetMapChildrenInfo then
      local children = C_Map.GetMapChildrenInfo(mapId, Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3, true)
      if children then
        for i = 1, #children do
          local childId = children[i].mapID
          local cpos = C_Map.GetPlayerMapPosition(childId, "player")
          if cpos then
            local cx, cy = cpos:GetXY()
            if cx and cy and not (cx == 0 and cy == 0) and cx >= 0 and cx <= 1 and cy >= 0 and cy <= 1 then
              mapId = childId
              break
            end
          end
        end
      end
    end
  end
  cachedZoneMapId = mapId
  return mapId
end

local function ReadLocalPos()
  if not C_Map or not C_Map.GetBestMapForUnit then return end
  local mapId = ResolveZoneMapId()
  if not mapId then return end
  local pos = C_Map.GetPlayerMapPosition(mapId, "player")
  if not pos then return end
  local x, y = pos:GetXY()
  if not x or not y then return end
  -- Instance / no coords
  if x == 0 and y == 0 then return end
  local zone = GetZoneText and GetZoneText() or ""
  local dead = UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") or false
  return mapId, x, y, zone, dead
end

function Positions:IsSharingPosition()
  return SharingPosition() and true or false
end

function Positions:ShouldSuppressPos()
  return ShouldSuppressPos()
end

--- Safe optional map coords for callers (e.g. Wanted sightings).
--- Never throws; returns nil on secret/missing/invalid values. No last-POS or zone-center fallback.
function Positions:GetPlayerMapPos()
  local ok, a, b, c = pcall(function()
    return ReadLocalPos()
  end)
  if not ok then return end
  local mapId, x, y = tonumber(a), tonumber(b), tonumber(c)
  if not mapId or mapId ~= math.floor(mapId) or mapId < 1 or mapId > 99999 then return end
  if not x or not y then return end
  if x ~= x or y ~= y then return end -- NaN
  if x < 0 or x > 1 or y < 0 or y > 1 then return end
  if x == 0 and y == 0 then return end
  return mapId, x, y
end

local function ShouldSend(mapId, x, y)
  local now = U.Now()
  if now - lastSent.t >= HEARTBEAT then
    return true
  end
  if lastSent.mapId ~= mapId then
    return true
  end
  if not lastSent.x or not lastSent.y then
    return true
  end
  local dx = math.abs(x - lastSent.x)
  local dy = math.abs(y - lastSent.y)
  return (dx >= MOVE_DELTA) or (dy >= MOVE_DELTA)
end

function Positions:Broadcast(force)
  local db = GR.db
  if not db or not db.privacy.sharePosition then return end
  if not IsInGuild() then return end
  if ShouldSuppressPos() then return end

  local ok, mapId, x, y, zone, dead = pcall(ReadLocalPos)
  if not ok or not mapId then return end

  if not force and not ShouldSend(mapId, x, y) then
    return
  end

  x = U.Round(x, 4)
  y = U.Round(y, 4)
  -- The dead flag belongs to the death category, not to position sharing.
  dead = dead and db.privacy.shareDeath and true or false
  local level = UnitLevel("player") or 0
  local payload = string.format(
    "POS|%d|%.4f|%.4f|%s|%d|%s|%d",
    mapId,
    x,
    y,
    (zone or ""):gsub("|", ""),
    dead and 1 or 0,
    U.PlayerClassFile(),
    level
  )
  Comm:Send(payload, "pos", "pos")
  lastSent.mapId = mapId
  lastSent.x = x
  lastSent.y = y
  lastSent.t = U.Now()
end

local function StartMovingTicker()
  if not SharingPosition() then return end
  if ShouldSuppressPos() then return end
  if movingTicker then return end
  movingTicker = C_Timer.NewTicker(TICK_MOVING, function()
    Positions:Broadcast(false)
  end)
end

local function StopMovingTicker()
  if movingTicker then
    movingTicker:Cancel()
    movingTicker = nil
  end
end

local function ResumeAfterSuppress()
  StopMovingTicker()
  if ShouldSuppressPos() then return end
  Positions:Broadcast(true)
  if IsPlayerMoving and IsPlayerMoving() then
    StartMovingTicker()
  end
end

local function AttemptStillValid(attempt)
  if not attempt or attempt.obsolete then return false end
  if offAttempt ~= attempt then return false end
  if GR.db and GR.db.privacy and GR.db.privacy.sharePosition then return false end
  if not IsInGuild or not IsInGuild() then return false end
  local scope = U.GuildScopeKey and U.GuildScopeKey()
  if not scope or scope ~= attempt.scopeKey then return false end
  local epoch = Comm.GuildEpoch and Comm:GuildEpoch() or 0
  if epoch ~= attempt.epoch then return false end
  return true
end

local TrySendPosOff

local function SchedulePosOffRetry(attempt)
  if not AttemptStillValid(attempt) then return end
  if attempt.tries >= POSOFF_MAX then
    if offAttempt == attempt then offAttempt = nil end
    return
  end
  if attempt.timer then return end
  attempt.timer = C_Timer.After(POSOFF_DELAY, function()
    if attempt.timer then attempt.timer = nil end
    TrySendPosOff(attempt)
  end)
end

TrySendPosOff = function(attempt)
  if not AttemptStillValid(attempt) then return end
  if attempt.tries >= POSOFF_MAX then
    if offAttempt == attempt then offAttempt = nil end
    return
  end
  attempt.tries = attempt.tries + 1
  local opId = "posoff-" .. tostring(attempt.gen) .. "-" .. tostring(attempt.tries)
  attempt.opId = opId
  local acked = false
  local ok = Comm:Send("POSOFF", "ctrl", "posoff", {
    operationId = opId,
    scopeKey = attempt.scopeKey,
    onAck = function(success)
      acked = true
      if not AttemptStillValid(attempt) or attempt.opId ~= opId then return end
      if success then
        if offAttempt == attempt then offAttempt = nil end
        return
      end
      SchedulePosOffRetry(attempt)
    end,
  })
  if acked then return end
  if not ok then
    SchedulePosOffRetry(attempt)
  end
end

local function AbortPosOff()
  local attempt = offAttempt
  if not attempt then return end
  attempt.obsolete = true
  if attempt.timer then
    if attempt.timer.Cancel then attempt.timer:Cancel() end
    attempt.timer = nil
  end
  if attempt.opId and Comm.PurgeByOperation then
    Comm:PurgeByOperation(attempt.opId)
  end
  if offAttempt == attempt then offAttempt = nil end
end

local function StartPosOff()
  AbortPosOff()
  if not IsInGuild or not IsInGuild() then return end
  local scope = U.GuildScopeKey and U.GuildScopeKey()
  if not scope then return end
  offGen = offGen + 1
  local attempt = {
    gen = offGen,
    tries = 0,
    opId = nil,
    scopeKey = scope,
    epoch = Comm.GuildEpoch and Comm:GuildEpoch() or 0,
    obsolete = false,
    timer = nil,
  }
  offAttempt = attempt
  TrySendPosOff(attempt)
end

local function PruneFromRoster()
  local roster = GR.GuildRoster
  if not roster or not roster.Refresh then return end
  local snap = roster.Refresh()
  if not snap or not snap.fresh or not snap.complete then return end
  local doomed = {}
  for name, data in pairs(cache) do
    local id = U.CharKey and U.CharKey((data and data.name) or name)
    local row = id and snap.byKey and snap.byKey[id]
    if not row or row.online == false then
      doomed[#doomed + 1] = name
    end
  end
  for i = 1, #doomed do
    RemoveEntry(doomed[i])
  end
end

local function RequestRoster()
  if C_GuildInfo and type(C_GuildInfo.GuildRoster) == "function" then
    pcall(C_GuildInfo.GuildRoster)
  end
end

-- Runs only while there are positions of others.
local function KeepClean()
  if cleaner then return end
  local asked = U.Now()
  cleaner = C_Timer.NewTicker(20, function()
    local now, old = U.Now(), {}
    for name, data in pairs(cache) do
      if now - (data.time or 0) > STALE and not saysOff[U.CharKey(data.name or name) or ""] then old[#old + 1] = name end
    end
    for _, name in ipairs(old) do RemoveEntry(name) end
    if not next(cache) then
      cleaner:Cancel()
      cleaner = nil
    elseif now - asked >= ROSTER_EVERY then
      asked = now
      RequestRoster() -- who went offline
    end
  end)
end

function Positions:OnEnable()
  if self.enabled then return end
  self.enabled = true

  GR:BindMessage(self, "PEER_IS_V2", function(_, sender)
    local id = sender and U.CharKey(sender)
    if id then saysOff[id] = true end
  end)

  GR:BindMessage(self, "POS_UPDATE", function(_, sender, data)
    -- Never cache own position (map shows player arrow only)
    if not sender or U.IsSelfName(sender) then return end
    if type(data) ~= "table" then return end
    local key = FindCacheKey(sender) or sender
    data.name = (cache[key] and cache[key].name) or sender
    cache[key] = data
    RememberKey(key)
    local id = U.CharKey and U.CharKey(sender)
    if id then byChar[id] = key end
    KeepClean()
    GR:SendMessage("POS_CACHE_CHANGED", key, data)
  end)

  GR:BindMessage(self, "POS_OFF", function(_, sender)
    if not sender or U.IsSelfName(sender) then return end
    RemoveEntry(sender)
  end)

  -- AngryMurlocs.lua sends GUILD_UPDATE only when the guild really changes.
  GR:BindMessage(self, "GUILD_UPDATE", function()
    AbortPosOff()
    wipe(cache)
    wipe(byChar)
    StopMovingTicker()
    if SharingPosition() then
      EnsureHeartbeat()
      Positions:Broadcast(true)
    else
      StopHeartbeat()
    end
    GR:SendMessage("POS_CACHE_CLEARED")
  end)

  GR:BindMessage(self, "SHARE_POS_CHANGED", function()
    if SharingPosition() then
      AbortPosOff()
      EnsureHeartbeat()
      Positions:Broadcast(true)
    else
      StopMovingTicker()
      StopHeartbeat()
      StartPosOff()
    end
  end)

  local f = CreateFrame("Frame")
  self._eventFrame = f
  U.SafeRegisterEvent(f, "PLAYER_STARTED_MOVING")
  U.SafeRegisterEvent(f, "PLAYER_STOPPED_MOVING")
  U.SafeRegisterEvent(f, "ZONE_CHANGED_NEW_AREA")
  U.SafeRegisterEvent(f, "PLAYER_ENTERING_WORLD")
  U.SafeRegisterEvent(f, "PLAYER_DEAD")
  U.SafeRegisterEvent(f, "PLAYER_UNGHOST")
  U.SafeRegisterEvent(f, "PLAYER_REGEN_DISABLED")
  U.SafeRegisterEvent(f, "PLAYER_REGEN_ENABLED")
  U.SafeRegisterEvent(f, "GUILD_ROSTER_UPDATE")
  f:SetScript("OnEvent", function(_, event)
    if event == "GUILD_ROSTER_UPDATE" then
      PruneFromRoster()
      return
    end

    if event == "PLAYER_REGEN_DISABLED" then
      if ShouldSuppressPos() then
        StopMovingTicker()
      end
      return
    end

    if event == "PLAYER_REGEN_ENABLED" then
      ResumeAfterSuppress()
      return
    end

    if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
      InvalidateZoneMapCache()
      if ShouldSuppressPos() then
        StopMovingTicker()
      else
        ResumeAfterSuppress()
      end
      return
    end

    if event == "PLAYER_STARTED_MOVING" then
      if not SharingPosition() or ShouldSuppressPos() then
        StopMovingTicker()
        return
      end
      StartMovingTicker()
      Positions:Broadcast(false)
    elseif event == "PLAYER_STOPPED_MOVING" then
      StopMovingTicker()
      Positions:Broadcast(true)
    elseif (event == "PLAYER_DEAD" or event == "PLAYER_UNGHOST") and not GR.db.privacy.shareDeath then
      -- An immediate update at death time would reveal the death; heartbeat continues.
      return
    else
      Positions:Broadcast(true)
    end
  end)

  EnsureHeartbeat()
  RequestRoster()

  C_Timer.After(3, function()
    if not Positions.enabled then return end
    if SharingPosition() then
      EnsureHeartbeat()
      Positions:Broadcast(true)
    end
  end)
end

function Positions:OnDisable()
  if not self.enabled then return end
  self.enabled = false
  AbortPosOff()
  GR:UnbindMessages(self)
  GR:ReleaseEventFrame(self._eventFrame)
  self._eventFrame = nil
  StopMovingTicker()
  StopHeartbeat()
  if cleaner then cleaner:Cancel() cleaner = nil end
end
