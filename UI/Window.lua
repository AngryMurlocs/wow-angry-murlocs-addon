-- The 2.0 window: guild banner as menu, header, pages. Pages register themselves:
--   Window:AddPage(id, { title = key, build = fn(frame), refresh = fn(frame, opened, arg), nav = id })
-- nav: menu entry to mark for a page that has none of its own.
-- opened: the page was just chosen; arg: what to show there, from Window:Show(id, arg).
local GR = AngryMurlocs
local U = GR.Util
local S, W = GR.Style, GR.Widgets
local C = S.Color

local Window = GR:NewModule("Window")
Window.PAGE_W, Window.PAGE_H = 828, 602

local WIDTH, HEIGHT = 1160, 716
-- The banner reaches over the window by this much.
local OVER_TOP, OVER_BOTTOM = 34, 60

local root, pageTitle, ask, search, close, edge, ground, banner
local beforeSearch
local pages = {}
local nav = {}
local current
local dirty = false

local MENU = {
  { "start", "Start", "V2_NAV_START" },
  { "guild", "Gilde", "V2_NAV_GUILD" },
  { "workshop", "Werkstatt", "V2_NAV_WORKSHOP" },
  { "wanted", "Wanted", "V2_NAV_WANTED" },
  { "bank", "Bank", "V2_NAV_BANK" },
  { "options", "Optionen", "V2_NAV_OPTIONS" },
}
-- Murloc and sign on the banner: width, height, middle from the top. BARE = without the menu,
-- as in the intro.
Window.BARE = { head = { 176, 220, 285 }, sign = { 112, 112, 650 } }
local FULL = { head = { 115, 144, 204 }, sign = { 112, 112, 708 } }
local MENU_TIME = 1.1
local menu = 1 -- 0 = bare, 1 = menu complete

function Window:AddPage(id, page)
  pages[id] = page
end

local function InCombat()
  return InCombatLockdown and InCombatLockdown() and true or false
end

local function Saved()
  GR.db.window = type(GR.db.window) == "table" and GR.db.window or {}
  return GR.db.window
end

local function Percent()
  return U.Clamp(tonumber(Saved().scale) or 100, 80, 120)
end

-- Size in percent, 80 to 120. The saved place is measured in the window's own size.
function Window:SetPercent(p)
  local old = Percent()
  Saved().scale = U.Clamp(p, 80, 120)
  local pt = Saved().point
  if type(pt) == "table" and pt[4] and pt[5] then
    pt[4], pt[5] = pt[4] * old / Percent(), pt[5] * old / Percent()
  end
  if not root then return end
  root:SetScale(S.SCALE * Percent() / 100)
  U.ApplyPoint(root, pt, function(f) f:SetPoint("CENTER", UIParent, "CENTER", 0, 10) end)
end

function Window:GetPercent()
  return Percent()
end

-- 0 to 1, soft at the end
local function Ease(from, length)
  return 1 - (1 - U.Clamp((menu - from) / length, 0, 1)) ^ 3
end

local function DrawBanner()
  local p = Ease(0, 0.55)
  for part, full in pairs(FULL) do
    local bare, tex = Window.BARE[part], banner[part]
    tex:SetSize(bare[1] + (full[1] - bare[1]) * p, bare[2] + (full[2] - bare[2]) * p)
    tex:SetPoint("CENTER", banner, "TOP", 0, -(bare[3] + (full[3] - bare[3]) * p))
  end
  for i, m in ipairs(MENU) do
    local q = Ease(0.2 + (i - 1) * 0.09, 0.35)
    nav[m[1]]:SetAlpha(q)
    nav[m[1]]:SetPoint("TOPLEFT", 30 - 70 * (1 - q), -304 - (i - 1) * 52)
  end
  if banner.note then banner.note:SetShown(menu >= 1) end
end

-- After the intro: on = only murloc and sign, off = the murloc shrinks and the menu flies in.
function Window:Bare(on)
  if on then menu = 0 elseif not root:IsShown() then menu = 1 end
  for _, b in pairs(nav) do b:SetShown(not on) end
  banner:SetScript("OnUpdate", not on and menu < 1 and function(self, elapsed)
    menu = math.min(1, menu + elapsed / MENU_TIME)
    DrawBanner()
    if menu >= 1 then self:SetScript("OnUpdate", nil) end
  end or nil)
  DrawBanner()
