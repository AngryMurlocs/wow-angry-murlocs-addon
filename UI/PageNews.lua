-- "What is new?": the changes of each version, and the hint about them on the overview.
local GR = AngryMurlocs
local U, D, S, W = GR.Util, GR.Data, GR.Style, GR.Widgets
local C = S.Color
local Window = GR:GetModule("Window")

local ROW_H, ROWS = 60, 9
local from = "start"

-- Version the hint is about, or nil when it was seen already.
function D.UnseenVersion()
  for _, v in ipairs(GR.WhatsNew) do
    if v.version == GR.db.newsSeen then return nil end
    if not v.quiet then return v.version end
  end
end

function D.NewsSeen()
  GR.db.newsSeen = GR.WhatsNew[1].version
end

local function Items()
  local lang, out = GetLocale() == "deDE" and "de" or "en", {}
  for _, v in ipairs(GR.WhatsNew) do
    out[#out + 1] = { version = v.version }
    for _, e in ipairs(v) do
      out[#out + 1] = { icon = e.icon, title = e[lang][1], text = e[lang][2], page = e.page, tab = e.tab }
    end
  end
  return out
end

local function MakeRow(row)
  row.back = W.Fill(row, C.row, "Round")
  row.back:Hide()
  row.version = W.Text(row, "bold", 22)
  row.version:SetPoint("LEFT", 0, -4)
  row.icon = W.Icon(row, "Start", 36)
  row.icon:SetPoint("LEFT", 12, 0)
  row.title = W.Text(row, "bold", 17)
  row.title:SetPoint("TOPLEFT", 64, -9)
  row.text = W.Text(row, "text", 16, C.muted)
  row.text:SetPoint("TOPLEFT", 64, -32)
  row.text:SetWidth(720)
  row.go = W.Icon(row, "Rechts", 18)
  row.go:SetPoint("RIGHT", -14, 0)
  row:SetScript("OnEnter", function(self) self.back:SetShown(self.item.page ~= nil) end)
  row:SetScript("OnLeave", function(self) self.back:Hide() end)
  row:SetScript("OnClick", function(self)
    local item = self.item
    if not item.page then return end
    Window:Show(item.page)
    if item.tab then GR.Options.Tab(item.tab) end
  end)
end

local function FillRow(row, item)
  row.item = item
  local entry = item.version == nil
  row.version:SetShown(not entry)
  for _, part in ipairs({ row.icon, row.title, row.text }) do part:SetShown(entry) end
  row.go:SetShown(item.page ~= nil)
  if not entry then
    row.version:Put(string.format(U.L("V2_WN_VERSION"), item.version))
    return
  end
  W.SetIcon(row.icon, item.icon)
  row.title:Put(item.title)
  row.text:Put(item.text)
end

local function Build(f)
  local back = W.Button(f, 110, 44)
  back:SetPoint("TOPLEFT")
  back.label:Put(U.L("V2_SETUP_BACK"))
  back:SetScript("OnClick", function() Window:Show(from, nil, true) end)
  f.list = W.List(f, 828, ROW_H, ROWS, MakeRow, FillRow)
  f.list:SetPoint("TOPLEFT", 0, -52)
end

local function Refresh(f, opened, arg)
  if not opened then return end
  from = arg and arg.from or "start"
  D.NewsSeen()
  f.list:SetItems(Items(), true)
end

Window:AddPage("news", { title = "V2_WN_TITLE", build = Build, refresh = Refresh })
