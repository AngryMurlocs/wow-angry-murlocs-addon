-- Guild list: who is there, rank, role, where, professions with skill, whisper.
local GR = AngryMurlocs
local U, D, S, W = GR.Util, GR.Data, GR.Style, GR.Widgets
local C = S.Color
local Window = GR:GetModule("Window")

local X = { role = 4, name = 54, zone = 258, prof = 398, say = 766 }
local PROF_W = 184
local ROW_H, ROWS = 62, 8
local filter = { online = true, role = nil }
local ROLE_ICON = { TANK = "Tank", HEAL = "Heiler", DPS = "Schaden" }
local MAX_SKILL = 300

-- Everything about one member, also what has no room in the row.
local function Tip(row)
  local m = row.member
  if not m then return end
  GameTooltip:SetOwner(row, "ANCHOR_CURSOR_RIGHT", 16, 0)
  GameTooltip:SetText(m.display, S.ClassText(m.classFile))
  if m.rank then GameTooltip:AddLine(m.rank, 1, 1, 1) end
  if m.main then GameTooltip:AddLine(string.format(U.L("V2_TWINK_OF"), m.main), 1, 1, 1) end
  local role = D.RoleText(m)
  if role then GameTooltip:AddLine(role, 1, 1, 1) end
  for _, list in ipairs({ m.profs.main, m.profs.side }) do
    for _, p in ipairs(list) do
      GameTooltip:AddDoubleLine(p.spec and p.name .. " (" .. p.spec .. ")" or p.name, tostring(p.skill),
        C.muted[1], C.muted[2], C.muted[3], 1, 1, 1)
    end
  end
  GameTooltip:Show()
end

local function MakeRow(row)
  row.hover = W.Fill(row, C.row)
  row.hover:Hide()
  row.roleIcon = W.Icon(row, "Tank", 28)
  row.roleIcon:SetPoint("LEFT", X.role, 0)
  row.role2 = W.Icon(row, "Tank", 18)
  row.role2:SetPoint("LEFT", X.role + 28, -10)
  row.name = W.Text(row, "bold", 17)
  row.name:SetPoint("TOPLEFT", X.name, -10)
  row.name:SetWidth(196)
  row.rank = W.Text(row, "text", 14, C.muted)
  row.rank:SetPoint("TOPLEFT", X.name, -33)
  row.rank:SetWidth(196)
  row.zone = W.Text(row, "text", 16)
  row.zone:SetPoint("TOPLEFT", X.zone, -11)
  row.zone:SetWidth(132)
  row.level = W.Text(row, "text", 14, C.muted)
  row.level:SetPoint("TOPLEFT", X.zone, -33)
  row.profs = {}
  for i = 1, 2 do
    local x = X.prof + (i - 1) * PROF_W
    local p = { icon = W.Picture(row, 32), name = W.Text(row, "text", 15), skill = W.Text(row, "text", 14, C.muted) }
    p.icon:SetPoint("LEFT", x, 0)
    p.name:SetPoint("TOPLEFT", x + 40, -11)
    p.name:SetWidth(138)
    p.skill:SetPoint("TOPLEFT", x + 40, -33)
    p.skill:SetWidth(138)
    row.profs[i] = p
  end
  row.say = W.Button(row, 42, 42, "dark")
  row.say:SetPoint("LEFT", X.say, 0)
  row.say.tip = U.L("V2_WHISPER")
  W.Icon(row.say, "Sprechen", 26):SetPoint("CENTER")
  local line = W.Line(row)
  line:SetPoint("BOTTOMLEFT")
  line:SetPoint("BOTTOMRIGHT")
  row:SetScript("OnEnter", function(self) self.hover:Show() Tip(self) end)
  row:SetScript("OnLeave", function(self) self.hover:Hide() GameTooltip:Hide() end)
  row:SetScript("OnClick", function(self) Window:Show("profile", { name = self.member.name, from = "guild" }) end)
end

