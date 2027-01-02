-- Workshop, tab "orders": list with filters and who crafts what.
local GR = AngryMurlocs
local U, D, W = GR.Util, GR.Data, GR.Widgets
local C = GR.Style.Color
local Window = GR:GetModule("Window")

local filter = { filter = "open", prof = nil }
local Refresh

function D.ProfChoices()
  local out = { { false, U.L("V2_ALL_PROFS") } }
  for _, key in ipairs(D.RecipeProfs()) do out[#out + 1] = { key, D.ProfName(key) } end
  return out
end

local function MakeCrafter(row)
  row.hover = W.Fill(row, C.row)
  row.hover:Hide()
  row.name = W.Text(row, "bold", 16)
  row.name:SetPoint("TOPLEFT", 0, -10)
  row.name:SetWidth(210)
  row.skill = W.Text(row, "text", 15, C.muted)
  row.skill:SetPoint("TOPLEFT", 0, -33)
  row.skill:SetWidth(210)
  local line = W.Line(row)
  line:SetPoint("BOTTOMLEFT")
  line:SetPoint("BOTTOMRIGHT")
  row:SetScript("OnEnter", function(self)
    if not self.can then return end
    self.hover:Show()
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(U.L("V2_WHISPER"), 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function(self)
    self.hover:Hide()
    GameTooltip:Hide()
  end)
end

local function FillCrafter(row, m)
  row.name:Put(m.display)
  row.name:SetAlpha(m.online and 1 or 0.65)
  local text = string.format("%s, %d", m.prof, m.skill)
  row.skill:Put(m.online and text or text .. ", " .. U.L("V2_OFFLINE"))
  row.can = m.online and not m.isSelf
  row:SetScript("OnClick", function() if row.can then U.OpenWhisper(m.name) end end)
end

local function Build(f)
  local a = CreateFrame("Frame", nil, f)
  a:SetSize(284, 44)
  a:SetPoint("TOPLEFT", 0, -56)
  f.filter = W.Choices(a, { { "open", U.L("V2_JOBS_OPEN"), 82 }, { "mine", U.L("V2_JOBS_MINE"), 84 },
    { "done", U.L("V2_JOBS_DONE"), 102 } }, function(v) filter.filter = v Refresh(f, true) end)
  f.prof = W.Dropdown(f, 256, function(v) filter.prof = v or nil Refresh(f, true) end)
  f.prof:SetPoint("TOPLEFT", 292, -56)
  f.list = W.List(f, 564, 98, 5, function(row)
    row.card = GR.JobCard.Make(row, 548, 90)
    row.card:SetPoint("TOPLEFT")
  end, function(row, job) GR.JobCard.Fill(row.card, job) end)
  f.list.step = 1
  f.list:SetPoint("TOPLEFT", 0, -112)
  f.empty = W.Text(f, "text", 17, C.muted)
  f.empty:SetPoint("TOPLEFT", 0, -120)
  f.empty:SetWidth(520)
  f.empty:SetWordWrap(true)
  f.who = W.Text(f, "bold", 20)
  f.who:SetPoint("TOPLEFT", 592, -66)
  f.who:SetWidth(236)
  f.who:Put(U.L("V2_WHO_CRAFTS"))
  f.crafters = W.List(f, 236, 66, 7, MakeCrafter, FillCrafter)
  f.crafters.step = 1
  f.crafters:SetPoint("TOPLEFT", 592, -104)
  f.nobody = W.Text(f, "text", 16, C.muted)
  f.nobody:SetPoint("TOPLEFT", 592, -112)
  f.nobody:SetWidth(230)
  f.nobody:SetWordWrap(true)
  f.nobody:Put(U.L("V2_WHO_CRAFTS_NONE"))
end

function Refresh(f, opened)
  f.filter:Select(filter.filter)
  f.prof:SetChoices(D.ProfChoices())
  f.prof:Select(filter.prof or false)
  local jobs = D.Jobs(filter)
  f.list:SetItems(jobs, opened)
  f.empty:SetShown(#jobs == 0)
  f.empty:Put(not D.Ready() and U.L("V2_NO_GUILD") or filter.prof and U.L("V2_JOBS_NONE_PROF")
    or U.L("V2_JOBS_NONE_" .. filter.filter:upper()))
  local people = D.Crafting(filter.prof)
  f.crafters:SetItems(people, opened)
  f.nobody:SetShown(#people == 0)
end

GR.Workshop.AddView("orders", { title = "V2_NAV_WORKSHOP", tab = "orders", build = Build, refresh = Refresh })
