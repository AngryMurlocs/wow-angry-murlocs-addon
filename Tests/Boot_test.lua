-- Loads every file of the TOC in order, like the game does, with saved data of 1.0.8,
-- then logs in and runs the slash commands.
-- From repo root: luajit Tests/Boot_test.lua
local Sim = dofile("Tests/sim.lua")
local M = dofile("Tests/widgetmock.lua")
local fails = 0
local function check(name, cond, extra)
  if cond then print("OK  " .. name) else
    fails = fails + 1
    print("FAIL " .. name .. (extra ~= nil and (" (" .. tostring(extra) .. ")") or ""))
  end
end

local sim = Sim.New(3)
local chat = {}
local c = sim:AddClient("Anna", { extraFiles = {}, env = {
  CreateFrame = M.CreateFrame, UIParent = M.UIParent, Minimap = M.Minimap, GameTooltip = M.Tooltip,
  UISpecialFrames = {}, tinsert = table.insert, STANDARD_TEXT_FONT = "game", SlashCmdList = {}, RAID_CLASS_COLORS = {},
  UnitAffectingCombat = function() return false end, IsInInstance = function() return false, "none" end,
  UnitIsDeadOrGhost = function() return false end, UnitOnTaxi = function() return false end,
  IsPlayerMoving = function() return false end, InCinematic = function() return false end, PlaySoundFile = function() return true, 1 end,
  GetLocale = function() return "deDE" end, InCombatLockdown = function() return false end,
  DEFAULT_CHAT_FRAME = { AddMessage = function(_, t) chat[#chat + 1] = t end },
} })
local env = c.env
env._G = env
env.AngryMurlocs, env.AngryMurlocsLocale, env.AngryMurlocsLocaleEN = nil, nil, nil
env.AngryMurlocsDB = { schema = 2, ui = { nerglishStyle = "schmaeh" }, minimap = { angle = 90 }, map = { pinSize = 23, pinStyle = "body" },
  levelUp = { showToasts = true, duration = 12, scale = 1, toastStyle = "classic", point = { "TOP", "UIParent", "TOP", 0, -80 } },
  death = { showToasts = false, duration = 10 }, frames = { main = { point = { "CENTER", "UIParent", "CENTER", 1, 2 } } },
  privacy = { shareWorkshop = true, sharePosition = false }, migrations = { pinSizeV18 = true, pinSizeV20 = true, pinSizeV26 = true, toastDurV2 = true } }

local listed = {}
for line in io.lines("AngryMurlocs.toc") do
  line = line:gsub("[\r%s]+$", "")
  if line ~= "" and line:sub(1, 1) ~= "#" then
    local path = line:gsub("\\", "/")
    listed[path] = true
    local chunk, err = loadfile(path)
    if not chunk then check("loads " .. path, false, err) else
      setfenv(chunk, env)
      local ok, e = pcall(chunk)
      if not ok then check("runs " .. path, false, e) end
    end
  end
end
local GR = env.AngryMurlocs
for _, dir in ipairs({ "Core", "Modules", "UI", "Localization" }) do
  local p = io.popen((package.config:sub(1, 1) == "\\" and "dir /b " or "ls ") .. dir)
  for f in p:lines() do
    f = f:gsub("%s+$", "")
    if f:match("%.lua$") then check("in the TOC: " .. f, listed[dir .. "/" .. f]) end
  end
  p:close()
end

local boot = GR._bootFrame
local function Fire(...) boot._scripts.OnEvent(boot, ...) end
Fire("ADDON_LOADED", "AngryMurlocs")
Fire("PLAYER_LOGIN")
Fire("PLAYER_ENTERING_WORLD")
sim:Run(20)
local function Errors()
  for _, t in ipairs(chat) do if t:find("error", 1, true) then return t end end
end
check("no errors while starting", not Errors(), Errors())

local db = env.AngryMurlocsDB
check("old settings kept for a way back", db.ui.nerglishStyle == "schmaeh" and db.levelUp.toastStyle == "classic" and db.frames.main.point[4] == 1)
check("choices kept", db.map.pinSize == 23 and db.minimap.angle == 90 and db.privacy.sharePosition == false and db.death.showToasts == false)

local slash, window = env.SlashCmdList.ANGRYMURLOCS, GR:GetModule("Window")
db.setup = { done = true }
for _, t in ipairs({ { "config", "options" }, { "options", "options" }, { "wanted", "wanted" }, { "bank", "bank" }, { "prof", "workshop" } }) do
  slash(t[1])
  check("/am " .. t[1], window:IsShown() and window:Current() == t[2], window:Current())
end
check("place and time of notifications taken over", db.toast and db.toast.duration == 12 and math.abs(db.toast.point[5] + 100) < 1e-6)
slash("")
check("/am closes", not window:IsShown())
slash("")
check("/am opens", window:IsShown())
for _, cmd in ipairs({ "help", "sync", "sync", "map", "share on", "share off", "prof share off", "diag on", "diag", "diag death", "diag off", "import", "old", "ws demo" }) do
  local n = #chat
  local ok, e = pcall(slash, cmd)
  check("/am " .. cmd, ok and (#chat > n or cmd == "import"), e)
end
sim:Run(5)
check("no errors afterwards", not Errors(), Errors())

print(fails .. " failures")
os.exit(fails == 0 and 0 or 1)
