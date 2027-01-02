-- Workshop, tab "recipes": who can make it, from what, and an order out of it.
local GR = AngryMurlocs
local U, D, S, W = GR.Util, GR.Data, GR.Style, GR.Widgets
local C = S.Color
local Shop = GR.Workshop

local X, RIGHT = 528, 300
local opts = { text = "", prof = nil, toggled = {} }
local picked, view
local Refresh

local function MakeRow(row)
  row.back = W.Fill(row, C.row, "Round")
  row.back:Hide()
  row.arrow = W.Icon(row, "Rechts", 20, C.muted)
  row.arrow:SetPoint("LEFT", 6, 0)
  row.icon = W.Picture(row, 32)
  row.icon:SetPoint("LEFT", 10, 0)
  row.head = W.Text(row, "bold", 17)
  row.head:SetPoint("LEFT", 34, 0)
  row.head:SetWidth(360)
  row.name = W.Text(row, "text", 17)
  row.name:SetPoint("LEFT", 54, 0)
  row.name:SetWidth(320)
  row.count = W.Text(row, "text", 15, C.muted, "RIGHT")
  row.count:SetPoint("RIGHT", -12, 0)
  row:SetScript("OnEnter", function(self) self.back:Show() end)
  row:SetScript("OnLeave", function(self) self.back:SetShown(self.chosen) end)
  W.ItemTip(row)
end

