-- Guild Workshop board UI: list → full-width detail with 3 views + create form.
local GR = AngryMurlocs
local U = GR.Util
local T = GR.Theme
local WL = GR.WorkshopLogic
local WIS = GR.WorkshopItemSearch
assert(WIS, "WorkshopPanel requires WorkshopItemSearch")

local UI = GR:GetModule("UI")
local Sync = GR:GetModule("WorkshopSync")

-- Board/detail chrome folded into tables (Lua 5.1 60-upvalue limit).
local B = {
  host = nil,
  listChrome = nil,
  detailChrome = nil,
  rows = {},
  filterBtns = {},
  createBtn = nil,
  emptyText = nil,
  listScroll = nil,
  listChild = nil,
}
local HD = {
  backBtn = nil,
  titleFS = nil,
  progressFS = nil,
  statusFS = nil,
  actionBtn = nil,
  moreBtn = nil,
  moreMenu = nil,
  deliverBtn = nil, -- kept unused; prepare via primary/overlay
  raidBtn = nil,
  deleteBtn = nil,
  withdrawBtn = nil,
  viewBtns = {},
  bodyFS = nil, -- contributors / chat
  topFS = nil, -- overview meta above items
  bottomFS = nil, -- overview meta below items
  itemRows = {}, -- overview item icon rows
  deliveryRow = nil, -- icon + delivery dest between items and bottom
  detailScroll = nil,
  detailChild = nil,
  chatBox = nil,
  chatSendBtn = nil,
  primaryBtn = nil, -- under overview copy
}
-- Qty / prepare overlays (one table = few upvalues).
local OV = {
  frame = nil,
  mode = nil, -- pledge|edit|prepare
  qty = 1,
  minQ = 1,
  maxQ = 1,
  itemId = nil,
  row = nil, -- active HD.itemRows[i] while inline editor open
  parkParent = nil, -- detailChild when idle
  promptFS = nil,
  qtyBox = nil,
  confirmBtn = nil,
  cancelBtn = nil,
  minusBtn = nil,
  plusBtn = nil,
}
local LY = {
  ROW_H = 40,
  NUM_ROWS = 40,
  LIST_W = 552,
  STATUS_COL_W = 120,
  ICON_SZ = 28,
  ICON_MAX = 6,
  DETAIL_W = 600,
  DETAIL_ITEM_H = 30,
  DETAIL_ITEM_ICON = 22,
  DETAIL_HELP_W = 90,
  LINE_H = 16,
}
local F = {} -- format/paint helpers (filled below)

local filter = "open"
local selectedId
local detailView = "overview" -- overview | contributors | chat
local scrollY = 0
local returnTo = "board" -- board | general
local lastSelectedId
local demoEntry -- temp viewer preview; never in Bag().entries / never synced

-- Create-form state folded into one table (upvalue budget).
local C = {
  method = "mail",
  tabIndex = 1,
  profKey = nil,
  recipeId = nil,
  catalog = nil,
  catalogEpoch = nil,
  suggest = nil,
  suggestHi = 0,
  suggestRow = nil, -- focused item row index
  loadToken = 0,
  itemRows = {}, -- UI row frames
  lineCount = 1,
  preset = "item", -- item | raid | standing
  presetBtns = {},
}
local chatDraft = ""
local MAX_BANK_TABS = 8
local MAX_ITEM_ROWS = 8
local ITEM_ROW_H = 24
-- Row: icon@90 + 18 + gap4 + itemBox280 + gap6 → qtyBox left edge
local QTY_COL_X = 90 + 18 + 4 + 280 + 6

local function Bag()
  local scope = U.GetScopeDB and U.GetScopeDB()
  if not scope then return nil end
  U.EnsureScopeTable(scope)
  return WL.Ensure(scope.workshop)
end

local function PlayerKey()
  return U.NormalizeName and U.NormalizeName(U.PlayerName and U.PlayerName() or "") or ""
end

local function IsDemoId(id)
  return type(id) == "string" and id:sub(1, 5) == "demo-"
end

local function GetEntry(id)
  if not id then return nil end
  if demoEntry and demoEntry.id == id then return demoEntry end
  local ws = Bag()
  return ws and ws.entries and ws.entries[id]
end

--- Inject demo into a shallow bag so MinPledge / ListChat / OpenToDeliver resolve.
local function DetailBag(e)
  local ws = Bag()
  if not e or not IsDemoId(e.id) then return ws end
  local fake = {
    deliveries = (ws and ws.deliveries) or {},
    chat = (ws and ws.chat) or {},
    entries = {},
    ui = ws and ws.ui,
  }
  if ws and type(ws.entries) == "table" then
    for k, v in pairs(ws.entries) do fake.entries[k] = v end
  end
  fake.entries[e.id] = e
  return fake
end

local function DemoHint()
  if UI and UI.Print then
    UI:Print(U.L("WORKSHOP_DEMO_HINT"))
  elseif U.Print then
    U.Print(U.L("WORKSHOP_DEMO_HINT"))
  end
end

local function ApplyDemoPledge(n, itemId)
  if not demoEntry or not selectedId or demoEntry.id ~= selectedId then return end
  local me = WL.CharKey(PlayerKey())
  if not me or me == "" then return end
  itemId = WL.ResolvePledgeItemId(demoEntry, itemId) or WL.PrimaryItemId(demoEntry)
  demoEntry.assignees = demoEntry.assignees or {}
  local a = demoEntry.assignees[me] or { role = "helper", byItem = {} }
  WL.EnsureAssigneeByItem(a, demoEntry)
  n = math.max(0, math.floor(tonumber(n) or 1))
  if itemId then
    a.byItem = a.byItem or {}
    if n <= 0 then
      a.byItem[itemId] = nil
    else
      local conf = a.byItem[itemId] and tonumber(a.byItem[itemId].confirmed) or 0
      a.byItem[itemId] = { pledged = n, confirmed = conf }
    end
    if WL.SyncAssigneeAggregates then WL.SyncAssigneeAggregates(a) end
  else
    a.pledged = n
    a.confirmed = math.max(0, math.floor(tonumber(a.confirmed) or 0))
  end
  a.pending = nil
  if (tonumber(a.pledged) or 0) <= 0 and (tonumber(a.confirmed) or 0) <= 0 then
    demoEntry.assignees[me] = nil
  else
    demoEntry.assignees[me] = a
  end
  demoEntry.updatedAt = (GetServerTime and GetServerTime()) or (demoEntry.updatedAt or 0)
end

-- Forward decls: LayoutDetailOverview wires row buttons / inline qty before defs below.
local OpenQtyOverlay
local PrimaryLabel
local AttachQtyToRow

local function SaveUiSnap()
  local ws = Bag()
  if not ws then return end
  ws.ui.filter = filter
  ws.ui.scrollOffset = scrollY
  ws.ui.detailView = detailView
  ws.ui.lastSubTab = "board"
end

local function LoadUiSnap()
  local ws = Bag()
  if not ws or type(ws.ui) ~= "table" then return end
  if ws.ui.filter == "open" or ws.ui.filter == "all"
      or ws.ui.filter == "mine" or ws.ui.filter == "done" then
    filter = ws.ui.filter
  end
  scrollY = tonumber(ws.ui.scrollOffset) or 0
  if ws.ui.detailView == "overview" or ws.ui.detailView == "contributors" or ws.ui.detailView == "chat" then
    detailView = ws.ui.detailView
  end
end

local function Trunc(s, n)
  s = tostring(s or "")
  if U.Utf8Truncate then return U.Utf8Truncate(s, n) end
  if #s <= n then return s end
  return s:sub(1, n - 1) .. "…"
end

local function MethodLabel(method)
  if method == "guildbank" then return U.L("WORKSHOP_METHOD_GBANK") end
  if method == "manual" then return U.L("WORKSHOP_METHOD_MANUAL") end
  return U.L("WORKSHOP_METHOD_MAIL")
end

function F.PrimaryItemId(e)
  if not e then return nil end
  if type(e.items) == "table" and e.items[1] then
    return tonumber(e.items[1].itemId)
  end
  return tonumber(e.itemId)
end

-- Forward decl: DisplayTitle / AutoTitle run after load and need this upvalue.
local ResolveItemLabel

