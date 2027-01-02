-- Building blocks of the 2.0 window: text, filled areas, buttons, switch, list.
local GR = AngryMurlocs
local S = GR.Style
local C = S.Color
local W = {}
GR.Widgets = W

local function Paint(tex, color, a)
  tex:SetVertexColor(color[1], color[2], color[3], a or 1)
end
W.Paint = Paint

-- The game draws texts in an own font file while the file or its letters may still be
-- loading; such a text stays empty until it changes. So all visible texts are written
-- once more shortly after something new was shown.
local texts, settling = {}, false
local function Rewrite()
  for _, fs in ipairs(texts) do
    local text = fs:IsVisible() and GR.Util.Plain(fs:GetText())
    if text and text ~= "" then
      fs:SetText("")
      fs:SetText(text)
    end
  end
end
function W.Settle()
  if settling then return end
  settling = true
  C_Timer.After(0.3, function()
    settling = false
    Rewrite()
  end)
  C_Timer.After(1.5, Rewrite)
end

-- kind: "head" | "bold" | "text". Use fs:Put(text) so foreign scripts stay readable.
function W.Text(parent, kind, size, color, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  S.SetFont(fs, kind, size)
  fs:SetJustifyH(justify or "LEFT")
  fs:SetJustifyV("TOP")
  fs:SetWordWrap(false)
  color = color or C.cream
  fs:SetTextColor(color[1], color[2], color[3])
  fs.Put = function(self, text)
    text = text or ""
    local game = S.NeedsGameFont(text)
    if game ~= (self._game or false) then
      self._game = game
      S.SetFont(self, kind, size, text)
    end
    if text ~= self._put then
      self._put = text
      W.Settle()
    end
    self:SetText(text)
  end
  texts[#texts + 1] = fs
  -- New colour for text that is already there. In the game such text vanished with
  -- SetTextColor alone, so it is written again in the new colour.
  fs.Color = function(self, r, g, b)
    local text = self:GetText()
    self:SetTextColor(r, g, b)
    if text and text ~= "" then
      self:SetText("")
      self:SetText(text)
    end
  end
  return fs
end

-- Filled background. shape: nil = square, "Round" = rounded corners, "Pill" = half circles.
function W.Fill(frame, color, shape, layer)
  local tex = frame:CreateTexture(nil, layer or "BACKGROUND")
  tex:SetAllPoints()
  if shape then
    tex:SetTexture(S.Texture(shape))
    if tex.SetTextureSliceMargins then
      local m = shape == "Pill" and 16 or 8
      tex:SetTextureSliceMargins(m, m, m, m)
    end
  else
    tex:SetTexture("Interface\\Buttons\\WHITE8X8")
  end
  Paint(tex, color)
  return tex
end

function W.Line(parent, color)
  local tex = parent:CreateTexture(nil, "ARTWORK")
  tex:SetTexture("Interface\\Buttons\\WHITE8X8")
  tex:SetHeight(1)
  Paint(tex, color or C.line)
  return tex
end

-- Control signs are white and take any colour; all other icons are finished pictures.
local SIGN = { Suche = true, Zu = true, Play = true, Runter = true, Rechts = true, Haken = true }

function W.PaintIcon(tex, color) Paint(tex, tex.sign and color or C.white) end

function W.SetIcon(tex, name, color)
  tex.sign = SIGN[name]
  tex:SetTexture(S.Texture("Icon" .. name), nil, nil, "TRILINEAR")
  W.PaintIcon(tex, color or C.cream)
end

function W.Icon(parent, name, size, color)
  local tex = parent:CreateTexture(nil, "ARTWORK")
  tex:SetSize(size, size)
  W.SetIcon(tex, name, color)
  return tex
end

local LOOK = {
  green = { fill = C.green, text = C.onGreen },
  dark = { fill = C.field, text = C.cream },
  ink = { fill = C.onGreen, text = C.cream },
  done = { fill = C.field, text = C.green },
  blood = { fill = C.blood, text = C.cream },
  picked = { fill = C.cream, text = C.darkred },
}

-- look: green (action) | dark | ink (on green) | done | blood (on paper) | picked (chosen filter)
function W.Button(parent, width, height, look, size)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width, height)
  b.fill = W.Fill(b, C.field, "Round")
  b.glow = W.Fill(b, C.white, "Round", "BORDER")
  b.glow:Hide()
  b.label = W.Text(b, "bold", size or 16, C.cream, "CENTER")
  b.label:SetPoint("CENTER", 0, 0)
  b.SetLook = function(self, name)
    local l = LOOK[name]
    self.look = name
    Paint(self.fill, l.fill)
    self.label:Color(l.text[1], l.text[2], l.text[3])
    if self.icon then W.PaintIcon(self.icon, l.text) end
  end
  b.SetActive = function(self, on)
    self:SetEnabled(on and true or false)
    self:SetAlpha(on and 1 or 0.45)
    if not on then self.glow:Hide() end
  end
  b:SetScript("OnEnter", function(self)
    Paint(self.glow, C.white, 0.14)
    self.glow:Show()
    if self.tip then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(self.tip, 1, 1, 1, 1, true)
      GameTooltip:Show()
    end
  end)
  b:SetScript("OnLeave", function(self)
    self.glow:Hide()
    if self.tip then GameTooltip:Hide() end
  end)
  b:SetScript("OnMouseDown", function(self)
    if self:IsEnabled() then self.label:SetPoint("CENTER", 0, -1) Paint(self.glow, C.edge, 0.25) end
  end)
  b:SetScript("OnMouseUp", function(self)
    self.label:SetPoint("CENTER", 0, 0)
    Paint(self.glow, C.white, 0.14)
  end)
  b:SetLook(look or "dark")
  return b
end

-- Row of choices; onPick(value) on click. choices = { { value, label, width }, ... }
function W.Choices(parent, choices, onPick)
  local set = { buttons = {} }
  local x = 0
  for i, c in ipairs(choices) do
    local b = W.Button(parent, c[3], 44)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, 0)
    b.label:Put(c[2])
    b:SetScript("OnClick", function() onPick(c[1]) end)
    b.value = c[1]
    set.buttons[i] = b
    x = x + c[3] + 8
  end
  set.width = x - 8
  function set:Select(value)
    for _, b in ipairs(self.buttons) do b:SetLook(b.value == value and "picked" or "dark") end
  end
  return set
