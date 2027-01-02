-- One member: who it is, professions with recipes, characters, orders and what happened lately.
-- Opened from the guild list, the search, deaths, crafters and news. Parts without data stay away.
local GR = AngryMurlocs
local U, D, S, W = GR.Util, GR.Data, GR.Style, GR.Widgets
local C = S.Color
local Window = GR:GetModule("Window")

local LEFT, X, RIGHT = 500, 528, 300
local HEIGHT = Window.PAGE_H
local TOP = 166 -- below the header card
local RECIPE_H, NEWS_H, JOB_H, CHAR_H = 44, 46, 46, 34
local ROLE_ICON = { TANK = "Tank", HEAL = "Heiler", DPS = "Schaden" }
local who, from, prof, text = nil, "guild", nil, ""
local view, Refresh

local function Hover(row)
  row.back = W.Fill(row, C.row, "Round")
  row.back:Hide()
  row:SetScript("OnEnter", function(self) self.back:Show() end)
  row:SetScript("OnLeave", function(self) self.back:Hide() end)
end

local function MakeRecipe(row)
  Hover(row)
  row.icon = W.Picture(row, 32)
  row.icon:SetPoint("LEFT", 8, 0)
  row.name = W.Text(row, "text", 16)
  row.name:SetPoint("LEFT", 50, 0)
  row.name:SetWidth(320)
  row.order = W.Button(row, 86, 34, "dark", 15)
  row.order:SetPoint("RIGHT", -4, 0)
  row.order.label:Put(U.L("V2_P_ORDER"))
  W.ItemTip(row)
end

local function FillRecipe(row, r)
  row:SetTip(r.itemId, r.recipeId)
  row.icon:SetTexture(r.icon or D.ItemIcon(r.itemId) or 134400)
  row.name:Put(r.name)
  row.order:SetShown(r.itemId ~= nil or r.enchant == true)
  row.order:SetScript("OnClick", function() Window:Show("workshop", { view = "new", recipe = r.recipeId }) end)
  row:SetScript("OnClick", function() Window:Show("workshop", { view = "recipes", recipe = r.recipeId }) end)
end

local function MakeChar(row)
  Hover(row)
  row.name = W.Text(row, "bold", 16)
  row.name:SetPoint("LEFT", 8, 0)
  row.name:SetWidth(170)
  row.sub = W.Text(row, "text", 14, C.muted, "RIGHT")
  row.sub:SetPoint("RIGHT", -8, 0)
end

local function FillChar(row, c)
  row.name:Put(c.display)
  row.name:Color(S.ClassText(c.classFile))
  row.name:SetAlpha(c.online and 1 or 0.65)
  local kind = U.L(c.isMain and "V2_P_MAIN" or "V2_P_TWINK")
  row.sub:Put(c.level and string.format("%s, %d", kind, c.level) or kind)
  row:SetScript("OnClick", function()
    if not c.shown then Window:Show("profile", { name = c.name, from = from }) end
  end)
end

-- Two lines with a picture: orders and news.
local function MakeEntry(row)
  Hover(row)
  row.icon = W.Picture(row, 30)
  row.icon:SetPoint("LEFT", 8, 0)
  row.symbol = W.Icon(row, "Bank", 30)
  row.symbol:SetPoint("LEFT", 8, 0)
  row.title = W.Text(row, "text", 15)
  row.title:SetPoint("TOPLEFT", 48, -4)
  row.title:SetWidth(230)
  row.sub = W.Text(row, "text", 14, C.muted)
  row.sub:SetPoint("TOPLEFT", 48, -24)
  row.sub:SetWidth(230)
  W.ItemTip(row)
end

local function FillJob(row, j)
  row:SetTip(j.itemId, j.recipeId)
  row.symbol:Hide()
  row.icon:SetTexture(j.icon or 134400)
  row.title:Put(j.title)
  row.sub:Put(not j.own and string.format(U.L("V2_P_JOB_HELP"), j.by) or U.L(j.give and "V2_P_JOB_GIVE" or "V2_P_JOB_OWN"))
  row:SetScript("OnClick", function() Window:Show("workshop", { view = "job", id = j.id, from = "profile" }) end)
