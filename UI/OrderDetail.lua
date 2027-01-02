-- One order: what is needed, my part, who helps, chat.
local GR = AngryMurlocs
local U, D, W = GR.Util, GR.Data, GR.Widgets
local C = GR.Style.Color
local Window = GR:GetModule("Window")
local Shop = GR.Workshop

local LEFT, RIGHT = 564, 236
local ITEM_H, CHAT_H, ITEMS = 52, 46, 3
local jobId, from, picked, editing
local shown -- what the amount box was last set up for
local busy = 0 -- no second action before this time: buttons change places after a click
local pledged = {} -- order id = when I last promised something there
local Refresh, view

local function Say(ok, text)
  if not ok then U.Print(text or U.L("V2_PLEDGE_FAILED")) end
  Window:Changed()
end

-- Own actions: do it and tell when it failed.
local function Act(fn)
  if GetTime() < busy then return end
  busy = GetTime() + 0.7
  Window:Join(function()
    Say(fn())
    Refresh(view, false)
  end)
end

local function Back()
  if from then Window:Show(from) else Shop.Go("orders") end
end

local function MakeItem(row)
  row.hover = W.Fill(row, C.row, "Round")
  row.icon = W.Picture(row, 36)
  row.icon:SetPoint("LEFT", 8, 0)
  row.name = W.Text(row, "bold", 16)
  row.name:SetPoint("LEFT", 56, 0)
  row.name:SetWidth(210)
  row.bar = W.Bar(row, 130)
  row.bar:SetPoint("LEFT", 276, 0)
  row.count = W.Text(row, "text", 15)
  row.count:SetPoint("LEFT", 418, 0)
  row.count:SetWidth(126)
  W.ItemTip(row)
end

local function FillItem(row, it)
  row:SetTip(it.itemId)
  row.hover:SetShown(it.itemId == picked)
  row.icon:SetTexture(it.icon or 134400)
  row.name:Put(it.name)
  row.bar:Set(it.have, it.need)
  row.count:Put(string.format(U.L("V2_JOB_COUNT"), it.have, it.need))
  row:SetScript("OnClick", function()
    picked, editing, shown = it.itemId, false, nil
    Refresh(view, false)
  end)
end

local function MakeHelper(row)
  row.name = W.Text(row, "bold", 16)
  row.name:SetPoint("TOPLEFT", 0, -8)
  row.name:SetWidth(210)
  row.text = W.Text(row, "text", 15, C.muted)
  row.text:SetPoint("TOPLEFT", 0, -30)
  row.text:SetWidth(210)
  row.ok = W.Button(row, 200, 36, "green", 15)
  row.ok:SetPoint("TOPLEFT", 0, -54)
  local line = W.Line(row)
  line:SetPoint("BOTTOMLEFT")
  line:SetPoint("BOTTOMRIGHT")
end

local function FillHelper(row, h)
  row.name:Put(h.display)
  local text = h.general and U.L("V2_HELPER_IN")
    or h.arrived > 0 and string.format(U.L("V2_HELPER_ARRIVED"), h.pledged, h.arrived)
    or string.format(U.L("V2_HELPER"), h.pledged)
  row.text:Put(h.pending and U.L("V2_HELPER_PENDING") or text)
  row.ok:SetShown(h.waiting > 0)
  row.ok:SetLook(h.canConfirm and "green" or "dark")
  row.ok:SetActive(h.canConfirm)
  row.ok.label:Put(string.format(U.L(h.canConfirm and "V2_CONFIRM_ARRIVED" or "V2_ON_THE_WAY"), h.waiting))
  row.ok:SetScript("OnClick", function() Act(function() return D.ConfirmArrival(jobId, h.key) end) end)
end

