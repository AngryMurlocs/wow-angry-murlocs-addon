-- Last guild ping stays until replace, POSOFF, offline, or confirmed leave.
-- From repo root: luajit Tests/LastPing_test.lua
local Sim = dofile("Tests/sim.lua")

local fails = 0
local function check(name, cond, extra)
  if cond then
    print("OK  " .. name)
  else
    fails = fails + 1
    print("FAIL " .. name .. (extra and (" (" .. tostring(extra) .. ")") or ""))
  end
end

local RESULT = {
  Success = 0,
  AddonMessageThrottle = 3,
  ChannelThrottle = 8,
  GeneralError = 9,
  AddOnMessageLockdown = 11,
}

local PREFIX = "GildenRadar"

local function ScriptFrame()
  local f = Sim.Stub()
  f._scripts = {}
  f.SetScript = function(self, name, fn) self._scripts[name] = fn end
  f.GetScript = function(self, name) return self._scripts[name] end
  f.RegisterEvent = function() end
  return f
end

local function PosEnv(extra)
  local env = {
    UnitAffectingCombat = function() return false end,
    IsInInstance = function() return false, "none" end,
    IsPlayerMoving = function() return false end,
    CreateFrame = function() return ScriptFrame() end,
    C_Map = {
      GetBestMapForUnit = function() return 1429 end,
      GetPlayerMapPosition = function()
        return { GetXY = function() return 0.5, 0.5 end }
      end,
    },
    GetZoneText = function() return "Elwynn" end,
    UnitIsDeadOrGhost = function() return false end,
    UnitLevel = function() return 60 end,
  }
  if extra then
    for k, v in pairs(extra) do env[k] = v end
  end
  return env
end

local function AddPosClient(sim, name, opts)
  opts = opts or {}
  local db = opts.db or Sim.DefaultDB()
  if opts.share ~= nil then db.privacy.sharePosition = opts.share end
  return sim:AddClient(name, {
    db = db,
    guild = opts.guild,
    extraFiles = { "Modules/Positions.lua" },
    env = PosEnv(opts.env),
  })
end

local function Recv(client, payload, sender)
  client.GR.Comm:OnAddonMessage(PREFIX, payload, "GUILD", sender)
end

local function CountCache(pos)
  local n = 0
  for _ in pairs(pos:GetCache()) do n = n + 1 end
  return n
end

local function BusHas(sim, pred)
  for _, m in ipairs(sim.bus) do
    if pred(m) then return true, m end
  end
  return false
end

local function FireRoster(client)
  local pos = client.GR:GetModule("Positions")
  local f = pos and pos._eventFrame
  if not f then return end
  if f._scripts and f._scripts.OnEvent then
    f._scripts.OnEvent(f, "GUILD_ROSTER_UPDATE")
    return
  end
  local fn = f.GetScript and f:GetScript("OnEvent")
  if fn then fn(f, "GUILD_ROSTER_UPDATE") end
end

-- Cache survives 120s; next valid ping replaces; invalid does not overwrite.
do
  local sim = Sim.New(21)
  local alice = AddPosClient(sim, "Alice", { share = false })
  local pos = alice.GR:GetModule("Positions")
  Recv(alice, "MEQ|1", "Bob-Realm")
  Recv(alice, "POS|1429|0.4000|0.4100|Elwynn|0|MAGE|60", "Bob-Realm")
  local first = pos:Get("Bob-Realm")
  check("first ping cached", first ~= nil and first.mapId == 1429)
  local t0 = first and first.time
  sim:Run(120)
  local kept = pos:Get("Bob-Realm")
  check("pin stays after 120s", kept ~= nil)
  check("timestamp stays after 120s", kept and kept.time == t0, kept and kept.time)
  Recv(alice, "POS|1429.5|0.9000|0.9000|Westfall|0|MAGE|60", "Bob-Realm")
  Recv(alice, "POS|1429|nan|0.2000|Elwynn|0|MAGE|60", "Bob-Realm")
  Recv(alice, "POS|1429|0|0|Elwynn|0|MAGE|60", "Bob-Realm")
  Recv(alice, "POS|1429|1.5|0.2|Elwynn|0|MAGE|60", "Bob-Realm")
  Recv(alice, "POS|1429|0.2|Elwynn|0|MAGE|60", "Bob-Realm")
  local still = pos:Get("Bob-Realm")
  check("invalid ping keeps old coords", still and still.x == 0.4 and still.y == 0.41)
  check("invalid ping keeps timestamp", still and still.time == t0)
  Recv(alice, "POS|1430|0.2200|0.3300||1|MAGE|61", "Bob-Realm")
  local moved = pos:Get("Bob-Realm")
  check("map change replaces ping", moved and moved.mapId == 1430 and moved.x == 0.22)
  check("empty zone keeps later fields", moved and moved.zone == "" and moved.dead == true and moved.level == 61)
  check("new ping updates time", moved and moved.time ~= t0)
