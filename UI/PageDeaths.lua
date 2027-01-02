-- The last deaths of the guild: who, by what, where. Opened from the notification and the overview.
local GR = AngryMurlocs
local U, D, S, W = GR.Util, GR.Data, GR.Style, GR.Widgets
local C = S.Color
local Window = GR:GetModule("Window")

local ROW_H, ROWS = 76, 7
local picked -- id of the death the click came from

local function Make(row)
  local card = CreateFrame("Button", nil, row)
  row.card = card
  card:SetSize(812, 68)
  card:SetPoint("TOPLEFT")
  W.Fill(card, C.row, "Round")
  row.chosen = W.Fill(card, C.hover, "Round", "BORDER")
  local icon = W.Icon(card, "Tod", 32)
  icon:SetPoint("LEFT", 14, 0)
  row.name = W.Text(card, "bold", 18)
  row.name:SetPoint("TOPLEFT", 60, -10)
  row.name:SetWidth(210)
  row.when = W.Text(card, "text", 15, C.muted)
  row.when:SetPoint("TOPLEFT", 60, -37)
  row.how = W.Text(card, "text", 16)
  row.how:SetPoint("TOPLEFT", 284, -11)
  row.how:SetWidth(296)
  row.zone = W.Text(card, "text", 15, C.muted)
  row.zone:SetPoint("TOPLEFT", 284, -37)
  row.zone:SetWidth(296)
  row.map = W.Button(card, 90, 40, "dark", 15)
  row.map:SetPoint("RIGHT", -12, 0)
  row.map.label:Put(U.L("V2_OPT_TAB_MAP"))
  row.wanted = W.Button(card, 100, 40, "dark", 15)
  row.wanted:SetPoint("RIGHT", -110, 0)
  row.wanted.label:Put(U.L("V2_NAV_WANTED"))
end

local function Fill(row, d)
  row.chosen:SetShown(d.id ~= nil and d.id == picked)
  row.name:Put(d.display)
  row.when:Put(D.Ago(d.at))
  row.how:Put(d.how)
  row.zone:Put(d.zone or "")
  row.card:SetScript("OnClick", function()
    if d.name then Window:Show("profile", { name = d.name, from = "deaths" }) end
  end)
  row.map:SetShown(d.mapId ~= nil)
  row.map:SetScript("OnClick", function() D.OpenMap(d.mapId) end)
  row.wanted:SetShown(d.wanted ~= nil)
  row.wanted:SetScript("OnClick", function() Window:Show("wanted", { name = d.wanted }) end)
end

local function Build(f)
  f.list = W.List(f, 828, ROW_H, ROWS, Make, Fill)
  f.list:SetPoint("TOPLEFT")
  f.empty = W.Text(f, "text", 18, C.muted, "CENTER")
  f.empty:SetPoint("TOP", 0, -200)
  f.empty:Put(U.L("V2_DEATHS_EMPTY"))
  local hint = W.Text(f, "text", 15, C.muted)
  hint:SetPoint("TOPLEFT", 0, -ROW_H * ROWS - 14)
  hint:Put(U.L("V2_DEATHS_HINT"))
end

local function Refresh(f, opened, arg)
  if opened then picked = arg and arg.id end
  local all = D.Deaths()
  f.list:SetItems(all, opened)
  if opened and picked then
    for i, d in ipairs(all) do if d.id == picked then f.list:ScrollTo(i - 2) end end
  end
  f.empty:SetShown(#all == 0)
end

Window:AddPage("deaths", { title = "V2_TITLE_DEATHS", build = Build, refresh = Refresh })
