local GR = AngryMurlocs
local U = GR.Util

local MinimapButton = GR:NewModule("MinimapButton")

local minimapBtn
local pendingMinimapUpdate = false
local pendingUnreadUpdate = false

local function MinimapCfg()
  GR.db = GR.db or {}
  GR.db.minimap = GR.db.minimap or {}
  return GR.db.minimap
end

local function MinimapRadius()
  local w = (Minimap and Minimap.GetWidth and Minimap:GetWidth()) or 140
  return (w / 2) + 5
end

local function StopMinimapDrag()
  if not minimapBtn then return end
  minimapBtn:SetScript("OnUpdate", nil)
  if minimapBtn.StopMovingOrSizing then
    minimapBtn:StopMovingOrSizing()
  end
end

local function WorkshopAllowed()
  return GR.Comm and GR.Comm.Allowed and GR.Comm:Allowed("workshop")
end

local function UnreadFontSize(n)
  if n >= 100 then return 9 end
  if n >= 10 then return 11 end
  return 13
end

local function UpdateUnreadBadge()
  if not minimapBtn or not minimapBtn.unreadFS then return end
  if InCombatLockdown and InCombatLockdown() then
    pendingUnreadUpdate = true
    return
  end
  pendingUnreadUpdate = false
  local fs = minimapBtn.unreadFS
  if not WorkshopAllowed() then
    fs:SetText("")
    fs:Hide()
    return
  end
  local scope = U.GetScopeDB and U.GetScopeDB()
  local ws = scope and scope.workshop
  local WL = GR.WorkshopLogic
  if not ws or not WL or not WL.CountUnreadWorkshop then
    fs:SetText("")
    fs:Hide()
    return
  end
  local me = U.NormalizeName and U.NormalizeName(U.PlayerName and U.PlayerName() or "") or ""
  local n = WL.CountUnreadWorkshop(ws, me)
  if n < 1 then
    fs:SetText("")
    fs:Hide()
    return
  end
  local size = UnreadFontSize(n)
  local font = fs:GetFont()
  if font then
    fs:SetFont(font, size, "OUTLINE")
  end
  fs:SetText(tostring(n))
  fs:Show()
end

function MinimapButton:RefreshUnread()
  UpdateUnreadBadge()
end

local function UpdateMinimapButton()
  if not minimapBtn or not Minimap then return end
  if InCombatLockdown and InCombatLockdown() then
    pendingMinimapUpdate = true
    return
  end
  pendingMinimapUpdate = false
  local cfg = MinimapCfg()
  if cfg.hide then
    StopMinimapDrag()
    minimapBtn:Hide()
    return
  end
  minimapBtn:Show()
  local angle = cfg.angle or 200
  local rad = math.rad(angle)
  local r = MinimapRadius()
  minimapBtn:ClearAllPoints()
  minimapBtn:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * r, math.sin(rad) * r)
  UpdateUnreadBadge()
end

function MinimapButton:ApplySettings()
  local cfg = MinimapCfg()
  if cfg.locked then
    StopMinimapDrag()
  end
  UpdateMinimapButton()
end

local function EnsureMinimapButton()
  if minimapBtn then
    MinimapButton:ApplySettings()
    return
  end
  if not Minimap then
    C_Timer.After(1, EnsureMinimapButton)
    return
  end

  local parent = Minimap or UIParent
  minimapBtn = CreateFrame("Button", "AngryMurlocsMinimapButton", parent)
  minimapBtn._amSkipButtonStyle = true
  minimapBtn:SetSize(31, 31)
  minimapBtn:SetFrameStrata("MEDIUM")
  minimapBtn:SetFrameLevel(8)
  minimapBtn:RegisterForClicks("AnyUp")
  minimapBtn:RegisterForDrag("LeftButton")
  minimapBtn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local icon = minimapBtn:CreateTexture(nil, "ARTWORK")
  icon:SetSize(20, 20)
  icon:SetPoint("TOPLEFT", 7, -5)
  icon:SetTexture("Interface\\AddOns\\AngryMurlocs\\Media\\MinimapIcon")
  icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
  minimapBtn.icon = icon

  local border = minimapBtn:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

  -- WIM-style count: white + black outline, centered on the button.
  local unreadFS = minimapBtn:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  unreadFS:SetPoint("CENTER", minimapBtn, "CENTER", 1, -1)
  unreadFS:SetTextColor(1, 1, 1, 1)
  unreadFS:SetJustifyH("CENTER")
  unreadFS:SetJustifyV("MIDDLE")
  local fontPath = unreadFS:GetFont()
  if fontPath then
    unreadFS:SetFont(fontPath, 13, "OUTLINE")
  end
  unreadFS:Hide()
  minimapBtn.unreadFS = unreadFS

  minimapBtn:SetScript("OnClick", function(_, button)
    local ui = GR:GetModule("UI")
    if not ui or not ui.ShowTab then return end
    if button == "RightButton" then
      ui:ShowTab("opt")
    else
      ui:ShowTab("general")
    end
  end)
  minimapBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(U.L("WANTED_MINIMAP_TIP"), 1, 0.2, 0.2)
    GameTooltip:AddLine(U.L("MINIMAP_TIP_LMB"), 0.9, 0.9, 0.9)
    GameTooltip:AddLine(U.L("MINIMAP_TIP_RMB"), 0.9, 0.9, 0.9)
    GameTooltip:Show()
  end)
  minimapBtn:SetScript("OnLeave", GameTooltip_Hide)

  minimapBtn:SetScript("OnDragStart", function(self)
    local cfg = MinimapCfg()
    if cfg.hide or cfg.locked then return end
    self:SetScript("OnUpdate", function()
      if not Minimap then return end
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      cx, cy = cx / scale, cy / scale
      local angle = math.deg(math.atan2(cy - my, cx - mx)) % 360
      MinimapCfg().angle = angle
      UpdateMinimapButton()
    end)
  end)
  minimapBtn:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
  end)

  -- Apply hide/lock before first Show so delayed create respects SV.
  MinimapButton:ApplySettings()
  C_Timer.After(2, function()
    MinimapButton:ApplySettings()
  end)
end

function MinimapButton:OnEnable()
  if self.enabled then return end
  self.enabled = true

  C_Timer.After(0.5, EnsureMinimapButton)

  local combat = CreateFrame("Frame")
  self._combatFrame = combat
  U.SafeRegisterEvent(combat, "PLAYER_REGEN_ENABLED")
  combat:SetScript("OnEvent", function()
    if pendingMinimapUpdate then
      UpdateMinimapButton()
    elseif pendingUnreadUpdate then
      UpdateUnreadBadge()
    end
  end)

  GR:BindMessage(self, "WORKSHOP_CHANGED", function()
    UpdateUnreadBadge()
  end)
  GR:BindMessage(self, "WORKSHOP_READ", function()
    UpdateUnreadBadge()
  end)
  GR:BindMessage(self, "SHARE_WORKSHOP_CHANGED", function()
    UpdateUnreadBadge()
  end)
  GR:BindMessage(self, "GUILD_UPDATE", function()
    UpdateUnreadBadge()
  end)
end

function MinimapButton:OnDisable()
  if not self.enabled then return end
  self.enabled = false
  StopMinimapDrag()
  GR:ReleaseEventFrame(self._combatFrame)
  self._combatFrame = nil
  if GR.UnbindMessages then GR:UnbindMessages(self) end
end

function MinimapButton:_UnreadTextForTest()
  if not minimapBtn or not minimapBtn.unreadFS then return "" end
  return minimapBtn.unreadFS:GetText() or ""
end