end

local function FillNews(row, n)
  row:SetTip(n.itemId)
  row.icon:SetShown(n.icon ~= nil)
  row.symbol:SetShown(n.icon == nil)
  if n.icon then row.icon:SetTexture(n.icon) else W.SetIcon(row.symbol, n.symbol) end
  row.title:Put(n.text)
  row.sub:Put(n.itemId and D.BankAgo(n.at) or D.Ago(n.at))
  row:SetScript("OnClick", function() if n.page then Window:Show(n.page, n.arg) end end)
end

-- Heading with a list below it.
local function Block(f, x, width, key, rowH, rows, make, fill)
  local b = { rowH = rowH, rows = rows }
  b.title = W.Text(f, "bold", 18)
  b.title:Put(U.L(key))
  b.list = W.List(f, width, rowH, rows, make, fill)
  b.list.step = 1
  -- Places it at y with at most max rows and returns the next free y.
  b.Put = function(items, y, max, toTop)
    local n = math.min(#items, max, rows)
    b.title:SetShown(n > 0)
    b.list:SetShown(n > 0)
    if n < 1 then return y end
    b.title:ClearAllPoints()
    b.title:SetPoint("TOPLEFT", x, -y)
    b.list:ClearAllPoints()
    b.list:SetPoint("TOPLEFT", x, -y - 28)
    b.list:SetVisible(n)
    b.list:SetItems(items, toTop)
    return y + 28 + n * rowH + 16
  end
  return b
end

local function BuildHeader(f)
  local back = W.Button(f, 110, 44)
  back:SetPoint("TOPLEFT")
  back.label:Put(U.L("V2_SETUP_BACK"))
  back:SetScript("OnClick", function() Window:Show(from, nil, true) end)
  f.role = W.Button(f, 190, 44, "green")
  f.role:SetPoint("TOPRIGHT")
  f.role.label:Put(U.L("V2_MY_ROLE_EDIT"))
  f.role:SetScript("OnClick", function() GR.Setup.Edit() end)
  f.say = W.Button(f, 150, 44, "green")
  f.say:SetPoint("TOPRIGHT")
  f.say.label:Put(U.L("V2_WHISPER"))
  f.say:SetScript("OnClick", function() U.OpenWhisper(who) end)

  f.edit = W.Button(f, 150, 44)
  f.edit.label:Put(U.L("V2_P_EDIT"))
  f.edit:SetScript("OnClick", function() GR.Setup.Edit("profile", who) end)
  f.by = W.Text(f, "text", 15, C.muted)
  f.by:SetPoint("TOPLEFT", 126, -13)
  f.by:SetWidth(360)

  local card = CreateFrame("Frame", nil, f)
  card:SetSize(Window.PAGE_W, 92)
  card:SetPoint("TOPLEFT", 0, -56)
  W.Fill(card, C.row, "Round")
  f.card = card
  card.icon = W.Icon(card, "Gilde", 52)
  card.icon:SetPoint("LEFT", 14, 0)
  card.role2 = W.Icon(card, "Gilde", 26)
  card.role2:SetPoint("LEFT", 66, -18)
  card.name = W.Text(card, "bold", 25)
  card.name:SetPoint("TOPLEFT", 96, -14)
  card.name:SetWidth(390)
  card.line = W.Text(card, "text", 16)
  card.line:SetPoint("TOPLEFT", 96, -52)
  card.line:SetWidth(470)
  card.rank = W.Text(card, "bold", 18, C.cream, "RIGHT")
  card.rank:SetPoint("TOPRIGHT", -20, -19)
  card.place = W.Text(card, "text", 16, C.muted, "RIGHT")
  card.place:SetPoint("TOPRIGHT", -20, -52)
  card.place:SetWidth(230)
end

local function BuildProfs(f)
  f.tiles = {}
  for i = 1, 2 do
    local b = W.Button(f, 244, 62, "dark")
    b:SetPoint("TOPLEFT", (i - 1) * 256, -TOP)
    b.label:Hide()
    b.icon = nil
    b.pic = W.Picture(b, 38)
    b.pic:SetPoint("LEFT", 12, 0)
    b.name, b.skill = W.Text(b, "bold", 16), W.Text(b, "text", 15)
    b.name:SetPoint("TOPLEFT", 62, -10)
    b.name:SetWidth(174)
    b.skill:SetPoint("TOPLEFT", 62, -33)
    b.skill:SetWidth(174)
    f.tiles[i] = b
  end
  f.side = W.Text(f, "text", 15, C.muted)
  f.side:SetWidth(LEFT)
  f.recipes = W.Text(f, "bold", 18)
  f.find = W.Input(f, 230, U.L("V2_P_FIND"), function(t)
    if t == text then return end
    text = t
    Refresh(f, false)
    f.list:ScrollTo(0)
  end)
  f.list = W.List(f, LEFT, RECIPE_H, 9, MakeRecipe, FillRecipe)
  f.note = W.Text(f, "text", 16, C.muted)
  f.note:SetWidth(LEFT - 20)
  f.note:SetWordWrap(true)
end

local function Build(f)
  view = f
  BuildHeader(f)
  BuildProfs(f)
  f.chars = Block(f, X, RIGHT, "V2_P_CHARS", CHAR_H, 4, MakeChar, FillChar)
  f.jobs = Block(f, X, RIGHT, "V2_P_JOBS", JOB_H, 3, MakeEntry, FillJob)
  f.news = Block(f, X, RIGHT, "V2_P_NEWS", NEWS_H, 8, MakeEntry, FillNews)
  f.gone = W.Text(f, "text", 18, C.muted)
  f.gone:SetPoint("TOPLEFT", 0, -64)
  f.gone:Put(U.L("V2_P_GONE"))
end

-- Who entered role and main, and the way to change it for officers.
local function FillBy(f, m)
  local officer = not m.isSelf and GR.GuildRoster.IsSelfOfficer()
  f.edit:SetShown(officer and not (m.ownRole and m.ownMain))
  f.edit:ClearAllPoints()
  f.edit:SetPoint("TOPRIGHT", f.say:IsShown() and -162 or 0, 0)
  local by, text = m.roleBy or m.mainBy, ""
  if by then
    local names = U.DisplayCharName(by)
    if m.mainBy and not U.SameCharacter(m.mainBy, by) then names = names .. ", " .. U.DisplayCharName(m.mainBy) end
    text = string.format(U.L("V2_P_BY"), names)
  elseif officer and m.ownRole and m.ownMain then
    text = U.L("V2_P_OWN")
  end
  f.by:Put(text)
end

local function FillHeader(f, m)
  f.say:SetShown(m.online == true and not m.isSelf)
  FillBy(f, m)
  f.role:SetShown(m.isSelf)
  local card = f.card
  W.SetIcon(card.icon, ROLE_ICON[m.role] or "Gilde")
  card.role2:SetShown(m.role2 ~= "")
  if m.role2 ~= "" then W.SetIcon(card.role2, ROLE_ICON[m.role2]) end
  card.name:Put(m.display)
  card.name:Color(S.ClassText(m.classFile))
  local parts = {}
  if m.level then parts[1] = string.format(U.L("V2_LEVEL"), m.level) end
  parts[#parts + 1] = D.ClassName(m.classFile)
  parts[#parts + 1] = D.RoleText(m)
  if m.main then parts[#parts + 1] = string.format(U.L("V2_TWINK_OF"), m.main) end
  card.line:Put(table.concat(parts, ", "))
  card.rank:Put(m.rank or "")
  local place = U.L("V2_FILTER_ONLINE")
  if not m.online then
    place = m.lastOnline and string.format(U.L("V2_P_SEEN"), D.AgoHours(m.lastOnline)) or U.L("V2_OFFLINE")
  elseif m.zone and m.zone ~= "" then
    place = string.format(U.L("V2_P_HERE"), m.zone)
  end
  card.place:Put(place)
  local c = m.online and C.green or C.muted
  card.place:Color(c[1], c[2], c[3])
end

-- Professions and recipes on the left.
local function FillLeft(f, m, opened)
  local y = TOP
  for i, b in ipairs(f.tiles) do
    local p = m.profs.main[i]
    b:SetShown(p ~= nil)
    if p then
      local on = prof == p.key
      b:SetLook(on and "picked" or "dark")
      b.pic:SetTexture(D.ProfIcon(p.key))
      b.name:Put(p.name)
      b.skill:Put(p.spec and string.format("%d, %s", p.skill, p.spec) or tostring(p.skill))
      local c = on and C.darkred or C.cream
      b.name:Color(c[1], c[2], c[3])
      b.skill:Color(c[1], c[2], c[3])
      b:SetScript("OnClick", function()
        prof = prof ~= p.key and p.key or nil
        Refresh(f, false)
        f.list:ScrollTo(0)
      end)
      y = TOP + 74
    end
  end
  local side = {}
  for _, p in ipairs(m.profs.side) do side[#side + 1] = p.name .. " " .. p.skill end
  f.side:SetShown(#side > 0)
  if #side > 0 then
    f.side:ClearAllPoints()
    f.side:SetPoint("TOPLEFT", 0, -y)
    f.side:Put(table.concat(side, ", "))
    y = y + 34
  end
  local hits, all = D.MemberRecipes(m.name, prof, text)
  local any = all > 0 or prof ~= nil and select(2, D.MemberRecipes(m.name)) > 0
  f.recipes:SetShown(any)
  f.find:SetShown(any)
  f.list:SetShown(#hits > 0)
  local known = #m.profs.main + #side > 0
  f.note:SetShown(#hits == 0)
  f.note:ClearAllPoints()
  if any then
    f.recipes:ClearAllPoints()
    f.recipes:SetPoint("TOPLEFT", 0, -y - 12)
    f.recipes:Put(string.format(U.L("V2_P_RECIPES"), all))
    f.find:ClearAllPoints()
    f.find:SetPoint("TOPLEFT", LEFT - 246, -y)
    y = y + 56
    f.list:ClearAllPoints()
    f.list:SetPoint("TOPLEFT", 0, -y)
    f.list:SetVisible(math.floor((HEIGHT - y) / RECIPE_H))
    f.list:SetItems(hits, opened)
  end
  f.note:SetPoint("TOPLEFT", 0, -y - 4)
  f.note:Put(U.L(all > 0 and "V2_P_NO_HIT" or (any or known) and "V2_P_NO_RECIPES" or "V2_P_UNKNOWN"))
end

function Refresh(f, opened, arg)
  if opened and arg and arg.name then
    if not U.SameCharacter(arg.name, who) then
      prof, text = nil, ""
      f.find:SetText("")
    end
    who, from = arg.name, arg.from or "guild"
  end
  if opened then D.LoadRecipes() end
  local m = who and D.Member(who)
  f.gone:SetShown(m == nil)
  f.card:SetShown(m ~= nil)
  f.by:SetShown(m ~= nil)
  if not m then
    for _, part in ipairs({ f.say, f.role, f.edit, f.by, f.side, f.recipes, f.find, f.list, f.note, f.tiles[1], f.tiles[2] }) do part:Hide() end
    for _, b in ipairs({ f.chars, f.jobs, f.news }) do b.Put({}, 0, 0) end
    return
  end
  who = m.name
  FillHeader(f, m)
  FillLeft(f, m, opened)
  local y = f.chars.Put(D.Characters(who), TOP, 4, opened)
  y = f.jobs.Put(D.MemberJobs(who), y, 3, opened)
  f.news.Put(D.MemberNews(who), y, math.floor((HEIGHT - y - 28) / NEWS_H), opened)
end

Window:AddPage("profile", { title = "V2_P_TITLE", build = Build, refresh = Refresh, nav = "guild" })
