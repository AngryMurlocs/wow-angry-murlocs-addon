-- Performance hotpath acceptance (P0–P3). From repo root:
--   luajit Tests/PerfHotpath_test.lua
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

local POS_MSG = "POS|1429|0.5000|0.5000|Elwynn|0|MAGE|60"

-- ---------- P0: closed map must not scan cache via IsSelfName ----------
do
  local sim = Sim.New(40)
  local db = Sim.DefaultDB()
  db.privacy.sharePosition = false
  local createCount = 0
  local alice = sim:AddClient("Alice", {
    db = db,
    extraFiles = { "Modules/Positions.lua", "Modules/MapPins.lua" },
    env = {
      WorldMapFrame = {
        IsShown = function() return false end,
        HookScript = function() end,
      },
      CreateFrame = function(...)
        createCount = createCount + 1
        return Sim.Stub()
      end,
    },
  })
  local GR = alice.GR
  local U = GR.Util
  local orig = U.IsSelfName
  local selfCalls = 0
  U.IsSelfName = function(...)
    selfCalls = selfCalls + 1
    return orig(...)
  end

  for i = 1, 100 do
    GR:SendMessage("POS_UPDATE", "M" .. i .. "-Realm", {
      mapId = 1429, x = 0.5, y = 0.5, time = 0, classFile = "MAGE", level = 60,
    })
  end
  local after100 = selfCalls
  for _ = 1, 50 do
    GR:SendMessage("POS_UPDATE", "M1-Realm", {
      mapId = 1429, x = 0.51, y = 0.5, time = 1, classFile = "MAGE", level = 60,
    })
  end
  local after150 = selfCalls
  check("P0 after 100 members IsSelfName==100", after100 == 100, after100)
  check("P0 after 50 updates IsSelfName==150", after150 == 150, after150)
  local cache = GR:GetModule("Positions"):GetCache()
  local n = 0
  for _ in pairs(cache) do n = n + 1 end
  check("P0 foreign positions kept", n == 100, n)
end

-- ---------- P3 cluster geometry helper (size join/split) ----------
do
  AngryMurlocs = AngryMurlocs or {}
  AngryMurlocs.Util = AngryMurlocs.Util or { ClassColor = function() return 1, 1, 1 end, L = function(k) return k end, Now = function() return 0 end }
  if not AngryMurlocs.NewModule then
    AngryMurlocs.NewModule = function(self, name)
      local m = { name = name }
      self._modules = self._modules or {}
      self._modules[name] = m
      return m
    end
  end
  if not (AngryMurlocs._modules and AngryMurlocs._modules.MapPins and AngryMurlocs._modules.MapPins.ClusterOffsets) then
    dofile("Modules/MapPins.lua")
  end
  local M = AngryMurlocs._modules.MapPins
  local pts = {
    { name = "A", x = 0, y = 0 },
    { name = "B", x = 28, y = 0 },
  }
  local out26 = M.ClusterOffsets(pts, 26, 2)
  local out31 = M.ClusterOffsets(pts, 31, 2)
  check("P3 size26 apart", out26.A.cx ~= out26.B.cx or (out26.A.ox == 0 and out26.B.ox == 0))
  local joined = out31.A.cx == out31.B.cx and out31.A.cy == out31.B.cy
    and (out31.A.ox ~= 0 or out31.B.ox ~= 0)
  check("P3 size31 clustered", joined)
  local out26b = M.ClusterOffsets(pts, 26, 2)
  check("P3 size down splits again", out26b.A.ox == 0 and out26b.B.ox == 0)
end

