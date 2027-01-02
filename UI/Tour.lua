-- Interactive tour: the screen goes dark, a bright spot moves over the real window and the murloc
-- asks for the next click. Starts after the intro and from the settings. Closing the window,
-- a fight or "End tour" ends it at any time.
local GR = AngryMurlocs
local U, S, W, T = GR.Util, GR.Style, GR.Widgets, GR.ToastQueue
local C = S.Color
local Window, Toast = GR:GetModule("Window"), GR:GetModule("Toast")
local Tour = {}
GR.Tour = Tour

local FAR, DARK, PAD, GAP = 3000, 0.8, 6, 30
local overlay, light, bubble, blocker, region, ring, ripple, head, tip, tipEdge
local dark, confetti, hooked = {}, {}, {}
local step -- nil = no tour running
local age, open, party = 0, 0, nil -- seconds: this step, the whole tour, the confetti
local now -- the spot as it is drawn: { l, t, r, b } from the top left corner of the window, y down

local function Nav(id) return function() return Window:Nav(id) end end
local function Region() return region end

-- at: what is lit, over and under: how far it reaches out there; click: waits for a click on it; side: where the murloc speaks;
-- free: everything in the light may be used; open: before the step; texts: V2_TOUR_T_<n> and V2_TOUR_H_<n>
local STEPS = {
  { go = "V2_TOUR_GO", open = function() Window:Show("start") end },
  { at = Nav("guild"), click = true, side = "right" },
  { at = Region },
  { at = Nav("workshop"), click = true, side = "right" },
  { at = function() return GR.Workshop.newButton end },
  { at = Nav("wanted"), click = true, side = "right" },
  { at = Region },
  { at = Nav("bank"), click = true, side = "right" },
  { at = Region },
  { at = function() return Window:SearchBox() end, search = true },
  { at = Region, found = true },
  { at = function() return Toast:Frame() end, over = 12, under = 32, click = true, open = function()
    Window:Show("start")
    Toast:Sample(1, true)
  end },
  { at = Nav("options"), click = true, side = "right", open = function() Window:Show("start") end },
  { at = function() return GR.Options.rows end, free = true, open = function() GR.Options.Tab("toasts") end },
  { at = function() return GR.Options.map end, free = true, open = function() GR.Options.Tab("map") end },
  { at = function() return GR.Start.card end, open = function() Window:Show("start") end }, -- only if still open
  { go = "V2_TOUR_FINISH", party = true, open = function() Window:Show("start") end },
}

local function Stop()
  if not step then return end
  step = nil
  overlay:Hide()
  Toast:EndSample()
  Toast:InFront(false)
  T.Resume()
  if Window:IsShown() and Window:Current() == "search" then Window:Show("start") end
end

-- Edges of a frame, measured from the top left corner of the window in its own size.
local function Edges(f)
  local root = Window:Frame()
  local k, l, t = f:GetEffectiveScale() / root:GetEffectiveScale(), root:GetLeft(), root:GetTop()
  local left, right, top, bottom = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
  if not (left and right and top and bottom and l and t) then return nil end
  return left * k - l, t - top * k, right * k - l, t - bottom * k
end

local function Goal()
  local s = STEPS[step]
  local target = s.at and s.at()
  local l, t, r, b
  if target then l, t, r, b = Edges(target) end
  if not l then return nil end
  local menu = s.free and W.menu and W.menu:IsVisible() and W.menu
  if menu then
    local ml, mt, mr, mb = Edges(menu)
    if ml then l, t, r, b = math.min(l, ml), math.min(t, mt), math.max(r, mr), math.max(b, mb) end
  end
  return l - PAD, t - PAD - (s.over or 0), r + PAD, b + PAD + (s.under or 0)
end

local function Put(frame, l, t, r, b)
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", Window:Frame(), "TOPLEFT", l, -t)
  frame:SetPoint("BOTTOMRIGHT", Window:Frame(), "TOPLEFT", r, -b)
end

local function DrawSpot(lit)
  for i = 2, 4 do dark[i]:SetShown(lit) end
  if not lit then return Put(dark[1], -FAR, -FAR, FAR, FAR) end
  local l, t, r, b = now[1], now[2], now[3], now[4]
  Put(dark[1], -FAR, -FAR, FAR, t)
  Put(dark[2], -FAR, b, FAR, FAR)
  Put(dark[3], -FAR, t, l, b)
  Put(dark[4], r, t, FAR, b)
  Put(blocker, l, t, r, b)
  Put(ring, l - 3, t - 3, r + 3, b + 3)
  local wave = age % 1.2 / 1.2
  Put(ripple, l - 3 - wave * 18, t - 3 - wave * 18, r + 3 + wave * 18, b + 3 + wave * 18)
  ripple:SetAlpha(1 - wave)
end