--- Board / detail / For-you title: raid uses stored title; qty jobs show items; else title.
function F.DisplayTitle(e)
  if not e then return "" end
  if e.raidPin then
    local t = tostring(e.title or "")
    if t ~= "" then return t end
  end
  if e.targetQty then
    local items = e.items
    if type(items) == "table" and #items > 0 then
      local parts = {}
      for i = 1, #items do
        local it = items[i]
        local qty = math.floor(tonumber(it.targetQty) or 0)
        local name = ResolveItemLabel(it.itemId)
        if name == "" then
          name = string.format(U.L("WORKSHOP_ITEM_ID"), tonumber(it.itemId) or 0)
        end
        parts[#parts + 1] = string.format("%d × %s", qty, name)
      end
      return table.concat(parts, " · ")
    end
    local name = ResolveItemLabel(F.PrimaryItemId(e))
    if name ~= "" then
      return string.format("%d × %s", math.floor(tonumber(e.targetQty) or 0), name)
    end
  end
  return tostring(e.title or "")
end

local function AutoTitleFromItems(items)
  local parts = {}
  for i = 1, #(items or {}) do
    local it = items[i]
    local name = ResolveItemLabel(it.itemId)
    if name == "" then
      name = string.format(U.L("WORKSHOP_ITEM_ID"), tonumber(it.itemId) or 0)
    end
    parts[#parts + 1] = string.format("%d × %s", math.floor(tonumber(it.targetQty) or 0), name)
  end
  local s = table.concat(parts, " · ")
  if s == "" then return "" end
  if WL.CleanText then return WL.CleanText(s, WL.MAX_TITLE) end
  return Trunc(s, WL.MAX_TITLE or 80)
end

-- Client-locale spell name; meta.name only as last resort (may be peer locale).
local function ResolveEnchantDisplayName(recipeId, fallback)
  recipeId = tonumber(recipeId)
  if recipeId and type(C_Spell) == "table" then
    if type(C_Spell.GetSpellName) == "function" then
      local ok, name = pcall(C_Spell.GetSpellName, recipeId)
      if ok and type(name) == "string" and name ~= "" then return name end
    end
    if type(C_Spell.GetSpellInfo) == "function" then
      local ok, info = pcall(C_Spell.GetSpellInfo, recipeId)
      if ok and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then
        return info.name
      end
    end
    if type(C_Spell.RequestLoadSpellData) == "function" then
      pcall(C_Spell.RequestLoadSpellData, recipeId)
    end
  end
  fallback = tostring(fallback or "")
  if fallback ~= "" then return fallback end
  if recipeId then return string.format(U.L("WORKSHOP_ITEM_ID"), recipeId) end
  return ""
end

-- Live category label by id (client locale). Returns key, label.
local function ResolveEnchantCategory(m)
  local other = U.L("PROF_RECIPE_CAT_OTHER")
  local catId = type(m) == "table" and tonumber(m.categoryId) or nil
  if catId and catId > 0 then
    local api = _G.C_TradeSkillUI
    if type(api) == "table" and type(api.GetCategoryInfo) == "function" then
      local ok, info = pcall(api.GetCategoryInfo, catId)
      if ok and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then
        return tostring(catId), info.name
      end
    end
    -- Id known but API cold: stable key, prefer stored name only as soft fallback label.
    local stored = type(m) == "table" and m.categoryName
    if type(stored) == "string" and stored ~= "" then
      return tostring(catId), stored
    end
    return tostring(catId), other
  end
  return "other", other
end

local function ShouldIncludeEnchantId(R, recipeId, meta, fromEnchProf)
  if R.IsEnchantRecipe and R.IsEnchantRecipe(meta) then return true end
  if not fromEnchProf then return false end
  -- Guild ench list without craftable item ≈ weapon/armor enchant (rods/oils have items).
  if meta == nil then return true end
  if meta.isEnchant == nil and R.HasCraftedItem and not R.HasCraftedItem(meta) then
    return true
  end
  return false
end

-- Groups: { { name=, items={ {recipeId,name,icon}... } }... }, flat total count.
-- Only enchants someone in the guild can craft.
local function BuildEnchantGroups()
  local R = GR:GetModule("ProfRecipes")
  if not R then return {}, 0 end
  local craftByRecipe = GuildCraftProfByRecipe()
  local seen = {}
  local candidates = {}

  local function consider(recipeId, fromEnchProf)
    recipeId = tonumber(recipeId)
    if not recipeId or recipeId < 1 or seen[recipeId] then return end
    if not craftByRecipe[recipeId] then return end
    local m = R.GetMeta and R.GetMeta(recipeId) or nil
    if type(m) ~= "table" then
      m = GR.db and GR.db.prof and GR.db.prof.recipeMeta and GR.db.prof.recipeMeta[recipeId]
    end
    if not ShouldIncludeEnchantId(R, recipeId, m, fromEnchProf) then return end
    local name = ResolveEnchantDisplayName(recipeId, m and m.name)
    if name == "" then return end
    seen[recipeId] = true
    candidates[#candidates + 1] = {
      recipeId = recipeId,
      name = name,
      icon = m and m.icon,
      meta = m,
    }
  end

  for recipeId, profKey in pairs(craftByRecipe) do
    if profKey == "ench" then
      consider(recipeId, true)
    else
      consider(recipeId, false)
    end
  end

  local byKey, order = {}, {}
  for i = 1, #candidates do
    local hit = candidates[i]
    local key, label = ResolveEnchantCategory(hit.meta)
    local g = byKey[key]
    if not g then
      g = { key = key, name = label, items = {} }
      byKey[key] = g
      order[#order + 1] = key
    elseif label and label ~= "" and (not g.name or g.name == U.L("PROF_RECIPE_CAT_OTHER")) then
      g.name = label
    end
    g.items[#g.items + 1] = {
      recipeId = hit.recipeId,
      name = hit.name,
      icon = hit.icon,
    }
  end

  local otherKey = "other"
  table.sort(order, function(a, b)
    if a == otherKey and b ~= otherKey then return false end
    if b == otherKey and a ~= otherKey then return true end
    local na = byKey[a] and byKey[a].name or a
    local nb = byKey[b] and byKey[b].name or b
    return na < nb
  end)
  local sortItems = function(a, b)
    if a.name == b.name then
      return tostring(a.recipeId) < tostring(b.recipeId)
    end
    return a.name < b.name
  end
  local groups = {}
  local total = 0
  for i = 1, #order do
    local g = byKey[order[i]]
    table.sort(g.items, sortItems)
    total = total + #g.items
    groups[#groups + 1] = g
  end
  return groups, total
end

local function FillEnchantMenuTooltip(tooltip, recipeId, name)
  if not tooltip then return end
  recipeId = tonumber(recipeId)
  local title = ResolveEnchantDisplayName(recipeId, name)
  if recipeId and type(C_Spell) == "table" and type(C_Spell.RequestLoadSpellData) == "function" then
    pcall(C_Spell.RequestLoadSpellData, recipeId)
  end
  local drawn = false
  if recipeId and type(tooltip.SetSpellByID) == "function" then
    local ok = pcall(tooltip.SetSpellByID, tooltip, recipeId)
    drawn = ok and true or false
  end
  if not drawn then
    if GameTooltip_SetTitle then
      GameTooltip_SetTitle(tooltip, title)
    elseif tooltip.AddLine then
      tooltip:AddLine(title, 1, 1, 1)
    end
    if recipeId and type(C_Spell) == "table" and type(C_Spell.GetSpellDescription) == "function" then
      local ok, desc = pcall(C_Spell.GetSpellDescription, recipeId)
      if ok and type(desc) == "string" and desc ~= "" then
        if GameTooltip_AddNormalLine then
          GameTooltip_AddNormalLine(tooltip, desc, true)
        elseif tooltip.AddLine then
          tooltip:AddLine(desc, 1, 1, 1, true)
        end
      end
    end
  end
  local R = GR:GetModule("ProfRecipes")
  local meta = R and R.GetMeta and R.GetMeta(recipeId)
  if meta and type(meta.reagents) == "table" then
    for i = 1, #meta.reagents do
      local r = meta.reagents[i]
      local nm = r and (r.name or (r.itemID and ("#" .. tostring(r.itemID))))
      local qty = r and tonumber(r.qty)
      if nm and qty then
        tooltip:AddLine(string.format("%dx %s", qty, nm), 0.7, 0.7, 0.7)
      end
    end
  end
end

local function ApplyEnchantSelection(recipeId, name)
  C.recipeId = tonumber(recipeId) or recipeId
  C.profKey = "ench"
  if C.titleBox then
    C.titleBox:SetText(ResolveEnchantDisplayName(C.recipeId, name))
  end
end

local function AddEnchantMenuButton(parent, hit)
  local btn = parent:CreateButton(hit.name, function()
    ApplyEnchantSelection(hit.recipeId, hit.name)
  end)
  if btn and btn.SetTooltip then
    btn:SetTooltip(function(tooltip)
      FillEnchantMenuTooltip(tooltip, hit.recipeId, hit.name)
    end)
  end
  return btn
end

local function OpenEnchantPicker()
  local groups, total = BuildEnchantGroups()
  if total == 0 then
    if UI.Print then UI:Print(U.L("WORKSHOP_ENCHANT_EMPTY")) end
    return
  end
  local owner = C.enchantPickBtn or C.titleBox or C.frame
  if MenuUtil and MenuUtil.CreateContextMenu then
    MenuUtil.CreateContextMenu(owner, function(_, root)
      if root.SetScrollMode then
        root:SetScrollMode(20 * 12)
      end
      local useSubs = #groups > 1
      for gi = 1, #groups do
        local g = groups[gi]
        local parent = root
        if useSubs then
          parent = root:CreateButton(g.name)
          if parent and parent.SetScrollMode then
            parent:SetScrollMode(20 * 12)
          end
        elseif g.name and g.name ~= U.L("PROF_RECIPE_CAT_OTHER") and root.CreateTitle then
          root:CreateTitle(g.name)
        end
        for i = 1, #g.items do
          AddEnchantMenuButton(parent or root, g.items[i])
        end
      end
    end)
  else
    -- Fallback: cycle next enchant across groups.
    local flat = {}
    for gi = 1, #groups do
      for i = 1, #groups[gi].items do
        flat[#flat + 1] = groups[gi].items[i]
      end
    end
    local cur = C.titleBox and C.titleBox:GetText() or ""
    local idx = 1
    for i = 1, #flat do
      if flat[i].name == cur then
        idx = (i % #flat) + 1
        break
      end
    end
    ApplyEnchantSelection(flat[idx].recipeId, flat[idx].name)
  end
end

-- Standing category icons (gathering first). "" = general (no profKey).
local STANDING_SYMBOL_KEYS = {
  "", "mine", "herb", "skin", "fish", "cook", "alch", "bs", "eng", "lw", "tail",
}

local function StandingSymbolIcon(key)
  if not key or key == "" then return "Interface\\Icons\\INV_Misc_Note_01" end
  local Pros = GR:GetModule("Professions")
  if Pros and Pros.IconPath then return Pros.IconPath(key) end
  return "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function StandingSymbolLabel(key)
  if not key or key == "" then return U.L("WORKSHOP_STANDING_GENERAL") end
  local Pros = GR:GetModule("Professions")
  if Pros and Pros.DisplayName then return Pros.DisplayName(key) end
  return key
end

local function MarkStandingSymbols()
  if not C.symbolBtns then return end
  local cur = C.profKey or ""
  for i = 1, #C.symbolBtns do
    local btn = C.symbolBtns[i]
    if btn then
      local on = (btn.profKey or "") == cur
      if btn.border then
        if on then
          btn.border:SetVertexColor(1, 0.82, 0.2, 1)
          btn.border:Show()
        else
          btn.border:SetVertexColor(0.3, 0.3, 0.3, 0.6)
          btn.border:Show()
        end
      end
    end
  end
end

local function UpdateTitleRow()
  local preset = C.preset or "item"
  local showTitle = (preset == "standing" or preset == "enchant" or preset == "raid")
  local showKind = (preset ~= "raid" and preset ~= "standing")
  if C.titleLbl then
    if showTitle then
      C.titleLbl:SetText(preset == "enchant" and U.L("WORKSHOP_FIELD_ENCHANT") or U.L("WORKSHOP_FIELD_TITLE"))
      C.titleLbl:Show()
    else
      C.titleLbl:Hide()
    end
  end
  if C.titleBox then
    if showTitle then
      C.titleBox:SetWidth(preset == "enchant" and 300 or 420)
      C.titleBox:Show()
    else
      C.titleBox:SetText("")
      C.titleBox:Hide()
    end
  end
  if C.enchantPickBtn then
    if preset == "enchant" then
      C.enchantPickBtn:Show()
    else
      C.enchantPickBtn:Hide()
    end
  end
  if C.kindLbl then
    if showKind then C.kindLbl:Show() else C.kindLbl:Hide() end
  end
  if C.kindHelp then
    if showKind then C.kindHelp:Show() else C.kindHelp:Hide() end
  end
  if C.kindHelpLbl then
    if showKind then C.kindHelpLbl:Show() else C.kindHelpLbl:Hide() end
  end
  if C.kindOffer then
    if showKind then C.kindOffer:Show() else C.kindOffer:Hide() end
  end
  if C.kindOfferLbl then
    if showKind then C.kindOfferLbl:Show() else C.kindOfferLbl:Hide() end
  end
end

--- Single board/detail status from entry state.
function F.EntryStatus(e)
  if not e then return U.L("WORKSHOP_FILTER_OPEN") end
  local st = e.status or "open"
  if st == "cancelled" then return U.L("WORKSHOP_STATUS_CANCELLED") end
  if st == "closed" then return U.L("WORKSHOP_STATUS_DONE") end
  if e.targetQty then
    local target = tonumber(e.targetQty) or 0
    local conf = WL.SumConfirmed(e)
    local free = math.max(0, target - WL.SumPledged(e))
    if target > 0 and conf >= target then return U.L("WORKSHOP_STATUS_DELIVERED") end
    if free == 0 then return U.L("WORKSHOP_STATUS_FULL") end
    return string.format(U.L("WORKSHOP_STATUS_FREE"), free)
  end
  return U.L("WORKSHOP_FILTER_OPEN")
end

function F.AssigneeNameList(e)
  local names = {}
  if type(e) ~= "table" or type(e.assignees) ~= "table" then return names end
  for key, _ in pairs(e.assignees) do
    names[#names + 1] = (U.ShortName and U.ShortName(key)) or key
  end
  table.sort(names)
  return names
end

local function BankTabName(tabIndex)
  tabIndex = tonumber(tabIndex) or 1
  if type(GetGuildBankTabInfo) == "function" then
    local ok, name = pcall(GetGuildBankTabInfo, tabIndex)
    if ok and type(name) == "string" and name ~= "" then
      return name
    end
  end
  return string.format(U.L("WORKSHOP_BANK_TAB"), tabIndex)
end

local function NumBankTabs()
  if type(GetNumGuildBankTabs) == "function" then
    local ok, n = pcall(GetNumGuildBankTabs)
    if ok and tonumber(n) and tonumber(n) >= 1 then
      return math.min(MAX_BANK_TABS, math.floor(tonumber(n)))
    end
  end
  return MAX_BANK_TABS
end

function ResolveItemLabel(itemId)
  itemId = tonumber(itemId)
  if not itemId then return "" end
  local R = GR:GetModule("ProfRecipes")
  if R and R.ResolveItemName then
    local name = select(1, R.ResolveItemName(itemId, nil))
    if name and name ~= "" then return name end
  end
  if type(C_Item) == "table" and type(C_Item.GetItemNameByID) == "function" then
    local ok, name = pcall(C_Item.GetItemNameByID, itemId)
    if ok and type(name) == "string" and name ~= "" then return name end
  end
  return string.format(U.L("WORKSHOP_ITEM_ID"), itemId)
end

local function ResolveItemIcon(itemId)
  itemId = tonumber(itemId)
  if not itemId then return nil end
  if type(C_Item) == "table" and type(C_Item.GetItemIconByID) == "function" then
    local ok, tex = pcall(C_Item.GetItemIconByID, itemId)
    if ok and tex then return tex end
  end
  return nil
end

--- Left context: item+delivery, due date, or assignees.
function F.BoardContext(e)
  if not e then return "" end
  if e.targetQty then
    local itemName = ResolveItemLabel(F.PrimaryItemId(e))
    local dest = MethodLabel(e.deliveryMethod)
    if e.deliveryMethod == "guildbank" then
      local tab = e.destination and tonumber(e.destination.tabIndex) or 1
      dest = dest .. " · " .. BankTabName(tab)
    end
    if itemName ~= "" then
      return itemName .. " · " .. dest
    end
    return dest
  end
  if e.dueAt and tonumber(e.dueAt) > 0 then
    return string.format(U.L("WORKSHOP_DUE"), tostring(e.dueAt))
  end
  local names = F.AssigneeNameList(e)
  if #names == 0 then return U.L("WORKSHOP_UNASSIGNED") end
  return string.format(U.L("WORKSHOP_ASSIGNED"), table.concat(names, ", "))
end

function F.StickyProgressLine(e)
  if not e or not e.targetQty then return F.BoardContext(e) end
  local conf = WL.SumConfirmed(e)
  local pled = WL.SumPledged(e)
  local free = math.max(0, (tonumber(e.targetQty) or 0) - pled)
  local still = math.max(0, pled - conf)
  return string.format(U.L("WORKSHOP_PROGRESS"), conf, still, free)
end

function F.DetailContext(e)
  if not e then return "" end
  local ctx = F.BoardContext(e)
  if e.targetQty then
    local prog = F.StickyProgressLine(e)
    if ctx ~= "" then return ctx .. " · " .. prog end
    return prog
  end
  return ctx
end

function F.DeliveryMethodIcon(method)
  if method == "guildbank" then return "Interface\\Icons\\INV_Misc_Coin_02" end
  if method == "manual" then return "Interface\\Icons\\INV_Misc_Bag_10" end
  return "Interface\\Icons\\INV_Letter_15"
end

--- Flat item list for detail rows (items[] or legacy itemId).
function F.DetailItemList(e)
  local list = {}
  if type(e) ~= "table" then return list end
  if type(e.items) == "table" and #e.items > 0 then
    for i = 1, #e.items do
      local it = e.items[i]
      local id = it and tonumber(it.itemId)
      if id and id >= 1 then
        list[#list + 1] = {
          itemId = id,
          targetQty = math.max(0, math.floor(tonumber(it.targetQty) or 0)),
        }
      end
    end
  else
    local id = tonumber(e.itemId)
    if id and id >= 1 then
      list[1] = {
        itemId = id,
        targetQty = math.max(0, math.floor(tonumber(e.targetQty) or 0)),
      }
    end
  end
  return list
end

local function HideDetailItemRows()
  for i = 1, #(HD.itemRows or {}) do
    local row = HD.itemRows[i]
    if row then row:Hide() end
  end
  if HD.deliveryRow then HD.deliveryRow:Hide() end
end

local function TextBlockHeight(lines)
  local n = 0
  for i = 1, #(lines or {}) do
    if lines[i] ~= nil and tostring(lines[i]) ~= "" then
      n = n + 1
    elseif lines[i] == "" then
      n = n + 1
    end
  end
  if n == 0 then return 0 end
  return n * (LY.LINE_H or 16)
end

--- Overview: topFS + item rows + delivery badge + bottomFS.
-- deliveryText: optional dest line (icon from e.deliveryMethod)
function F.LayoutDetailOverview(e, topLines, bottomLines, deliveryText)
  HideDetailItemRows()
  if HD.bodyFS then
    HD.bodyFS:SetText("")
    HD.bodyFS:Hide()
  end
  local y = -4
  local topH = TextBlockHeight(topLines)
  if HD.topFS then
    HD.topFS:ClearAllPoints()
    HD.topFS:SetPoint("TOPLEFT", 4, y)
    HD.topFS:SetWidth(520)
    HD.topFS:SetText(table.concat(topLines or {}, "\n"))
    if topH > 0 then
      HD.topFS:Show()
      y = y - topH - 6
    else
      HD.topFS:SetText("")
      HD.topFS:Hide()
    end
  end

  local items = F.DetailItemList(e)
  local rowH = LY.DETAIL_ITEM_H or 30
  local iconSz = LY.DETAIL_ITEM_ICON or 22
  local helpW = LY.DETAIL_HELP_W or 90
  local maxRows = math.min(#items, MAX_ITEM_ROWS or 8)
  local bag = DetailBag(e)
  local viewer = PlayerKey()
  for i = 1, #(HD.itemRows or {}) do
    local row = HD.itemRows[i]
    local it = (i <= maxRows) and items[i] or nil
    if row and it then
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 4, y)
      row:SetPoint("TOPRIGHT", -4, y)
      row:SetHeight(rowH)
      row._itemId = it.itemId
      if row.icon then
        row.icon:SetSize(iconSz, iconSz)
        row.icon:SetTexture(ResolveItemIcon(it.itemId) or "Interface\\Icons\\INV_Misc_QuestionMark")
      end
      local editing = OV.mode and OV.frame and OV.frame:IsShown()
        and tonumber(OV.itemId) == tonumber(it.itemId)
      local action = WL.NextPrimaryForItem(e, viewer, bag, it.itemId)
      local showHelp = (not editing) and (action == "help" or action == "claim" or action == "prepare")
      if row.helpBtn then
        if showHelp then
          row.helpBtn:SetText(PrimaryLabel(action) or U.L("WORKSHOP_HELP_ME"))
          row.helpBtn._action = action
          row.helpBtn._itemId = it.itemId
          row.helpBtn:Show()
        else
          row.helpBtn:Hide()
          if not editing then
            row.helpBtn._action = nil
            row.helpBtn._itemId = nil
          end
        end
      end
      if row.nameFS then
        row.nameFS:ClearAllPoints()
        row.nameFS:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
        if editing and OV.minusBtn then
          row.nameFS:SetPoint("RIGHT", OV.minusBtn, "LEFT", -6, 0)
        elseif showHelp and row.helpBtn then
          row.nameFS:SetPoint("RIGHT", row.helpBtn, "LEFT", -6, 0)
        else
          row.nameFS:SetPoint("RIGHT", -8, 0)
        end
        row.nameFS:SetText(string.format("%d × %s", it.targetQty, ResolveItemLabel(it.itemId)))
        if T and T.SetTextColor then T.SetTextColor(row.nameFS, T.TEXT_BODY or T.TEXT) end
      end
      if T and T.ApplyRowChrome then
        T.ApplyRowChrome(row, i, false)
      elseif row.bg then
        row.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
        row.bg:SetVertexColor(0.05, 0.06, 0.05, (i % 2 == 0) and 0.45 or 0.28)
      end
      row:Show()
      if editing then
        AttachQtyToRow(row)
      end
      y = y - rowH - 2
    elseif row then
      row._itemId = nil
      if row.helpBtn then row.helpBtn:Hide() end
      row:Hide()
    end
  end
  if maxRows > 0 then y = y - 4 end

  deliveryText = deliveryText and tostring(deliveryText) or ""
  if HD.deliveryRow and deliveryText ~= "" then
    HD.deliveryRow:ClearAllPoints()
    HD.deliveryRow:SetPoint("TOPLEFT", 4, y)
    HD.deliveryRow:SetPoint("TOPRIGHT", -4, y)
    HD.deliveryRow:SetHeight(rowH)
    if HD.deliveryRow.icon then
      HD.deliveryRow.icon:SetSize(iconSz, iconSz)
      HD.deliveryRow.icon:SetTexture(F.DeliveryMethodIcon(e and e.deliveryMethod))
    end
    if HD.deliveryRow.labelFS then
      HD.deliveryRow.labelFS:SetText(deliveryText)
      if T and T.SetTextColor then
        T.SetTextColor(HD.deliveryRow.labelFS, T.GOLD or T.WARM or T.TEXT_BODY)
      end
    end
    if T and T.ApplyRowChrome then
      T.ApplyRowChrome(HD.deliveryRow, (maxRows or 0) + 1, false)
    elseif HD.deliveryRow.bg then
      HD.deliveryRow.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
      HD.deliveryRow.bg:SetVertexColor(0.06, 0.07, 0.05, 0.5)
    end
    HD.deliveryRow:Show()
    y = y - rowH - 6
  elseif HD.deliveryRow then
    HD.deliveryRow:Hide()
  end

  local bottomH = TextBlockHeight(bottomLines)
  if HD.bottomFS then
    HD.bottomFS:ClearAllPoints()
    HD.bottomFS:SetPoint("TOPLEFT", 4, y)
    HD.bottomFS:SetWidth(520)
    HD.bottomFS:SetText(table.concat(bottomLines or {}, "\n"))
    if bottomH > 0 then
      HD.bottomFS:Show()
      y = y - bottomH
    else
      HD.bottomFS:SetText("")
      HD.bottomFS:Hide()
    end
  end

  local totalH = math.max(200, -y + 24)
  if HD.detailChild then HD.detailChild:SetHeight(totalH) end
  return totalH
end

local function LayoutDetailPlainText(lines)
  HideDetailItemRows()
  if OV.frame and OV.mode then
    OV.frame:Hide()
    OV.mode = nil
    OV.itemId = nil
    OV.row = nil
  end
  if HD.topFS then HD.topFS:Hide() end
  if HD.bottomFS then HD.bottomFS:Hide() end
  if HD.deliveryRow then HD.deliveryRow:Hide() end
  local text = table.concat(lines or {}, "\n")
  if HD.bodyFS then
    HD.bodyFS:ClearAllPoints()
    HD.bodyFS:SetPoint("TOPLEFT", 4, -4)
    HD.bodyFS:SetWidth(520)
    HD.bodyFS:SetText(text)
    HD.bodyFS:Show()
  end
  local h = math.max(200, TextBlockHeight(lines) + 24)
  if HD.detailChild then HD.detailChild:SetHeight(h) end
end

--- raid | enchant | item | standing
function F.EntryKind(e)
  if not e then return "standing" end
  if e.raidPin then return "raid" end
  local hasItem = tonumber(e.itemId) or (type(e.items) == "table" and e.items[1] and tonumber(e.items[1].itemId))
  if tonumber(e.recipeId) then return "enchant" end
  if e.profKey == "ench" and not hasItem and not e.targetQty then return "enchant" end
  if e.targetQty or hasItem then return "item" end
  return "standing"
end

function F.EntryKindBadge(e)
  local kind = F.EntryKind(e)
  if kind == "raid" then return U.L("WORKSHOP_RAID_BADGE") end
  if kind == "enchant" then return U.L("WORKSHOP_BADGE_ENCHANT") end
  if kind == "item" then return U.L("WORKSHOP_BADGE_ITEM") end
  return U.L("WORKSHOP_BADGE_STANDING")
end

function F.KindIcon(e)
  local id = F.PrimaryItemId(e)
  local tex = id and ResolveItemIcon(id)
  if tex then return tex end
  local kind = F.EntryKind(e)
  if kind == "enchant" then
    return "Interface\\Icons\\Trade_Engraving"
  end
  if kind == "raid" then
    return "Interface\\Icons\\INV_Misc_GroupLooking"
  end
  if e and e.profKey then
    local Pros = GR:GetModule("Professions")
    if Pros and Pros.IconPath then
      local path = Pros.IconPath(e.profKey)
      if path then return path end
    end
  end
  if kind == "standing" then return "Interface\\Icons\\INV_Misc_Note_01" end
  if e and e.targetQty then return "Interface\\Icons\\INV_Misc_Bag" end
  if e and e.dueAt and tonumber(e.dueAt) > 0 then return "Interface\\Icons\\INV_Misc_Note_01" end
  return "Interface\\Icons\\INV_Misc_GroupLooking"
end

--- Unique profession keys for entry items (stable order).
function F.EntryProfKeys(e, itemProfById)
  local order, seen = {}, {}
  local function addKey(pk)
    if type(pk) ~= "string" or pk == "" or seen[pk] then return end
    seen[pk] = true
    order[#order + 1] = pk
  end
  local function addFromItem(itemId)
    itemId = tonumber(itemId)
    if not itemId or type(itemProfById) ~= "table" then return end
    local p = itemProfById[itemId]
    if type(p) == "string" then
      addKey(p)
    elseif type(p) == "table" then
      for k, v in pairs(p) do
        if v == true then addKey(k) elseif type(v) == "string" then addKey(v) end
      end
    end
  end
  if type(e) ~= "table" then return order end
  if type(e.items) == "table" then
    for i = 1, #e.items do
      addFromItem(e.items[i] and e.items[i].itemId)
    end
  end
  addFromItem(e.itemId)
  if #order == 0 and type(e.profKey) == "string" then
    addKey(e.profKey)
  end
  return order
end

local function HideBoardIcons(row)
  if not row then return end
  if row.icons then
    for i = 1, #row.icons do
      if row.icons[i] then row.icons[i]:Hide() end
    end
  elseif row.icon then
    row.icon:Hide()
  end
end

local function EntryItemIds(e)
  local ids = {}
  if type(e) ~= "table" then return ids end
  if type(e.items) == "table" and #e.items > 0 then
    for i = 1, #e.items do
      local id = tonumber(e.items[i] and e.items[i].itemId)
      if id and id >= 1 then ids[#ids + 1] = id end
    end
  elseif tonumber(e.itemId) then
    ids[1] = tonumber(e.itemId)
  end
  return ids
end

--- Layout 1..N item/profession/kind icons; returns used width from row left.
function F.PaintBoardIcons(row, e, itemProfById)
  if not row or not row.icons then
    if row and row.icon then
      row.icon:Show()
      row.icon:SetSize(LY.ICON_SZ, LY.ICON_SZ)
      row.icon:ClearAllPoints()
      row.icon:SetPoint("LEFT", 6, 0)
      row.icon:SetTexture(F.KindIcon(e))
    end
    return 6 + LY.ICON_SZ
  end
  local paths = {}
  local itemIds = EntryItemIds(e)
  if #itemIds >= 2 then
    for i = 1, math.min(#itemIds, LY.ICON_MAX) do
      paths[#paths + 1] = ResolveItemIcon(itemIds[i])
        or "Interface\\Icons\\INV_Misc_QuestionMark"
    end
  else
    local keys = F.EntryProfKeys(e, itemProfById)
    local Pros = GR:GetModule("Professions")
    if #keys >= 2 and Pros and Pros.IconPath then
      for i = 1, math.min(#keys, LY.ICON_MAX) do
        paths[#paths + 1] = Pros.IconPath(keys[i])
      end
    else
      paths[1] = F.KindIcon(e)
    end
  end
  local n = #paths
  local sz = LY.ICON_SZ
  local gap = 2
  if n >= 4 then
    sz = 16
  elseif n >= 2 then
    sz = 22
  end
  for i = 1, LY.ICON_MAX do
    local tex = row.icons[i]
    if tex then
      if i <= n then
        tex:ClearAllPoints()
        tex:SetSize(sz, sz)
        tex:SetPoint("LEFT", 6 + (i - 1) * (sz + gap), 0)
        tex:SetTexture(paths[i] or "Interface\\Icons\\INV_Misc_QuestionMark")
        tex:Show()
      else
        tex:Hide()
      end
    end
  end
  row.icon = row.icons[1]
  return 6 + n * sz + math.max(0, n - 1) * gap
end

--- recipeId → profKey for recipes with ≥1 guild crafter.
local function GuildCraftProfByRecipe()
  local R = GR:GetModule("ProfRecipes")
  local out = {}
  if not (R and R.BuildGuildRecipeIndex) then return out end
  local index = R.BuildGuildRecipeIndex() or {}
  for i = 1, #index do
    local row = index[i]
    if row and tonumber(row.recipeId) and type(row.profKey) == "string"
        and type(row.crafters) == "table" and #row.crafters > 0 then
      out[tonumber(row.recipeId)] = row.profKey
    end
  end
  return out
end

--- itemId → { [profKey] = true } for guild-craftable outputs only.
local function BuildItemProfMap()
  local R = GR:GetModule("ProfRecipes")
  local map = {}
  local byRecipe = GuildCraftProfByRecipe()
  for recipeId, profKey in pairs(byRecipe) do
    local meta = R and R.GetMeta and R.GetMeta(recipeId)
    local oid = meta and tonumber(meta.outputItemID)
    if oid and oid >= 1 then
      map[oid] = map[oid] or {}
      map[oid][profKey] = true
    end
  end
  return map
end

local function ViewerProfKeys()
  local set = {}
  local Pros = GR:GetModule("Professions")
  if not (Pros and Pros.GetAll) then return set end
  local me = U.NormalizeName and U.NormalizeName(U.PlayerName and U.PlayerName() or "") or ""
  if me == "" then return set end
  local entry = Pros:GetAll()[me]
  if type(entry) ~= "table" or type(entry.list) ~= "table" then return set end
  for i = 1, #entry.list do
    local row = entry.list[i]
    local key = row and row.key
    if type(key) == "string" and key ~= "" then set[key] = true end
  end
  return set
end

local function InferProfKeyFromItems(items)
  local map = BuildItemProfMap()
  local found = nil
  for i = 1, #(items or {}) do
    local id = tonumber(items[i] and items[i].itemId)
    local profs = id and map[id]
    if type(profs) == "table" then
      for pk, on in pairs(profs) do
        if on then
          if found and found ~= pk then return nil end
          found = pk
        end
      end
    end
  end
  return found
end

local function BuildItemCatalog()
  local raw = {}
  local R = GR:GetModule("ProfRecipes")
  local byRecipe = GuildCraftProfByRecipe()
  for recipeId, _ in pairs(byRecipe) do
    local m = R and R.GetMeta and R.GetMeta(recipeId)
    if type(m) == "table" then
      local oid = tonumber(m.outputItemID)
      if oid and oid >= 1 then
        local name = m.name or ""
        if R.ResolveItemName then
          local n = select(1, R.ResolveItemName(oid, name))
          if n and n ~= "" then name = n end
        end
        raw[#raw + 1] = { itemId = oid, name = name, icon = m.icon }
      end
    end
  end
  return WIS.DedupeByItemId(raw)
end

local function EnsureCatalog()
  local R = GR:GetModule("ProfRecipes")
  local epoch = R and R.GetOwnerEpoch and tostring(R.GetOwnerEpoch() or "") or ""
  local n = 0
  local byRecipe = GuildCraftProfByRecipe()
  for _ in pairs(byRecipe) do n = n + 1 end
  local key = epoch .. "|craft|" .. tostring(n)
  if C.catalog and C.catalogEpoch == key then return C.catalog end
  C.catalog = BuildItemCatalog()
  C.catalogEpoch = key
  return C.catalog
end

local function HideSuggest()
  if C.suggestFrame then C.suggestFrame:Hide() end
  C.suggest = nil
  C.suggestHi = 0
end

local function UpdateBackButton()
  if not HD.backBtn then return end
  if returnTo == "general" then
    HD.backBtn:SetText(U.L("WORKSHOP_BACK_OVERVIEW"))
    HD.backBtn:SetWidth(120)
  else
    HD.backBtn:SetText(U.L("WORKSHOP_BACK"))
    HD.backBtn:SetWidth(90)
  end
end

local function ShowList()
  selectedId = nil
  HideSuggest()
  if OV.frame then
    OV.frame:Hide()
    OV.mode = nil
    OV.itemId = nil
    OV.row = nil
  end
  if B.detailChrome then B.detailChrome:Hide() end
  if B.listChrome then B.listChrome:Show() end
  if C.frame then C.frame:Hide() end
  UI.RefreshWorkshopBoard()
end

local function ShowDetail(id, opts)
  opts = opts or {}
  selectedId = id
  lastSelectedId = id
  if opts.returnTo == "general" or opts.returnTo == "board" then
    returnTo = opts.returnTo
  elseif not opts.keepReturnTo then
    returnTo = "board"
  end
  UpdateBackButton()
  HideSuggest()
  if B.listChrome then
    if B.listScroll and B.listScroll.GetVerticalScroll then
      scrollY = B.listScroll:GetVerticalScroll() or 0
    end
    B.listChrome:Hide()
  end
  if C.frame then C.frame:Hide() end
  if B.detailChrome then B.detailChrome:Show() end
  SaveUiSnap()
  -- Unread badge: only opening a real job detail marks it read.
  if id and not IsDemoId(id) and WL.MarkWorkshopRead then
    local ws = Bag()
    if ws and WL.MarkWorkshopRead(ws, id) then
      GR:SendMessage("WORKSHOP_READ", id)
    end
  end
  UI.RefreshWorkshopDetail()
end

local function GoBackFromDetail()
  SaveUiSnap()
  local dest = returnTo
  returnTo = "board"
  ShowList()
  if dest == "general" and UI and UI.ShowTab then
    UI:ShowTab("general")
  end
end

local function MarkFilters()
  for id, btn in pairs(B.filterBtns) do
    if T and T.StyleTabButton then
      T.StyleTabButton(btn, id == filter)
    end
  end
end

local function MarkViews()
  for id, btn in pairs(HD.viewBtns) do
    if T and T.StyleTabButton then
      T.StyleTabButton(btn, id == detailView)
    end
  end
end

local function SetFilter(id)
  filter = id
  MarkFilters()
  SaveUiSnap()
  UI.RefreshWorkshopBoard()
end

local function BuildBoardDisplay(list)
  local raid, normal = {}, {}
  for i = 1, #list do
    local e = list[i]
    if e.raidPin then
      raid[#raid + 1] = e
    else
      normal[#normal + 1] = e
    end
  end
  local out = {}
  if #raid > 0 then
    out[#out + 1] = { _section = "raid" }
    for i = 1, #raid do out[#out + 1] = raid[i] end
  end
  if #normal > 0 then
    out[#out + 1] = { _section = "normal" }
    for i = 1, #normal do out[#out + 1] = normal[i] end
  end
  return out
end

local function CanShowRaidControls()
  -- Optional Modules/WorkshopDevUnlock.lua (omitted from CurseForge zip).
  if GR.WorkshopDevUnlockLeaderPresets then return true end
  return U.IsGuildOfficer and U.IsGuildOfficer() or false
end

local function PaintRowBg(tex, r, g, b, a)
  if not tex then return end
  tex:SetTexture("Interface\\Buttons\\WHITE8X8")
  tex:SetVertexColor(r, g, b, a or 1)
end

function F.PaintBoardRow(row, e)
  if e and e._section then
    row.entryId = nil
    row.isSection = true
    row:EnableMouse(false)
    PaintRowBg(row.bg, 0.08, 0.09, 0.08, 0.55)
    HideBoardIcons(row)
    row.statusFS:SetText("")
    row.titleFS:ClearAllPoints()
    row.titleFS:SetPoint("LEFT", 8, 0)
    row.titleFS:SetWidth(LY.LIST_W - 16)
    row.titleFS:SetText(e._section == "raid" and U.L("WORKSHOP_SECTION_RAID") or U.L("WORKSHOP_SECTION_NORMAL"))
    row.metaFS:SetText("")
    row:Show()
    return
  end
  if not e then
    row.entryId = nil
    row.isSection = nil
    row:EnableMouse(false)
    HideBoardIcons(row)
    row:Hide()
    return
  end
  row.entryId = e.id
  row.isSection = nil
  row:EnableMouse(true)
  local selected = lastSelectedId and e.id == lastSelectedId
  if T and T.ApplyRowChrome then
    T.ApplyRowChrome(row, row._amRowIndex or 0, selected)
  else
    PaintRowBg(row.bg, selected and 0.12 or 0.05, selected and 0.28 or 0.06, selected and 0.16 or 0.05, selected and 0.85 or 0.35)
  end
  local iconW = F.PaintBoardIcons(row, e, B._itemProfById)
  local textW = LY.LIST_W - iconW - 12 - LY.STATUS_COL_W - 10
  if textW < 80 then textW = 80 end
  row.titleFS:ClearAllPoints()
  row.titleFS:SetPoint("TOPLEFT", row, "TOPLEFT", iconW + 6, -4)
  row.titleFS:SetWidth(textW)
  row.metaFS:ClearAllPoints()
  row.metaFS:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", iconW + 6, 4)
  row.metaFS:SetWidth(textW)
  row.statusFS:SetWidth(LY.STATUS_COL_W)
  local badge = F.EntryKindBadge(e)
  local titleBytes = math.max(24, math.floor(textW * 0.7))
  local title = Trunc(F.DisplayTitle(e), titleBytes)
  row.titleFS:SetText(badge .. " " .. title)
  if T and T.SetTextColor then
    T.SetTextColor(row.titleFS, T.GOLD or T.WARM)
    T.SetTextColor(row.metaFS, T.TEXT_BODY or T.TEXT)
    T.SetTextColor(row.statusFS, T.TEXT_BODY or T.TEXT)
  end
  row.metaFS:SetText(Trunc(F.BoardContext(e), math.max(24, math.floor(textW * 0.85))))
  row.statusFS:SetText(F.EntryStatus(e))
  row:Show()
end

local function EnsureBoardRow(i)
  if B.rows[i] then return B.rows[i] end
  if not B.listChild then return nil end
  local row = CreateFrame("Button", nil, B.listChild)
  row:SetHeight(LY.ROW_H - 2)
  row:RegisterForClicks("LeftButtonUp")
  row._amRowIndex = i
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()
  PaintRowBg(row.bg, 0.05, 0.06, 0.05, 0.35)
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row.icons = {}
  for ii = 1, LY.ICON_MAX do
    local tex = row:CreateTexture(nil, "ARTWORK")
    tex:SetSize(LY.ICON_SZ, LY.ICON_SZ)
    tex:SetPoint("LEFT", 6 + (ii - 1) * (LY.ICON_SZ + 2), 0)
    tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    tex:Hide()
    row.icons[ii] = tex
  end
  row.icon = row.icons[1]
  row.icon:Show()
  row.statusFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  row.statusFS:SetPoint("RIGHT", -6, 0)
  row.statusFS:SetWidth(LY.STATUS_COL_W)
  row.statusFS:SetJustifyH("RIGHT")
  row.statusFS:SetWordWrap(false)
  row.titleFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.titleFS:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 2)
  row.titleFS:SetWidth(LY.LIST_W - LY.ICON_SZ - LY.STATUS_COL_W - 24)
  row.titleFS:SetJustifyH("LEFT")
  row.titleFS:SetWordWrap(false)
  row.metaFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  row.metaFS:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, -2)
  row.metaFS:SetWidth(LY.LIST_W - LY.ICON_SZ - LY.STATUS_COL_W - 24)
  row.metaFS:SetJustifyH("LEFT")
  row.metaFS:SetWordWrap(false)
  if T and T.SetTextColor then T.SetTextColor(row.metaFS, T.MUTED) end
  row:SetScript("OnClick", function(self)
    if self.isSection then return end
    if self.entryId then ShowDetail(self.entryId) end
  end)
  row:Hide()
  B.rows[i] = row
  return row
end

function UI.RefreshWorkshopBoard()
  if not B.listChrome or not B.listChrome:IsShown() then return end
  MarkFilters()
  local ws = Bag()
  B._itemProfById = BuildItemProfMap()
  local list = WL.List(ws, filter, PlayerKey(), U.WallTime and U.WallTime() or 0, {
    viewerProfs = ViewerProfKeys(),
    itemProfById = B._itemProfById,
  })
  local display = BuildBoardDisplay(list)
  if B.emptyText then
    if #list == 0 then
      B.emptyText:Show()
      B.emptyText:SetText(U.L("WORKSHOP_EMPTY"))
    else
      B.emptyText:Hide()
    end
  end
  local n = #display
  -- Grow row pool past the initial 40 so every listed job (up to MAX_ENTRIES) is reachable.
  local maxRows = math.max(LY.NUM_ROWS, math.min(n, (WL.MAX_ENTRIES or 200) + 8))
  if B.listChild then
    B.listChild:SetHeight(math.max(LY.ROW_H, n * LY.ROW_H))
  end
  for i = 1, maxRows do
    local row = EnsureBoardRow(i)
    if row then
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 0, -((i - 1) * LY.ROW_H))
      row:SetPoint("TOPRIGHT", 0, -((i - 1) * LY.ROW_H))
      if i <= n then
        F.PaintBoardRow(row, display[i])
      else
        row:Hide()
        row.entryId = nil
      end
    end
  end
  if B.listScroll and B.listScroll.SetVerticalScroll then
    B.listScroll:SetVerticalScroll(scrollY or 0)
  end
end

function F.ActionGroupWidth()
  local w = 0
  local n = 0
  local function addBtn(btn)
    if btn and btn.IsShown and btn:IsShown() then
      w = w + (btn:GetWidth() or 0)
      n = n + 1
    end
  end
  addBtn(HD.moreBtn)
  addBtn(HD.actionBtn)
  if HD.statusFS and HD.statusFS.IsShown and HD.statusFS:IsShown() then
    local sw = HD.statusFS:GetStringWidth()
    if not sw or sw < 40 then sw = LY.STATUS_COL_W end
    w = w + sw
    n = n + 1
  end
  if n > 1 then w = w + (n - 1) * 4 end
  return w + 8
end

function F.LayoutDetailHeaderText()
  local backW = (HD.backBtn and HD.backBtn:GetWidth()) or 70
  local inset = (T and T.INSET) or 8
  local avail = math.max(80, LY.DETAIL_W - inset - backW - 8 - F.ActionGroupWidth())
  if HD.titleFS then
    HD.titleFS:SetWidth(avail)
    HD.titleFS:SetWordWrap(false)
  end
  if HD.progressFS then
    HD.progressFS:SetWidth(avail)
    HD.progressFS:SetWordWrap(false)
  end
  return avail
end

PrimaryLabel = function(key)
  if key == "help" then return U.L("WORKSHOP_HELP_ME") end
  if key == "claim" then return U.L("WORKSHOP_CLAIM_OFFER") end
  if key == "prepare" then return U.L("WORKSHOP_DELIVER") end
  if key == "join_appt" then return U.L("WORKSHOP_JOIN_APPT") end
  if key == "take_standing" then return U.L("WORKSHOP_TAKE_STANDING") end
  if key == "manage" then return U.L("WORKSHOP_MANAGE") end
  if key == "pending" then return U.L("WORKSHOP_PENDING_STATUS") end
  if key == "in_transit" then return U.L("WORKSHOP_IN_TRANSIT") end
  if key == "delivered_self" then return U.L("WORKSHOP_SELF_DELIVERED") end
  return nil
end

local function HideHeaderActions()
  if HD.actionBtn then HD.actionBtn:Hide() end
  if HD.primaryBtn then HD.primaryBtn:Hide() end
  if HD.moreBtn then HD.moreBtn:Hide() end
  if HD.deleteBtn then HD.deleteBtn:Hide() end
  if HD.withdrawBtn then HD.withdrawBtn:Hide() end
  if HD.deliverBtn then HD.deliverBtn:Hide() end
  if HD.raidBtn then HD.raidBtn:Hide() end
  if HD.statusFS then HD.statusFS:Hide() end
  if HD.moreMenu then HD.moreMenu:Hide() end
end

local function DeliveryDestLine(e)
  if e.deliveryMethod == "guildbank" then
    local tab = e.destination and tonumber(e.destination.tabIndex) or 1
    return string.format(U.L("WORKSHOP_BANK_PUT"), BankTabName(tab))
  end
  if e.deliveryMethod == "manual" then
    return U.L("WORKSHOP_HAND_OVER")
  end
  local who = U.ShortName and U.ShortName(e.creatorKey) or e.creatorKey
  if e.kind == "offer" then
    return string.format(U.L("WORKSHOP_DELIVERY_TO"), MethodLabel(e.deliveryMethod))
  end
  return string.format(U.L("WORKSHOP_MAIL_TO"), who)
end

local function FindDetailItemRow(itemId)
  itemId = tonumber(itemId)
  if not itemId then return nil end
  for i = 1, #(HD.itemRows or {}) do
    local row = HD.itemRows[i]
    if row and row:IsShown() and tonumber(row._itemId) == itemId then
      return row
    end
  end
  return nil
end

local function ParkQtyFrame()
  if not OV.frame then return end
  OV.frame:Hide()
  OV.frame:ClearAllPoints()
  local park = OV.parkParent or HD.detailChild
  if park then
    OV.frame:SetParent(park)
    OV.frame:SetPoint("TOPLEFT", park, "TOPLEFT", 0, 0)
  end
  OV.row = nil
end

--- Compact − / qty / + / confirm / cancel on the right of an item row.
AttachQtyToRow = function(row)
  if not OV.frame or not row then return end
  OV.row = row
  OV.frame:SetParent(row)
  OV.frame:ClearAllPoints()
  OV.frame:SetAllPoints(row)
  if OV.promptFS then OV.promptFS:Hide() end
  if row.helpBtn then row.helpBtn:Hide() end
  -- Right cluster: cancel | confirm | + | qty | −
  if OV.cancelBtn then
    OV.cancelBtn:ClearAllPoints()
    OV.cancelBtn:SetSize(72, 20)
    OV.cancelBtn:SetPoint("RIGHT", -2, 0)
  end
  if OV.confirmBtn then
    OV.confirmBtn:ClearAllPoints()
    local confW = (OV.mode == "prepare") and 165 or 118
    OV.confirmBtn:SetSize(confW, 20)
    OV.confirmBtn:SetPoint("RIGHT", OV.cancelBtn, "LEFT", -4, 0)
  end
  if OV.plusBtn then
    OV.plusBtn:ClearAllPoints()
    OV.plusBtn:SetSize(22, 20)
    OV.plusBtn:SetPoint("RIGHT", OV.confirmBtn, "LEFT", -6, 0)
  end
  if OV.qtyBox then
    OV.qtyBox:ClearAllPoints()
    OV.qtyBox:SetSize(36, 18)
    OV.qtyBox:SetPoint("RIGHT", OV.plusBtn, "LEFT", -4, 0)
  end
  if OV.minusBtn then
    OV.minusBtn:ClearAllPoints()
    OV.minusBtn:SetSize(22, 20)
    OV.minusBtn:SetPoint("RIGHT", OV.qtyBox, "LEFT", -4, 0)
  end
  if row.nameFS then
    row.nameFS:ClearAllPoints()
    row.nameFS:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.nameFS:SetPoint("RIGHT", OV.minusBtn, "LEFT", -6, 0)
  end
  OV.frame:Show()
end

OpenQtyOverlay = function(mode, e, ws, itemId)
  if not OV.frame then return end
  local me = PlayerKey()
  itemId = WL.ResolvePledgeItemId(e, itemId) or (F.PrimaryItemId and F.PrimaryItemId(e)) or e.itemId
  local mine = e.assignees and e.assignees[WL.CharKey(me)]
  if mine then WL.EnsureAssigneeByItem(mine, e) end
  local free = WL.FreePledgeSlots(e, itemId) or 0
  local slot = mine and itemId and mine.byItem and mine.byItem[itemId]
  local cur = slot and tonumber(slot.pledged) or (mine and tonumber(mine.pledged) or 0)
  local minQ = 1
  local maxQ = free
  if mode == "edit" then
    minQ = math.max(0, WL.MinPledge(ws, e.id, me, itemId))
    maxQ = free + cur
    OV.qty = math.max(minQ, cur)
  elseif mode == "prepare" then
    minQ = 1
    maxQ = WL.OpenToDeliver(ws, e.id, me, itemId)
    OV.qty = math.max(1, math.min(maxQ, maxQ))
  else
    OV.qty = math.max(1, math.min(free, free > 0 and math.min(free, 5) or 1))
    maxQ = free
    minQ = 1
  end
  if maxQ < minQ or (mode ~= "edit" and maxQ < 1) then
    if UI.Print then UI:Print(U.L("WORKSHOP_STATUS_FULL")) end
    return
  end
  local row = FindDetailItemRow(itemId)
  if not row then
    if UI.Print then UI:Print(U.L("WORKSHOP_STATUS_FULL")) end
    return
  end
  OV.mode = mode
  OV.minQ = minQ
  OV.maxQ = maxQ
  OV.itemId = itemId
  if OV.qtyBox then OV.qtyBox:SetText(tostring(OV.qty)) end
  local function refreshConfirm()
    local n = math.floor(tonumber(OV.qtyBox and OV.qtyBox:GetText()) or OV.qty or 1)
    n = math.max(OV.minQ, math.min(OV.maxQ, n))
    OV.qty = n
    if OV.qtyBox then OV.qtyBox:SetText(tostring(n)) end
    if OV.confirmBtn then
      if mode == "prepare" then
        OV.confirmBtn:SetText(U.L("WORKSHOP_DELIVER"))
      elseif n == 1 then
        OV.confirmBtn:SetText(U.L("WORKSHOP_QTY_CONFIRM_ONE"))
      else
        OV.confirmBtn:SetText(string.format(U.L("WORKSHOP_QTY_CONFIRM"), n))
      end
    end
  end
  OV.refreshConfirm = refreshConfirm
  refreshConfirm()
  if HD.primaryBtn then HD.primaryBtn:Hide() end
  AttachQtyToRow(row)
end

local function HideQtyOverlay()
  local wasItem = OV.itemId
  ParkQtyFrame()
  OV.mode = nil
  OV.itemId = nil
  OV.refreshConfirm = nil
  -- Restore help button layout without full refresh when possible.
  if wasItem and HD.itemRows then
    local row = FindDetailItemRow(wasItem)
    if row and row.nameFS then
      row.nameFS:ClearAllPoints()
      row.nameFS:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
      if row.helpBtn and row.helpBtn:IsShown() then
        row.nameFS:SetPoint("RIGHT", row.helpBtn, "LEFT", -6, 0)
      else
        row.nameFS:SetPoint("RIGHT", -8, 0)
      end
    end
  end
end

local function RunPrimary(e, ws, key, itemId)
  ws = DetailBag(e) or ws
  if IsDemoId(e and e.id) then
    if key == "help" or key == "claim" then
      OpenQtyOverlay("pledge", e, ws, itemId)
    elseif key == "prepare" then
      OpenQtyOverlay("prepare", e, ws, itemId)
    elseif key == "join_appt" or key == "take_standing" then
      ApplyDemoPledge(1, itemId)
      DemoHint()
      UI.RefreshWorkshopDetail()
    end
    return
  end
  if key == "help" or key == "claim" then
    OpenQtyOverlay("pledge", e, ws, itemId)
  elseif key == "prepare" then
    OpenQtyOverlay("prepare", e, ws, itemId)
  elseif key == "join_appt" or key == "take_standing" then
    if Sync then Sync:ProposePledge(selectedId, 1) end
    UI.RefreshWorkshopDetail()
  elseif key == "manage" then
    if HD.moreMenu then
      HD.moreMenu:SetShown(not HD.moreMenu:IsShown())
    end
  end
end

function UI.RefreshWorkshopDetail()
  if not B.detailChrome or not B.detailChrome:IsShown() or not selectedId then return end
  MarkViews()
  local e = GetEntry(selectedId)
  if not e then
    ShowList()
    return
  end
  local ws = DetailBag(e)

  local me = WL.CharKey(PlayerKey())
  local mine = e.assignees and me and e.assignees[me]
  local isCreator = (not IsDemoId(selectedId)) and WL.Same(e.creatorKey, PlayerKey())
  local isQty = e.targetQty ~= nil
  local isOpen = (e.status or "open") == "open"
  local primary = isOpen and WL.NextPrimary(e, PlayerKey(), ws) or "none"

  HideHeaderActions()
  if HD.moreBtn and isOpen then
    HD.moreBtn:ClearAllPoints()
    HD.moreBtn:SetPoint("TOPRIGHT", -4, -4)
    HD.moreBtn:SetSize(150, 20)
    HD.moreBtn:SetText(U.L("WORKSHOP_MANAGE"))
    HD.moreBtn:Show()
  end
  if not isOpen and HD.statusFS then
    HD.statusFS:ClearAllPoints()
    HD.statusFS:SetPoint("TOPRIGHT", -8, -6)
    HD.statusFS:SetText(F.EntryStatus(e))
    HD.statusFS:Show()
  elseif primary == "pending" or primary == "in_transit" or primary == "delivered_self" then
    if HD.statusFS then
      HD.statusFS:ClearAllPoints()
      HD.statusFS:SetPoint("TOPRIGHT", HD.moreBtn or B.detailChrome, "TOPLEFT", -8, -2)
      HD.statusFS:SetText(PrimaryLabel(primary) or F.EntryStatus(e))
      HD.statusFS:Show()
    end
  end

  local avail = F.LayoutDetailHeaderText()
  local titleBytes = math.max(24, math.floor(avail * 0.7))
  if HD.titleFS then HD.titleFS:SetText(Trunc(F.DisplayTitle(e), titleBytes)) end
  if HD.progressFS then HD.progressFS:SetText(Trunc(F.DetailContext(e), math.max(24, math.floor(avail * 0.9)))) end

  if detailView == "overview" then
    local topLines, bottomLines = {}, {}
    if IsDemoId(selectedId) then
      topLines[#topLines + 1] = U.L("WORKSHOP_DEMO_HINT")
      topLines[#topLines + 1] = ""
    end
    local deliveryText
    if isQty then
      local itemName = ResolveItemLabel(F.PrimaryItemId(e))
      local free = WL.FreePledgeSlots(e) or 0
      local target = tonumber(e.targetQty) or 0
      topLines[#topLines + 1] = string.format(U.L("WORKSHOP_NEED_LINE"), target, itemName, free)
      deliveryText = DeliveryDestLine(e)
      if mine then
        if type(e.items) == "table" and #e.items > 1 then
          bottomLines[#bottomLines + 1] = string.format(U.L("WORKSHOP_YOU_BRING_TOTAL"), tonumber(mine.pledged) or 0)
        else
          bottomLines[#bottomLines + 1] = string.format(U.L("WORKSHOP_YOU_BRING"), tonumber(mine.pledged) or 0, itemName)
        end
        if mine.pending then
          bottomLines[#bottomLines + 1] = U.L("WORKSHOP_PENDING_STATUS")
        end
      end
    elseif e.dueAt and tonumber(e.dueAt) > 0 then
      topLines[#topLines + 1] = string.format(U.L("WORKSHOP_DUE"), tostring(e.dueAt))
      if mine then topLines[#topLines + 1] = U.L("WORKSHOP_SIGNED_UP") end
    else
      topLines[#topLines + 1] = U.L("WORKSHOP_UNTIL_FURTHER")
      if mine then topLines[#topLines + 1] = U.L("WORKSHOP_SIGNED_UP") end
    end
    bottomLines[#bottomLines + 1] = string.format(U.L("WORKSHOP_CREATED_BY"), U.ShortName and U.ShortName(e.creatorKey) or e.creatorKey)
    if e.body and e.body ~= "" then
      bottomLines[#bottomLines + 1] = ""
      bottomLines[#bottomLines + 1] = e.body
    end
    F.LayoutDetailOverview(e, topLines, bottomLines, deliveryText)
  else
    local lines = {}
    if detailView == "contributors" then
      if isQty then
        lines[#lines + 1] = U.L("WORKSHOP_CONTRIB_HDR")
        for key, a in pairs(e.assignees or {}) do
          lines[#lines + 1] = string.format(
            U.L("WORKSHOP_CONTRIB_ROW"),
            U.ShortName and U.ShortName(key) or key,
            tonumber(a.pledged) or 0,
            tonumber(a.confirmed) or 0,
            a.pending and U.L("WORKSHOP_PENDING") or ""
          )
        end
      else
        lines[#lines + 1] = U.L("WORKSHOP_PARTICIPANTS")
        for key, _ in pairs(e.assignees or {}) do
          lines[#lines + 1] = U.ShortName and U.ShortName(key) or key
        end
      end
    else
      local msgs = WL.ListChat(ws, selectedId)
      if #msgs == 0 then
        lines[#lines + 1] = U.L("WORKSHOP_CHAT_EMPTY")
      else
        for i = 1, #msgs do
          local m = msgs[i]
          local who = U.ShortName and U.ShortName(m.author) or m.author
          lines[#lines + 1] = string.format("%s: %s", who, m.text or "")
        end
      end
    end
    LayoutDetailPlainText(lines)
  end

  if HD.primaryBtn then
    -- Qty help/prepare on item rows; manage is header moreBtn only.
    local rowOwns = isQty and (primary == "help" or primary == "claim" or primary == "prepare"
      or primary == "pending" or primary == "in_transit" or primary == "delivered_self")
    local label = PrimaryLabel(primary)
    local clickable = primary == "join_appt" or primary == "take_standing"
    if detailView == "overview" and isOpen and label and clickable and not rowOwns then
      HD.primaryBtn:SetText(label)
      HD.primaryBtn._primaryKey = primary
      HD.primaryBtn:Show()
    else
      HD.primaryBtn:Hide()
    end
  end

  if HD.chatBox then
    if detailView == "chat" then
      HD.chatBox:Show()
      if HD.chatSendBtn then HD.chatSendBtn:Show() end
      if chatDraft and chatDraft ~= "" and (HD.chatBox:GetText() or "") == "" then
        HD.chatBox:SetText(chatDraft)
      end
    else
      chatDraft = HD.chatBox:GetText() or chatDraft
      HD.chatBox:Hide()
      if HD.chatSendBtn then HD.chatSendBtn:Hide() end
    end
  end
end

local function CollectFormItems()
  local items = {}
  for i = 1, C.lineCount or 0 do
    local row = C.itemRows[i]
    if row then
      local id = row.itemId
      if not WIS.IsValidItemId(id) then
        id = WIS.ParseItemId(row.itemBox and row.itemBox:GetText() or "")
      end
      local qty = tonumber(row.qtyBox and row.qtyBox:GetText())
      if WIS.IsValidItemId(id) and qty and qty >= 1 then
        items[#items + 1] = { itemId = id, targetQty = math.floor(qty) }
      end
    end
  end
  return items
end

local function HasValidItemLines()
  return #CollectFormItems() > 0
end

local function UpdateMethodButtons()
  local showItems = C.preset == "item" or C.preset == "raid"
  local showDel = showItems and HasValidItemLines()
  if C.methodLbl then if showDel then C.methodLbl:Show() else C.methodLbl:Hide() end end
  if C.methodBtn then
    if showDel then C.methodBtn:Show() else C.methodBtn:Hide() end
    C.methodBtn:SetText(MethodLabel(C.method))
  end
  if C.tabBtn then
    C.tabBtn:SetText(BankTabName(C.tabIndex))
    if showDel and C.method == "guildbank" then
      C.tabBtn:Show()
      if C.tabLbl then C.tabLbl:Show() end
    else
      C.tabBtn:Hide()
      if C.tabLbl then C.tabLbl:Hide() end
    end
  end
end

local function MarkCreatePresets()
  for id, btn in pairs(C.presetBtns) do
    if T and T.StyleTabButton then
      T.StyleTabButton(btn, id == C.preset)
    elseif T and T.StyleButton then
      T.StyleButton(btn)
    end
  end
end

local function LayoutItemRows()
  local inset = T and T.INSET or 8
  local showItems = C.preset == "item" or C.preset == "raid"
  local showDue = C.preset == "enchant"
  local showStanding = C.preset == "standing"
  if C.raidCb then
    C.raidCb:Hide()
    C.raidCb:SetChecked(C.preset == "raid")
  end
  if C.raidLbl then C.raidLbl:Hide() end

  -- Title + kind stay under presets; item/due/symbol block below kind row.
  local hdrY = -114
  local y = -132
  if C.symbolLbl then
    if showStanding then
      C.symbolLbl:ClearAllPoints()
      C.symbolLbl:SetPoint("TOPLEFT", C.frame, "TOPLEFT", inset, hdrY)
      C.symbolLbl:Show()
    else
      C.symbolLbl:Hide()
    end
  end
  if C.symbolBtns then
    for i = 1, #C.symbolBtns do
      local btn = C.symbolBtns[i]
      if btn then
        if showStanding then
          btn:ClearAllPoints()
          btn:SetPoint("TOPLEFT", C.frame, "TOPLEFT", inset + 90 + (i - 1) * 26, hdrY + 2)
          btn:Show()
        else
          btn:Hide()
        end
      end
    end
    if showStanding then MarkStandingSymbols() end
  end
  if C.dueLbl and C.dueBox then
    if showDue then
      C.dueLbl:ClearAllPoints()
      C.dueLbl:SetPoint("TOPLEFT", C.frame, "TOPLEFT", inset, hdrY)
      C.dueLbl:Show()
      C.dueBox:ClearAllPoints()
      C.dueBox:SetPoint("TOPLEFT", C.frame, "TOPLEFT", inset + 140, hdrY + 2)
      C.dueBox:Show()
    else
      C.dueLbl:Hide()
      C.dueBox:Hide()
      C.dueBox:SetText("")
    end
  end
  if C.itemsHdr then
    C.itemsHdr:ClearAllPoints()
    C.itemsHdr:SetPoint("TOPLEFT", C.frame, "TOPLEFT", inset, hdrY)
    if showItems then C.itemsHdr:Show() else C.itemsHdr:Hide() end
  end
  if C.qtyHdr then
    C.qtyHdr:ClearAllPoints()
    C.qtyHdr:SetPoint("TOPLEFT", C.frame, "TOPLEFT", inset + QTY_COL_X, hdrY)
    if showItems then C.qtyHdr:Show() else C.qtyHdr:Hide() end
  end
  for i = 1, MAX_ITEM_ROWS do
    local row = C.itemRows[i]
    if row then
      if showItems and i <= C.lineCount then
        row:Show()
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", C.frame, "TOPLEFT", inset, y - (i - 1) * ITEM_ROW_H)
        if row.removeBtn then
          if C.lineCount > 1 then row.removeBtn:Show() else row.removeBtn:Hide() end
        end
      else
        row:Hide()
      end
    end
  end
  local after
  if showItems then
    after = y - C.lineCount * ITEM_ROW_H - 4
  elseif showDue or showStanding then
    after = hdrY - 28
  else
    after = hdrY - 8
  end
  if C.addItemBtn then
    C.addItemBtn:ClearAllPoints()
    C.addItemBtn:SetPoint("TOPLEFT", C.frame, "TOPLEFT", inset + 90, after)
    if showItems and C.lineCount < MAX_ITEM_ROWS then
      C.addItemBtn:Show()
    else
      C.addItemBtn:Hide()
    end
  end
  local delY = after - 28
  if C.methodLbl then
    C.methodLbl:ClearAllPoints()
    C.methodLbl:SetPoint("TOPLEFT", C.frame, "TOPLEFT", inset, delY)
  end
  if C.methodBtn then
    C.methodBtn:ClearAllPoints()
    C.methodBtn:SetPoint("TOPLEFT", C.frame, "TOPLEFT", inset + 90, delY + 2)
  end
  if C.tabLbl then
    C.tabLbl:ClearAllPoints()
    C.tabLbl:SetPoint("TOPLEFT", C.frame, "TOPLEFT", inset, delY - 28)
  end
  if C.tabBtn then
    C.tabBtn:ClearAllPoints()
    C.tabBtn:SetPoint("TOPLEFT", C.frame, "TOPLEFT", inset + 90, delY - 26)
  end
  if C.submit then
    C.submit:ClearAllPoints()
    C.submit:SetPoint("TOPLEFT", C.frame, "TOPLEFT", inset, delY - 56)
  end
  MarkCreatePresets()
  UpdateMethodButtons()
end

local function ClearItemRow(row)
  if not row then return end
  row.itemId = nil
  row.itemLabel = ""
  row.suppressText = true
  if row.itemBox then row.itemBox:SetText("") end
  row.suppressText = false
  if row.qtyBox then row.qtyBox:SetText("") end
  if row.icon then row.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark") end
end

local function ApplyCreatePreset(id)
  if id ~= "item" and id ~= "raid" and id ~= "standing" and id ~= "enchant" then
    id = "item"
  end
  if (id == "raid" or id == "standing") and not CanShowRaidControls() then
    id = "item"
  end
  C.preset = id
  if id == "enchant" then
    C.profKey = "ench"
  else
    C.recipeId = nil
    C.profKey = nil
  end
  if id == "standing" or id == "enchant" then
    for i = 1, MAX_ITEM_ROWS do ClearItemRow(C.itemRows[i]) end
    C.lineCount = 1
  elseif C.lineCount < 1 then
    C.lineCount = 1
  end
  UpdateTitleRow()
  LayoutItemRows()
end

local function ApplyItemSelection(rowIdx, itemId, label, icon)
  local row = C.itemRows[rowIdx]
  if not row then return end
  itemId = tonumber(itemId)
  if not WIS.IsValidItemId(itemId) then return end
  row.itemId = itemId
  row.itemLabel = label and label ~= "" and label or ResolveItemLabel(itemId)
  row.suppressText = true
  if row.itemBox then row.itemBox:SetText(row.itemLabel) end
  row.suppressText = false
  local tex = icon or ResolveItemIcon(itemId)
  if row.icon then
    row.icon:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
  end
  HideSuggest()
  local token = WIS.NextLoadToken(C)
  if type(C_Item) == "table" and type(C_Item.RequestLoadItemDataByID) == "function" then
    pcall(C_Item.RequestLoadItemDataByID, itemId)
  end
  C.pendingLoadId = itemId
  C.pendingLoadToken = token
  C.pendingLoadRow = rowIdx
  UpdateMethodButtons()
end

local function TryApplyLoadedName(itemId, name, icon, token)
  if not WIS.ShouldApplyLoad(token, C.loadToken) then return end
  local row = C.itemRows[C.pendingLoadRow or 0]
  if not row or tonumber(row.itemId) ~= tonumber(itemId) then return end
  if name and name ~= "" then
    row.itemLabel = name
    row.suppressText = true
    if row.itemBox then row.itemBox:SetText(name) end
    row.suppressText = false
  end
  if icon and row.icon then row.icon:SetTexture(icon) end
end

local function SelectSuggestIndex(idx)
  if not C.suggest or not C.suggest[idx] then return end
  local hit = C.suggest[idx]
  ApplyItemSelection(C.suggestRow or 1, hit.itemId, hit.name, hit.icon)
end

local function RefreshSuggest(rowIdx)
  local row = C.itemRows[rowIdx or C.suggestRow or 0]
  if not row or not row.itemBox or not C.suggestFrame then
    HideSuggest()
    return
  end
  C.suggestRow = rowIdx or C.suggestRow
  local text = row.itemBox:GetText() or ""
  if text == "" then
    HideSuggest()
    return
  end
  EnsureCatalog()
  local hits = WIS.Filter(text, C.catalog, WIS.MAX_SUGGESTIONS)
  C.suggest = hits
  if #hits == 0 then
    HideSuggest()
    return
  end
  C.suggestHi = math.max(1, math.min(C.suggestHi or 1, #hits))
  C.suggestFrame:ClearAllPoints()
  C.suggestFrame:SetPoint("TOPLEFT", row.itemBox, "BOTTOMLEFT", -24, -2)
  local rowH = 20
  local maxH = math.min(#hits, WIS.MAX_SUGGESTIONS) * rowH + 4
  if C.frame and C.frame.GetHeight then
    local h = C.frame:GetHeight() or 400
    maxH = math.min(maxH, math.max(40, h - 200))
  end
  C.suggestFrame:SetHeight(maxH)
  C.suggestFrame:Show()
  for i = 1, WIS.MAX_SUGGESTIONS do
    local srow = C.suggestRows[i]
    local hit = hits[i]
    if srow and hit then
      srow:Show()
      srow.itemId = hit.itemId
      local label = (hit.name and hit.name ~= "") and hit.name or string.format(U.L("WORKSHOP_ITEM_ID"), hit.itemId)
      srow.nameFS:SetText(label)
      local tex = hit.icon or ResolveItemIcon(hit.itemId)
      srow.icon:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
      if i == C.suggestHi then srow:LockHighlight() else srow:UnlockHighlight() end
    elseif srow then
      srow:Hide()
    end
  end
end

local function SetLineCount(n)
  n = math.max(1, math.min(MAX_ITEM_ROWS, math.floor(tonumber(n) or 1)))
  C.lineCount = n
  LayoutItemRows()
end

local function OpenCreate(prefill)
  prefill = prefill or {}
  if not C.frame then return end
  EnsureCatalog()
  HideSuggest()
  C.frame:Show()
  if B.listChrome then B.listChrome:Hide() end
  if B.detailChrome then B.detailChrome:Hide() end

  C.profKey = prefill.profKey
  C.recipeId = prefill.recipeId
  C.method = prefill.deliveryMethod or "mail"
  C.tabIndex = tonumber(prefill.tabIndex) or 1
  if C.tabIndex < 1 then C.tabIndex = 1 end

  local canLead = CanShowRaidControls()
  if C.presetBtns.enchant then C.presetBtns.enchant:Show() end
  if C.presetBtns.raid then
    if canLead then C.presetBtns.raid:Show() else C.presetBtns.raid:Hide() end
  end
  if C.presetBtns.standing then
    if canLead then C.presetBtns.standing:Show() else C.presetBtns.standing:Hide() end
  end

  if C.titleBox then C.titleBox:SetText(prefill.title or "") end
  if C.kindHelp and C.kindOffer then
    C.kindHelp:SetChecked(prefill.kind ~= "offer")
    C.kindOffer:SetChecked(prefill.kind == "offer")
  end
  if C.dueBox then C.dueBox:SetText(prefill.dueAt and tostring(prefill.dueAt) or "") end

  for i = 1, MAX_ITEM_ROWS do ClearItemRow(C.itemRows[i]) end

  local lines = type(prefill.items) == "table" and prefill.items or nil
  if (not lines or #lines == 0) and WIS.IsValidItemId(prefill.itemId) then
    lines = { { itemId = prefill.itemId, targetQty = prefill.targetQty } }
  end
  local wantStanding = prefill.preset == "standing" and canLead
  local wantRaid = (prefill.preset == "raid" or prefill.raidPin) and canLead
  local wantEnchant = prefill.preset == "enchant"
      or (not wantStanding and not wantRaid and (not lines or #lines == 0)
          and (prefill.profKey == "enchant" or prefill.profKey == "ench" or prefill.noItem))
  if wantStanding then
    local keepProf = prefill.profKey
    SetLineCount(1)
    ApplyCreatePreset("standing")
    if keepProf and keepProf ~= "enchant" and keepProf ~= "ench" then
      C.profKey = keepProf
    end
    MarkStandingSymbols()
  elseif wantEnchant then
    local keepRecipe = prefill.recipeId
    SetLineCount(1)
    ApplyCreatePreset("enchant")
    if keepRecipe then C.recipeId = keepRecipe end
  else
    if lines and #lines > 0 then
      SetLineCount(math.min(MAX_ITEM_ROWS, #lines))
      for i = 1, C.lineCount do
        local it = lines[i]
        local row = C.itemRows[i]
        if it and row then
          if WIS.IsValidItemId(it.itemId) then
            ApplyItemSelection(i, it.itemId, nil, nil)
          end
          if row.qtyBox and it.targetQty then
            row.qtyBox:SetText(tostring(it.targetQty))
          end
        end
      end
    else
      SetLineCount(1)
    end
    ApplyCreatePreset(wantRaid and "raid" or "item")
  end
end

local function EnsureOptInThen(fn)
  local db = GR.db
  if db and db.privacy and db.privacy.shareWorkshop then
    fn()
    return
  end
  local ws = Bag()
  if ws and ws.ui and ws.ui.firstBoardPromptDone and db and db.privacy and not db.privacy.shareWorkshop then
    -- User declined before; still allow viewing local empty / prompt again via Options.
    fn()
    return
  end
  if StaticPopupDialogs and StaticPopup_Show then
    StaticPopupDialogs["ANGRYMURLOCS_WORKSHOP_OPTIN"] = {
      text = U.L("WORKSHOP_OPTIN_TEXT"),
      button1 = U.L("WORKSHOP_OPTIN_YES"),
      button2 = U.L("WORKSHOP_OPTIN_NO"),
      OnAccept = function()
        if GR.db and GR.db.privacy then
          GR.db.privacy.shareWorkshop = true
          GR:SendMessage("SHARE_WORKSHOP_CHANGED")
        end
        local bag = Bag()
        if bag then bag.ui.firstBoardPromptDone = true end
        fn()
      end,
      OnCancel = function()
        local bag = Bag()
        if bag then bag.ui.firstBoardPromptDone = true end
        fn()
      end,
      timeout = 0,
      whileDead = true,
      hideOnEscape = true,
      preferredIndex = 3,
    }
    StaticPopup_Show("ANGRYMURLOCS_WORKSHOP_OPTIN")
  else
    if GR.db and GR.db.privacy then
      GR.db.privacy.shareWorkshop = true
      GR:SendMessage("SHARE_WORKSHOP_CHANGED")
    end
    fn()
  end
end

function UI.AttachWorkshopBoard(parent)
  if B.host then return B.host end
  B.host = parent

  B.listChrome = CreateFrame("Frame", nil, parent)
  B.listChrome:SetAllPoints()
  B.detailChrome = CreateFrame("Frame", nil, parent)
  B.detailChrome:SetAllPoints()
  B.detailChrome:Hide()

  local x = T and T.INSET or 8
  local ids = { "open", "all", "mine", "done" }
  local labels = {
    "WORKSHOP_FILTER_OPEN", "WORKSHOP_FILTER_ALL",
    "WORKSHOP_FILTER_MINE", "WORKSHOP_FILTER_DONE",
  }
  local prev
  for i = 1, #ids do
    local btn = CreateFrame("Button", nil, B.listChrome, "UIPanelButtonTemplate")
    btn:SetSize(ids[i] == "all" and 64 or 78, 20)
    if prev then btn:SetPoint("LEFT", prev, "RIGHT", 4, 0) else btn:SetPoint("TOPLEFT", x, -4) end
    btn:SetText(U.L(labels[i]))
    local id = ids[i]
    btn:SetScript("OnClick", function() SetFilter(id) end)
    B.filterBtns[id] = btn
    prev = btn
  end

  B.createBtn = CreateFrame("Button", nil, B.listChrome, "UIPanelButtonTemplate")
  B.createBtn:SetSize(130, 20)
  B.createBtn:SetPoint("TOPRIGHT", -4, -4)
  B.createBtn:SetText(U.L("WORKSHOP_NEW"))
  B.createBtn:SetScript("OnClick", function()
    EnsureOptInThen(OpenCreate)
  end)

  B.listScroll = CreateFrame("ScrollFrame", nil, B.listChrome, "UIPanelScrollFrameTemplate")
  B.listScroll:SetPoint("TOPLEFT", x, -28)
  B.listScroll:SetPoint("BOTTOMRIGHT", -28, 4)
  B.listChild = CreateFrame("Frame", nil, B.listScroll)
  B.listChild:SetSize(LY.LIST_W, LY.NUM_ROWS * LY.ROW_H)
  B.listScroll:SetScrollChild(B.listChild)

  for i = 1, LY.NUM_ROWS do
    local row = CreateFrame("Button", nil, B.listChild)
    row:SetHeight(LY.ROW_H - 2)
    row:SetPoint("TOPLEFT", 0, -((i - 1) * LY.ROW_H))
    row:SetPoint("TOPRIGHT", 0, -((i - 1) * LY.ROW_H))
    row:RegisterForClicks("LeftButtonUp")
    row._amRowIndex = i
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    PaintRowBg(row.bg, 0.05, 0.06, 0.05, 0.35)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.icons = {}
    for ii = 1, LY.ICON_MAX do
      local tex = row:CreateTexture(nil, "ARTWORK")
      tex:SetSize(LY.ICON_SZ, LY.ICON_SZ)
      tex:SetPoint("LEFT", 6 + (ii - 1) * (LY.ICON_SZ + 2), 0)
      tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
      tex:Hide()
      row.icons[ii] = tex
    end
    row.icon = row.icons[1]
    row.icon:Show()
    row.statusFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.statusFS:SetPoint("RIGHT", -6, 0)
    row.statusFS:SetWidth(LY.STATUS_COL_W)
    row.statusFS:SetJustifyH("RIGHT")
    row.statusFS:SetWordWrap(false)
    row.titleFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.titleFS:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 2)
    row.titleFS:SetWidth(LY.LIST_W - LY.ICON_SZ - LY.STATUS_COL_W - 24)
    row.titleFS:SetJustifyH("LEFT")
    row.titleFS:SetWordWrap(false)
    row.metaFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.metaFS:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, -2)
    row.metaFS:SetWidth(LY.LIST_W - LY.ICON_SZ - LY.STATUS_COL_W - 24)
    row.metaFS:SetJustifyH("LEFT")
    row.metaFS:SetWordWrap(false)
    if T and T.SetTextColor then T.SetTextColor(row.metaFS, T.MUTED) end
    row:SetScript("OnClick", function(self)
      if self.isSection then return end
      if self.entryId then ShowDetail(self.entryId) end
    end)
    row:Hide()
    B.rows[i] = row
  end

  B.emptyText = B.listChrome:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  B.emptyText:SetPoint("CENTER")
  B.emptyText:SetText(U.L("WORKSHOP_EMPTY"))
  B.emptyText:Hide()

  -- Detail chrome
  HD.backBtn = CreateFrame("Button", nil, B.detailChrome, "UIPanelButtonTemplate")
  HD.backBtn:SetSize(90, 20)
  HD.backBtn:SetPoint("TOPLEFT", x, -4)
  HD.backBtn:SetText(U.L("WORKSHOP_BACK"))
  HD.backBtn:SetScript("OnClick", function()
    GoBackFromDetail()
  end)

  HD.titleFS = B.detailChrome:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  HD.titleFS:SetPoint("TOPLEFT", HD.backBtn, "TOPRIGHT", 8, 0)
  HD.titleFS:SetWidth(280)
  HD.titleFS:SetJustifyH("LEFT")
  HD.titleFS:SetWordWrap(false)
  if T and T.SetTextColor then T.SetTextColor(HD.titleFS, T.GOLD or T.WARM) end

  HD.statusFS = B.detailChrome:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  HD.statusFS:SetPoint("TOPRIGHT", -8, -6)
  HD.statusFS:SetJustifyH("RIGHT")
  HD.statusFS:SetWordWrap(false)
  HD.statusFS:Hide()

  HD.moreBtn = CreateFrame("Button", nil, B.detailChrome, "UIPanelButtonTemplate")
  HD.moreBtn:SetSize(150, 20)
  HD.moreBtn:SetPoint("TOPRIGHT", -4, -4)
  HD.moreBtn:SetText(U.L("WORKSHOP_MANAGE"))
  HD.moreBtn:Hide()
  HD.moreMenu = CreateFrame("Frame", nil, B.detailChrome)
  HD.moreMenu:SetSize(160, 160)
  HD.moreMenu:SetPoint("TOPRIGHT", HD.moreBtn, "BOTTOMRIGHT", 0, -2)
  HD.moreMenu:SetFrameStrata("DIALOG")
  HD.moreMenu:Hide()
  if HD.moreMenu.SetBackdrop then
    HD.moreMenu:SetBackdrop({
      bgFile = "Interface\\Buttons\\WHITE8X8",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    HD.moreMenu:SetBackdropColor(0.08, 0.08, 0.08, 0.95)
  end
  HD.moreRows = {}
  for i = 1, 8 do
    local b = CreateFrame("Button", nil, HD.moreMenu, "UIPanelButtonTemplate")
    b:SetSize(148, 20)
    b:SetPoint("TOP", 0, -6 - (i - 1) * 22)
    b:Hide()
    HD.moreRows[i] = b
  end
  HD.moreBtn:SetScript("OnClick", function()
    local e = GetEntry(selectedId)
    if not e then return end
    local ws = DetailBag(e)
    if HD.moreMenu:IsShown() then HD.moreMenu:Hide() return end
    local actions = {}
    local me = WL.CharKey(PlayerKey())
    local mine = e.assignees and me and e.assignees[me]
    local isDemo = IsDemoId(selectedId)
    local isCreator = (not isDemo) and WL.Same(e.creatorKey, PlayerKey())
    local function push(label, fn)
      actions[#actions + 1] = { label = label, fn = fn }
    end
    if isCreator then
      push(U.L("WORKSHOP_CLOSE"), function()
        if Sync then Sync:Close(selectedId, "closed") end
        ShowList()
      end)
      push(U.L("WORKSHOP_DELETE"), function()
        if Sync and Sync.RemoveEntry and Sync:RemoveEntry(selectedId) then ShowList() end
      end)
    end
    if mine and e.targetQty and not isCreator then
      push(U.L("WORKSHOP_PLEDGE_EDIT"), function() OpenQtyOverlay("edit", e, ws) end)
      push(U.L("WORKSHOP_WITHDRAW"), function()
        if isDemo then
          if me and demoEntry and demoEntry.assignees then demoEntry.assignees[me] = nil end
          DemoHint()
        elseif Sync and Sync.Withdraw then
          local _, _, clamped = Sync:Withdraw(selectedId)
          if clamped and UI.Print then UI:Print(U.L("WORKSHOP_WITHDRAW_RESERVED")) end
        end
        UI.RefreshWorkshopDetail()
      end)
      if e.deliveryMethod == "manual" then
        push(U.L("WORKSHOP_REPORT_HANDOFF"), function()
          if isDemo then DemoHint() return end
          local open = WL.OpenToDeliver(ws, selectedId, PlayerKey())
          if open >= 1 and Sync and Sync.Ship then
            Sync:Ship(selectedId, open, { method = "manual" })
          end
          UI.RefreshWorkshopDetail()
        end)
      end
    end
    if mine and not e.targetQty and not isCreator then
      push(U.L("WORKSHOP_WITHDRAW"), function()
        if isDemo then
          if me and demoEntry and demoEntry.assignees then demoEntry.assignees[me] = nil end
          DemoHint()
        elseif Sync and Sync.Withdraw then
          Sync:Withdraw(selectedId)
        end
        UI.RefreshWorkshopDetail()
      end)
    end
    if CanShowRaidControls() and not isDemo then
      push(e.raidPin and U.L("WORKSHOP_RAID_UNPIN") or U.L("WORKSHOP_RAID_PIN"), function()
        if Sync and Sync.SetRaidPin then Sync:SetRaidPin(selectedId, not e.raidPin) end
        UI.RefreshWorkshopDetail()
      end)
    end
    if isCreator then
      for _, d in pairs(ws.deliveries or {}) do
        if type(d) == "table" and d.entryId == selectedId
          and (d.method == "manual" or d.method == "mail" or d.method == "guildbank" or d.needsItem)
          and (tonumber(d.creditedQty) or 0) < math.max(tonumber(d.shippedQty) or 0, tonumber(d.receivedQty) or 0) then
          local did = d.id
          local qty = math.max(0, math.max(tonumber(d.shippedQty) or 0, tonumber(d.receivedQty) or 0) - (tonumber(d.creditedQty) or 0))
          local helper = tostring(d.memberKey or "?")
          local itemId = tonumber(d.itemId)
          local itemName = itemId and (GetItemInfo and select(1, GetItemInfo(itemId))) or nil
          if not itemName and itemId then
            itemName = string.format(U.L("WORKSHOP_ITEM_ID"), itemId)
          elseif not itemName then
            itemName = U.L("WORKSHOP_ITEM_UNKNOWN")
          end
          local label = string.format(U.L("WORKSHOP_CONFIRM_DELIVERY"), helper, qty, itemName)
          local bindItem = itemId
          push(label, function()
            local live = Sync and Sync:GetBag()
            local cur = live and live.deliveries and live.deliveries[did]
            if not cur then return end
            local left = math.max(0, math.max(tonumber(cur.shippedQty) or 0, tonumber(cur.receivedQty) or 0) - (tonumber(cur.creditedQty) or 0))
            if left < 1 then return end
            if Sync.CreditDelivery then
              Sync:CreditDelivery(did, left, bindItem or cur.itemId)
            end
            UI.RefreshWorkshopDetail()
          end)
        end
      end
    end
    for i = 1, #HD.moreRows do
      local row = HD.moreRows[i]
      local act = actions[i]
      if act then
        row:SetText(act.label)
        row:SetScript("OnClick", function()
          HD.moreMenu:Hide()
          act.fn()
        end)
        row:Show()
      else
        row:Hide()
      end
    end
    HD.moreMenu:SetHeight(10 + #actions * 22)
    if T and T.StyleButtonsUnder then
      T.StyleButtonsUnder(HD.moreMenu)
    end
    HD.moreMenu:Show()
  end)

  HD.primaryBtn = CreateFrame("Button", nil, B.detailChrome, "UIPanelButtonTemplate")
  HD.primaryBtn:SetSize(200, 24)
  HD.primaryBtn:SetPoint("BOTTOMLEFT", x, 32)
  HD.primaryBtn:Hide()
  HD.primaryBtn:SetScript("OnClick", function(self)
    local e = GetEntry(selectedId)
    if not e then return end
    RunPrimary(e, DetailBag(e), self._primaryKey)
  end)

  -- Qty / prepare: parked on detailChild; AttachQtyToRow reparents into item row.
  OV.parkParent = HD.detailChild
  OV.frame = CreateFrame("Frame", nil, HD.detailChild)
  OV.frame:SetSize(200, LY.DETAIL_ITEM_H or 30)
  OV.frame:EnableMouse(true)
  OV.frame:Hide()
  OV.promptFS = OV.frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  OV.promptFS:Hide()
  OV.minusBtn = CreateFrame("Button", nil, OV.frame, "UIPanelButtonTemplate")
  OV.minusBtn:SetSize(22, 20)
  OV.minusBtn:SetText("-")
  OV.qtyBox = CreateFrame("EditBox", nil, OV.frame, "InputBoxTemplate")
  OV.qtyBox:SetSize(36, 18)
  OV.qtyBox:SetAutoFocus(false)
  OV.qtyBox:SetNumeric(true)
  OV.plusBtn = CreateFrame("Button", nil, OV.frame, "UIPanelButtonTemplate")
  OV.plusBtn:SetSize(22, 20)
  OV.plusBtn:SetText("+")
  OV.minusBtn:SetScript("OnClick", function()
    OV.qty = math.max(OV.minQ, (OV.qty or 1) - 1)
    if OV.qtyBox then OV.qtyBox:SetText(tostring(OV.qty)) end
    if OV.refreshConfirm then OV.refreshConfirm() end
  end)
  OV.plusBtn:SetScript("OnClick", function()
    OV.qty = math.min(OV.maxQ, (OV.qty or 1) + 1)
    if OV.qtyBox then OV.qtyBox:SetText(tostring(OV.qty)) end
    if OV.refreshConfirm then OV.refreshConfirm() end
  end)
  OV.qtyBox:SetScript("OnTextChanged", function()
    if OV.refreshConfirm then OV.refreshConfirm() end
  end)
  OV.confirmBtn = CreateFrame("Button", nil, OV.frame, "UIPanelButtonTemplate")
  OV.confirmBtn:SetSize(118, 20)
  OV.cancelBtn = CreateFrame("Button", nil, OV.frame, "UIPanelButtonTemplate")
  OV.cancelBtn:SetSize(72, 20)
  OV.cancelBtn:SetText(U.L("WORKSHOP_QTY_CANCEL"))
  OV.cancelBtn:SetScript("OnClick", function()
    HideQtyOverlay()
    UI.RefreshWorkshopDetail()
  end)
  OV.confirmBtn:SetScript("OnClick", function()
    local e = GetEntry(selectedId)
    if not e then HideQtyOverlay() return end
    local ws = DetailBag(e)
    local n = math.floor(tonumber(OV.qtyBox and OV.qtyBox:GetText()) or OV.qty or 1)
    local itemId = OV.itemId
    if IsDemoId(selectedId) then
      if OV.mode == "prepare" then
        DemoHint()
      else
        local free = WL.FreePledgeSlots(e, itemId) or 0
        local mine = e.assignees and e.assignees[WL.CharKey(PlayerKey())]
        if mine then WL.EnsureAssigneeByItem(mine, e) end
        local slot = mine and itemId and mine.byItem and mine.byItem[itemId]
        local cur = slot and tonumber(slot.pledged) or (mine and tonumber(mine.pledged) or 0)
        local maxOk = free + (OV.mode == "edit" and cur or 0)
        if n > maxOk then n = maxOk end
        if n < 1 then n = 1 end
        ApplyDemoPledge(n, itemId)
        DemoHint()
      end
      HideQtyOverlay()
      UI.RefreshWorkshopDetail()
      return
    end
    if OV.mode == "prepare" then
      local freeNow = WL.OpenToDeliver(ws, selectedId, PlayerKey(), itemId)
      if n > freeNow then
        OV.maxQ = freeNow
        OV.qty = freeNow
        if OV.qtyBox then OV.qtyBox:SetText(tostring(freeNow)) end
        if OV.refreshConfirm then OV.refreshConfirm() end
        return
      end
      local Mail = GR:GetModule("WorkshopMailTrack")
      if e.deliveryMethod == "mail" and Mail and Mail.PrepareDraft then
        local to = e.creatorKey
        if e.kind == "offer" then
          -- Creator ships to first assignee (non-self)
          for k, _ in pairs(e.assignees or {}) do
            if not WL.Same(k, e.creatorKey) then to = k break end
          end
        end
        local draft, err = Mail:PrepareDraft(selectedId, itemId or e.itemId, n, to)
        if not draft then
          if UI.Print then
            UI:Print((err == "in_flight" or err == "draft_active") and U.L("WORKSHOP_DRAFT_ACTIVE") or tostring(err))
          end
          return
        end
        if UI.Print then UI:Print(draft.orderCode) end
        Mail:BeginSend()
      elseif e.deliveryMethod == "manual" then
        if Sync and Sync.Ship then Sync:Ship(selectedId, n, { method = "manual", itemId = itemId }) end
      elseif e.deliveryMethod == "guildbank" then
        if UI.Print then UI:Print(U.L("WORKSHOP_WAITING_CONFIRM")) end
        -- Deposit confirmation via bank track / manual credit — no silent Ship.
      end
      HideQtyOverlay()
      UI.RefreshWorkshopDetail()
      return
    end
    -- pledge / edit
    local free = WL.FreePledgeSlots(e, itemId) or 0
    local mine = e.assignees and e.assignees[WL.CharKey(PlayerKey())]
    if mine then WL.EnsureAssigneeByItem(mine, e) end
    local slot = mine and itemId and mine.byItem and mine.byItem[itemId]
    local cur = slot and tonumber(slot.pledged) or (mine and tonumber(mine.pledged) or 0)
    local minP = WL.MinPledge(ws, selectedId, PlayerKey(), itemId)
    local maxOk = free + (OV.mode == "edit" and cur or 0)
    if n < minP then n = minP end
    if n > maxOk then
      OV.maxQ = maxOk
      OV.qty = maxOk
      if OV.qtyBox then OV.qtyBox:SetText(tostring(maxOk)) end
      if OV.refreshConfirm then OV.refreshConfirm() end
      return
    end
    if Sync then Sync:ProposePledge(selectedId, n, nil, itemId) end
    HideQtyOverlay()
    UI.RefreshWorkshopDetail()
  end)

  HD.progressFS = B.detailChrome:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  HD.progressFS:SetPoint("TOPLEFT", HD.titleFS, "BOTTOMLEFT", 0, -2)
  HD.progressFS:SetWidth(280)
  HD.progressFS:SetJustifyH("LEFT")
  HD.progressFS:SetWordWrap(false)
  if T and T.SetTextColor then T.SetTextColor(HD.progressFS, T.MUTED) end

  local viewIds = { "overview", "contributors", "chat" }
  local viewKeys = { "WORKSHOP_VIEW_OVERVIEW", "WORKSHOP_VIEW_CONTRIB", "WORKSHOP_VIEW_CHAT" }
  local vprev
  for i = 1, #viewIds do
    local btn = CreateFrame("Button", nil, B.detailChrome, "UIPanelButtonTemplate")
    btn:SetSize(90, 18)
    if vprev then btn:SetPoint("LEFT", vprev, "RIGHT", 4, 0)
    else btn:SetPoint("TOPLEFT", HD.backBtn, "BOTTOMLEFT", 0, -22) end
    btn:SetText(U.L(viewKeys[i]))
    local id = viewIds[i]
    btn:SetScript("OnClick", function()
      detailView = id
      SaveUiSnap()
      UI.RefreshWorkshopDetail()
    end)
    HD.viewBtns[id] = btn
    vprev = btn
  end

  HD.detailScroll = CreateFrame("ScrollFrame", nil, B.detailChrome, "UIPanelScrollFrameTemplate")
  HD.detailScroll:SetPoint("TOPLEFT", x, -72)
  HD.detailScroll:SetPoint("BOTTOMRIGHT", -28, 28)
  HD.detailChild = CreateFrame("Frame", nil, HD.detailScroll)
  HD.detailChild:SetSize(540, 400)
  HD.detailScroll:SetScrollChild(HD.detailChild)
  HD.bodyFS = HD.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  HD.bodyFS:SetPoint("TOPLEFT", 4, -4)
  HD.bodyFS:SetWidth(520)
  HD.bodyFS:SetJustifyH("LEFT")
  HD.bodyFS:SetJustifyV("TOP")
  HD.topFS = HD.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  HD.topFS:SetPoint("TOPLEFT", 4, -4)
  HD.topFS:SetWidth(520)
  HD.topFS:SetJustifyH("LEFT")
  HD.topFS:SetJustifyV("TOP")
  HD.topFS:Hide()
  HD.bottomFS = HD.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  HD.bottomFS:SetWidth(520)
  HD.bottomFS:SetJustifyH("LEFT")
  HD.bottomFS:SetJustifyV("TOP")
  HD.bottomFS:Hide()
  HD.itemRows = {}
  for i = 1, MAX_ITEM_ROWS do
    local row = CreateFrame("Frame", nil, HD.detailChild)
    row:SetHeight(LY.DETAIL_ITEM_H or 28)
    row:Hide()
    row._amRowIndex = i
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    PaintRowBg(row.bg, 0.05, 0.06, 0.05, 0.35)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(LY.DETAIL_ITEM_ICON or 22, LY.DETAIL_ITEM_ICON or 22)
    row.icon:SetPoint("LEFT", 6, 0)
    row.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    row.nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.nameFS:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.nameFS:SetPoint("RIGHT", -8, 0)
    row.nameFS:SetJustifyH("LEFT")
    row.nameFS:SetWordWrap(false)
    row.helpBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.helpBtn:SetSize(LY.DETAIL_HELP_W or 90, 20)
    row.helpBtn:SetPoint("RIGHT", -4, 0)
    row.helpBtn:Hide()
    row.helpBtn:SetScript("OnClick", function(self)
      local entry = GetEntry(selectedId)
      if not entry then return end
      RunPrimary(entry, DetailBag(entry), self._action, self._itemId)
    end)
    HD.itemRows[i] = row
  end
  do
    local row = CreateFrame("Frame", nil, HD.detailChild)
    row:SetHeight(LY.DETAIL_ITEM_H or 28)
    row:Hide()
    row._amRowIndex = 0
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    PaintRowBg(row.bg, 0.06, 0.07, 0.05, 0.5)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(LY.DETAIL_ITEM_ICON or 22, LY.DETAIL_ITEM_ICON or 22)
    row.icon:SetPoint("LEFT", 6, 0)
    row.icon:SetTexture("Interface\\Icons\\INV_Letter_15")
    row.labelFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.labelFS:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.labelFS:SetPoint("RIGHT", -8, 0)
    row.labelFS:SetJustifyH("LEFT")
    row.labelFS:SetWordWrap(false)
    HD.deliveryRow = row
  end

  -- Create form: preset → title/kind → item rows (or standing fields)
  C.frame = CreateFrame("Frame", nil, parent)
  C.frame:SetAllPoints()
  C.frame:Hide()
  local cTitle = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  cTitle:SetPoint("TOPLEFT", x, -4)
  cTitle:SetText(U.L("WORKSHOP_NEW"))

  local presetIds = { "item", "enchant", "raid", "standing" }
  local presetKeys = {
    "WORKSHOP_PRESET_ITEM", "WORKSHOP_PRESET_ENCHANT",
    "WORKSHOP_PRESET_RAID", "WORKSHOP_PRESET_STANDING",
  }
  local presetW = { 108, 108, 90, 100 }
  local pprev
  for i = 1, #presetIds do
    local id = presetIds[i]
    local btn = CreateFrame("Button", nil, C.frame, "UIPanelButtonTemplate")
    btn:SetSize(presetW[i] or 100, 20)
    if pprev then
      btn:SetPoint("LEFT", pprev, "RIGHT", 4, 0)
    else
      btn:SetPoint("TOPLEFT", x, -22)
    end
    btn:SetText(U.L(presetKeys[i]))
    btn:SetScript("OnClick", function()
      ApplyCreatePreset(id)
    end)
    if T and T.StyleButton then T.StyleButton(btn) end
    C.presetBtns[id] = btn
    pprev = btn
  end

  C.titleLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  C.titleLbl:SetPoint("TOPLEFT", x, -48)
  C.titleLbl:SetText(U.L("WORKSHOP_FIELD_TITLE"))
  C.titleBox = CreateFrame("EditBox", nil, C.frame, "InputBoxTemplate")
  C.titleBox:SetSize(420, 20)
  C.titleBox:SetPoint("TOPLEFT", x + 90, -46)
  C.titleBox:SetAutoFocus(false)
  C.enchantPickBtn = CreateFrame("Button", nil, C.frame, "UIPanelButtonTemplate")
  C.enchantPickBtn:SetSize(100, 20)
  C.enchantPickBtn:SetPoint("LEFT", C.titleBox, "RIGHT", 6, 0)
  C.enchantPickBtn:SetText(U.L("WORKSHOP_ENCHANT_PICK"))
  C.enchantPickBtn:SetScript("OnClick", function()
    OpenEnchantPicker()
  end)
  if T and T.StyleButton then T.StyleButton(C.enchantPickBtn) end
  C.enchantPickBtn:Hide()

  C.dueLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  C.dueLbl:SetPoint("TOPLEFT", x, -48)
  C.dueLbl:SetText(U.L("WORKSHOP_FIELD_DUE"))
  C.dueLbl:Hide()
  C.dueBox = CreateFrame("EditBox", nil, C.frame, "InputBoxTemplate")
  C.dueBox:SetSize(120, 20)
  C.dueBox:SetPoint("TOPLEFT", x + 140, -46)
  C.dueBox:SetAutoFocus(false)
  C.dueBox:SetNumeric(true)
  C.dueBox:Hide()

  C.kindLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  C.kindLbl:SetPoint("TOPLEFT", x, -72)
  C.kindLbl:SetText(U.L("WORKSHOP_FIELD_KIND"))
  C.kindHelp = CreateFrame("CheckButton", nil, C.frame, "UICheckButtonTemplate")
  C.kindHelp:SetPoint("TOPLEFT", x + 86, -68)
  C.kindHelp:SetChecked(true)
  C.kindHelpLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  C.kindHelpLbl:SetPoint("LEFT", C.kindHelp, "RIGHT", 2, 0)
  C.kindHelpLbl:SetText(U.L("WORKSHOP_KIND_HELP"))
  C.kindOffer = CreateFrame("CheckButton", nil, C.frame, "UICheckButtonTemplate")
  C.kindOffer:SetPoint("LEFT", C.kindHelpLbl, "RIGHT", 12, 0)
  C.kindOfferLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  C.kindOfferLbl:SetPoint("LEFT", C.kindOffer, "RIGHT", 2, 0)
  C.kindOfferLbl:SetText(U.L("WORKSHOP_KIND_OFFER"))
  C.kindHelp:SetScript("OnClick", function(self)
    if self:GetChecked() then C.kindOffer:SetChecked(false) end
  end)
  C.kindOffer:SetScript("OnClick", function(self)
    if self:GetChecked() then C.kindHelp:SetChecked(false) end
  end)

  C.raidCb = CreateFrame("CheckButton", nil, C.frame, "UICheckButtonTemplate")
  C.raidCb:SetPoint("TOPLEFT", x + 380, -68)
  C.raidLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  C.raidLbl:SetPoint("LEFT", C.raidCb, "RIGHT", 2, 0)
  C.raidLbl:SetText(U.L("WORKSHOP_RAID_ENTRY"))
  C.raidCb:Hide()
  C.raidLbl:Hide()

  C.symbolLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  C.symbolLbl:SetText(U.L("WORKSHOP_STANDING_SYMBOL"))
  C.symbolLbl:Hide()
  C.symbolBtns = {}
  for i = 1, #STANDING_SYMBOL_KEYS do
    local key = STANDING_SYMBOL_KEYS[i]
    local btn = CreateFrame("Button", nil, C.frame)
    btn:SetSize(22, 22)
    btn.profKey = key
    btn.icon = btn:CreateTexture(nil, "ARTWORK")
    btn.icon:SetAllPoints()
    btn.icon:SetTexture(StandingSymbolIcon(key))
    btn.border = btn:CreateTexture(nil, "OVERLAY")
    btn.border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    btn.border:SetBlendMode("ADD")
    btn.border:SetPoint("CENTER")
    btn.border:SetSize(36, 36)
    btn:SetScript("OnClick", function(self)
      local k = self.profKey
      C.profKey = (k and k ~= "") and k or nil
      MarkStandingSymbols()
    end)
    btn:SetScript("OnEnter", function(self)
      if GameTooltip then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(StandingSymbolLabel(self.profKey))
        GameTooltip:Show()
      end
    end)
    btn:SetScript("OnLeave", function()
      if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    btn:Hide()
    C.symbolBtns[i] = btn
  end

  C.itemsHdr = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  C.itemsHdr:SetText(U.L("WORKSHOP_FIELD_ITEM"))
  C.qtyHdr = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  C.qtyHdr:SetText(U.L("WORKSHOP_FIELD_QTY"))

  C.suggestFrame = CreateFrame("Frame", nil, C.frame, "BackdropTemplate")
  C.suggestFrame:SetFrameStrata("DIALOG")
  C.suggestFrame:SetSize(360, 80)
  if C.suggestFrame.SetBackdrop then
    C.suggestFrame:SetBackdrop({
      bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
  end
  C.suggestFrame:Hide()
  C.suggestFrame:EnableMouse(true)
  C.suggestRows = {}
  for i = 1, WIS.MAX_SUGGESTIONS do
    local srow = CreateFrame("Button", nil, C.suggestFrame)
    srow:SetSize(350, 20)
    srow:SetPoint("TOPLEFT", 4, -((i - 1) * 20) - 2)
    srow:RegisterForClicks("LeftButtonUp")
    srow.icon = srow:CreateTexture(nil, "ARTWORK")
    srow.icon:SetSize(16, 16)
    srow.icon:SetPoint("LEFT", 2, 0)
    srow.nameFS = srow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    srow.nameFS:SetPoint("LEFT", srow.icon, "RIGHT", 4, 0)
    srow.nameFS:SetWidth(320)
    srow.nameFS:SetJustifyH("LEFT")
    srow:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    srow:SetScript("OnClick", function(self)
      if self.itemId then
        ApplyItemSelection(C.suggestRow or 1, self.itemId, self.nameFS:GetText(), nil)
      end
    end)
    srow:Hide()
    C.suggestRows[i] = srow
  end

  for i = 1, MAX_ITEM_ROWS do
    local row = CreateFrame("Frame", nil, C.frame)
    row:SetSize(560, ITEM_ROW_H)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 90, 0)
    row.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    row.itemBox = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
    row.itemBox:SetSize(280, 20)
    row.itemBox:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.itemBox:SetAutoFocus(false)
    row.qtyBox = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
    row.qtyBox:SetSize(48, 20)
    row.qtyBox:SetPoint("LEFT", row.itemBox, "RIGHT", 6, 0)
    row.qtyBox:SetAutoFocus(false)
    row.qtyBox:SetNumeric(true)
    row.qtyBox:SetScript("OnTextChanged", function() UpdateMethodButtons() end)
    row.removeBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.removeBtn:SetSize(22, 20)
    row.removeBtn:SetPoint("LEFT", row.qtyBox, "RIGHT", 4, 0)
    row.removeBtn:SetText("x")
    local idx = i
    row.removeBtn:SetScript("OnClick", function()
      if C.lineCount <= 1 then
        ClearItemRow(C.itemRows[1])
        UpdateMethodButtons()
        return
      end
      for j = idx, C.lineCount - 1 do
        local a, b = C.itemRows[j], C.itemRows[j + 1]
        a.itemId, a.itemLabel = b.itemId, b.itemLabel
        a.suppressText = true
        a.itemBox:SetText(b.itemBox:GetText() or "")
        a.qtyBox:SetText(b.qtyBox:GetText() or "")
        a.suppressText = false
        a.icon:SetTexture(b.icon:GetTexture() or "Interface\\Icons\\INV_Misc_QuestionMark")
      end
      ClearItemRow(C.itemRows[C.lineCount])
      SetLineCount(C.lineCount - 1)
    end)
    row.itemBox:SetScript("OnTextChanged", function(self)
      if row.suppressText then return end
      local text = self:GetText() or ""
      if not WIS.SelectionStillValid(text, row.itemId, row.itemLabel) then
        row.itemId = nil
        row.itemLabel = ""
        row.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
      end
      C.suggestRow = idx
      RefreshSuggest(idx)
      UpdateMethodButtons()
    end)
    row.itemBox:SetScript("OnEnterPressed", function()
      C.suggestRow = idx
      if C.suggest and C.suggestHi and C.suggest[C.suggestHi] then
        SelectSuggestIndex(C.suggestHi)
        return
      end
      local id = WIS.ParseItemId(row.itemBox:GetText() or "")
      if WIS.IsValidItemId(id) then ApplyItemSelection(idx, id, nil, nil) end
    end)
    row.itemBox:SetScript("OnEscapePressed", function(self)
      if C.suggestFrame and C.suggestFrame:IsShown() then HideSuggest() else self:ClearFocus() end
    end)
    row.itemBox:SetScript("OnEditFocusGained", function()
      C.suggestRow = idx
    end)
    if row.itemBox.SetAltArrowKeyMode then row.itemBox:SetAltArrowKeyMode(false) end
    row.itemBox:SetScript("OnKeyDown", function(self, key)
      C.suggestRow = idx
      if not C.suggest or #C.suggest == 0 then return end
      if key == "UP" then
        C.suggestHi = (C.suggestHi or 1) - 1
        if C.suggestHi < 1 then C.suggestHi = #C.suggest end
        RefreshSuggest(idx)
      elseif key == "DOWN" then
        C.suggestHi = (C.suggestHi or 0) + 1
        if C.suggestHi > #C.suggest then C.suggestHi = 1 end
        RefreshSuggest(idx)
      end
    end)
    row:Hide()
    C.itemRows[i] = row
  end

  C.addItemBtn = CreateFrame("Button", nil, C.frame, "UIPanelButtonTemplate")
  C.addItemBtn:SetSize(160, 20)
  C.addItemBtn:SetText(U.L("WORKSHOP_ADD_ITEM"))
  C.addItemBtn:SetScript("OnClick", function()
    if C.lineCount >= MAX_ITEM_ROWS then return end
    SetLineCount(C.lineCount + 1)
  end)

  C.methodLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  C.methodLbl:SetText(U.L("WORKSHOP_FIELD_METHOD"))
  C.methodBtn = CreateFrame("Button", nil, C.frame, "UIPanelButtonTemplate")
  C.methodBtn:SetSize(120, 20)
  C.methodBtn:SetText(U.L("WORKSHOP_METHOD_MAIL"))
  C.methodBtn:SetScript("OnClick", function()
    if C.method == "mail" then
      C.method = "guildbank"
    elseif C.method == "guildbank" then
      C.method = "manual"
    else
      C.method = "mail"
    end
    UpdateMethodButtons()
  end)

  C.tabLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  C.tabLbl:SetText(U.L("WORKSHOP_FIELD_BANK_TAB"))
  C.tabBtn = CreateFrame("Button", nil, C.frame, "UIPanelButtonTemplate")
  C.tabBtn:SetSize(200, 20)
  C.tabBtn:SetScript("OnClick", function()
    local n = NumBankTabs()
    C.tabIndex = (tonumber(C.tabIndex) or 1) + 1
    if C.tabIndex > n then C.tabIndex = 1 end
    UpdateMethodButtons()
  end)
  C.tabBtn:Hide()
  C.tabLbl:Hide()

  C.submit = CreateFrame("Button", nil, C.frame, "UIPanelButtonTemplate")
  C.submit:SetSize(100, 22)
  C.submit:SetText(U.L("WORKSHOP_PUBLISH"))
  C.submit:SetScript("OnClick", function()
    HideSuggest()
    local preset = C.preset or "item"
    if (preset == "raid" or preset == "standing") and not CanShowRaidControls() then
      preset = "item"
    end
    local kind = "help"
    if preset ~= "raid" and preset ~= "standing"
        and C.kindOffer and C.kindOffer:GetChecked() then
      kind = "offer"
    end
    local noItems = (preset == "standing" or preset == "enchant")
    local items = noItems and {} or CollectFormItems()
    if not noItems and #items == 0 then
      if UI.Print then UI:Print(U.L("WORKSHOP_PRESET_NEED_ITEMS")) end
      return
    end
    local title
    if preset == "item" then
      title = AutoTitleFromItems(items)
      if title == "" then
        if UI.Print then UI:Print(U.L("WORKSHOP_PRESET_NEED_ITEMS")) end
        return
      end
    else
      title = C.titleBox and C.titleBox:GetText() or ""
      if WL.CleanText then title = WL.CleanText(title, WL.MAX_TITLE) end
      if title == "" then
        if UI.Print then UI:Print(U.L("WORKSHOP_NEED_TITLE")) end
        return
      end
    end
    local raidPin = (preset == "raid") and true or nil
    local dueRaw = (preset == "enchant" and C.dueBox) and tonumber(C.dueBox:GetText()) or nil
    local profKey = C.profKey
    if preset == "enchant" then
      profKey = profKey or "ench"
    elseif (preset == "item" or preset == "raid") and (not profKey or profKey == "") then
      profKey = InferProfKeyFromItems(items)
    end
    local fields, err = WIS.BuildPublishFields({
      kind = kind,
      title = title,
      body = "",
      profKey = profKey,
      recipeId = C.recipeId,
      items = items,
      deliveryMethod = (#items > 0) and C.method or nil,
      tabIndex = C.tabIndex,
      raidPin = raidPin,
      dueAt = dueRaw,
    })
    if not fields then
      if err and UI.Print then UI:Print(tostring(err)) end
      return
    end
    if fields.items and #fields.items > 0 and not fields.deliveryMethod then
      return
    end
    if Sync then
      local e, perr = Sync:Publish(fields)
      if e and perr == "not_sent" then
        if UI.Print then UI:Print(U.L("WORKSHOP_NOT_SENT")) end
        C.profKey, C.recipeId = nil, nil
        C.frame:Hide()
        ShowDetail(e.id)
      elseif e then
        C.profKey, C.recipeId = nil, nil
        C.frame:Hide()
        ShowDetail(e.id)
      elseif perr == "full" then
        if UI.Print then UI:Print(U.L("WORKSHOP_BOARD_FULL")) end
      elseif perr and UI.Print then
        UI:Print(tostring(perr))
      end
    end
  end)
  C.cancel = CreateFrame("Button", nil, C.frame, "UIPanelButtonTemplate")
  C.cancel:SetSize(80, 22)
  C.cancel:SetPoint("LEFT", C.submit, "RIGHT", 8, 0)
  C.cancel:SetText(U.L("WORKSHOP_BACK"))
  C.cancel:SetScript("OnClick", function()
    HideSuggest()
    C.frame:Hide()
    ShowList()
  end)
  C.lineCount = 1
  ApplyCreatePreset("item")

  HD.chatBox = CreateFrame("EditBox", nil, B.detailChrome, "InputBoxTemplate")
  HD.chatBox:SetSize(420, 20)
  HD.chatBox:SetPoint("BOTTOMLEFT", x, 6)
  HD.chatBox:SetAutoFocus(false)
  HD.chatBox:Hide()
  HD.chatBox:SetScript("OnTextChanged", function(self)
    chatDraft = self:GetText() or ""
  end)
  HD.chatBox:SetScript("OnEnterPressed", function(self)
    if HD.chatSendBtn and HD.chatSendBtn:GetScript("OnClick") then
      HD.chatSendBtn:GetScript("OnClick")(HD.chatSendBtn)
    end
  end)
  HD.chatSendBtn = CreateFrame("Button", nil, B.detailChrome, "UIPanelButtonTemplate")
  HD.chatSendBtn:SetSize(80, 20)
  HD.chatSendBtn:SetPoint("LEFT", HD.chatBox, "RIGHT", 6, 0)
  HD.chatSendBtn:SetText(U.L("WORKSHOP_CHAT_SEND"))
  HD.chatSendBtn:Hide()
  HD.chatSendBtn:SetScript("OnClick", function()
    if not selectedId then return end
    if IsDemoId(selectedId) then
      DemoHint()
      return
    end
    if not Sync or not Sync.PostChat then return end
    local text = HD.chatBox and HD.chatBox:GetText() or ""
    local msg, err = Sync:PostChat(selectedId, text)
    if msg then
      chatDraft = ""
      if HD.chatBox then HD.chatBox:SetText("") end
      UI.RefreshWorkshopDetail()
    elseif err and UI.Print then
      UI:Print(tostring(err))
    end
  end)

  LoadUiSnap()
  MarkFilters()
  ShowList()

  if T and T.StyleButtonsUnder then
    T.StyleButtonsUnder(B.host)
  end

  if GR.BindMessage and UI then
    GR:BindMessage(UI, "WORKSHOP_CHANGED", function()
      if selectedId then UI.RefreshWorkshopDetail() else UI.RefreshWorkshopBoard() end
    end)
  end

  return B.host
end

function UI.ShowWorkshopBoard()
  EnsureOptInThen(function()
    LoadUiSnap()
    returnTo = "board"
    ShowList()
  end)
end

function UI.IsWorkshopDetailOpen()
  return B.detailChrome and B.detailChrome:IsShown() and selectedId ~= nil
end

--- Open a workshop entry from Overview "For you" or deep links.
-- opts.returnTo: "general" | "board" (default board)
function UI.OpenWorkshopEntry(entryId, opts)
  opts = opts or {}
  entryId = tostring(entryId or "")
  if entryId == "" then return end
  EnsureOptInThen(function()
    if UI.ShowTab then UI:ShowTab("prof") end
    if UI.ShowProfSubTab then UI:ShowProfSubTab("board") end
    ShowDetail(entryId, { returnTo = opts.returnTo == "general" and "general" or "board" })
  end)
end

--- Prefill a board Gesuch from recipe search / catalog. Publish only on confirm.
-- opts: { title?, profKey?, recipeId?, itemId?, targetQty?, kind?, deliveryMethod? }
function UI.OpenWorkshopPrefill(opts)
  opts = opts or {}
  EnsureOptInThen(function()
    if UI.ShowTab then UI:ShowTab("prof") end
    if UI.ShowProfSubTab then UI:ShowProfSubTab("board") end
    local itemId = tonumber(opts.itemId)
    local items = opts.items
    if (not items or #items == 0) and WIS.IsValidItemId(itemId) then
      items = { { itemId = itemId, targetQty = opts.targetQty } }
    end
    OpenCreate({
      kind = opts.kind or "help",
      title = opts.title or "",
      profKey = opts.profKey,
      recipeId = opts.recipeId,
      items = items,
      itemId = WIS.IsValidItemId(itemId) and itemId or nil,
      targetQty = opts.targetQty,
      deliveryMethod = opts.deliveryMethod or "mail",
      tabIndex = opts.tabIndex,
      preset = opts.preset,
      noItem = opts.noItem,
      dueAt = opts.dueAt,
      raidPin = opts.raidPin,
    })
  end)
end

--- Temp demo entry for viewer UX tests. Not stored, not synced.
-- mode: "raid" (default) | "item"
function UI.WorkshopOpenDemo(mode)
  mode = (mode == "item") and "item" or "raid"
  EnsureOptInThen(function()
    local now = math.floor(tonumber(GetServerTime and GetServerTime()) or 0)
    if mode == "item" then
      demoEntry = {
        id = "demo-item",
        creatorKey = "DemoPlayer-Realm",
        createdAt = now,
        updatedAt = now,
        status = "open",
        kind = "help",
        title = "",
        items = { { itemId = 13446, targetQty = 20 } },
        itemId = 13446,
        targetQty = 20,
        deliveryMethod = "mail",
        assignees = {},
        raidPin = false,
        rev = 1,
      }
    else
      -- Multi-item raid: potion / bar / cloth → different crafts in icons
      demoEntry = {
        id = "demo-raid",
        creatorKey = "DemoPlayer-Realm",
        createdAt = now,
        updatedAt = now,
        status = "open",
        kind = "help",
        title = "Demo Raid — Molten Core",
        items = {
          { itemId = 13446, targetQty = 20 }, -- Major Healing Potion
          { itemId = 12360, targetQty = 4 },  -- Arcanite Bar
          { itemId = 14047, targetQty = 40 }, -- Runecloth
        },
        itemId = 13446,
        targetQty = 64,
        deliveryMethod = "mail",
        assignees = {},
        raidPin = true,
        rev = 1,
      }
    end
    if UI.ShowTab then UI:ShowTab("prof") end
    if UI.ShowProfSubTab then UI:ShowProfSubTab("board") end
    DemoHint()
    ShowDetail(demoEntry.id, { returnTo = "board" })
  end)
end

-- Test/helper: apply a delayed item-name load (stale A after B must no-op).
function UI.WorkshopApplyItemLoadForTest(itemId, name, icon, token)
  TryApplyLoadedName(itemId, name, icon, token)
end

function UI.WorkshopCreateStateForTest()
  return C
end

function UI.WorkshopDisplayTitle(e)
  return F.DisplayTitle(e)
end

function UI.WorkshopEntryKindBadge(e)
  return F.EntryKindBadge(e)
end