end

-- Opens the window out of the banner, for the intro: 0 = nothing there, 1 = all there.
-- The banner itself only comes with the last step, until then the intro shows its own.
function Window:Unfold(p)
  local missing = (1 - p) ^ 3 * (WIDTH - 250)
  local there = U.Clamp((p - 0.6) / 0.4, 0, 1)
  edge:SetPoint("BOTTOMRIGHT", 3 - missing, -3)
  ground:SetPoint("BOTTOMRIGHT", -missing, 0)
  for _, tex in ipairs({ edge, ground }) do tex:SetAlpha(math.min(1, p * 5)) end
  for _, part in ipairs({ pageTitle, search, close, pages[current].frame }) do part:SetAlpha(there) end
  banner:SetAlpha(p >= 1 and 1 or 0)
end

function Window:Banner()
  return banner
end

local function BuildBanner()
  banner = CreateFrame("Frame", nil, root)
  banner:SetSize(264, 812)
  banner:SetPoint("TOPLEFT", 12, OVER_TOP)
  banner:SetFrameLevel(root:GetFrameLevel() + 2)
  local cloth = banner:CreateTexture(nil, "BACKGROUND")
  cloth:SetAllPoints()
  cloth:SetTexture(S.Texture("Banner"), nil, nil, "TRILINEAR")
  local head = banner:CreateTexture(nil, "ARTWORK")
  banner.head = head
  head:SetTexture(S.Texture("Head"), nil, nil, "TRILINEAR")
  local sing = CreateFrame("Button", nil, banner)
  sing:SetAllPoints(head)
  sing:SetScript("OnClick", function() GR.Song.Toggle() end)
  sing:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(U.L("V2_SONG_TIP"), 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  sing:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- lettering and sign as on the guild banner
  local name = banner:CreateTexture(nil, "ARTWORK")
  name:SetSize(194, 73)
  name:SetPoint("TOP", 0, -54)
  name:SetTexture(S.Texture("Schriftzug"), nil, nil, "TRILINEAR")
  local sign = banner:CreateTexture(nil, "ARTWORK")
  banner.sign = sign
  sign:SetTexture(S.Texture("Horde"), nil, nil, "TRILINEAR")
  for _, m in ipairs(MENU) do
    local b = W.Button(banner, 204, 50, "dark", 18)
    b.icon = W.Icon(b, m[2], 30)
    b.icon:SetPoint("LEFT", 9, 0)
    b.label:Hide()
    -- one text per state, so the chosen entry never depends on recolouring
    local label, chosen = W.Text(b, "bold", 18), W.Text(b, "bold", 18, C.darkred)
    for _, text in ipairs({ label, chosen }) do
      text:SetPoint("LEFT", 48, 0)
      text:Put(U.L(m[3]))
    end
    b.badge = W.Text(b, "bold", 15, C.cream, "RIGHT")
    b.badge:SetPoint("RIGHT", -12, 0)
    b.Mark = function(self, on)
      local color = on and C.darkred or C.cream
      W.Paint(self.fill, C.cream, on and 1 or 0)
      label:SetShown(not on)
      chosen:SetShown(on)
      self.badge:Color(color[1], color[2], color[3])
    end
    b:SetScript("OnClick", function() Window:Show(m[1]) end)
    nav[m[1]] = b
  end
  if GR.TEST_BUILD then
    local note = W.Text(banner, "text", 14, C.cream, "CENTER")
    note:SetPoint("TOP", 0, -624)
    note:Put(string.format(U.L("V2_TEST_BUILD"), tostring(GR.VERSION)))
    banner.note = note
  end
  DrawBanner()
end

-- Question over the page: text, a confirming button and "Lieber nicht".
local function BuildAsk()
  ask = CreateFrame("Frame", nil, root)
  ask:SetPoint("TOPLEFT", 292, -84)
  ask:SetSize(854, 618)
  ask:SetFrameLevel(root:GetFrameLevel() + 40)
  ask:EnableMouse(true)
  W.Paint(W.Fill(ask, C.ground, "Round"), C.ground, 0.94)
  local card = CreateFrame("Frame", nil, ask)
  card:SetSize(560, 250)
  card:SetPoint("CENTER")
  W.Fill(card, C.line, "Round")
  ask.title = W.Text(card, "bold", 25)
  ask.title:SetPoint("TOPLEFT", 28, -26)
  ask.text = W.Text(card, "text", 18)
  ask.text:SetPoint("TOPLEFT", 28, -70)
  ask.text:SetWidth(504)
  ask.text:SetWordWrap(true)
  ask.yes = W.Button(card, 240, 46, "green")
  ask.yes:SetPoint("BOTTOMLEFT", 28, 26)
  ask.no = W.Button(card, 160, 46, "dark")
  ask.no:SetPoint("LEFT", ask.yes, "RIGHT", 12, 0)
  ask.no.label:Put(U.L("V2_RATHER_NOT"))
  ask.no:SetScript("OnClick", function() ask:Hide() end)
  ask:Hide()
end

function Window:Ask(title, text, yes, fn)
  ask.title:Put(title)
  ask.text:Put(text)
  ask.yes.label:Put(yes)
  ask.yes:SetScript("OnClick", function()
    ask:Hide()
    fn()
  end)
  ask:Show()
  W.Settle()
end

-- Nothing of one's own goes to the workshop before the first own action there; that action takes part.
function Window:Join(fn)
  if not GR.db.privacy.shareWorkshop then
    GR.db.privacy.shareWorkshop = true
    GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  end
  fn()
end

-- Typing shows the hit list, an empty box brings the page back.
local function Searched(text)
  if not root:IsShown() then return end
  if #text >= 2 then
    if current ~= "search" then beforeSearch = current end
    Window:Show("search", text)
  elseif current == "search" then
    Window:Show(beforeSearch or "start", nil, true)
  end
end

local function Build()
  root = CreateFrame("Frame", "AngryMurlocsWindow", UIParent)
  root:Hide()
  root:SetSize(WIDTH, HEIGHT)
  root:SetScale(S.SCALE * Percent() / 100)
  root:SetFrameStrata("HIGH")
  root:SetToplevel(true)
  root:SetClampedToScreen(true)
  root:SetClampRectInsets(0, 0, OVER_TOP, -OVER_BOTTOM)
  U.MakeMovable(root, {
    getPoint = function() return Saved().point end,
    setPoint = function(pt) Saved().point = pt end,
    defaultFn = function(f) f:SetPoint("CENTER", UIParent, "CENTER", 0, 10) end,
  })
  edge = W.Fill(root, C.edge, "Round", "BACKGROUND")
  edge:ClearAllPoints()
  edge:SetPoint("TOPLEFT", -3, 3)
  edge:SetPoint("BOTTOMRIGHT", 3, -3)
  ground = W.Fill(root, C.ground, "Round", "BORDER")
  ground:ClearAllPoints()
  ground:SetPoint("TOPLEFT")
  ground:SetPoint("BOTTOMRIGHT")

  pageTitle = W.Text(root, "head", 36)
  pageTitle:SetPoint("TOPLEFT", 300, -28)
  close = W.Button(root, 46, 46, "dark")
  close:SetPoint("TOPRIGHT", -28, -24)
  close.icon = W.Icon(close, "Zu", 24)
  close.icon:SetPoint("CENTER")
  close.tip = U.L("V2_CLOSE")
  close:SetScript("OnClick", function() root:Hide() end)

  search = W.Input(root, 350, U.L("V2_SEARCH_HINT"), Searched, { icon = "Suche" })
  search:SetPoint("TOPRIGHT", -90, -24)
  search:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
    self:SetText("")
  end)

  BuildBanner()
  BuildAsk()
  root:SetScript("OnHide", function()
    ask:Hide()
    if current == "search" then current = beforeSearch or "start" end
    search:SetText("")
  end)
  tinsert(UISpecialFrames, "AngryMurlocsWindow")
