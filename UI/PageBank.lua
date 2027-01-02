-- Guild bank: contents, requests, what was handed out, log. What a member sees follows the
-- rights of the game (D.TabFilter), so nothing has to be set here.
local GR = AngryMurlocs
local U, D, S, W = GR.Util, GR.Data, GR.Style, GR.Widgets
local C = S.Color
local Window = GR:GetModule("Window")

local X = { who = 12, what = 220, tab = 560, count = 690, when = 800 } -- the last two: right edge
local GREEN, RED, MUTED = "|cff9acb2b", "|cffff8a7a", "|cffbba98d"
local VERB = { deposit = GREEN, depositMoney = GREEN, withdraw = RED, withdrawMoney = RED, withdrawForTab = RED,
  repair = RED, buyTab = RED, move = MUTED }
local STATE = { open = MUTED, approved = GREEN, given = GREEN, declined = RED, canceled = MUTED }
local COIN = "Interface\\Icons\\INV_Misc_Coin_01"
local view, kind, text = "stock", "all", {}
local page, Refresh

local function L(key, ...) return select("#", ...) > 0 and string.format(U.L(key), ...) or U.L(key) end
local function Requests() return GR:GetModule("BankRequests") end
local function Items(r) return L("V2_BANK_N_ITEMS", r.count, r.name) end

