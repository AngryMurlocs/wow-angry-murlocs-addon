-- Wanted: list of players who killed guild members, and the poster of the chosen one.
local GR = AngryMurlocs
local U, D, S, W = GR.Util, GR.Data, GR.Style, GR.Widgets
local C = S.Color
local Window = GR:GetModule("Window")

local LIST_W, POSTER_W, VICTIMS = 484, 320, 3
local opts = { text = "", sort = "level" }
local picked, view
local Refresh

local function Rank(w) return U.L("WANTED_RANK_" .. w.rank) end

local function Make(row)
  local card = CreateFrame("Button", nil, row)
  card:SetSize(LIST_W - 16, 60)
  card:SetPoint("TOPLEFT")
  W.Fill(card, C.row, "Round")
  row.card = card
  row.chosen = W.Fill(card, C.blood, "Round", "BORDER")
  row.hover = W.Fill(card, C.white, "Round", "ARTWORK")
  W.Paint(row.hover, C.white, 0.05)
  row.hover:Hide()
  row.name = W.Text(card, "bold", 18)
  row.name:SetPoint("TOPLEFT", 16, -7)
  row.name:SetWidth(280)
  row.sub = W.Text(card, "text", 15, C.cream)
  row.sub:SetPoint("TOPLEFT", 16, -32)
  row.sub:SetWidth(310)
  row.rank = W.Text(card, "bold", 16, C.cream, "RIGHT")
  row.rank:SetPoint("TOPRIGHT", -16, -8)
  row.kills = W.Text(card, "text", 15, C.cream, "RIGHT")
  row.kills:SetPoint("TOPRIGHT", -16, -32)
  card:SetScript("OnEnter", function() row.hover:Show() end)
  card:SetScript("OnLeave", function() row.hover:Hide() end)
end

local function Fill(row, w)
  row.chosen:SetShown(w.key == picked)
  row.name:Put(w.display)
  local seen = w.seen and string.format(U.L("V2_WANTED_SEEN"), D.Ago(w.seen.at)) or U.L("V2_WANTED_UNSEEN")
  row.sub:Put(w.class and w.class .. ", " .. seen or seen)
  row.rank:Put(Rank(w))
  row.kills:Put(D.Kills(w.kills))
  row.card:SetScript("OnClick", function()
    picked = w.key
    Refresh(view, false)
  end)
end

-- One centred line of the poster.
local function Line(p, y, kind, size, color)
  local t = W.Text(p, kind, size, color or C.ink, "CENTER")
  t:SetPoint("TOP", 0, y)
  t:SetWidth(POSTER_W - 36)
  return t
end

local function BuildPoster(f)
  local p = CreateFrame("Frame", nil, f)
  p:SetSize(POSTER_W, Window.PAGE_H)
  p:SetPoint("TOPRIGHT")
  W.Fill(p, C.paper, "Round")
  f.poster = p
  Line(p, -16, "head", 42, C.blood):Put(U.L("V2_POSTER_TITLE"))
  local back = CreateFrame("Frame", nil, p)
  back:SetSize(116, 110)
  back:SetPoint("TOP", 0, -72)
  W.Fill(back, C.sand)
  local face = back:CreateTexture(nil, "ARTWORK")
  face:SetAllPoints()
  face:SetTexture(S.Texture("Gesucht"), nil, nil, "TRILINEAR")
  p.name = Line(p, -192, "bold", 23)
  p.class = Line(p, -221, "text", 16)
  p.rank = Line(p, -243, "bold", 16, C.blood)
  p.seenTitle = Line(p, -278, "text", 15)
  p.seen = Line(p, -297, "bold", 16)
  p.by = Line(p, -318, "text", 14)
  p.killTitle = Line(p, -349, "text", 15)
  p.kill = Line(p, -368, "bold", 16)
  p.where = Line(p, -389, "text", 14)
  p.victimsTitle = Line(p, -420, "text", 15)
  p.victimsTitle:Put(U.L("V2_POSTER_VICTIMS"))
  p.victims = {}
  for i = 1, VICTIMS + 1 do p.victims[i] = Line(p, -439 - (i - 1) * 19, i > VICTIMS and "text" or "bold", 15) end
  p.why = Line(p, -522, "text", 14)
  p.map = W.Button(p, POSTER_W - 48, 42, "blood")
  p.map:SetPoint("BOTTOM", 0, 16)
  p.map.label:Put(U.L("V2_POSTER_MAP"))
  p.map:SetScript("OnClick", function()
    if D.WantedOnMap(picked) then Window:Hide() else Refresh(f, false) end
  end)