local function FillRow(row, m)
  row.member = m
  row.name:Put(m.display)
  row.name:Color(S.ClassText(m.classFile))
  row.name:SetAlpha(m.online and 1 or 0.65)
  local rank = m.rank or ""
  if m.main then
    rank = string.format(U.L(rank == "" and "V2_TWINK_OF" or "V2_RANK_TWINK"), rank == "" and m.main or rank, m.main)
  end
  row.rank:Put(rank)
  local place = m.zone or ""
  if not m.online then place = m.lastOnline and D.AgoHours(m.lastOnline) or U.L("V2_OFFLINE") end
  row.zone:Put(place)
  local c = m.online and C.cream or C.muted
  row.zone:Color(c[1], c[2], c[3])
  row.level:Put(m.level and string.format(U.L("V2_GUILD_LEVEL"), m.level) or "")
  row.roleIcon:SetShown(m.role ~= "")
  if m.role ~= "" then W.SetIcon(row.roleIcon, ROLE_ICON[m.role]) end
  row.role2:SetShown(m.role2 ~= "")
  if m.role2 ~= "" then W.SetIcon(row.role2, ROLE_ICON[m.role2]) end
  for i, show in ipairs(row.profs) do
    local p = m.profs.main[i]
    show.icon:SetShown(p ~= nil)
    if p then show.icon:SetTexture(D.ProfIcon(p.key)) end
    show.name:Put(p and p.name or "")
    local color = p and p.skill >= MAX_SKILL and "|cff9acb2b" or "|cfff6e6c6"
    show.skill:Put(p and color .. p.skill .. "|r" .. (p.spec and "  " .. p.spec or "") or "")
  end
  row.say:SetShown(m.online == true and not m.isSelf)
  row.say:SetScript("OnClick", function() U.OpenWhisper(m.name) end)
end

local function Refresh(f, opened)
  local members = D.Members(filter)
  f.online:Select(filter.online)
  f.roles:Select(filter.role)
  f.list:SetItems(members, opened)
  f.empty:SetShown(#members == 0)
  f.empty:Put(not D.Ready() and U.L("V2_NO_GUILD") or filter.role and U.L("V2_GUILD_EMPTY_ROLE")
    or U.L("V2_ONLINE_LOADING"))
  local mine = GR:GetModule("People"):Mine()
  f.mine.label:Put(mine.role == "" and mine.main == "" and U.L("V2_MY_ROLE_SET") or U.L("V2_MY_ROLE_EDIT"))
  f.mine:SetActive(D.Ready())
end

local function Build(f)
  local a = CreateFrame("Frame", nil, f)
  a:SetSize(180, 44)
  a:SetPoint("TOPLEFT")
  f.online = W.Choices(a, { { true, U.L("V2_FILTER_ONLINE"), 82 }, { false, U.L("V2_FILTER_ALL"), 62 } },
    function(v) filter.online = v Refresh(f, true) end)
  local b = CreateFrame("Frame", nil, f)
  b:SetSize(310, 44)
  b:SetPoint("TOPLEFT", 182, 0)
  f.roles = W.Choices(b, { { "TANK", U.L("V2_ROLE_TANK"), 74 }, { "HEAL", U.L("V2_ROLE_HEAL"), 82 },
    { "DPS", U.L("V2_ROLE_DPS"), 98 } },
    function(v) filter.role = filter.role ~= v and v or nil Refresh(f, true) end)
  f.mine = W.Button(f, 190, 44, "green")
  f.mine:SetPoint("TOPRIGHT")
  f.mine:SetScript("OnClick", function() GR.Setup.Edit() end)

  for _, h in ipairs({ { "name", "V2_COL_NAME" }, { "zone", "V2_COL_ZONE" }, { "prof", "V2_COL_PROF" } }) do
    local t = W.Text(f, "bold", 14, C.muted)
    t:SetPoint("TOPLEFT", X[h[1]], -60)
    t:Put(U.L(h[2]))
  end
  local line = W.Line(f, C.hover)
  line:SetPoint("TOPLEFT", 0, -87)
  line:SetPoint("TOPRIGHT", -16, -87)
  f.list = W.List(f, 828, ROW_H, ROWS, MakeRow, FillRow)
  f.list:SetPoint("TOPLEFT", 0, -88)
  f.empty = W.Text(f, "text", 18, C.muted, "CENTER")
  f.empty:SetPoint("TOP", 0, -200)
end

Window:AddPage("guild", { title = "V2_NAV_GUILD", build = Build, refresh = Refresh })