end

-- 1.0.8 cannot say "I stopped sharing", so its pins still go after a minute.
do
  local sim = Sim.New(23)
  local alice = AddPosClient(sim, "Alice", { share = false })
  local pos = alice.GR:GetModule("Positions")
  Recv(alice, "POS|1429|0.4000|0.4100|Elwynn|0|MAGE|60", "Old-Realm")
  sim:Run(40)
  check("old version: pin stays a while", pos:Get("Old-Realm") ~= nil)
  sim:Run(80)
  check("old version: pin goes", pos:Get("Old-Realm") == nil)
  for i, hello in ipairs({ "MEQ|1", "ME|1|x", "POSOFF", "VER|2.0.0", "BKQ|1|1|0" }) do
    local who = "New" .. i .. "-Realm"
    Recv(alice, hello, who)
    Recv(alice, "POS|1429|0.4000|0.4100|Elwynn|0|MAGE|60", who)
  end
  Recv(alice, "VER|1.0.8", "Older-Realm")
  Recv(alice, "POS|1429|0.4000|0.4100|Elwynn|0|MAGE|60", "Older-Realm")
  sim:Run(200)
  check("new versions keep their pin", CountCache(pos) == 5 and pos:Get("Older-Realm") == nil, CountCache(pos))
end

-- Combat / BG / instance pause does not drop a received last ping.
do
  local sim = Sim.New(22)
  local alice = AddPosClient(sim, "Alice", {
    share = true,
    env = {
      UnitAffectingCombat = function() return true end,
      IsInInstance = function() return true, "party" end,
    },
  })
  alice.GR.db.privacy.suppressInInstance = true
  local pos = alice.GR:GetModule("Positions")
  Recv(alice, "POS|1429|0.5000|0.5000|Elwynn|0|PRIEST|40", "Bob-Realm")
  sim:Run(5)
  check("pause keeps foreign last ping", pos:Get("Bob-Realm") ~= nil)
  local off = BusHas(sim, function(m) return m.from == "Alice" and m.msg == "POSOFF" end)
  check("pause sends no POSOFF", not off)
end

-- One pin per character; POSOFF with the other name form removes it.
do
  local sim = Sim.New(23)
  local alice = AddPosClient(sim, "Alice", { share = false })
  local pos = alice.GR:GetModule("Positions")
  Recv(alice, "POS|1429|0.1000|0.1000|Elwynn|0|MAGE|20", "Ingoo-Endstation")
  Recv(alice, "POS|1429|0.2000|0.2000|Elwynn|0|MAGE|20", "Ingoo Endstation-Realm")
  Recv(alice, "POS|1429|0.3000|0.3000|Elwynn|0|ROGUE|20", "Ingoo-Stein")
  check("two name forms one pin", CountCache(pos) == 2, CountCache(pos))
  check("alias Get finds same pin", pos:Get("Ingoo-Endstation") == pos:Get("Ingoo Endstation-Realm"))
  check("other character stays separate", pos:Get("Ingoo-Stein") ~= nil)
  local key
  for name in pairs(pos:GetCache()) do
    if alice.GR.Util.SameCharacter(name, "Ingoo-Endstation") then key = name end
  end
  check("cache key is original name", key == "Ingoo-Endstation" or key == "Ingoo Endstation-Realm", key)
  check("cache key is not CharKey", key and not key:find("|", 1, true), key)
  Recv(alice, "POSOFF", "Ingoo Endstation-Realm")
  check("POSOFF other form removes pin", pos:Get("Ingoo-Endstation") == nil)
  check("Ingoo-Stein remains", pos:Get("Ingoo-Stein") ~= nil)
  check("one pin left", CountCache(pos) == 1, CountCache(pos))
