-- The notification on screen: the guild banner on a bar in the colour of the event.
-- Order and waiting during fights: Core/Toasts.lua. Saved: db.toast = { point, duration, scale, quiet, orders, bank }.
local GR = AngryMurlocs
local U, D, S, W, T = GR.Util, GR.Data, GR.Style, GR.Widgets, GR.ToastQueue
local C = S.Color
local Window = GR:GetModule("Window")
local Toast = GR:NewModule("Toast")

local FRESH = 300 -- older orders arrive with the sync after login and are no news
local GREEN, GREY, RED = { 0.22, 0.35, 0.05 }, { 0.24, 0.23, 0.27 }, { 0.46, 0.06, 0.08 }
local GOLD, BLUE = { 0.47, 0.32, 0.04 }, { 0.08, 0.27, 0.43 }

local function Name(name)
  return U.DisplayCharName(name)
end

-- text(item) gives title and line; open(item) gives the page to open.
local KINDS = {
  lvl = { color = GREEN,
    on = function() return not GR.db.levelUp or GR.db.levelUp.showToasts ~= false end,
    text = function(i) return string.format(U.L("V2_TOAST_LEVEL"), Name(i.name), i.level), U.L("V2_TOAST_LEVEL_TEXT") end,
    open = function(i) return "profile", { name = D.MemberName(i.name) } end },
  death = { color = GREY,
    on = function() return not GR.db.death or GR.db.death.showToasts ~= false end,
    text = function(i)
      local zone = i.zone and i.zone ~= "" and i.zone ~= "?" and i.zone .. ", " or ""
      return string.format(U.L("V2_TOAST_DEATH"), Name(i.victim)), zone .. D.DeathCause(i) .. "."
    end,
    open = function(i) return "deaths", { id = i.eventId } end },
  sight = { color = RED,
    on = function() return not GR.db.wantedUI or GR.db.wantedUI.showSightAlerts ~= false end,
    text = function(i)
      local zone = i.zone and i.zone ~= "" and i.zone ~= "?" and i.zone
      return string.format(U.L("V2_TOAST_SIGHT"), Name(i.name)),
        string.format(U.L(zone and "V2_TOAST_SIGHT_IN" or "V2_TOAST_SIGHT_BY"), zone or Name(i.by), Name(i.by))
    end,
    open = function(i) return "wanted", { name = i.name } end },
  job = { color = GOLD,
    on = function() return Toast:Cfg().orders ~= false end,
    text = function(i)
      local who = Name(i.name)
      return string.format(U.L("V2_TOAST_JOB"), i.what),
        i.qty and string.format(U.L("V2_TOAST_JOB_QTY"), who, i.qty) or string.format(U.L("V2_TOAST_JOB_TEXT"), who)
    end,
    open = function(i) return "workshop", i.id and { view = "job", id = i.id } or nil end },
  bank = { color = BLUE,
    on = function() return Toast:Cfg().bank ~= false end,
    text = function(i)
      local what = string.format(U.L("V2_BANK_N_ITEMS"), i.count, D.BankThing(i.item))
      if i.s == "open" then return string.format(U.L("V2_BANK_WANTS"), Name(i.who), what), i.note end
      local key = "V2_TOAST_BANK_" .. i.s:upper()
      return string.format(U.L(key), what), i.reason or string.format(U.L(key .. "_TEXT"), Name(i.giver or i.by))
    end,
    open = function() return "bank", { view = "requests" } end },
  more = { color = C.ground, on = function() return true end,
    text = function(i)
      return i.n == 1 and U.L("V2_TOAST_MORE_ONE") or string.format(U.L("V2_TOAST_MORE"), i.n), U.L("V2_TOAST_MORE_TEXT")
    end,
    open = function() return "start" end },
}

local bar, current, finish, showId
local moving = false

