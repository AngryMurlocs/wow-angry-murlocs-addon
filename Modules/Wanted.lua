local GR = AngryMurlocs
local U = GR.Util
local Comm = GR.Comm
local Logic = GR.WantedLogic
local P = GR.Protocol

local Wanted = GR:NewModule("Wanted")

local SEND_CD = 60
-- A player is news once in this time, and not right after a kill either (the guild
-- knows then). Sightings in between only move the pin and the poster.
local NEWS_CD = 300
-- Map-pin lifetime (separate from WantedLogic SightTier 60/300).
Wanted.SIGHT_PIN_GONE_SEC = 3 * 3600

local sendCd = {}   -- targetKey -> GetTime
local newsCd = {}   -- targetKey -> GetTime
-- Ephemeral guild-scoped sight pins (not SavedVariables).
-- sightPins[key] = { mapId, x, y, zone, by, ts }
local sightPins = {}

Wanted.cfg = Logic.GetFixedConfig()
local cfg = Wanted.cfg

function Wanted:Diag()
  return GR.Diag
end

function Wanted:Reject(reason, detail)
  if GR.Diag then GR.Diag:Reject(reason, detail) end
end

function Wanted:Scope()
  local scope = U.GetScopeDB()
  if scope and not scope._schema2 then
    for _, e in pairs(scope.wanted) do
      Logic.MigrateEntryV2(e)
    end
    scope.wantedCandidates = nil
    scope._schema2 = true
  end
  return scope
end

function Wanted:State()
  local scope = self:Scope()
  if not scope then
    return { wanted = {}, hidden = {} }
  end
  return { wanted = scope.wanted, hidden = scope.wantedHidden }
end

function Wanted:SelfKey()
  return U.CharKey(U.PlayerName())
end

function Wanted:SelfState()
  local scope = self:Scope()
  if not scope then
    return { seq = 0, kills = {} }
  end
  local key = self:SelfKey() or "?"
  scope.wantedSelf[key] = scope.wantedSelf[key] or { seq = 0, kills = {} }
  return scope.wantedSelf[key]
end

function Wanted:Now()
  return U.WallTime()
end

function Wanted:NormalizeKiller(name)
  if not name or name == "" then return nil end
  local key = U.NormalizeName(name)
  local state = self:State()
  if state and state.wanted and U.ResolveKeyedName then
    key = U.ResolveKeyedName(state.wanted, key)
  end
  return key
end

function Wanted:PlayerZone()
  local z = GetZoneText and GetZoneText() or ""
  if z == "" and GetRealZoneText then
    z = GetRealZoneText() or ""
  end
  return U.SanitizeText(z, 48)
end

local function FormatAge(ts)
  if not ts or ts <= 0 then return "-" end
  local age = Wanted:Now() - ts
  if age < 0 then age = 0 end
  if age < 60 then
    return string.format(U.L("AGO"), math.floor(age))
  elseif age < 3600 then
    return string.format(U.L("AGO_MIN"), math.floor(age / 60))
  elseif age < 86400 * 2 then
    return string.format(U.L("AGO_HR"), math.floor(age / 3600))
  end
  return string.format(U.L("AGO_DAY"), math.floor(age / 86400))
end
Wanted.FormatAge = FormatAge

local function ValidSightCoords(mapId, x, y)
  mapId = tonumber(mapId)
  x = tonumber(x)
  y = tonumber(y)
  if not mapId or mapId ~= math.floor(mapId) or mapId < 1 or mapId > 99999 then return false end
  if not x or not y then return false end
  if x ~= x or y ~= y then return false end
  if x < 0 or x > 1 or y < 0 or y > 1 then return false end
  if x == 0 and y == 0 then return false end
  return true
end

function Wanted:ClearSightPins()
  wipe(sightPins)
end

function Wanted:GetSightPins()
  return sightPins
end

function Wanted:RemoveSightPin(key)
  if not key then return false end
  if sightPins[key] == nil then return false end
  sightPins[key] = nil
  return true
end