-- The bubble stands beside the spot, always on the screen; it pops up with every step.
local function DrawBubble(l, t, r, b)
  local width, height = bubble:GetWidth(), bubble:GetHeight()
  local x0, y0, x1, y1 = Edges(UIParent)
  local x, y
  local s = STEPS[step]
  tip:SetShown(l ~= nil)
  tipEdge:SetShown(l ~= nil)
  if not l then
    x, y = (1160 - width) / 2, (716 - height) / 2 + 30
  else
    local cx, cy = (l + r) / 2, (t + b) / 2
    local tx, ty
    if s.side == "right" and r + GAP + width <= x1 then
      x, y = r + GAP, U.Clamp(cy - height / 2, y0 + 40, y1 - height - 10)
      tx, ty = 1, U.Clamp(cy - y, 30, height - 30)
    else
      if r <= 1166 then x1 = math.min(x1, 1160) end -- stays inside the window if the spot does
      x = U.Clamp(cx - width / 2, x0 + 10, x1 - width - 10)
      tx = U.Clamp(cx - x, 160, width - 30)
      y, ty = b + GAP, 1
      if y + height > y1 then y, ty = t - GAP - height, height - 1 end
    end
    for _, tex in ipairs({ tip, tipEdge }) do
      tex:ClearAllPoints()
      tex:SetPoint("CENTER", bubble, "TOPLEFT", tx, -ty)
    end
  end
  local pop = math.min(1, age / 0.25)
  bubble:ClearAllPoints()
  bubble:SetPoint("TOPLEFT", Window:Frame(), "TOPLEFT", x, -(y + (1 - pop) * 22))
  bubble:SetAlpha(pop)
  head:ClearAllPoints()
  -- the murloc nods while it waits
  head:SetPoint("BOTTOMLEFT", 14, 14 + math.abs(math.sin(age * 3)) * 5)
end

