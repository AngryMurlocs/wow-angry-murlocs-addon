-- The opening show: when it starts, that nothing ever gets in the way of the game, and where it leads.
-- From repo root: luajit Tests/UIIntro_test.lua [folder for pictures] [frames per second for a film]
local PICTURES, FPS = arg and arg[1], tonumber(arg and arg[2])
local Sim = dofile("Tests/sim.lua")
local fails = 0
local function check(name, cond, extra)
  if cond then print("OK  " .. name) else
    fails = fails + 1
    print("FAIL " .. name .. (extra ~= nil and (" (" .. tostring(extra) .. ")") or ""))
  end
end

local FILES = { "Core/BankLog.lua", "Modules/MapPins.lua", "Modules/People.lua", "Modules/PeopleSync.lua", "Modules/Feed.lua", "Modules/Professions.lua",
  "Modules/ProfRecipes.lua", "Modules/Wanted.lua", "Modules/Death.lua", "Modules/LevelUp.lua", "Modules/WorkshopSync.lua",
  "Core/BankShare.lua", "Core/BankStock.lua", "Core/BankRequests.lua", "Modules/BankRights.lua", "Modules/BankRead.lua", "Modules/BankSync.lua", "Modules/BankRequests.lua",
  "UI/Style.lua", "UI/Widgets.lua", "UI/Data.lua", "UI/DataWorkshop.lua", "UI/DataWanted.lua", "UI/DataBank.lua", "UI/Song.lua", "UI/Window.lua", "UI/Toast.lua", "UI/Minimap.lua", "UI/JobCard.lua",
  "UI/WhatsNew.lua", "UI/PageNews.lua", "UI/PageStart.lua", "UI/PageDeaths.lua", "UI/PageGuild.lua", "UI/PageProfile.lua", "UI/Setup.lua", "UI/Tour.lua", "UI/Intro.lua", "UI/PageWorkshop.lua", "UI/Orders.lua", "UI/OrderDetail.lua",
  "UI/NewOrder.lua", "UI/Recipes.lua", "UI/PageWanted.lua", "UI/PageBank.lua", "UI/PageSearch.lua", "UI/PageOptions.lua" }
local MEMBERS = { { "Anna-Realm", 60, "MAGE" }, { "Brakka Tiefschlund-Realm", 60, "DRUID" }, { "Grimm Flossenbiss-Realm", 58, "WARRIOR" },
  { "Mira Schlammzahn-Realm", 60, "MAGE" }, { "Nessa Kiemenklau-Realm", 49, "HUNTER" }, { "Zul Quakrufer-Realm", 54, "SHAMAN" } }