end

local function UpdateBadges()
  local online, unread = GR.Data.OnlineCount(), GR.Data.UnreadJobs()
  nav.guild.badge:Put(online > 0 and tostring(online) or "")
  nav.workshop.badge:Put(unread > 0 and tostring(unread) or "")
  local todo = GR.Data.BankTodo()
  nav.bank.badge:Put(todo > 0 and tostring(todo) or "")
end

function Window:IsShown()
  return root ~= nil and root:IsShown() and true or false
end

function Window:Frame()
  return root
end

function Window:Nav(id)
  return nav[id]
end

function Window:SearchBox()
  return search
end

function Window:Current()
  return current
end

function Window:SetTitle(text)
  pageTitle:Put(text)
end

-- Data changed: redraw what is visible, several changes at once only once.
function Window:Changed()
  if dirty or not self:IsShown() then return end
  dirty = true
  C_Timer.After(0.2, function()
    dirty = false
    if not Window:IsShown() then return end
    UpdateBadges()
    local page = pages[current]
    if page.refresh then page.refresh(page.frame, false) end
  end)
end

-- keep: come back to a page as it was left.
function Window:Show(id, arg, keep)
  if InCombat() then
    U.Print(U.L("V2_NOT_IN_COMBAT"))
    return
  end
  if not root then Build() end
  if not pages[id] then id = "start" end
  if not GR.GuildRoster.Snapshot().ready then GR.GuildRoster.Refresh() end
  if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
  local page = pages[id]
  if not page.frame then
    page.frame = CreateFrame("Frame", nil, root)
    page.frame:SetSize(self.PAGE_W, self.PAGE_H)
    page.frame:SetPoint("TOPLEFT", 300, -90)
    page.build(page.frame)
  end
  for other, p in pairs(pages) do
    if p.frame then p.frame:SetShown(other == id) end
  end
  ask:Hide()
  GameTooltip:Hide()
  current = id
  if id ~= "search" and not keep then
    search:ClearFocus()
    search:SetText("")
  end
  for navId, b in pairs(nav) do b:Mark(navId == (page.nav or id)) end
  self:Bare(false)
  pageTitle:Put(U.L(page.title))
  UpdateBadges()
  if page.refresh then page.refresh(page.frame, not keep, arg) end
  root:Show()
  W.Settle()
  GR:SendMessage("WINDOW_PAGE", id)