local function FillRow(row, item)
  local head = item.head ~= nil
  row:SetTip(not head and item.itemId or nil, not head and item.recipeId or nil)
  row.chosen = not head and item.recipeId == picked
  row.back:SetShown(row.chosen)
  row.arrow:SetShown(head)
  row.head:SetShown(head)
  row.icon:SetShown(not head)
  row.name:SetShown(not head)
  if head then
    row.arrow:SetTexture(S.Texture(item.open and "IconRunter" or "IconRechts"), nil, nil, "TRILINEAR")
    row.head:Put(item.head)
    row.count:Put(tostring(item.count))
  else
    row.icon:SetTexture(item.icon or D.ItemIcon(item.itemId) or 134400)
    row.name:Put(item.name)
    row.count:Put(#item.crafters == 1 and U.L("V2_CAN_ONE") or string.format(U.L("V2_CAN"), #item.crafters))
  end
  row:SetScript("OnClick", function()
    if head then
      opts.toggled[item.key] = not opts.toggled[item.key] or nil
    else
      picked = item.recipeId
    end
    Refresh(view, false)
  end)
end

local function MakeCrafter(row)
  row.name = W.Text(row, "bold", 16)
  row.name:SetPoint("TOPLEFT", 0, -5)
  row.name:SetWidth(170)
  row.state = W.Text(row, "text", 14, C.muted)
  row.state:SetPoint("TOPLEFT", 0, -25)
  row.say = W.Button(row, 104, 36, "dark", 15)
  row.say:SetPoint("RIGHT")
  row.say.label:Put(U.L("V2_WHISPER"))
end

local function FillCrafter(row, m)
  row.name:Put(m.display)
  row.name:SetAlpha(m.online and 1 or 0.65)
  row.state:Put(m.isSelf and U.L("V2_THATS_YOU") or U.L(m.online and "V2_FILTER_ONLINE" or "V2_OFFLINE"))
  local c = m.online and C.green or C.muted
  row.state:Color(c[1], c[2], c[3])
  row.say:SetShown(m.online and not m.isSelf)
  row.say:SetScript("OnClick", function() U.OpenWhisper(m.name) end)
  row:SetScript("OnClick", function() GR:GetModule("Window"):Show("profile", { name = m.name, from = "workshop" }) end)
end

local function MakeMat(row)
  row.icon = W.Picture(row, 24)
  row.icon:SetPoint("LEFT")
  row.name = W.Text(row, "text", 16)
  row.name:SetPoint("LEFT", 32, 0)
  row.name:SetWidth(170)
  row.have = W.Text(row, "text", 14, C.muted, "RIGHT")
  row.have:SetPoint("RIGHT")
  W.ItemTip(row)
end

local function FillMat(row, m)
  row:SetTip(m.itemId)
  row.icon:SetTexture(m.icon or 134400)
  row.name:Put(string.format("%d × %s", m.need, m.name))
  row.have:Put(m.have and string.format(U.L("V2_YOU_HAVE"), m.have) or "")
  local c = m.have and m.have >= m.need and C.green or C.muted
  row.have:Color(c[1], c[2], c[3])
end

local function Build(f)
  view = f
  f.find = W.Input(f, 300, U.L("V2_RECIPE_FIND"), function(text)
    if text == opts.text then return end
    opts.text = text
    Refresh(f, false)
    f.list:ScrollTo(0)
  end)
  f.find:SetPoint("TOPLEFT", 0, -55)
  f.prof = W.Dropdown(f, 192, function(v) opts.prof = v or nil Refresh(f, false) f.list:ScrollTo(0) end)
  f.prof:SetPoint("TOPLEFT", 308, -56)
  f.list = W.List(f, 500, 44, 11, MakeRow, FillRow)
  f.list:SetPoint("TOPLEFT", 0, -114)
  f.empty = W.Text(f, "text", 17, C.muted)
  f.empty:SetPoint("TOPLEFT", 0, -122)
  f.empty:SetWidth(470)
  f.empty:SetWordWrap(true)

  f.hint = W.Text(f, "text", 17, C.muted)
  f.hint:SetPoint("TOPLEFT", X, -66)
  f.hint:SetWidth(RIGHT)
  f.hint:SetWordWrap(true)
  f.hint:Put(U.L("V2_RECIPE_HINT"))
  f.again = W.Button(f, 240, 46)
  f.again:SetPoint("TOPLEFT", X, -150)
  f.again:SetScript("OnClick", function()
    if not D.RefreshRecipes() then U.Print(U.L("V2_RECIPE_WAIT")) end
    Refresh(f, false)
  end)

  local d = CreateFrame("Frame", nil, f)
  d:SetSize(RIGHT, 546)
  d:SetPoint("TOPLEFT", X, -56)
  f.detail = d
  d.icon = W.Picture(d, 48)
  d.icon:SetPoint("TOPLEFT")
  d.name = W.Text(d, "bold", 18)
  d.name:SetPoint("TOPLEFT", 60, 0)
  d.name:SetWidth(RIGHT - 60)
  d.name:SetWordWrap(true)
  d.name:SetMaxLines(2)
  d.can = W.Text(d, "bold", 18)
  d.can:SetPoint("TOPLEFT", 0, -66)
  d.can:Put(U.L("V2_WHO_CAN"))
  d.crafters = W.List(d, RIGHT, 48, 4, MakeCrafter, FillCrafter)
  d.crafters.step = 1
  d.crafters:SetPoint("TOPLEFT", 0, -94)
  d.nobody = W.Text(d, "text", 16, C.muted)
  d.nobody:SetPoint("TOPLEFT", 0, -98)
  d.nobody:SetWidth(RIGHT)
  d.nobody:SetWordWrap(true)
  d.nobody:Put(U.L("V2_WHO_CAN_NONE"))
  d.mats = W.Text(d, "bold", 18)
  d.mats:SetPoint("TOPLEFT", 0, -298)
  d.mats:Put(U.L("V2_MATERIALS"))
  d.matList = W.List(d, RIGHT, 30, 5, MakeMat, FillMat)
  d.matList.step = 1
  d.matList:SetPoint("TOPLEFT", 0, -326)
  d.noMats = W.Text(d, "text", 16, C.muted)
  d.noMats:SetPoint("TOPLEFT", 0, -330)
  d.noMats:SetWidth(RIGHT)
  d.noMats:SetWordWrap(true)
  d.order = W.Button(d, RIGHT, 46, "green")
  d.order:SetPoint("BOTTOMLEFT")
  d.order.label:Put(U.L("V2_RECIPE_ORDER"))
  d.order:SetScript("OnClick", function() Shop.Go("new", { recipe = picked }) end)
  local area = CreateFrame("Frame", nil, d)
  area:SetSize(RIGHT, 60)
  area:SetPoint("TOPLEFT")
  area:EnableMouse(true)
  W.ItemTip(area)
  d.area = area
end

function Refresh(f, opened, arg)
  if opened then
    D.LoadRecipes()
    if arg and arg.recipe then
      local r = D.Recipe(arg.recipe)
      picked = arg.recipe
      opts.prof, opts.text, opts.toggled = r and r.prof or nil, "", {}
      f.find:SetText("")
    end
  end
  f.prof:SetChoices(D.ProfChoices())
  f.prof:Select(opts.prof or false)
  local rows = D.RecipeRows(opts)
  f.list:SetItems(rows)
  if opened and arg and arg.recipe then
    for i, r in ipairs(rows) do
      if r.recipeId == picked then f.list:ScrollTo(i - 5) end
    end
  end
  f.empty:SetShown(#rows == 0)
  f.empty:Put(not D.Ready() and U.L("V2_NO_GUILD") or #D.RecipeProfs() == 0 and U.L("V2_RECIPES_NONE")
    or U.L("V2_RECIPES_NO_HIT"))
  local r = picked and D.Recipe(picked)
  f.hint:SetShown(r == nil)
  f.again:SetShown(r == nil)
  local busy = D.RecipesBusy()
  f.again:SetActive(not busy and D.Ready())
  f.again.label:Put(U.L(busy and "V2_RECIPE_ASKING" or "V2_RECIPE_AGAIN"))
  f.detail:SetShown(r ~= nil)
  if not r then return end
  local d = f.detail
  d.area:SetTip(r.itemId, r.recipeId)
  d.icon:SetTexture(r.icon or D.ItemIcon(r.itemId) or 134400)
  d.name:Put(r.name)
  -- without data yet nobody knows whether it makes an item or is an enchantment
  local known = r.itemId ~= nil or r.enchant == true
  d.order:SetActive(known)
  d.order.label:Put(U.L(known and "V2_RECIPE_ORDER" or "V2_RECIPE_LOADING"))
  local people = D.Crafters(r)
  d.crafters:SetItems(people, d.shown ~= picked)
  d.nobody:SetShown(#people == 0)
  local mats = D.Materials(r)
  d.matList:SetShown(mats ~= nil)
  d.matList:SetItems(mats or {}, d.shown ~= picked)
  d.noMats:SetShown(not mats or #mats == 0)
  d.noMats:Put(U.L(mats and "V2_MATERIALS_NONE" or "V2_MATERIALS_UNKNOWN"))
  d.shown = picked
end

Shop.AddView("recipes", { title = "V2_NAV_WORKSHOP", tab = "recipes", build = Build, refresh = Refresh })
