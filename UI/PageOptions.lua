-- Settings: four areas (profile, notifications, map, window and help), each fits without scrolling.
-- Every control adds a function to `binds` that shows the stored value; Sync() runs them all.
local GR = AngryMurlocs
local U, D, S, W = GR.Util, GR.Data, GR.Style, GR.Widgets
local C = S.Color
local Window, Toast = GR:GetModule("Window"), GR:GetModule("Toast")
local L = U.L

local WIDTH, HALF, GAP = 828, 409, 6
local Options = { tab = "me" }
GR.Options = Options

local TABS = {
  { "me", "Gilde", "V2_OPT_TAB_ME" }, { "toasts", "Glocke", "V2_OPT_TAB_TOASTS" },
  { "map", "Karte", "V2_OPT_TAB_MAP" }, { "window", "Optionen", "V2_OPT_TAB_WINDOW" },
}
local KINDS = {
  { kind = "lvl", icon = "Auf", store = "levelUp", key = "showToasts", text = "V2_OPT_T_LVL" },
  { kind = "death", icon = "Tod", store = "death", key = "showToasts", text = "V2_OPT_T_DEATH" },
  { kind = "sight", icon = "Wanted", store = "wantedUI", key = "showSightAlerts", text = "V2_OPT_T_SIGHT" },
  { kind = "job", icon = "Werkstatt", store = "toast", key = "orders", text = "V2_OPT_T_JOB" },
  { kind = "bank", icon = "Bank", store = "toast", key = "bank", text = "V2_OPT_T_BANK" },
}

local pages, tabs, binds = {}, {}, {}

local function Table(key)
  GR.db[key] = type(GR.db[key]) == "table" and GR.db[key] or {}
  return GR.db[key]
end

-- Stored yes or no; default counts while nothing is stored.
local function On(store, key, default)
  local v = Table(store)[key]
  if v == nil then return default end
  return v and true or false
end

local function Sync()
  for _, fn in ipairs(binds) do fn() end
end

