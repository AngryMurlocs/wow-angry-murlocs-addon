-- Before/after login load: roster walks, sync pages, workshop traffic, end state.
-- From repo root: luajit Tests/LoginHitchPerf_test.lua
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

local FILES = {
  "Modules/Professions.lua",
  "Modules/Wanted.lua",
  "Modules/WantedSync.lua",
  "Modules/WorkshopSync.lua",
}

local function RunCase(active, workshopOn, label)
  local rosterCalls = 0
  local names = {}
  for i = 1, 200 do names[i] = "M" .. i .. "-Realm" end
  local sim = Sim.New(200 + active)
  local clients = {}
  for i = 1, active do
    local c = sim:AddClient("M" .. i, {
      extraFiles = FILES,
      env = {
        GetNumGuildMembers = function()
          rosterCalls = rosterCalls + 1
          return #names, 12
        end,
        GetGuildRosterInfo = function(idx) return names[idx], nil, 5 end,
      },
    })
    c.GR.db.privacy.shareWorkshop = workshopOn and true or false
    if workshopOn then c.GR:SendMessage("SHARE_WORKSHOP_CHANGED") end
    local scope = c.GR.Util.GetScopeDB()
    if scope then
      scope.wanted = scope.wanted or {}
      for w = 1, 500 do
        local key = "Foe" .. w .. "-Realm"
        if not scope.wanted[key] then
          local e = c.GR.WantedLogic.NewEntry()
          e.legacy = 1
          e.changedAt = 1700000000 + w
          c.GR.WantedLogic.Recount(e)
          scope.wanted[key] = e
        end
      end
    end
    clients[i] = c
  end
  local pagesBefore = 0
  for i = 1, active do
    pagesBefore = pagesBefore + (clients[i].GR.WantedLogic._syncPageCalls or 0)
  end
  local login = sim:AddClient("Login", {
    extraFiles = FILES,
    env = {
      GetNumGuildMembers = function()
        rosterCalls = rosterCalls + 1
        return #names, 12
      end,
      GetGuildRosterInfo = function(idx) return names[idx], nil, 5 end,
    },
  })
  login.GR.db.privacy.shareWorkshop = workshopOn and true or false
  if workshopOn then
    login.GR:GetModule("WorkshopSync"):OnEnable()
    login.GR:GetModule("WorkshopSync"):RequestCatchup(true)
  end
  login.Wanted:RequestSync("delta")
  sim:Run(45)
  local pages = 0
  for i = 1, active do
    pages = pages + (clients[i].GR.WantedLogic._syncPageCalls or 0)
  end
  pages = pages + (login.GR.WantedLogic._syncPageCalls or 0) - pagesBefore
  local wsFrames = sim:Count("WPP") + sim:Count("WPC") + sim:Count("WPSR") + sim:Count("WPX")
  local level = Sim.Level(login, "Foe1-Realm")
  print(string.format(
    "PERF %s active=%d workshop=%s rosterCalls=%d syncPages=%d wsFrames=%d loginLevel=%s",
    label, active, tostring(workshopOn), rosterCalls, pages, wsFrames, tostring(level)))
  check(label .. " login received wanted", level == 1, level)
  check(label .. " roster calls bounded", rosterCalls < (active + 1) * 20, rosterCalls)
  if not workshopOn then
    check(label .. " workshop off sends no catchup", sim:Count("WPSR") == 0, sim:Count("WPSR"))
  end
end

for _, n in ipairs({ 10, 25, 50 }) do
  RunCase(n, false, "off")
  RunCase(n, true, "on")
end

print(string.format("\n%d failures", fails))
if fails > 0 then os.exit(1) end
