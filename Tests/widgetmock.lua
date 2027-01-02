-- Widgets for tests of UI/: knows only real widget methods (a typo is an error),
-- remembers layout and text, and can write the visible picture as JSON lines
-- for tools/v2_render.py.
local M = {}

local NOOP = {}
for name in ([[SetToplevel SetClampedToScreen SetClampRectInsets SetMovable EnableMouse
  RegisterForDrag RegisterForClicks StartMoving StopMovingOrSizing RegisterEvent UnregisterAllEvents
  SetTexCoord SetTextureSliceMargins SetJustifyV SetMaxLines SetAutoFocus SetMaxLetters SetTextInsets
  ClearFocus SetNumeric SetMaxBytes SetValueStep SetObeyStepOnDrag EnableMouseWheel
  SetHighlightTexture HighlightText Raise SetFocus SetBlendMode]]):gmatch("%S+") do NOOP[name] = true end

local Methods = {}
local Meta = { __index = function(_, k)
  if Methods[k] then return Methods[k] end
  if NOOP[k] then return function() end end
  if type(k) == "string" and k:match("^%u") and k ~= "Put" and k ~= "Mark" and k ~= "Set" and k ~= "SetLook" then
    error("unknown widget method " .. k, 2)
  end
end }

M.all = {}
-- The game sometimes leaves a text in an own font empty. Loses all texts that are there now.
function M.LoseTexts()
  for _, o in ipairs(M.all) do if o._kind == "text" and o._text ~= "" then o._lost = true end end
end
function M.Lost()
  for _, o in ipairs(M.all) do
    if o._lost and o._text ~= "" and M.Visible(o) then return o._text end
  end