--- Drop expired / invalidated pins. Returns true if anything changed.
function Wanted:PruneSightPins()
  local now = self:Now()
  local state = self:State()
  local wanted = state and state.wanted
  local changed = false
  for key, pin in pairs(sightPins) do
    local age = now - (pin.ts or 0)
    if age >= Wanted.SIGHT_PIN_GONE_SEC then
      sightPins[key] = nil
      changed = true
    else
      local entry = wanted and wanted[key]
      if not entry or (entry.lastSeenTime or 0) > (pin.ts or 0) then
        sightPins[key] = nil
        changed = true
      end
    end
  end
  return changed
end

local function UpsertSightPin(key, zone, reporter, ts, mapId, x, y)
  sightPins[key] = {
    mapId = mapId,
    x = x,
    y = y,
    zone = zone or "",
    by = reporter or "",
    ts = ts,
  }
end

local refreshPending = false

-- Guild roster keyed by CharKey. Guildmates only hit us while we are
-- mind-controlled, so they are never Wanted (entries, syncs, sightings).
local guildMembers = {}

function Wanted:RefreshGuildMembers()
  local roster = GR.GuildRoster
  local fresh = {}
  if roster and roster.Refresh then
    local snap = roster.Refresh()
    if not snap or not snap.ready then return end
    for key in pairs(snap.byKey or {}) do fresh[key] = true end
  else
    if type(GetNumGuildMembers) ~= "function" or type(GetGuildRosterInfo) ~= "function" then return end
    local n = tonumber((GetNumGuildMembers())) or 0
    for i = 1, n do
      local name = GetGuildRosterInfo(i)
      local key = type(name) == "string" and U.CharKey(name)
      if key then fresh[key] = true end
    end
    if n == 0 then return end
  end
  local same = true
  for key in pairs(fresh) do
    if not guildMembers[key] then same = false break end
  end
  if same then
    for key in pairs(guildMembers) do
      if not fresh[key] then same = false break end
    end
  end
  guildMembers = fresh
  if not same then
    self:ScheduleRefresh()
  end
end

function Wanted:IsGuildMember(name)
  local key = type(name) == "string" and name ~= "" and U.CharKey(name)
  return key and guildMembers[key] == true or false
end

local function IsExcluded(name)
  return Wanted:IsGuildMember(name)
end

function Wanted:PruneNow()
  local stats = Logic.Prune(self:State(), cfg, self:Now(), IsExcluded)
  if stats.removedExcluded > 0 then
    self:Reject("guild_member", string.format("entries=%d", stats.removedExcluded))
  end
  if stats.removedEntries > 0 or stats.removedOrigins > 0 then
    self:Reject("cap", string.format("entries=%d origins=%d", stats.removedEntries, stats.removedOrigins))
  end
end

function Wanted:ScheduleRefresh()
  if refreshPending then return end
  refreshPending = true
  C_Timer.After(1, function()
    refreshPending = false
    Wanted:PruneNow()
    Wanted:PruneSightPins()
    GR:SendMessage("WANTED_CHANGED")
  end)
end

-- Own death with a verified killer (Death module decides). Victim = this client.
-- scopeKey (optional): guild scope stamped at death. A different live scope
-- means the guild changed meanwhile: nothing is recorded or sent.
function Wanted:RecordOwnDeath(killer, zone, scopeKey)
  if scopeKey ~= nil and scopeKey ~= (U.GuildScopeKey and U.GuildScopeKey()) then
    self:Reject("guild_scope", tostring(killer))
    return { ok = false, reason = "guild_scope" }
  end
  local key = self:NormalizeKiller(killer)
  if not key then return { ok = false, reason = "bad_names" } end
  if self:IsGuildMember(key) then
    self:Reject("guild_member", key)
    return { ok = false, reason = "guild_member" }
  end
  local me = U.PlayerName()
  local r = Logic.RecordOwnDeath(self:State(), cfg, self:SelfState(), key, me, zone or "", self:Now())
  if not r.ok then
    self:Reject(r.reason, key)
    return r
  end
  if self:Diag() then self:Diag():Log("wanted", "own %s n=%d seq=%d", key, r.n, r.seq) end
  self:ScheduleRefresh()
  -- Full origin on wire so same-first-name victims stay distinct for v2 peers.
  local originWire = U.NormalizeName(me) or me
  GR:SendMessage("WANTED_KILL", key, originWire, r.level, "own")
  if GR.db.privacy.shareDeath then
    local payload = P.EncodeWK({
      killer = key, origin = originWire, n = r.n, seq = r.seq, t = r.t, zone = r.zone,
    })
    if payload then
      Comm:Send(payload, "kill", "death", scopeKey and { scopeKey = scopeKey } or nil)
    end
  else
    self:Reject("privacy", "WK " .. key)
  end
  return r