end

-- One setting: title, explaining sentence, "An/Aus" and the switch itself.
function W.Switch(parent, width, height, title, hint, onText, offText)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width, height)
  b.hover = W.Fill(b, C.row, "Round")
  b.hover:Hide()
  local t = W.Text(b, "bold", 18)
  t:SetPoint("TOPLEFT", 12, -8)
  t:Put(title)
  local h = W.Text(b, "text", 15, C.muted)
  h:SetPoint("TOPLEFT", 12, -32)
  h:SetWidth(width - 150)
  h:Put(hint)
  local track = CreateFrame("Frame", nil, b)
  track:SetSize(60, 32)
  track:SetPoint("RIGHT", -12, 0)
  track.fill = W.Fill(track, C.hover, "Pill")
  local knob = track:CreateTexture(nil, "ARTWORK")
  knob:SetSize(24, 24)
  knob:SetTexture(S.Texture("Pill"))
  Paint(knob, C.cream)
  local word = W.Text(b, "text", 16, C.cream, "RIGHT")
  word:SetPoint("RIGHT", track, "LEFT", -12, 0)
  b.title, b.hint, b.track, b.word = t, h, track, word
  b.Set = function(self, on)
    self.on = on and true or false
    Paint(track.fill, self.on and C.green or C.hover)
    knob:ClearAllPoints()
    knob:SetPoint(self.on and "RIGHT" or "LEFT", self.on and -4 or 4, 0)
    word:Put(self.on and onText or offText)
  end
  b:SetScript("OnEnter", function(self) self.hover:Show() end)
  b:SetScript("OnLeave", function(self) self.hover:Hide() end)
  b:SetScript("OnClick", function(self) self:Set(not self.on) end)
  b:Set(false)
  return b
end

