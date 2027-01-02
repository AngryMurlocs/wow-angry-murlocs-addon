-- Opening show of version 2: dark screen, the guild's own song from the first chorus to its end, the banner falls on
-- the first beat of the chorus (the song starts very quietly, so nobody is startled), then one novelty per bar. In the end the banner flies to its place,
-- the window opens out of it and the banner turns into the menu. Then comes the tour. Plays once per account, a few seconds after the login, never in a fight or a dungeon;
-- again with /am intro and from the settings.
local GR = AngryMurlocs
local U, S, W, T = GR.Util, GR.Style, GR.Widgets, GR.ToastQueue
local C = S.Color
local Window = GR:GetModule("Window")
local Intro = GR:NewModule("Intro")

local SONG = "Interface\\AddOns\\AngryMurlocs\\Media\\Intro.ogg"
-- Measured in Media/Intro.ogg, in seconds: chorus starts, length of a beat, end of the song.
local DROP, BEAT, OVER = 6.97, 0.4115, 150.9
local BAR = 4 * BEAT
local ASIDE, LIST = DROP + BAR, DROP + 2 * BAR -- banner moves over, first novelty
local NEWS = { { "Gilde", "GUILD" }, { "Werkstatt", "WORKSHOP" }, { "Wanted", "WANTED" }, { "Bank", "BANK" }, { "Glocke", "TOASTS" } }
local DONE = LIST + #NEWS * BAR -- the buttons
local FALL, SIZE = 0.22, 0.84 -- the banner is drawn a bit smaller than in the window
local HEAD, SIGN = { 176, 220, 330 }, { 140, 140, 610 } -- like Window.BARE
local LAND = 1 -- seconds from the click until the banner is in its place

local overlay, scene, rays, glow, flash, shade, flag, title, finale, skip, mute
local calls, rows, sparks = {}, {}, {}
local age, playing, interrupted, resume
local tour -- wanted afterwards
local leaving -- seconds since the click, nil = show still on

-- 0 before from, 1 after from + length, soft at the end
local function Ease(from, length)
  local p = U.Clamp((age - from) / length, 0, 1)
  return 1 - (1 - p) ^ 3
end

-- Texts the game has never drawn before may stay empty; whenever something new appears they are
-- written again.
local function Appear(frame, on)
  if on and not frame:IsShown() then W.Settle() end
  frame:SetShown(on)
end

-- Shoots over the goal and swings back.
local function Spring(from, length)
  local p = U.Clamp((age - from) / length, 0, 1) - 1
  return 1 + 2.7 * p ^ 3 + 1.7 * p ^ 2
end

local function Place(frame, x, y)
  frame:ClearAllPoints()
  frame:SetPoint("CENTER", scene, "CENTER", x, y)
end

local function DrawSparks(elapsed, strength)
  for _, p in ipairs(sparks) do
    p.y = p.y + p.speed * elapsed
    if p.y > 420 then p.y, p.x = -420, math.random(-760, 760) end
    p:ClearAllPoints()
    p:SetPoint("CENTER", scene, "CENTER", p.x + math.sin(age * 1.5 + p.sway) * 18, p.y)
    p:SetAlpha(strength * (0.45 + 0.4 * math.sin(age * 4 + p.sway)))
  end
end

-- Banner with its middle at x, y; k = size, t = 0 as in the show, 1 as in the window.
local function DrawFlag(x, y, k, t, beat)
  Place(flag, x, y)
  flag:SetSize(264 * k, 812 * k)
  local function On(tex, a, b, grow)
    tex:SetSize((a[1] + (b[1] - a[1]) * t) * k * grow, (a[2] + (b[2] - a[2]) * t) * k * grow)
    tex:SetPoint("CENTER", flag, "TOP", 0, -(a[3] + (b[3] - a[3]) * t) * k)
  end
  On(flag.head, HEAD, Window.BARE.head, 1 + 0.08 * beat)
  On(flag.sign, SIGN, Window.BARE.sign, 1)
  On(flag.name, { 194, 73, 90.5 }, { 194, 73, 90.5 }, 1)
end

-- Middle and size of the banner in the window, seen from the scene.
local function Goal()
  local banner = Window:Banner()
  local k = banner:GetEffectiveScale() / scene:GetEffectiveScale()
  local sx, sy = (scene:GetLeft() + scene:GetRight()) / 2, (scene:GetTop() + scene:GetBottom()) / 2
  return (banner:GetLeft() + banner:GetRight()) / 2 * k - sx, (banner:GetTop() + banner:GetBottom()) / 2 * k - sy, k
end