end

local function IsNews(key, entry)
  local now, last = U.Now(), newsCd[key]
  if last and now - last < NEWS_CD then return false end
  if Wanted:Now() - (tonumber(entry.lastKillTime) or 0) < NEWS_CD then return false end
  newsCd[key] = now
  return true
end

--- Apply a sighting. Optional mapId/x/y update the ephemeral pin before SIGHT_APPLIED.
--- Coords without a full valid triple are ignored (zone sighting still applies).
--- Returns applied, news.
function Wanted:ApplySighting(target, zone, reporter, ts, mapId, x, y)
  local key = self:NormalizeKiller(target)
  if not key then return false end
  if self:IsGuildMember(key) then return false end
  local hasCoords = ValidSightCoords(mapId, x, y)
  local ok = Logic.ApplySighting(self:State(), cfg, key, ts, zone or "", U.NormalizeName(reporter or ""), self:Now())
  if not ok then return false end

  local entry = self:State().wanted[key]
  local by = entry.lastSeenBy
  local seenZone = entry.lastSeenZone
  local seenTs = entry.lastSeenTime

  -- Pin first, then one SIGHT_APPLIED (activity feed must not double).
  if hasCoords then
    UpsertSightPin(key, seenZone, by, seenTs, tonumber(mapId), tonumber(x), tonumber(y))
  else
    Wanted:RemoveSightPin(key)
  end

  local news = IsNews(key, entry)
  GR:SendMessage("SIGHT_APPLIED", key, seenZone, by, not news)
  self:ScheduleRefresh()
  return true, news
end

function Wanted:SetClassFile(killer, classFile)
  local key = self:NormalizeKiller(killer)
  if not key or not classFile or classFile == "" then return false end
  local entry = self:State().wanted[key]
  if not entry then return false end
  if entry.classFile == classFile then return false end
  entry.classFile = classFile
  GR:SendMessage("WANTED_CHANGED")
  return true
end