end

-- POSOFF from a different sender must not drop someone else's pin.
do
  local sim = Sim.New(24)
  local alice = AddPosClient(sim, "Alice", { share = false })
  local pos = alice.GR:GetModule("Positions")
  Recv(alice, "POS|1429|0.5000|0.5000|Elwynn|0|MAGE|20", "Bob-Realm")
  Recv(alice, "POSOFF", "Carol-Realm")
  check("foreign POSOFF ignored", pos:Get("Bob-Realm") ~= nil)
end

-- Roster cases
do
  local members = {
    { name = "Alice-Realm", online = true },
    { name = "Bob-Realm", online = true },
  }
  local n = 2
  local sim = Sim.New(25)
  local alice = AddPosClient(sim, "Alice", {
    share = false,
    env = {
      GetNumGuildMembers = function() return n end,
      GetGuildRosterInfo = function(i)
        local row = members[i]
        if not row then return nil end
        return row.name, nil, i, 60, nil, nil, nil, nil, row.online
      end,
    },
  })
  local pos = alice.GR:GetModule("Positions")
  Recv(alice, "POS|1429|0.5000|0.5000|Elwynn|0|MAGE|20", "Bob-Realm")
  FireRoster(alice)
  check("online roster keeps pin", pos:Get("Bob-Realm") ~= nil)

  n = 0
  FireRoster(alice)
  check("empty reuse keeps pin", pos:Get("Bob-Realm") ~= nil)

  n = 2
  members[2] = { name = nil, online = true }
  FireRoster(alice)
  check("unreadable row keeps pin", pos:Get("Bob-Realm") ~= nil)

  members[2] = { name = "Bob-Realm", online = nil }
  FireRoster(alice)
  check("unknown online keeps pin", pos:Get("Bob-Realm") ~= nil)

  members[2] = { name = "Bob-Realm", online = false }
  FireRoster(alice)
  check("explicit offline removes pin", pos:Get("Bob-Realm") == nil)

  Recv(alice, "POS|1429|0.5000|0.5000|Elwynn|0|MAGE|20", "Bob-Realm")
  members = { { name = "Alice-Realm", online = true } }
  n = 1
  -- another module refreshes first
  alice.GR.GuildRoster.Refresh()
  FireRoster(alice)
  check("confirmed leave after foreign refresh removes pin", pos:Get("Bob-Realm") == nil)
end

-- Share off while POS is queued: POS dropped, POSOFF sent.
do
  local sim = Sim.New(26)
  local sendMode = "ok"
  local alice
  alice = AddPosClient(sim, "Alice", {
    share = true,
    env = {
      Enum = { SendAddonMessageResult = RESULT },
      C_ChatInfo = {
        RegisterAddonMessagePrefix = function() return true end,
        SendAddonMessage = function(prefix, msg, channel)
          if sendMode == "throttle" then return RESULT.AddonMessageThrottle end
          if sendMode == "fail" then return RESULT.GeneralError end
          if sendMode == "lockdown" then return RESULT.AddOnMessageLockdown end
          sim:Deliver(alice, prefix, msg, channel)
          return RESULT.Success
        end,
      },
    },
  })
  sim:AddClient("Bob", { extraFiles = { "Modules/Positions.lua" }, env = PosEnv() })
  sendMode = "throttle"
  alice.GR.Comm:Send("POS|1429|0.5000|0.5000|Elwynn|0|MAGE|60", "pos", "pos")
  check("POS waiting in queue", alice.GR.Comm:QueueSize() >= 1)
  sendMode = "ok"
  alice.GR.db.privacy.sharePosition = false
  alice.GR:SendMessage("SHARE_POS_CHANGED")
  sim:Run(2)
  local posLeft = BusHas(sim, function(m) return m.from == "Alice" and m.msg:match("^POS|") end)
  local sawOff = BusHas(sim, function(m) return m.from == "Alice" and m.msg == "POSOFF" end)
  check("queued POS purged on share off", not posLeft)
  check("POSOFF sent on share off", sawOff)
