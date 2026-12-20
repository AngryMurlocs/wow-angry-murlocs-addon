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
local RLV = GR.RecipeListView
local LY = {
  ROW_H = (T and T.JOB_ROW_H) or 50,
  NUM_ROWS = 12, -- visible recycled pool (virtual list)
  LIST_W = 462,
  STATUS_COL_W = 100,
  ICON_SZ = 28,
  ICON_MAX = 6,
  DETAIL_W = 600,
  DETAIL_ITEM_H = 30,
  DETAIL_ITEM_ICON = 22,
  DETAIL_HELP_W = 90,
  LINE_H = 16,
}
local boardDisplay = {} -- logical rows for virtual paint
local F = {} -- format/paint helpers (filled below)

local filter = "open"
local selectedId
local detailView = "overview" -- overview | contributors | chat
local scrollY = 0
local returnTo = "board" -- board | general | prefill
local lastSelectedId
local demoEntry -- temp viewer preview; never in Bag().entries / never synced
local createFromPrefill = false

-- Create-form state folded into one table (upvalue budget).
local C = {
  method = "mail",
  tabIndex = 1,
  profKey = nil,
  recipeId = nil,
  enchantTitle = nil,
  dueMode = "none", -- none | schedule
  catalog = nil,
  catalogEpoch = nil,
  suggest = nil,
  suggestHi = 0,
  suggestRow = nil, -- focused item row index
  suggestEpoch = 0,
  loadToken = 0,
  itemRows = {}, -- UI row frames
  lineCount = 1,
  preset = "item", -- item | enchant | raid | standing
  presetBtns = {},
  drafts = { item = {}, enchant = {}, raid = {}, standing = {} },
}
local chatDraft = ""
local MAX_BANK_TABS = 8
local MAX_ITEM_ROWS = 8
local ITEM_ROW_H = 34
-- Create-form column metrics live on LY to avoid AttachWorkshopBoard upvalue blowups.
LY.CREATE_LABEL_W = 90
LY.CREATE_ICON_W = 28
LY.CREATE_QTY_W = 44
LY.CREATE_QTY_BTN_W = 22
LY.CREATE_REMOVE_W = 22
LY.CREATE_FOOTER_H = 36
LY.CREATE_DELIVERY_H = 28
LY.CREATE_TARGET_ROWS = 4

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

--- recipeId → profKey for recipes with ≥1 guild crafter.
-- Declared above BuildEnchantGroups (Lua 5.1: later locals are not visible upvalues).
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
  local label = ResolveEnchantDisplayName(C.recipeId, name)
  C.enchantTitle = label
  if C.titleBox then
    C.titleBox:SetText(label)
  end
  if F.UpdatePublishEnabled then F.UpdatePublishEnabled() end
end

local function HexPalette(palette)
  if type(palette) ~= "table" then return "ffffff" end
  local r = math.floor(math.max(0, math.min(1, tonumber(palette[1]) or 1)) * 255 + 0.5)
  local g = math.floor(math.max(0, math.min(1, tonumber(palette[2]) or 1)) * 255 + 0.5)
  local b = math.floor(math.max(0, math.min(1, tonumber(palette[3]) or 1)) * 255 + 0.5)
  return string.format("%02x%02x%02x", r, g, b)
end

--- Local due label with tone color for board/detail strings.
function F.DueDisplay(dueAt, now)
  if not WL.FormatDueAt then return nil, nil end
  now = tonumber(now) or (GetServerTime and GetServerTime()) or 0
  local text, tone = WL.FormatDueAt(dueAt, now)
  if not text then return nil, nil end
  local line = string.format(U.L("WORKSHOP_DUE"), text)
  if tone == "overdue" then
    return "|cff" .. HexPalette(T and T.DANGER) .. line .. "|r", tone
  end
  if tone == "today" then
    return "|cff" .. HexPalette(T and T.GOLD) .. line .. "|r", tone
  end
  return line, tone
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
  local selectedLabel = StandingSymbolLabel(cur)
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
  if C.symbolNameFS then
    C.symbolNameFS:SetText(selectedLabel or "")
    if T and T.SetTextColor then T.SetTextColor(C.symbolNameFS, T.GOLD) end
  end
end

--- Single board/detail status from entry state.
function F.EntryStatus(e)
  if not e then return U.L("WORKSHOP_STATUS_OPEN") end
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
  return U.L("WORKSHOP_STATUS_OPEN")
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
    local dueLine = F.DueDisplay(e.dueAt)
    if dueLine then return dueLine end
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
  if UI.SetWorkshopNavVisible then UI.SetWorkshopNavVisible(true) end
  if UI.RestoreWorkshopReturnCtx and returnTo == "prefill" then
    returnTo = "board"
    UI:RestoreWorkshopReturnCtx()
    return
  end
  UI.RefreshWorkshopBoard()
end

local function ShowDetail(id, opts)
  opts = opts or {}
  selectedId = id
  lastSelectedId = id
  if opts.returnTo == "general" or opts.returnTo == "board" or opts.returnTo == "prefill" then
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
  if UI.SetWorkshopNavVisible then UI.SetWorkshopNavVisible(false) end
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
  -- Left workshop nav owns active chrome; board filter chips removed.
end

local function MarkViews()
  for id, btn in pairs(HD.viewBtns) do
    if T and T.StyleTabButton then
      T.StyleTabButton(btn, id == detailView)
    end
  end
end

local function SetFilter(id, opts)
  opts = opts or {}
  if id ~= "open" and id ~= "all" and id ~= "mine" and id ~= "done" then
    id = "open"
  end
  filter = id
  if opts.resetScroll then
    scrollY = 0
  end
  SaveUiSnap()
  if not opts.skipRefresh then
    UI.RefreshWorkshopBoard()
  end
end

function UI.SetWorkshopFilter(id, opts)
  SetFilter(id, opts)
end

function UI.GetWorkshopFilter()
  return filter
end

function UI.GetWorkshopScrollY()
  if B.listScroll and B.listScroll.GetVerticalScroll then
    return B.listScroll:GetVerticalScroll() or scrollY or 0
  end
  return scrollY or 0
end

function UI.SetWorkshopScrollY(y)
  scrollY = tonumber(y) or 0
  if B.listScroll and B.listScroll.SetVerticalScroll then
    B.listScroll:SetVerticalScroll(scrollY)
  end
end

function UI.LoadWorkshopUiSnap()
  LoadUiSnap()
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

local function ResetBoardRow(row)
  if not row then return end
  row.entryId = nil
  row.isSection = nil
  row._amFullTitle = nil
  row:EnableMouse(false)
  row:SetScript("OnEnter", nil)
  row:SetScript("OnLeave", nil)
  HideBoardIcons(row)
  if row.statusFS then row.statusFS:SetText("") end
  if row.titleFS then row.titleFS:SetText("") end
  if row.metaFS then row.metaFS:SetText("") end
  if T and T.ApplyRowChrome then
    T.ApplyRowChrome(row, row._amRowIndex or 0, false)
  elseif row.bg then
    PaintRowBg(row.bg, 0.05, 0.06, 0.05, 0.35)
  end
end

function F.PaintBoardRow(row, e)
  ResetBoardRow(row)
  if e and e._section then
    row.isSection = true
    row:EnableMouse(false)
    PaintRowBg(row.bg, 0.08, 0.09, 0.08, 0.55)
    row.titleFS:ClearAllPoints()
    row.titleFS:SetPoint("LEFT", 8, 0)
    row.titleFS:SetWidth(math.max(40, (LY.LIST_W or 462) - 16))
    row.titleFS:SetText(e._section == "raid" and U.L("WORKSHOP_SECTION_RAID") or U.L("WORKSHOP_SECTION_NORMAL"))
    if T and T.SetTextColor then T.SetTextColor(row.titleFS, T.GOLD or T.WARM) end
    row:Show()
    return
  end
  if not e then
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
  local listW = LY.LIST_W or 462
  local iconW = F.PaintBoardIcons(row, e, B._itemProfById)
  local textW = listW - iconW - 12 - LY.STATUS_COL_W - 10
  if textW < 80 then textW = 80 end
  row.titleFS:ClearAllPoints()
  row.titleFS:SetPoint("TOPLEFT", row, "TOPLEFT", iconW + 6, -4)
  row.titleFS:SetWidth(textW)
  row.metaFS:ClearAllPoints()
  row.metaFS:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", iconW + 6, 4)
  row.metaFS:SetWidth(textW)
  row.statusFS:SetWidth(LY.STATUS_COL_W)
  local badge = F.EntryKindBadge(e)
  local fullTitle = F.DisplayTitle(e)
  row._amFullTitle = fullTitle
  local titleBytes = math.max(24, math.floor(textW * 0.7))
  local title = Trunc(fullTitle, titleBytes)
  row.titleFS:SetText(badge .. " " .. title)
  if T and T.SetTextColor then
    T.SetTextColor(row.titleFS, T.GOLD or T.WARM)
    T.SetTextColor(row.metaFS, T.TEXT_BODY or T.TEXT)
    T.SetTextColor(row.statusFS, T.TEXT_BODY or T.TEXT)
  end
  row.metaFS:SetText(Trunc(F.BoardContext(e), math.max(24, math.floor(textW * 0.85))))
  row.statusFS:SetText(F.EntryStatus(e))
  row:SetScript("OnEnter", function(self)
    if T and T.RowHoverEnter then T.RowHoverEnter(self) end
    if self._amFullTitle and GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(self._amFullTitle, 1, 1, 1, 1, true)
      GameTooltip:Show()
    end
  end)
  row:SetScript("OnLeave", function(self)
    if T and T.RowHoverLeave then T.RowHoverLeave(self) end
    if GameTooltip_Hide then GameTooltip_Hide() end
  end)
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

