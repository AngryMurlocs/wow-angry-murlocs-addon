-- One order as a card: picture, title, who for, progress, button.
local GR = AngryMurlocs
local U, D, W = GR.Util, GR.Data, GR.Widgets
local C = GR.Style.Color
local Window = GR:GetModule("Window")
local Card = {}
GR.JobCard = Card

function Card.Make(parent, width, height)
  local card = CreateFrame("Button", nil, parent)
  card:SetSize(width, height)
  W.Fill(card, C.row, "Round")
  card.hover = W.Fill(card, C.white, "Round", "BORDER")
  W.Paint(card.hover, C.white, 0.05)
  card.hover:Hide()
  card.icon = W.Picture(card, 48)
  card.icon:SetPoint("LEFT", 14, 0)
  local top = (98 - height) / 2
  card.title = W.Text(card, "bold", 18)
  card.title:SetPoint("TOPLEFT", 76, top - 11)
  card.title:SetWidth(width - 222)
  card.by = W.Text(card, "text", 15, C.muted)
  card.by:SetPoint("TOPLEFT", 76, top - 35)
  card.by:SetWidth(width - 222)
  card.bar = W.Bar(card, width - 312)
  card.bar:SetPoint("TOPLEFT", 76, top - 69)
  card.count = W.Text(card, "text", 15)
  card.count:SetPoint("TOPLEFT", 86 + width - 312, top - 63)
  card.button = W.Button(card, 118, 46)
  card.button:SetPoint("RIGHT", -14, 0)
  card:SetScript("OnEnter", function(self) self.hover:Show() end)
  card:SetScript("OnLeave", function(self) self.hover:Hide() end)
  W.ItemTip(card)
  return card
end

-- from: page the detail view returns to
function Card.Fill(card, job, from)
  local function Open() Window:Show("workshop", { view = "job", id = job.id, from = from }) end
  card.title:Put(job.title)
  local by = job.own and U.L("V2_JOB_OWN")
    or string.format(U.L(job.give and "V2_JOB_FROM" or "V2_JOB_FOR"), job.by)
  card.by:Put(job.raid and string.format(U.L("V2_JOB_RAID"), by) or by)
  card:SetTip(job.itemId, job.recipeId)
  card.icon:SetTexture(job.icon or 134400)
  card.bar:SetShown(job.need ~= nil)
  card.count:SetShown(job.need ~= nil)
  if job.need then
    card.bar:Set(job.have, job.need)
    card.count:Put(string.format(U.L("V2_JOB_COUNT"), job.have, job.need))
  end
  local b = card.button
  if job.pledged > 0 and not job.closed then
    b:SetLook("done")
    b.label:Put(U.L("V2_JOB_PLEDGED"))
  elseif job.offer then
    b:SetLook("green")
    b.label:Put(string.format(U.L("V2_JOB_GIVE"), job.offer))
  else
    b:SetLook("dark")
    b.label:Put(U.L("V2_JOB_VIEW"))
  end
  b:SetScript("OnClick", function()
    if not job.offer then return Open() end
    Window:Join(function()
      if not D.Pledge(job.id, job.itemId, job.offer) then U.Print(U.L("V2_PLEDGE_FAILED")) end
      Window:Changed()
    end)
  end)
  card:SetScript("OnClick", Open)
end

return Card