-- ---------- P3: MAP_SETTINGS size change reuses frames ----------
do
  local sim = Sim.New(42)
  local frames = 0
  local function NewFrame(typ, ...)
    frames = frames + 1
    local f = Sim.Stub()
    f._shown = true
    f._w, f._h = 26, 26
    f._parent = nil
    f._points = {}
    f.Show = function(self) self._shown = true end
    f.Hide = function(self) self._shown = false end
    f.IsShown = function(self) return self._shown end
    f.SetSize = function(self, w, h) self._w, self._h = w, h end
    f.GetWidth = function(self) return self._w or 26 end
    f.GetHeight = function(self) return self._h or 26 end
    f.SetParent = function(self, p) self._parent = p end
    f.SetScale = function() end
    f.SetFrameLevel = function() end
    f.SetFrameStrata = function() end
    f.EnableMouse = function() end
    f.ClearAllPoints = function(self) self._points = {} end
    f.SetPoint = function(self, ...) self._points[#self._points + 1] = { ... } end
    f.SetScript = function() end
    f.CreateTexture = function()
      local t = Sim.Stub()
      t.SetSize = function() end
      t.SetPoint = function() end
      t.SetAllPoints = function() end
      t.ClearAllPoints = function() end
      t.SetTexture = function() end
      t.SetVertexColor = function() end
      t.SetTexCoord = function() end
      t.SetBlendMode = function() end
      t.SetAlpha = function() end
      t.Show = function() end
      t.Hide = function() end
      return t
    end
    return f
  end
  local canvas = NewFrame()
  canvas.GetWidth = function() return 1000 end
  canvas.GetHeight = function() return 1000 end
  canvas.GetFrameLevel = function() return 10 end
  canvas.GetFrameStrata = function() return "MEDIUM" end
  local mapShown = true
  local worldMap = {
    IsShown = function() return mapShown end,
    GetMapID = function() return 1429 end,
    GetCanvasScale = function() return 1 end,
    ScrollContainer = { Child = canvas },
    HookScript = function() end,
  }
  local db = Sim.DefaultDB()
  db.map = { showPins = true, pinSize = 26, pinStyle = "heads" }
  local alice = sim:AddClient("Alice", {
    db = db,
    extraFiles = { "Modules/Positions.lua", "Modules/MapPins.lua" },
    env = {
      CreateFrame = NewFrame,
      WorldMapFrame = worldMap,
      GameTooltip = {
        SetOwner = function() end,
        AddLine = function() end,
        Show = function() end,
        Hide = function() end,
      },
    },
  })
  local GR = alice.GR
  local pins = GR:GetModule("MapPins")
  for i = 1, 10 do
    GR:SendMessage("POS_UPDATE", "P" .. i .. "-Realm", {
      mapId = 1429, x = 0.1 * i, y = 0.2, time = 1, classFile = "MAGE", level = 60,
    })
  end
  pins:Refresh()
  local afterFirst = frames
  check("P3 initial frames >0", afterFirst > 0, afterFirst)
  for size = 27, 31 do
    GR.db.map.pinSize = size
    GR:SendMessage("MAP_SETTINGS_CHANGED")
  end
  check("P3 five size steps zero new frames", frames == afterFirst, frames .. " vs " .. afterFirst)

  -- clustering join/split with Refresh (pool kept)
  GR.db.map.pinSize = 26
  local posMod = GR:GetModule("Positions")
  local cache = posMod:GetCache()
  for k in pairs(cache) do cache[k] = nil end
  cache["A-Realm"] = { mapId = 1429, x = 0.50, y = 0.50, time = 1, classFile = "MAGE", level = 60 }
  cache["B-Realm"] = { mapId = 1429, x = 0.50 + (28 / 1000), y = 0.50, time = 1, classFile = "MAGE", level = 60 }
  pins:Refresh()
  local mid = frames
  GR.db.map.pinSize = 31
  GR:SendMessage("MAP_SETTINGS_CHANGED")
  GR.db.map.pinSize = 26
  GR:SendMessage("MAP_SETTINGS_CHANGED")
  check("P3 cluster resize no new frames", frames == mid, frames .. " vs " .. mid)
end

print(fails .. " failures")
os.exit(fails == 0 and 0 or 1)