end

-- The age stands beside the title, so a long place or name has its line to itself.
local function Headed(title, line, key, what, at)
  title:Put(what and U.L(key) .. " " .. D.Ago(at) or U.L(key))
  line:Put(what or D.Ago(at))
end

local function FillPoster(p, w)
  p.name:Put(w.display)
  p.class:Put(w.class or U.L("V2_CLASS_UNKNOWN"))
  p.rank:Put(Rank(w) .. ", " .. D.Kills(w.kills))
  if w.seen then
    Headed(p.seenTitle, p.seen, "V2_POSTER_SEEN", w.seen.zone, w.seen.at)
  else
    p.seenTitle:Put(U.L("V2_POSTER_SEEN"))
    p.seen:Put(U.L("V2_POSTER_NEVER"))
  end
  p.by:Put(w.seen and w.seen.by and string.format(U.L("V2_POSTER_BY"), w.seen.by) or "")
  local k = w.kill
  if k then
    Headed(p.killTitle, p.kill, "V2_POSTER_KILL", k.victim, k.at)
  else
    p.killTitle:Put(U.L("V2_POSTER_KILL"))
    p.kill:Put(U.L("V2_POSTER_KILL_UNKNOWN"))
  end
  p.where:Put(k and k.zone or "")
  p.victimsTitle:SetShown(#w.victims > 0)
  for i, t in ipairs(p.victims) do
    local v = i <= VICTIMS and w.victims[i]
    t:Put(v and string.format("%s: %d", v.name, v.n) or "")
  end
  local more = #w.victims - VICTIMS
  if more > 0 then
    p.victims[VICTIMS + 1]:Put(more == 1 and U.L("V2_POSTER_MORE_ONE") or string.format(U.L("V2_POSTER_MORE"), more))
  end
  p.map:SetActive(w.canMap)
  p.why:Put(w.whyNot and U.L(w.whyNot) or "")
end

local function Build(f)
  view = f
  f.find = W.Input(f, LIST_W - 308, U.L("V2_WANTED_FIND"), function(text)
    if text == opts.text then return end
    opts.text = text
    Refresh(f, false)
    f.list:ScrollTo(0)
  end)
  f.find:SetPoint("TOPLEFT")
  local a = CreateFrame("Frame", nil, f)
  a:SetSize(284, 44)
  a:SetPoint("TOPLEFT", LIST_W - 300, -1)
  f.sort = W.Choices(a, { { "level", U.L("V2_SORT_DANGER"), 132 }, { "seen", U.L("V2_SORT_SEEN"), 144 } },
    function(v) opts.sort = v Refresh(f, false) f.list:ScrollTo(0) end)
  f.list = W.List(f, LIST_W, 68, 8, Make, Fill)
  f.list.step = 1
  f.list:SetPoint("TOPLEFT", 0, -58)
  f.empty = W.Text(f, "text", 17, C.muted)
  f.empty:SetPoint("TOPLEFT", 0, -68)
  f.empty:SetWidth(460)
  f.empty:SetWordWrap(true)
  BuildPoster(f)
end

function Refresh(f, opened, arg)
  local goal = opened and arg and arg.name
  if goal then
    picked, opts.text, opts.sort = goal, "", "level"
    f.find:SetText("")
  end
  f.sort:Select(opts.sort)
  local list, all = D.WantedList(opts)
  local at
  for i, w in ipairs(list) do
    if w.key == picked then at = i end
  end
  if not at then picked = list[1] and list[1].key end
  f.list:SetItems(list, opened)
  if goal and at then f.list:ScrollTo(at - 4) end
  f.empty:SetShown(#list == 0)
  f.empty:Put(not D.Ready() and U.L("V2_NO_GUILD") or U.L(all == 0 and "V2_WANTED_NONE" or "V2_WANTED_NO_HIT"))
  local one = D.WantedOne(picked)
  f.poster:SetShown(one ~= nil)
  if one then FillPoster(f.poster, one) end
end

Window:AddPage("wanted", { title = "V2_NAV_WANTED", build = Build, refresh = Refresh })