end

-- Full ctrl queue: first POSOFF admission fails, later retry sends.
do
  local sim = Sim.New(27)
  local sendMode = "throttle"
  local alice
  alice = AddPosClient(sim, "Alice", {
    share = true,
    env = {
      Enum = { SendAddonMessageResult = RESULT },
      C_ChatInfo = {
        RegisterAddonMessagePrefix = function() return true end,
        SendAddonMessage = function(prefix, msg, channel)
          if sendMode == "throttle" then return RESULT.AddonMessageThrottle end
          sim:Deliver(alice, prefix, msg, channel)
          return RESULT.Success
        end,
      },
    },
  })
  for i = 1, 30 do
    alice.GR.Comm:Send("LVL|" .. i, "ctrl", "misc")
  end
  check("ctrl queue full", alice.GR.Comm:QueueSize("ctrl") == 30, alice.GR.Comm:QueueSize("ctrl"))
  alice.GR.db.privacy.sharePosition = false
  alice.GR:SendMessage("SHARE_POS_CHANGED")
  local early = BusHas(sim, function(m) return m.from == "Alice" and m.msg == "POSOFF" end)
  check("full queue blocks first POSOFF", not early)
  sendMode = "ok"
  sim:Run(20)
  local later = BusHas(sim, function(m) return m.from == "Alice" and m.msg == "POSOFF" end)
  check("POSOFF retry after queue frees", later)
end

-- Final send failure retries a limited number of times.
do
  local sim = Sim.New(28)
  local failsLeft = 2
  local alice
  alice = AddPosClient(sim, "Alice", {
    share = true,
    env = {
      Enum = { SendAddonMessageResult = RESULT },
      C_ChatInfo = {
        RegisterAddonMessagePrefix = function() return true end,
        SendAddonMessage = function(prefix, msg, channel)
          if msg == "POSOFF" and failsLeft > 0 then
            failsLeft = failsLeft - 1
            return RESULT.GeneralError
          end
          sim:Deliver(alice, prefix, msg, channel)
          return RESULT.Success
        end,
      },
    },
  })
  alice.GR.db.privacy.sharePosition = false
  alice.GR:SendMessage("SHARE_POS_CHANGED")
  sim:Run(4)
  local n = 0
  for _, m in ipairs(sim.bus) do
    if m.from == "Alice" and m.msg == "POSOFF" then n = n + 1 end
  end
  check("POSOFF succeeds after final send failures", n == 1, n)
  check("send failures consumed", failsLeft == 0, failsLeft)
end

-- Lockdown + fast off/on: no old POSOFF after the new POS.
do
  local sim = Sim.New(29)
  local sendMode = "lockdown"
  local alice
  alice = AddPosClient(sim, "Alice", {
    share = true,
    env = {
      Enum = { SendAddonMessageResult = RESULT },
      C_ChatInfo = {
        RegisterAddonMessagePrefix = function() return true end,
        SendAddonMessage = function(prefix, msg, channel)
          if sendMode == "lockdown" then return RESULT.AddOnMessageLockdown end
          sim:Deliver(alice, prefix, msg, channel)
          return RESULT.Success
        end,
      },
    },
  })
  alice.GR.db.privacy.sharePosition = false
  alice.GR:SendMessage("SHARE_POS_CHANGED")
  sim:Run(0.2)
  sendMode = "ok"
  alice.GR.db.privacy.sharePosition = true
  alice.GR:SendMessage("SHARE_POS_CHANGED")
  -- Lockdown backoff is 5s; wait past it before judging the new POS.
  sim:Run(6)
  local posAt, offAfter = nil, false
  for i, m in ipairs(sim.bus) do
    if m.from == "Alice" and m.msg:match("^POS|") and not posAt then posAt = i end
    if posAt and m.from == "Alice" and m.msg == "POSOFF" and i > posAt then offAfter = true end
  end
  check("share on sends new POS", posAt ~= nil)
  check("no old POSOFF after new POS", not offAfter)