-- "Tab Raid" is just "Raid" where the word already stands in front of it
local function Short(name)
  local word = L("V2_BANK_WHERE") .. " "
  return name:sub(1, #word) == word and name:sub(#word + 1):match("%S") and name:sub(#word + 1) or name
end

local function Hover(row)
  row.hover = W.Fill(row, C.row)
  row.hover:Hide()
  local line = W.Line(row)
  line:SetPoint("BOTTOMLEFT")
  line:SetPoint("BOTTOMRIGHT")
  row:SetScript("OnEnter", function(self) self.hover:Show() end)
  row:SetScript("OnLeave", function(self) self.hover:Hide() end)
  W.ItemTip(row)
end

-- Question over the page: amount and purpose, or a reason.
local ask
local function BuildAsk(f)
  ask = CreateFrame("Frame", nil, f)
  ask:SetPoint("TOPLEFT", -8, 6)
  ask:SetSize(854, 618)
  ask:SetFrameLevel(f:GetFrameLevel() + 30)
  ask:EnableMouse(true)
  W.Paint(W.Fill(ask, C.ground, "Round"), C.ground, 0.94)
  local card = CreateFrame("Frame", nil, ask)
  card:SetSize(560, 250)
  card:SetPoint("CENTER")
  W.Fill(card, C.line, "Round")
  ask.icon = W.Picture(card, 44)
  ask.icon:SetPoint("TOPLEFT", 28, -26)
  ask.title = W.Text(card, "bold", 22)
  ask.title:SetPoint("TOPLEFT", 86, -24)
  ask.title:SetWidth(446)
  ask.text = W.Text(card, "text", 16, C.muted)
  ask.text:SetPoint("TOPLEFT", 86, -53)
  ask.text:SetWidth(446)
  ask.amount = W.Stepper(card, 170)
  ask.amount:SetPoint("TOPLEFT", 28, -98)
  ask.note = W.Input(card, 322, L("V2_BANK_WHAT_FOR"), function() end, { bytes = GR.BankRequests.MAX_NOTE })
  ask.why = W.Input(card, 504, L("V2_BANK_REASON"), function() end, { bytes = GR.BankRequests.MAX_NOTE })
  ask.note:SetPoint("TOPLEFT", 210, -98)
  ask.why:SetPoint("TOPLEFT", 28, -98)
  ask.yes = W.Button(card, 240, 46, "green")
  ask.yes:SetPoint("BOTTOMLEFT", 28, 26)
  ask.no = W.Button(card, 160, 46, "dark")
  ask.no:SetPoint("LEFT", ask.yes, "RIGHT", 12, 0)
  ask.no.label:Put(L("V2_RATHER_NOT"))
  ask.no:SetScript("OnClick", function() ask:Hide() end)
  ask:Hide()
end

local function Ask(r, title, line, yes, free, fn)
  ask.icon:SetTexture(D.ItemIcon(r.item) or 134400)
  ask.title:Put(title)
  ask.text:Put(line)
  ask.amount:SetShown(free ~= nil)
  ask.note:SetShown(free ~= nil)
  ask.why:SetShown(free == nil)
  if free then ask.amount:Set(1, free, 1) end
  ask.note:SetText("")
  ask.why:SetText("")
  ask.yes.label:Put(yes)
  ask.yes:SetScript("OnClick", function()
    ask:Hide()
    fn()
  end)
  ask:Show()
  W.Settle()
end

local function Want(r)
  Ask(r, r.name, L("V2_BANK_HOW_MANY", r.free, Short(r.tabName)), L("V2_BANK_SEND"), r.free, function()
    local ok, why = Requests():Ask({ item = r.item, count = ask.amount:Get(), tab = r.tab, note = ask.note:GetText() })
    if ok then
      view = "requests"
      Refresh(page, false)
      page.requests:ScrollTo(0)
    elseif why == "many" then
      U.Print(L("V2_BANK_MANY"))
    end
  end)
end

local function Decline(r)
  Ask(r, L("V2_BANK_WANTS", r.who, r.name), L("V2_BANK_PIECES", r.count) .. ", " .. r.tabName, L("V2_BANK_DECLINE"), nil,
    function() Requests():Act(r.id, "decline", ask.why:GetText()) end)
end

local function Give(r)
  Window:Ask(L("V2_BANK_GIVE_TITLE"), L("V2_BANK_GIVE_TEXT", Items(r), r.who), L("V2_BANK_GIVE_YES"),
    function() Requests():Act(r.id, "give") end)
end

-- Contents -------------------------------------------------------------------

local function TwoLines(row, width)
  Hover(row)
  row.icon = W.Picture(row, 36)
  row.icon:SetPoint("LEFT", 12, 0)
  row.title = W.Text(row, "bold", 17)
  row.title:SetPoint("TOPLEFT", 62, -8)
  row.title:SetWidth(width)
  row.sub = W.Text(row, "text", 15, C.muted)
  row.sub:SetPoint("TOPLEFT", 62, -32)
  row.sub:SetWidth(width)
end

local function MakeStock(row)
  TwoLines(row, 470)
  row.count = W.Text(row, "bold", 17, C.cream, "RIGHT")
  row.count:SetPoint("RIGHT", -160, 0)
  row.ask = W.Button(row, 136, 40, "green")
  row.ask:SetPoint("RIGHT", -8, 0)
  row.ask.label:Put(L("V2_BANK_REQUEST"))
  row.none = W.Text(row, "text", 15, C.muted, "RIGHT")
  row.none:SetPoint("RIGHT", -12, 0)
end

local function FillStock(row, r)
  row:SetTip(r.item)
  row.icon:SetTexture(D.ItemIcon(r.item) or 134400)
  row.title:Put(r.name)
  row.sub:Put(L("V2_BANK_SEEN", r.tabName, D.Ago(r.t)) .. (r.reserved > 0 and ", " .. L("V2_BANK_RESERVED", r.reserved) or ""))
  row.count:Put(L("V2_BANK_PIECES", r.count))
  -- whoever may take it out needs nobody's permission
  row.ask:SetShown(r.free > 0 and not r.take)
  row.none:SetShown(r.free <= 0 or r.take)
  row.none:Put(L(r.take and "V2_BANK_TAKE_YOURSELF" or "V2_BANK_ALL_RESERVED"))
  row.ask:SetScript("OnClick", function() Want(r) end)
end

-- Requests -------------------------------------------------------------------

local function State(r)
  local s
  if r.s == "given" then
    s = r.by == r.giver and L("V2_BANK_S_GIVEN_ONE", r.giver) or L("V2_BANK_S_GIVEN", r.by, r.giver)
  elseif r.s == "approved" and r.todo then
    s = L("V2_BANK_S_APPROVED_TODO", r.by)
  elseif r.s == "approved" or r.s == "declined" then
    s = L("V2_BANK_S_" .. r.s:upper(), r.by) .. (r.reason and ": " .. r.reason or "")
  else
    s = L("V2_BANK_S_" .. r.s:upper())
  end
  return STATE[r.s] .. s .. "|r"
end

local function MakeRequest(row)
  TwoLines(row, 470)
  row.yes = W.Button(row, 134, 40, "green")
  row.yes:SetPoint("RIGHT", -8, 0)
  row.no = W.Button(row, 118, 40, "dark")
  row.when = W.Text(row, "text", 15, C.muted, "RIGHT")
  row.when:SetPoint("RIGHT", -12, 0)
end

local function FillRequest(row, r)
  row:SetTip(r.item)
  row.icon:SetTexture(D.ItemIcon(r.item) or 134400)
  row.title:Put(r.mine and Items(r) or L(r.closed and "V2_BANK_FOR" or "V2_BANK_WANTS", r.closed and Items(r) or r.who, r.closed and r.who or Items(r)))
  local parts = { r.tabName }
  if r.todo then parts[2] = D.Ago(r.t) end
  if r.note then parts[#parts + 1] = r.note end
  local where = table.concat(parts, ", ")
  row.sub:Put(r.todo and r.s == "open" and where or State(r) .. ", " .. where)
  row.yes:SetShown(r.todo)
  row.no:SetShown(r.todo or r.mine and not r.closed)
  row.when:SetShown(r.closed)
  row.when:Put(D.Ago(r.last))
  row.no:ClearAllPoints()
  row.no:SetPoint("RIGHT", r.todo and -150 or -8, 0)
  row.no.label:Put(L(r.todo and "V2_BANK_DECLINE" or "V2_BANK_CANCEL"))
  row.no:SetScript("OnClick", function()
    if r.todo then Decline(r) else Requests():Act(r.id, "cancel") end
  end)
  row.yes.label:Put(L(r.s == "open" and "V2_BANK_APPROVE" or "V2_BANK_GIVE"))
  row.yes:SetScript("OnClick", function()
    if r.s == "open" then Requests():Act(r.id, "approve") else Give(r) end
  end)
end

-- Log --------------------------------------------------------------------------

local function MakeLog(row)
  Hover(row)
  row.who = W.Text(row, "bold", 16)
  row.who:SetPoint("LEFT", X.who, 0)
  row.who:SetWidth(196)
  row.icon = W.Picture(row, 26)
  row.icon:SetPoint("LEFT", X.what, 0)
  row.what = W.Text(row, "text", 16)
  row.what:SetPoint("LEFT", X.what + 36, 0)
  row.what:SetWidth(294)
  row.tab = W.Text(row, "text", 15, C.muted)
  row.tab:SetPoint("LEFT", X.tab, 0)
  row.tab:SetWidth(90)
  row.count = W.Text(row, "text", 16, C.cream, "RIGHT")
  row.count:SetPoint("RIGHT", row, "LEFT", X.count, 0)
  row.when = W.Text(row, "text", 15, C.muted, "RIGHT")
  row.when:SetPoint("RIGHT", row, "LEFT", X.when, 0)
end

local function FillLog(row, r)
  row:SetTip(r.item)
  row.who:Put(r.who)
  row.icon:SetTexture(r.item and (D.ItemIcon(r.item) or 134400) or COIN)
  local what = r.what or (r.kind == "repair" or r.kind == "buyTab") and "" or L("V2_BANK_GOLD")
  row.what:Put(VERB[r.kind] .. L("V2_BANK_DID_" .. r.kind:upper()) .. "|r " .. what)
  row.tab:Put(Short(r.tab or ""))
  row.count:Put(r.money and D.Money(r.money) or tostring(r.count))
  row.when:Put(D.BankAgo(r.t))
end

-- Page -------------------------------------------------------------------------

local function Go(id)
  view = id
  ask:Hide()
  Refresh(page, true)
end

local function Build(f)
  page = f
  local function Tabs(choices)
    local a = CreateFrame("Frame", nil, f)
    a:SetSize(600, 44)
    a:SetPoint("TOPLEFT")
    a.set = W.Choices(a, choices, Go)
    return a
  end
  f.member = Tabs({ { "stock", L("V2_BANK_VIEW_STOCK"), 100 }, { "requests", L("V2_BANK_VIEW_MINE"), 176 }, { "log", L("V2_BANK_VIEW_LOG"), 96 } })
  f.staff = Tabs({ { "stock", L("V2_BANK_VIEW_STOCK"), 100 }, { "requests", L("V2_BANK_VIEW_REQ"), 136 },
    { "given", L("V2_BANK_VIEW_GIVEN"), 128 }, { "log", L("V2_BANK_VIEW_LOG"), 96 } })
  f.gold = W.Text(f, "bold", 21, C.gold, "RIGHT")
  f.gold:SetPoint("TOPRIGHT", 0, 0)
  f.goldAt = W.Text(f, "text", 14, C.muted, "RIGHT")
  f.goldAt:SetPoint("TOPRIGHT", 0, -27)

  f.find = {}
  local function Find(id, hint, x)
    text[id] = ""
    local box = W.Input(f, 300, L(hint), function(typed)
      if typed == text[id] then return end
      text[id] = typed
      Refresh(f, true)
    end)
    box:SetPoint("TOPLEFT", x, -56)
    f.find[id] = box
  end
  Find("stock", "V2_BANK_FIND_ITEM", 0)
  Find("given", "V2_BANK_FIND", 0)
  Find("log", "V2_BANK_FIND", 318)

  f.hint = W.Text(f, "text", 15, C.muted)
  f.stock = W.List(f, 828, 60, 8, MakeStock, FillStock)
  f.stock:SetPoint("TOPLEFT", 0, -114)
  f.requests = W.List(f, 828, 60, 8, MakeRequest, FillRequest)
  f.requests:SetPoint("TOPLEFT", 0, -90)
  f.given = W.List(f, 828, 60, 8, MakeRequest, FillRequest)
  f.given:SetPoint("TOPLEFT", 0, -114)

  local log = CreateFrame("Frame", nil, f)
  log:SetAllPoints()
  f.logs = log
  local a = CreateFrame("Frame", nil, log)
  a:SetSize(300, 44)
  a:SetPoint("TOPLEFT", 0, -56)
  f.kind = W.Choices(a, { { "all", L("V2_BANK_ALL"), 66 }, { "in", L("V2_BANK_IN"), 112 }, { "out", L("V2_BANK_OUT"), 116 } },
    function(v) kind = v Refresh(f, true) end)
  for _, h in ipairs({ { "who", "V2_BANK_WHO" }, { "what", "V2_BANK_WHAT" }, { "tab", "V2_BANK_WHERE" } }) do
    local t = W.Text(log, "bold", 14, C.muted)
    t:SetPoint("TOPLEFT", X[h[1]], -114)
    t:Put(L(h[2]))
  end
  for _, h in ipairs({ { "count", "V2_BANK_COUNT" }, { "when", "V2_BANK_WHEN" } }) do
    local t = W.Text(log, "bold", 14, C.muted, "RIGHT")
    t:SetPoint("TOPRIGHT", log, "TOPLEFT", X[h[1]], -114)
    t:Put(L(h[2]))
  end
  local line = W.Line(log, C.hover)
  line:SetPoint("TOPLEFT", 0, -141)
  line:SetPoint("TOPRIGHT", -16, -141)
  f.log = W.List(log, 828, 40, 10, MakeLog, FillLog)
  f.log:SetPoint("TOPLEFT", 0, -142)
  f.visit = W.Text(log, "text", 15, C.muted)
  f.visit:SetPoint("TOPLEFT", 12, -558)
  f.visit:SetWidth(800)
  f.visit:Put(L("V2_BANK_VISIT"))

  f.empty = W.Text(f, "text", 18, C.muted, "CENTER")
  f.empty:SetPoint("TOP", 0, -240)
  f.empty:SetWidth(560)
  f.empty:SetWordWrap(true)
  BuildAsk(f)
end

function Refresh(f, opened, arg)
  if opened and arg then
    view = arg.view or "log"
    if arg.name then
      kind, text[view] = "all", arg.name
      f.find[view]:SetText(arg.name)
    end
    ask:Hide()
  end
  local staff = D.BankStaff()
  if view == "given" and not staff then view = "stock" end
  f.member:SetShown(not staff)
  f.staff:SetShown(staff)
  local tabs = (staff and f.staff or f.member).set
  tabs:Select(view)
  local todo = 0
  for _, r in ipairs(D.BankRequests()) do if r.todo or r.mine and not r.closed then todo = todo + 1 end end
  tabs.buttons[2].label:Put(L(staff and "V2_BANK_VIEW_REQ" or "V2_BANK_VIEW_MINE") .. (todo > 0 and " " .. todo or ""))

  f.stock:SetShown(view == "stock")
  f.requests:SetShown(view == "requests")
  f.given:SetShown(view == "given")
  f.logs:SetShown(view == "log")
  for id, box in pairs(f.find) do box:SetShown(id == view) end

  local known, rows, all, empty = D.BankRightsKnown(), nil, nil, nil
  if view == "stock" then
    rows, all = D.BankStock(text.stock)
    empty = known and "V2_BANK_NO_STOCK" or "V2_BANK_VISIT"
  elseif view == "requests" then
    rows = D.BankRequests()
    all, empty = #rows, staff and "V2_BANK_NO_REQ" or "V2_BANK_NO_MINE"
  elseif view == "given" then
    rows, all = D.BankGiven(text.given)
    empty = "V2_BANK_NO_GIVEN"
  else
    f.kind:Select(kind)
    rows, all = D.BankRows({ kind = kind, text = text.log })
    empty = known and "V2_BANK_EMPTY" or "V2_BANK_VISIT"
    f.visit:SetShown(not known and #rows > 0)
  end
  f.hint:SetShown(view == "stock" and known or view == "requests")
  f.hint:ClearAllPoints()
  f.hint:SetPoint("TOPLEFT", view == "stock" and 318 or 12, view == "stock" and -69 or -60)
  f.hint:Put(L(view == "stock" and "V2_BANK_HINT_STOCK" or staff and "V2_BANK_HINT_REQ" or "V2_BANK_HINT_MINE"))
  f[view]:SetItems(rows, opened)
  f.empty:SetShown(#rows == 0)
  f.empty:Put(not D.Ready() and L("V2_NO_GUILD") or all > 0 and L("V2_BANK_NO_HIT") or L(empty))
  local b = D.BankBalance()
  f.gold:SetShown(b ~= nil)
  f.goldAt:SetShown(b ~= nil)
  if b then
    f.gold:Put(D.Money(b.money))
    f.goldAt:Put(L("V2_BANK_AS_OF", D.Ago(b.t)))
  end
end

Window:AddPage("bank", { title = "V2_NAV_BANK", build = Build, refresh = Refresh })