local function Client(locale, before)
  local sim = Sim.New(5)
  local M = dofile("Tests/widgetmock.lua")
  local world = { combat = false, instance = false, moving = false, dead = false, played = 0, stopped = 0 }
  local files = { unpack(FILES) }
  if locale == "deDE" then table.insert(files, 1, "Localization/deDE.lua") end
  local db = Sim.DefaultDB()
  if before then before(db) end
  local c = sim:AddClient("Anna", { db = db, extraFiles = files, env = {
    GameTooltip = M.Tooltip, Minimap = M.Minimap,
    GetNumGuildMembers = function() return #MEMBERS end,
    GetGuildRosterInfo = function(i) local m = MEMBERS[i] return m[1], "Rang", 3, m[2], "Klasse", "Orgrimmar", "", "", true, 0, m[3] end,
    PlaySound = function() end, IsGuildLeader = function() return false end, hooksecurefunc = function() end,
    C_Map = {}, GetItemCount = function() return 0 end, IsModifiedClick = function() return false end, LOCALIZED_CLASS_NAMES_MALE = {},
    CreateFrame = M.CreateFrame, UIParent = M.UIParent, UISpecialFrames = {}, tinsert = table.insert,
    STANDARD_TEXT_FONT = "game", RAID_CLASS_COLORS = {}, GetLocale = function() return locale end,
    InCombatLockdown = function() return world.combat end, IsInInstance = function() return world.instance end,
    IsPlayerMoving = function() return world.moving end, UnitIsDeadOrGhost = function() return world.dead end,
    UnitOnTaxi = function() return false end, InCinematic = function() return false end,
    PlaySoundFile = function(path, channel)
      world.played, world.path, world.channel = world.played + 1, path, channel
      return true, 77
    end,
    StopSound = function(handle) if handle == 77 then world.stopped = world.stopped + 1 end end,
  } })
  local GR, opened = c.GR, {}
  GR.DISCORD_INVITE = "https://discord.murlocs.eu"
  GR.GuildRoster.Refresh()
  db.newsSeen = GR.WhatsNew[1].version
  local tour = GR.Tour.Start
  GR.Tour.Start = function()
    opened[#opened + 1] = "tour"
    tour()
  end
  GR.Data.Ready = function() return not world.alone end
  local function Frame() return M.names and M.names.AngryMurlocsIntro end
  return { sim = sim, M = M, GR = GR, world = world, opened = opened, W = GR:GetModule("Window"), L = GR.Util.L, Frame = Frame,
    Shown = function() local f = Frame() return f ~= nil and f:IsShown() end,
    To = function(seconds, step)
      for _ = 1, math.floor(seconds / (step or 0.05) + 0.5) do Frame()._scripts.OnUpdate(Frame(), step or 0.05) end
    end }
end
local function Start(c) c.GR:GetModule("Intro"):OnEnable() end

for _, locale in ipairs({ "deDE", "enUS" }) do
  local c = Client(locale)
  local M, L = c.M, c.L
  Start(c)
  c.sim:Run(3)
  check("not right at the login", not c.Shown())
  c.sim:Run(10)
  check("then by itself", c.Shown())
  check("with the song, on the chosen channel", c.world.played == 1 and c.world.path:find("Intro%.ogg") and c.world.channel == c.GR.Sounds.Channel())
  check("notifications wait", c.GR.ToastQueue.IsPaused())
  c.To(2)
  check("call from the deep", M.Has(L("V2_INTRO_CALL_1")) and not M.Has(L("V2_INTRO_TITLE")))
  c.To(7.5)
  local function Seen(text) -- rows are there from the start, but invisible
    for _, o in ipairs(M.all) do
      if o._kind == "text" and o._text == text and M.Visible(o) then return o._parent._alpha > 0 end
    end
  end
  check("title, no novelty yet", M.Has(L("V2_INTRO_TITLE")) and not Seen(L("V2_INTRO_T_BANK")))
  c.sim:Run(3)
  M.LoseTexts()
  c.To(1.7)
  c.sim:Run(3)
  check("texts the game left empty come back", not M.Lost(), M.Lost())
  local flag, rays
  for _, o in ipairs(M.all) do
    if o._texture and tostring(o._texture):find("Strahlen") then rays = o._parent end
    if o._texture and tostring(o._texture):find("Schriftzug") and o._parent ~= c.W:Banner() then flag = o._parent end
  end
  check("rays behind the banner", rays._level < flag._level)
  check("no buttons of the end yet", not M.Click(L("V2_INTRO_GO")))
  c.To(8)
  for _, t in ipairs(M.Texts()) do if t:find("V2_", 1, true) then check("texts translated", false, t) end end
  check("all novelties", Seen(L("V2_INTRO_T_GUILD")) and Seen(L("V2_INTRO_T_TOASTS")))
  c.To(60)
  check("the song goes on until a click", c.world.stopped == 0 and M.Has(L("V2_INTRO_MUTE")))
  if PICTURES and not FPS then c.Frame():SetSize(1365, 768) M.Dump(PICTURES .. "/" .. locale .. "-intro.tsv", c.Frame()) end
  check("go", M.Click(L("V2_INTRO_GO")))
  check("the window opens underneath", c.W:IsShown() and c.W:Current() == "start" and c.Shown() and c.W:Banner()._alpha == 0)
  c.To(0.5)
  check("one click is enough", not M.Click(L("V2_INTRO_GO")) or #c.opened == 0)
  c.To(0.7)
  check("the banner has landed", not c.Shown() and c.W:Banner()._alpha == 1)
  c.sim:Run(2)
  check("then the tour", #c.opened == 1 and c.opened[1] == "tour")
  M.Click(L("V2_TOUR_END"))
  check("tour skipped: the card shines", c.W:Current() == "start" and c.GR.Start.card:IsShown())
  check("song fades, notifications go on", c.world.stopped == 1 and not c.GR.ToastQueue.IsPaused())
  check("remembered", c.GR.db.introSeen == true)
end

do
  local c = Client("deDE", function(db) db.introSeen = true end)
  Start(c)
  c.sim:Run(60)
  check("only once", not c.Shown())
  c.GR.db.setup = { done = true }
  -- the player
  local Song = c.GR.Song
  Song.Toggle()
  c.sim:Run(5)
  check("song plays from its own file", c.world.path:find("Gildenlied%.ogg") and math.abs(Song.Position() - 5) < 0.2 and Song.Clock(125) == "2:05")
  local bar = c.M.names.AngryMurlocsSong
  check("bar to turn it off, without the window", bar:IsShown() and not c.W:IsShown())
  bar._scripts.OnUpdate(bar, 0.1)
  if PICTURES and not FPS then bar._isRoot = true c.M.Dump(PICTURES .. "/deDE-lied-leiste.tsv", bar) bar._isRoot = nil end
  check("one click", c.M.Click(c.L("V2_SONG_STOP")) and not bar:IsShown())
  check("and stops", not Song.Position() and c.world.stopped == 1)
  Song.Toggle()
  c.sim:Run(200)
  bar._scripts.OnUpdate(bar, 0.1)
  check("over by itself, bar gone", not Song.Position() and not bar:IsShown())
  Song.Stop()
  Song.Toggle()
  c.W:Show("options")
  c.GR.Options.Tab("window")
  check("settings show it", c.M.Has(c.L("V2_SONG_STOP")) and c.M.Has("0:00 / 3:14"))
  bar:Hide() -- its button has the same name
  check("stop button", c.M.Click(c.L("V2_SONG_STOP")) and not Song.Position() and c.M.Has(c.L("V2_SONG_PLAY")))
  Song.Toggle()
  c.world.stopped = 0
  c.GR:GetModule("Intro"):Play()
  check("again on request", c.Shown())
  check("the intro ends the song", not Song.Position() and c.world.stopped == 1)
  c.world.stopped = 0
  check("skip", c.M.Click(c.L("V2_SETUP_SKIP")) and c.M.Has(c.L("V2_INTRO_T_TOASTS")) and not c.M.Click(c.L("V2_SETUP_SKIP")))
  check("sound off", c.M.Click(c.L("V2_INTRO_MUTE")) and c.world.stopped == 1 and c.Shown())
  c.M.Click(c.L("V2_INTRO_GO"))
  c.To(1.2)
  c.sim:Run(2)
  check("stays silent", c.opened[1] == "tour" and c.world.stopped == 1)
  c.GR:GetModule("Intro"):Play()
  c.M.Click(c.L("V2_SETUP_SKIP"))
  check("without tour", c.M.Click(c.L("V2_INTRO_PLAIN")))
  c.To(1.2)
  c.sim:Run(3)
  check("straight to the overview", not c.Shown() and #c.opened == 1 and c.W:Current() == "start" and c.W:Nav("guild"):IsShown())
end

for _, why in ipairs({ "combat", "instance", "moving", "dead", "alone" }) do
  local c = Client("deDE")
  c.world[why] = true
  Start(c)
  c.sim:Run(30)
  check("waits: " .. why, not c.Shown())
  c.world[why] = false
  c.sim:Run(5)
  check("comes after: " .. why, c.Shown())
end

do
  local c = Client("deDE")
  Start(c)
  c.sim:Run(10)
  c.To(2)
  c.world.combat = true
  c.Frame()._scripts.OnEvent(c.Frame(), "PLAYER_REGEN_DISABLED")
  check("a fight ends it at once", not c.Shown() and c.world.stopped == 1 and not c.GR.ToastQueue.IsPaused())
  check("and it may come again at the next login", not c.GR.db.introSeen)
  c.world.combat = false
  c.sim:Run(60)
  check("not in this session", not c.Shown())
  c.GR:GetModule("Intro"):Play()
  c.To(21)
  c.M.Click(c.L("V2_INTRO_GO"))
  c.To(0.4)
  c.world.combat = true
  c.Frame()._scripts.OnEvent(c.Frame(), "PLAYER_REGEN_DISABLED")
  check("a fight on the way to the window", not c.Shown() and c.W:Banner()._alpha == 1)
  c.world.combat = false
  c.W:Hide()
  c.sim:Run(3)
  check("no tour without the window", #c.opened == 0)
  c.GR:GetModule("Intro"):Play()
  c.Frame():Hide()
  check("closed with Escape: seen", c.GR.db.introSeen == true and #c.opened == 0)
end

do
  local c = Client("deDE")
  c.GR.Util.Print = function() end
  c.world.combat = true
  c.GR:GetModule("Intro"):Play()
  check("never opens in a fight", not c.Shown() and c.world.played == 0)
end

-- the whole way: show, menu, start and end of the tour, card, questions
if PICTURES and FPS then
  local c = Client("deDE")
  c.GR:GetModule("Intro"):Play()
  c.M.UIParent._isRoot = true
  local n, at = 0, 0
  local function Film(seconds)
    for _ = 1, math.floor(seconds * FPS + 0.5) do
      c.M.Dump(string.format("%s/%04d.tsv", PICTURES, n), c.M.UIParent)
      n, at = n + 1, at + 1 / FPS
      for _, f in ipairs({ unpack(c.M.all) }) do
        if f._scripts.OnUpdate and c.M.Visible(f) then f._scripts.OnUpdate(f, 1 / FPS) end
      end
      c.sim:Run(1 / FPS)
    end
  end
  Film(21)
  c.M.Click(c.L("V2_INTRO_GO"))
  Film(5)
  c.M.Click(c.L("V2_TOUR_GO"))
  Film(2)
  c.M.Click(c.L("V2_TOUR_END"))
  Film(3)
  c.M.Click(c.L("V2_CARD_GO"))
  Film(1.5)
  c.M.Click(c.L("V2_ROLE_TANK"))
  Film(1.5)
  c.M.Click(c.L("V2_SETUP_NEXT"))
  Film(1.5)
  c.M.Click(c.L("V2_IS_TWINK"))
  Film(1)
  c.M.Click("Mira Schlammzahn")
  Film(1)
  c.M.Click(c.L("V2_SETUP_NEXT"))
  Film(2)
  c.M.Click(c.L("V2_SETUP_DONE"))
  Film(2)
end

print(fails .. " failures")
os.exit(fails == 0 and 0 or 1)