local function BoardListWidth()
  local host = B.listScroll or B.listChrome or B.host
  local w = host and host.GetWidth and host:GetWidth() or 0
  local sb = (T and T.SCROLLBAR_W) or 24
  local inset = (T and T.INSET) or 8
  if w and w > 80 then
    return math.max(120, w - sb - inset)
  end
  return LY.LIST_W or 462
end

local function PaintBoardVisible()
  local display = boardDisplay or {}
  local n = #display
  local contentH = (RLV and RLV.ContentHeight and RLV.ContentHeight(n, LY.ROW_H))
      or math.max(n, 1) * LY.ROW_H
  if B.listChild then
    B.listChild:SetWidth(LY.LIST_W)
    B.listChild:SetHeight(contentH)
  end
  if B.listScroll and B.listScroll.GetVerticalScroll then
    scrollY = B.listScroll:GetVerticalScroll() or scrollY or 0
  end
  local viewH = (B.listScroll and B.listScroll.GetHeight and B.listScroll:GetHeight()) or (LY.NUM_ROWS * LY.ROW_H)
  local maxY = math.max(0, contentH - viewH)
  if B.listScroll and B.listScroll.GetVerticalScrollRange then
    local range = B.listScroll:GetVerticalScrollRange()
    if range and range > 0 then maxY = range end
  end
  if scrollY < 0 then scrollY = 0 end
  if scrollY > maxY then scrollY = maxY end
  if B.listScroll and B.listScroll.SetVerticalScroll then
    local cur = B.listScroll:GetVerticalScroll() or 0
    if math.abs(cur - scrollY) > 0.5 then
      B.listScroll:SetVerticalScroll(scrollY)
    end
  end
  local first = 1
  if RLV and RLV.FirstVisibleIndex then
    first = RLV.FirstVisibleIndex(scrollY, LY.ROW_H, n)
  else
    first = math.floor((scrollY or 0) / LY.ROW_H) + 1
  end
  if first < 1 then first = 1 end
  for i = 1, LY.NUM_ROWS do
    local row = EnsureBoardRow(i)
    local idx = first + i - 1
    if row then
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 0, -((idx - 1) * LY.ROW_H))
      row:SetPoint("TOPRIGHT", 0, -((idx - 1) * LY.ROW_H))
      row:SetHeight(LY.ROW_H - 2)
      if idx <= n then
        F.PaintBoardRow(row, display[idx])
      else
        ResetBoardRow(row)
        row:Hide()
      end
    end
  end
end

local function MainWindowShown()
  if UI.IsMainWindowShown then return UI:IsMainWindowShown() end
  return true
end

local workshopPaintPending = false
local function ScheduleWorkshopPaint()
  if not MainWindowShown() then
    UI._workshopDirty = true
    return
  end
  if workshopPaintPending then return end
  workshopPaintPending = true
  C_Timer.After(0.1, function()
    workshopPaintPending = false
    if not MainWindowShown() then
      UI._workshopDirty = true
      return
    end
    UI._workshopDirty = false
    if selectedId then UI.RefreshWorkshopDetail() else UI.RefreshWorkshopBoard() end
  end)
end