-- The first time, place and duration come from the settings of 1.0.8.
function Toast:Cfg()
  local cfg = GR.db.toast
  if type(cfg) ~= "table" then
    local old = {}
    for _, o in ipairs({ GR.db.levelUp or {}, GR.db.death or {} }) do
      if not old.point and type(o.point) == "table" then
        local p, k = o.point, (tonumber(o.scale) or 1) / S.SCALE
        old.point = { p[1], p[2], p[3], (tonumber(p[4]) or 0) * k, (tonumber(p[5]) or 0) * k }
      end
    end
    cfg = { point = old.point, duration = tonumber(GR.db.levelUp and GR.db.levelUp.duration) or 8, orders = true }
    GR.db.toast = cfg
  end
  return cfg
end

-- Size in percent, 60 to 160.
function Toast:GetPercent()
  return U.Clamp(tonumber(Toast:Cfg().scale) or 100, 60, 160)
end

local function Scale()
  return S.SCALE * Toast:GetPercent() / 100
end

local function Place()
  T.ResetDodge(bar)
  U.ApplyPoint(bar, Toast:Cfg().point, function(f) f:SetPoint("TOP", UIParent, "TOP", 0, -180 / Scale()) end)
end

local function Close()
  showId = (showId or 0) + 1
  current = nil
  bar:SetScript("OnUpdate", nil)
  bar:Hide()
  local done = finish
  finish = nil
  if done then done() end
end

local function Skip() return moving end

local function Build()
  bar = CreateFrame("Button", "AngryMurlocsToast", UIParent)
  bar:Hide()
  bar:SetSize(500, 104)
  bar:SetScale(Scale())
  bar:SetFrameStrata("HIGH")
  bar:SetToplevel(true)
  bar:SetClampedToScreen(true)
  bar:SetMovable(true)
  bar:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  bar:RegisterForDrag("LeftButton")
  local edge = W.Fill(bar, C.edge, "Round", "BACKGROUND")
  edge:ClearAllPoints()
  edge:SetPoint("TOPLEFT", -3, 3)
  edge:SetPoint("BOTTOMRIGHT", 3, -3)
  bar.ground = W.Fill(bar, C.ground, "Round", "BORDER")
  bar.flag = bar:CreateTexture(nil, "ARTWORK")
  bar.flag:SetTexture(S.Texture("Fahne"), nil, nil, "TRILINEAR")
  bar.flag:SetSize(112, 150)
  bar.flag:SetPoint("TOPLEFT", 12, 14)
  bar.title = W.Text(bar, "bold", 20)
  bar.title:SetWidth(344)
  bar.title:SetWordWrap(true)
  bar.title:SetMaxLines(2)
  bar.text = W.Text(bar, "text", 16, { 0.92, 0.86, 0.75 })
  bar.text:SetWidth(344)
  bar.text:SetWordWrap(true)
  bar.text:SetMaxLines(3)
  bar.hover = W.Fill(bar, C.white, "Round", "ARTWORK")
  W.Paint(bar.hover, C.white, 0.08)
  bar.hover:Hide()
  bar:SetScript("OnEnter", function(self) self.hover:SetShown(not moving) end)
  bar:SetScript("OnLeave", function(self) self.hover:Hide() end)
  bar.ready = W.Button(bar, 120, 42, "green")
  bar.ready:SetPoint("TOP", bar, "BOTTOM", 0, -12)
  bar.ready.label:Put(U.L("V2_TOAST_READY"))
  bar.ready:SetScript("OnClick", function() Toast:EndMove(true) end)
  bar.ready:Hide()
  bar:SetScript("OnClick", function(_, button)
    if moving then return end
    local item = current
    Close()
    if item and item.sample and not item.hold then return end -- a test in the settings leads nowhere
    if item and button ~= "RightButton" then Window:Show(KINDS[item.kind].open(item)) end
  end)
  bar:SetScript("OnDragStart", function(self) if moving then self:StartMoving() end end)
  bar:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if moving then Toast:Cfg().point = U.CapturePoint(self) end
  end)
  T.WatchDialogs(bar, Skip)
end

