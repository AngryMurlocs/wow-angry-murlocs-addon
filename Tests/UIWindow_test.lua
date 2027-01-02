-- The 2.0 window with empty, normal and very large data, in both languages.
-- From repo root: luajit Tests/UIWindow_test.lua [folder for pictures, see tools/v2_render.py]
local PICTURES = arg and arg[1]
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
local GERMAN = { "Localization/deDE.lua", unpack(FILES) }
local CLASSES = { "MAGE", "WARRIOR", "DRUID", "SHAMAN", "HUNTER", "ROGUE", "PRIEST", "WARLOCK" }
local COLORS = { MAGE = { 0.41, 0.8, 0.94 }, WARRIOR = { 0.78, 0.61, 0.43 }, DRUID = { 1, 0.49, 0.04 },
  SHAMAN = { 0, 0.44, 0.87 }, HUNTER = { 0.67, 0.83, 0.45 }, ROGUE = { 1, 0.96, 0.41 },
  PRIEST = { 1, 1, 1 }, WARLOCK = { 0.58, 0.51, 0.79 } }

-- The window as it is once everything has flown in.
local function Still(c)
  for _, f in ipairs(c.M.all) do
    if f == c.Window:Banner() or f.stage then
      for _ = 1, 40 do if f._scripts.OnUpdate then f._scripts.OnUpdate(f, 0.05) end end
    end
  end
end
local function Client(sim, members, locale)
  local M = dofile("Tests/widgetmock.lua")
  local world = { combat = false, whispered = nil }
  local colors = {}
  for k, c in pairs(COLORS) do colors[k] = { r = c[1], g = c[2], b = c[3] } end
  local names = { [100] = "Große Manatränke", [101] = "Runenstoffverbände", [102] = "Dichte Wetzsteine", [200] = "Traumblatt" }
  local c = sim:AddClient("Anna", { extraFiles = locale == "enUS" and FILES or GERMAN, env = {
    GameTooltip = M.Tooltip, CreateFrame = M.CreateFrame, UIParent = M.UIParent, Minimap = M.Minimap, UISpecialFrames = {}, tinsert = table.insert,
    STANDARD_TEXT_FONT = "game", RAID_CLASS_COLORS = colors,
    InCombatLockdown = function() return world.combat end,
    GetNumGuildMembers = function() return #members end,
    GetGuildRosterInfo = function(i)
      local m = members[i]
      return m[1], m[6] or "Rang", i == 1 and world.leader and 0 or 3, m[2], "Klasse", m[3], "", "", m[4], 0, m[5]
    end,
    GetGuildRosterLastOnline = function() return 0, 0, 3, 2 end,
    C_Item = { GetItemNameByID = function(id) return names[id] end, GetItemIconByID = function() return 134400 end,
      GetItemMaxStackSizeByID = function(id) return id == 102 and 5 or 20 end },
    ChatFrameUtil = { SendTell = function(n) world.whispered = n end },
    GetItemCount = function(id) return id == 200 and 4 or 0 end,
    IsGuildLeader = function() return world.leader == true end,
    IsModifiedClick = function() return true end,
    hooksecurefunc = function(name, fn) world[name] = fn end,
    LOCALIZED_CLASS_NAMES_MALE = { ROGUE = "Schurke", HUNTER = "Jäger", WARRIOR = "Krieger" },
    C_Map = { OpenWorldMap = function(id) world.map = id end },
    GetLocale = function() return locale or "deDE" end,
  } })
  c.M, c.world = M, world
  c.GR.TEST_BUILD, c.GR.VERSION, c.GR.DISCORD_INVITE = true, "1.0.8", "https://discord.murlocs.eu"
  c.Window = c.GR:GetModule("Window")
  c.Still = Still
  c.GR.db.introSeen = true -- has its own test
  c.GR.db.newsSeen = c.GR.WhatsNew[1].version
  -- what the bank told at the last visit: 0 hidden, 1 see, 2 take
  c.Rights = function(...)
    local bank = c.GR.Util.GetScopeDB().bank
    bank.rights = { Rang = { t = 1, tabs = table.concat({ ... }) } }
  end
  c.GR.GuildRoster.Refresh()
  return c
end
local function Picture(c, name)
  if PICTURES then c.Still(c) c.M.Dump(PICTURES .. "/" .. name .. ".tsv", c.M.names.AngryMurlocsWindow) end
end
local function NoRawKeys(c, name)
  for _, t in ipairs(c.M.Texts()) do
    if t:find("V2_", 1, true) then return check(name .. " texts translated", false, t) end
  end
  check(name .. " texts translated", true)
end

local MEMBERS = {
  { "Anna-Realm", 60, "Orgrimmar", true, "MAGE" }, { "Brakka Tiefschlund-Realm", 60, "Winterquell", true, "DRUID", "Gezeitenorakel" },
  { "Grimm Flossenbiss-Realm", 58, "Un'Goro-Krater", true, "WARRIOR", "Gezeitenjäger" }, { "Mira Schlammzahn-Realm", 60, "Orgrimmar", true, "MAGE" },
  { "Nessa Kiemenklau-Realm", 49, "Feralas", true, "HUNTER" }, { "Орло-Realm", 60, "Tanaris", true, "ROGUE" },
  { "Zul Quakrufer-Realm", 54, "Brennende Steppe", false, "SHAMAN" }, { "Tarka-Realm", 37, "Brachland", false, "WARRIOR" },
}