local function DrawLeaving(beat)
  local away = 1 - U.Clamp(leaving / 0.35, 0, 1)
  for i, part in ipairs({ title, finale, rows[1], rows[2], rows[3], rows[4], rows[5] }) do
    part:SetAlpha(away)
    part.x = part.x or select(4, part:GetPoint())
    part:SetPoint("CENTER", scene, "CENTER", part.x + 260 * (1 - away) ^ 2 + i, select(5, part:GetPoint()))
  end
  for _, part in ipairs({ rays, glow }) do part:SetAlpha(0.4 * away) end
  for _, p in ipairs(sparks) do p:SetAlpha(0.5 * away) end
  shade:SetAlpha(0.94 * (1 - U.Clamp((leaving - 0.25) / 0.6, 0, 1)))
  local p = U.Clamp(leaving / (LAND * 0.75), 0, 1)
  p = p * p * (3 - 2 * p)
  local x, y, k = Goal()
  DrawFlag(-345 + (x + 345) * p, y * p, SIZE + (k - SIZE) * p, p, beat * away)
  Window:Unfold(U.Clamp((leaving - 0.35) / (LAND - 0.4), 0, 0.999))
  skip:Hide()
  mute:Hide()
  if leaving >= LAND then overlay:Hide() end
end

local function Draw(elapsed)
  local hit, silent = age >= DROP, age >= OVER
  local beat = hit and not silent and 1 - (age - DROP) % BEAT / BEAT or 0 -- 1 on the beat, then down to 0
  if leaving then return DrawLeaving(beat) end
  shade:SetAlpha(0.94 * U.Clamp(age / 2.5, 0, 1))

  -- before the chorus: the murloc comes out of the dark, with two calls
  local rise = Ease(1.2, 5)
  calls.head:SetShown(not hit)
  calls.head:SetAlpha(rise * 0.75)
  calls.head:SetSize(200 + 70 * rise, 250 + 88 * rise)
  Place(calls.head, 0, -60 + 90 * rise)
  local second = DROP - 4 * BEAT
  for i, from in ipairs({ 1.5, second }) do
    local last = i == 1 and second or DROP
    Appear(calls[i], age >= from and age < last)
    calls[i]:SetAlpha(math.min(Ease(from, i == 1 and 1.2 or 0.4), U.Clamp((last - age) / 0.2, 0, 1)))
  end

  -- the banner hits exactly on the beat and shakes everything
  local since = age - DROP
  local shake = hit and math.max(0, 1 - since / 0.5) * 14 or 0
  scene:ClearAllPoints()
  scene:SetPoint("CENTER", overlay, "CENTER", math.sin(age * 71) * shake, math.cos(age * 83) * shake)
  flash:SetAlpha(hit and math.max(0, 1 - since / 0.6) * 0.35 or 0)
  flag:SetShown(age >= DROP - FALL)
  local fall = U.Clamp((age - DROP + FALL) / FALL, 0, 1) ^ 2
  local aside = Ease(ASIDE, 0.7)
  local x = -345 * aside
  DrawFlag(x, 800 * (1 - fall), SIZE, 0, beat)

  glow:SetShown(hit)
  rays:SetShown(hit)
  glow:SetAlpha(0.45 + 0.3 * beat)
  rays:SetAlpha(0.28 + 0.12 * beat)
  local size = 900 + 60 * beat
  glow:SetSize(size, size)
  Place(glow, x, 20)
  Place(rays, x, 20)
  rays:SetRotation(age * 0.12)
  DrawSparks(elapsed, Ease(hit and DROP or 1, 0.5) * (hit and 1 or 0.35))

  Appear(title, age >= ASIDE)
  title:SetAlpha(Ease(ASIDE, 0.5))
  Place(title, 185 + 60 * (1 - Ease(ASIDE, 0.6)), 262)
  for i, row in ipairs(rows) do
    local from = LIST + (i - 1) * BAR
    -- there from the start, only invisible: so their texts are drawn in time
    row:SetAlpha(Ease(from, 0.25))
    if age >= from and not row.seen then
      row.seen = true
      W.Settle()
    end
    Place(row, 185 + 260 * (1 - Spring(from, 0.5)), 148 - (i - 1) * 84)
    local pop = 50 + 16 * math.max(0, 1 - (age - from) / 0.5)
    row.icon:SetSize(pop, pop)
  end
  Appear(finale, age >= DONE)
  finale:SetAlpha(Ease(DONE, 0.5))
  Place(finale, 185, -302 - 40 * (1 - Spring(DONE, 0.5)))
  skip:SetShown(age < DONE)
  mute:SetShown(playing ~= nil and age < OVER)