end

function Window:Hide()
  if root then root:Hide() end
end

function Window:Open()
  self:Show("start")
end

function Window:Toggle()
  if self:IsShown() then self:Hide() else self:Open() end
end

function Window:OnEnable()
  if self.enabled then return end
  self.enabled = true
  for _, msg in ipairs({ "GUILD_UPDATE", "WORKSHOP_CHANGED", "WORKSHOP_READ", "PROF_CACHE_CHANGED",
    "PROF_RECIPES_CHANGED", "PROF_RECIPE_META_CHANGED", "PROF_RECIPE_CATEGORY_CHANGED", "PROF_RECIPE_REFRESH_STATUS",
    "BANK_UPDATED", "FEED_CHANGED", "PEOPLE_CHANGED", "SHARE_WORKSHOP_CHANGED", "WANTED_CHANGED",
    "SHARE_POS_CHANGED", "SHARE_PROF_CHANGED", "PRIVACY_CHANGED", "MAP_SETTINGS_CHANGED" }) do
    GR:BindMessage(self, msg, function() Window:Changed() end)
  end
  local f = CreateFrame("Frame")
  U.SafeRegisterEvent(f, "GUILD_ROSTER_UPDATE")
  U.SafeRegisterEvent(f, "GET_ITEM_INFO_RECEIVED")
  U.SafeRegisterEvent(f, "PLAYER_REGEN_DISABLED")
  f:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then Window:Hide() else Window:Changed() end
  end)
  self.events = f
  -- The game only sends a fresh guild list when asked; while open, ask now and then.
  C_Timer.NewTicker(20, function()
    if Window:IsShown() and C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
  end)
end