-- Scrolling list that only owns the visible rows.
--   make(row) builds one row frame, fill(row, item) shows an item in it.
function W.List(parent, width, rowHeight, visible, make, fill)
  local list = CreateFrame("Frame", nil, parent)
  list:SetSize(width, rowHeight * visible)
  list.items, list.offset, list.rows, list.step = {}, 0, {}, 3
  for i = 1, visible do
    local row = CreateFrame("Button", nil, list)
    row:SetSize(width - 16, rowHeight)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight)
    make(row)
    row:Hide()
    list.rows[i] = row
  end
  local bar = CreateFrame("Slider", nil, list)
  bar:SetOrientation("VERTICAL")
  bar:EnableMouse(true)
  bar:SetSize(8, rowHeight * visible)
  bar:SetPoint("TOPRIGHT", 0, 0)
  W.Fill(bar, C.track)
  local thumb = bar:CreateTexture(nil, "ARTWORK")
  thumb:SetTexture("Interface\\Buttons\\WHITE8X8")
  thumb:SetSize(8, 48)
  Paint(thumb, C.hover)
  bar:SetThumbTexture(thumb)
  bar:SetMinMaxValues(0, 0)
  bar:SetValueStep(1)
  bar:SetObeyStepOnDrag(true)
  bar:SetValue(0)
  list.bar = bar

  local function Draw()
    for i, row in ipairs(list.rows) do
      local item = i <= visible and list.items[list.offset + i]
      if item then fill(row, item) row:Show() else row:Hide() end
    end
  end
  function list:ScrollTo(offset)
    local max = math.max(0, #self.items - visible)
    self.offset = math.min(max, math.max(0, math.floor(offset + 0.5)))
    self.busy = true
    bar:SetMinMaxValues(0, max)
    bar:SetValue(self.offset)
    self.busy = false
    bar:SetShown(max > 0)
    Draw()
  end
  function list:AtEnd() return self.offset + visible >= #self.items end
  function list:SetItems(items, toTop)
    self.items = items
    self:ScrollTo(toTop and 0 or self.offset)
  end
  -- Shows only the first n rows from now on; n is at most the number given at the start.
  function list:SetVisible(n)
    visible = math.max(1, math.min(#self.rows, n))
    self:SetHeight(rowHeight * visible)
    bar:SetHeight(rowHeight * visible)
  end
  bar:SetScript("OnValueChanged", function(_, value)
    if not list.busy then list:ScrollTo(tonumber(value) or 0) end
  end)
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(_, delta) list:ScrollTo(list.offset - delta * list.step) end)
  return list
end

-- Horizontal slider in whole numbers with its value on the right; the mouse wheel moves it by one.
-- format(v) gives the text, onChange(v) only comes from the user. slider:Set(v) shows a value.
function W.Slider(parent, width, min, max, format, onChange)
  local s = CreateFrame("Slider", nil, parent)
  s:SetOrientation("HORIZONTAL")
  s:EnableMouse(true)
  s:SetSize(width, 32)
  local track = s:CreateTexture(nil, "BACKGROUND")
  track:SetTexture("Interface\\Buttons\\WHITE8X8")
  track:SetPoint("LEFT")
  track:SetSize(width, 8)
  Paint(track, C.hover)
  local thumb = s:CreateTexture(nil, "OVERLAY")
  thumb:SetTexture(S.Texture("Pill"), nil, nil, "TRILINEAR")
  thumb:SetSize(24, 24)
  Paint(thumb, C.cream)
  s:SetThumbTexture(thumb)
  local fill = s:CreateTexture(nil, "ARTWORK")
  fill:SetTexture("Interface\\Buttons\\WHITE8X8")
  fill:SetPoint("LEFT")
  fill:SetHeight(8)
  Paint(fill, C.green)
  s.word = W.Text(s, "bold", 16)
  s.word:SetPoint("LEFT", s, "RIGHT", 14, 0)
  s:SetMinMaxValues(min, max)
  s:SetValueStep(1)
  s:SetObeyStepOnDrag(true)
  local shown
  local function Show(v)
    shown = v
    fill:SetWidth(math.max(1, 12 + (width - 24) * (v - min) / (max - min)))
    s.word:Put(format(v))
  end
  function s:Set(v)
    v = math.max(min, math.min(max, math.floor(v + 0.5)))
    if v == shown then return end
    Show(v) -- first, so OnValueChanged sees nothing new
    self:SetValue(v)
  end
  s:SetScript("OnValueChanged", function(_, value)
    local v = math.floor((tonumber(value) or min) + 0.5)
    if v == shown or not shown then return end
    Show(v)
    onChange(v)
  end)
  s:EnableMouseWheel(true)
  s:SetScript("OnMouseWheel", function(self, delta)
    self:SetValue(math.max(min, math.min(max, shown + delta)))
  end)
  return s
end

-- opts: { max = letters, bytes = bytes, icon = name, number = bool }
function W.Input(parent, width, placeholder, onChange, opts)
  opts = opts or {}
  local left = opts.icon and 50 or 14
  local box = CreateFrame("EditBox", nil, parent)
  box:SetSize(width, 46)
  W.Fill(box, C.field, "Round")
  S.SetFont(box, "text", 16)
  box:SetTextColor(C.cream[1], C.cream[2], C.cream[3])
  box:SetTextInsets(left, 14, 0, 0)
  box:SetAutoFocus(false)
  box:SetMaxLetters(opts.max or not opts.bytes and 40 or 0)
  if opts.bytes then box:SetMaxBytes(opts.bytes + 1) end
  if opts.number then box:SetNumeric(true) end
  if opts.icon then
    local icon = W.Icon(box, opts.icon, 24, C.muted)
    icon:SetPoint("LEFT", 14, 0)
  end
  local hint = W.Text(box, "text", 16, C.muted)
  hint:SetPoint("LEFT", left, 0)
  hint:Put(placeholder)
  box:SetScript("OnTextChanged", function(self)
    local text = self:GetText() or ""
    hint:SetShown(text == "")
    onChange(text)
  end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  return box
end

-- Picture of an item or recipe, without the built-in border.
function W.Picture(parent, size)
  local tex = parent:CreateTexture(nil, "ARTWORK")
  tex:SetSize(size, size)
  tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  return tex
end

-- The game's own tooltip next to the mouse. Call after the frame's own OnEnter and
-- OnLeave are set; then frame:SetTip(itemId, spellId), the spell only counts without
-- an item. Rows are reused, so a new value also changes the tooltip on screen.
function W.ItemTip(frame)
  local item, spell
  local function Show()
    if not (item or spell) then return end
    GameTooltip:SetOwner(frame, "ANCHOR_CURSOR_RIGHT", 16, 0)
    if item then GameTooltip:SetHyperlink("item:" .. item) else GameTooltip:SetSpellByID(spell) end
    GameTooltip:Show()
  end
  function frame:SetTip(itemId, spellId)
    itemId, spellId = tonumber(itemId), tonumber(spellId)
    if itemId and itemId < 1 then itemId = nil end
    if itemId == item and spellId == spell then return end
    item, spell = itemId, spellId
    if GameTooltip:IsOwned(frame) then GameTooltip:Hide() Show() end
  end
  frame:HookScript("OnEnter", Show)
  frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Progress bar; bar:Set(have, need).
function W.Bar(parent, width)
  local track = CreateFrame("Frame", nil, parent)
  track:SetSize(width, 10)
  W.Fill(track, C.track)
  local fill = track:CreateTexture(nil, "ARTWORK")
  fill:SetTexture("Interface\\Buttons\\WHITE8X8")
  fill:SetPoint("TOPLEFT")
  fill:SetHeight(10)
  W.Paint(fill, C.green)
  function track:Set(have, need)
    fill:SetShown(have > 0)
    fill:SetWidth(math.max(1, width * math.min(1, have / math.max(1, need))))
  end
  return track
end

-- Amount with minus and plus; stepper:Set(min, max, value), stepper:Get(),
-- stepper:Typed() = the amount in range, or nil while the box holds none.
function W.Stepper(parent, width, onChange)
  local st = CreateFrame("Frame", nil, parent)
  st:SetSize(width, 46)
  st.min, st.max = 1, 1
  local box = W.Input(st, width - 92, "", function() if onChange then onChange() end end, { number = true, max = 7 })
  box:SetPoint("LEFT", 46, 0)
  box:SetTextInsets(4, 4, 0, 0)
  box:SetJustifyH("CENTER")
  st.box = box
  function st:Get()
    local n = math.floor(tonumber(box:GetText()) or 0)
    return math.max(self.min, math.min(self.max, n))
  end
  function st:Typed()
    local n = tonumber(box:GetText())
    return n and n >= 1 and self:Get() or nil
  end
  function st:Set(min, max, value)
    self.min, self.max = min, math.max(min, max)
    box:SetText(tostring(math.max(self.min, math.min(self.max, value))))
  end
  for _, d in ipairs({ { "\226\128\147", "LEFT", -1 }, { "+", "RIGHT", 1 } }) do
    local b = W.Button(st, 42, 46, "dark", 20)
    b:SetPoint(d[2])
    b.label:Put(d[1])
    b:SetScript("OnClick", function() st:Set(st.min, st.max, st:Get() + d[3]) end)
  end
  box:SetScript("OnEditFocusLost", function() st:Set(st.min, st.max, st:Get()) end)
  return st
end

-- Button that opens a list of choices. drop:SetChoices({ { value, label }, ... }), drop:Select(value).
function W.Dropdown(parent, width, onPick)
  local drop = W.Button(parent, width, 44)
  drop.label:ClearAllPoints()
  drop.label:SetJustifyH("LEFT")
  drop.label:SetPoint("LEFT", 14, 0)
  drop.label:SetWidth(width - 54)
  drop:SetScript("OnMouseDown", nil)
  drop:SetScript("OnMouseUp", nil)
  local arrow = W.Icon(drop, "Runter", 20)
  arrow:SetPoint("RIGHT", -12, 0)
  local menu = CreateFrame("Frame", nil, drop)
  menu:SetPoint("TOPLEFT", drop, "BOTTOMLEFT", 0, -4)
  menu:SetFrameLevel(drop:GetFrameLevel() + 30)
  menu:EnableMouse(true)
  W.Fill(menu, C.hover, "Round")
  menu:Hide()
  -- a click anywhere else closes the list
  local catcher = CreateFrame("Button", nil, menu)
  catcher:SetAllPoints(UIParent)
  catcher:SetFrameLevel(menu:GetFrameLevel() - 1)
  catcher:SetScript("OnClick", function() menu:Hide() end)
  drop.menu, drop.rows, drop.choices = menu, {}, {}
  function drop:SetChoices(choices)
    self.choices = choices
    -- a long list gets two columns
    local perCol = #choices > 10 and math.ceil(#choices / 2) or #choices
    drop.side = perCol < #choices and "RIGHT" or "LEFT"
    menu:SetSize(perCol < #choices and width * 2 - 8 or width, perCol * 38 + 8)
    for i, c in ipairs(choices) do
      local b = self.rows[i]
      if not b then
        b = W.Button(menu, width - 8, 38)
        b:SetFrameLevel(menu:GetFrameLevel() + 2)
        b.label:ClearAllPoints()
        b.label:SetPoint("LEFT", 10, 0)
        b:SetScript("OnMouseDown", nil)
        b:SetScript("OnMouseUp", nil)
        self.rows[i] = b
      end
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", 4 + math.floor((i - 1) / perCol) * (width - 8), -4 - (i - 1) % perCol * 38)
      b.label:Put(c[2])
      b:SetScript("OnClick", function()
        menu:Hide()
        onPick(c[1])
      end)
      b:Show()
    end
    for i = #choices + 1, #self.rows do self.rows[i]:Hide() end
  end
  function drop:Select(value)
    for i, c in ipairs(self.choices) do
      if c[1] == value then self.label:Put(c[2]) end
      self.rows[i]:SetLook(c[1] == value and "picked" or "dark")
    end
  end
  drop:SetScript("OnClick", function()
    -- opens upwards when the screen ends below
    local up = (drop:GetBottom() or 1000) < menu:GetHeight() + 8
    menu:ClearAllPoints()
    menu:SetPoint((up and "BOTTOM" or "TOP") .. drop.side, drop, (up and "TOP" or "BOTTOM") .. drop.side, 0, up and 4 or -4)
    menu:SetShown(not menu:IsShown())
  end)
  drop:SetScript("OnHide", function() menu:Hide() end)
  menu:SetScript("OnShow", function() W.menu = menu end) -- the tour lights an open list too
  return drop
end

return W
