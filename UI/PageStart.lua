-- Overview: who is online, where help is needed, what is new.
local GR = AngryMurlocs
local U, D, S, W = GR.Util, GR.Data, GR.Style, GR.Widgets
local C = S.Color
local Window = GR:GetModule("Window")

local Start = {}
GR.Start = Start

local JOBS, NEWS = 4, 5
local CARD = 102 -- height of the card "set up your character" with its gap; one job and one news less fit then
local NEWS_ICON = {
  lvl = "Auf", death = "Tod", sight = "Wanted", wanted = "Wanted", job = "Werkstatt", bank = "Bank", gold = "Bank",
}

local function NewsRow(parent, i)
  local row = CreateFrame("Button", nil, parent)
  row:SetSize(268, 88)
  row:SetPoint("TOPLEFT", 560, -148 - (i - 1) * 88)
  local hover = W.Fill(row, C.row, "Round")
  hover:ClearAllPoints()
  hover:SetPoint("TOPLEFT", -8, -3)
  hover:SetPoint("BOTTOMRIGHT", 0, 3)
  hover:Hide()
  row:SetScript("OnEnter", function() hover:Show() end)
  row:SetScript("OnLeave", function() hover:Hide() end)
  row.icon = W.Icon(row, "Auf", 28)
  row.icon:SetPoint("TOPLEFT", 0, -12)
  row.text = W.Text(row, "text", 16)
  row.text:SetPoint("TOPLEFT", 36, -10)
  row.text:SetWidth(232)
  row.text:SetWordWrap(true)
  row.text:SetMaxLines(2)
  row.when = W.Text(row, "text", 14, C.muted)
  row.when:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -3)
  local line = W.Line(row)
  line:SetPoint("BOTTOMLEFT")
  line:SetPoint("BOTTOMRIGHT")
  return row
end

-- Shines until the character is set up or the card is closed.
local function BuildCard(f)
  local card = CreateFrame("Button", nil, f)
  Start.card = card
  card:SetSize(828, 86)
  card:SetPoint("TOPLEFT", 0, -109)
  W.Fill(card, C.paper, "Round")
  local ring = card:CreateTexture(nil, "BORDER")
  ring:SetTexture(S.Texture("Rahmen"))
  if ring.SetTextureSliceMargins then ring:SetTextureSliceMargins(12, 12, 12, 12) end
  W.Paint(ring, C.gold)
  local head = card:CreateTexture(nil, "ARTWORK")
  head:SetTexture(S.Texture("Head"), nil, nil, "TRILINEAR")
  head:SetSize(68, 85)
  local title = W.Text(card, "bold", 23, C.darkred)
  title:SetPoint("TOPLEFT", 104, -14)
  title:Put(U.L("V2_CARD_TITLE"))
  local text = W.Text(card, "text", 17, C.ink)
  text:SetPoint("TOPLEFT", 104, -46)
  text:SetWidth(500)
  text:Put(U.L("V2_CARD_TEXT"))
  local go = W.Button(card, 150, 46, "green")
  go:SetPoint("RIGHT", -62, 0)
  go.label:Put(U.L("V2_CARD_GO"))
  local function Open() Window:Show("setup") end
  go:SetScript("OnClick", Open)
  card:SetScript("OnClick", Open)
  local hide = W.Button(card, 32, 32, "dark")
  hide:SetPoint("RIGHT", -16, 0)
  hide.icon = W.Icon(hide, "Zu", 16)
  hide.icon:SetPoint("CENTER")
  hide.tip = U.L("V2_CARD_HIDE")
  hide:SetScript("OnClick", function()
    GR.Setup.Close()
    Window:Changed()
  end)
  local age = 0
  local function Shine(_, elapsed)
    age = age + elapsed
    local wave = 0.5 + 0.5 * math.sin(age * 3.5)
    local out = 3 + 4 * wave
    ring:SetPoint("TOPLEFT", -out, out)
    ring:SetPoint("BOTTOMRIGHT", out, -out)
    ring:SetAlpha(1 - 0.6 * wave)
    head:SetPoint("BOTTOMLEFT", 18, 2 + math.abs(math.sin(age * 2.5)) * 6)
  end
  card:SetScript("OnUpdate", Shine)
  Shine(card, 0)
end