local function MakeLine(row)
  row.text = W.Text(row, "text", 15)
  row.text:SetPoint("TOPLEFT", 0, -4)
  row.text:SetWidth(LEFT - 24)
  row.text:SetWordWrap(true)
  row.text:SetMaxLines(2)
  row:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(self.full, 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function FillLine(row, m)
  row.full = m.who .. ", " .. D.Ago(m.at) .. "\n" .. m.text
  row.text:Put("|cff9acb2b" .. m.who .. "|r  " .. m.text)
end

local function SendChat()
  local text = view.input:GetText()
  if not text:find("%S") then return end
  Window:Join(function()
    local ok = D.Chat(jobId, text)
    if ok then view.input:SetText("") end
    Say(ok)
    Refresh(view, false)
  end)
end

local function Build(f)
  view = f
  local back = W.Button(f, 110, 44)
  back:SetPoint("TOPLEFT")
  back.label:Put(U.L("V2_SETUP_BACK"))
  back:SetScript("OnClick", Back)
  f.top = {}
  for i = 1, 4 do f.top[i] = W.Button(f, 120, 44) end

  f.card = CreateFrame("Frame", nil, f)
  f.card:SetSize(LEFT, 104)
  f.card:SetPoint("TOPLEFT", 0, -56)
  W.Fill(f.card, C.row, "Round")
  f.card:EnableMouse(true)
  W.ItemTip(f.card)
  f.icon = W.Picture(f.card, 64)
  f.icon:SetPoint("LEFT", 18, 0)
  f.title = W.Text(f.card, "bold", 20)
  f.title:SetPoint("TOPLEFT", 98, -12)
  f.title:SetWidth(LEFT - 112)
  f.by = W.Text(f.card, "text", 15, C.muted)
  f.by:SetPoint("TOPLEFT", 98, -42)
  f.by:SetWidth(LEFT - 112)
  f.where = W.Text(f.card, "text", 15)
  f.where:SetPoint("TOPLEFT", 98, -68)
  f.where:SetWidth(LEFT - 112)

  f.items = W.List(f, LEFT, ITEM_H, ITEMS, MakeItem, FillItem)
  f.items.step = 1
  f.items:SetPoint("TOPLEFT", 0, -168)

  f.mine = CreateFrame("Frame", nil, f)
  f.mine:SetSize(LEFT, 86)
  f.say = W.Text(f.mine, "text", 17)
  f.say:SetPoint("TOPLEFT", 0, -4)
  f.say:SetWidth(LEFT)
  f.amount = W.Stepper(f.mine, 150)
  f.amount:SetPoint("TOPLEFT", 0, -34)
  f.acts = {}
  for i = 1, 3 do f.acts[i] = W.Button(f.mine, 130, 46) end

  f.chatTitle = W.Text(f, "bold", 18)
  f.chatTitle:Put(U.L("V2_CHAT"))
  f.chat = W.List(f, LEFT, CHAT_H, 6, MakeLine, FillLine)
  f.chat.step = 1
  f.quiet = W.Text(f, "text", 15, C.muted)
  f.quiet:Put(U.L("V2_CHAT_EMPTY"))
  f.input = W.Input(f, LEFT - 122, U.L("V2_CHAT_HINT"), function() end, { bytes = 200 })
  f.input:SetPoint("BOTTOMLEFT", 0, 0)
  f.input:SetScript("OnEnterPressed", SendChat)
  f.send = W.Button(f, 110, 46)
  f.send:SetPoint("LEFT", f.input, "RIGHT", 12, 0)
  f.send.label:Put(U.L("V2_CHAT_SEND"))
  f.send:SetScript("OnClick", SendChat)

  f.helpTitle = W.Text(f, "bold", 20)
  f.helpTitle:SetPoint("TOPLEFT", 592, -60)
  f.helpTitle:SetWidth(RIGHT)
  f.helpers = W.List(f, RIGHT, 98, 5, MakeHelper, FillHelper)
  f.helpers.step = 1
  f.helpers:SetPoint("TOPLEFT", 592, -92)
  f.alone = W.Text(f, "text", 16, C.muted)
  f.alone:SetPoint("TOPLEFT", 592, -98)
  f.alone:SetWidth(RIGHT)
  f.alone:SetWordWrap(true)

  f.gone = W.Text(f, "text", 18, C.muted)
  f.gone:SetPoint("TOPLEFT", 0, -80)
  f.gone:Put(U.L("V2_JOB_GONE"))
end

-- Places the given buttons { label, look, width, fn } one after another.
local function PutButtons(list, defs, place)
  local x = 0
  for i, b in ipairs(list) do
    local def = defs[i]
    b:SetShown(def ~= nil)
    if def then
      b:SetSize(def[3], b == view.top[i] and 44 or 46)
      b:SetLook(def[2])
      b.label:Put(def[1])
      b:SetScript("OnClick", def[4])
      b:SetActive(not def[5])
      b:ClearAllPoints()
      place(b, x)
      x = x + def[3] + 8
    end
  end
end

local function TopButtons(j)
  local defs = {}
  if not j.open then return defs end
  if j.own or D.IsLeader() then
    defs[#defs + 1] = { U.L("V2_JOB_DELETE"), "dark", 110, function()
      Window:Ask(U.L("V2_DELETE_TITLE"), U.L("V2_DELETE_TEXT"), U.L("V2_JOB_DELETE"), function()
        Window:Join(function()
          local ok = D.RemoveJob(j.id)
          Say(ok)
          if ok then Back() end
        end)
      end)
    end }
  end
  if D.IsLeader() then
    defs[#defs + 1] = { U.L(j.raid and "V2_RAID_OFF" or "V2_RAID_ON"), "dark", 190,
      function() Act(function() return D.SetRaid(j.id, not j.raid) end) end }
  end
  if j.own then
    defs[#defs + 1] = { U.L("V2_JOB_CLOSE"), "green", 120, function()
      Act(function() return D.CloseJob(j.id) end)
    end }
    if j.unsent then
      defs[#defs + 1] = { U.L("V2_SEND_AGAIN"), "green", 150, function()
        Act(function() return D.SendAgain(j.id) end)
      end }
    end
  end
  return defs
end

-- Sets up the amount box, but leaves it alone while somebody is typing.
local function Amount(key, min, max, value)
  local st = view.amount
  key = jobId .. "|" .. key
  if shown ~= key then
    shown = key
    st:Set(min, max, value)
  elseif st.min ~= min or st.max ~= math.max(min, max) then
    st:Set(min, max, st:Get())
  end
end

-- Runs fn with the typed amount; an empty box gets its smallest amount back instead.
local function WithAmount(fn)
  local st = view.amount
  local n = st:Typed()
  if not n then return st:Set(st.min, st.max, st.min) end
  Act(function() return fn(n) end)
end

local WAIT = 5
local function Promise(itemId, n)
  local ok
  if itemId then ok = D.Pledge(jobId, itemId, n) else ok = D.Join(jobId) end
  if ok then
    pledged[jobId] = GetTime()
    C_Timer.After(WAIT + 0.1, function() Window:Changed() end)
  end
  return ok
end

-- Sentence, whether an amount is asked for, and the buttons of "my part".
local function MyPart(j, it)
  local L = U.L
  local function Withdraw()
    Act(function()
      local ok, kept = D.Withdraw(j.id, it and it.itemId)
      if kept then U.Print(L("V2_WITHDRAW_KEPT")) end
      editing = false
      return ok
    end)
  end
  -- Taking a promise back while the answer is on its way would undo nothing.
  local early = j.pending and pledged[j.id] and GetTime() < pledged[j.id] + WAIT
  local leave = { L("V2_WITHDRAW"), "dark", 130, Withdraw, early }
  if not j.open then return L("V2_JOB_CLOSED") end
  if j.own then return j.unsent and L("V2_JOB_UNSENT") or L(it and "V2_OWN_HINT" or "V2_OWN_HINT_GENERAL") end
  if not it then
    if j.pending then return string.format(L("V2_PENDING"), j.by), false, { leave } end
    if j.joined then return L("V2_YOU_ARE_IN"), false, { leave } end
    return L("V2_JOIN_HINT"), false, { { L("V2_JOIN"), "green", 190, function()
      Act(function() return Promise() end)
    end } }
  end
  if it.pending then return string.format(L("V2_PENDING_AMOUNT"), it.mine, j.by), false, { leave } end
  if j.pending then return string.format(L("V2_PENDING_OTHER"), j.by) end
  if it.mine == 0 then
    if it.free == 0 then return L("V2_ALL_PROMISED") end
    Amount("new" .. it.itemId, 1, it.free, it.suggest)
    return L(j.give and "V2_HOW_MUCH_TAKE" or "V2_HOW_MUCH"), true, { { L(j.give and "V2_TAKE" or "V2_PLEDGE"), "green", 150, function()
      WithAmount(function(n) return Promise(it.itemId, n) end)
    end } }
  end
  if editing then
    Amount("edit" .. it.itemId, math.max(1, it.floor), it.mine + it.free, it.mine)
    return L("V2_HOW_MUCH_NEW"), true, {
      { L("V2_SAVE"), "green", 130, function()
        WithAmount(function(n)
          editing = false
          return Promise(it.itemId, n)
        end)
      end },
      { L("V2_CANCEL"), "dark", 120, function() editing = false Refresh(view, false) end } }
  end
  local change = { L("V2_CHANGE"), "dark", 110, function()
    editing, shown = true, nil
    Refresh(view, false)
  end }
  if it.toSend > 0 then
    Amount("send" .. it.itemId, 1, it.toSend, it.toSend)
    local done = j.give and "V2_GOT_IT" or j.method == "mail" and "V2_SENT_MAIL"
      or j.method == "guildbank" and "V2_SENT_BANK" or "V2_SENT_HAND"
    return string.format(L(j.give and "V2_YOU_TAKE" or "V2_YOU_GIVE"), it.mine, it.toSend), true, {
      { L(done), "green", 140, function()
        WithAmount(function(n) return D.Deliver(j.id, it.itemId, n) end)
      end }, change, leave }
  end
  if it.floor > it.arrived then
    return string.format(L("V2_WAIT_ARRIVAL"), it.floor - it.arrived, j.by), false, it.free > 0 and { change } or nil
  end
  return string.format(L("V2_ALL_ARRIVED"), it.arrived), false, it.free > 0 and { change } or nil
end

function Refresh(f, opened, arg)
  if opened and arg then
    if jobId ~= arg.id then f.input:SetText("") end
    jobId, from, picked, editing, shown = arg.id, arg.from, nil, false, nil
    D.MarkRead(jobId)
    busy = 0
  end
  local j = jobId and D.Job(jobId)
  for _, part in ipairs({ f.card, f.items, f.mine, f.chatTitle, f.chat, f.quiet, f.input, f.send, f.helpTitle, f.helpers, f.alone }) do
    part:SetShown(j ~= nil)
  end
  f.gone:SetShown(j == nil)
  if not j then return PutButtons(f.top, {}) end

  PutButtons(f.top, TopButtons(j), function(b, x) b:SetPoint("TOPRIGHT", -x, 0) end)
  f.card:SetTip(j.itemId, j.recipeId)
  f.icon:SetTexture(j.icon or 134400)
  f.title:Put(j.title)
  local by = j.own and U.L("V2_JOB_OWN") or string.format(U.L(j.give and "V2_JOB_FROM" or "V2_JOB_FOR"), j.by)
  by = j.raid and string.format(U.L("V2_JOB_RAID"), by) or by
  f.by:Put(by .. ", " .. D.Ago(j.at))
  local facts = {}
  if j.where then facts[#facts + 1] = j.where end
  if j.due then facts[#facts + 1] = string.format(U.L(j.late and "V2_DUE_LATE" or "V2_DUE"), j.due) end
  if j.note then facts[#facts + 1] = j.note end
  f.where:Put(table.concat(facts, "  ·  "))

  -- the item my part is about: the picked one, else the first I can do something for
  local it
  for _, x in ipairs(j.items) do if x.itemId == picked then it = x end end
  for _, x in ipairs(j.items) do if not it and x.toSend > 0 then it = x end end
  for _, x in ipairs(j.items) do if not it and x.mine == 0 and x.free > 0 then it = x end end
  it = it or j.items[1]
  picked = it and it.itemId

  local n = math.min(ITEMS, #j.items)
  f.items:SetShown(n > 0)
  if n > 0 then
    f.items:SetVisible(n)
    f.items:SetItems(j.items, opened)
  end
  local y = 168 + (n > 0 and n * ITEM_H + 10 or 4)
  f.mine:ClearAllPoints()
  f.mine:SetPoint("TOPLEFT", 0, -y)
  local text, amount, buttons = MyPart(j, it)
  f.say:Put(text)
  f.amount:SetShown(amount == true)
  PutButtons(f.acts, buttons or {}, function(b, x) b:SetPoint("TOPLEFT", x + (amount and 158 or 0), -34) end)
  y = y + ((amount or buttons) and 96 or 40)

  f.chatTitle:ClearAllPoints()
  f.chatTitle:SetPoint("TOPLEFT", 0, -y)
  y = y + 30
  local lines = math.floor((Window.PAGE_H - 54 - y) / CHAT_H)
  local atEnd = f.chat:AtEnd()
  f.chat:SetVisible(lines)
  f.chat:ClearAllPoints()
  f.chat:SetPoint("TOPLEFT", 0, -y)
  f.chat:SetItems(j.chat)
  if opened or atEnd then f.chat:ScrollTo(#j.chat) end
  f.quiet:ClearAllPoints()
  f.quiet:SetPoint("TOPLEFT", 0, -y - 4)
  f.quiet:SetShown(#j.chat == 0)

  for _, h in ipairs(j.helpers) do
    h.general = #j.items == 0
    h.canConfirm = j.own and j.open
  end
  f.helpTitle:Put(U.L(j.give and "V2_TAKERS_TITLE" or "V2_HELPERS_TITLE"))
  f.helpers:SetItems(j.helpers, opened)
  f.alone:SetShown(#j.helpers == 0)
  f.alone:Put(U.L("V2_HELPERS_NONE"))
end

Shop.AddView("job", { title = "V2_JOB_TITLE", build = Build, refresh = Refresh })