for _, locale in ipairs({ "deDE", "enUS" }) do
  local sim = Sim.New(7)
  local members = { unpack(MEMBERS) }
  local c = Client(sim, members, locale)
  local W, M, GR = c.Window, c.M, c.GR
  GR.db.privacy.shareWorkshop = false

  -- nobody is asked by force: a card on the overview leads to the three questions
  W:Toggle()
  local L = GR.Util.L
  check("opens with the overview and the card", W:Current() == "start" and GR.Start.card:IsShown())
  NoRawKeys(c, locale .. " card")
  Picture(c, locale .. "-karte-einrichten")
  check("card leads to the questions", M.Click(L("V2_CARD_GO")) and W:Current() == "setup")
  check("language", M.Has("Weiter") == (locale == "deDE"))
  NoRawKeys(c, locale .. " setup 1")
  Picture(c, locale .. "-setup1")
  check("later: the card stays", M.Click(L("V2_SETUP_LATER")) and W:Current() == "start" and GR.Start.card:IsShown())
  M.Click(L("V2_CARD_GO"))
  M.Click(L("V2_ROLE_TANK"))
  NoRawKeys(c, locale .. " setup 2")
  Picture(c, locale .. "-setup2")
  local function Second(key)
    for _, o in ipairs(M.all) do if o.role == key and o.label and M.Visible(o) then o._scripts.OnClick(o) return true end end
  end
  check("second role never the main one", not Second("TANK") and Second("DPS"))
  Picture(c, locale .. "-setup2b")
  M.Click(L("V2_SETUP_NEXT"))
  check("role saved", GR:GetModule("People"):Mine().role == "TANK" and GR:GetModule("People"):Mine().role2 == "DPS")
  M.Click(L("V2_IS_TWINK"))
  check("twink needs a name first", not M.Click(L("V2_SETUP_NEXT")))
  check("self not offered", not M.Has("Anna"))
  check("main chosen", M.Click("Mira Schlammzahn"))
  NoRawKeys(c, locale .. " setup 3")
  Picture(c, locale .. "-setup3")
  check("main comes before sharing", M.Click(L("V2_SETUP_NEXT")))
  check("main saved", GR:GetModule("People"):Mine().main == "Mira Schlammzahn-Realm")
  NoRawKeys(c, locale .. " setup share")
  Picture(c, locale .. "-setup4")
  M.Click(L("V2_SHARE_DEATH"))
  check("nothing saved before done", GR.db.privacy.shareDeath ~= false)
  check("done", M.Click(L("V2_SETUP_DONE")))
  check("share saved", GR.db.privacy.shareDeath == false)
  check("workshop untouched", GR.db.privacy.shareWorkshop == false)
  check("back to the overview, card gone", W:Current() == "start" and not GR.Start.card:IsShown() and not GR.Setup.Open())
  W:Bare(true)
  check("bare after the intro", not W:Nav("guild"):IsShown())
  W:Bare(false)
  check("menu on its way", W:Nav("guild"):IsShown() and W:Nav("guild")._alpha == 0)
  c.Still(c)
  check("menu there", W:Nav("options")._alpha == 1 and not W:Banner()._scripts.OnUpdate)
  GR.Tour.Start()
  local tour = M.names.AngryMurlocsTour
  local function Spot(name) -- lets the spot arrive, then takes the picture
    for _ = 1, 30 do tour._scripts.OnUpdate(tour, 0.1) end
    NoRawKeys(c, locale .. " " .. name)
    Picture(c, locale .. "-" .. name)
  end
  local function Step(n) return M.Has(L("V2_TOUR_T_" .. n)) end
  local function Lit(f) -- the dark parts leave exactly this frame free
    local x, y, w, h = M.Rect(f)
    local _, _, _, top = M.Rect(tour._kids[1])
    local _, up = M.Rect(tour._kids[1])
    local _, down = M.Rect(tour._kids[2])
    local lx, _, lw = M.Rect(tour._kids[3])
    local rx = M.Rect(tour._kids[4])
    return math.abs(up + top - (y - 6)) < 1 and math.abs(down - (y + h + 6)) < 1 and math.abs(lx + lw - (x - 6)) < 1 and math.abs(rx - (x + w + 6)) < 1
  end
  check("tour starts", W:Current() == "start" and Step(1))
  Spot("tour1")
  M.Click(L("V2_TOUR_GO"))
  for i, goal in ipairs({ { "guild", "V2_NAV_GUILD" }, { "workshop", "V2_NAV_WORKSHOP" }, { "wanted", "V2_NAV_WANTED" }, { "bank", "V2_NAV_BANK" } }) do
    check("asks for " .. goal[1], Step(i * 2) and not M.Click(L("V2_SETUP_NEXT")))
    Spot("tour" .. i * 2)
    check("lit: " .. goal[1], Lit(W:Nav(goal[1])))
    M.Click(L(goal[2]))
    check("own click leads on to " .. goal[1], W:Current() == goal[1] and Step(i * 2 + 1))
    Spot("tour" .. i * 2 + 1)
    M.Click(L("V2_SETUP_NEXT"))
  end
  check("search", Step(10))
  Spot("tour10")
  W:SearchBox():SetText("Mira")
  sim:Run(2)
  check("typing leads on", W:Current() == "search" and Step(11))
  Spot("tour11")
  M.Click(L("V2_SETUP_NEXT"))
  local toast = M.names.AngryMurlocsToast
  check("a notification to click", Step(12) and toast:IsShown() and W:Current() == "start")
  sim:Run(20)
  check("it waits for the click", toast:IsShown() and GR.ToastQueue.IsPaused())
  local root = W:Frame()
  root._kids[#root._kids + 1] = toast
  toast._level = 50
  Spot("tour12")
  root._kids[#root._kids] = nil
  local heard
  c.env.PlaySound = function(kit) heard = kit return true end
  toast._scripts.OnClick(toast, "RightButton")
  check("on to the settings", Step(13) and not toast:IsShown())
  Spot("tour13")
  check("lit: settings", Lit(W:Nav("options")))
  M.Click(L("V2_NAV_OPTIONS"))
  check("notifications can be set", Step(14) and W:Current() == "options" and M.Visible(GR.Options.rows))
  Spot("tour14")
  check("lit: notifications", Lit(GR.Options.rows))
  local lvl = GR.Options.kinds.lvl
  lvl.drop._scripts.OnClick(lvl.drop)
  for _ = 1, 30 do tour._scripts.OnUpdate(tour, 0.1) end
  Picture(c, locale .. "-tour14-auswahl")
  local _, my, _, mh = M.Rect(lvl.drop.menu)
  local _, down = M.Rect(tour._kids[2])
  check("open list is lit, bubble makes room", down >= my + mh and not Step(14))
  lvl.drop.rows[#lvl.drop.choices]._scripts.OnClick(lvl.drop.rows[#lvl.drop.choices])
  tour._scripts.OnUpdate(tour, 0.1)
  check("bubble is back", Step(14))
  M.Click(L("V2_SETUP_NEXT"))
  check("map can be set", Step(15) and M.Visible(GR.Options.map))
  Spot("tour15")
  check("lit: map", Lit(GR.Options.map))
  M.Click(L("V2_SETUP_NEXT"))
  check("party, the card is done already", Step(17))
  check("with a murloc call, though notifications are silent", heard == 416 and not GR.Sounds.Get("lvl").enabled, heard)
  tour._scripts.OnUpdate(tour, 1)
  Spot("tour16")
  M.Click(L("V2_TOUR_FINISH"))
  check("tour over", W:Current() == "start" and not tour:IsShown() and not GR.ToastQueue.IsPaused())
  GR.Tour.Start()
  M.Click(L("V2_TOUR_END"))
  check("ended early", not tour:IsShown() and not GR.ToastQueue.IsPaused())
  W:Show("options")
  GR.Options.Tab("window")
  W:Show("options")
  GR.Options.Tab("window")
  check("can be opened again", M.Click(L("V2_OPT_TOUR_GO")) and Step(1))
  W:Hide()
  check("closing the window ends it", not tour:IsShown() and not GR.ToastQueue.IsPaused())
  W:Show("start")
  check("and it stays away", not tour:IsShown())
  GR.Tour.Start()
  for _ = 1, 2 do M.Click(L("V2_TOUR_GO")) M.Click(L("V2_NAV_GUILD")) end
  M.Click(L("V2_TOUR_END"))
  W:Show("guild")
  M.Click(L("V2_NAV_WORKSHOP"))
  check("clicks after the tour are only clicks", W:Current() == "workshop" and not tour:IsShown())
  -- a second character: sharing was answered for the whole account
  local People = GR:GetModule("People")
  GR.db.setup.chars = {}
  check("role known: nothing to set up", not GR.Setup.Open())
  People:SetMine("", "")
  check("without a role the card comes", GR.Setup.Open())
  GR.Tour.Start()
  M.Click(L("V2_TOUR_GO"))
  for _, key in ipairs({ "GUILD", "WORKSHOP", "WANTED", "BANK" }) do
    M.Click(L("V2_NAV_" .. key))
    M.Click(L("V2_SETUP_NEXT"))
  end
  M.Click(L("V2_SETUP_NEXT")) -- nothing typed
  toast._scripts.OnClick(toast, "RightButton")
  M.Click(L("V2_NAV_OPTIONS"))
  M.Click(L("V2_SETUP_NEXT"))
  M.Click(L("V2_SETUP_NEXT"))
  for _ = 1, 30 do tour._scripts.OnUpdate(tour, 0.1) end
  check("the tour points at it", Step(16) and Lit(GR.Start.card))
  Spot("tour16-karte")
  M.Click(L("V2_TOUR_END"))
  M.Click(L("V2_CARD_GO"))
  M.Click(L("V2_SETUP_NEXT"))
  check("two questions only", M.Has(L("V2_SETUP_Q_3")) and M.Has(L("V2_SETUP_DONE")))
  W:Show("start")
  GR.Setup.Close()
  W:Show("start")
  check("closed for good", not GR.Start.card:IsShown())
  People:SetMine("TANK", "Mira Schlammzahn-Realm", "DPS")
  check("skipping changes nothing", GR.db.privacy.shareDeath == false and GR:GetModule("People"):Mine().role == "TANK")
  sim:Run(10)

  check("empty overview", M.Has(L("V2_NO_JOBS")) and M.Has(L("V2_NO_NEWS")))
  NoRawKeys(c, locale .. " empty overview")
  Picture(c, locale .. "-leer")

  -- orders and news
  local WL = GR.WorkshopLogic
  local ws = GR:GetModule("WorkshopSync"):GetBag()
  local now = sim:Wall()
  local function Order(id, by, item, qty, age)
    WL.ApplyAction(ws, { op = "publish", id = id, kind = "help", title = "T" .. id, created = now - age, seq = 1,
      itemId = item, targetQty = qty, items = item and { { itemId = item, targetQty = qty } } or nil, deliveryMethod = "mail" },
      by, nil, now - age)
  end
  Order("a", "Mira Schlammzahn-Realm", 100, 20, 500)
  Order("b", "Grimm Flossenbiss-Realm", 101, 60, 400)
  Order("c", "Brakka Tiefschlund-Realm", 102, 12, 300)
  Order("d", "Anna-Realm", 100, 5, 200)
  -- received just now, but three hours old according to its id
  Order("Grimm Flossenbiss-Realm~" .. (now - 10800) .. "~1", "Grimm Flossenbiss-Realm", 101, 9, 0)
  local give = "Nessa Kiemenklau-Realm~" .. (now - 9000) .. "~1"
  Order(give, "Nessa Kiemenklau-Realm", 101, 9, 0)
  ws.entries[give].kind = "offer"
  Order("e", "Zul Quakrufer-Realm", nil, nil, 100)
  WL.ApplyAction(ws, { op = "confirm_pledge", id = "a", memberKey = "Nessa Kiemenklau-Realm", pledged = 12, itemId = 100 },
    "Mira Schlammzahn-Realm", nil, now)
  GR:SendMessage("LVL_UPDATE", "Grimm Flossenbiss-Realm", 58)
  GR:SendMessage("DEATH_UPDATE", "Zul Quakrufer-Realm", { eventId = "x1", zone = "Tanaris" })
  GR:SendMessage("SIGHT_APPLIED", "Edwin Falkenhand-Fremd", "Brennende Steppe", "Mira")
  local scope = GR.Util.GetScopeDB()
  scope.bank = GR.BankLog.Ensure(scope.bank or {})
  c.Rights(1)
  GR.BankLog.Add(scope.bank, { t = now - 4000, tab = 1, kind = "deposit", who = "Mira", item = 5, name = "[Traumblatt]", count = 20 })
  GR.BankLog.Add(scope.bank, { t = now - 10, tab = 1, kind = "withdraw", who = "Geheimer", item = 6, name = "[Arkanitbarren]", count = 3 })
  GR.BankLog.Add(scope.bank, { t = now - 10, kind = "withdrawMoney", who = "Geheimer", money = 990000 })
  sim:Run(1)
  check("no withdrawal in news", not M.Has("Geheimer") and not M.Has("Arkanit"))
  local all = GR.Data.News()
  for _, n in ipairs(all) do if n.player == "Geheimer" then check("withdrawal leaked", false) end end
  check("news has level-up", M.Has(string.format(L("V2_NEWS_LEVEL"), 58)))
  check("offer = rest", M.Has(string.format(L("V2_JOB_GIVE"), 8)))
  check("offer = one stack", M.Has(string.format(L("V2_JOB_GIVE"), 5)))
  check("order without amount only viewable", M.Has(L("V2_JOB_VIEW")))
  local jobs, stats = GR.Data.Jobs()
  check("own order last", jobs[#jobs].own == true and stats.open == 7)
  for _, j in ipairs(jobs) do if j.id == give then check("gift is not a request", j.offer == nil) end end
  for _, n in ipairs(GR.Data.News()) do
    if n.kind == "job" and n.player:find("Grimm") and n.at > now - 400 then check("old order looks new", false) end
    if n.kind == "job" and n.player:find("Nessa") then check("gift in news as request", false) end
  end
  Picture(c, locale .. "-start")

  -- promising takes part without a question
  check("not taking part yet", GR.db.privacy.shareWorkshop == false)
  M.Click(string.format(L("V2_JOB_GIVE"), 8))
  sim:Run(2)
  check("pledged", M.Has(L("V2_JOB_PLEDGED")) and GR.db.privacy.shareWorkshop == true)
  check("my pledge first", GR.Data.Jobs()[1].id == "a" and GR.Data.Jobs()[1].have == 20)
  NoRawKeys(c, locale .. " overview")

  -- guild
  GR.db.privacy.shareProfessions = true
  GR.Util.GetScopeDB().prof.cache["Mira Schlammzahn-Realm"] = { time = now, list = {
    { key = "alch", name = "Alchimie", skill = 300 }, { key = "herb", name = "Kräuterkunde", skill = 285 }, { key = "cook", name = "Kochkunst", skill = 200 },
    { key = "defense", name = "Verteidigung", skill = 300 } } }
  GR.Util.GetScopeDB().prof.cache["Brakka Tiefschlund-Realm"] = { time = now, list = {
    { key = "bs", name = "Schmiedekunst", skill = 300, spec = "armor" }, { key = "mine", name = "Bergbau", skill = 300 } } }
  GR.Util.GetScopeDB().prof.cache["Grimm Flossenbiss-Realm"] = { time = now, list = {
    { key = "lw", name = "Lederverarbeitung", skill = 262, spec = "elemental" }, { key = "skin", name = "Kürschnerei", skill = 91, spec = "armor" } } }
  W:Show("guild")
  check("guild online only", #GR.Data.Members({ online = true }) == 6 and not M.Has("Tarka"))
  check("rank with twink", M.Has(string.format(L("V2_RANK_TWINK"), "Rang", "Mira Schlammzahn")))
  check("rank", M.Has("Rang"))
  check("skill", M.Has("|cff9acb2b300|r") and M.Has("|cfff6e6c6285|r"))
  check("specialization", M.Has("|cff9acb2b300|r  " .. L("V2_SPEC_ARMOR")) and M.Has("|cfff6e6c691|r"))
  check("no weapon skills", not M.Has("defense") and not M.Has("Verteidigung"))
  for _, o in ipairs(M.all) do
    if o.member and o.member.display == "Brakka Tiefschlund" and M.Visible(o) then o._scripts.OnEnter(o) end
  end
  check("member tooltip", M.Tooltip.shows == "Brakka Tiefschlund" and table.concat(M.Tooltip.lines, "|"):find(L("V2_SPEC_ARMOR"), 1, true) ~= nil)
  M.Tooltip.owner._scripts.OnLeave(M.Tooltip.owner)
  check("tooltip gone", M.Tooltip.shows == nil)
  NoRawKeys(c, locale .. " guild")
  Picture(c, locale .. "-gilde")
  M.Click(L("V2_FILTER_ALL"))
  check("offline shown with time", M.Has("Tarka") and M.Has(string.format(L("V2_AGO_DAYS"), 3)))
  Picture(c, locale .. "-gilde-alle")
  for _, o in ipairs(M.all) do
    if o.tip == L("V2_WHISPER") and M.Visible(o) then o._scripts.OnClick(o) break end
  end
  check("whisper", c.world.whispered == "Brakka Tiefschlund-Realm", c.world.whispered)
  M.Click(L("V2_ROLE_HEAL"))
  check("no healer", M.Has(L("V2_GUILD_EMPTY_ROLE")))
  M.Click(L("V2_ROLE_HEAL"))
  check("filter off again", not M.Has(L("V2_GUILD_EMPTY_ROLE")))

  -- change role later
  M.Click(L("V2_MY_ROLE_EDIT"))
  check("edit starts at role", W:Current() == "setup" and M.Has(L("V2_SETUP_Q_2")))
  M.Click(L("V2_SETUP_SKIP"))
  M.Click(L("V2_IS_MAIN"))
  M.Click(L("V2_SETUP_DONE"))
  check("role kept, main cleared", GR:GetModule("People"):Mine().role == "TANK" and GR:GetModule("People"):Mine().main == "")
  check("back on guild page", W:Current() == "guild")

  -- an unfinished twink choice or a main who left never blocks the role
  GR:GetModule("People"):SetMine("TANK", "Mira Schlammzahn-Realm")
  local gone = table.remove(members)
  for i, m in ipairs(members) do if m[1]:find("Mira") then gone = table.remove(members, i) break end end
  GR.GuildRoster.Refresh()
  M.Click(L("V2_MY_ROLE_EDIT"))
  M.Click(L("V2_SETUP_NEXT"))
  M.Click(L("V2_IS_MAIN"))
  M.Click(L("V2_IS_TWINK"))
  M.Click(L("V2_SETUP_BACK"))
  M.Click(L("V2_ROLE_HEAL"))
  M.Click(L("V2_SETUP_NEXT"))
  check("role saved although main is gone", GR:GetModule("People"):Mine().role == "HEAL")
  W:Show("guild")

  W:Show("options")
  -- combat
  c.Window.events._scripts.OnEvent(c.Window.events, "PLAYER_REGEN_DISABLED")
  check("closes in combat", not W:IsShown())
  c.world.combat = true
  W:Toggle()
  check("stays closed in combat", not W:IsShown())
end

-- no guild, no data
do
  local sim = Sim.New(8)
  local c = Client(sim, {})
  c.env.IsInGuild = function() return false end
  c.GR.Util.GuildScopeKey = function() return nil end
  c.GR.Util.GetScopeDB = function() return nil end
  c.Window:Toggle()
  check("no guild: overview", c.Window:Current() == "start" and c.M.Has(c.GR.Util.L("V2_NO_GUILD")))
  c.Window:Show("guild")
  check("no guild: guild page", c.M.Has(c.GR.Util.L("V2_NO_GUILD")))
end

-- 900 members
do
  local sim = Sim.New(9)
  local many = {}
  for i = 1, 900 do many[i] = { string.format("Murloc%03d-Realm", i), 60, "Orgrimmar", i % 2 == 0, CLASSES[i % 8 + 1] } end
  local c = Client(sim, many)
  c.GR.db.setup = { done = true }
  local t0 = os.clock()
  c.Window:Show("guild")
  c.M.Click(c.GR.Util.L("V2_FILTER_ALL"))
  local frames = #c.M.all
  check("large guild opens", c.M.Has("Murloc002"))
  for _ = 1, 400 do
    for _, o in ipairs(c.M.all) do
      if o._scripts.OnMouseWheel then o._scripts.OnMouseWheel(o, -1) end
    end
  end
  check("scrolls to the end", c.M.Has("Murloc899"))
  check("no new rows while scrolling", #c.M.all == frames)
  check("fast enough", os.clock() - t0 < 2, os.clock() - t0)
  Picture(c, "viele")
end

-- guild bank: members and officers, in both languages
for _, locale in ipairs({ "deDE", "enUS" }) do
  local sim = Sim.New(12)
  local c = Client(sim, { unpack(MEMBERS) }, locale)
  local W, M, GR, D = c.Window, c.M, c.GR, c.GR.Data
  local L, now = GR.Util.L, sim:Wall()
  GR.db.setup = { done = true }
  local officer = false
  c.env.C_GuildInfo = { IsGuildOfficer = function() return officer end }
  local function F(key, ...) return string.format(L(key), ...) end
  local function Look(name) NoRawKeys(c, locale .. " " .. name) Picture(c, locale .. "-" .. name) end
  local function Box(hint)
    for _, o in ipairs(M.all) do
      if o._kind == "EditBox" and M.Visible(o) then
        for _, kid in ipairs(o._kids) do if kid._kind == "text" and kid._text == hint then return o end end
      end
    end
  end

  W:Show("bank")
  check("rights unknown: visit the bank once", M.Has(L("V2_BANK_VISIT")))
  Look("bank-leer")

  local scope = GR.Util.GetScopeDB()
  scope.bank = GR.BankLog.Ensure({})
  local function Add(r) GR.BankLog.Add(scope.bank, r) end
  local function Item(hours, kind, who, item, count, tab, name)
    Add({ t = now - hours * 3600, tab = tab or 1, kind = kind, who = who, item = item, count = count, name = name or "" })
  end
  Item(0, "deposit", "Mira Schlammzahn", 200, 20)
  Item(1, "withdraw", "Nimmt Was", 100, 5)
  Item(2, "deposit", "Grimm Flossenbiss", 101, 60, 2)
  Item(3, "move", "Zul Quakrufer", 102, 7)
  Item(4, "withdraw", "Geheimer", 102, 7, 3)
  Item(30, "deposit", "Nessa Kiemenklau", 999, 4, 1, "[Sehr langer Name eines Gegenstands, der nicht in die Zeile passt]")
  Item(31, "deposit", "Nessa Kiemenklau", 998, 4)
  Add({ t = now - 5 * 3600, kind = "depositMoney", who = "Mira Schlammzahn", money = 500000 })
  Add({ t = now - 6 * 3600, kind = "withdrawMoney", who = "Brakka Tiefschlund", money = 990000 })
  Add({ t = now - 7 * 3600, kind = "repair", who = "Brakka Tiefschlund", money = 12345 })
  Add({ t = now - 8 * 3600, kind = "buyTab", who = "Brakka Tiefschlund", money = 1000000 })
  scope.bank.balance = { t = now - 7200, money = 12840000 }
  scope.bank.tabNames = { "Kräuter", "Verbände", "Geheimfach" }
  local Stock = GR.BankStock
  Stock.Put(scope.bank, 1, Stock.Record(now - 7200, { [200] = 120, [100] = 25, [102] = 1, [998] = 3 }))
  Stock.Put(scope.bank, 2, Stock.Record(now - 300, { [101] = 60, [200] = 10 }))
  Stock.Put(scope.bank, 3, Stock.Record(now - 300, { [777] = 1 }))

  -- rights not known yet: no item, only the gold everybody can see
  W:Show("bank", { view = "log" })
  check("gold for everybody", M.Has("Brakka Tiefschlund") and M.Has(D.Money(12840000)))
  check("items wait for the first visit", not M.Has("Nimmt Was") and M.Has(L("V2_BANK_VISIT")))
  Look("bank-verlauf-ohne-besuch")

  -- member: sees tabs 1 and 2, not 3
  c.Rights(1, 1, 0)
  GR:SendMessage("BANK_UPDATED")
  sim:Run(1)
  check("log of visible tabs, withdrawals too", M.Has("Nimmt Was") and M.Has("Nessa Kiemenklau") and M.Has("Grimm Flossenbiss"))
  check("hidden tab stays hidden", not M.Has("Geheimer") and #D.BankRows({ kind = "all", text = "geheimer" }) == 0)
  check("tab name", M.Has("Kräuter"))
  check("thousands", D.Money(12840000) == (locale == "deDE" and "1.284 Gold" or "1,284 gold"), D.Money(12840000))
  check("small amounts", D.Money(5) == string.format(L("V2_COPPER"), 5) and D.Money(52000):find("20") ~= nil)
  Look("bank-verlauf")
  scope.bank.tabNames[1] = L("V2_BANK_WHERE") .. " Raid"
  GR:SendMessage("BANK_UPDATED")
  sim:Run(1)
  check("column does not repeat the word tab", M.Has("Raid") and not M.Has(L("V2_BANK_WHERE") .. " Raid"))
  Look("bank-verlauf-fach")
  scope.bank.tabNames[1] = "Kräuter"
  GR:SendMessage("BANK_UPDATED")
  sim:Run(1)
  local got, leave = M.Hover("Mira Schlammzahn")
  check("bank tooltip", got == "item:200", got)
  if leave then leave() end
  M.Click(L("V2_BANK_OUT"))
  check("only withdrawals", M.Has("Nimmt Was") and not M.Has("Mira Schlammzahn"))
  check("moving is not taking", #D.BankRows({ kind = "out", text = "" }) == 4, #D.BankRows({ kind = "out", text = "" }))
  M.Click(L("V2_BANK_IN"))
  check("only deposits", not M.Has("Nimmt Was") and M.Has("Mira Schlammzahn"))
  W:Show("bank", { name = "Traumblatt" })
  check("search opens the log filtered", M.Has("Mira Schlammzahn") and not M.Has("Grimm Flossenbiss"))
  W:Show("bank", { name = "gibtsnicht" })
  check("no hit", M.Has(L("V2_BANK_NO_HIT")))

  -- contents
  M.Click(L("V2_BANK_VIEW_STOCK"))
  check("contents", M.Has("Traumblatt") and M.Has(F("V2_BANK_PIECES", 120)) and M.Has(F("V2_BANK_PIECES", 60)))
  local rows = D.BankStock("")
  check("nothing from the hidden tab", #rows == 6, #rows)
  for _, r in ipairs(rows) do if r.item == 777 then check("hidden item leaked", false) end end
  for _, hit in ipairs(D.Search("777")) do if hit.itemId == 777 then check("hidden item found", false) end end
  check("search finds contents", (D.Search("Traumblatt")[1] or {}).arg.view == "stock" or #D.Search("Traumblatt") > 1)
  check("search by tab", #D.BankStock("verb") == 2, #D.BankStock("verb"))
  check("no officer tabs", not M.Has(L("V2_BANK_VIEW_GIVEN")))
  Look("bank-bestand")

  -- asking for something
  W:Show("bank", { view = "stock", name = "manatr" })
  check("ask", M.Click(L("V2_BANK_REQUEST")))
  check("says how many", M.Has(F("V2_BANK_HOW_MANY", 25, "Kräuter")))
  Look("bank-anfragen")
  local note = Box(L("V2_BANK_WHAT_FOR"))
  check("box for the purpose", note ~= nil)
  if note then note:SetText("Für den Raid am Sonntag") end
  check("sent", M.Click(L("V2_BANK_SEND")))
  local mine
  for _, r in pairs(scope.bank.requests or {}) do mine = r end
  check("request saved", mine and mine.item == 100 and mine.count == 1 and mine.tab == 1 and mine.note == "Für den Raid am Sonntag")
  check("shown with its state", M.Has(F("V2_BANK_N_ITEMS", 1, "Große Manatränke")) and M.Has(L("V2_BANK_VIEW_MINE") .. " 1"))
  Look("bank-meine-anfrage")

  sim:Run(2)
  check("sent to the guild", sim:Count("BKR") == 1, sim:Count("BKR"))
  check("withdrawn", M.Click(L("V2_BANK_CANCEL")) and mine.s == "canceled")
  check("member sees own history", M.Has(D.Ago(now)) or #D.BankRequests() == 1)

  -- requests of others
  local same = function(a, b) return a == b end
  local function Other(who, item, count, tab, age, text)
    return GR.BankRequests.New(scope.bank, { who = who .. "-Realm", item = item, count = count, tab = tab, note = text or "" }, now - age, age, same)
  end
  local first = Other("Mira Schlammzahn", 200, 10, 1, 300, "Für den Raid am Sonntag")
  local second = Other("Grimm Flossenbiss", 100, 5, 1, 900)
  Other("Zul Quakrufer", 101, 5, 2, 950)
  local third = Other("Brakka Tiefschlund", 200, 40, 1, 90000)
  GR.BankRequests.Act(scope.bank, second.id, "approve", "Nessa Kiemenklau-Realm", now - 800, nil, same)
  GR.BankRequests.Act(scope.bank, third.id, "decline", "Nessa Kiemenklau-Realm", now - 80000, "Brauchen wir für den Raid", same)
  GR:SendMessage("BANK_UPDATED")
  sim:Run(1)
  check("member sees no request of others", not M.Has("Für den Raid am Sonntag") or #D.BankRequests() == 1)
  check("reserved", D.BankStock("manatr")[1].reserved == 5 and D.BankStock("manatr")[1].free == 20)
  check("member has no work", D.BankTodo() == 0)

  -- officer who may take out of tab 1 but only look into tab 2
  officer = true
  c.Rights(2, 1, 0)
  W:Show("bank", { view = "requests" })
  check("two wait, the one in tab 2 is not for this officer", D.BankTodo() == 2, D.BankTodo())
  check("who wants what", M.Has(F("V2_BANK_WANTS", "Mira Schlammzahn", F("V2_BANK_N_ITEMS", 10, "Traumblatt"))))
  check("number", M.Has(L("V2_BANK_VIEW_REQ") .. " 2"))
  Look("bank-offizier-anfragen")
  check("approve", M.Click(L("V2_BANK_APPROVE")) and first.s == "approved")
  sim:Run(1)
  check("hand over asks first", M.Click(L("V2_BANK_GIVE")) and M.Has(L("V2_BANK_GIVE_TITLE")))
  Look("bank-uebergeben")
  check("handed over", M.Click(L("V2_BANK_GIVE_YES")))
  sim:Run(1)
  check("one is done", first.s == "given" or second.s == "given")
  check("decline asks for a reason", M.Click(L("V2_BANK_DECLINE")) and Box(L("V2_BANK_REASON")) ~= nil)
  Look("bank-ablehnen")
  Box(L("V2_BANK_REASON")):SetText("Zu wenig da")
  local cards = 0
  for _, o in ipairs(M.all) do -- the button of the question, not the one in the row
    if o._kind == "Button" and M.Visible(o) and o.label and o.label._text == L("V2_BANK_DECLINE") and o:GetWidth() == 240 then o._scripts.OnClick(o) cards = cards + 1 end
  end
  sim:Run(1)
  check("declined with the reason", cards == 1 and (first.reason == "Zu wenig da" or second.reason == "Zu wenig da"), cards)
  check("nothing left to do", D.BankTodo() == 0 and M.Has(L("V2_BANK_NO_REQ")))
  M.Click(L("V2_BANK_VIEW_GIVEN"))
  check("history for officers", M.Has(F("V2_BANK_FOR", F("V2_BANK_N_ITEMS", 40, "Traumblatt"), "Brakka Tiefschlund")))
  check("history by officer", #D.BankGiven("nessa") >= 1 and #D.BankGiven("") == 4, #D.BankGiven(""))
  Look("bank-ausgegeben")
  local function AskButtons() -- the page's own button has the same word
    local n = 0
    for _, o in ipairs(M.all) do
      if o._kind == "Button" and M.Visible(o) and o.label and o.label._text == L("V2_BANK_REQUEST") and o:GetHeight() == 40 then n = n + 1 end
    end
    return n
  end
  -- may take out of tab 1 alone: no request there, but in tab 2
  W:Show("bank", { view = "stock" })
  check("may take: a hint, no button", M.Has(L("V2_BANK_TAKE_YOURSELF")) and D.BankStock("manatr")[1].take == true)
  Look("bank-bestand-offizier")
  W:Show("bank", { view = "stock", name = "verb" })
  check("may only look: button", AskButtons() == 2 and not M.Has(L("V2_BANK_TAKE_YOURSELF")), AskButtons())
  W:Show("bank", { view = "stock", name = "manatr" })
  check("only the hint", M.Has(L("V2_BANK_TAKE_YOURSELF")) and AskButtons() == 0, AskButtons())
  -- no officer, but may take out of tab 2: decides there and only there
  officer = false
  c.Rights(1, 2, 0)
  local raid = Other("Mira Schlammzahn", 101, 3, 2, 60, "Raid")
  Other("Mira Schlammzahn", 200, 3, 1, 50)
  W:Show("bank", { view = "requests" })
  check("any rank with the right has work", D.BankTodo() == 2 and M.Has(L("V2_BANK_VIEW_REQ") .. " 2"), D.BankTodo())
  for _, r in ipairs(D.BankRequests()) do check("only tab 2", r.mine or r.tab == 2, r.tab) end
  M.Click(L("V2_BANK_APPROVE"))
  check("and decides", raid.s == "approved")
  for _, r in ipairs(D.BankGiven("")) do check("history only of tab 2", r.mine or r.tab == 2, r.tab) end
  check("has the history page", M.Has(L("V2_BANK_VIEW_GIVEN")))
  c.Rights(1, 1, 0)
  GR:SendMessage("BANK_UPDATED")
  sim:Run(1)
  check("right lost: no work", D.BankTodo() == 0 and not M.Has(L("V2_BANK_VIEW_GIVEN")))
  check("rank lost: history gone", not M.Has("Brakka Tiefschlund") and #D.BankGiven("") == 1)

  for i = 1, 3900 do
    table.insert(scope.bank.items, { t = now - i * 7200, tab = 1, kind = "deposit", who = "Murloc" .. i, item = 200, name = "", count = i % 20 + 1 })
  end
  local t0 = os.clock()
  W:Show("bank", { name = "murloc" })
  check("full log fast enough", os.clock() - t0 < 0.5, os.clock() - t0)
  check("full log shown", M.Has("Murloc1"))
end

-- workshop: every view, in both languages
for _, locale in ipairs({ "deDE", "enUS" }) do
  local sim = Sim.New(11)
  local members = { unpack(MEMBERS) }
  local c = Client(sim, members, locale)
  local W, M, GR, D = c.Window, c.M, c.GR, c.GR.Data
  local L = GR.Util.L
  GR.db.setup, GR.db.privacy.shareWorkshop = { done = true }, false
  local function F(key, ...) return string.format(L(key), ...) end
  local function Box(hint) -- the visible edit box with this placeholder
    for _, o in ipairs(M.all) do
      if o._kind == "EditBox" and M.Visible(o) then
        for _, kid in ipairs(o._kids) do if kid._kind == "text" and kid._text == hint then return o end end
      end
    end
  end
  local function Tip(name, text, want)
    local got, leave = M.Hover(text)
    check("tooltip " .. name, got == want, got)
    if leave then leave() end
    check("tooltip gone " .. name, M.Tooltip.shows == nil)
  end
  local function amountBox()
    for _, o in ipairs(M.all) do
      if o._kind == "EditBox" and M.Visible(o) and o._w < 70 then return o end
    end
  end
  local function Amount(n) amountBox():SetText(tostring(n)) end
  local function Look(name) NoRawKeys(c, locale .. " " .. name) Picture(c, locale .. "-" .. name) end

  W:Show("workshop")
  check("workshop empty", M.Has(L("V2_JOBS_NONE_OPEN")) and M.Has(L("V2_WHO_CRAFTS_NONE")))
  Look("werkstatt-leer")
  M.Click(L("V2_TAB_RECIPES"))
  check("recipes empty", M.Has(L("V2_RECIPES_NONE")))
  Look("rezepte-leer")

  -- recipes and professions of the guild
  local cache = GR.Util.GetScopeDB().prof.cache
  local function Knows(who, prof, skill, ids)
    cache[who] = cache[who] or { time = 1, list = {}, recipes = {} }
    table.insert(cache[who].list, { key = prof, name = prof, skill = skill })
    cache[who].recipes[prof] = { ids = ids, complete = true, rev = 1, scanAt = 1 }
  end
  local R = GR:GetModule("ProfRecipes")
  Knows("Mira Schlammzahn-Realm", "alch", 300, { 900, 904, 905 })
  Knows("Nessa Kiemenklau-Realm", "tail", 265, { 901 })
  Knows("Brakka Tiefschlund-Realm", "bs", 300, { 902 })
  Knows("Zul Quakrufer-Realm", "alch", 210, { 900 })
  Knows("Zul Quakrufer-Realm", "ench", 290, { 903 })
  local function Meta(id, name, item, cat, catName, mats)
    R.StoreMeta(id, { name = name, outputItemID = item, categoryId = cat, categoryName = catName, reagents = mats,
      reagentsResolved = mats and true, isEnchant = item == nil or nil })
  end
  Meta(900, "Große Manatränke", 100, 7, "Tränke", { { itemID = 200, qty = 3, name = "Traumblatt" }, { itemID = 201, qty = 1, name = "Kristallphiole" } })
  Meta(904, "Feuerschutztränke", 104, 7, "Tränke")
  Meta(905, "Fläschchen der Titanen", 105, 8, "Fläschchen")
  Meta(901, "Runenstoffverbände", 101, 9, "Verbände")
  Meta(902, "Dichte Wetzsteine", 102, 10, "Steine")
  Meta(903, "Waffe: Kreuzfahrer", nil)
  R.InvalidateGuildRecipeIndex()
  GR:SendMessage("PROF_RECIPES_CHANGED")
  sim:Run(1)
  check("recipes appear", M.Has(D.ProfName("alch")))
  M.Click(L("V2_ALL_PROFS"))
  local choice
  for _, o in ipairs(M.all) do
    if o._kind == "Button" and M.Visible(o) and o.label and o.label._text == D.ProfName("alch") then choice = o end
  end
  choice._scripts.OnClick(choice)
  check("profession menu closes", not M.Has(D.ProfName("bs")))
  check("categories open", M.Has("Große Manatränke") and M.Has("Fläschchen der Titanen"))
  Tip("recipe", "Große Manatränke", "item:100")
  Tip("category", "Tränke", nil)
  M.Click("Große Manatränke")
  Tip("material", "3 × Traumblatt", "item:200")
  check("detail: crafters and materials", M.Has("Mira Schlammzahn") and M.Has("3 × Traumblatt") and M.Has(F("V2_YOU_HAVE", 4)))
  Look("rezepte")
  M.Click("Tränke")
  check("category folds", not M.Has("Feuerschutztränke"))
  M.Click("Tränke")
  M.Click(L("V2_WHISPER"))
  check("whisper crafter", c.world.whispered == "Mira Schlammzahn-Realm", c.world.whispered)
  Box(L("V2_RECIPE_FIND")):SetText("gibtesnicht")
  check("no recipe", M.Has(L("V2_RECIPES_NO_HIT")))
  Box(L("V2_RECIPE_FIND")):SetText("")

  -- order from a recipe
  check("order from recipe", M.Click(L("V2_RECIPE_ORDER")) and M.Has(L("V2_NEW_READY")))
  Amount(12)
  Look("neu")
  M.Click(L("V2_NEW_ADD"))
  check("line added", M.Has("12 × Große Manatränke"))
  Tip("order line", "12 × Große Manatränke", "item:100")
  local item = Box("")
  for _, o in ipairs(M.all) do if o._kind == "EditBox" and M.Visible(o) and o._w == 486 then item = o end end
  item:SetText("wetz")
  check("suggestion", M.Has("Dichte Wetzsteine") and M.Has(L("V2_NEW_NEED_ITEM")))
  Look("neu-vorschlag")
  Tip("suggestion", "Dichte Wetzsteine", "item:102")
  item._scripts.OnEscapePressed(item)
  check("escape closes the suggestions", not M.Has("Dichte Wetzsteine") and item:GetText() == "wetz")
  item:SetText("wetzs")
  check("cannot post half a name", not M.Click(L("V2_NEW_SUBMIT")))
  M.Click("Dichte Wetzsteine")
  check("picked", item:GetText() == "Dichte Wetzsteine" and M.Has(L("V2_NEW_READY")))
  Amount("")
  check("empty amount is asked for", M.Has(L("V2_NEW_NEED_QTY")))
  Amount(5)
  M.Click(L("V2_NEW_MORE"))
  Box(L("V2_NEW_NOTE_HINT")):SetText("Traumblatt liegt bereit")
  M.Click(L("V2_DUE_AT"))
  check("date needed", M.Has(L("V2_NEW_BAD_DATE")))
  Box(L("V2_DUE_DATE")):SetText("31.02.2099")
  check("impossible date", M.Has(L("V2_NEW_BAD_DATE")))
  Box(L("V2_DUE_DATE")):SetText("24.12.2001")
  check("old date", M.Has(L("V2_NEW_PAST_DATE")))
  Box(L("V2_DUE_DATE")):SetText("24.12.2035")
  check("good date", M.Has(L("V2_NEW_READY")))
  M.Click(L("V2_NAV_BANK"))
  W:Show("workshop", { view = "new" })
  M.Click(L("V2_HOW_HAND"))
  Look("neu-mehr")
  W:Hide()
  W:Show("workshop", { view = "new" })
  check("draft survives closing", item:GetText() == "Dichte Wetzsteine" and M.Has("12 × Große Manatränke"))
  c.world.HandleModifiedItemClick("|cffffffff|Hitem:101::::|h[x]|h|r")
  check("shift-click fills in", item:GetText() == "Runenstoffverbände")
  check("leader kinds hidden", not M.Has(L("V2_KIND_RAID")))

  local before = #sim.bus
  check("post", M.Click(L("V2_NEW_SUBMIT")))
  sim:Run(3)
  check("shows the new order", M.Has(L("V2_OWN_HINT")) and M.Has("Traumblatt liegt bereit"))
  local sent = 0
  for i = before + 1, #sim.bus do if sim.bus[i].msg:match("WPP|") then sent = sent + 1 end end
  check("sent once", sent == 1, sent)
  Look("auftrag-eigener")
  W:Show("workshop", { view = "new" })
  check("form is empty again", item:GetText() == "" and not M.Has("12 × Große Manatränke"))
  M.Click(L("V2_KIND_ENCH"))
  item:SetText("kreuz")
  Tip("enchantment", "Waffe: Kreuzfahrer", "spell:903")
  M.Click("Waffe: Kreuzfahrer")
  check("enchantment without amount", M.Has(L("V2_NEW_READY")))
  Look("neu-verzauberung")
  M.Click(L("V2_NEW_SUBMIT"))
  sim:Run(3)
  check("enchantment order", M.Has(L("V2_OWN_HINT_GENERAL")))
  W:Show("workshop", { view = "new", recipe = 904 })
  check("amount of the last order is gone", M.Has(L("V2_NEW_READY")) and amountBox():GetText() == "1", amountBox():GetText())
  Amount(200)
  W:Show("workshop", { view = "new", recipe = 905 })
  check("other recipe starts at one", amountBox():GetText() == "1")
  M.Click(L("V2_NEW_CLEAR"))
  check("clear empties the form", item:GetText() == "")

  -- an order of somebody else from promise to arrival
  local WL = GR.WorkshopLogic
  local ws = GR:GetModule("WorkshopSync"):GetBag()
  local now = sim:Wall()
  local function Order(id, by, items, extra)
    local a = { op = "publish", id = id, kind = "help", title = "T", created = now - 300, seq = 1, items = items,
      deliveryMethod = items and "mail" or nil }
    for k, v in pairs(extra or {}) do a[k] = v end
    WL.ApplyAction(ws, a, by, nil, now - 300)
  end
  Order("m", "Mira Schlammzahn-Realm", { { itemId = 100, targetQty = 20 }, { itemId = 101, targetQty = 60 }, { itemId = 102, targetQty = 4 },
    { itemId = 104, targetQty = 9 } })
  Order("s", "Grimm Flossenbiss-Realm", nil, { title = "Waffe: Kreuzfahrer" })
  for i = 1, 9 do Order("x" .. i, "Brakka Tiefschlund-Realm", { { itemId = 101, targetQty = 10 * i } }) end
  WL.ApplyAction(ws, { op = "confirm_pledge", id = "m", memberKey = "Nessa Kiemenklau-Realm", pledged = 12, itemId = 100 }, "Mira Schlammzahn-Realm", nil, now)
  W:Show("workshop")
  sim:Run(1)
  Look("werkstatt")
  W:Show("workshop", { view = "job", id = "m" })
  check("detail with helper", M.Has("Nessa Kiemenklau") and M.Has(F("V2_WHERE_MAIL", "Mira Schlammzahn")))
  Amount(3)
  WL.ApplyAction(ws, { op = "confirm_pledge", id = "m", memberKey = "Zul Quakrufer-Realm", pledged = 1, itemId = 100 }, "Mira Schlammzahn-Realm", nil, now)
  GR:SendMessage("WORKSHOP_CHANGED")
  sim:Run(1)
  check("typed amount stays when others promise", amountBox():GetText() == "3", amountBox():GetText())
  WL.ApplyAction(ws, { op = "confirm_pledge", id = "m", memberKey = "Zul Quakrufer-Realm", pledged = 0, itemId = 100 }, "Mira Schlammzahn-Realm", nil, now)
  Amount(6)
  M.Click(L("V2_PLEDGE"))
  check("no withdrawal while the answer is under way", not M.Click(L("V2_WITHDRAW")))
  M.Click("Dichte Wetzsteine")
  check("no second promise meanwhile", M.Has(F("V2_PENDING_OTHER", "Mira Schlammzahn")) and not M.Has(L("V2_PLEDGE")))
  M.Click("Große Manatränke")
  check("waits", M.Has(F("V2_PENDING_AMOUNT", 6, "Mira Schlammzahn")), table.concat(M.Texts(), "/"))
  WL.ApplyAction(ws, { op = "confirm_pledge", id = "m", memberKey = "Anna-Realm", pledged = 6, itemId = 100 }, "Mira Schlammzahn-Realm", nil, now)
  GR:SendMessage("WORKSHOP_CHANGED")
  sim:Run(1)
  check("can deliver", M.Has(F("V2_YOU_GIVE", 6, 6)))
  Box(L("V2_CHAT_HINT")):SetText("Ich bringe sie heute Abend")
  M.Click(L("V2_CHAT_SEND"))
  sim:Run(1)
  Look("auftrag")
  M.Click(L("V2_CHANGE"))
  Amount(99)
  M.Click(L("V2_SAVE"))
  check("amount limited to what is free", D.Job("m").items[1].mine == 8, D.Job("m").items[1].mine)
  WL.ApplyAction(ws, { op = "confirm_pledge", id = "m", memberKey = "Anna-Realm", pledged = 8, itemId = 100 }, "Mira Schlammzahn-Realm", nil, now)
  GR:SendMessage("WORKSHOP_CHANGED")
  sim:Run(1)
  Amount(3)
  M.Click(L("V2_SENT_MAIL"))
  M.Click(L("V2_SENT_MAIL"))
  check("part delivered", D.Job("m").items[1].toSend == 5 and M.Has(F("V2_ON_THE_WAY", 3)))
  M.Click("Dichte Wetzsteine")
  check("other item", M.Has(L("V2_HOW_MUCH")))
  ws.entries.m = nil
  GR:SendMessage("WORKSHOP_CHANGED")
  sim:Run(1)
  check("order vanished", M.Has(L("V2_JOB_GONE")))
  Look("auftrag-weg")
  W:Show("workshop", { view = "job", id = "s", from = "start" })
  M.Click(L("V2_JOIN"))
  check("joined, waits", M.Has(F("V2_PENDING", "Grimm Flossenbiss")))
  sim:Run(6)
  M.Click(L("V2_WITHDRAW"))
  check("left again", M.Has(L("V2_JOIN_HINT")))
  M.Click(L("V2_SETUP_BACK"))
  check("back to overview", W:Current() == "start")

  -- creator confirms, closes, deletes; the leader sees more
  Order("own", "Anna-Realm", { { itemId = 100, targetQty = 20 } }, { title = "Große Manatränke" })
  WL.ApplyAction(ws, { op = "confirm_pledge", id = "own", memberKey = "Nessa Kiemenklau-Realm", pledged = 12, itemId = 100 }, "Anna-Realm", nil, now)
  WL.ApplyAction(ws, { op = "ship", entryId = "own", shippedQty = 7, itemId = 100, method = "mail" }, "Nessa Kiemenklau-Realm", nil, now)
  W:Show("workshop", { view = "job", id = "own" })
  check("no leader buttons", not M.Has(L("V2_RAID_ON")))
  Look("auftrag-bestaetigen")
  check("confirm", M.Click(F("V2_CONFIRM_ARRIVED", 7)) and D.Job("own").items[1].done == 7)
  c.world.leader = true
  GR.GuildRoster.Refresh()
  GR:SendMessage("WORKSHOP_CHANGED")
  sim:Run(1)
  check("leader marks raid", M.Click(L("V2_RAID_ON")) and D.Job("own").raid)
  Look("auftrag-leitung")
  M.Click(L("V2_JOB_DELETE"))
  check("asks before deleting", M.Has(L("V2_DELETE_TITLE")) and D.Job("own") ~= nil)
  Look("loeschen")
  M.Click(L("V2_RATHER_NOT"))
  check("kept", D.Job("own") ~= nil)
  sim:Run(1) M.Click(L("V2_JOB_CLOSE"))
  check("closed", D.Job("own").open == false and M.Has(L("V2_JOB_CLOSED")))
  M.Click(L("V2_SETUP_BACK"))
  M.Click(L("V2_JOBS_DONE"))
  check("under done", M.Has("Große Manatränke") and not M.Has(F("V2_JOB_GIVE", 20)))
  M.Click(L("V2_JOBS_OPEN"))
  W:Show("workshop", { view = "new" })
  check("leader kinds", M.Click(L("V2_KIND_RAID")))
  Look("neu-raid")
  M.Click(L("V2_KIND_STANDING"))
  Look("neu-dauer")

  -- search
  Order("find", "Mira Schlammzahn-Realm", { { itemId = 100, targetQty = 20 } })
  W:Show("workshop", { view = "orders" })
  Tip("order card", F("V2_JOB_FOR", "Mira Schlammzahn"), "item:100")
  local _, leave = M.Hover(F("V2_JOB_FOR", "Mira Schlammzahn"))
  W:Changed()
  check("tooltip survives a refresh", M.Tooltip.shows == "item:100", M.Tooltip.shows)
  leave()
  W:Show("guild")
  local box = Box(L("V2_SEARCH_HINT"))
  box:SetText("m")
  check("one letter: page stays", W:Current() == "guild" and box:GetText() == "m")
  box:SetText("mana")
  check("hits", W:Current() == "search" and M.Has(F("V2_FOUND_JOB", "Mira Schlammzahn")) and M.Has(F("V2_FOUND_RECIPE", D.ProfName("alch"), 2)))
  Look("suche")
  Tip("search hit", F("V2_FOUND_JOB", "Mira Schlammzahn"), "item:100")
  Tip("search recipe", F("V2_FOUND_RECIPE", D.ProfName("alch"), 2), "item:100")
  box:SetText("m")
  check("shorter again: back", W:Current() == "guild" and box:GetText() == "m")
  box:SetText("xyzxyz")
  check("nothing found", M.Has(F("V2_SEARCH_NONE", "xyzxyz")))
  Look("suche-nichts")
  box:SetText("tarka")
  M.Click("Tarka")
  check("member hit opens the profile", W:Current() == "profile" and M.Has("Tarka") and box:GetText() == "")
  check("profile without data", M.Has(L("V2_P_UNKNOWN")) and #D.MemberNews("Tarka-Realm") == 0 and not M.Has(L("V2_P_CHARS")))
  Look("profil-leer")

  -- profile with everything
  local scope, now = GR.Util.GetScopeDB(), GR.Util.WallTime()
  scope.people = { [GR.Util.CharKey("Nessa Kiemenklau-Realm")] = { role = "DPS", main = "Mira Schlammzahn-Realm", t = 1 },
    [GR.Util.CharKey("Tarka-Realm")] = { role = "", main = "Mira Schlammzahn-Realm", t = 1 },
    [GR.Util.CharKey("Mira Schlammzahn-Realm")] = { role = "HEAL", main = "", t = 1 } }
  Knows("Mira Schlammzahn-Realm", "cook", 220, {})
  Knows("Mira Schlammzahn-Realm", "eng", 262, { 902 })
  for _, p in ipairs(cache["Mira Schlammzahn-Realm"].list) do if p.key == "eng" then p.spec = "gnome" end end
  cache["Mira Schlammzahn-Realm"].recipes.eng.rev = 2
  GR:SendMessage("PROF_RECIPES_CHANGED")
  scope.bank = GR.BankLog.Ensure({})
  c.Rights(1, 0)
  c.world.leader = false -- the guild leader sees every tab
  local stack = { t = now - 7200, tab = 1, kind = "deposit", who = "Mira Schlammzahn", item = 200, name = "", count = 20 }
  GR.BankLog.Merge(scope.bank, { stack, stack })
  GR.BankLog.Add(scope.bank, { t = now - 9000, tab = 1, kind = "withdraw", who = "Mira Schlammzahn", item = 101, name = "", count = 5 })
  GR.BankLog.Add(scope.bank, { t = now - 9000, tab = 2, kind = "withdraw", who = "Mira Schlammzahn", item = 102, name = "", count = 7 })
  GR.BankLog.Add(scope.bank, { t = now - 90000, kind = "depositMoney", who = "Mira Schlammzahn", money = 250000 })
  local feed = GR:GetModule("Feed"):Store()
  GR.Feed.Add(feed, { kind = "death", player = "Mira Schlammzahn-Realm", zone = "Tanaris", eventId = "p1", at = now - 600 }, now)
  GR.Feed.Add(feed, { kind = "lvl", player = "Mira Schlammzahn-Realm", level = 60, at = now - 86400 }, now)
  W:Show("profile", { name = "Mira Schlammzahn-Realm", from = "deaths" })
  local news = D.MemberNews("Mira Schlammzahn-Realm")
  check("news: death first, stacks joined, hidden tab left out", #news == 5 and news[1].symbol == "Tod"
    and news[2].text == F("V2_P_IN", 40, "Traumblatt"), (function() local t = {} for _, n in ipairs(news) do t[#t + 1] = n.text end return table.concat(t, " | ") end)())
  check("profile facts", M.Has("Mira Schlammzahn") and M.Has("Rang") and M.Has(F("V2_P_HERE", "Orgrimmar")) and M.Has("262, " .. L("V2_SPEC_GNOME")))
  check("characters, main first", #D.Characters("Tarka-Realm") == 3 and D.Characters("Tarka-Realm")[1].isMain and M.Has(L("V2_P_CHARS")))
  check("leader sees hidden tabs too", (function() c.world.leader = true local n = #D.MemberNews("Mira Schlammzahn-Realm") c.world.leader = false return n end)() == 6)
  check("nobody else: no characters", #D.Characters("Anna-Realm") == 0)
  check("orders", M.Has(L("V2_P_JOBS")) and #D.MemberJobs("Mira Schlammzahn-Realm") > 0)
  local own, all = D.MemberRecipes("Mira Schlammzahn-Realm")
  check("recipes", all == 3 and #own == 3 and M.Has(F("V2_P_RECIPES", 3)) and M.Has("Feuerschutztränke"), all)
  check("menu still marks the guild", W:Nav("guild") ~= nil)
  Look("profil")
  for _, o in ipairs(M.all) do if o.pic and M.Visible(o) and o.name:GetText() == D.ProfName("alch") then o._scripts.OnClick(o) break end end
  check("only alchemy", M.Has(F("V2_P_RECIPES", 3)))
  Look("profil-beruf")
  Box(L("V2_P_FIND")):SetText("xyz")
  check("no recipe hit", M.Has(L("V2_P_NO_HIT")))
  Box(L("V2_P_FIND")):SetText("feuer")
  check("recipe found", M.Has("Feuerschutztränke") and not M.Has("Fläschchen der Titanen"))
  for _, o in ipairs(M.all) do if o.sub and o.name and M.Visible(o) and o.name:GetText() == "Nessa Kiemenklau" then o._scripts.OnClick(o) break end end
  check("other character", W:Current() == "profile" and M.Has(F("V2_P_RECIPES", 1)), table.concat(M.Texts(), " | "))
  M.Click(L("V2_SETUP_BACK"))
  check("back to where it came from", W:Current() == "deaths", W:Current())
  W:Show("profile", { name = "Anna-Realm", from = "guild" })
  check("own profile: role instead of whisper", M.Has(L("V2_MY_ROLE_EDIT")) and not M.Has(L("V2_WHISPER")))
  W:Show("profile", { name = "Niemand-Realm" })
  check("not in the guild", M.Has(L("V2_P_GONE")) and not M.Has(L("V2_MY_ROLE_EDIT")))
  W:Show("guild")
  for _, o in ipairs(M.all) do if o.member and M.Visible(o) and o.member.display == "Brakka Tiefschlund" then o._scripts.OnClick(o) break end end
  check("member cannot edit others", not M.Has(L("V2_P_EDIT")))
  c.env.C_GuildInfo = { IsGuildOfficer = function() return true end }
  W:Show("profile", { name = "Brakka Tiefschlund-Realm" })
  check("officer edits", M.Click(L("V2_P_EDIT")) and W:Current() == "setup" and M.Has(F("V2_FOR_Q_2", "Brakka Tiefschlund")))
  M.Click(L("V2_ROLE_DPS"))
  for _, o in ipairs(M.all) do if o.role == "TANK" and o.label and M.Visible(o) then o._scripts.OnClick(o) end end
  Look("profil-rolle")
  M.Click(L("V2_SETUP_NEXT"))
  M.Click(L("V2_FOR_TWINK"))
  check("neither the person nor a twink offered as main", (function()
    for _, t in ipairs(M.Texts()) do if t == "Brakka Tiefschlund" or t == "Tarka" then return false end end
    return M.Has("Mira Schlammzahn") and M.Has(L("V2_FOR_TITLE"))
  end)())
  M.Click("Mira Schlammzahn")
  Look("profil-main")
  M.Click(L("V2_SETUP_DONE"))
  local brakka = D.Member("Brakka Tiefschlund-Realm")
  check("entered for somebody else", W:Current() == "profile" and brakka.role == "DPS" and brakka.role2 == "TANK" and brakka.main == "Mira Schlammzahn")
  check("shown with the officer's name", M.Has(F("V2_P_BY", "Anna")) and not GR:GetModule("People"):Store()[GR.Util.CharKey("Brakka Tiefschlund-Realm")])
  Look("profil-offizier")
  local tanks = D.Members({ role = "TANK" })
  check("filter finds the second role", #tanks == 1 and tanks[1].name == "Brakka Tiefschlund-Realm", #tanks)
  W:Show("guild")
  Look("gilde-zweitrolle")
  W:Show("profile", { name = "Mira Schlammzahn-Realm" })
  M.Click(L("V2_P_EDIT"))
  check("own role is not asked", M.Has(F("V2_FOR_Q_3", "Mira Schlammzahn")) and not M.Has(L("V2_SETUP_NEXT")))
  scope.people[GR.Util.CharKey("Mira Schlammzahn-Realm")].said = true
  W:Show("profile", { name = "Mira Schlammzahn-Realm" })
  check("everything entered personally: nothing to edit", not M.Has(L("V2_P_EDIT")) and M.Has(L("V2_P_OWN")))
  c.env.C_GuildInfo, scope.peopleSet = nil, nil
  W:Show("profile", { name = "Brakka Tiefschlund-Realm" })
  check("guild list opens the profile", W:Current() == "profile" and M.Has("Brakka Tiefschlund"))
  c.Rights()
  scope.bank, scope.people, c.world.leader = nil, nil, true
  box:SetText("manatr")
  M.Click(F("V2_FOUND_RECIPE", D.ProfName("alch"), 2))
  check("recipe hit", W:Current() == "workshop" and M.Has(L("V2_RECIPE_ORDER")))
  box:SetText("manatr")
  M.Click(F("V2_FOUND_JOB", "Mira Schlammzahn"))
  check("order hit", M.Has(L("V2_HELPERS_TITLE")))
  box:SetText("mana")
  W:Hide()
  W:Toggle()
  check("opens fresh after a search", W:Current() == "start" and box:GetText() == "")
end

-- wanted
for _, locale in ipairs({ "deDE", "enUS" }) do
  local sim = Sim.New(13)
  local c = Client(sim, { unpack(MEMBERS) }, locale)
  local W, M, GR, D = c.Window, c.M, c.GR, c.GR.Data
  local L = GR.Util.L
  local function F(key, ...) return string.format(L(key), ...) end
  local function Look(name) NoRawKeys(c, locale .. " " .. name) Picture(c, locale .. "-" .. name) end
  GR.db.setup = { done = true }
  W:Show("wanted")
  check("nobody wanted", M.Has(L("V2_WANTED_NONE")) and not M.Has(L("V2_POSTER_MAP")))
  Look("wanted-leer")

  local Wanted, WL = GR:GetModule("Wanted"), GR.WantedLogic
  local now = Wanted:Now()
  local function Kill(killer, class, ...)
    for _, v in ipairs({ ... }) do
      WL.MergeOrigin(Wanted:State(), Wanted.cfg, killer, v[1], { n = v[2], seq = 1, t = now - v[3], zone = v[4] }, now)
    end
    Wanted:State().wanted[killer].classFile = class
  end
  Kill("Edwin Falkenhand-Realm", "ROGUE", { "Mira Schlammzahn-Realm", 5, 7200, "Brennende Steppe" }, { "Grimm Flossenbiss-Realm", 4, 90000, "Tanaris" },
    { "Anna-Realm", 2, 95000, "Tanaris" }, { "Tarka-Realm", 1, 99000, "Tanaris" }, { "Орло-Realm", 1, 99500, "Tanaris" })
  Kill("Lyra Sternenlaub-Realm", "HUNTER", { "Mira Schlammzahn-Realm", 5, 4000, "Winterquell" })
  Kill("Borin Erzbart-Realm", "WARRIOR", { "Anna-Realm", 3, 300000, "Un'Goro-Krater" })
  Kill("Pim Zahnrad-Realm", nil, { "Anna-Realm", 1, 400, "" })
  Kill("Maximilianus Donnerfaustschild-Realm", "WARRIOR", { "Brakka Tiefschlund-Realm", 8, 86400 * 90, "Die Verlassenen Sümpfe des Elends" })
  Wanted:ApplySighting("Edwin Falkenhand-Realm", "Der Bau der Totenwaldfelle", "Mira Schlammzahn-Realm", now - 360, 36, 0.3, 0.6)
  Wanted:ApplySighting("Lyra Sternenlaub-Realm", "Winterquell", "Grimm Flossenbiss-Realm", now - 20)
  sim:Run(3)
  check("list fills by itself", M.Has("Edwin Falkenhand") and M.Has("Pim Zahnrad"))
  check("most dangerous is on the poster", M.Has(L("WANTED_RANK_SCOURGE") .. ", " .. F("V2_KILLS", 13)))
  check("place and age on lines of their own", M.Has("Der Bau der Totenwaldfelle") and M.Has(L("V2_POSTER_SEEN") .. " " .. F("V2_AGO_MIN", 6)))
  check("more victims", M.Has(F("V2_POSTER_MORE", 2)))
  Look("wanted")
  M.Click("Pim Zahnrad")
  check("unknown class and place", M.Has(L("V2_CLASS_UNKNOWN")) and M.Has(L("V2_MAP_UNSEEN")) and not M.Click(L("V2_POSTER_MAP")))
  Look("wanted-unbekannt")

  W:Show("deaths")
  check("nobody died", M.Has(L("V2_DEATHS_EMPTY")))
  local function Dies(id, name, data) data.eventId = id GR:SendMessage("DEATH_UPDATE", name, data) sim:Run(600) end
  GR.Feed.Add(GR:GetModule("Feed"):Store(), { kind = "death", player = "Tarka-Realm", zone = "Brachland", eventId = "d0", at = now }, now)
  Dies("d1", "Nessa Kiemenklau-Realm", { cause = "env", spellKind = "ENV_FALL", zone = "Feralas", mapId = 69 })
  Dies("d2", "Mira Schlammzahn-Realm", { cause = "player", killer = "Lyra Sternenlaub-Realm", spellKind = "MELEE", zone = "Winterquell", mapId = 83 })
  Dies("d3", "Grimm Flossenbiss-Realm", { cause = "mob", killer = "Teufelssaurier", spellKind = "MELEE", zone = "Un'Goro-Krater", mapId = 78 })
  W:Show("deaths", { id = "d2" })
  local all = D.Deaths()
  check("newest death first", #all == 4 and all[1].id == "d3" and all[4].id == "d0", #all)
  check("killer leads to Wanted only if wanted", all[2].wanted == "Lyra Sternenlaub-Realm" and not all[1].wanted and not all[3].wanted)
  check("saved without a cause", all[4].how == L("DEATH_TOAST_UNKNOWN") and all[4].mapId == nil)
  check("who, how and where", M.Has("Mira Schlammzahn") and M.Has(all[2].how) and M.Has("Winterquell") and all[2].how:find("Lyra") ~= nil)
  Look("tode")
  M.Click(L("V2_OPT_TAB_MAP"))
  check("map opens", c.world.map == 78, c.world.map)
  for _, goal in ipairs({ { { kind = "lvl", player = "Mira Schlammzahn-Realm" }, "profile" }, { { kind = "death", eventId = "d1" }, "deaths" },
    { { kind = "sight", player = "Lyra Sternenlaub-Realm" }, "wanted" }, { { kind = "gold" }, "bank" }, { { kind = "job", id = "weg" }, "workshop" } }) do
    W:Show(D.NewsGoal(goal[1]))
    check("news leads to " .. goal[2], W:Current() == goal[2])
  end
  W:Show("start")
  for _, t in ipairs(M.Texts()) do if t:find("Nessa Kiemenklau", 1, true) then M.Click(t) break end end
  check("news on the overview can be clicked", W:Current() == "deaths", W:Current())
  W:Show("wanted")
  M.Click("Pim Zahnrad")
  M.Click(L("V2_SORT_SEEN"))
  M.Click("Maximilianus Donnerfaustschild")
  Look("wanted-lang")
  M.Click("Edwin Falkenhand")
  check("map opens, window closes", M.Click(L("V2_POSTER_MAP")) and c.world.map == 36 and not W:IsShown())

  W:Show("wanted")
  local find
  for _, o in ipairs(M.all) do if o._kind == "EditBox" and M.Visible(o) and o._w == 176 then find = o end end
  find:SetText("lyra")
  check("search", M.Has(L("WANTED_RANK_BOUNTY") .. ", " .. F("V2_KILLS", 5)) and not M.Has("Edwin Falkenhand"))
  find:SetText("zzz")
  check("search without hit", M.Has(L("V2_WANTED_NO_HIT")) and not M.Has(L("V2_POSTER_MAP")))
  Look("wanted-nichts")
  W:Show("wanted", { name = "Borin Erzbart-Realm" })
  check("opened for one player", find:GetText() == "" and M.Has(L("WANTED_RANK_HUNTED") .. ", " .. F("V2_KILLS", 3)))

  for i = 1, 995 do Kill("Gegner" .. i .. " Viele-Realm", "ROGUE", { "Anna-Realm", 1, 500000 + i, "Tanaris" }) end
  local t0 = os.clock()
  W:Show("wanted", { name = "Gegner995 Viele-Realm" })
  check("thousand entries, last one in view", M.Has("Gegner995 Viele"))
  check("fast with a thousand", os.clock() - t0 < 0.5, os.clock() - t0)
end

-- workshop without a guild
do
  local sim = Sim.New(12)
  local c = Client(sim, {})
  c.env.IsInGuild = function() return false end
  c.GR.Util.GuildScopeKey = function() return nil end
  c.GR.Util.GetScopeDB = function() return nil end
  c.GR.db.privacy.shareWorkshop = true
  for _, view in ipairs({ "orders", "recipes", "new", "job" }) do
    c.Window:Show("workshop", { view = view, id = "x" })
    NoRawKeys(c, "no guild " .. view)
  end
  c.Window:Show("wanted")
  check("no guild: wanted", c.M.Has(c.GR.Util.L("V2_NO_GUILD")))
  c.Window:Show("search", "mana")
  check("no guild: search", c.M.Has("mana"))
end

-- settings: every row in both languages, what a click stores, sizes, minimap button
for _, locale in ipairs({ "deDE", "enUS" }) do
  local sim = Sim.New(21)
  local c = Client(sim, { unpack(MEMBERS) }, locale)
  local W, M, GR = c.Window, c.M, c.GR
  local L, db = GR.Util.L, GR.db
  db.setup = { done = true }
  db.levelUp = { showToasts = true, duration = 9, point = { "TOP", "UIParent", "TOP", 0, -100 }, scale = 1.2 }
  local sent = {}
  for _, m in ipairs({ "SHARE_POS_CHANGED", "PRIVACY_CHANGED", "MAP_SETTINGS_CHANGED" }) do
    GR:RegisterMessage(m, function() sent[m] = (sent[m] or 0) + 1 end)
  end
  sim:Run(4)
  W:Show("options")
  local heard = {}
  c.env.PlaySound = function(kit, channel) heard[#heard + 1] = { kit, channel } return true end
  check("profile comes first", M.Has(L("V2_OPT_SHARE")))
  for _, tab in ipairs({ "me", "toasts", "map", "window" }) do
    M.Click(L("V2_OPT_TAB_" .. tab:upper()))
    NoRawKeys(c, locale .. " options " .. tab)
    Picture(c, locale .. "-einstellungen-" .. tab)
    if tab == "window" and PICTURES then
      c.env.PlaySoundFile, c.env.StopSound = function() return true, 1 end, function() end
      GR.Song.Toggle()
      sim:Run(75)
      GR.Options.song:Draw()
      Picture(c, locale .. "-einstellungen-lied")
      GR.Song.Stop()
    end
  end
  local frames = #M.all
  for _, tab in ipairs({ "me", "toasts", "map", "window" }) do GR.Options.Tab(tab) end
  check("areas are built once", #M.all == frames)
  local link
  for _, o in ipairs(M.all) do if o._kind == "EditBox" and M.Visible(o) and o:GetText():find("discord", 1, true) then link = o end end
  link:SetText("x")
  check("link cannot be changed", link:GetText() == GR.DISCORD_INVITE)

  -- tiles are addressed by their title
  local function Tile(key)
    for _, o in ipairs(M.all) do
      local title = rawget(o, "title")
      if title and o._kind == "Frame" and M.Visible(o) and type(title) == "table" and title._text == L(key) then return o end
    end
  end
  local function Flip(key) local sw = Tile(key).switch sw._scripts.OnClick(sw) end
  local function Choose(key, text)
    local drop = Tile(key).drop
    drop._scripts.OnClick(drop)
    for _, b in ipairs(drop.rows) do
      if b:IsShown() and b.label:GetText() == text then b._scripts.OnClick(b) return true end
    end
  end

  GR.Options.Tab("me")
  Flip("V2_SHARE_POS")
  check("position off, told once", db.privacy.sharePosition == false and sent.SHARE_POS_CHANGED == 1)
  check("hiding needs the position", not M.Click(L("V2_OPT_HIDE_INST")))
  Flip("V2_SHARE_POS")
  M.Click(L("V2_OPT_HIDE_INST"))
  check("hide in dungeons", db.privacy.suppressInInstance == true and sent.PRIVACY_CHANGED == 1)
  M.Click(L("V2_OPT_HIDE_FIGHT"))
  check("show in combat", db.privacy.suppressInCombat == false and sent.PRIVACY_CHANGED == 2)

  GR.Options.Tab("toasts")
  local toast = function() return M.names.AngryMurlocsToast end
  Flip("V2_OPT_T_LVL")
  check("level-up notifications off", db.levelUp.showToasts == false and GR.Options.kinds.lvl.test._disabled)
  Flip("V2_OPT_T_LVL")
  M.Click(L("V2_OPT_LVL_TENS"))
  check("only round levels", db.levelUp.tens == true)
  check("sound chosen", Choose("V2_OPT_T_JOB", L("OPT_SOUND_ID_tell")) and db.sounds.job.enabled and db.sounds.job.id == "tell" and heard[#heard][1] == 3081)
  local test = GR.Options.kinds.job.test
  local n = #heard
  test._scripts.OnClick(test)
  check("test shows and plays", toast():IsShown() and #heard == n + 1 and heard[#heard][1] == 3081)
  toast()._scripts.OnClick(toast(), "LeftButton")
  check("a test leads nowhere", W:Current() == "options" and not toast():IsShown())
  check("sound off", Choose("V2_OPT_T_JOB", L("V2_OPT_SILENT")) and not db.sounds.job.enabled and db.sounds.job.id == "tell")
  n = #heard
  test._scripts.OnClick(test)
  sim:Run(3)
  check("test without sound", toast():IsShown() and #heard == n)
  sim:Run(2)
  check("a test is short", not toast():IsShown())
  check("channel", Choose("V2_OPT_CHANNEL", L("V2_OPT_CHANNEL_SFX")) and db.soundChannel == "SFX" and heard[#heard][2] == "SFX")
  local length = Tile("V2_OPT_LENGTH").slider
  check("old duration kept", db.toast.duration == 9 and length.word:GetText() == string.format(L("V2_OPT_SECONDS"), 9))
  check("old place kept", math.abs(db.toast.point[5] + 150) < 1e-6, db.toast.point[5])
  check("old settings untouched", db.levelUp.point[5] == -100 and db.levelUp.scale == 1.2)
  length:SetValue(15)
  check("duration", db.toast.duration == 15)
  length._scripts.OnMouseWheel(length, -1)
  check("mouse wheel", db.toast.duration == 14 and length:GetValue() == 14)
  local size = Tile("V2_OPT_SIZE").slider
  size:SetValue(125)
  check("notification size, seen at once", db.toast.scale == 125 and toast():IsShown() and math.abs(toast()._scale - 1) < 1e-9)
  check("notification stays in place", math.abs(db.toast.point[5] + 120) < 1e-6, db.toast.point[5])
  size:SetValue(160)
  size._scripts.OnMouseWheel(size, 1)
  check("size ends", db.toast.scale == 160)
  size:SetValue(100)
  Flip("V2_OPT_QUIET")
  check("quiet", db.toast.quiet == true)
  Flip("V2_OPT_QUIET")
  Picture(c, locale .. "-einstellungen-toasts2")

  GR.Options.Tab("map")
  local before = sent.MAP_SETTINGS_CHANGED or 0
  check("pin style", M.Click(L("V2_OPT_STYLE_rings")) and db.map.pinStyle == "rings")
  local pin = Tile("V2_OPT_PIN_SIZE").slider
  pin:SetValue(37)
  check("pin size to the pixel", db.map.pinSize == 37 and sent.MAP_SETTINGS_CHANGED == before + 2)
  Picture(c, locale .. "-einstellungen-ringe")
  for _, style in ipairs({ "body", "heads" }) do M.Click(L("V2_OPT_STYLE_" .. style)) end
  Flip("V2_OPT_SIGHTS")
  check("wanted players off the map", db.map.showSightPins == false)

  GR.Options.Tab("window")
  W:SetPercent(100)
  db.window.point = { "CENTER", "UIParent", "CENTER", 120, 60 }
  check("window size", M.Click(string.format(L("V2_OPT_PERCENT"), 120)) and math.abs(M.names.AngryMurlocsWindow._scale - 0.96) < 1e-9)
  check("window stays in place", db.window.point[4] == 100 and db.window.point[5] == 50)
  GR.Options.Tab("toasts")
  local drop = GR.Options.kinds.death.drop
  drop._scripts.OnClick(drop)
  Picture(c, locale .. "-einstellungen-auswahl")
  GR:SendMessage("GUILD_UPDATE")
  sim:Run(1)
  check("open choice survives a redraw", drop.menu:IsShown())
  GR.Options.Tab("window")

  -- what is new: from the settings, and as a hint on the overview
  local newest, D = GR.WhatsNew[1].version, GR.Data
  db.newsSeen = nil
  W:Show("start")
  Picture(c, locale .. "-start-neu")
  check("hint after an update", M.Has(string.format(L("V2_WN_HINT"), newest)))
  for _, o in ipairs(M.all) do if o.tip == L("V2_WN_HIDE") and M.Visible(o) then o._scripts.OnClick(o) break end end
  sim:Run(1)
  check("hint can be closed", not M.Has(string.format(L("V2_WN_HINT"), newest)) and db.newsSeen == newest)
  db.newsSeen = "1.0.8"
  W:Show("start")
  M.Click("|cffffffff" .. string.format(L("V2_WN_HINT"), newest) .. "|r")
  check("hint opens the page", W:Current() == "news")
  M.Click(L("V2_SETUP_BACK"))
  check("back to the overview", W:Current() == "start")
  db.newsSeen = "1.0.8"
  W:Show("options")
  GR.Options.Tab("window")
  Picture(c, locale .. "-einstellungen-hilfe")
  check("settings open the page", M.Click(L("V2_WN_LOOK")) and W:Current() == "news" and M.Has(string.format(L("V2_WN_VERSION"), newest)))
  check("opened is seen", db.newsSeen == newest and D.UnseenVersion() == nil)
  NoRawKeys(c, locale .. " news")
  Picture(c, locale .. "-neu-im-addon")
  for i, e in ipairs(GR.WhatsNew[1]) do
    W:Show("news", { from = "options" })
    M.Click(e[locale == "deDE" and "de" or "en"][1])
    check("entry " .. i .. " leads to " .. e.page, W:Current() == e.page)
  end
  W:Show("news", { from = "options" })
  M.Click(L("V2_SETUP_BACK"))
  check("back to the settings", W:Current() == "options")
  table.insert(GR.WhatsNew, 1, { version = "9.9.9", quiet = true, GR.WhatsNew[1][1] })
  check("a quiet version gives no hint", D.UnseenVersion() == nil)
  db.newsSeen = "1.0.8"
  check("but an older one missed still does", D.UnseenVersion() == newest)
  db.newsSeen = newest
  table.remove(GR.WhatsNew, 1)
  GR.Options.Tab("window")

  GR.Setup.Close()
  local mini = M.names.AngryMurlocsMinimapButton
  check("minimap button", mini:IsShown())
  mini:SetSize(24, 24)
  check("button bags shrink the button, not the head", mini.icon ~= nil and mini.face:GetWidth() == 40)
  mini:SetSize(40, 40)
  mini._scripts.OnEnter(mini)
  check("minimap tooltip", M.Tooltip.lines[2] == string.format(L("V2_MINI_LINE"), L("V2_MINI_JOBS_NONE"), 6), M.Tooltip.lines[2])
  Flip("V2_OPT_MINIMAP")
  check("minimap off", not mini:IsShown() and db.minimap.hide)
  db.minimap.locked = true -- a choice of older versions
  Flip("V2_OPT_MINIMAP")
  mini._scripts.OnDragStart(mini)
  check("minimap on again, can be moved", mini:IsShown() and mini._scripts.OnUpdate ~= nil)
  mini._scripts.OnDragStop(mini)
  W:Hide()
  mini._scripts.OnClick(mini, "RightButton")
  check("right click opens settings", W:Current() == "options" and W:IsShown())
  mini._scripts.OnClick(mini, "LeftButton")
  check("left click closes", not W:IsShown())
  local scope = GR.Util.GetScopeDB()
  scope.workshop = GR.WorkshopLogic.Ensure(scope.workshop)
  scope.workshop.entries["Mira~1~1"] = { id = "Mira~1~1", status = "open", creatorKey = "Mira Schlammzahn-Realm", title = "x", createdAt = 1, assignees = {} }
  GR:SendMessage("WORKSHOP_CHANGED")
  if PICTURES then M.Dump(PICTURES .. "/" .. locale .. "-minikarte.tsv", mini) end
  check("number of unread orders", mini.badge:IsShown() and mini.count:GetText() == "1")

  -- role and main lead back here
  W:Show("options")
  GR.Options.Tab("me")
  local who = GR.Options.who
  check("role row", who.title:GetText() == L("V2_OPT_WHO_NONE"))
  M.Click(L("V2_OPT_CHANGE"))
  check("to the questions", W:Current() == "setup")
  M.Click(L("V2_ROLE_HEAL"))
  M.Click(L("V2_SETUP_NEXT"))
  M.Click(L("V2_SETUP_DONE"))
  for _, page in ipairs({ "workshop", "bank", "guild" }) do
    M.LoseTexts()
    W:Show(page)
    M.LoseTexts()
    sim:Run(2)
    check("lost texts come back on " .. page, not M.Lost(), M.Lost())
  end
  W:Show("options")
  check("back to the settings", W:Current() == "options" and who.title:GetText() == L("V2_ROLE_HEAL") .. ", " .. L("V2_IS_MAIN"))
end

-- a list showing fewer rows than it has knows when its end is in view
do
  local c = Client(Sim.New(9), MEMBERS)
  local items = {}
  for i = 1, 10 do items[i] = { i } end
  local list = c.GR.Widgets.List(c.M.UIParent, 200, 20, 6, function() end, function() end)
  list:SetVisible(4)
  list:SetItems(items)
  list:ScrollTo(10)
  check("end in view", list:AtEnd() and list.offset == 6, list.offset)
  list:ScrollTo(4)
  check("scrolled up is not the end", not list:AtEnd())
end

print(fails .. " failures")
os.exit(fails == 0 and 0 or 1)