function UI.RefreshWorkshopBoard()
  if not MainWindowShown() then
    UI._workshopDirty = true
    return
  end
  if not B.listChrome or not B.listChrome:IsShown() then return end
  UI._workshopBoardPaints = (UI._workshopBoardPaints or 0) + 1
  MarkFilters()
  LY.LIST_W = BoardListWidth()
  if B.listTitle then
    local titleKey = "WORKSHOP_NAV_MATCHING"
    if filter == "all" then titleKey = "WORKSHOP_NAV_ALL_OPEN"
    elseif filter == "mine" then titleKey = "WORKSHOP_NAV_MINE"
    elseif filter == "done" then titleKey = "WORKSHOP_NAV_ARCHIVE"
    end
    B.listTitle:SetText(U.L(titleKey))
  end
  local ws = Bag()
  B._itemProfById = BuildItemProfMap()
  local list = WL.List(ws, filter, PlayerKey(), U.WallTime and U.WallTime() or 0, {
    viewerProfs = ViewerProfKeys(),
    itemProfById = B._itemProfById,
  })
  boardDisplay = BuildBoardDisplay(list)
  if B.emptyText then
    if #list == 0 then
      B.emptyText:Show()
      if filter == "open" then
        B.emptyText:SetText(U.L("WORKSHOP_EMPTY_OPEN_HINT"))
      else
        B.emptyText:SetText(U.L("WORKSHOP_EMPTY"))
      end
    else
      B.emptyText:Hide()
    end
  end
  if B.emptyAllBtn then
    if #list == 0 and filter == "open" then
      B.emptyAllBtn:Show()
    else
      B.emptyAllBtn:Hide()
    end
  end
  PaintBoardVisible()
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
  if not MainWindowShown() then
    UI._workshopDirty = true
    return
  end
  if not B.detailChrome or not B.detailChrome:IsShown() or not selectedId then return end
  UI._workshopDetailPaints = (UI._workshopDetailPaints or 0) + 1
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
      do
        local dueTxt = F.DueDisplay(e.dueAt)
        if dueTxt then topLines[#topLines + 1] = dueTxt end
      end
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

local function PublishLabelKey(preset)
  if preset == "enchant" then return "WORKSHOP_PUBLISH_ENCHANT" end
  if preset == "raid" then return "WORKSHOP_PUBLISH_RAID" end
  if preset == "standing" then return "WORKSHOP_PUBLISH_STANDING" end
  return "WORKSHOP_PUBLISH_ITEM"
end

local function CollectFormItemRows()
  local rows = {}
  for i = 1, C.lineCount or 0 do
    local row = C.itemRows[i]
    if row then
      local id = row.itemId
      if not WIS.IsValidItemId(id) then
        id = WIS.ParseItemId(row.itemBox and row.itemBox:GetText() or "")
      end
      local text = row.itemBox and row.itemBox:GetText() or ""
      local qtyText = row.qtyBox and row.qtyBox:GetText() or ""
      local qty = WL.ParseCreateQty and WL.ParseCreateQty(qtyText) or tonumber(qtyText)
      rows[#rows + 1] = { itemId = id, qty = qty, text = text }
    end
  end
  return rows
end

local function CollectFormItems()
  local rows = CollectFormItemRows()
  if not WL.ValidateCreateItemRows then
    local items = {}
    for i = 1, #rows do
      local r = rows[i]
      if WIS.IsValidItemId(r.itemId) and WL.IsValidCreateQty and WL.IsValidCreateQty(r.qty) then
        items[#items + 1] = { itemId = r.itemId, targetQty = r.qty }
      end
    end
    return items
  end
  local items = WL.ValidateCreateItemRows(rows)
  return items or {}
end

local function ValidateFormItems()
  if not WL.ValidateCreateItemRows then
    local items = CollectFormItems()
    if #items == 0 then return nil, "need_items" end
    return items, nil
  end
  return WL.ValidateCreateItemRows(CollectFormItemRows())
end

local function CreateTitleText()
  local title = ""
  if C.titleBox and C.titleBox.GetText then
    title = C.titleBox:GetText() or ""
  end
  if WL.CleanText then title = WL.CleanText(title, WL.MAX_TITLE) or title end
  return title
end

local function CreateFormHint()
  local preset = C.preset or "item"
  if (preset == "raid" or preset == "standing") and not CanShowRaidControls() then
    return U.L("WORKSHOP_CREATE_NEED_OFFICER")
  end
  if preset == "item" or preset == "raid" then
    local items, err = ValidateFormItems()
    if not items then
      if err == "need_item" then return U.L("WORKSHOP_CREATE_HINT_NEED_ITEM") end
      if err == "need_qty" then return U.L("WORKSHOP_CREATE_HINT_NEED_QTY") end
      if err == "qty_overflow" then return U.L("WORKSHOP_CREATE_HINT_QTY_OVERFLOW") end
      return U.L("WORKSHOP_PRESET_NEED_ITEMS")
    end
    if preset == "raid" and CreateTitleText() == "" then
      return U.L("WORKSHOP_NEED_TITLE")
    end
    local n = #items
    return string.format(U.L("WORKSHOP_CREATE_SUMMARY_ITEMS"), n)
  end
  if CreateTitleText() == "" then
    return U.L("WORKSHOP_NEED_TITLE")
  end
  if preset == "enchant" and C.dueMode == "schedule" then
    local d = C.dueDateBox and C.dueDateBox:GetText() or ""
    local t = C.dueTimeBox and C.dueTimeBox:GetText() or ""
    if d == "" and t == "" then
      return U.L("WORKSHOP_CREATE_HINT_DUE")
    end
    local unix, err = WL.ParseLocalDateTime and WL.ParseLocalDateTime(d, t) or nil, "invalid"
    if not unix then
      return U.L("WORKSHOP_CREATE_HINT_DUE")
    end
  end
  return U.L("WORKSHOP_CREATE_SUMMARY_READY")
end

local function CreateFormCanPublish()
  local preset = C.preset or "item"
  if (preset == "raid" or preset == "standing") and not CanShowRaidControls() then
    return false
  end
  if preset == "item" then
    local items = ValidateFormItems()
    return items ~= nil
  end
  if CreateTitleText() == "" then return false end
  if preset == "raid" then
    local items = ValidateFormItems()
    return items ~= nil
  end
  if preset == "enchant" and C.dueMode == "schedule" then
    local d = C.dueDateBox and C.dueDateBox:GetText() or ""
    local t = C.dueTimeBox and C.dueTimeBox:GetText() or ""
    local unix = WL.ParseLocalDateTime and select(1, WL.ParseLocalDateTime(d, t))
    if not unix then return false end
  end
  return true
end

function F.UpdatePublishEnabled()
  if not C.submit then return end
  local ok = CreateFormCanPublish()
  if ok then C.submit:Enable() else C.submit:Disable() end
  if C.summaryFS then
    C.summaryFS:SetText(CreateFormHint() or "")
    if T and T.SetTextColor then
      T.SetTextColor(C.summaryFS, ok and T.MUTED or T.DANGER)
    end
  end
  if C.submit then
    C.submit:SetText(U.L(PublishLabelKey(C.preset or "item")))
  end
end

local function UpdateMethodButtons()
  local showItems = C.preset == "item" or C.preset == "raid"
  if C.methodRow then
    if showItems then C.methodRow:Show() else C.methodRow:Hide() end
  end
  if C.methodLbl then
    if showItems then C.methodLbl:Show() else C.methodLbl:Hide() end
  end
  local methods = { "mail", "guildbank", "manual" }
  for i = 1, #methods do
    local m = methods[i]
    local cb = C.methodRadios and C.methodRadios[m]
    if cb then
      if showItems then cb:Show() else cb:Hide() end
      cb:SetChecked(C.method == m)
    end
    local lbl = C.methodRadioLbls and C.methodRadioLbls[m]
    if lbl then
      if showItems then lbl:Show() else lbl:Hide() end
    end
  end
  if C.tabBtn then
    C.tabBtn:SetText(BankTabName(C.tabIndex))
    if showItems and C.method == "guildbank" then
      C.tabBtn:Show()
      if C.tabLbl then C.tabLbl:Show() end
    else
      C.tabBtn:Hide()
      if C.tabLbl then C.tabLbl:Hide() end
    end
  end
  F.UpdatePublishEnabled()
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

local function CreateInnerWidth()
  local w = C.frame and C.frame.GetWidth and C.frame:GetWidth() or 0
  local inset = (T and T.INSET) or 8
  if w and w > 120 then return math.max(200, w - 2 * inset) end
  return 600
end

local function LayoutCreateItemRow(row, rowW)
  if not row then return end
  local gap = (T and T.ELEM_GAP) or 6
  local iconW = LY.CREATE_ICON_W
  local qtyW = LY.CREATE_QTY_W
  local qtyBtnW = LY.CREATE_QTY_BTN_W or 22
  local remW = LY.CREATE_REMOVE_W
  row:SetHeight(ITEM_ROW_H)
  row:SetWidth(rowW)
  local qtyBlock = qtyBtnW + 2 + qtyW + 2 + qtyBtnW
  local right = qtyBlock + gap + remW
  local boxW = math.max(80, rowW - iconW - gap - right - 4)
  if row.icon then
    row.icon:ClearAllPoints()
    row.icon:SetSize(iconW, iconW)
    row.icon:SetPoint("LEFT", 0, 0)
  end
  if row.itemBox then
    row.itemBox:ClearAllPoints()
    row.itemBox:SetPoint("LEFT", row.icon, "RIGHT", gap, 0)
    row.itemBox:SetWidth(boxW)
  end
  if row.qtyMinus then
    row.qtyMinus:ClearAllPoints()
    row.qtyMinus:SetPoint("LEFT", row.itemBox, "RIGHT", gap, 0)
  end
  if row.qtyBox then
    row.qtyBox:ClearAllPoints()
    row.qtyBox:SetPoint("LEFT", row.qtyMinus or row.itemBox, "RIGHT", 2, 0)
    row.qtyBox:SetWidth(qtyW)
  end
  if row.qtyPlus then
    row.qtyPlus:ClearAllPoints()
    row.qtyPlus:SetPoint("LEFT", row.qtyBox, "RIGHT", 2, 0)
  end
  if row.removeBtn then
    row.removeBtn:ClearAllPoints()
    row.removeBtn:SetPoint("LEFT", row.qtyPlus or row.qtyBox, "RIGHT", 4, 0)
  end
end

--- Progressive create layout: header cancel + presets + body + fixed footer publish.
function F.LayoutCreateForm()
  if not C.frame then return end
  local inset = (T and T.INSET) or 8
  local gap = (T and T.GAP) or 16
  local elem = (T and T.ELEM_GAP) or 6
  local btnH = (T and T.BTN_H) or 22
  local labelW = LY.CREATE_LABEL_W
  local iconW = LY.CREATE_ICON_W
  local qtyW = LY.CREATE_QTY_W
  local qtyBtnW = LY.CREATE_QTY_BTN_W or 22
  local remW = LY.CREATE_REMOVE_W
  local footerH = LY.CREATE_FOOTER_H or 36
  local innerW = CreateInnerWidth()
  local frameH = (C.frame.GetHeight and C.frame:GetHeight()) or 400
  local preset = C.preset or "item"
  local showTitle = (preset == "standing" or preset == "enchant" or preset == "raid")
  local showKind = (preset == "item")
  local showItems = (preset == "item" or preset == "raid")
  local showDue = (preset == "enchant")
  local showStanding = (preset == "standing")

  if C.raidCb then
    C.raidCb:Hide()
    C.raidCb:SetChecked(preset == "raid")
  end
  if C.raidLbl then C.raidLbl:Hide() end

  if C.titleFS then
    C.titleFS:ClearAllPoints()
    C.titleFS:SetPoint("TOPLEFT", inset, -4)
    C.titleFS:SetText(U.L("WORKSHOP_CREATE_TITLE"))
    if T and T.SetTextColor then T.SetTextColor(C.titleFS, T.GOLD) end
  end
  if C.cancel then
    C.cancel:ClearAllPoints()
    C.cancel:SetSize(100, btnH)
    C.cancel:SetPoint("TOPRIGHT", -inset, -4)
    C.cancel:SetText(U.L("WORKSHOP_BACK"))
  end
  if C.footer then
    C.footer:ClearAllPoints()
    C.footer:SetPoint("BOTTOMLEFT", inset, 2)
    C.footer:SetPoint("BOTTOMRIGHT", -inset, 2)
    C.footer:SetHeight(footerH)
    C.footer:Show()
  end
  if C.footerDiv then
    C.footerDiv:ClearAllPoints()
    C.footerDiv:SetPoint("BOTTOMLEFT", inset, footerH + 2)
    C.footerDiv:SetPoint("BOTTOMRIGHT", -inset, footerH + 2)
    C.footerDiv:SetHeight(1)
    C.footerDiv:Show()
  end
  if C.submit then
    C.submit:ClearAllPoints()
    C.submit:SetSize(130, btnH)
    C.submit:SetPoint("BOTTOMRIGHT", -inset, 6)
    if T and T.StylePrimaryButton then T.StylePrimaryButton(C.submit) end
  end
  if C.summaryFS then
    C.summaryFS:ClearAllPoints()
    C.summaryFS:SetPoint("BOTTOMLEFT", inset, 10)
    C.summaryFS:SetPoint("RIGHT", C.submit, "LEFT", -elem, 0)
    C.summaryFS:Show()
  end

  local presetY = -(4 + btnH + elem)
  local pprev
  local presetOrder = { "item", "enchant", "raid", "standing" }
  for i = 1, #presetOrder do
    local btn = C.presetBtns[presetOrder[i]]
    if btn and btn.IsShown and btn:IsShown() then
      btn:ClearAllPoints()
      btn:SetHeight(btnH)
      if pprev then
        btn:SetPoint("LEFT", pprev, "RIGHT", elem, 0)
      else
        btn:SetPoint("TOPLEFT", inset, presetY)
      end
      pprev = btn
    end
  end

  local y = presetY - btnH - gap
  local fieldW = math.max(120, innerW - labelW - elem)

  if showKind then
    if C.kindLbl then C.kindLbl:Hide() end
    if C.kindHelp then
      C.kindHelp:ClearAllPoints()
      C.kindHelp:SetPoint("TOPLEFT", inset, y + 2)
      C.kindHelp:Show()
    end
    if C.kindHelpLbl then
      C.kindHelpLbl:ClearAllPoints()
      C.kindHelpLbl:SetPoint("LEFT", C.kindHelp, "RIGHT", 2, 0)
      C.kindHelpLbl:Show()
    end
    if C.kindOffer then
      C.kindOffer:ClearAllPoints()
      C.kindOffer:SetPoint("LEFT", C.kindHelpLbl, "RIGHT", 16, 0)
      C.kindOffer:Show()
    end
    if C.kindOfferLbl then
      C.kindOfferLbl:ClearAllPoints()
      C.kindOfferLbl:SetPoint("LEFT", C.kindOffer, "RIGHT", 2, 0)
      C.kindOfferLbl:Show()
    end
    y = y - 28
  else
    if C.kindLbl then C.kindLbl:Hide() end
    if C.kindHelp then C.kindHelp:Hide() end
    if C.kindHelpLbl then C.kindHelpLbl:Hide() end
    if C.kindOffer then C.kindOffer:Hide() end
    if C.kindOfferLbl then C.kindOfferLbl:Hide() end
  end

  if showTitle then
    if C.titleLbl then
      C.titleLbl:ClearAllPoints()
      C.titleLbl:SetPoint("TOPLEFT", inset, y)
      C.titleLbl:SetText(preset == "enchant" and U.L("WORKSHOP_FIELD_ENCHANT") or U.L("WORKSHOP_FIELD_TITLE"))
      C.titleLbl:Show()
    end
    if C.titleBox then
      C.titleBox:ClearAllPoints()
      C.titleBox:SetPoint("TOPLEFT", inset + labelW, y + 2)
      local tw = fieldW
      if preset == "enchant" and C.enchantPickBtn then
        tw = math.max(100, fieldW - 100 - elem)
      end
      C.titleBox:SetWidth(tw)
      C.titleBox:Show()
    end
    if C.enchantPickBtn then
      if preset == "enchant" then
        C.enchantPickBtn:ClearAllPoints()
        C.enchantPickBtn:SetPoint("LEFT", C.titleBox, "RIGHT", elem, 0)
        C.enchantPickBtn:SetSize(100, btnH)
        C.enchantPickBtn:Show()
      else
        C.enchantPickBtn:Hide()
      end
    end
    y = y - 28
  else
    if C.titleLbl then C.titleLbl:Hide() end
    if C.titleBox then C.titleBox:Hide() end
    if C.enchantPickBtn then C.enchantPickBtn:Hide() end
  end

  if showDue then
    if C.dueLbl then
      C.dueLbl:ClearAllPoints()
      C.dueLbl:SetPoint("TOPLEFT", inset, y)
      C.dueLbl:SetText(U.L("WORKSHOP_FIELD_DUE"))
      C.dueLbl:Show()
    end
    if C.dueNone then
      C.dueNone:ClearAllPoints()
      C.dueNone:SetPoint("TOPLEFT", inset + labelW, y + 2)
      C.dueNone:Show()
      C.dueNone:SetChecked(C.dueMode ~= "schedule")
    end
    if C.dueNoneLbl then
      C.dueNoneLbl:ClearAllPoints()
      C.dueNoneLbl:SetPoint("LEFT", C.dueNone, "RIGHT", 2, 0)
      C.dueNoneLbl:Show()
    end
    if C.dueSched then
      C.dueSched:ClearAllPoints()
      C.dueSched:SetPoint("LEFT", C.dueNoneLbl, "RIGHT", 12, 0)
      C.dueSched:Show()
      C.dueSched:SetChecked(C.dueMode == "schedule")
    end
    if C.dueSchedLbl then
      C.dueSchedLbl:ClearAllPoints()
      C.dueSchedLbl:SetPoint("LEFT", C.dueSched, "RIGHT", 2, 0)
      C.dueSchedLbl:Show()
    end
    y = y - 26
    local showSchedule = (C.dueMode == "schedule")
    if C.dueDateBox then
      if showSchedule then
        C.dueDateBox:ClearAllPoints()
        C.dueDateBox:SetPoint("TOPLEFT", inset + labelW, y + 2)
        C.dueDateBox:SetWidth(100)
        C.dueDateBox:Show()
      else
        C.dueDateBox:Hide()
      end
    end
    if C.dueTimeBox then
      if showSchedule then
        C.dueTimeBox:ClearAllPoints()
        C.dueTimeBox:SetPoint("LEFT", C.dueDateBox, "RIGHT", 8, 0)
        C.dueTimeBox:SetWidth(60)
        C.dueTimeBox:Show()
      else
        C.dueTimeBox:Hide()
      end
    end
    if C.dueHintFS then
      if showSchedule then
        C.dueHintFS:ClearAllPoints()
        C.dueHintFS:SetPoint("LEFT", C.dueTimeBox, "RIGHT", 8, 0)
        C.dueHintFS:SetText(U.L("WORKSHOP_DUE_TZ_HINT"))
        C.dueHintFS:Show()
      else
        C.dueHintFS:Hide()
      end
    end
    if C.dueBox then C.dueBox:Hide() end
    y = y - (showSchedule and 28 or 4)
  else
    if C.dueLbl then C.dueLbl:Hide() end
    if C.dueNone then C.dueNone:Hide() end
    if C.dueNoneLbl then C.dueNoneLbl:Hide() end
    if C.dueSched then C.dueSched:Hide() end
    if C.dueSchedLbl then C.dueSchedLbl:Hide() end
    if C.dueDateBox then C.dueDateBox:Hide() end
    if C.dueTimeBox then C.dueTimeBox:Hide() end
    if C.dueHintFS then C.dueHintFS:Hide() end
    if C.dueBox then C.dueBox:Hide() end
  end

  if showStanding then
    if C.symbolLbl then
      C.symbolLbl:ClearAllPoints()
      C.symbolLbl:SetPoint("TOPLEFT", inset, y)
      C.symbolLbl:Show()
    end
    local iconSz = 28
    local perRow = math.max(1, math.floor((innerW - labelW) / (iconSz + 4)))
    if C.symbolBtns then
      for i = 1, #C.symbolBtns do
        local btn = C.symbolBtns[i]
        if btn then
          local col = (i - 1) % perRow
          local rowIdx = math.floor((i - 1) / perRow)
          btn:SetSize(iconSz, iconSz)
          btn:ClearAllPoints()
          btn:SetPoint("TOPLEFT", inset + labelW + col * (iconSz + 4), y + 2 - rowIdx * (iconSz + 4))
          btn:Show()
        end
      end
      MarkStandingSymbols()
    end
    if C.symbolNameFS then
      C.symbolNameFS:ClearAllPoints()
      local rows = math.ceil((#(C.symbolBtns or {}) ) / perRow)
      C.symbolNameFS:SetPoint("TOPLEFT", inset + labelW, y + 2 - rows * (iconSz + 4) - 2)
      C.symbolNameFS:Show()
    end
    local rows = math.ceil((#(C.symbolBtns or {}) ) / math.max(1, perRow))
    y = y - rows * (28 + 4) - 18
  else
    if C.symbolLbl then C.symbolLbl:Hide() end
    if C.symbolNameFS then C.symbolNameFS:Hide() end
    if C.symbolBtns then
      for i = 1, #C.symbolBtns do
        if C.symbolBtns[i] then C.symbolBtns[i]:Hide() end
      end
    end
  end

  local qtyBlock = (LY.CREATE_QTY_BTN_W or 22) + 2 + qtyW + 2 + (LY.CREATE_QTY_BTN_W or 22)
  local qtyColX = iconW + elem + math.max(80, innerW - iconW - elem - qtyBlock - elem - remW - 4) + elem
  if showItems then
    if C.itemsHdr then
      C.itemsHdr:ClearAllPoints()
      C.itemsHdr:SetPoint("TOPLEFT", inset, y)
      C.itemsHdr:Show()
    end
    if C.itemsCountFS then
      C.itemsCountFS:ClearAllPoints()
      C.itemsCountFS:SetPoint("LEFT", C.itemsHdr, "RIGHT", 8, 0)
      C.itemsCountFS:SetText(string.format("%d/%d", C.lineCount or 1, MAX_ITEM_ROWS))
      C.itemsCountFS:Show()
    end
    if C.qtyHdr then
      C.qtyHdr:ClearAllPoints()
      C.qtyHdr:SetPoint("TOPLEFT", inset + qtyColX, y)
      C.qtyHdr:Show()
    end
    y = y - 18

    local deliveryH = LY.CREATE_DELIVERY_H or 28
    local bottomReserve = footerH + deliveryH + btnH + gap + inset + 8
    local avail = math.max(ITEM_ROW_H, frameH + y - bottomReserve)
    local fit = math.max(1, math.floor(avail / ITEM_ROW_H))
    local target = LY.CREATE_TARGET_ROWS or 4
    if preset == "raid" then target = math.max(2, target - 1) end
    local viewRows = math.min(C.lineCount, math.max(1, math.min(fit, math.max(target, C.lineCount))))
    if fit < C.lineCount then
      viewRows = fit
    else
      viewRows = math.min(C.lineCount, math.max(math.min(target, fit), 1))
      if C.lineCount <= fit then viewRows = C.lineCount end
    end
    local scrollH = math.max(ITEM_ROW_H, viewRows * ITEM_ROW_H)
    if C.itemsScroll then
      C.itemsScroll:ClearAllPoints()
      C.itemsScroll:SetPoint("TOPLEFT", inset, y)
      C.itemsScroll:SetSize(innerW + 4, scrollH)
      C.itemsScroll:Show()
    end
    if C.itemsChild then
      C.itemsChild:SetSize(innerW, math.max(scrollH, C.lineCount * ITEM_ROW_H))
    end
    for i = 1, MAX_ITEM_ROWS do
      local row = C.itemRows[i]
      if row then
        if i <= C.lineCount then
          row:Show()
          row:ClearAllPoints()
          row:SetPoint("TOPLEFT", 0, -((i - 1) * ITEM_ROW_H))
          LayoutCreateItemRow(row, innerW)
          if row.removeBtn then
            if C.lineCount > 1 then row.removeBtn:Show() else row.removeBtn:Hide() end
          end
        else
          row:Hide()
        end
      end
    end
    y = y - scrollH - elem
    if C.addItemBtn then
      C.addItemBtn:ClearAllPoints()
      C.addItemBtn:SetPoint("TOPLEFT", inset, y)
      C.addItemBtn:SetSize(160, btnH)
      if C.lineCount < MAX_ITEM_ROWS then
        C.addItemBtn:Show()
        y = y - btnH - elem
      else
        C.addItemBtn:Hide()
        y = y - elem
      end
    end
  else
    if C.itemsHdr then C.itemsHdr:Hide() end
    if C.itemsCountFS then C.itemsCountFS:Hide() end
    if C.qtyHdr then C.qtyHdr:Hide() end
    if C.addItemBtn then C.addItemBtn:Hide() end
    if C.itemsScroll then C.itemsScroll:Hide() end
    for i = 1, MAX_ITEM_ROWS do
      if C.itemRows[i] then C.itemRows[i]:Hide() end
    end
  end

  -- Delivery always on item+raid (above footer).
  if showItems then
    if C.methodLbl then
      C.methodLbl:ClearAllPoints()
      C.methodLbl:SetPoint("BOTTOMLEFT", inset, footerH + 8)
      C.methodLbl:Show()
    end
    local mx = inset + labelW
    local order = { "mail", "guildbank", "manual" }
    local prev
    for i = 1, #order do
      local m = order[i]
      local cb = C.methodRadios and C.methodRadios[m]
      local lbl = C.methodRadioLbls and C.methodRadioLbls[m]
      if cb then
        cb:ClearAllPoints()
        if prev then
          cb:SetPoint("LEFT", prev, "RIGHT", 10, 0)
        else
          cb:SetPoint("BOTTOMLEFT", mx, footerH + 6)
        end
        prev = lbl or cb
      end
      if lbl then
        lbl:ClearAllPoints()
        lbl:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        prev = lbl
      end
    end
    if C.tabLbl then
      C.tabLbl:ClearAllPoints()
      C.tabLbl:SetPoint("LEFT", prev, "RIGHT", 12, 0)
    end
    if C.tabBtn then
      C.tabBtn:ClearAllPoints()
      C.tabBtn:SetPoint("LEFT", C.tabLbl or prev, "RIGHT", 4, 0)
      C.tabBtn:SetSize(140, btnH)
    end
  end

  MarkCreatePresets()
  UpdateMethodButtons()
end

local function UpdateTitleRow()
  F.LayoutCreateForm()
end

local function LayoutItemRows()
  F.LayoutCreateForm()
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
  C.suggestEpoch = (C.suggestEpoch or 0) + 1
end

function F.SaveCreateDraft(preset)
  preset = preset or C.preset or "item"
  C.drafts = C.drafts or {}
  local d = {
    kind = (C.kindOffer and C.kindOffer:GetChecked()) and "offer" or "help",
    title = C.titleBox and C.titleBox:GetText() or "",
    method = C.method or "mail",
    tabIndex = C.tabIndex or 1,
    dueMode = C.dueMode or "none",
    dueDate = C.dueDateBox and C.dueDateBox:GetText() or "",
    dueTime = C.dueTimeBox and C.dueTimeBox:GetText() or "",
    recipeId = C.recipeId,
    enchantTitle = C.enchantTitle,
    profKey = C.profKey,
    lineCount = C.lineCount or 1,
    items = {},
  }
  for i = 1, MAX_ITEM_ROWS do
    local row = C.itemRows[i]
    if row then
      d.items[i] = {
        itemId = row.itemId,
        itemLabel = row.itemLabel,
        text = row.itemBox and row.itemBox:GetText() or "",
        qty = row.qtyBox and row.qtyBox:GetText() or "",
        icon = row.icon and row.icon.GetTexture and row.icon:GetTexture() or nil,
      }
    end
  end
  C.drafts[preset] = d
end

function F.ClearCreateDrafts()
  C.drafts = { item = {}, enchant = {}, raid = {}, standing = {} }
  C.recipeId = nil
  C.enchantTitle = nil
  C.profKey = nil
  C.dueMode = "none"
  C.method = "mail"
  C.tabIndex = 1
end

function F.RestoreCreateDraft(preset)
  preset = preset or C.preset or "item"
  local d = C.drafts and C.drafts[preset]
  if type(d) ~= "table" or not next(d) then
    -- Defaults for empty draft (item rows belong to this preset's draft only).
    if C.kindHelp then C.kindHelp:SetChecked(true) end
    if C.kindOffer then C.kindOffer:SetChecked(false) end
    if C.titleBox then C.titleBox:SetText("") end
    C.method = "mail"
    C.tabIndex = 1
    C.dueMode = "none"
    if C.dueDateBox then C.dueDateBox:SetText("") end
    if C.dueTimeBox then C.dueTimeBox:SetText("") end
    C.recipeId = nil
    C.enchantTitle = nil
    if preset == "enchant" then
      C.profKey = "ench"
    else
      C.profKey = nil
    end
    C.lineCount = 1
    for i = 1, MAX_ITEM_ROWS do ClearItemRow(C.itemRows[i]) end
    return
  end
  if C.kindHelp and C.kindOffer then
    C.kindHelp:SetChecked(d.kind ~= "offer")
    C.kindOffer:SetChecked(d.kind == "offer")
  end
  if C.titleBox then C.titleBox:SetText(d.title or "") end
  C.method = d.method or "mail"
  C.tabIndex = tonumber(d.tabIndex) or 1
  C.dueMode = d.dueMode or "none"
  if C.dueDateBox then C.dueDateBox:SetText(d.dueDate or "") end
  if C.dueTimeBox then C.dueTimeBox:SetText(d.dueTime or "") end
  C.recipeId = d.recipeId
  C.enchantTitle = d.enchantTitle
  C.profKey = d.profKey
  if preset == "enchant" and (not C.profKey or C.profKey == "") then C.profKey = "ench" end
  local n = math.max(1, math.min(MAX_ITEM_ROWS, tonumber(d.lineCount) or 1))
  C.lineCount = n
  for i = 1, MAX_ITEM_ROWS do
    local row = C.itemRows[i]
    local src = d.items and d.items[i]
    if row then
      if src then
        row.itemId = src.itemId
        row.itemLabel = src.itemLabel or ""
        row.suppressText = true
        if row.itemBox then row.itemBox:SetText(src.text or "") end
        row.suppressText = false
        if row.qtyBox then row.qtyBox:SetText(src.qty or "") end
        if row.icon then
          row.icon:SetTexture(src.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        end
      else
        ClearItemRow(row)
      end
    end
  end
end

function F.CreateFormIsDirty()
  -- Any preset draft or current UI differs from defaults.
  local function draftDirty(d)
    if type(d) ~= "table" or not next(d) then return false end
    if d.kind and d.kind ~= "help" then return true end
    if d.method and d.method ~= "mail" then return true end
    if d.dueMode and d.dueMode ~= "none" then return true end
    if d.dueDate and d.dueDate ~= "" then return true end
    if d.dueTime and d.dueTime ~= "" then return true end
    if d.title and tostring(d.title):find("%S") then return true end
    if d.recipeId then return true end
    if d.profKey and d.profKey ~= "" and d.profKey ~= "ench" then return true end
    if type(d.items) == "table" then
      for i = 1, #d.items do
        local it = d.items[i]
        if it and (it.itemId or (it.text and tostring(it.text):find("%S"))
            or (it.qty and tostring(it.qty):find("%S"))) then
          return true
        end
      end
    end
    return false
  end
  F.SaveCreateDraft(C.preset)
  for _, key in ipairs({ "item", "enchant", "raid", "standing" }) do
    if draftDirty(C.drafts and C.drafts[key]) then return true end
  end
  return false
end

local function ApplyCreatePreset(id, opts)
  opts = opts or {}
  if id ~= "item" and id ~= "raid" and id ~= "standing" and id ~= "enchant" then
    id = "item"
  end
  -- No auto-fallback to item when lacking raid rights — tabs are hidden; publish blocked.
  local old = C.preset
  if not opts.skipSave and old and old ~= id then
    F.SaveCreateDraft(old)
  end
  C.preset = id
  C.suggestEpoch = (C.suggestEpoch or 0) + 1
  HideSuggest()
  if not opts.skipRestore then
    F.RestoreCreateDraft(id)
  end
  if id == "enchant" then
    C.profKey = C.profKey or "ench"
  end
  if C.lineCount < 1 then C.lineCount = 1 end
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

local function RefreshSuggest(rowIdx, epoch)
  if epoch ~= nil and epoch ~= C.suggestEpoch then
    return
  end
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
  local boxW = (row.itemBox.GetWidth and row.itemBox:GetWidth()) or 280
  local suggestW = math.max(180, boxW + (LY.CREATE_ICON_W or 28) + 8)
  local rowH = 20
  local maxH = math.min(#hits, WIS.MAX_SUGGESTIONS) * rowH + 4
  if C.frame and C.frame.GetHeight then
    local h = C.frame:GetHeight() or 400
    maxH = math.min(maxH, math.max(40, h - 160))
  end
  C.suggestFrame:SetWidth(suggestW)
  C.suggestFrame:SetHeight(maxH)
  if C.suggestFrame.SetParent then C.suggestFrame:SetParent(C.frame) end
  if C.suggestFrame.SetFrameStrata then C.suggestFrame:SetFrameStrata("DIALOG") end
  if C.frame and C.frame.GetFrameLevel and C.suggestFrame.SetFrameLevel then
    C.suggestFrame:SetFrameLevel((C.frame:GetFrameLevel() or 1) + 20)
  end
  C.suggestFrame:ClearAllPoints()
  -- Open upward when not enough room below the edit box.
  local openUp = false
  if row.itemBox.GetBottom and C.frame.GetBottom then
    local bottom = row.itemBox:GetBottom() or 0
    local frameBottom = C.frame:GetBottom() or 0
    if (bottom - frameBottom) < (maxH + 24) then openUp = true end
  end
  if openUp then
    C.suggestFrame:SetPoint("BOTTOMLEFT", row.itemBox, "TOPLEFT", -2, 2)
  else
    C.suggestFrame:SetPoint("TOPLEFT", row.itemBox, "BOTTOMLEFT", -2, -2)
  end
  C.suggestFrame:Show()
  for i = 1, WIS.MAX_SUGGESTIONS do
    local srow = C.suggestRows[i]
    local hit = hits[i]
    if srow and hit then
      srow:Show()
      srow:SetWidth(suggestW - 10)
      srow.itemId = hit.itemId
      local label = (hit.name and hit.name ~= "") and hit.name or string.format(U.L("WORKSHOP_ITEM_ID"), hit.itemId)
      srow.nameFS:SetWidth(math.max(80, suggestW - 40))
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
  F.ClearCreateDrafts()
  C.suggestEpoch = (C.suggestEpoch or 0) + 1
  if B.listScroll and B.listScroll.GetVerticalScroll then
    scrollY = B.listScroll:GetVerticalScroll() or 0
  end
  C.frame:Show()
  if B.listChrome then B.listChrome:Hide() end
  if B.detailChrome then B.detailChrome:Hide() end
  if UI.SetWorkshopNavVisible then UI.SetWorkshopNavVisible(false) end

  C.profKey = prefill.profKey
  C.recipeId = prefill.recipeId
  C.enchantTitle = nil
  C.method = prefill.deliveryMethod or "mail"
  C.tabIndex = tonumber(prefill.tabIndex) or 1
  if C.tabIndex < 1 then C.tabIndex = 1 end
  C.dueMode = "none"
  if C.dueDateBox then C.dueDateBox:SetText("") end
  if C.dueTimeBox then C.dueTimeBox:SetText("") end
  if prefill.dueAt and tonumber(prefill.dueAt) and tonumber(prefill.dueAt) > 0 then
    C.dueMode = "schedule"
    if WL.FormatLocalDateTimeParts then
      local d, t = WL.FormatLocalDateTimeParts(tonumber(prefill.dueAt))
      if C.dueDateBox and d then C.dueDateBox:SetText(d) end
      if C.dueTimeBox and t then C.dueTimeBox:SetText(t) end
    end
  end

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
    ApplyCreatePreset("standing", { skipSave = true, skipRestore = true })
    if keepProf and keepProf ~= "enchant" and keepProf ~= "ench" then
      C.profKey = keepProf
    else
      C.profKey = nil
    end
    if C.titleBox then C.titleBox:SetText(prefill.title or "") end
    MarkStandingSymbols()
    F.LayoutCreateForm()
  elseif wantEnchant then
    local keepRecipe = prefill.recipeId
    SetLineCount(1)
    ApplyCreatePreset("enchant", { skipSave = true, skipRestore = true })
    if keepRecipe then
      C.recipeId = keepRecipe
      C.enchantTitle = prefill.title or C.enchantTitle
    end
    C.profKey = "ench"
    if C.titleBox then C.titleBox:SetText(prefill.title or "") end
    F.LayoutCreateForm()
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
    ApplyCreatePreset(wantRaid and "raid" or "item", { skipSave = true, skipRestore = true })
    if wantRaid and C.titleBox then C.titleBox:SetText(prefill.title or "") end
    F.LayoutCreateForm()
  end
  F.UpdatePublishEnabled()
end

local function LeaveCreateAfterDiscard()
  HideSuggest()
  F.ClearCreateDrafts()
  if C.frame then C.frame:Hide() end
  local wasPrefill = createFromPrefill
  createFromPrefill = false
  if wasPrefill and UI.RestoreWorkshopReturnCtx then
    if UI.SetWorkshopNavVisible then UI.SetWorkshopNavVisible(true) end
    UI:RestoreWorkshopReturnCtx()
    return
  end
  ShowList()
end

local function RequestLeaveCreate()
  HideSuggest()
  if F.CreateFormIsDirty and F.CreateFormIsDirty() then
    if StaticPopupDialogs and StaticPopup_Show then
      StaticPopupDialogs["ANGRYMURLOCS_WORKSHOP_DISCARD"] = {
        text = U.L("WORKSHOP_DISCARD_TITLE") .. "\n\n" .. U.L("WORKSHOP_DISCARD_TEXT"),
        button1 = U.L("WORKSHOP_DISCARD_KEEP"),
        button2 = U.L("WORKSHOP_DISCARD_CONFIRM"),
        OnAccept = function() end,
        OnCancel = function()
          LeaveCreateAfterDiscard()
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
      }
      StaticPopup_Show("ANGRYMURLOCS_WORKSHOP_DISCARD")
      return
    end
  end
  LeaveCreateAfterDiscard()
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

-- Create-form widgets: one upvalue (deps) to stay under Lua 5.1 limit in AttachWorkshopBoard.
do
  local deps
  function F.BindCreateFormDeps(d)
    deps = d
  end
  function F.AttachCreateForm(parent, x)
    local C = deps.C
    local F = deps.F
    local T = deps.T
    local U = deps.U
    local WL = deps.WL
    local WIS = deps.WIS
    local Sync = deps.Sync
    local UI = deps.UI
    local LY = deps.LY
    local MAX_ITEM_ROWS = deps.MAX_ITEM_ROWS
    local ITEM_ROW_H = deps.ITEM_ROW_H
    local STANDING_SYMBOL_KEYS = deps.STANDING_SYMBOL_KEYS
    local HideSuggest = deps.HideSuggest
    local ApplyCreatePreset = deps.ApplyCreatePreset
    local ClearItemRow = deps.ClearItemRow
    local SetLineCount = deps.SetLineCount
    local UpdateMethodButtons = deps.UpdateMethodButtons
    local RefreshSuggest = deps.RefreshSuggest
    local ApplyItemSelection = deps.ApplyItemSelection
    local SelectSuggestIndex = deps.SelectSuggestIndex
    local OpenEnchantPicker = deps.OpenEnchantPicker
    local MarkStandingSymbols = deps.MarkStandingSymbols
    local StandingSymbolIcon = deps.StandingSymbolIcon
    local StandingSymbolLabel = deps.StandingSymbolLabel
    local PaintRowBg = deps.PaintRowBg
    local NumBankTabs = deps.NumBankTabs
    local BankTabName = deps.BankTabName
    local ValidateFormItems = deps.ValidateFormItems
    local AutoTitleFromItems = deps.AutoTitleFromItems
    local InferProfKeyFromItems = deps.InferProfKeyFromItems
    local RequestLeaveCreate = deps.RequestLeaveCreate
    local ShowDetail = deps.ShowDetail
    local createFromPrefillRef = deps.createFromPrefillRef
    -- Create form: header cancel + presets + body + footer publish
    C.frame = CreateFrame("Frame", nil, parent)
    C.frame:SetAllPoints()
    C.frame:Hide()
    C.frame:HookScript("OnSizeChanged", function()
      if C.frame and C.frame:IsShown() then
        F.LayoutCreateForm()
      end
    end)

    C.titleFS = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    C.titleFS:SetPoint("TOPLEFT", x, -4)
    C.titleFS:SetText(U.L("WORKSHOP_CREATE_TITLE"))
    if T and T.SetTextColor then T.SetTextColor(C.titleFS, T.GOLD) end

    C.cancel = CreateFrame("Button", nil, C.frame, "UIPanelButtonTemplate")
    C.cancel:SetSize(100, 22)
    C.cancel:SetPoint("TOPRIGHT", -x, -4)
    C.cancel:SetText(U.L("WORKSHOP_BACK"))

    C.footer = CreateFrame("Frame", nil, C.frame)
    C.footer:SetHeight(LY.CREATE_FOOTER_H or 36)
    C.footerDiv = C.frame:CreateTexture(nil, "ARTWORK")
    PaintRowBg(C.footerDiv, 0.35, 0.35, 0.32, 0.8)
    C.summaryFS = C.frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    C.summaryFS:SetJustifyH("LEFT")
    C.submit = CreateFrame("Button", nil, C.frame, "UIPanelButtonTemplate")
    C.submit:SetSize(130, 22)
    C.submit:SetText(U.L("WORKSHOP_PUBLISH_ITEM"))
    if T and T.StylePrimaryButton then T.StylePrimaryButton(C.submit) end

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
        btn:SetPoint("TOPLEFT", x, -32)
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
    C.titleLbl:SetText(U.L("WORKSHOP_FIELD_TITLE"))
    C.titleBox = CreateFrame("EditBox", nil, C.frame, "InputBoxTemplate")
    C.titleBox:SetSize(420, 20)
    C.titleBox:SetAutoFocus(false)
    C.titleBox:SetScript("OnTextChanged", function(self)
      if C.preset == "enchant" and C.recipeId then
        local cur = self:GetText() or ""
        if C.enchantTitle and cur ~= C.enchantTitle then
          C.recipeId = nil
          C.enchantTitle = nil
        end
      end
      F.UpdatePublishEnabled()
    end)
    C.enchantPickBtn = CreateFrame("Button", nil, C.frame, "UIPanelButtonTemplate")
    C.enchantPickBtn:SetSize(100, 20)
    C.enchantPickBtn:SetText(U.L("WORKSHOP_ENCHANT_PICK"))
    C.enchantPickBtn:SetScript("OnClick", function()
      OpenEnchantPicker()
    end)
    if T and T.StyleButton then T.StyleButton(C.enchantPickBtn) end
    C.enchantPickBtn:Hide()

    C.dueLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    C.dueLbl:SetText(U.L("WORKSHOP_FIELD_DUE"))
    C.dueLbl:Hide()
    C.dueBox = CreateFrame("EditBox", nil, C.frame, "InputBoxTemplate")
    C.dueBox:Hide()
    C.dueNone = CreateFrame("CheckButton", nil, C.frame, "UICheckButtonTemplate")
    C.dueNoneLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    C.dueNoneLbl:SetText(U.L("WORKSHOP_DUE_NONE"))
    C.dueSched = CreateFrame("CheckButton", nil, C.frame, "UICheckButtonTemplate")
    C.dueSchedLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    C.dueSchedLbl:SetText(U.L("WORKSHOP_DUE_SCHEDULE"))
    C.dueDateBox = CreateFrame("EditBox", nil, C.frame, "InputBoxTemplate")
    C.dueDateBox:SetSize(100, 20)
    C.dueDateBox:SetAutoFocus(false)
    C.dueDateBox:SetScript("OnTextChanged", function() F.UpdatePublishEnabled() end)
    C.dueTimeBox = CreateFrame("EditBox", nil, C.frame, "InputBoxTemplate")
    C.dueTimeBox:SetSize(60, 20)
    C.dueTimeBox:SetAutoFocus(false)
    C.dueTimeBox:SetScript("OnTextChanged", function() F.UpdatePublishEnabled() end)
    C.dueHintFS = C.frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    C.dueHintFS:SetText(U.L("WORKSHOP_DUE_TZ_HINT"))
    C.dueNone:SetScript("OnClick", function(self)
      C.dueMode = "none"
      C.dueSched:SetChecked(false)
      self:SetChecked(true)
      F.LayoutCreateForm()
    end)
    C.dueSched:SetScript("OnClick", function(self)
      C.dueMode = "schedule"
      C.dueNone:SetChecked(false)
      self:SetChecked(true)
      F.LayoutCreateForm()
    end)

    C.kindLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    C.kindLbl:SetText(U.L("WORKSHOP_FIELD_KIND"))
    C.kindLbl:Hide()
    C.kindHelp = CreateFrame("CheckButton", nil, C.frame, "UICheckButtonTemplate")
    C.kindHelp:SetChecked(true)
    C.kindHelpLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    C.kindHelpLbl:SetText(U.L("WORKSHOP_KIND_HELP"))
    C.kindHelpLbl:EnableMouse(true)
    C.kindOffer = CreateFrame("CheckButton", nil, C.frame, "UICheckButtonTemplate")
    C.kindOfferLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    C.kindOfferLbl:SetText(U.L("WORKSHOP_KIND_OFFER"))
    C.kindOfferLbl:EnableMouse(true)
    local function SetKindHelp()
      C.kindHelp:SetChecked(true)
      C.kindOffer:SetChecked(false)
      F.UpdatePublishEnabled()
    end
    local function SetKindOffer()
      C.kindOffer:SetChecked(true)
      C.kindHelp:SetChecked(false)
      F.UpdatePublishEnabled()
    end
    C.kindHelp:SetScript("OnClick", function(self)
      if self:GetChecked() then SetKindHelp() else SetKindOffer() end
    end)
    C.kindOffer:SetScript("OnClick", function(self)
      if self:GetChecked() then SetKindOffer() else SetKindHelp() end
    end)
    C.kindHelpLbl:SetScript("OnMouseUp", function() SetKindHelp() end)
    C.kindOfferLbl:SetScript("OnMouseUp", function() SetKindOffer() end)

    C.raidCb = CreateFrame("CheckButton", nil, C.frame, "UICheckButtonTemplate")
    C.raidLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    C.raidLbl:SetText(U.L("WORKSHOP_RAID_ENTRY"))
    C.raidCb:Hide()
    C.raidLbl:Hide()

    C.symbolLbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    C.symbolLbl:SetText(U.L("WORKSHOP_STANDING_SYMBOL"))
    C.symbolLbl:Hide()
    C.symbolNameFS = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    C.symbolNameFS:Hide()
    C.symbolBtns = {}
    for i = 1, #STANDING_SYMBOL_KEYS do
      local key = STANDING_SYMBOL_KEYS[i]
      local btn = CreateFrame("Button", nil, C.frame)
      btn:SetSize(28, 28)
      btn.profKey = key
      btn.icon = btn:CreateTexture(nil, "ARTWORK")
      btn.icon:SetAllPoints()
      btn.icon:SetTexture(StandingSymbolIcon(key))
      btn.border = btn:CreateTexture(nil, "OVERLAY")
      btn.border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
      btn.border:SetBlendMode("ADD")
      btn.border:SetPoint("CENTER")
      btn.border:SetSize(40, 40)
      btn:SetScript("OnClick", function(self)
        local k = self.profKey
        C.profKey = (k and k ~= "") and k or nil
        MarkStandingSymbols()
        F.UpdatePublishEnabled()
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
    C.itemsCountFS = C.frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    C.qtyHdr = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    C.qtyHdr:SetText(U.L("WORKSHOP_FIELD_QTY"))

    C.itemsScroll = CreateFrame("ScrollFrame", nil, C.frame, "UIPanelScrollFrameTemplate")
    C.itemsScroll:Hide()
    C.itemsChild = CreateFrame("Frame", nil, C.itemsScroll)
    C.itemsChild:SetSize(400, ITEM_ROW_H)
    C.itemsScroll:SetScrollChild(C.itemsChild)
    C.itemsScroll:HookScript("OnVerticalScroll", function()
      HideSuggest()
    end)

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

    local function NudgeQty(row, delta)
      if not row or not row.qtyBox then return end
      local cur = WL.ParseCreateQty and WL.ParseCreateQty(row.qtyBox:GetText()) or tonumber(row.qtyBox:GetText())
      if not cur then cur = 1 end
      local nextQ = cur + delta
      if nextQ < 1 then nextQ = 1 end
      local maxP = WL.MAX_PLEDGE or 1000000
      if nextQ > maxP then nextQ = maxP end
      row.qtyBox:SetText(tostring(nextQ))
      UpdateMethodButtons()
    end

    local function QtyDelta()
      if IsShiftKeyDown and IsShiftKeyDown() then return 10 end
      return 1
    end

    for i = 1, MAX_ITEM_ROWS do
      local row = CreateFrame("Frame", nil, C.itemsChild)
      row:SetSize(400, ITEM_ROW_H)
      row.icon = row:CreateTexture(nil, "ARTWORK")
      row.icon:SetSize(LY.CREATE_ICON_W or 28, LY.CREATE_ICON_W or 28)
      row.icon:SetPoint("LEFT", 0, 0)
      row.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
      row.iconBtn = CreateFrame("Button", nil, row)
      row.iconBtn:SetAllPoints(row.icon)
      row.iconBtn:SetScript("OnEnter", function()
        if not row.itemId or not GameTooltip then return end
        GameTooltip:SetOwner(row.iconBtn, "ANCHOR_RIGHT")
        if GameTooltip.SetItemByID then
          local ok = pcall(GameTooltip.SetItemByID, GameTooltip, row.itemId)
          if ok then GameTooltip:Show() return end
        end
        GameTooltip:SetText(row.itemLabel or tostring(row.itemId))
        GameTooltip:Show()
      end)
      row.iconBtn:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
      end)
      row.itemBox = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
      row.itemBox:SetSize(280, 20)
      row.itemBox:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
      row.itemBox:SetAutoFocus(false)
      row.qtyMinus = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
      row.qtyMinus:SetSize(LY.CREATE_QTY_BTN_W or 22, 20)
      row.qtyMinus:SetText("-")
      row.qtyBox = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
      row.qtyBox:SetSize(LY.CREATE_QTY_W or 44, 20)
      row.qtyBox:SetAutoFocus(false)
      row.qtyBox:SetNumeric(true)
      row.qtyBox:SetScript("OnTextChanged", function() UpdateMethodButtons() end)
      row.qtyPlus = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
      row.qtyPlus:SetSize(LY.CREATE_QTY_BTN_W or 22, 20)
      row.qtyPlus:SetText("+")
      row.removeBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
      row.removeBtn:SetSize(LY.CREATE_REMOVE_W or 22, 20)
      row.removeBtn:SetText("x")
      local idx = i
      row.qtyMinus:SetScript("OnClick", function() NudgeQty(row, -QtyDelta()) end)
      row.qtyPlus:SetScript("OnClick", function() NudgeQty(row, QtyDelta()) end)
      local function WheelQty(_, delta)
        if delta > 0 then NudgeQty(row, QtyDelta()) else NudgeQty(row, -QtyDelta()) end
      end
      row.qtyBox:SetScript("OnMouseWheel", WheelQty)
      row.qtyMinus:SetScript("OnMouseWheel", WheelQty)
      row.qtyPlus:SetScript("OnMouseWheel", WheelQty)
      row.removeBtn:SetScript("OnClick", function()
        C.suggestEpoch = (C.suggestEpoch or 0) + 1
        HideSuggest()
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
        local ep = C.suggestEpoch
        if row.itemId then
          HideSuggest()
        else
          RefreshSuggest(idx, ep)
        end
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
          RefreshSuggest(idx, C.suggestEpoch)
        elseif key == "DOWN" then
          C.suggestHi = (C.suggestHi or 0) + 1
          if C.suggestHi > #C.suggest then C.suggestHi = 1 end
          RefreshSuggest(idx, C.suggestEpoch)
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
    C.methodRadios = {}
    C.methodRadioLbls = {}
    local methodDefs = {
      { "mail", "WORKSHOP_METHOD_MAIL" },
      { "guildbank", "WORKSHOP_METHOD_GBANK" },
      { "manual", "WORKSHOP_METHOD_MANUAL" },
    }
    for i = 1, #methodDefs do
      local mid, key = methodDefs[i][1], methodDefs[i][2]
      local cb = CreateFrame("CheckButton", nil, C.frame, "UICheckButtonTemplate")
      local lbl = C.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      lbl:SetText(U.L(key))
      lbl:EnableMouse(true)
      local function Pick()
        C.method = mid
        UpdateMethodButtons()
      end
      cb:SetScript("OnClick", function() Pick() end)
      lbl:SetScript("OnMouseUp", function() Pick() end)
      C.methodRadios[mid] = cb
      C.methodRadioLbls[mid] = lbl
    end
    -- Keep legacy methodBtn nil so old layout paths no-op.
    C.methodBtn = nil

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

    C.submit:SetScript("OnClick", function()
      HideSuggest()
      local preset = C.preset or "item"
      if (preset == "raid" or preset == "standing") and not CanShowRaidControls() then
        if UI.Print then UI:Print(U.L("WORKSHOP_CREATE_NEED_OFFICER")) end
        F.UpdatePublishEnabled()
        return
      end
      local kind = "help"
      if preset == "item" and C.kindOffer and C.kindOffer:GetChecked() then
        kind = "offer"
      end
      local noItems = (preset == "standing" or preset == "enchant")
      local items, ierr
      if noItems then
        items = {}
      else
        items, ierr = ValidateFormItems()
        if not items then
          if UI.Print then
            if ierr == "qty_overflow" then
              UI:Print(U.L("WORKSHOP_CREATE_HINT_QTY_OVERFLOW"))
            else
              UI:Print(U.L("WORKSHOP_PRESET_NEED_ITEMS"))
            end
          end
          return
        end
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
      local dueRaw = nil
      if preset == "enchant" and C.dueMode == "schedule" then
        local d = C.dueDateBox and C.dueDateBox:GetText() or ""
        local t = C.dueTimeBox and C.dueTimeBox:GetText() or ""
        dueRaw = WL.ParseLocalDateTime and select(1, WL.ParseLocalDateTime(d, t)) or nil
        if not dueRaw then
          if UI.Print then UI:Print(U.L("WORKSHOP_CREATE_HINT_DUE")) end
          return
        end
      end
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
        if err == "qty_overflow" and UI.Print then
          UI:Print(U.L("WORKSHOP_CREATE_HINT_QTY_OVERFLOW"))
        elseif err and UI.Print then
          UI:Print(tostring(err))
        end
        return
      end
      if fields.items and #fields.items > 0 and not fields.deliveryMethod then
        return
      end
      if Sync then
        local e, perr = Sync:Publish(fields)
        if e then
          F.ClearCreateDrafts()
          C.profKey, C.recipeId, C.enchantTitle = nil, nil, nil
          createFromPrefillRef(false)
          C.frame:Hide()
          if perr == "not_sent" and UI.Print then
            UI:Print(U.L("WORKSHOP_NOT_SENT"))
          end
          ShowDetail(e.id)
        elseif perr == "full" then
          if UI.Print then UI:Print(U.L("WORKSHOP_BOARD_FULL")) end
        elseif perr and UI.Print then
          UI:Print(tostring(perr))
        end
      end
    end)
    C.cancel:SetScript("OnClick", function()
      RequestLeaveCreate()
    end)
    C.lineCount = 1
    ApplyCreatePreset("item", { skipSave = true, skipRestore = true })

  end
end

F.BindCreateFormDeps({
  C = C, F = F, T = T, U = U, WL = WL, WIS = WIS, Sync = Sync, UI = UI, LY = LY,
  MAX_ITEM_ROWS = MAX_ITEM_ROWS, ITEM_ROW_H = ITEM_ROW_H,
  STANDING_SYMBOL_KEYS = STANDING_SYMBOL_KEYS,
  HideSuggest = HideSuggest,
  ApplyCreatePreset = ApplyCreatePreset,
  ClearItemRow = ClearItemRow,
  SetLineCount = SetLineCount,
  UpdateMethodButtons = UpdateMethodButtons,
  RefreshSuggest = RefreshSuggest,
  ApplyItemSelection = ApplyItemSelection,
  SelectSuggestIndex = SelectSuggestIndex,
  OpenEnchantPicker = OpenEnchantPicker,
  MarkStandingSymbols = MarkStandingSymbols,
  StandingSymbolIcon = StandingSymbolIcon,
  StandingSymbolLabel = StandingSymbolLabel,
  PaintRowBg = PaintRowBg,
  NumBankTabs = NumBankTabs,
  BankTabName = BankTabName,
  ValidateFormItems = ValidateFormItems,
  AutoTitleFromItems = AutoTitleFromItems,
  InferProfKeyFromItems = InferProfKeyFromItems,
  RequestLeaveCreate = RequestLeaveCreate,
  ClearCreateDrafts = function() F.ClearCreateDrafts() end,
  ShowDetail = ShowDetail,
  createFromPrefillRef = function(v)
    if v ~= nil then createFromPrefill = v end
    return createFromPrefill
  end,
})

function UI.AttachWorkshopBoard(parent)
  if B.host then return B.host end
  B.host = parent

  B.listChrome = CreateFrame("Frame", nil, parent)
  B.listChrome:SetAllPoints()
  B.detailChrome = CreateFrame("Frame", nil, parent)
  B.detailChrome:SetAllPoints()
  B.detailChrome:Hide()

  local x = T and T.INSET or 8
  local btnH = (T and T.BTN_H) or 22

  B.listTitle = B.listChrome:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  B.listTitle:SetPoint("TOPLEFT", x, -4)
  B.listTitle:SetJustifyH("LEFT")
  B.listTitle:SetText(U.L("WORKSHOP_NAV_MATCHING"))
  if T and T.SetTextColor then T.SetTextColor(B.listTitle, T.GOLD) end

  B.createBtn = CreateFrame("Button", nil, B.listChrome, "UIPanelButtonTemplate")
  B.createBtn:SetSize(150, btnH)
  B.createBtn:SetPoint("TOPRIGHT", -4, -4)
  B.createBtn:SetText(U.L("WORKSHOP_NEW"))
  if T and T.StylePrimaryButton then T.StylePrimaryButton(B.createBtn) end
  B.createBtn:SetScript("OnClick", function()
    createFromPrefill = false
    EnsureOptInThen(OpenCreate)
  end)

  B.listScroll = CreateFrame("ScrollFrame", nil, B.listChrome, "UIPanelScrollFrameTemplate")
  B.listScroll:SetPoint("TOPLEFT", x, -28)
  B.listScroll:SetPoint("BOTTOMRIGHT", -((T and T.SCROLLBAR_W) or 24), 4)
  B.listChild = CreateFrame("Frame", nil, B.listScroll)
  B.listChild:SetSize(LY.LIST_W, LY.NUM_ROWS * LY.ROW_H)
  B.listScroll:SetScrollChild(B.listChild)
  B.listScroll:SetScript("OnVerticalScroll", function(self, offset)
    scrollY = offset or 0
    PaintBoardVisible()
  end)
  B.listScroll:HookScript("OnSizeChanged", function()
    if B.listChrome and B.listChrome:IsShown() then
      PaintBoardVisible()
    end
  end)

  for i = 1, LY.NUM_ROWS do
    EnsureBoardRow(i)
  end

  B.emptyText = B.listChrome:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  B.emptyText:SetPoint("CENTER", B.listScroll, "CENTER", 0, 10)
  B.emptyText:SetText(U.L("WORKSHOP_EMPTY"))
  B.emptyText:Hide()

  B.emptyAllBtn = CreateFrame("Button", nil, B.listChrome, "UIPanelButtonTemplate")
  B.emptyAllBtn:SetSize(140, btnH)
  B.emptyAllBtn:SetPoint("TOP", B.emptyText, "BOTTOM", 0, -8)
  B.emptyAllBtn:SetText(U.L("WORKSHOP_NAV_ALL_OPEN"))
  B.emptyAllBtn:Hide()
  B.emptyAllBtn:SetScript("OnClick", function()
    if UI.ShowWorkshopNav then
      UI:ShowWorkshopNav("all_open")
    else
      SetFilter("all", { resetScroll = true })
    end
  end)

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

  F.AttachCreateForm(parent, x)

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
      ScheduleWorkshopPaint()
    end)
    GR:BindMessage(UI, "GUILD_UPDATE", function()
      if F.ClearCreateDrafts then F.ClearCreateDrafts() end
      if C.frame and C.frame:IsShown() then
        HideSuggest()
        C.frame:Hide()
        createFromPrefill = false
        ShowList()
      end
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
    if UI.CaptureWorkshopReturnCtx then
      UI:CaptureWorkshopReturnCtx("search")
    end
    createFromPrefill = true
    if UI.ShowTab then UI:ShowTab("prof") end
    if UI.ShowWorkshopNav then
      UI:ShowWorkshopNav("matching", { keepScroll = true })
    elseif UI.ShowProfSubTab then
      UI:ShowProfSubTab("board")
    end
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