-- Long texts wrap; the bar grows with them and the text stays in the middle.
local function Fit()
  local title = tonumber((U.Plain(bar.title:GetStringHeight()))) or 25
  local text = tonumber((U.Plain(bar.text:GetStringHeight()))) or 20
  local all = title + 3 + text
  local height = math.max(104, all + 28)
  local top = (height - all) / 2
  bar:SetHeight(height)
  bar.title:ClearAllPoints()
  bar.title:SetPoint("TOPLEFT", 140, -top)
  bar.text:ClearAllPoints()
  bar.text:SetPoint("TOPLEFT", 140, -top - title - 3)
end

local function Draw(kind, title, text)
  W.Paint(bar.ground, KINDS[kind].color)
  bar.hover:Hide()
  bar.title:Put(title)
  bar.text:Put(text)
  Fit()
  C_Timer.After(0, Fit) -- a font seen for the first time is measured right one frame later
  Place()
  bar:SetAlpha(1)
  bar:Show()
  bar:Raise() -- above an open window
  W.Settle()
end

local function Display(item, done)
  local k = KINDS[item.kind]
  if not item.sample and not k.on() then return done() end
  if not bar then Build() end
  current, finish = item, done
  showId = (showId or 0) + 1
  local id, length, age = showId, tonumber(Toast:Cfg().duration) or 8, 0
  if item.sample then length = math.min(length, 4) end
  Draw(item.kind, k.text(item))
  bar:SetScript("OnUpdate", function(self, elapsed)
    age = age + elapsed
    self:SetAlpha(math.max(0, math.min(1, age / 0.2, item.hold and 1 or (length - age) / 0.4)))
  end)
  T.DodgeSoon(bar, Skip)
  -- a sighting already made its sound when it came in
  if item.kind ~= "sight" and item.kind ~= "more" and not item.sample then GR.Sounds.Play(item.kind) end
  C_Timer.After(length, function()
    if showId == id and not item.hold then Close() end
  end)
end

-- One sample after the other, so every kind can be looked at; which: exactly this one;
-- hold: until it is clicked or EndSample.
local sample = 0
function Toast:Sample(which, hold)
  local zone = U.L("V2_SAMPLE_ZONE")
  local samples = {
    { kind = "lvl", name = "Mira Schlammzahn", level = 58 },
    { kind = "sight", name = "Borin Erzbart", zone = zone, by = "Mira Schlammzahn" },
    { kind = "death", victim = "Mira Schlammzahn", cause = "player", killer = "Borin Erzbart", spellKind = "MELEE", zone = zone },
    { kind = "job", name = "Mira Schlammzahn", what = U.L("V2_SAMPLE_ITEM"), qty = 12 },
    { kind = "bank", s = "open", who = "Mira Schlammzahn", item = 13444, count = 5, note = U.L("V2_TOAST_BANK_OPEN_TEXT") },
  }
  sample = which or sample % #samples + 1
  samples[sample].sample, samples[sample].hold = true, hold
  if not hold and bar and bar:IsShown() and not (current and current.sample) then return end
  if current then
    if current.sample then finish = nil end
    Close()
  end
  Display(samples[sample], function() end)
end

-- Test button of the settings: this kind with its own sound.
function Toast:Test(kind)
  if GR.Sounds.Get(kind).enabled then GR.Sounds.Preview(kind) end
  Toast:Sample(({ lvl = 1, sight = 2, death = 3, job = 4, bank = 5 })[kind])
end

-- The saved place is measured in the size of the notification, so it moves along.
function Toast:SetPercent(p)
  local cfg, old = Toast:Cfg(), Toast:GetPercent()
  cfg.scale = U.Clamp(p, 60, 160)
  local pt, k = cfg.point, old / cfg.scale
  if type(pt) == "table" and pt[4] and pt[5] then pt[4], pt[5] = pt[4] * k, pt[5] * k end
  if bar then
    bar:SetScale(Scale())
    Place()
  end
  if not current then Toast:Sample(1) end
end

function Toast:Color(kind)
  return KINDS[kind].color
end

-- For the tour: in front of the dark screen.
function Toast:InFront(on)
  if on and not bar then Build() end
  if bar then bar:SetFrameStrata(on and "FULLSCREEN" or "HIGH") end
end

function Toast:EndSample()
  if current and current.hold then Close() end
end

function Toast:Frame()
  return bar
end