local function Build(page)
  local head = CreateFrame("Frame", nil, page)
  head:SetSize(828, 93)
  head:SetPoint("TOPLEFT")
  W.Fill(head, C.green, "Round")
  BuildCard(page)
  -- everything below the card moves with it
  local f = CreateFrame("Frame", nil, page)
  f:SetSize(828, 602)
  page.rest = f
  f.online = W.Text(head, "bold", 25, C.onGreen)
  f.online:SetPoint("TOPLEFT", 22, -17)
  f.summary = W.Text(head, "text", 17, C.onGreen)
  f.summary:SetPoint("TOPLEFT", 22, -51)
  f.summary:SetWidth(600)
  local who = W.Button(head, 130, 44, "ink")
  who:SetPoint("RIGHT", -22, 0)
  who.label:Put(U.L("V2_WHO_IS_HERE"))
  who:SetScript("OnClick", function() Window:Show("guild") end)

  local left = W.Text(f, "bold", 20)
  left:SetPoint("TOPLEFT", 0, -115)
  left:Put(U.L("V2_HELP_TITLE"))
  local right = W.Text(f, "bold", 20)
  right:SetPoint("TOPLEFT", 560, -115)
  right:Put(U.L("V2_NEWS_TITLE"))
  f.jobs, f.news = {}, {}
  for i = 1, JOBS do
    f.jobs[i] = GR.JobCard.Make(f, 532, 98)
    f.jobs[i]:SetPoint("TOPLEFT", 0, -152 - (i - 1) * 108)
  end
  for i = 1, NEWS do f.news[i] = NewsRow(f, i) end
  -- first row after an update: what is new in the addon, until it was read or closed
  local hide = W.Button(f.news[1], 32, 32, "dark")
  hide:SetPoint("TOPRIGHT", -4, -8)
  hide.icon = W.Icon(hide, "Zu", 16)
  hide.icon:SetPoint("CENTER")
  hide.tip = U.L("V2_WN_HIDE")
  hide:SetScript("OnClick", function()
    D.NewsSeen()
    Window:Changed()
  end)
  f.hide = hide
  f.noJobs = W.Text(f, "text", 17, C.muted)
  f.noJobs:SetPoint("TOPLEFT", 0, -158)
  f.noJobs:SetWidth(500)
  f.noJobs:SetWordWrap(true)
  f.noJobs:Put(U.L("V2_NO_JOBS"))
  f.noNews = W.Text(f, "text", 17, C.muted)
  f.noNews:SetPoint("TOPLEFT", 560, -158)
  f.noNews:SetWidth(268)
  f.noNews:SetWordWrap(true)
  f.noNews:Put(U.L("V2_NO_NEWS"))
end

local function Refresh(page)
  local f, open = page.rest, GR.Setup.Open()
  Start.card:SetShown(open)
  f:SetPoint("TOPLEFT", 0, open and -CARD or 0)
  local less = open and 1 or 0
  local online = D.OnlineCount()
  local jobs, stats = D.Jobs({ limit = JOBS - less })
  if not D.Ready() then
    f.online:Put(U.L("V2_NO_GUILD"))
    f.summary:Put(U.L("V2_NO_GUILD_TEXT"))
  else
    f.online:Put(online == 0 and U.L("V2_ONLINE_LOADING") or online == 1 and U.L("V2_ONLINE_ONE")
      or string.format(U.L("V2_ONLINE"), online))
    local text = stats.open == 0 and U.L("V2_OPEN_NONE") or stats.open == 1 and U.L("V2_OPEN_ONE")
      or string.format(U.L("V2_OPEN"), stats.open)
    if stats.mine == 1 then text = text .. " " .. U.L("V2_MINE_ONE")
    elseif stats.mine > 1 then text = text .. " " .. string.format(U.L("V2_MINE"), stats.mine) end
    f.summary:Put(text)
  end
  for i, card in ipairs(f.jobs) do
    card:SetShown(jobs[i] ~= nil)
    if jobs[i] then GR.JobCard.Fill(card, jobs[i], "start") end
  end
  f.noJobs:SetShown(#jobs == 0)
  local unseen = D.UnseenVersion()
  local first = unseen and 1 or 0
  local news = D.News(NEWS - first - less)
  f.hide:SetShown(unseen ~= nil)
  f.news[1].text:SetWidth(unseen and 190 or 232)
  for i, row in ipairs(f.news) do
    local n = news[i - first]
    local hint = unseen ~= nil and i == 1
    row:SetShown(n ~= nil or hint)
    if hint then
      W.SetIcon(row.icon, "Glocke")
      row.text:Put("|cffffffff" .. string.format(U.L("V2_WN_HINT"), unseen) .. "|r")
      row.when:Put(U.L("V2_WN_LOOK"))
      row.when:Color(C.green[1], C.green[2], C.green[3])
      row:SetScript("OnClick", function() Window:Show("news", { from = "start" }) end)
    elseif n then
      W.SetIcon(row.icon, NEWS_ICON[n.kind])
      row.text:Put("|cffffffff" .. U.DisplayCharName(n.player) .. "|r " .. D.NewsText(n))
      row.when:Put(D.Ago(n.at))
      row.when:Color(C.muted[1], C.muted[2], C.muted[3])
      row:SetScript("OnClick", function() Window:Show(D.NewsGoal(n)) end)
    end
  end
  f.noNews:SetShown(#news == 0 and not unseen)
end

Window:AddPage("start", { title = "V2_NAV_START", build = Build, refresh = Refresh })