local function Bind(fn) binds[#binds + 1] = fn end

-- Building blocks -------------------------------------------------------------

local function Tile(parent, x, y, width, height, text, hint, left)
  local t = CreateFrame("Frame", nil, parent)
  t:SetSize(width, height)
  t:SetPoint("TOPLEFT", x, -y)
  W.Fill(t, C.row, "Round")
  t.title = W.Text(t, "bold", 18)
  t.title:SetPoint("LEFT", left or 16, hint and 11 or 0)
  t.title:Put(text)
  if hint then
    t.hint = W.Text(t, "text", 15, C.muted)
    t.hint:SetPoint("LEFT", left or 16, -12)
    t.hint:Put(hint)
  end
  return t
end

local function Toggle(tile, get, set)
  local sw = W.Switch(tile, 84, 44, "", "", "", "")
  sw:SetPoint("RIGHT", -4, 0)
  sw:SetScript("OnClick", function(self)
    self:Set(not self.on)
    set(self.on)
    Sync()
  end)
  Bind(function() sw:Set(get()) end)
  tile.switch = sw
  return sw
end

local function Chips(tile, choices, right, pick, choose)
  local box = CreateFrame("Frame", nil, tile)
  local set = W.Choices(box, choices, function(value)
    choose(value)
    Sync()
  end)
  box:SetSize(set.width, 44)
  box:SetPoint("RIGHT", -right, 0)
  Bind(function() set:Select(pick()) end)
  return set
end

local function Regler(tile, width, min, max, unit, get, set)
  local r = W.Slider(tile, width, min, max, function(v) return string.format(unit, v) end, set)
  r:SetPoint("RIGHT", -76, 0)
  Bind(function() r:Set(get()) end)
  tile.slider = r
  return r
end

local function Title(parent, y, key)
  local t = W.Text(parent, "bold", 22)
  t:SetPoint("TOPLEFT", 0, -y)
  t:Put(L(key))
end

-- Profile ---------------------------------------------------------------------

local ROLE_ICON = { TANK = "Tank", HEAL = "Heiler", DPS = "Schaden" }

local function Who()
  local mine = GR:GetModule("People"):Mine()
  local parts = {}
  parts[1] = D.RoleText(mine)
  if mine.main ~= "" then
    parts[#parts + 1] = string.format(L("V2_OPT_IS_TWINK"), U.DisplayCharName(mine.main))
  elseif #parts > 0 then
    parts[#parts + 1] = L("V2_IS_MAIN")
  end
  return #parts > 0 and table.concat(parts, ", ") or L("V2_OPT_WHO_NONE"), ROLE_ICON[mine.role] or "Gilde"
end

local function BuildMe(f)
  local who = Tile(f, 0, 0, WIDTH, 84, "", L("V2_OPT_WHO_HINT"), 88)
  local box = CreateFrame("Frame", nil, who)
  box:SetSize(56, 56)
  box:SetPoint("LEFT", 16, 0)
  W.Fill(box, C.blood, "Round")
  local icon = W.Icon(box, "Gilde", 42)
  icon:SetPoint("CENTER")
  local change = W.Button(who, 130, 44)
  change:SetPoint("RIGHT", -16, 0)
  change.label:Put(L("V2_OPT_CHANGE"))
  change:SetScript("OnClick", function() GR.Setup.Edit("options") end)
  who.title:SetWidth(560)
  Bind(function()
    local text, name = Who()
    who.title:Put(text)
    W.SetIcon(icon, name)
  end)
  Options.who = who

  Title(f, 106, "V2_OPT_SHARE")
  local function Share(tile, s)
    Toggle(tile, function() return On("privacy", s[1], true) end, function(on)
      Table("privacy")[s[1]] = on
      GR:SendMessage(s[3])
    end)
  end
  local share = GR.Setup.SHARE
  local pos = Tile(f, 0, 142, WIDTH, 146, L(share[1][2]), L(share[1][2] .. "_HINT"))
  pos.title:SetPoint("LEFT", 16, 49)
  pos.hint:SetPoint("LEFT", 16, 26)
  Share(pos, share[1])
  pos.switch:SetPoint("RIGHT", -4, 39)
  local word = W.Text(pos, "text", 16, C.muted)
  word:SetPoint("LEFT", 16, -16)
  word:SetWidth(90)
  word:Put(L("V2_OPT_HIDE"))
  local meanwhile = W.Text(pos, "text", 15, C.muted)
  meanwhile:SetPoint("LEFT", 110, -51)
  meanwhile:Put(L("V2_OPT_HIDE_HINT"))
  local x = 110
  for _, h in ipairs({ { "suppressInCombat", true, "V2_OPT_HIDE_FIGHT", 120 }, { "suppressInBg", true, "V2_OPT_HIDE_BG", 220 },
      { "suppressInInstance", false, "V2_OPT_HIDE_INST", 180 } }) do
    local b = W.Button(pos, h[4], 38)
    b:SetPoint("LEFT", x, -16)
    b.label:Put(L(h[3]))
    b:SetScript("OnClick", function()
      Table("privacy")[h[1]] = not On("privacy", h[1], h[2])
      GR:SendMessage("PRIVACY_CHANGED")
      Sync()
    end)
    Bind(function()
      b:SetLook(On("privacy", h[1], h[2]) and "picked" or "dark")
      b:SetActive(On("privacy", "sharePosition", true))
    end)
    x = x + h[4] + 8
  end
  for i = 2, #share do
    local col, row = (i - 2) % 2, math.floor((i - 2) / 2)
    local tile = Tile(f, col * (HALF + 10), 296 + row * 86, HALF, 78, L(share[i][2]), L(share[i][2] .. "_HINT"))
    tile.title:SetPoint("LEFT", 16, 20)
    tile.hint:ClearAllPoints()
    tile.hint:SetPoint("TOPLEFT", 16, -31)
    tile.hint:SetWidth(310)
    tile.hint:SetWordWrap(true)
    Share(tile, share[i])
  end
end

-- Notifications ---------------------------------------------------------------

local function Sounds()
  local out = {}
  for i, s in ipairs(GR.Sounds.List()) do out[i] = { s.id, L("OPT_SOUND_ID_" .. s.id) } end
  out[#out + 1] = { "off", L("V2_OPT_SILENT") }
  return out
end

local function Dropdown(tile, width, right, choices, pick, choose)
  local drop
  drop = W.Dropdown(tile, width, function(value)
    choose(value)
    Sync()
  end)
  drop:SetPoint("RIGHT", -right, 0)
  drop:SetChoices(choices)
  Bind(function() drop:Select(pick()) end)
  tile.drop = drop
  return drop
end

local function KindRow(f, i, k)
  local row = Tile(f, 0, (i - 1) * 66, WIDTH, 60, L(k.text), k.kind ~= "lvl" and L(k.text .. "_HINT") or nil, 72)
  local box = CreateFrame("Frame", nil, row)
  box:SetSize(42, 42)
  box:SetPoint("LEFT", 12, 0)
  W.Fill(box, Toast:Color(k.kind), "Round")
  W.Icon(box, k.icon, 32):SetPoint("CENTER")
  Toggle(row, function() return On(k.store, k.key, true) end, function(on) Table(k.store)[k.key] = on end)
  local test = W.Button(row, 44, 44, "green")
  test:SetPoint("RIGHT", -92, 0)
  test.icon = W.Icon(test, "Play", 20, C.onGreen)
  test.icon:SetPoint("CENTER")
  test.tip = L("V2_OPT_TEST")
  test:SetScript("OnClick", function() Toast:Test(k.kind) end)
  row.test = test
  local drop = Dropdown(row, 214, 144, Sounds(), function()
    local cfg = GR.Sounds.Get(k.kind)
    return cfg.enabled and cfg.id or "off"
  end, function(id)
    GR.Sounds.SetEnabled(k.kind, id ~= "off")
    if id ~= "off" then
      GR.Sounds.SetId(k.kind, id)
      GR.Sounds.Preview(k.kind)
    end
  end)
  Bind(function()
    local on = On(k.store, k.key, true)
    drop:SetActive(on)
    test:SetActive(on)
  end)
  if k.kind == "lvl" then
    row.chips = Chips(row, { { false, L("V2_OPT_LVL_ALL"), 64 }, { true, L("V2_OPT_LVL_TENS"), 168 } }, 370,
      function() return Table("levelUp").tens == true end, function(v) Table("levelUp").tens = v end)
  end
  return row
end

local function BuildToasts(f)
  Toast:Cfg()
  local rows = CreateFrame("Frame", nil, f)
  rows:SetSize(WIDTH, #KINDS * 66 - GAP)
  rows:SetPoint("TOPLEFT")
  Options.rows, Options.kinds = rows, {}
  for i, k in ipairs(KINDS) do Options.kinds[k.kind] = KindRow(rows, i, k) end

  local top, x2 = #KINDS * 66 + 6, HALF + 10
  Regler(Tile(f, 0, top, HALF, 60, L("V2_OPT_SIZE")), 210, 60, 160, L("V2_OPT_PERCENT"),
    function() return Toast:GetPercent() end, function(v) Toast:SetPercent(v) end)
  local place = Tile(f, x2, top, HALF, 60, L("V2_OPT_PLACE"))
  for i, b in ipairs({ { "V2_OPT_RESET", function() Toast:ResetPlace() Toast:Sample(1) end }, { "V2_OPT_MOVE", function() Toast:Move() end } }) do
    local button = W.Button(place, 138, 44)
    button:SetPoint("RIGHT", -10 - (i - 1) * 146, 0)
    button.label:Put(L(b[1]))
    button:SetScript("OnClick", b[2])
  end
  Regler(Tile(f, 0, top + 66, HALF, 60, L("V2_OPT_LENGTH")), 180, 3, 20, L("V2_OPT_SECONDS"),
    function() return tonumber(Toast:Cfg().duration) or 8 end, function(v) Toast:Cfg().duration = v end)
  local channels = {}
  for i, id in ipairs(GR.Sounds.CHANNELS) do channels[i] = { id, L("V2_OPT_CHANNEL_" .. id) } end
  Dropdown(Tile(f, x2, top + 66, HALF, 60, L("V2_OPT_CHANNEL"), L("V2_OPT_CHANNEL_HINT")), 150, 10, channels,
    GR.Sounds.Channel, function(id)
      GR.Sounds.SetChannel(id)
      GR.Sounds.PlayId("murloc")
    end)
  Toggle(Tile(f, 0, top + 132, WIDTH, 60, L("V2_OPT_QUIET"), L("V2_OPT_QUIET_HINT")),
    function() return On("toast", "quiet", false) end, function(on)
      Table("toast").quiet = on
      GR.ToastQueue.OnCombatEnd() -- what waited may come now
    end)
end

-- Map -------------------------------------------------------------------------

local STYLES = { "heads", "body", "rings" }

local function MapChanged()
  GR:SendMessage("MAP_SETTINGS_CHANGED")
end

local function Style()
  local v = Table("map").pinStyle
  return (v == "body" or v == "rings") and v or "heads"
end

local function Pin(parent)
  local pin = CreateFrame("Frame", nil, parent)
  pin.glow = pin:CreateTexture(nil, "BORDER")
  pin.tex = pin:CreateTexture(nil, "ARTWORK")
  return pin
end

local function BuildMap(f)
  local Pins = GR:GetModule("MapPins")
  local area = CreateFrame("Frame", nil, f)
  area:SetSize(WIDTH, 378)
  area:SetPoint("TOPLEFT")
  Options.map = area
  local view = CreateFrame("Frame", nil, area)
  view:SetSize(WIDTH, 200)
  view:SetPoint("TOPLEFT")
  local land = view:CreateTexture(nil, "BACKGROUND")
  land:SetAllPoints()
  land:SetTexture(S.Texture("Landkarte"))
  local note = CreateFrame("Frame", nil, view)
  note:SetSize(96, 30)
  note:SetPoint("BOTTOMLEFT", 10, 10)
  W.Fill(note, C.edge, "Round")
  local word = W.Text(note, "text", 15, C.cream, "CENTER")
  word:SetPoint("CENTER")
  word:Put(L("V2_OPT_PREVIEW"))

  local members = {}
  for i, m in ipairs({ { "MAGE", 170, 74 }, { "WARRIOR", 372, 118 }, { "HUNTER", 372, 118, true }, { "SHAMAN", 700, 92 } }) do
    members[i] = Pin(view)
    members[i].class, members[i].x, members[i].y, members[i].beside = unpack(m)
  end
  local sight = view:CreateTexture(nil, "OVERLAY")
  sight:SetTexture(Pins.SIGHT_TEXTURE)
  sight:SetPoint("CENTER", view, "TOPLEFT", 548, -58)
  Bind(function()
    local scale = Window:Frame():GetScale() -- as large as on the real map
    local size = Pins.SizeNow() / scale
    for _, pin in ipairs(members) do
      pin:SetShown(On("map", "showPins", true))
      pin:ClearAllPoints()
      pin:SetPoint("CENTER", view, "TOPLEFT", pin.x + (pin.beside and size + 2 or 0), -pin.y)
      Pins.Preview(pin, Style(), pin.class, size)
    end
    sight:SetShown(On("map", "showSightPins", true))
    sight:SetSize(Pins.SIGHT_PIN_SIZE / scale, Pins.SIGHT_PIN_SIZE / scale)
  end)

  for i, style in ipairs(STYLES) do
    local b = W.Button(area, 269, 102)
    b:SetPoint("TOPLEFT", (i - 1) * 279.5, -208)
    b.label:Hide()
    local pin = Pin(b)
    pin:SetPoint("TOP", 0, -12)
    Pins.Preview(pin, style, "MAGE", 52)
    -- one text per state, like the menu
    local off, on = W.Text(b, "bold", 16, C.cream, "CENTER"), W.Text(b, "bold", 16, C.darkred, "CENTER")
    for _, text in ipairs({ off, on }) do
      text:SetPoint("BOTTOM", 0, 10)
      text:Put(L("V2_OPT_STYLE_" .. style))
    end
    b:SetScript("OnClick", function()
      Table("map").pinStyle = style
      MapChanged()
      Sync()
    end)
    Bind(function()
      local picked = Style() == style
      W.Paint(b.fill, picked and C.cream or C.field)
      off:SetShown(not picked)
      on:SetShown(picked)
    end)
  end

  Regler(Tile(area, 0, 318, WIDTH, 60, L("V2_OPT_PIN_SIZE")), 560, Pins.MIN_SIZE, Pins.MAX_SIZE, "%d", Pins.SizeNow, function(v)
    Table("map").pinSize = v
    MapChanged()
    Sync()
  end)
  for i, t in ipairs({ { "showPins", "V2_OPT_PINS" }, { "showSightPins", "V2_OPT_SIGHTS" } }) do
    Toggle(Tile(f, (i - 1) * (HALF + 10), 388, HALF, 72, L(t[2]), L(t[2] .. "_HINT")),
      function() return On("map", t[1], true) end, function(on)
        Table("map")[t[1]] = on
        MapChanged()
      end)
  end
end

-- Window and help -------------------------------------------------------------

-- Player for the guild song: button, time and bars that dance to the beat.
local function BuildSong(f, y)
  local Song = GR.Song
  local tile = Tile(f, 0, y, WIDTH, 84, L("V2_SONG_TITLE"), L("V2_SONG_HINT"), 108)
  Options.song = tile
  local head = tile:CreateTexture(nil, "ARTWORK")
  head:SetTexture(S.Texture("Head"), nil, nil, "TRILINEAR")
  head:SetPoint("CENTER", tile, "LEFT", 53, 0)
  tile.title:SetPoint("LEFT", 108, 20)
  tile.hint:SetPoint("LEFT", 108, -2)
  local track = tile:CreateTexture(nil, "ARTWORK")
  track:SetTexture("Interface\\Buttons\\WHITE8X8")
  track:SetSize(380, 6)
  track:SetPoint("LEFT", 108, -25)
  W.Paint(track, C.hover)
  local done = tile:CreateTexture(nil, "OVERLAY")
  done:SetTexture("Interface\\Buttons\\WHITE8X8")
  done:SetPoint("LEFT", track, "LEFT")
  done:SetHeight(6)
  W.Paint(done, C.green)
  local clock = W.Text(tile, "text", 15, C.muted)
  clock:SetPoint("LEFT", track, "RIGHT", 12, 0)
  tile.clock = clock
  local bars = {}
  for i = 1, 7 do
    bars[i] = tile:CreateTexture(nil, "ARTWORK")
    bars[i]:SetTexture("Interface\\Buttons\\WHITE8X8")
    bars[i]:SetPoint("BOTTOMRIGHT", -166 - (7 - i) * 9, 20)
    W.Paint(bars[i], i % 2 == 0 and C.gold or C.green)
  end
  local play = W.Button(tile, 130, 46, "green")
  play:SetPoint("RIGHT", -16, 0)
  play:SetScript("OnClick", function() Song.Toggle() tile:Draw() end)
  local shown
  function tile:Draw()
    local at = Song.Position()
    local beat = Song.Beat()
    head:SetSize(58 + 6 * beat, 73 + 7 * beat)
    done:SetShown(at ~= nil)
    done:SetWidth(math.max(1, 380 * (at or 0) / Song.LENGTH))
    for i, bar in ipairs(bars) do
      bar:SetSize(6, at and 6 + (0.35 + 0.65 * math.abs(math.sin(at * (2.1 + i * 0.37) + i))) * (14 + 24 * beat) or 6)
    end
    local text = Song.Clock(at or 0) .. " / " .. Song.Clock(Song.LENGTH)
    if text ~= shown then
      shown = text
      clock:Put(text)
    end
    if play.on ~= (at ~= nil) then
      play.on = at ~= nil
      play.label:Put(L(at and "V2_SONG_STOP" or "V2_SONG_PLAY"))
      play:SetLook(at and "dark" or "green")
    end
  end
  tile:SetScript("OnUpdate", tile.Draw)
  tile:Draw()
end

local function BuildWindow(f)
  Title(f, 0, "V2_OPT_WINDOW")
  local sizes = {}
  for i, v in ipairs({ 80, 90, 100, 110, 120 }) do sizes[i] = { v, string.format(L("V2_OPT_PERCENT"), v), 76 } end
  Chips(Tile(f, 0, 32, WIDTH, 64, L("V2_OPT_SCALE"), L("V2_OPT_SCALE_HINT")), sizes, 10, function()
    return U.Clamp(math.floor(Window:GetPercent() / 10 + 0.5) * 10, 80, 120)
  end, function(v) Window:SetPercent(v) end)
  Toggle(Tile(f, 0, 102, WIDTH, 64, L("V2_OPT_MINIMAP"), L("V2_OPT_MINIMAP_HINT")),
    function() return not Table("minimap").hide end, function(on)
      Table("minimap").hide = not on
      GR:GetModule("Minimap"):Apply()
    end)

  Title(f, 180, "V2_OPT_HELP")
  local tour = Tile(f, 0, 212, WIDTH, 102, L("V2_OPT_TOUR"), L("V2_OPT_TOUR_HINT"), 108)
  local head = tour:CreateTexture(nil, "ARTWORK")
  head:SetTexture(S.Texture("Head"), nil, nil, "TRILINEAR")
  head:SetSize(74, 93)
  head:SetPoint("LEFT", 16, 0)
  local go = W.Button(tour, 130, 46, "green")
  go:SetPoint("RIGHT", -16, 24)
  go.label:Put(L("V2_OPT_TOUR_GO"))
  go:SetScript("OnClick", function() GR.Tour.Start() end)
  local intro = W.Button(tour, 130, 40)
  intro:SetPoint("RIGHT", -16, -28)
  intro.label:Put(L("V2_OPT_INTRO"))
  intro:SetScript("OnClick", function() GR:GetModule("Intro"):Play() end)

  BuildSong(f, 320)

  local discord = Tile(f, 0, 410, WIDTH, 58, L("V2_OPT_DISCORD"), L("V2_OPT_DISCORD_HINT"))
  local link
  link = W.Input(discord, 308, "", function(text)
    if link and text ~= GR.DISCORD_INVITE then link:SetText(GR.DISCORD_INVITE) end
  end)
  link:SetPoint("RIGHT", -14, 0)
  link:SetText(GR.DISCORD_INVITE)
  link:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  link:SetScript("OnMouseUp", function(self) self:HighlightText() end)

  local news = W.Button(Tile(f, 0, 474, WIDTH, 58, L("V2_WN_TITLE"), L("V2_OPT_NEWS_HINT")), 130, 46)
  news:SetPoint("RIGHT", -16, 0)
  news.label:Put(L("V2_WN_LOOK"))
  news:SetScript("OnClick", function() Window:Show("news", { from = "options" }) end)
end

-- Page ------------------------------------------------------------------------

function Options.Tab(id)
  if not pages[id] then return end
  Options.tab = id
  for _, t in ipairs(TABS) do
    pages[t[1]]:SetShown(t[1] == id)
    tabs[t[1]]:SetLook(t[1] == id and "picked" or "dark")
    if t[1] ~= id then W.Paint(tabs[t[1]].fill, C.track) end
  end
  W.Settle()
end

local function Build(f)
  local bar = CreateFrame("Frame", nil, f)
  bar:SetSize(WIDTH, 54)
  bar:SetPoint("TOPLEFT")
  W.Fill(bar, C.track, "Round")
  local build = { me = BuildMe, toasts = BuildToasts, map = BuildMap, window = BuildWindow }
  for i, t in ipairs(TABS) do
    local b = W.Button(bar, 200, 44)
    b:SetPoint("LEFT", 5 + (i - 1) * 206, 0)
    b.icon = W.Icon(b, t[2], 28)
    b.icon:SetPoint("LEFT", 18, 0)
    b.label:ClearAllPoints()
    b.label:SetPoint("LEFT", 54, 0)
    b:SetScript("OnMouseDown", nil)
    b:SetScript("OnMouseUp", nil)
    b.label:Put(L(t[3]))
    b:SetScript("OnClick", function() Options.Tab(t[1]) end)
    tabs[t[1]] = b
    local page = CreateFrame("Frame", nil, f)
    page:SetSize(WIDTH, 534)
    page:SetPoint("TOPLEFT", 0, -68)
    pages[t[1]] = page
    build[t[1]](page)
  end
end

Window:AddPage("options", { title = "V2_NAV_OPTIONS", build = Build, refresh = function()
  Sync()
  Options.Tab(Options.tab)
end })

-- Entry in the settings of the game: one button that leads here.
local Entry = GR:NewModule("OptionsEntry")
function Entry:OnEnable()
  if self.enabled or not (Settings and Settings.RegisterCanvasLayoutCategory) then return end
  self.enabled = true
  local panel = CreateFrame("Frame")
  panel:Hide()
  local b = W.Button(panel, 280, 46, "green")
  b:SetPoint("TOPLEFT", 24, -24)
  b.label:Put(L("OPT_OPEN_WINDOW"))
  b:SetScript("OnClick", function()
    if InCombatLockdown() then return end
    if SettingsPanel and HideUIPanel then HideUIPanel(SettingsPanel) end
    Window:Show("options")
  end)
  Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(panel, "AngryMurlocs"))
end