end

local function Silence(fade)
  if playing then StopSound(playing, fade) end
  playing = nil
end

local function Close()
  Silence(1500)
  overlay:Hide()
end

local function Go(withTour)
  if leaving then return end
  tour = withTour
  Window:Show("start")
  if not Window:IsShown() then return Close() end -- a fight
  Silence(3000)
  leaving = 0
  Window:Bare(true)
  for _, part in ipairs({ title, finale, unpack(rows) }) do part.x = nil end
  Draw(0)
end

-- Straight to the buttons, without leaving the beat.
local function Skip()
  if age < DONE then age = DONE + (age > DROP and (age - DROP) % BEAT or 0) end
  Draw(0)
end

-- Frames of the scene: what overlaps needs its own level, the game does not go by the order.
local BACK, MIDDLE, FLAG = 2, 10, 20
local function Layer(level)
  local f = CreateFrame("Frame", nil, scene)
  f:SetFrameLevel(scene:GetFrameLevel() + level)
  return f
end

local function Line(kind, size, color, y)
  local f = Layer(MIDDLE)
  f:SetSize(1200, size * 1.4)
  f:SetPoint("CENTER", 0, y)
  f.text = W.Text(f, kind, size, color, "CENTER")
  f.text:SetPoint("CENTER")
  return f
end

local function Picture(parent, name, layer, w, h)
  local tex = parent:CreateTexture(nil, layer)
  tex:SetTexture(S.Texture(name), nil, nil, "TRILINEAR")
  tex:SetSize(w, h)
  return tex
end

local function BuildFlag()
  flag = Layer(FLAG)
  Picture(flag, "Banner", "BACKGROUND", 1, 1):SetAllPoints()
  flag.name = Picture(flag, "Schriftzug", "ARTWORK", 1, 1)
  flag.head = Picture(flag, "Head", "ARTWORK", 1, 1)
  flag.sign = Picture(flag, "Horde", "ARTWORK", 1, 1)
end

local function BuildRow(i, icon, key)
  local row = Layer(MIDDLE)
  rows[i] = row
  row:SetSize(640, 74)
  W.Paint(W.Fill(row, C.ground, "Round"), C.ground, 0.92)
  local edge = row:CreateTexture(nil, "BORDER")
  edge:SetTexture("Interface\\Buttons\\WHITE8X8")
  edge:SetSize(5, 50)
  edge:SetPoint("LEFT", 8, 0)
  W.Paint(edge, C.green)
  row.icon = W.Icon(row, icon, 50)
  row.icon:SetPoint("CENTER", row, "LEFT", 54, 0)
  local name = W.Text(row, "bold", 23, C.cream)
  name:SetPoint("TOPLEFT", 96, -8)
  name:Put(U.L("V2_INTRO_T_" .. key))
  local text = W.Text(row, "text", 18, C.muted)
  text:SetPoint("TOPLEFT", 96, -40)
  text:SetWidth(530)
  text:Put(U.L("V2_INTRO_H_" .. key))
end