function Wanted:Summary()
  local list = Logic.Sorted(self:State(), self:Now(), { includeHidden = true })
  return { total = #list, hidden = 0, top = list[1] }
end

local function Alert(targetKey, zone, reporter)
  local ui = GR.db.wantedUI
  if ui and ui.showSightAlerts == false then return end
  local alert = string.format(
    U.L("WANTED_SIGHT_ALERT"),
    U.ShortName(targetKey),
    zone or "?",
    U.ShortName(reporter or "?")
  )
  U.Print(alert)
  if not GR.ToastQueue.IsQuiet() then GR.Sounds.Play("sight") end -- right away; the notification itself waits for the end of a fight
  if not U.IsSelfName(reporter) then
    GR.ToastQueue.Enqueue({ kind = "sight", name = targetKey, zone = zone, by = reporter })
  end
end

local function TryReadSightPos()
  local Positions = GR:GetModule("Positions")
  if not Positions or not Positions.GetPlayerMapPos then return end
  local ok, mapId, x, y = pcall(function()
    return Positions:GetPlayerMapPos()
  end)
  if not ok then return end
  if not ValidSightCoords(mapId, x, y) then return end
  return mapId, x, y
end

local function OnTargetChanged()
  local Plain = U.Plain
  if not UnitExists or not Plain(UnitExists("target")) then return end
  if not UnitIsPlayer or not Plain(UnitIsPlayer("target")) then return end

  local name, realm = UnitName("target")
  name, realm = Plain(name), Plain(realm)
  if type(name) ~= "string" or name == "" then return end
  if UnitFullName then
    local n, r = UnitFullName("target")
    n, r = Plain(n), Plain(r)
    if type(n) == "string" and n ~= "" then
      name = n
      realm = r
    end
  end
  if type(realm) ~= "string" then realm = nil end
  local full
  if realm and realm ~= "" then
    full = name .. "-" .. realm
  else
    full = U.NormalizeName(name)
  end
  local key = Wanted:NormalizeKiller(full)
  if not key then return end
  if not Wanted:State().wanted[key] then return end

  if UnitClass then
    local _, classFile = UnitClass("target")
    classFile = Plain(classFile)
    if type(classFile) == "string" then
      Wanted:SetClassFile(key, classFile)
    end
  end

  local zone = Wanted:PlayerZone()
  local me = U.NormalizeName(U.PlayerName())
  local nowSession = U.Now()
  local wall = Wanted:Now()

  -- Optional coords once; failure must not block zone sighting.
  local mapId, x, y = TryReadSightPos()

  -- Local apply (never changes the level); pin then single SIGHT_APPLIED
  local _, news = Wanted:ApplySighting(key, zone, me, wall, mapId, x, y)

  local lastSend = sendCd[key] or 0
  if (nowSession - lastSend) >= SEND_CD and IsInGuild and IsInGuild() then
    sendCd[key] = nowSession
    local payload = string.format("SIGHT|%s|%s|%d", U.SanitizeText(key, 48), U.SanitizeText(zone, 48), wall)
    if mapId and Comm:CanShareSightCoords() then
      payload = string.format("%s|%d|%.4f|%.4f", payload, mapId, x, y)
    end
    Comm:Send(payload, "ctrl", "sight")
  end

  if news then Alert(key, zone, me) end
end

-- Guarded entry for PLAYER_TARGET_CHANGED (also used by tests): a client API
-- surprise must not raise a Lua error on every target change.
function Wanted:_OnTargetChangedForTest()
  local ok, err = pcall(OnTargetChanged)
  if not ok then self:Reject("target_error", tostring(err)) end
end

function Wanted:OnEnable()
  if self.enabled then return end
  self.enabled = true

  self:Scope()
  self:PruneNow()
  Wanted:ClearSightPins()
  -- Local hide feature removed; clear any leftover markers from older versions.
  local st = self:State()
  if st and type(st.hidden) == "table" then
    wipe(st.hidden)
  end

  local targetFrame = CreateFrame("Frame")
  self._targetFrame = targetFrame
  U.SafeRegisterEvent(targetFrame, "PLAYER_TARGET_CHANGED")
  targetFrame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_TARGET_CHANGED" then
      Wanted:_OnTargetChangedForTest()
    elseif event == "GUILD_ROSTER_UPDATE" then
      Wanted:RefreshGuildMembers()
    end
  end)

  GR:BindMessage(self, "SIGHT_UPDATE", function(_, sender, data)
    if not data or not data.target then return end
    -- Never rebroadcast received sightings
    local _, news = Wanted:ApplySighting(data.target, data.zone, sender, data.ts, data.mapId, data.x, data.y)
    if news then Alert(data.target, data.zone, sender) end
  end)

  GR:BindMessage(self, "GUILD_UPDATE", function()
    Wanted:ClearSightPins()
    guildMembers = {}
    if GR.GuildRoster and GR.GuildRoster.Reset then GR.GuildRoster.Reset() end
    Wanted:RefreshGuildMembers()
  end)
  U.SafeRegisterEvent(targetFrame, "GUILD_ROSTER_UPDATE")
  self:RefreshGuildMembers()

  if self._EnableSync then self:_EnableSync() end
end

function Wanted:OnDisable()
  if not self.enabled then return end
  self.enabled = false
  if self._DisableSync then self:_DisableSync() end
  Wanted:ClearSightPins()
  GR:UnbindMessages(self)
  GR:ReleaseEventFrame(self._targetFrame)
  self._targetFrame = nil
end
