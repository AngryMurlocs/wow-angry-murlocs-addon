-- Button at the minimap: murloc head, number of unread orders, green dot until the
-- start questions are answered. Saved: db.minimap = { angle, hide }.
local GR = AngryMurlocs
local U, D, S, W = GR.Util, GR.Data, GR.Style, GR.Widgets
local C = S.Color
local Window = GR:GetModule("Window")
local Mini = GR:NewModule("Minimap")

local button

local function Cfg()
  GR.db.minimap = type(GR.db.minimap) == "table" and GR.db.minimap or {}
  return GR.db.minimap
end

local function Place()
  local rad = math.rad(tonumber(Cfg().angle) or 220)
  local r = Minimap:GetWidth() / 2 + 5
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * r, math.sin(rad) * r)
end

-- Button bags shrink the button and its icon to about 18 pixels, where nobody
-- recognizes the head. So they get an invisible icon, and the head keeps its size on a
-- frame of its own, centred over the cell.
local SIZE = 40

local function SetupDone()
  return not GR.Setup.Open()
end

local function Jobs()
  local n = D.UnreadJobs()
  if n == 1 then return U.L("V2_MINI_JOBS_ONE") end
  return n > 0 and string.format(U.L("V2_MINI_JOBS"), n) or U.L("V2_MINI_JOBS_NONE")
end

local function Update()
  if not button then return end
  local n = D.UnreadJobs()
  button.badge:SetShown(n > 0)
  button.count:Put(n > 99 and "99" or tostring(n))
  button.dot:SetShown(n == 0 and not SetupDone())
end

local function Build()
  button = CreateFrame("Button", "AngryMurlocsMinimapButton", Minimap)
  button:SetSize(SIZE, SIZE)
  button:SetFrameStrata("MEDIUM")
  button:SetFrameLevel(8)
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:RegisterForDrag("LeftButton")
  button.icon = button:CreateTexture(nil, "BACKGROUND")
  button.icon:SetTexture(S.Texture("Minikopf"))
  button.icon:SetAlpha(0)
  button.icon:SetAllPoints()
  local face = CreateFrame("Frame", nil, button)
  face:SetSize(SIZE, SIZE)
  face:SetPoint("CENTER")
  button.face = face
  local head = face:CreateTexture(nil, "ARTWORK")
  head:SetTexture(S.Texture("Minikopf"), nil, nil, "TRILINEAR")
  head:SetAllPoints()
  local glow = face:CreateTexture(nil, "ARTWORK", nil, 1)
  glow:SetTexture(S.Texture("Minikopf"), nil, nil, "TRILINEAR")
  glow:SetAllPoints()
  glow:SetBlendMode("ADD")
  glow:SetAlpha(0.35)
  glow:Hide()
  button.badge = CreateFrame("Frame", nil, face)
  button.badge:SetSize(17, 17)
  button.badge:SetPoint("CENTER", face, "TOPRIGHT", -7, -8)
  local gold = button.badge:CreateTexture(nil, "ARTWORK")
  gold:SetTexture(S.Texture("Pill"))
  gold:SetAllPoints()
  W.Paint(gold, C.gold)
  button.count = W.Text(button.badge, "bold", 11, C.ink, "CENTER")
  button.count:SetPoint("CENTER")
  button.dot = face:CreateTexture(nil, "OVERLAY")
  button.dot:SetTexture(S.Texture("Pill"))
  button.dot:SetSize(10, 10)
  button.dot:SetPoint("CENTER", face, "TOPRIGHT", -8, -9)
  W.Paint(button.dot, C.green)

  button:SetScript("OnClick", function(_, which)
    if which == "RightButton" then Window:Show("options") else Window:Toggle() end
  end)
  button:SetScript("OnEnter", function(self)
    glow:Show()
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Angry Murlocs", C.cream[1], C.cream[2], C.cream[3])
    if SetupDone() then
      GameTooltip:AddLine(string.format(U.L("V2_MINI_LINE"), Jobs(), D.OnlineCount()), 1, 1, 1)
    else
      GameTooltip:AddLine(U.L("V2_MINI_SETUP"), C.green[1], C.green[2], C.green[3])
    end
    GameTooltip:AddLine(U.L("V2_MINI_LEFT"), C.muted[1], C.muted[2], C.muted[3])
    GameTooltip:AddLine(U.L("V2_MINI_RIGHT"), C.muted[1], C.muted[2], C.muted[3])
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function()
    glow:Hide()
    GameTooltip:Hide()
  end)
  button:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      Cfg().angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360
      Place()
    end)
  end)
  button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
end

function Mini:Apply()
  if not Minimap then return end
  if not button then
    if Cfg().hide then return end
    Build()
  end
  button:SetScript("OnUpdate", nil)
  button:SetShown(not Cfg().hide)
  Place()
  Update()
end

function Mini:OnEnable()
  if self.enabled then return end
  self.enabled = true
  -- other addons may resize the minimap while the game starts
  C_Timer.After(0.5, function() Mini:Apply() end)
  C_Timer.After(3, function() Mini:Apply() end)
  for _, msg in ipairs({ "WORKSHOP_CHANGED", "WORKSHOP_READ", "SHARE_WORKSHOP_CHANGED", "GUILD_UPDATE", "SETUP_DONE" }) do
    GR:BindMessage(self, msg, Update)
  end
end
