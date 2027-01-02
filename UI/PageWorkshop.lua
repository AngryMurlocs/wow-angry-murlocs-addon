-- Workshop page: the tabs "orders" and "recipes" plus the views reached from there.
-- Views register with Shop.AddView(id, { title, tab, build(frame), refresh(frame, opened, arg) }).
local GR = AngryMurlocs
local U, W = GR.Util, GR.Widgets
local Window = GR:GetModule("Window")
local Shop = {}
GR.Workshop = Shop

local views, current = {}, "orders"
local page

function Shop.AddView(id, view) views[id] = view end

local function Refresh(f, opened, arg)
  if opened then current = arg and views[arg.view] and arg.view or "orders" end
  local view = views[current]
  if not view.frame then
    view.frame = CreateFrame("Frame", nil, f)
    view.frame:SetAllPoints()
    view.build(view.frame)
  end
  for id, v in pairs(views) do
    if v.frame then v.frame:SetShown(id == current) end
  end
  f.head:SetShown(view.tab ~= nil)
  if view.tab then f.tabs:Select(view.tab) end
  Window:SetTitle(U.L(view.title))
  view.refresh(view.frame, opened, arg or {})
end

function Shop.Go(id, arg)
  arg = arg or {}
  arg.view = id
  Refresh(page, true, arg)
end

local function Build(f)
  page = f
  f.head = CreateFrame("Frame", nil, f)
  f.head:SetSize(Window.PAGE_W, 44)
  f.head:SetPoint("TOPLEFT")
  f.tabs = W.Choices(f.head, { { "orders", U.L("V2_TAB_ORDERS"), 120 }, { "recipes", U.L("V2_TAB_RECIPES"), 110 } }, Shop.Go)
  local new = W.Button(f.head, 190, 44, "green")
  new:SetPoint("TOPRIGHT")
  new.label:Put(U.L("V2_NEW_TITLE"))
  new:SetScript("OnClick", function() Shop.Go("new") end)
  Shop.newButton = new
end

Window:AddPage("workshop", { title = "V2_NAV_WORKSHOP", build = Build, refresh = Refresh })
return Shop