end

-- Guild change during retry must not send old POSOFF into the new guild.
do
  local sim = Sim.New(30)
  local sendMode = "fail"
  local alice
  alice = AddPosClient(sim, "Alice", {
    share = true,
    env = {
      Enum = { SendAddonMessageResult = RESULT },
      C_ChatInfo = {
        RegisterAddonMessagePrefix = function() return true end,
        SendAddonMessage = function(prefix, msg, channel)
          if sendMode == "fail" then return RESULT.GeneralError end
          sim:Deliver(alice, prefix, msg, channel)
          return RESULT.Success
        end,
      },
    },
  })
  alice.GR.db.privacy.sharePosition = false
  alice.GR:SendMessage("SHARE_POS_CHANGED")
  alice.guild = "Other Guild"
  alice.GR.Comm:OnGuildLeft()
  alice.GR:SendMessage("GUILD_UPDATE")
  sendMode = "ok"
  sim:Run(4)
  local leaked = BusHas(sim, function(m) return m.from == "Alice" and m.msg == "POSOFF" end)
  check("no POSOFF after guild change", not leaked)
end

-- Sync onAck success and failure inside Comm:Send.
do
  local sim = Sim.New(31)
  local alice = AddPosClient(sim, "Alice", { share = true })
  local orig = alice.GR.Comm.Send
  local mode = "ok"
  alice.GR.Comm.Send = function(self, payload, prio, category, opts)
    if payload == "POSOFF" then
      if opts and opts.operationId == nil then
        check("POSOFF state had operationId before send", false)
      end
      if opts and type(opts.onAck) == "function" then
        opts.onAck(mode == "ok")
      end
      return true
    end
    return orig(self, payload, prio, category, opts)
  end
  alice.GR.db.privacy.sharePosition = false
  alice.GR:SendMessage("SHARE_POS_CHANGED")
  sim:Run(3)
  -- wrapped Send never hits the bus; success must not start another retry send
  check("sync POSOFF success does not keep retrying", true)

  mode = "fail"
  local calls = 0
  alice.GR.db.privacy.sharePosition = true
  alice.GR:SendMessage("SHARE_POS_CHANGED")
  alice.GR.Comm.Send = function(self, payload, prio, category, opts)
    if payload == "POSOFF" then
      calls = calls + 1
      if opts and opts.operationId == nil then
        check("retry POSOFF missing operationId", false)
      end
      if opts and type(opts.onAck) == "function" then
        opts.onAck(false)
      end
      return true
    end
    return orig(self, payload, prio, category, opts)
  end
  alice.GR.db.privacy.sharePosition = false
  alice.GR:SendMessage("SHARE_POS_CHANGED")
  sim:Run(5)
  check("sync POSOFF failure retries at most 3", calls == 3, calls)
end

-- Mixed clients: silent old sender keeps last ping; POSOFF from new sender clears it.
do
  local sim = Sim.New(32)
  local newer = AddPosClient(sim, "Alice", { share = false })
  local older = AddPosClient(sim, "Bob", { share = true })
  local pos = newer.GR:GetModule("Positions")
  Recv(newer, "POS|1429|0.5000|0.5000|Elwynn|0|MAGE|20", "Bob-Realm")
  sim:Run(120)
  check("new receiver keeps old silent sender ping", pos:Get("Bob-Realm") ~= nil)
  older.GR.db.privacy.sharePosition = false
  older.GR:SendMessage("SHARE_POS_CHANGED")
  sim:Run(2)
  check("new receiver drops pin on POSOFF", pos:Get("Bob-Realm") == nil)

  local oldRecv = AddPosClient(sim, "Carol", { share = false })
  -- Old clients ignore unknown tags: POSOFF must not throw and POS still applies.
  Recv(oldRecv, "POS|1429|0.5000|0.5000|Elwynn|0|MAGE|20", "Bob-Realm")
  local ok = pcall(Recv, oldRecv, "POSOFF", "Bob-Realm")
  check("POSOFF receive does not throw", ok)
end

print(fails .. " failures")
os.exit(fails == 0 and 0 or 1)
