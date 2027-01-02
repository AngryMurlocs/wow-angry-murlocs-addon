-- Three skippable questions: which role, who is your main, what do you share. The murloc on the
-- banner asks them in a speech bubble. Nobody has to answer: a card on the overview leads here until
-- the character is set up or the card is closed. The guild page reopens the first two.
-- Officers answer them for somebody else from the profile, as far as that person has not.
local GR = AngryMurlocs
local U, D, S, W = GR.Util, GR.Data, GR.Style, GR.Widgets
local C = S.Color
local Window = GR:GetModule("Window")
local Setup = {}
GR.Setup = Setup

local SHARE = {
  { "sharePosition", "V2_SHARE_POS", "SHARE_POS_CHANGED", "Karte" },
  { "shareProfessions", "V2_SHARE_PROF", "SHARE_PROF_CHANGED", "Werkstatt" },
  { "shareDeath", "V2_SHARE_DEATH", "PRIVACY_CHANGED", "Tod" },
  { "shareLevelUp", "V2_SHARE_LEVEL", "PRIVACY_CHANGED", "Auf" },
  { "shareSightings", "V2_SHARE_SIGHT", "PRIVACY_CHANGED", "Wanted" },
}

Setup.SHARE = SHARE

local editing = false -- or the page to go back to
local steps, pos = { 2, 3, 1 }, 1 -- questions to ask, and which one is on
local step = 1
local role, role2, main
local whom -- name of the member an officer fills in, nil = oneself
local f
local BUBBLE = 126 -- room for the speech bubble above the answers
local age, side, popped = 0, 1, nil -- seconds since the question came up, from which side, the icon just picked
local parts = { {}, {}, {} } -- per question: what flies in one after the other, { frame, x, y }

local function Ease(from, length)
  return 1 - (1 - U.Clamp((age - from) / length, 0, 1)) ^ 3
end

local function Animate()
  local pop = Ease(0, 0.3)
  f.bubble:SetPoint("TOPLEFT", 0, -14 * (1 - pop))
  f.bubble:SetAlpha(pop)
  for i, part in ipairs(parts[step]) do
    local p = Ease(0.1 + i * 0.06, 0.4)
    part[1]:SetPoint("TOPLEFT", part[2] + side * 90 * (1 - p), part[3])
    part[1]:SetAlpha(p)
  end
  if popped then
    popped.age = popped.age + popped.elapsed
    local p = math.min(1, popped.age / 0.35)
    local size = popped.size * (1 + 0.28 * math.sin(p * math.pi))
    popped.icon:SetSize(size, size)
    if p >= 1 then popped = nil end
  end
  if age > 1.2 and not popped then f:SetScript("OnUpdate", nil) end
end

local function Run()
  f:SetScript("OnUpdate", function(_, elapsed)
    age = age + elapsed
    if popped then popped.elapsed = elapsed end
    Animate()
  end)
  Animate()
end

-- The chosen picture jumps.
local function Pop(icon, size)
  if popped then popped.icon:SetSize(popped.size, popped.size) end
  popped = { icon = icon, size = size, age = 0, elapsed = 0 }
  Run()
end

local function LoadMine()
  local People = GR:GetModule("People")
  local seen = People:Get(whom or U.PlayerName())
  role, role2, main = seen.role, seen.role2, seen.main or ""
  -- the own main may have left the guild; the entry stays until it is changed
  if not whom and main == "" then main = People:Mine().main end
end

-- done: the sharing question was answered once, it counts for all characters of the account.
-- chars: characters that are set up or whose card was closed.
local function State()
  local s = type(GR.db.setup) == "table" and GR.db.setup or {}
  GR.db.setup = s
  s.chars = type(s.chars) == "table" and s.chars or {}
  return s
end

-- Is there anything left to ask for this character?
function Setup.Open()
  local key = U.CharKey(U.PlayerName())
  if not D.Ready() or not key or State().chars[key] then return false end
  return (GR:GetModule("People"):Get(U.PlayerName()).role or "") == ""
end

function Setup.Close()
  State().chars[U.CharKey(U.PlayerName())] = true
  GR:SendMessage("SETUP_DONE")
end

local function Finish()
  if not whom then Setup.Close() end
  if not editing then GR.db.setup.done = true end
  Window:Show(editing or "start", nil, editing == "options")
end