local COLORS = { C.green, C.gold, C.blood, C.cream, { 0.2, 0.55, 0.85 } }
local function StartParty()
  party = 0
  for i = 1, 70 do
    local p = confetti[i] or light:CreateTexture(nil, "ARTWORK", nil, 3)
    confetti[i] = p
    p:SetTexture("Interface\\Buttons\\WHITE8X8")
    p:SetSize(math.random(6, 11), math.random(8, 16))
    W.Paint(p, COLORS[i % #COLORS + 1])
    p.x, p.y = math.random(0, 1160), -math.random(40, 500)
    p.fall, p.sway = math.random(200, 380), math.random() * 6
    p:Show()
  end
end

local function DrawParty(elapsed)
  party = party + elapsed
  for _, p in ipairs(confetti) do
    p:ClearAllPoints()
    p:SetPoint("CENTER", Window:Frame(), "TOPLEFT", p.x + math.sin(party * 3 + p.sway) * 24, -(p.y + p.fall * party))
    p:SetAlpha(U.Clamp(5 - party, 0, 1))
  end
  if party > 5 then
    party = nil
    for _, p in ipairs(confetti) do p:Hide() end
  end
end

local function Update(_, elapsed)
  if not step then return end
  age, open = age + elapsed, open + elapsed
  overlay:SetAlpha(math.min(1, open / 0.4)) -- gets dark softly at the start
  local l, t, r, b = Goal()
  if l then
    local k = math.min(1, elapsed * 11)
    now = now or { l, t, r, b }
    for i, goal in ipairs({ l, t, r, b }) do now[i] = now[i] + (goal - now[i]) * k end
  else
    now = { 580, 358, 580, 358 } -- all dark; the next spot grows out of the middle
  end
  ring:SetShown(l ~= nil)
  ripple:SetShown(l ~= nil and (STEPS[step].click or STEPS[step].search) == true)
  DrawSpot(l ~= nil)
  DrawBubble(l, t, r, b)
  bubble:SetShown(not (STEPS[step].free and W.menu and W.menu:IsVisible())) -- never over an open list
  if party then DrawParty(elapsed) end
end

local Next

local function Hook(target)
  if hooked[target] then return end
  hooked[target] = true
  target:HookScript("OnClick", function()
    if step and STEPS[step].click and STEPS[step].at() == target then Next() end
  end)
end

local function Fit()
  if not step then return end
  local big = not STEPS[step].at
  bubble:SetHeight(math.max(big and 200 or 150, 18 + 30 + (tonumber((U.Plain(bubble.text:GetStringHeight()))) or 64) + 76))
end

local function Go(to)
  local s = STEPS[to]
  if not s then return Stop() end
  step, age = to, 0
  if s.open then s.open() end
  if not step then return end
  local target = s.at and s.at()
  if s.at and not (target and target:IsVisible()) then return Go(to + 1) end
  if s.click then Hook(target) end
  local big = not s.at
  local left = big and 190 or 134
  bubble:SetWidth(big and 620 or 530)
  head:SetSize(big and 160 or 108, big and 200 or 135)
  for _, text in ipairs({ bubble.title, bubble.text }) do text:SetWidth((big and 620 or 530) - left - 22) end
  bubble.title:SetPoint("TOPLEFT", left, -16)
  bubble.text:SetPoint("TOPLEFT", left, -48)
  bubble.stop:SetPoint("BOTTOMLEFT", left, 18)
  bubble.turn:SetShown(s.click == true)
  bubble.next:SetShown(not s.click)
  bubble.next.label:Put(U.L(s.go or "V2_SETUP_NEXT"))
  bubble.stop:SetShown(to < #STEPS)
  bubble.title:Put(U.L("V2_TOUR_T_" .. to))
  bubble.text:Put(U.L("V2_TOUR_H_" .. to))
  bubble.bar:SetWidth((big and 620 or 530) * to / #STEPS)
  blocker:SetShown(not s.click and not s.search and not s.free)
  Toast:InFront(s.free == true)
  if s.search then target:SetFocus() end
  overlay:Show()
  Fit()
  C_Timer.After(0, Fit) -- a font seen for the first time is measured right one frame later
  W.Settle()
  if s.party then
    StartParty()
    GR.Sounds.PlayId("murloc") -- part of the show, also with silent notifications
  end
  Update(overlay, 0)
end

Next = function()
  local to = step + 1
  -- nothing typed: there are no results to talk about
  if STEPS[to] and STEPS[to].found and Window:Current() ~= "search" then to = to + 1 end
  Go(to)
end

local function Build()
  local root = Window:Frame()
  overlay = CreateFrame("Frame", "AngryMurlocsTour", root)
  overlay:Hide()
  overlay:SetAllPoints()
  overlay:SetFrameStrata("DIALOG") -- also above the notifications
  overlay:SetFrameLevel(root:GetFrameLevel() + 60)
  for i = 1, 4 do
    dark[i] = CreateFrame("Frame", nil, overlay)
    dark[i]:EnableMouse(true)
    W.Paint(W.Fill(dark[i], C.edge), { 0, 0, 0 }, DARK)
  end
  blocker = CreateFrame("Frame", nil, overlay)
  blocker:EnableMouse(true)
  region = CreateFrame("Frame", nil, root)
  region:SetPoint("TOPLEFT", 294, -84)
  region:SetSize(840, 392)
  light = CreateFrame("Frame", nil, overlay)
  light:SetAllPoints()
  light:SetFrameLevel(overlay:GetFrameLevel() + 5)
  local function Ring(sub)
    local tex = light:CreateTexture(nil, "ARTWORK", nil, sub)
    tex:SetTexture(S.Texture("Rahmen"))
    if tex.SetTextureSliceMargins then tex:SetTextureSliceMargins(12, 12, 12, 12) end
    W.Paint(tex, C.green)
    return tex
  end
  ripple, ring = Ring(1), Ring(2)

  bubble = CreateFrame("Frame", nil, overlay)
  bubble:SetFrameLevel(overlay:GetFrameLevel() + 10)
  bubble:EnableMouse(true)
  bubble:SetSize(530, 180)
  local edge = W.Fill(bubble, C.edge, "Round", "BACKGROUND")
  edge:ClearAllPoints()
  edge:SetPoint("TOPLEFT", -4, 4)
  edge:SetPoint("BOTTOMRIGHT", 4, -4)
  local function Tip(size, layer, color)
    local tex = bubble:CreateTexture(nil, layer)
    tex:SetTexture(S.Texture("Raute"), nil, nil, "TRILINEAR")
    tex:SetSize(size, size)
    W.Paint(tex, color)
    return tex
  end
  tipEdge, tip = Tip(44, "BACKGROUND", C.edge), Tip(34, "ARTWORK", C.paper)
  W.Fill(bubble, C.paper, "Round", "BORDER")
  bubble.bar = bubble:CreateTexture(nil, "ARTWORK", nil, 1)
  bubble.bar:SetTexture("Interface\\Buttons\\WHITE8X8")
  bubble.bar:SetHeight(6)
  bubble.bar:SetPoint("BOTTOMLEFT")
  W.Paint(bubble.bar, C.blood)
  head = bubble:CreateTexture(nil, "OVERLAY")
  head:SetTexture(S.Texture("Head"), nil, nil, "TRILINEAR")
  bubble.title = W.Text(bubble, "bold", 23, C.darkred)
  bubble.text = W.Text(bubble, "text", 18, C.ink)
  bubble.text:SetWordWrap(true)
  bubble.next = W.Button(bubble, 170, 42, "green")
  bubble.next:SetPoint("BOTTOMRIGHT", -18, 18)
  bubble.next:SetScript("OnClick", function() Next() end)
  bubble.turn = W.Text(bubble, "bold", 18, C.blood, "RIGHT")
  bubble.turn:SetPoint("BOTTOMRIGHT", -22, 28)
  bubble.turn:Put(U.L("V2_TOUR_TURN"))
  bubble.stop = W.Button(bubble, 140, 42, "dark", 15)
  bubble.stop.label:Put(U.L("V2_TOUR_END"))
  bubble.stop:SetScript("OnClick", Stop)

  overlay:SetScript("OnUpdate", Update)
  root:HookScript("OnHide", Stop)
  GR:BindMessage(Tour, "WINDOW_PAGE", function(_, id)
    if step and STEPS[step].search and id == "search" then
      local at = step
      C_Timer.After(1.2, function() if step == at then Next() end end) -- time to type on
    end
  end)
end

function Tour.Start()
  Window:Show("start")
  if not Window:IsShown() then return end -- in combat
  if not overlay then Build() end
  T.Pause() -- real notifications wait
  now, open = nil, 0
  Go(1)
end