function Toast:IsMoving()
  return moving
end

-- The window makes room while the notification is dragged, then the settings come back.
function Toast:Move()
  if InCombatLockdown and InCombatLockdown() then return U.Print(U.L("V2_NOT_IN_COMBAT")) end
  if not bar then Build() end
  T.Pause()
  Close()
  moving = true
  Window:Hide()
  Draw("lvl", U.L("V2_TOAST_MOVE"), U.L("V2_TOAST_MOVE_TEXT"))
  bar.ready:Show()
end

function Toast:EndMove(back)
  if not moving then return end
  moving = false
  bar:StopMovingOrSizing()
  Toast:Cfg().point = U.CapturePoint(bar)
  bar.ready:Hide()
  bar:Hide()
  T.Resume()
  if back then Window:Show("options", nil, true) end
end

function Toast:ResetPlace()
  Toast:Cfg().point = nil
  if bar then Place() end
end

-- New orders -----------------------------------------------------------------

local known, knownScope

local function Bag()
  local sync = GR:GetModule("WorkshopSync")
  return sync and sync:GetBag()
end

local function CheckOrders()
  local ws = Bag()
  if not ws then return end
  local first = knownScope ~= ws
  if first then known, knownScope = {}, ws end
  local now, me = U.WallTime(), U.PlayerName()
  for id, e in pairs(ws.entries or {}) do
    if type(e) == "table" and not known[id] then
      known[id] = true
      if not first and (e.status or "open") == "open" and not e.removed and e.kind ~= "offer"
          and not U.SameCharacter(e.creatorKey, me) and now - D.JobTime(e) <= FRESH and KINDS.job.on() then
        local one = type(e.items) ~= "table" or #e.items <= 1
        local qty = one and tonumber(e.items and e.items[1] and e.items[1].targetQty or e.targetQty) or nil
        D.JobTitle(e) -- asks the game for item names, a moment later they are there
        C_Timer.After(1, function()
          T.Enqueue({ kind = "job", id = id, name = e.creatorKey, what = D.JobTitle(e), qty = qty })
        end)
      end
    end
  end
end

-- Whoever may take the item out hears of new requests, the one who asked of the answer, even if it came while away.
local function OnRequest(_, r, sender)
  if not sender or not KINDS.bank.on() then return end
  local mine = U.SameCharacter(r.who, U.PlayerName())
  if r.s == "canceled" or (r.s == "open") == mine then return end
  if mine and U.WallTime() - GR.BankRequests.Last(r) > 7 * 86400 then return end -- old news, e.g. on a second computer
  if not mine and (U.WallTime() - r.t > FRESH or not GR:GetModule("BankRead"):MayGive(r.tab)) then return end
  D.ItemName(r.item) -- asks the game for the name, a moment later it is there
  local item = { kind = "bank", s = r.s, who = r.who, item = r.item, count = r.count, by = r.by, giver = r.giver,
    note = r.note ~= "" and r.note or U.L("V2_TOAST_BANK_OPEN_TEXT"), reason = r.reason }
  C_Timer.After(1, function() T.Enqueue(item) end)
end

function Toast:OnEnable()
  if self.enabled then return end
  self.enabled = true
  for kind in pairs(KINDS) do T.Register(kind, Display) end
  CheckOrders()
  local pending = false
  GR:BindMessage(self, "WORKSHOP_CHANGED", function()
    if pending then return end
    pending = true
    C_Timer.After(1, function()
      pending = false
      CheckOrders()
    end)
  end)
  GR:BindMessage(self, "GUILD_UPDATE", CheckOrders)
  GR:BindMessage(self, "BANK_REQUEST", OnRequest)
  local f = CreateFrame("Frame")
  U.SafeRegisterEvent(f, "PLAYER_REGEN_DISABLED")
  U.SafeRegisterEvent(f, "PLAYER_REGEN_ENABLED")
  U.SafeRegisterEvent(f, "PLAYER_ENTERING_WORLD") -- also: out of the dungeon
  f:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then Toast:EndMove(false) else T.OnCombatEnd() end
  end)
  self.events = f
end