end
local function New(kind, parent)
  local o = setmetatable({ _kind = kind, _parent = parent, _shown = true, _points = {}, _scripts = {},
    _kids = {}, _w = 0, _h = 0, _alpha = 1, _level = parent and (parent._level or 0) + 1 or 0, _value = 0 }, Meta)
  if parent then table.insert(parent._kids, o) end
  M.all[#M.all + 1] = o
  return o
end

function Methods:CreateTexture(_, layer, _, sub)
  local t = New("texture", self) t._layer, t._sub, t._color = layer or "ARTWORK", sub or 0, { 1, 1, 1, 1 } return t
end
function Methods:CreateFontString(_, layer, template)
  local t = New("text", self) t._layer, t._sub, t._color, t._text = layer or "ARTWORK", 0, { 1, 1, 1, 1 }, ""
  t._font = template and "template"
  return t
end
function Methods:SetFont(path, size) assert(path, "font missing") self._font, self._size = path, size end
function Methods:GetFont() return self._font, self._size, "" end
function Methods:SetText(t)
  if self._kind == "text" then assert(self._font, "text without font") end
  t = tostring(t or "")
  if t ~= self._text then self._lost = nil end -- the game only draws a text again when it changes
  self._text = t
  if self._scripts.OnTextChanged then self._scripts.OnTextChanged(self, false) end
end
function Methods:IsVisible() return M.Visible(self) end
function Methods:GetText() return self._text or "" end
function Methods:SetWordWrap(on) self._wrap = on end
function Methods:SetJustifyH(j) self._justify = j end
function Methods:SetTextColor(r, g, b, a) assert(r and g and b) self._color = { r, g, b, a or 1 } end
function Methods:SetVertexColor(r, g, b, a) assert(r and g and b) self._color = { r, g, b, a or 1 } end
function Methods:SetTexture(t) self._texture = t end
-- Rough: 0.45 of the font size per letter, 1.25 of it per line.
function Methods:GetStringHeight()
  local size = self._size or 16
  local lines = self._w and self._wrap and math.ceil(#(self._text or "") * size * 0.45 / self._w) or 1
  return math.max(1, lines) * size * 1.25
end
function Methods:SetSize(w, h) assert(w and h) self._w, self._h = w, h end
function Methods:SetWidth(w) self._w = assert(w) end
function Methods:SetHeight(h) self._h = assert(h) end
function Methods:SetScale(s) self._scale = s end
function Methods:SetAlpha(a) self._alpha = a end
function Methods:SetRotation(r) self._turn = r end
function Methods:SetDrawLayer(l) self._layer = l end
function Methods:SetFrameStrata(s) self._strata = s end
function Methods:SetFrameLevel(l) self._level = l end
function Methods:GetFrameLevel() return self._level end
function Methods:ClearAllPoints() self._points = {} end
function Methods:SetAllPoints()
  self._points = { { "TOPLEFT", self._parent, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", self._parent, "BOTTOMRIGHT", 0, 0 } }
end
function Methods:SetPoint(p, a, b, c, d)
  local rel, rp, x, y = self._parent, p, 0, 0
  if type(a) == "number" then x, y = a, b or 0
  elseif a ~= nil then rel, rp, x, y = a, b or p, c or 0, d or 0 end
  for i = #self._points, 1, -1 do if self._points[i][1] == p then table.remove(self._points, i) end end
  table.insert(self._points, { p, rel, rp, x, y })
end
function Methods:GetPoint(i) return unpack(self._points[i or 1] or {}) end
function Methods:Show()
  local was = self._shown
  self._shown = true
  if not was and self._scripts.OnShow then self._scripts.OnShow(self) end
end
function Methods:Hide()
  local was = self._shown
  self._shown = false
  if was and self._scripts.OnHide then self._scripts.OnHide(self) end
end
function Methods:SetShown(on)
  assert(type(on) == "boolean", "SetShown needs true or false")
  if on then self:Show() else self:Hide() end
end
function Methods:IsShown() return self._shown end
function Methods:GetHeight() return self._h end
function Methods:GetWidth() return self._w end
function Methods:GetBottom()
  local _, y, _, h = M.Rect(self)
  return 850 - y - h
end
function Methods:GetLeft() return (M.Rect(self)) end
function Methods:GetRight() local x, _, w = M.Rect(self) return x + w end
function Methods:GetTop() local _, y = M.Rect(self) return 850 - y end
function Methods:GetEffectiveScale() return 1 end
function Methods:SetEnabled(on) assert(type(on) == "boolean") self._disabled = not on end
function Methods:IsEnabled() return not self._disabled end
function Methods:SetScript(ev, fn) self._scripts[ev] = fn end
function Methods:HookScript(ev, fn)
  local old = self._scripts[ev]
  self._scripts[ev] = old and function(...) old(...) fn(...) end or fn
end
function Methods:GetScript(ev) return self._scripts[ev] end
function Methods:SetMinMaxValues(a, b) self._min, self._max = a, b end
function Methods:SetValue(v)
  if v ~= self._value then
    self._value = v
    if self._scripts.OnValueChanged then self._scripts.OnValueChanged(self, v) end
  end
end
function Methods:SetOrientation(o) self._flat = o == "HORIZONTAL" end
function Methods:GetScale() return self._scale or 1 end
function Methods:SetThumbTexture(tex)
  local p = self._flat and "LEFT" or "TOP"
  tex._points = { { p, self, p, 0, 0 } }
  self._thumb = tex
end
function Methods:GetValue() return self._value end

M.UIParent = New("Frame", nil)
M.UIParent._w, M.UIParent._h = 1365, 768

M.Minimap = New("Frame", M.UIParent)
M.Minimap._w, M.Minimap._h, M.Minimap._points = 140, 140, { { "TOPRIGHT", M.UIParent, "TOPRIGHT", 0, 0 } }

function M.CreateFrame(kind, name, parent)
  local f = New(kind, parent)
  if name then M.names = M.names or {} M.names[name] = f end
  return f
end

-- Helpers for tests ---------------------------------------------------------

function M.Visible(o)
  while o do
    if not o._shown then return false end
    o = o._parent
  end
  return true
end

-- Click the visible button that shows this text (on itself or a child text).
function M.Click(text, root)
  for _, o in ipairs(M.all) do
    if o._kind == "Button" and M.Visible(o) and not o._disabled then
      for _, kid in ipairs(o._kids) do
        if kid._kind == "text" and kid._text == text and (kid._shown or kid == o.label) then
          o._scripts.OnClick(o, "LeftButton")
          return true
        end
      end
    end
  end
  return false
end

-- Mouse over the visible row that shows this text; returns what the tooltip shows
-- and a function that moves the mouse away again.
M.Tooltip = { Show = function() end, lines = {} }
function M.Tooltip:AddLine(t) self.lines[#self.lines + 1] = t end
function M.Tooltip:AddDoubleLine(a, b) self.lines[#self.lines + 1] = a .. ": " .. b end
function M.Tooltip:SetOwner(o) self.owner, self.shows, self.lines = o, nil, {} end
function M.Tooltip:IsOwned(o) return self.owner == o end
function M.Tooltip:SetHyperlink(link) self.shows = link end
function M.Tooltip:SetSpellByID(id) self.shows = "spell:" .. id end
function M.Tooltip:SetText(t) self.shows = t end
function M.Tooltip:Hide() self.owner, self.shows = nil, nil end
function M.Hover(text)
  for _, o in ipairs(M.all) do
    if o._scripts.OnEnter and M.Visible(o) then
      for _, kid in ipairs(o._kids) do
        if kid._kind == "text" and kid._text == text and kid._shown then
          o._scripts.OnEnter(o)
          return M.Tooltip.shows, function() o._scripts.OnLeave(o) end
        end
      end
    end
  end
end

function M.Texts()
  local out = {}
  for _, o in ipairs(M.all) do
    if o._kind == "text" and o._text ~= "" and M.Visible(o) then out[#out + 1] = o._text end
  end
  return out
end

function M.Has(text)
  for _, t in ipairs(M.Texts()) do if t:find(text, 1, true) then return true end end
  return false
end

local function Frac(p)
  local x = p:find("LEFT") and 0 or p:find("RIGHT") and 1 or 0.5
  local y = p:find("TOP") and 0 or p:find("BOTTOM") and 1 or 0.5
  return x, y
end

-- left, top, width, height in pixels of the design, y downwards
function M.Rect(o)
  if not o._parent or o._isRoot then return 0, 0, o._w, o._h end
  local xs, ys = {}, {}
  local bar = o._parent
  if bar._thumb == o and (bar._max or 0) > 0 then
    local part = (bar._value - bar._min) / (bar._max - bar._min)
    if bar._flat then o._points[1][4] = (bar._w - o._w) * part else o._points[1][5] = -(bar._h - o._h) * part end
  end
  for _, p in ipairs(o._points) do
    local rx, ry, rw, rh = M.Rect(p[2])
    local fx, fy = Frac(p[3])
    local mx, my = Frac(p[1])
    xs[#xs + 1] = { mx, rx + rw * fx + p[4] }
    ys[#ys + 1] = { my, ry + rh * fy - p[5] }
  end
  assert(#xs > 0, "frame without position: " .. o._kind .. " " .. tostring(o._text or o._texture))
  local function Solve(list, size)
    for i = 1, #list do
      for j = i + 1, #list do
        if list[i][1] ~= list[j][1] then
          local s = (list[j][2] - list[i][2]) / (list[j][1] - list[i][1])
          return list[i][2] - list[i][1] * s, s
        end
      end
    end
    return list[1][2] - list[1][1] * size, size
  end
  local x, w = Solve(xs, o._w)
  local high = o._h
  if o._kind == "text" and high == 0 then -- rough: average letter is half as wide as high
    local lines = o._wrap and o._w > 0 and math.ceil(#o._text:gsub("|c%x%x%x%x%x%x%x%x", "") * (o._size or 12) * 0.45 / o._w) or 1
    high = lines * (o._size or 12) * 1.25
  end
  local y, h = Solve(ys, high)
  return x, y, w, h
end

local STRATA = { MEDIUM = 0, HIGH = 1, DIALOG = 2, FULLSCREEN = 2.5, FULLSCREEN_DIALOG = 3, TOOLTIP = 4 }
local LAYER = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4 }
function M.Dump(path, root)
  root._isRoot = true
  local list = {}
  local function Walk(o, level, alpha, strata)
    if not o._shown then return end
    alpha = alpha * o._alpha
    strata = STRATA[o._strata] or strata
    for i, kid in ipairs(o._kids) do
      if kid._kind == "texture" or kid._kind == "text" then
        if kid._shown then
          list[#list + 1] = { o = kid, key = strata * 1e9 + o._level * 1e6 + o._order * 100 + LAYER[kid._layer] * 10 + kid._sub, n = i, a = alpha * kid._alpha }
        end
      end
    end
    for _, kid in ipairs(o._kids) do
      if kid._kind ~= "texture" and kid._kind ~= "text" then Walk(kid, level + 1, alpha, strata) end
    end
  end
  for i, o in ipairs(M.all) do o._order = i % 9999 end
  Walk(root, 0, 1, 0)
  table.sort(list, function(a, b) if a.key ~= b.key then return a.key < b.key end return a.n < b.n end)
  local f = assert(io.open(path, "wb"))
  for _, it in ipairs(list) do
    local o = it.o
    local x, y, w, h = M.Rect(o)
    local p = o._points[1] and o._points[1][1] or "CENTER"
    f:write(string.format("%s\t%s\t%.1f\t%.1f\t%.1f\t%.1f\t%.3f\t%.3f\t%.3f\t%.3f\t%s\t%s\t%s\t%s\t%s\t%.3f\n",
      o._kind, p, x, y, w, h, o._color[1], o._color[2], o._color[3], o._color[4] * it.a,
      tostring(o._texture or o._font), tostring(o._size or 0), tostring(o._justify or "LEFT"),
      tostring(o._wrap and 1 or 0), ((o._text or ""):gsub("[\t\n]", " ")), o._turn or 0))
  end
  f:close()
end

return M
