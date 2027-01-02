-- Hit list of the search box in the header.
local GR = AngryMurlocs
local U, D, S, W = GR.Util, GR.Data, GR.Style, GR.Widgets
local C = S.Color
local Window = GR:GetModule("Window")

local text, last = "", nil

local function Make(row)
  row.card = CreateFrame("Button", nil, row)
  row.card:SetSize(812, 64)
  row.card:SetPoint("TOPLEFT")
  W.Fill(row.card, C.row, "Round")
  row.hover = W.Fill(row.card, C.white, "Round", "BORDER")
  W.Paint(row.hover, C.white, 0.05)
  row.hover:Hide()
  row.icon = W.Picture(row.card, 40)
  row.icon:SetPoint("LEFT", 12, 0)
  row.symbol = W.Icon(row.card, "Gilde", 34)
  row.symbol:SetPoint("LEFT", 18, 0)
  row.title = W.Text(row.card, "bold", 18)
  row.title:SetPoint("TOPLEFT", 66, -9)
  row.title:SetWidth(560)
  row.sub = W.Text(row.card, "text", 15, C.muted)
  row.sub:SetPoint("TOPLEFT", 66, -35)
  row.sub:SetWidth(560)
  row.where = W.Text(row.card, "text", 15, C.muted, "RIGHT")
  row.where:SetPoint("RIGHT", -16, 0)
  row.card:SetScript("OnEnter", function() row.hover:Show() end)
  row.card:SetScript("OnLeave", function() row.hover:Hide() end)
  W.ItemTip(row.card)
end

local function Fill(row, hit)
  row.icon:SetShown(hit.icon ~= nil)
  row.symbol:SetShown(hit.icon == nil)
  if hit.icon then
    row.icon:SetTexture(hit.icon)
  else
    W.SetIcon(row.symbol, hit.symbol or "Werkstatt")
  end
  row.card:SetTip(hit.itemId, hit.recipeId)
  row.title:Put(hit.title)
  row.sub:Put(hit.sub)
  row.where:Put(hit.where)
  row.card:SetScript("OnClick", function() Window:Show(hit.page, hit.arg) end)
end

local function Build(f)
  f.list = W.List(f, 828, 70, 8, Make, Fill)
  f.list:SetPoint("TOPLEFT")
  f.none = W.Text(f, "text", 18, C.muted)
  f.none:SetPoint("TOPLEFT", 0, -8)
end

local function Refresh(f, opened, arg)
  if type(arg) == "string" then text = arg end
  local hits = D.Search(text)
  f.list:SetItems(hits, opened or last ~= text)
  last = text
  f.none:SetShown(#hits == 0)
  f.none:Put(string.format(U.L("V2_SEARCH_NONE"), text))
end

Window:AddPage("search", { title = "V2_SEARCH", build = Build, refresh = Refresh })