local function Build()
  overlay = CreateFrame("Frame", "AngryMurlocsIntro", UIParent)
  overlay:Hide()
  overlay:SetAllPoints()
  overlay:SetFrameStrata("FULLSCREEN_DIALOG")
  overlay:EnableMouse(true)
  tinsert(UISpecialFrames, "AngryMurlocsIntro") -- Escape
  shade = W.Fill(overlay, C.edge)

  scene = CreateFrame("Frame", nil, overlay)
  scene:SetSize(1365, 768)
  local back = Layer(BACK)
  back:SetAllPoints()
  glow = Picture(back, "Schein", "BACKGROUND", 900, 900)
  W.Paint(glow, C.blood)
  rays = Picture(back, "Strahlen", "BORDER", 1300, 1300)
  rays:SetBlendMode("ADD")
  W.Paint(rays, C.gold)
  for i = 1, 46 do
    local p = Picture(back, "Pill", "ARTWORK", 1, 1)
    local size = math.random(3, 8)
    p:SetSize(size, size)
    W.Paint(p, i % 3 == 0 and C.green or C.gold)
    p.x, p.y, p.speed, p.sway = math.random(-760, 760), math.random(-420, 420), math.random(30, 110), math.random() * 6
    sparks[i] = p
  end

  calls.head = Layer(MIDDLE)
  local face = Picture(calls.head, "Head", "ARTWORK", 1, 1)
  face:SetAllPoints()
  W.Paint(face, { 0.34, 0.42, 0.4 })
  calls[1], calls[2] = Line("text", 34, C.cream, -245), Line("head", 66, C.green, -250)
  calls[1].text:Put(U.L("V2_INTRO_CALL_1"))
  calls[2].text:Put(U.L("V2_INTRO_CALL_2"))

  BuildFlag()
  title = Line("head", 46, C.cream, 0)
  title:SetSize(640, 110)
  title.text:ClearAllPoints()
  title.text:SetPoint("TOP", 0, 0)
  title.text:Put(U.L("V2_INTRO_TITLE"))
  local sub = W.Text(title, "text", 23, C.gold, "CENTER")
  sub:SetPoint("TOP", 0, -64)
  sub:Put(U.L("V2_INTRO_SUB"))
  for i, n in ipairs(NEWS) do BuildRow(i, n[1], n[2]) end

  finale = Layer(MIDDLE)
  finale:SetSize(640, 60)
  local go = W.Button(finale, 400, 60, "green", 24)
  go:SetPoint("LEFT")
  go.label:Put(U.L("V2_INTRO_GO"))
  go:SetScript("OnClick", function() Go(true) end)
  local later = W.Button(finale, 224, 60, "dark", 20)
  later:SetPoint("RIGHT")
  later.label:Put(U.L("V2_INTRO_PLAIN"))
  later:SetScript("OnClick", function() Go(false) end)

  skip = W.Button(overlay, 150, 42, "dark")
  skip:SetPoint("BOTTOMRIGHT", -28, 28)
  skip.label:Put(U.L("V2_SETUP_SKIP"))
  skip:SetScript("OnClick", Skip)
  mute = W.Button(overlay, 150, 42, "dark")
  mute:SetPoint("BOTTOMLEFT", 28, 28)
  mute.label:Put(U.L("V2_INTRO_MUTE"))
  mute:SetScript("OnClick", function()
    Silence(300)
    Draw(0)
  end)

  for _, b in ipairs({ skip, mute }) do b:SetFrameLevel(overlay:GetFrameLevel() + 30) end
  local front = CreateFrame("Frame", nil, overlay)
  front:SetAllPoints()
  front:SetFrameLevel(overlay:GetFrameLevel() + 40)
  flash = W.Fill(front, C.cream)

  overlay:SetScript("OnUpdate", function(_, elapsed)
    age = age + elapsed
    if leaving then leaving = leaving + elapsed end
    Draw(elapsed)
  end)
  overlay:SetScript("OnHide", function(self)
    self:Hide() -- also when the whole interface was hidden
    if leaving then
      leaving = nil
      Window:Unfold(1)
      Window:Bare(false)
      -- the menu first takes its place
      if tour then C_Timer.After(1.3, function() if Window:IsShown() then GR.Tour.Start() end end) end
    end
    Silence(300)
    if not interrupted or age >= DONE then GR.db.introSeen = true end
    if resume then T.Resume() end
    resume = nil
  end)
  -- a fight comes first: everything away at once
  U.SafeRegisterEvent(overlay, "PLAYER_REGEN_DISABLED")
  overlay:SetScript("OnEvent", function(self)
    if not self:IsShown() then return end
    interrupted = true
    self:Hide()
  end)
end

function Intro:Play()
  if InCombatLockdown() then return U.Print(U.L("V2_NOT_IN_COMBAT")) end
  if not overlay then Build() end
  if overlay:IsShown() then return end
  Window:Hide()
  GR.Song.Stop(300)
  age, interrupted, leaving = 0, false, nil
  for _, row in ipairs(rows) do row.seen = nil end
  resume = not T.IsPaused()
  T.Pause() -- notifications wait
  scene:SetScale(UIParent:GetHeight() / 768)
  local ok, _, handle = pcall(PlaySoundFile, SONG, GR.Sounds.Channel())
  playing = ok and handle or nil
  overlay:Show()
  Draw(0)
  W.Settle()
end

-- Nothing else is going on: the whole screen may go dark.
local function Calm()
  if Window:IsShown() or not GR.Data.Ready() or InCombatLockdown() or IsInInstance() then return false end
  if U.Plain(UnitIsDeadOrGhost("player")) or U.Plain(UnitOnTaxi("player")) or U.Plain(IsPlayerMoving()) then return false end
  return not InCinematic()
end

local function Wait()
  if GR.db.introSeen or overlay then return end -- overlay: already played in this session
  if Calm() then Intro:Play() else C_Timer.After(3, Wait) end
end

function Intro:OnEnable()
  if self.enabled then return end
  self.enabled = true
  C_Timer.After(6, Wait)
end
