-- New order: what, how many, post it. Everything else folds out. The form is
-- kept until the order is posted, also when the window is closed in between.
local GR = AngryMurlocs
local U, D, W = GR.Util, GR.Data, GR.Widgets
local C = GR.Style.Color
local Window = GR:GetModule("Window")
local Shop = GR.Workshop

local LABEL = 160
local form, view
local Refresh

local function Empty()
  return { kind = "item", lines = {}, text = "", qty = 1, title = "", note = "", method = "mail", tab = 1,
    due = "none", date = "", time = "20:00", more = false }
end
form = Empty()

local function WithItems() return form.kind == "item" or form.kind == "give" or form.kind == "raid" end

-- The form as D.Publish wants it, or nil and the text key of a wrong date.
local function Result()
  local lines = {}
  for i, l in ipairs(form.lines) do lines[i] = l end
  if WithItems() and form.text:find("%S") then
    lines[#lines + 1] = { itemId = form.pick and form.pick.itemId, qty = form.qty, name = form.text }
  end
  local out = { kind = form.kind, lines = lines, title = form.title, prof = form.prof, note = form.note,
    method = form.method, tab = form.tab }
  if form.kind == "ench" then
    out.title = form.text
    out.recipeId = form.pick and form.pick.recipeId
  end
  if form.due == "at" then
    out.dueAt = GR.WorkshopLogic.ParseLocalDateTime(form.date, form.time)
    if not out.dueAt then return nil, "V2_NEW_BAD_DATE" end
    if out.dueAt < U.WallTime() then return nil, "V2_NEW_PAST_DATE" end
  elseif form.due ~= "none" then
    out.dueAt = D.DueIn(form.due)
  end
  return out
end

local function Update()
  if not view then return end
  local out, problem = Result()
  problem = problem or D.FormProblem(out)
  view.submit:SetActive(problem == nil)
  view.hint:Put(problem and U.L(problem) or U.L("V2_NEW_READY"))
  view.hint:Color(unpack(problem and C.muted or C.green))
  local canAdd = WithItems() and form.pick ~= nil and #form.lines < D.MAX_LINES - 1
  view.add:SetActive(canAdd)
end

local function CloseMenu()
  view.item.typing = false
  view.hits = {}
  view.menu:Hide()
end

local function Suggest()
  local hits = {}
  if not form.pick and view.item.typing then
    hits = D.Pick(form.kind == "ench" and "ench" or "item", form.text, 6)
  end
  view.hits = hits
  view.menu:SetShown(#hits > 0)
  view.menu:SetHeight(#hits * 46 + 8)
  for i, row in ipairs(view.menu.rows) do
    row:SetShown(hits[i] ~= nil)
    if hits[i] then
      row:SetTip(hits[i].itemId, hits[i].recipeId)
      row.icon:SetTexture(hits[i].icon or 134400)
      row.label:Put(hits[i].name)
    end
  end
end

local function Pick(hit)
  form.pick = { itemId = hit.itemId, recipeId = hit.recipeId }
  form.text = hit.name
  view.item.typing = false
  view.item:SetText(hit.name)
  view.item:ClearFocus()
  Suggest()
  Update()
end

local function AddLine()
  if not form.pick or form.qty < 1 then return end
  form.lines[#form.lines + 1] = { itemId = form.pick.itemId, qty = form.qty, name = form.text }
  form.pick, form.text = nil, ""
  view.item:SetText("")
  view.amount:Set(1, D.MAX_AMOUNT, 1)
  Refresh(view, false)
end

local function Submit()
  local out, problem = Result()
  if problem then return Update() end
  Window:Join(function()
    local id, sent = D.Publish(out)
    if not id then return U.Print(U.L(sent or "V2_NEW_FAILED")) end
    if not sent then U.Print(U.L("V2_JOB_UNSENT")) end
    form = Empty()
    Shop.Go("job", { id = id })
  end)
end

local function MakeLine(row)
  row.icon = W.Picture(row, 28)
  row.icon:SetPoint("LEFT", 8, 0)
  W.ItemTip(row)
  row.name = W.Text(row, "text", 16)
  row.name:SetPoint("LEFT", 48, 0)
  row.name:SetWidth(560)
  row.drop = W.Button(row, 130, 34, "dark", 15)
  row.drop:SetPoint("RIGHT", 0, 0)
  row.drop.label:Put(U.L("V2_NEW_DROP"))
end

local function FillLine(row, l)
  row:SetTip(l.itemId)
  row.icon:SetTexture(D.ItemIcon(l.itemId) or 134400)
  row.name:Put(string.format("%d × %s", l.qty, l.name))
  row.drop:SetScript("OnClick", function()
    for i, x in ipairs(form.lines) do if x == l then table.remove(form.lines, i) break end end
    Refresh(view, false)
  end)
end

local function Label(parent, key, y)
  local t = W.Text(parent, "bold", 17)
  t:SetPoint("TOPLEFT", 0, y - 12)
  t:Put(U.L(key))
end

local function BuildMore(f)
  local more = CreateFrame("Frame", nil, f)
  more:SetSize(Window.PAGE_W, 156)
  more:SetFrameLevel(f:GetFrameLevel() + 1)
  f.more = more
  Label(more, "V2_NEW_NOTE", 0)
  f.note = W.Input(more, Window.PAGE_W - LABEL, U.L("V2_NEW_NOTE_HINT"), function(text) form.note = text end, { bytes = 200 })
  f.note:SetPoint("TOPLEFT", LABEL, 0)

  Label(more, "V2_NEW_DUE", -54)
  local due = CreateFrame("Frame", nil, more)
  due:SetSize(440, 44)
  due:SetPoint("TOPLEFT", LABEL, -54)
  f.due = W.Choices(due, { { "none", U.L("V2_DUE_NONE"), 68 }, { 0, U.L("V2_DUE_TODAY"), 76 }, { 1, U.L("V2_DUE_TOMORROW"), 90 },
    { 7, U.L("V2_DUE_WEEK"), 98 }, { "at", U.L("V2_DUE_AT"), 88 } }, function(v) form.due = v Refresh(f, false) end)
  f.date = W.Input(more, 128, U.L("V2_DUE_DATE"), function(text) form.date = text Update() end, { max = 10 })
  f.date:SetPoint("TOPLEFT", LABEL + 458, -54)
  f.time = W.Input(more, 76, U.L("V2_DUE_TIME"), function(text) form.time = text Update() end, { max = 5 })
  f.time:SetPoint("LEFT", f.date, "RIGHT", 6, 0)

  f.how = CreateFrame("Frame", nil, more)
  f.how:SetSize(Window.PAGE_W, 44)
  f.how:SetPoint("TOPLEFT", 0, -108)
  Label(f.how, "V2_NEW_HOW", 0)
  local how = CreateFrame("Frame", nil, f.how)
  how:SetSize(420, 44)
  how:SetPoint("TOPLEFT", LABEL, 0)
  f.method = W.Choices(how, { { "mail", U.L("V2_HOW_MAIL"), 100 }, { "guildbank", U.L("V2_NAV_BANK"), 124 },
    { "manual", U.L("V2_HOW_HAND"), 120 } }, function(v) form.method = v Refresh(f, false) end)
  f.tab = W.Dropdown(f.how, 220, function(v) form.tab = v Refresh(f, false) end)
  f.tab:SetPoint("TOPLEFT", LABEL + 368, 0)
end

local function Build(f)
  view = f
  local back = W.Button(f, 110, 44)
  back:SetPoint("TOPLEFT")
  back.label:Put(U.L("V2_SETUP_BACK"))
  back:SetScript("OnClick", function() Shop.Go("orders") end)
  f.clear = W.Button(f, 150, 44)
  f.clear:SetPoint("TOPRIGHT")
  f.clear.label:Put(U.L("V2_NEW_CLEAR"))
  f.clear:SetScript("OnClick", function() form = Empty() Refresh(f, true) end)

  local function Kind(v)
    local items = WithItems()
    form.kind = v
    if items ~= WithItems() or v == "standing" then form.pick, form.text = nil, "" end
    Refresh(f, true)
  end
  local a = CreateFrame("Frame", nil, f)
  a:SetSize(Window.PAGE_W, 44)
  a:SetPoint("TOPLEFT", 0, -56)
  f.kinds = W.Choices(a, { { "item", U.L("V2_KIND_ITEM"), 160 }, { "ench", U.L("V2_KIND_ENCH"), 150 }, { "give", U.L("V2_KIND_GIVE"), 150 },
    { "raid", U.L("V2_KIND_RAID"), 130 }, { "standing", U.L("V2_KIND_STANDING"), 130 } }, Kind)

  f.ask = W.Text(f, "bold", 20)
  f.ask:SetPoint("TOPLEFT", 0, -116)
  f.name = W.Input(f, 486, U.L("V2_NEW_TITLE_HINT"), function(text) form.title = text Update() end, { max = 80 })
  f.name:SetPoint("TOPLEFT", 0, -148)
  f.prof = W.Dropdown(f, 330, function(v) form.prof = v or nil Refresh(f, false) end)
  f.prof:SetPoint("TOPLEFT", 498, -148)

  f.row = CreateFrame("Frame", nil, f)
  f.row:SetSize(Window.PAGE_W, 46)
  f.item = W.Input(f.row, 486, "", function(text)
    if text == form.text then return end
    form.text, form.pick = text, nil
    f.item.typing = true
    Suggest()
    Update()
  end, { icon = "Suche", max = 200 })
  f.item:SetPoint("LEFT")
  f.item:SetScript("OnEnterPressed", function(self)
    local hit = f.hits and f.hits[1]
    -- an enchantment may be free text, so Enter only takes the exact name from the list
    if hit and (form.kind ~= "ench" or D.Fold(hit.name) == D.Fold(form.text)) then return Pick(hit) end
    CloseMenu()
    self:ClearFocus()
  end)
  f.item:SetScript("OnEscapePressed", function(self)
    CloseMenu()
    self:ClearFocus()
  end)
  f.amount = W.Stepper(f.row, 150, function()
    form.qty = f.amount:Typed() or 0
    Update()
  end)
  f.amount:SetPoint("LEFT", 498, 0)
  f.add = W.Button(f.row, 168, 46)
  f.add:SetPoint("RIGHT")
  f.add.label:Put(U.L("V2_NEW_ADD"))
  f.add:SetScript("OnClick", AddLine)
  f.tip = W.Text(f, "text", 15, C.muted)

  f.menu = CreateFrame("Frame", nil, f.row)
  f.menu:SetSize(486, 54)
  f.menu:SetPoint("TOPLEFT", f.item, "BOTTOMLEFT", 0, -4)
  f.menu:SetFrameLevel(f:GetFrameLevel() + 30)
  f.menu:EnableMouse(true)
  W.Fill(f.menu, C.hover, "Round")
  local catcher = CreateFrame("Button", nil, f.menu)
  catcher:SetAllPoints(f)
  catcher:SetFrameLevel(f.menu:GetFrameLevel() - 1)
  catcher:SetScript("OnClick", CloseMenu)
  f.menu.rows = {}
  for i = 1, 6 do
    local b = W.Button(f.menu, 478, 46)
    b:SetFrameLevel(f.menu:GetFrameLevel() + 2)
    b:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 46)
    b:SetScript("OnMouseDown", nil)
    b:SetScript("OnMouseUp", nil)
    b.label:ClearAllPoints()
    b.label:SetPoint("LEFT", 54, 0)
    b.icon = W.Picture(b, 32)
    b.icon:SetPoint("LEFT", 10, 0)
    W.ItemTip(b)
    b:SetScript("OnClick", function() Pick(f.hits[i]) end)
    f.menu.rows[i] = b
  end
  f.menu:Hide()

  f.list = W.List(f, Window.PAGE_W, 40, 3, MakeLine, FillLine)
  f.list.step = 1
  BuildMore(f)

  f.submit = W.Button(f, 200, 46, "green")
  f.submit:SetPoint("BOTTOMLEFT")
  f.submit.label:Put(U.L("V2_NEW_SUBMIT"))
  f.submit:SetScript("OnClick", Submit)
  f.toggle = W.Button(f, 200, 46)
  f.toggle:SetPoint("LEFT", f.submit, "RIGHT", 12, 0)
  f.toggle:SetScript("OnClick", function()
    form.more = not form.more
    CloseMenu()
    Refresh(f, false)
  end)
  f.hint = W.Text(f, "text", 16, C.muted)
  f.hint:SetPoint("LEFT", f.toggle, "RIGHT", 20, 0)
  f.hint:SetWidth(390)

  -- Shift-click on an item anywhere in the game fills it in.
  if hooksecurefunc then
    hooksecurefunc("HandleModifiedItemClick", function(link)
      if not (Window:IsShown() and Window:Current() == "workshop" and f:IsShown() and WithItems()) then return end
      if type(U.Plain(link)) ~= "string" or not IsModifiedClick("CHATLINK") then return end
      local hit = D.Pick("item", link, 1)[1]
      if hit then Pick(hit) end
    end)
  end
end

function Refresh(f, opened, arg)
  if opened and arg and arg.recipe then
    local r = D.Recipe(arg.recipe)
    if r and (r.itemId or r.enchant) then
      form.qty = 1
      form.kind = not r.itemId and "ench" or form.kind == "raid" and "raid" or "item"
      form.pick = { itemId = r.itemId, recipeId = not r.itemId and r.recipeId or nil }
      form.text = r.itemId and D.ItemName(r.itemId) or r.name
    end
  end
  local leader = D.IsLeader()
  local standing = D.MayStanding()
  if form.kind == "raid" and not leader or form.kind == "standing" and not standing then form.kind = "item" end
  f.kinds:Select(form.kind)
  for _, b in ipairs(f.kinds.buttons) do
    if b.value == "raid" then b:SetShown(leader) end
    if b.value == "standing" then
      b:SetShown(standing)
      b:ClearAllPoints()
      b:SetPoint("LEFT", leader and 622 or 484, 0)
    end
  end
  local items, titled = WithItems(), form.kind == "raid" or form.kind == "standing"
  f.ask:Put(U.L("V2_ASK_" .. form.kind:upper()))
  f.name:SetShown(titled)
  f.prof:SetShown(form.kind == "standing")
  if form.kind == "standing" then
    f.prof:SetChoices(D.ProfChoices())
    f.prof:Select(form.prof or false)
  end
  local y = titled and 204 or 148
  f.row:SetShown(form.kind ~= "standing")
  f.row:ClearAllPoints()
  f.row:SetPoint("TOPLEFT", 0, -y)
  f.amount:SetShown(items)
  f.add:SetShown(items)
  if opened then
    f.item.typing = false
    f.item:SetText(form.text)
    f.name:SetText(form.title)
    f.note:SetText(form.note)
    f.date:SetText(form.date)
    f.time:SetText(form.time)
    f.amount:Set(1, D.MAX_AMOUNT, form.qty)
  end
  y = y + (form.kind == "standing" and 0 or 58)
  f.tip:ClearAllPoints()
  f.tip:SetPoint("TOPLEFT", 0, -y)
  f.tip:SetShown(form.kind ~= "standing" and #form.lines == 0)
  f.tip:Put(U.L(items and "V2_NEW_TIP" or "V2_NEW_TIP_ENCH"))
  f.list:SetShown(items and #form.lines > 0)
  if items and #form.lines > 0 then
    f.list:ClearAllPoints()
    f.list:SetPoint("TOPLEFT", 0, -y)
    f.list:SetVisible(math.min(3, #form.lines))
    f.list:SetItems(form.lines)
    y = y + math.min(3, #form.lines) * 40 + 12
  elseif form.kind ~= "standing" then
    y = y + 36
  end
  f.more:ClearAllPoints()
  f.more:SetPoint("TOPLEFT", 0, -y)
  f.more:SetShown(form.more)
  f.toggle.label:Put(U.L(form.more and "V2_NEW_LESS" or "V2_NEW_MORE"))
  f.due:Select(form.due)
  f.date:SetShown(form.due == "at")
  f.time:SetShown(form.due == "at")
  f.how:SetShown(items)
  f.method:Select(form.method)
  f.tab:SetShown(form.method == "guildbank")
  local tabs = {}
  for i = 1, D.BankTabs() do tabs[i] = { i, D.BankTab(i) } end
  f.tab:SetChoices(tabs)
  f.tab:Select(form.tab)
  Suggest()
  Update()
end

Shop.AddView("new", { title = "V2_NEW_TITLE", build = Build, refresh = Refresh })