-- Every question is saved on its own, so closing the window loses nothing.
local function Save()
  local People = GR:GetModule("People")
  if whom then
    local seen, set = People:Get(whom), People.Set()[U.CharKey(whom)] or {}
    -- only the answered question; what the person entered is not taken over as the officer's word
    local r, r2, m = set.role or "", set.role2 or "", set.main or ""
    if step == 2 then r, r2 = role, role2 else m = main end
    if seen.ownRole then r, r2 = "", "" end
    if seen.ownMain then m = "" end
    if not People:SetFor(whom, r, m, r2) then U.Print(U.L("V2_FOR_FAILED")) end
    return
  end
  local mine = People:Mine()
  local ok
  if step == 2 then
    ok = People:SetMine(role, mine.main, role2)
  else
    ok = People:SetMine(mine.role, main, mine.role2, true)
  end
  if not ok then U.Print(U.L("V2_MAIN_FAILED")) end
end

local function SaveShare()
  for i, s in ipairs(SHARE) do
    local on = f.switches[i].on
    if GR.db.privacy[s[1]] ~= on then
      GR.db.privacy[s[1]] = on
      GR:SendMessage(s[3])
    end
  end
end

local function DrawMain()
  for _, b in ipairs({ f.isMain, f.isTwink }) do b:SetHeight(main == "" and 150 or 76) end
  f.isMain:SetLook(main == "" and "picked" or "dark")
  f.isTwink:SetLook(main ~= "" and "picked" or "dark")
  f.search:SetShown(main ~= "")
  f.list:SetShown(main ~= "")
  local items = main ~= "" and D.MainCandidates(f.search:GetText(), whom) or {}
  f.list:SetItems(items)
  f.noMain:SetShown(main ~= "" and #items == 0)
  -- "?" = twink chosen, but not yet whose
  f.next:SetActive(main ~= "?")
end

local function DrawRole()
  for key, b in pairs(f.roles) do b:SetLook(key == role and "picked" or "dark") end
  f.also:SetShown(role ~= "")
  f.also:Put(whom and string.format(U.L("V2_FOR_ALSO"), U.DisplayCharName(whom)) or U.L("V2_SETUP_ALSO"))
  local x = 0
  for _, b in ipairs(f.second) do
    local show = role ~= "" and b.role ~= role
    b:SetShown(show)
    if show then
      b:SetPoint("TOPLEFT", x, -256)
      b:SetLook(b.role == role2 and "picked" or "dark")
      x = x + 212
    end
  end
end

local function Draw()
  step = steps[pos]
  f.count:SetShown(#steps > 1)
  f.count:Put(string.format(U.L("V2_SETUP_STEP"), pos, #steps))
  local name = whom and U.DisplayCharName(whom)
  f.question:Put(whom and string.format(U.L("V2_FOR_Q_" .. step), name) or U.L("V2_SETUP_Q_" .. step))
  f.hint:Put(whom and string.format(U.L("V2_FOR_HINT"), name) or U.L("V2_SETUP_H_" .. step))
  f.isMain.label:Put(U.L(whom and "V2_FOR_MAIN" or "V2_IS_MAIN"))
  f.isTwink.label:Put(U.L(whom and "V2_FOR_TWINK" or "V2_IS_TWINK"))
  for i, p in ipairs(f.steps) do p:SetShown(i == step) end
  f.back:SetShown(pos > 1)
  f.skipAll:SetShown(not editing)
  f.next.label:Put(pos == #steps and U.L("V2_SETUP_DONE") or U.L("V2_SETUP_NEXT"))
  f.next:SetActive(true)
  if step == 2 then
    DrawRole()
  elseif step == 3 then
    DrawMain()
  end
end

local function Ask(from)
  age, side = 0, from
  Draw()
  Run()
end

local function Go(delta)
  pos = pos + delta
  if pos > #steps then return Finish() end
  Ask(delta)
end

local function BuildShare(p)
  f.switches = {}
  for i, s in ipairs(SHARE) do
    local sw = W.Switch(p, 828, 70, U.L(s[2]), U.L(s[2] .. "_HINT"), U.L("V2_ON"), U.L("V2_OFF"))
    parts[1][i] = { sw, 0, -(i - 1) * 78 }
    W.Fill(sw, C.row, "Round")
    W.Paint(sw.hover, C.field)
    sw.hover:SetDrawLayer("BORDER")
    local edge = sw:CreateTexture(nil, "ARTWORK")
    edge:SetTexture("Interface\\Buttons\\WHITE8X8")
    edge:SetSize(5, 46)
    edge:SetPoint("LEFT", 8, 0)
    local icon = W.Icon(sw, s[4], 42)
    icon:SetPoint("CENTER", sw, "LEFT", 48, 0)
    sw.title:SetPoint("TOPLEFT", 86, -12)
    sw.hint:SetPoint("TOPLEFT", 86, -37)
    sw.hint:SetWidth(600)
    local set = sw.Set
    sw.Set = function(self, on)
      set(self, on)
      W.Paint(edge, on and C.green or C.hover)
      icon:SetAlpha(on and 1 or 0.35)
    end
    sw:SetScript("OnClick", function(self)
      self:Set(not self.on)
      if self.on then Pop(icon, 42) end
    end)
    f.switches[i] = sw
  end
end

local function BuildRole(p)
  f.roles, f.second = {}, {}
  for i, r in ipairs({ { "TANK", "Tank" }, { "HEAL", "Heiler" }, { "DPS", "Schaden" } }) do
    local b = W.Button(p, 264, 196, "dark", 25)
    parts[2][i] = { b, (i - 1) * 282, 0 }
    b.icon = W.Icon(b, r[2], 84)
    b.icon:SetPoint("CENTER", 0, 24)
    b.label:Hide()
    local t = W.Text(b, "bold", 25, C.cream, "CENTER")
    t:SetPoint("TOP", 0, -138)
    t:Put(U.L("V2_ROLE_" .. r[1]))
    local look = b.SetLook
    b.SetLook = function(self, name)
      look(self, name)
      local c = name == "picked" and C.darkred or C.cream
      t:Color(c[1], c[2], c[3])
    end
    b:SetScript("OnClick", function()
      role = role ~= r[1] and r[1] or ""
      if role == "" or role2 == role then role2 = "" end
      Draw()
      if role ~= "" then Pop(b.icon, 84) end
    end)
    f.roles[r[1]] = b
  end
  f.also = W.Text(p, "bold", 18)
  f.also:SetPoint("TOPLEFT", 0, -222)
  for i, r in ipairs({ { "", "V2_ROLE2_NONE" }, { "TANK", "V2_ROLE_TANK", "Tank" }, { "HEAL", "V2_ROLE_HEAL", "Heiler" },
    { "DPS", "V2_ROLE_DPS", "Schaden" } }) do
    local b = W.Button(p, 200, 56, "dark", 18)
    b.role = r[1]
    b.label:Put(U.L(r[2]))
    if r[3] then W.Icon(b, r[3], 32):SetPoint("LEFT", 14, 0) end
    b:SetScript("OnClick", function() role2 = r[1] DrawRole() end)
    f.second[i] = b
  end
end

local function BuildMain(p)
  f.isMain, f.isTwink = W.Button(p, 406, 76, "dark", 20), W.Button(p, 406, 76, "dark", 20)
  parts[3][1], parts[3][2] = { f.isMain, 0, 0 }, { f.isTwink, 422, 0 }
  for b, name in pairs({ [f.isMain] = "Start", [f.isTwink] = "Gilde" }) do
    b.icon = W.Icon(b, name, 48)
    b.icon:SetPoint("LEFT", 26, 0)
  end
  f.isMain:SetScript("OnClick", function()
    main = ""
    DrawMain()
    Pop(f.isMain.icon, 48)
  end)
  f.isTwink:SetScript("OnClick", function()
    if main == "" then main = "?" end
    DrawMain()
    Pop(f.isTwink.icon, 48)
  end)
  f.search = W.Input(p, 828, U.L("V2_MAIN_SEARCH"), function()
    if f.list then f.list.offset = 0 DrawMain() end
  end)
  f.search:SetPoint("TOPLEFT", 0, -88)
  f.list = W.List(p, 828, 46, 5, function(row)
    row.fill = W.Fill(row, C.cream, "Round")
    row.name = W.Text(row, "bold", 16)
    row.name:SetPoint("LEFT", 14, 0)
    row.level = W.Text(row, "text", 15, C.muted, "RIGHT")
    row.level:SetPoint("RIGHT", -14, 0)
    row:SetScript("OnEnter", function(self) if not self.picked then W.Paint(self.fill, C.field) end end)
    row:SetScript("OnLeave", function(self) if not self.picked then W.Paint(self.fill, C.ground) end end)
  end, function(row, m)
    row.picked = U.SameCharacter(m.name, main)
    W.Paint(row.fill, row.picked and C.cream or C.ground)
    row.name:Put(m.display)
    if row.picked then
      row.name:Color(C.darkred[1], C.darkred[2], C.darkred[3])
    else
      row.name:Color(S.ClassText(m.classFile))
    end
    local c = row.picked and C.darkred or C.muted
    row.level:Color(c[1], c[2], c[3])
    row.level:Put(row.picked and U.L("V2_PICKED") or m.level and string.format(U.L("V2_LEVEL"), m.level) or "")
    row:SetScript("OnClick", function() main = m.name DrawMain() end)
  end)
  f.list:SetPoint("TOPLEFT", 0, -144)
  f.noMain = W.Text(p, "text", 17, C.muted)
  f.noMain:SetPoint("TOPLEFT", 14, -156)
  f.noMain:Put(U.L("V2_NO_MATCH"))
end

-- What the murloc says; the tip points to him on the banner.
local function BuildBubble()
  local b = CreateFrame("Frame", nil, f.stage)
  f.bubble = b
  b:SetSize(828, 104)
  local function Part(shape, layer, color, grow)
    local tex = W.Fill(b, color, shape, layer)
    if shape == "Round" then
      tex:ClearAllPoints()
      tex:SetPoint("TOPLEFT", -grow, grow)
      tex:SetPoint("BOTTOMRIGHT", grow, -grow)
    else
      tex:ClearAllPoints()
      tex:SetSize(34 + grow * 2.5, 34 + grow * 2.5)
      tex:SetPoint("CENTER", b, "BOTTOMLEFT", 1, 38)
    end
  end
  Part("Round", "BACKGROUND", C.edge, 4)
  Part("Raute", "BACKGROUND", C.edge, 4)
  Part("Round", "BORDER", C.paper, 0)
  Part("Raute", "BORDER", C.paper, 0)
  f.question = W.Text(b, "bold", 27, C.darkred)
  f.question:SetPoint("TOPLEFT", 30, -20)
  f.hint = W.Text(b, "text", 19, C.ink)
  f.hint:SetPoint("TOPLEFT", 30, -60)
  f.hint:SetWidth(780)
  f.count = W.Text(b, "text", 16, C.ink, "RIGHT")
  f.count:SetPoint("TOPRIGHT", -24, -16)
end

local function Build(page)
  f = page
  f.stage = CreateFrame("Frame", nil, f)
  f.stage:SetAllPoints()
  BuildBubble()
  f.steps = {}
  for i = 1, 3 do
    local p = CreateFrame("Frame", nil, f.stage)
    p:SetSize(828, 410)
    p:SetPoint("TOPLEFT", 0, -BUBBLE)
    f.steps[i] = p
  end
  BuildShare(f.steps[1])
  BuildRole(f.steps[2])
  f.next = W.Button(f, 180, 50, "green", 18)
  f.next:SetPoint("BOTTOMRIGHT", 0, 16)
  f.next:SetScript("OnClick", function()
    if step == 1 then
      SaveShare()
    else
      Save()
    end
    Go(1)
  end)
  f.back = W.Button(f, 130, 50, "dark", 18)
  f.back:SetPoint("RIGHT", f.next, "LEFT", -12, 0)
  f.back.label:Put(U.L("V2_SETUP_BACK"))
  f.back:SetScript("OnClick", function() Go(-1) end)
  local skip = W.Button(f, 170, 50, "dark", 18)
  skip:SetPoint("BOTTOMLEFT", 0, 16)
  skip.label:Put(U.L("V2_SETUP_SKIP"))
  skip:SetScript("OnClick", function()
    -- Skipping leaves the answer to this question as it was.
    LoadMine()
    Go(1)
  end)
  f.skipAll = W.Button(f, 210, 50, "dark", 18)
  f.skipAll:SetPoint("LEFT", skip, "RIGHT", 12, 0)
  f.skipAll.label:Put(U.L("V2_SETUP_LATER"))
  f.skipAll:SetScript("OnClick", function() Window:Show("start") end)
  BuildMain(f.steps[3])
end

local function Refresh(_, opened)
  if not opened then
    if step == 3 then DrawMain() end
    return
  end
  editing, Setup.wantEdit = Setup.wantEdit or false, nil
  whom, Setup.wantWhom = Setup.wantWhom, nil
  steps, pos = (editing or State().done) and { 2, 3 } or { 2, 3, 1 }, 1
  if whom then
    local seen = GR:GetModule("People"):Get(whom)
    steps = {}
    if not seen.ownRole then steps[1] = 2 end
    if not seen.ownMain then steps[#steps + 1] = 3 end
  end
  LoadMine()
  for i, s in ipairs(SHARE) do
    local on = GR.db.privacy[s[1]]
    if on == nil then on = true end
    f.switches[i]:Set(on)
  end
  f.search:SetText("")
  if whom then Window:SetTitle(U.L("V2_FOR_TITLE")) end
  Ask(1)
end

-- from: page to come back to afterwards; name: the member an officer fills in
function Setup.Edit(from, name)
  Setup.wantEdit, Setup.wantWhom = from or "guild", name
  Window:Show("setup")
end

Window:AddPage("setup", { title = "V2_SETUP_TITLE", build = Build, refresh = Refresh })
