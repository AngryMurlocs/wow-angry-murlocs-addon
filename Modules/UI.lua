local GR = AngryMurlocs
local U = GR.Util
local T = GR.Theme

local UI = GR:NewModule("UI")

local frame
local generalPanel
local profPanel
local wantedPanel
local optPanel
local adminPanel
local adminEvents
local combatEvents

local function IsInCombat()
  if InCombatLockdown then
    return InCombatLockdown() and true or false
  end
  return UnitAffectingCombat and UnitAffectingCombat("player") and true or false
end
local scrollChild
local filterBox
local emptyText
local emptyResetBtn
local profPageText
local profSortBtn
local profPrevBtn
local profNextBtn
local profKeyFilter = ""
local profMinSkill = nil
local profActiveOnly = false
local profKeyBtn
local profMinBox
local profActiveCb
local profMenu
local whisperMenu
local tabBtns = {}
local activeTab
local rows = {}
local ROW_H = 28
local NUM_ROWS = 40
local PROF_ONLINE_SEC = 600
local profPage = 1
local profSortBy = "online" -- online | name
local profMemberChrome = {} -- members chrome hidden while catalog / other sub-tab
local profSearchChrome = {}
local profSubTab = "members" -- board | members | search
local membersHost
local searchHost
-- boardHost + left nav live here to stay under BuildProfPanel's 60-upvalue limit
local workshopChrome = {
  boardHost = nil,
  nav = nil,
  body = nil,
  navBtns = {},
  activeNav = "matching", -- matching|all_open|mine|archive|members|search
  titleFS = nil,
}
local workshopReturnCtx = nil -- prefill / catalog return: filter, search, scroll
local searchFilterBox
local searchProfKey = ""
local searchRows = {}
local searchPage = 1
local searchPageText
local searchPrevBtn
local searchNextBtn
local searchEmptyText
local searchRecipeStatusFS
local searchBackBtn
local searchNameHdr
local searchProfHdr
local searchCraftHdr
local SEARCH_NUM_ROWS = 12
local SEARCH_ROW_H = 26
-- Bundled to stay under Lua 5.1's 60-upvalue limit in BuildProfTab.
local searchCat = {
  expandedByProf = {}, -- [profKey] = { [categoryKey]=true }
  scrollY = 0,
  visibleRows = nil,
  recipeCount = 0,
  categoryCount = 0,
}
local profNavSnap = nil
local PROF_ICON = 18
local PROF_SLOT_W = 92
local PROF_SEC_MAX = 3

local activity = {}
local ACTIVITY_MAX = 20
local FEED_ROWS = 20
local FEED_LINE_H = 18

local syncButtons = {}

local gen = {}
-- Wanted summary cache for General tab (scope-bound; invalidated on data/guild change).
local genWantedCache = nil
local genPosRefreshPending = false
local GEN_POS_DEBOUNCE = 0.05
UI._generalPaintCount = 0

-- Name column only; profession icons are built per row.
local COLS = {
  { key = "COL_NAME", x = 4, w = 150 },
}

local TAB_TITLES = {
  general = "TAB_GENERAL",
  prof = "TAB_PROF",
  wanted = "TAB_WANTED",
  opt = "TAB_OPT",
  admin = "TAB_ADMIN",
}

local GUILD_JOB_ROWS_MAX = 2
local FOR_YOU_ROWS_MAX = 2
local FOR_YOU_ROW_H = 44
local overviewShowAllMode = nil -- nil | "forYou" | "guildJobs"

-- Hide Admin while the panel is only a placeholder. Keep officer gate for later.
local ADMIN_TAB_ENABLED = false

local function CanShowAdminTab()
  return ADMIN_TAB_ENABLED and U.IsGuildOfficer and U.IsGuildOfficer()
end

local function ApplyAdminTabButton()
  local btn = tabBtns.admin
  if not btn then return end
  if CanShowAdminTab() then
    btn:Show()
  else
    btn:Hide()
  end
end

local function MainPointGet()
  GR.db.frames = GR.db.frames or {}
  GR.db.frames.main = GR.db.frames.main or {}
  if GR.db.frames.main.point then
    return GR.db.frames.main.point
  end
  local old = GR.db.frames.professions and GR.db.frames.professions.point
  if old then
    GR.db.frames.main.point = old
    return old
  end
end

local function MainPointSet(pt)
  GR.db.frames = GR.db.frames or {}
  GR.db.frames.main = GR.db.frames.main or {}
  GR.db.frames.main.point = pt
end

local function MakeContentPanel(parent)
  local p = CreateFrame("Frame", nil, parent)
  local top = (T and T.CONTENT_TOP) or -64
  local inset = (T and T.INSET) or 8
  p:SetPoint("TOPLEFT", inset, top)
  p:SetPoint("BOTTOMRIGHT", -inset, inset)
  p:Hide()
  return p
end

local function UpdateTabButtons()
  ApplyAdminTabButton()
  for id, btn in pairs(tabBtns) do
    T.StyleTabButton(btn, id == activeTab)
  end
end

local function CountPins()
  local n = 0
  local pos = GR:GetModule("Positions")
  local cache = pos and pos.GetCache and pos:GetCache() or {}
  for _ in pairs(cache) do
    n = n + 1
  end
  return n
end

local function OnOffLabel(on)
  return on and U.L("GENERAL_ON") or U.L("GENERAL_OFF")
end

local function WantedModule()
  return GR:GetModule("Wanted")
end

local function FormatRelAge(ts)
  local wanted = WantedModule()
  if wanted and wanted.FormatAge then
    return wanted.FormatAge(ts)
  end
  if not ts or ts <= 0 then return "-" end
  local age = U.WallTime() - ts
  if age < 0 then age = 0 end
  if age < 60 then return string.format(U.L("AGO"), math.floor(age)) end
  if age < 3600 then return string.format(U.L("AGO_MIN"), math.floor(age / 60)) end
  return string.format(U.L("AGO_HR"), math.floor(age / 3600))
end

local function ShortSyncStatus()
  local wanted = WantedModule()
  local busy = wanted and wanted.IsSyncBusy and wanted:IsSyncBusy()
  local text
  if busy then
    text = U.L("GENERAL_SYNC_SHORT_BUSY")
  else
    local full = wanted and wanted.SyncStatusText and wanted:SyncStatusText() or ""
    local lower = string.lower(full)
    if full == "" or lower:find("not run", 1, true) or lower:find("noch nicht", 1, true) then
      text = U.L("GENERAL_SYNC_SHORT_IDLE")
    elseif lower:find("noreply", 1, true) or lower:find("kein antwort", 1, true) or lower:find("no responding", 1, true) then
      text = U.L("GENERAL_SYNC_SHORT_NOREPLY")
    elseif lower:find("not in a guild", 1, true) or lower:find("nicht in einer gilde", 1, true) then
      text = U.L("GENERAL_SYNC_SHORT_NOGUILD")
    elseif lower:find("failed", 1, true) or lower:find("fehlgeschlagen", 1, true) or lower:find("could not", 1, true) then
      text = U.L("GENERAL_SYNC_SHORT_FAILED")
    elseif lower:find("partial", 1, true) or lower:find("teil", 1, true) then
      text = U.L("GENERAL_SYNC_SHORT_PARTIAL")
    elseif lower:find("incomplete", 1, true) or lower:find("unvollständig", 1, true) then
      text = U.L("GENERAL_SYNC_SHORT_INCOMPLETE")
    elseif lower:find("complete", 1, true) or lower:find("vollständig", 1, true) then
      text = U.L("GENERAL_SYNC_SHORT_DONE")
    else
      text = full
    end
  end
  local lastOk = nil
  if wanted and wanted.GetLastSyncOkAt then
    lastOk = wanted:GetLastSyncOkAt()
  end
  -- Prefer parsing from SyncStatusText append when helper missing.
  if (not lastOk or lastOk <= 0) and wanted and wanted.SyncStatusText then
    -- SyncStore lastOkAt exposed via FormatAge in status; skip if unknown.
  end
  return text, lastOk
end

function UI:RegisterSyncButton(btn)
  syncButtons[#syncButtons + 1] = btn
  UI:UpdateSyncButtons()
end

function UI:UpdateSyncButtons()
  local wanted = WantedModule()
  local busy = wanted and wanted.IsSyncBusy and wanted:IsSyncBusy()
  for i = 1, #syncButtons do
    local btn = syncButtons[i]
    if busy then
      btn:Disable()
      if btn._amIsGeneralSync then
        btn:SetText(U.L("GENERAL_SYNC_RUNNING"))
      end
    else
      btn:Enable()
      if btn._amIsGeneralSync then
        btn:SetText(U.L("GENERAL_SYNC"))
      elseif btn.GetText and (btn:GetText() == U.L("GENERAL_SYNC_RUNNING")) then
        btn:SetText(U.L("GENERAL_SYNC"))
      end
    end
  end
end

function UI:RunGuildDataSync()
  local wanted = WantedModule()
  if wanted and wanted.IsSyncBusy and wanted:IsSyncBusy() then return end
  local prof = GR:GetModule("Professions")
  if prof then
    if prof.ClearEmptyRemoteStubs then prof:ClearEmptyRemoteStubs() end
    prof:RequestAll()
    prof:Broadcast(false)
  end
  -- Recipes: on-demand via catalog open / recipe-search refresh (no Wanted-tied blast).
  if wanted and wanted.RequestSync then wanted:RequestSync("full") end
  UI:UpdateSyncButtons()
end

-- Recipe-search catalogue refresh (separate from Wanted sync status).
function UI:RunRecipeDataRefresh()
  local R = GR:GetModule("ProfRecipes")
  if not R or not R.RequestRecipeDataRefresh then return end
  local ok, why = R:RequestRecipeDataRefresh(searchProfKey ~= "" and searchProfKey or nil, false)
  if searchRecipeStatusFS then
    if why == "sent" or why == "requesting" then
      searchRecipeStatusFS:SetText(U.L("PROF_RECIPE_DATA_STATUS_LOADING"))
    elseif why == "cooldown" or why == "busy" then
      searchRecipeStatusFS:SetText(U.L("PROF_RECIPE_DATA_STATUS_CD"))
    elseif why == "no_guild" then
      searchRecipeStatusFS:SetText(U.L("PROF_RECIPE_REFRESH_NO_GUILD"))
    elseif not ok then
      searchRecipeStatusFS:SetText(string.format(U.L("PROF_RECIPE_REFRESH_FAIL"), tostring(why or "?")))
    end
  end
  if ok then
    UI:RefreshSearchList()
  end
  return ok, why
end

function UI:UpdateRecipeDataRefreshStatus(status, members, catalogs)
  if not searchRecipeStatusFS then return end
  if status == "requesting" or status == "busy" then
    searchRecipeStatusFS:SetText(U.L("PROF_RECIPE_DATA_STATUS_LOADING"))
  elseif status == "done" then
    members = tonumber(members) or 0
    catalogs = tonumber(catalogs) or 0
    if catalogs > 0 or members > 0 then
      searchRecipeStatusFS:SetText(string.format(U.L("PROF_RECIPE_DATA_STATUS_DONE_COUNTS"), members, catalogs))
    else
      searchRecipeStatusFS:SetText(U.L("PROF_RECIPE_DATA_STATUS_DONE"))
    end
  elseif status == "no_response" then
    searchRecipeStatusFS:SetText(U.L("PROF_RECIPE_DATA_STATUS_NO_RESPONSE"))
  elseif status == "timeout" then
    searchRecipeStatusFS:SetText(U.L("PROF_RECIPE_DATA_STATUS_TIMEOUT"))
  elseif status == "cooldown" then
    searchRecipeStatusFS:SetText(U.L("PROF_RECIPE_DATA_STATUS_CD"))
  elseif not status or status == "idle" then
    searchRecipeStatusFS:SetText("")
  end
end

local function ApplyStickyOrCoverageStatus()
  if not searchRecipeStatusFS then return end
  local R = GR:GetModule("ProfRecipes")
  if R and R.IsRecipeRefreshBusy and R:IsRecipeRefreshBusy() then
    return
  end
  local summary = R and R.GetRecipeRefreshSummary and R:GetRecipeRefreshSummary()
  if summary then
    if summary.why == "no_response" then
      searchRecipeStatusFS:SetText(U.L("PROF_RECIPE_DATA_STATUS_NO_RESPONSE"))
    else
      searchRecipeStatusFS:SetText(string.format(
        U.L("PROF_RECIPE_DATA_STATUS_DONE_COUNTS"),
        tonumber(summary.members) or 0,
        tonumber(summary.catalogs) or 0
      ))
    end
    return true
  end
  if R and R.CountCoverage then
    local nChars, nCats = R.CountCoverage()
    if nChars > 0 or nCats > 0 then
      searchRecipeStatusFS:SetText(string.format(U.L("PROF_SEARCH_COVERAGE"), nChars, nCats))
      return true
    end
  end
  return false
end

local function ScheduleProfViewRefresh()
  if UI._profRefreshPending then return end
  UI._profRefreshPending = true
  C_Timer.After(0.05, function()
    UI._profRefreshPending = false
    if not UI:IsTabShown("prof") then return end
    UI._profRebuilds = (UI._profRebuilds or 0) + 1
    if UI.IsRecipeCatalogOpen and UI:IsRecipeCatalogOpen() then
      UI:RefreshRecipeCatalog()
      return
    end
    local mode = profSubTab or "members"
    if mode == "search" then
      UI:RefreshSearchList()
    elseif mode == "board" then
      if UI.RefreshWorkshopBoard then UI.RefreshWorkshopBoard() end
      if UI.RefreshWorkshopDetail and UI.IsWorkshopDetailOpen and UI.IsWorkshopDetailOpen() then
        UI.RefreshWorkshopDetail()
      end
    else
      UI:RefreshList()
    end
  end)
end

local function KindLabel(kind)
  if kind == "sight" then return U.L("GENERAL_KIND_SIGHT") end
  if kind == "death" then return U.L("GENERAL_KIND_DEATH") end
  if kind == "lvl" then return U.L("GENERAL_KIND_LVL") end
  return U.L("GENERAL_KIND_WANTED")
end

local function FormatActivityLine(entry)
  if type(entry) == "string" then return entry end
  local player = U.ShortName(entry.player or "?")
  local age = FormatRelAge(entry.at or 0)
  local detail
  local kind = entry.kind
  if kind == "lvl" then
    detail = string.format(U.L("GENERAL_ACT_LVL"), player, tonumber(entry.level) or 0)
  elseif kind == "sight" then
    detail = string.format(U.L("GENERAL_ACT_SIGHT"), player, tostring(entry.zone or "?"),
      U.ShortName(entry.reporter or "?"))
  elseif kind == "death" then
    detail = string.format(U.L("GENERAL_ACT_DEATH"), player)
  elseif kind == "wanted_own" then
    detail = string.format(U.L("GENERAL_ACT_WANTED_OWN"), player, tonumber(entry.level) or 0,
      U.ShortName(entry.origin or "?"))
  elseif kind == "wanted" then
    detail = string.format(U.L("GENERAL_ACT_WANTED"), player, tonumber(entry.level) or 0,
      U.ShortName(entry.origin or "?"))
  else
    detail = string.format("%s · %s", KindLabel(kind), player)
  end
  return string.format("%s · %s", detail, age)
end

local function ActivitySame(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  return a.kind == b.kind and a.player == b.player and a.at == b.at
    and a.zone == b.zone and a.level == b.level and a.origin == b.origin
end

local function PushActivity(entry)
  if not entry then return end
  if type(entry) == "string" then
    if entry == "" then return end
    entry = { kind = "note", player = entry, at = U.WallTime() }
  end
  entry.at = entry.at or U.WallTime()
  -- ID-backed death rows: dedupe only via Death.TryClaimFeed (victim|eventId).
  -- ActivitySame must not collapse two distinct deaths in the same receive second.
  if entry.kind == "death" and type(entry.eventId) == "string" and entry.eventId ~= "" then
    local death = GR:GetModule("Death")
    if death and death.TryClaimFeed then
      if not death.TryClaimFeed(entry.player, entry.eventId) then return end
    end
  elseif activity[1] and ActivitySame(activity[1], entry) then
    return
  end
  table.insert(activity, 1, entry)
  while #activity > ACTIVITY_MAX do
    activity[#activity] = nil
  end
  if UI:IsTabShown("general") then
    UI:RefreshGeneral()
  end
end

-- Exported for tests.
function UI.PushActivityForTest(entry)
  return PushActivity(entry)
end

function UI.ActivityForTest()
  return activity
end

function UI.ResetActivityForTest()
  wipe(activity)
end

function UI.MatchesProfessionFilter(name, entry, opts)
  opts = opts or {}
  local filter = opts.text and opts.text ~= "" and string.lower(opts.text) or nil
  local key = opts.profKey and opts.profKey ~= "" and opts.profKey or nil
  local minSkill = tonumber(opts.minSkill)
  local activeOnly = opts.activeOnly and true or false
  local me = opts.me
  local isOnline = opts.isOnline

  if activeOnly and isOnline and not isOnline(name, me) then
    return false
  end

  if key or minSkill then
    local list = entry and entry.list or {}
    local ok = false
    for i = 1, #list do
      local p = list[i]
      local skill = tonumber(p.skill) or 0
      if key then
        if p.key == key and (not minSkill or skill >= minSkill) then
          ok = true
          break
        end
      else
        if not minSkill or skill >= minSkill then
          ok = true
          break
        end
      end
    end
    if not ok then return false end
  end

  if not filter then return true end
  if name:lower():find(filter, 1, true) then return true end
  local prof = GR:GetModule("Professions")
  local function ProfLabel(p)
    if not p then return "" end
    local canon = p.key
    if prof and prof.CanonicalProfKey and canon then
      canon = prof.CanonicalProfKey(canon)
    end
    if prof and prof.DisplayName and canon then
      return string.lower(tostring(prof.DisplayName(canon) or ""))
    end
    return string.lower(tostring(p.name or p.key or ""))
  end
  local fKey, fSkill = filter:match("^(%S+)%s+(%d+)$")
  if fKey and fSkill then
    fSkill = tonumber(fSkill)
    for i = 1, #(entry.list or {}) do
      local p = entry.list[i]
      local label = ProfLabel(p)
      local canon = p.key
      if prof and prof.CanonicalProfKey and canon then
        canon = prof.CanonicalProfKey(canon)
      end
      if ((canon and canon == fKey) or (canon and tostring(canon):find(fKey, 1, true))
          or (label ~= "" and label:find(fKey, 1, true)))
          and (tonumber(p.skill) or 0) >= fSkill then
        return true
      end
    end
    return false
  end
  for i = 1, #(entry.list or {}) do
    local p = entry.list[i]
    local label = ProfLabel(p)
    local canon = p.key or ""
    if prof and prof.CanonicalProfKey then
      canon = prof.CanonicalProfKey(canon) or canon
    end
    if (canon and tostring(canon):find(filter, 1, true))
        or (label ~= "" and label:find(filter, 1, true)) then
      return true
    end
  end
  return false
end

-- Bottom panel on General: "closed" | "details" | "help" (session-local).
local function CaptureFeedScroll()
  if gen.feedScroll and gen.feedScroll.GetVerticalScroll then
    gen._feedScrollY = gen.feedScroll:GetVerticalScroll()
  end
end

local function RestoreFeedScroll()
  if not gen.feedScroll or gen._feedScrollY == nil then return end
  local y = gen._feedScrollY
  C_Timer.After(0, function()
    if not gen.feedScroll or not gen.feedScroll.SetVerticalScroll then return end
    local maxY = 0
    if gen.feedScroll.GetVerticalScrollRange then
      maxY = gen.feedScroll:GetVerticalScrollRange() or 0
    end
    if y > maxY then y = maxY end
    if y < 0 then y = 0 end
    gen.feedScroll:SetVerticalScroll(y)
  end)
end

local function MarkBottomButtons()
  local mode = gen.bottomMode or "closed"
  -- LockHighlight marks active; keep Enable so same-button click can close.
  if gen.detailsBtn then
    gen.detailsBtn:SetText(U.L("GENERAL_DETAILS"))
    gen.detailsBtn:Enable()
    if mode == "details" then
      if gen.detailsBtn.LockHighlight then gen.detailsBtn:LockHighlight() end
    else
      if gen.detailsBtn.UnlockHighlight then gen.detailsBtn:UnlockHighlight() end
    end
  end
  if gen.helpBtn then
    gen.helpBtn:SetText(U.L("GENERAL_HELP_BTN"))
    gen.helpBtn:Enable()
    if mode == "help" then
      if gen.helpBtn.LockHighlight then gen.helpBtn:LockHighlight() end
    else
      if gen.helpBtn.UnlockHighlight then gen.helpBtn:UnlockHighlight() end
    end
  end
end

local function ApplyBottomLayout()
  if not generalPanel or not gen.bottomPanel or not gen.feedScroll then return end
  CaptureFeedScroll()
  local mode = gen.bottomMode or "closed"
  local btnH, btnPad, gap = 20, 8, 4

  -- Details/Hilfe stay top-right (PNG); do not re-anchor to bottom.
  MarkBottomButtons()

  if mode == "closed" then
    gen.bottomPanel:Hide()
    gen.feedScroll:ClearAllPoints()
    gen.feedScroll:SetPoint("TOPLEFT", generalPanel, "TOPLEFT", T.INSET, gen.feedTopY or -80)
    gen.feedScroll:SetPoint("BOTTOMRIGHT", generalPanel, "BOTTOMRIGHT", -28, btnPad)
    RestoreFeedScroll()
    return
  end

  local showDetails = (mode == "details")
  if gen.statusHdr then
    if showDetails then gen.statusHdr:Show() else gen.statusHdr:Hide() end
  end
  local function ShowHide(frame, on)
    if not frame then return end
    if on then frame:Show() else frame:Hide() end
  end
  ShowHide(gen.cardActive, showDetails)
  ShowHide(gen.cardPins, showDetails)
  ShowHide(gen.cardWanted, showDetails)
  ShowHide(gen.posBtn, showDetails)
  ShowHide(gen.pinsBtn, showDetails)
  ShowHide(gen.syncBtn, showDetails)
  if gen.detailsProto then
    if showDetails then gen.detailsProto:Show() else gen.detailsProto:Hide() end
  end
  if gen.detailsWanted then
    if showDetails then gen.detailsWanted:Show() else gen.detailsWanted:Hide() end
  end
  if gen.detailsShares then
    if showDetails then gen.detailsShares:Show() else gen.detailsShares:Hide() end
  end
  if gen.commandsHdr then
    if showDetails then gen.commandsHdr:Hide() else gen.commandsHdr:Show() end
  end
  if gen.helpText then
    if showDetails then gen.helpText:Hide() else gen.helpText:Show() end
  end

  local panelW = math.max(120, (generalPanel:GetWidth() or 600) - 2 * T.INSET)
  local innerW = math.max(80, panelW - 2 * T.INSET)
  local contentH
  if showDetails then
    if gen.detailsProto then gen.detailsProto:SetWidth(innerW) end
    if gen.detailsWanted then gen.detailsWanted:SetWidth(innerW) end
    if gen.detailsShares then gen.detailsShares:SetWidth(innerW) end
    local h1 = (gen.detailsProto and gen.detailsProto:GetStringHeight()) or 12
    local h2 = (gen.detailsWanted and gen.detailsWanted:GetStringHeight()) or 12
    local h3 = (gen.detailsShares and gen.detailsShares:GetStringHeight()) or 12
    -- hdr + cards(48) + gap + action btns(22) + gap + 3 text lines
    contentH = math.max(160, 18 + 48 + 8 + 22 + 8 + h1 + 4 + h2 + 4 + h3 + 12)
  else
    if gen.helpText then
      gen.helpText:SetWidth(innerW)
      gen.helpText:SetText(U.L("GENERAL_HELP"))
    end
    local hh = (gen.helpText and gen.helpText:GetStringHeight()) or 48
    contentH = math.max(78, 16 + 4 + hh + 12)
  end

  local parentH = generalPanel:GetHeight() or 400
  local maxPanel = math.max(48, parentH - 160)
  local needScroll = contentH > maxPanel
  local panelH = needScroll and maxPanel or contentH

  if gen.bottomChild then
    gen.bottomChild:SetWidth(innerW + 4)
    gen.bottomChild:SetHeight(contentH)
  end
  if gen.bottomScroll then
    if needScroll then
      gen.bottomScroll:Show()
    else
      gen.bottomScroll:SetVerticalScroll(0)
      -- keep scrollframe; content fits
    end
  end

  gen.bottomPanel:SetHeight(panelH)
  gen.bottomPanel:ClearAllPoints()
  gen.bottomPanel:SetPoint("BOTTOMLEFT", generalPanel, "BOTTOMLEFT", T.INSET, btnPad)
  gen.bottomPanel:SetPoint("BOTTOMRIGHT", generalPanel, "BOTTOMRIGHT", -T.INSET, btnPad)
  gen.bottomPanel:Show()

  if gen.feedTopY then
    gen.feedScroll:ClearAllPoints()
    gen.feedScroll:SetPoint("TOPLEFT", generalPanel, "TOPLEFT", T.INSET, gen.feedTopY)
    gen.feedScroll:SetPoint("BOTTOMRIGHT", generalPanel, "BOTTOMRIGHT", -28, btnPad + panelH + gap)
  else
    gen.feedScroll:SetPoint("BOTTOMRIGHT", generalPanel, "BOTTOMRIGHT", -28, btnPad + panelH + gap)
  end
  RestoreFeedScroll()
end

local function SetBottomMode(mode)
  if mode ~= "details" and mode ~= "help" then
    mode = "closed"
  end
  CaptureFeedScroll()
  -- Toggle off if clicking the already-active mode
  if gen.bottomMode == mode then
    mode = "closed"
  end
  gen.bottomMode = mode
  ApplyBottomLayout()
  -- Opening details needs a fresh Wanted top (score is time-based).
  if mode == "details" then
    UI:RefreshGeneral()
  end
end

local function InvalidateGenWantedCache()
  genWantedCache = nil
end

local function CurrentWantedScopeKey()
  if U.GuildScopeKey then
    local k = U.GuildScopeKey()
    if k then return k end
  end
  -- Waiting for club id: do not fall back to realm::__none__ while guilded.
  if U.PlayerGuildName and U.PlayerGuildName() and U.ClubApiPresent and U.ClubApiPresent() then
    return nil
  end
  local realm = U.RealmKey and U.RealmKey()
  if realm then return realm .. "::__none__" end
  return nil
end

local function CountWantedEntries(wanted)
  local n = 0
  local st = wanted and wanted.State and wanted:State()
  for _ in pairs((st and st.wanted) or {}) do
    n = n + 1
  end
  return n
end

local function EarliestNextScoreAt(list, now)
  local soonest = nil
  for i = 1, #list do
    local last = tonumber(list[i].entry and list[i].entry.lastKillTime) or 0
    if last > 0 then
      local ageH = math.floor(math.max(0, now - last) / 3600)
      local nextAt = last + (ageH + 1) * 3600
      if not soonest or nextAt < soonest then
        soonest = nextAt
      end
    end
  end
  return soonest
end

-- needTop: recompute Sorted when missing/stale; otherwise reuse total without sorting.
local function WantedDisplay(wanted, needTop)
  local scopeKey = CurrentWantedScopeKey()
  local c = genWantedCache
  if c and c.scopeKey ~= scopeKey then
    c = nil
    genWantedCache = nil
  end
  local now = wanted and wanted.Now and wanted:Now() or U.WallTime()
  local topStale = needTop and (
    not c or not c.topResolved
      or (c.nextScoreAt and now >= c.nextScoreAt)
  )
  if c and not topStale then
    if not needTop then
      return { total = c.total or 0, top = nil }, false
    end
    local top = nil
    if c.topKey then
      top = { key = c.topKey, level = c.topLevel }
    end
    return { total = c.total or 0, top = top }, false
  end
  if not needTop then
    local total = CountWantedEntries(wanted)
    genWantedCache = {
      scopeKey = scopeKey,
      total = total,
      topResolved = false,
    }
    return { total = total, top = nil }, false
  end
  local list = GR.WantedLogic.Sorted(wanted:State(), now, { includeHidden = true })
  local top = list[1]
  genWantedCache = {
    scopeKey = scopeKey,
    total = #list,
    topKey = top and top.key or nil,
    topLevel = top and top.level or nil,
    nextScoreAt = EarliestNextScoreAt(list, now),
    topResolved = true,
  }
  return { total = #list, top = top }, true
end

local function ApplySyncText(wanted)
  if not gen.syncText then return end
  local short = ShortSyncStatus()
  local lastLine = ""
  if wanted and wanted.GetLastSyncOkAt then
    local last = wanted:GetLastSyncOkAt()
    if last and last > 0 then
      lastLine = " · " .. string.format(U.L("GENERAL_SYNC_LAST"), FormatRelAge(last))
    end
  else
    local full = wanted and wanted.SyncStatusText and wanted:SyncStatusText() or ""
    local age = full:match("·%s*(.+)$")
    if age and age ~= "" then
      lastLine = " · " .. age
    end
  end
  gen.syncText:SetText(short .. lastLine)
  T.SetTextColor(gen.syncText, T.MUTED)
end

local function ApplyPeerPinCards(n, v2, newest, pins)
  if gen.cardActive then
    gen.cardActive.value:SetText(tostring(n))
  end
  if gen.cardPins then
    gen.cardPins.value:SetText(tostring(pins))
  end
  if gen.detailsProto then
    local age = newest and FormatRelAge(newest) or "-"
    gen.detailsProto:SetText(string.format(U.L("GENERAL_PROTO"), v2, age))
  end
end

local function ApplyWantedCards(wanted, needTop)
  if not wanted then return end
  local s = WantedDisplay(wanted, needTop and true or false)
  if gen.cardWanted then
    gen.cardWanted.value:SetText(tostring(s.total or 0))
  end
  if not gen.detailsWanted then return end
  if needTop then
    local top = "-"
    if s.top then
      top = string.format("%s %d", U.ShortName(s.top.key), s.top.level)
    end
    gen.detailsWanted:SetText(string.format(U.L("GENERAL_WANTED_SUMMARY"), s.total or 0, top))
  end
end

local function ForYouItemLabel(itemId)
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

local function ForYouIcon(itemId)
  itemId = tonumber(itemId)
  if itemId and type(C_Item) == "table" and type(C_Item.GetItemIconByID) == "function" then
    local ok, tex = pcall(C_Item.GetItemIconByID, itemId)
    if ok and tex then return tex end
  end
  return "Interface\\Icons\\INV_Misc_Bag"
end

local function OverviewJobIcon(e)
  if not e then return "Interface\\Icons\\INV_Misc_Bag" end
  local itemId = tonumber(e.itemId)
  if (not itemId) and type(e.items) == "table" and e.items[1] then
    itemId = tonumber(e.items[1].itemId)
  end
  if itemId then return ForYouIcon(itemId) end
  if e.raidPin then return "Interface\\Icons\\INV_Misc_Head_Dragon_01" end
  return "Interface\\Icons\\INV_Misc_Note_01"
end

local function OverviewTitle(e)
  local title = (UI.WorkshopDisplayTitle and UI.WorkshopDisplayTitle(e)) or (e and e.title) or ""
  local badge = UI.WorkshopEntryKindBadge and UI.WorkshopEntryKindBadge(e)
  if badge and badge ~= "" then
    return badge .. " " .. title
  end
  return title
end

local function OverviewGuildJobMeta(e, WL)
  if not e then return "" end
  if e.raidPin then
    if e.targetQty and WL and WL.FreePledgeSlots then
      return string.format(U.L("WORKSHOP_STATUS_FREE"), WL.FreePledgeSlots(e))
    end
    return ""
  end
  local who = nil
  if type(e.assignees) == "table" then
    for k in pairs(e.assignees) do
      who = k
      break
    end
  end
  if who then
    local short = (U.ShortName and U.ShortName(who)) or who
    return string.format(U.L("WORKSHOP_ASSIGNED"), short)
  end
  return U.L("WORKSHOP_UNASSIGNED")
end

local function WireOverviewJobRow(row)
  -- row is a Frame (no OnClick); wire the Button only.
  if row.goBtn then
    row.goBtn:SetScript("OnClick", function()
      if not row.entryId then return end
      if UI.OpenWorkshopEntry then
        UI.OpenWorkshopEntry(row.entryId, { returnTo = "general" })
      end
    end)
  end
end

--- FontStrings keep width 0 if parent was 0-wide at create; refresh explicitly.
local function LayoutOverviewJobRowText(row)
  if not row or not row.titleFS then return end
  local w = row:GetWidth() or 0
  local textW = math.max(40, w - 160)
  row.titleFS:ClearAllPoints()
  row.titleFS:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 2)
  row.titleFS:SetWidth(textW)
  row.metaFS:ClearAllPoints()
  row.metaFS:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, -2)
  row.metaFS:SetWidth(textW)
end

local function SizeOverviewHost(host, count, maxRows)
  if not host then return end
  local n = math.max(0, math.min(maxRows, math.max(0, count)))
  if n == 0 then
    host:SetHeight(math.max(18, FOR_YOU_ROW_H * 0.5)) -- room for empty label
  else
    host:SetHeight(n * FOR_YOU_ROW_H)
  end
end

--- Height budget: controls → feed≥72 → for-you → guild jobs shrink first. Preview rows 0–2.
local function ComputeOverviewPreviewRows(forYouCount, guildCount)
  local feedMin = (T and T.FEED_MIN_H) or 72
  local gap = (T and T.GAP) or 16
  local inset = (T and T.INSET) or 8
  local panelH = (generalPanel and generalPanel.GetHeight and generalPanel:GetHeight()) or 380
  local btnH, btnPad = 20, 8
  local bottomMode = gen.bottomMode or "closed"
  local bottomReserve = btnPad + btnH + 4
  if bottomMode ~= "closed" then
    bottomReserve = bottomReserve + (gen.bottomPanel and gen.bottomPanel.GetHeight and gen.bottomPanel:GetHeight() or 160) + 4
  end
  local headerBlock = 22 + gap -- guild/version/sync
  local hdrLine = 18
  local showAllH = 18
  local avail = panelH - headerBlock - bottomReserve - feedMin - (2 * hdrLine) - (2 * gap) - 16
  -- Prefer for-you, then guild; shrink guild first.
  local forYouRows = (forYouCount > 0) and math.min(FOR_YOU_ROWS_MAX, forYouCount) or 0
  local guildRows = (guildCount > 0) and math.min(GUILD_JOB_ROWS_MAX, guildCount) or 0
  local need = forYouRows * FOR_YOU_ROW_H + guildRows * FOR_YOU_ROW_H
  if forYouCount > FOR_YOU_ROWS_MAX then need = need + showAllH end
  if guildCount > GUILD_JOB_ROWS_MAX then need = need + showAllH end
  while need > avail and guildRows > 0 do
    guildRows = guildRows - 1
    need = need - FOR_YOU_ROW_H
  end
  while need > avail and forYouRows > 0 do
    forYouRows = forYouRows - 1
    need = need - FOR_YOU_ROW_H
  end
  return forYouRows, guildRows, avail
end

--- Re-anchor: Für dich → Gildenaufträge → Feed.
local function LayoutOverviewSections()
  if not gen.guildJobHdr or not gen.guildJobHost or not gen.forYouHdr then return end
  if overviewShowAllMode then return end
  local gap = T.GAP or 16
  local inset = T.INSET or 8
  local topY = -22 - gap

  gen.forYouHdr:ClearAllPoints()
  gen.forYouHdr:SetPoint("TOPLEFT", inset, topY)
  if gen.forYouShowAll then
    gen.forYouShowAll:ClearAllPoints()
    gen.forYouShowAll:SetPoint("TOPRIGHT", -inset, topY + 2)
  end
  if gen.forYouHost then
    gen.forYouHost:ClearAllPoints()
    gen.forYouHost:SetPoint("TOPLEFT", inset, topY - 18)
    gen.forYouHost:SetPoint("TOPRIGHT", -inset, topY - 18)
  end

  local forYouH = (gen.forYouHost and gen.forYouHost:GetHeight()) or 0
  local guildY = topY - 18 - forYouH - gap
  gen.guildJobHdr:ClearAllPoints()
  gen.guildJobHdr:SetPoint("TOPLEFT", inset, guildY)
  if gen.guildJobShowAll then
    gen.guildJobShowAll:ClearAllPoints()
    gen.guildJobShowAll:SetPoint("TOPRIGHT", -inset, guildY + 2)
  end
  gen.guildJobHost:ClearAllPoints()
  gen.guildJobHost:SetPoint("TOPLEFT", inset, guildY - 18)
  gen.guildJobHost:SetPoint("TOPRIGHT", -inset, guildY - 18)

  local guildH = gen.guildJobHost:GetHeight() or 0
  local feedHdrY = guildY - 18 - guildH - gap
  if gen.feedHdr then
    gen.feedHdr:ClearAllPoints()
    gen.feedHdr:SetPoint("TOPLEFT", inset, feedHdrY)
  end
  gen.feedTopY = feedHdrY - 16
  if gen.feedScroll and generalPanel and ApplyBottomLayout then
    ApplyBottomLayout()
  end
end

local function OverviewLists()
  local WL = GR.WorkshopLogic
  local forYou, guild = {}, {}
  if not WL then return forYou, guild, WL end
  local scope = U.GetScopeDB and U.GetScopeDB()
  if not scope then return forYou, guild, WL end
  if U.EnsureScopeTable then U.EnsureScopeTable(scope) end
  local ws = WL.Ensure(scope.workshop)
  if WL.ListForYou then
    local me = U.NormalizeName and U.NormalizeName(U.PlayerName and U.PlayerName() or "") or ""
    forYou = WL.ListForYou(ws, me) or {}
  end
  if WL.ListOverviewGuild then
    guild = WL.ListOverviewGuild(ws) or {}
  end
  return forYou, guild, WL
end

local function PaintOverviewJobRow(row, e, WL, kind)
  if not row or not e then
    if row then row.entryId = nil; row:Hide() end
    return
  end
  row.entryId = e.id
  if kind == "forYou" then
    local itemId = tonumber(e.itemId)
    if (not itemId) and type(e.items) == "table" and e.items[1] then
      itemId = tonumber(e.items[1].itemId)
    end
    row.icon:SetTexture(ForYouIcon(itemId))
    row.titleFS:SetText(OverviewTitle(e))
    if T and T.SetTextColor then T.SetTextColor(row.titleFS, T.GOLD) end
    local meKey = WL.CharKey and WL.CharKey(U.PlayerName and U.PlayerName() or "") or ""
    local mine = e.assignees and meKey and e.assignees[meKey]
    if e.targetQty and mine then
      local qty = math.max(0, math.floor(tonumber(mine.pledged) or 0))
      local name = ForYouItemLabel(itemId)
      if name == "" then name = string.format(U.L("WORKSHOP_ITEM_ID"), itemId or 0) end
      row.metaFS:SetText(string.format(U.L("GENERAL_YOUR_PLEDGE"), qty, name))
    else
      row.metaFS:SetText(U.L("GENERAL_YOUR_SIGNUP"))
    end
  else
    row.icon:SetTexture(OverviewJobIcon(e))
    row.titleFS:SetText(OverviewTitle(e))
    if T and T.SetTextColor then T.SetTextColor(row.titleFS, T.GOLD) end
    row.metaFS:SetText(OverviewGuildJobMeta(e, WL))
  end
  row:Show()
  LayoutOverviewJobRowText(row)
end

local function ApplyGuildJobCards()
  if not gen.guildJobRows then return end
  local forYouList, list, WL = OverviewLists()
  local forYouRows, guildRows = ComputeOverviewPreviewRows(#forYouList, #list)
  SizeOverviewHost(gen.guildJobHost, #list, guildRows)
  if gen.guildJobEmpty then
    if #list == 0 then gen.guildJobEmpty:Show() else gen.guildJobEmpty:Hide() end
  end
  if gen.guildJobShowAll then
    if #list > guildRows and guildRows >= 0 and #list > 0 then
      gen.guildJobShowAll:Show()
    else
      gen.guildJobShowAll:Hide()
    end
  end
  for i = 1, GUILD_JOB_ROWS_MAX do
    local row = gen.guildJobRows[i]
    if i <= guildRows then
      PaintOverviewJobRow(row, list[i], WL, "guild")
    elseif row then
      row.entryId = nil
      row:Hide()
    end
  end
end

local function ApplyForYouCards()
  if not gen.forYouRows then return end
  local list, guildList, WL = OverviewLists()
  local forYouRows = ComputeOverviewPreviewRows(#list, #guildList)
  SizeOverviewHost(gen.forYouHost, #list, forYouRows)
  if gen.forYouEmpty then
    if #list == 0 then gen.forYouEmpty:Show() else gen.forYouEmpty:Hide() end
  end
  if gen.forYouShowAll then
    if #list > forYouRows and #list > 0 then
      gen.forYouShowAll:Show()
    else
      gen.forYouShowAll:Hide()
    end
  end
  for i = 1, FOR_YOU_ROWS_MAX do
    local row = gen.forYouRows[i]
    if i <= forYouRows then
      PaintOverviewJobRow(row, list[i], WL, "forYou")
    elseif row then
      row.entryId = nil
      row:Hide()
    end
  end
end

local function HideOverviewMainSections(hide)
  local function vis(f, on)
    if not f then return end
    if on then f:Show() else f:Hide() end
  end
  vis(gen.forYouHdr, not hide)
  vis(gen.forYouHost, not hide)
  vis(gen.guildJobHdr, not hide)
  vis(gen.guildJobHost, not hide)
  vis(gen.feedHdr, not hide)
  vis(gen.feedScroll, not hide)
  if gen.forYouShowAll and hide then gen.forYouShowAll:Hide() end
  if gen.guildJobShowAll and hide then gen.guildJobShowAll:Hide() end
end

local function CloseOverviewShowAll()
  overviewShowAllMode = nil
  if gen.showAllHost then gen.showAllHost:Hide() end
  HideOverviewMainSections(false)
  ApplyForYouCards()
  ApplyGuildJobCards()
  LayoutOverviewSections()
  ApplyFeedLines()
  if ApplyBottomLayout then ApplyBottomLayout() end
end

local function OpenOverviewShowAll(mode)
  mode = (mode == "guildJobs") and "guildJobs" or "forYou"
  overviewShowAllMode = mode
  HideOverviewMainSections(true)
  if not gen.showAllHost then return end
  gen.showAllHost:Show()
  local forYouList, guildList, WL = OverviewLists()
  local list = (mode == "guildJobs") and guildList or forYouList
  local titleKey = (mode == "guildJobs") and "GENERAL_GUILD_JOBS" or "GENERAL_FOR_YOU"
  if gen.showAllTitle then gen.showAllTitle:SetText(U.L(titleKey)) end
  gen.showAllRows = gen.showAllRows or {}
  local kind = (mode == "guildJobs") and "guild" or "forYou"
  if gen.showAllChild then
    gen.showAllChild:SetHeight(math.max(#list, 1) * FOR_YOU_ROW_H)
  end
  for i = 1, math.max(#list, #gen.showAllRows) do
    local row = gen.showAllRows[i]
    if not row and gen.MakeShowAllRow and i <= #list then
      row = gen.MakeShowAllRow(i)
      gen.showAllRows[i] = row
    end
    if row and list[i] then
      PaintOverviewJobRow(row, list[i], WL, kind)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 0, -((i - 1) * FOR_YOU_ROW_H))
      row:SetPoint("TOPRIGHT", 0, -((i - 1) * FOR_YOU_ROW_H))
    elseif row then
      row.entryId = nil
      row:Hide()
    end
  end
end

local function ApplyFeedLines()
  if not gen.feedLines then return end
  local count = #activity
  if gen.feedEmpty then
    if count == 0 then gen.feedEmpty:Show() else gen.feedEmpty:Hide() end
  end
  if gen.feedChild then
    gen.feedChild:SetHeight(math.max(count, 1) * FEED_LINE_H)
  end
  for i = 1, FEED_ROWS do
    local line = gen.feedLines[i]
    local entry = activity[i]
    if entry then
      line:SetText(FormatActivityLine(entry))
      line:Show()
    else
      line:SetText("")
      line:Hide()
    end
  end
end

local function ApplyPrivacyButtons()
  local sharePos = GR.db and GR.db.privacy and GR.db.privacy.sharePosition
  local showPins = GR.db and GR.db.map and GR.db.map.showPins
  if gen.posBtn then
    gen.posBtn:SetText(U.L("GENERAL_POS") .. ": " .. OnOffLabel(sharePos))
    local c = T.OnOffColor(sharePos)
    if gen.posBtn.GetFontString and gen.posBtn:GetFontString() then
      gen.posBtn:GetFontString():SetTextColor(c[1], c[2], c[3])
    end
  end
  if gen.pinsBtn then
    gen.pinsBtn:SetText(U.L("GENERAL_PINS") .. ": " .. OnOffLabel(showPins))
    local c = T.OnOffColor(showPins)
    if gen.pinsBtn.GetFontString and gen.pinsBtn:GetFontString() then
      gen.pinsBtn:GetFontString():SetTextColor(c[1], c[2], c[3])
    end
  end
end

-- Light path for POS traffic: peers/pins/ages only; Wanted total reused; top if details open.
function UI:RefreshGeneralPos()
  if not generalPanel then return end
  UI._generalPaintCount = (UI._generalPaintCount or 0) + 1
  local wanted = WantedModule()
  local n, v2, newest = 0, 0, nil
  if GR.Comm and GR.Comm.Peers then
    n, v2, newest = GR.Comm:Peers(600)
  end
  ApplyPeerPinCards(n, v2, newest, CountPins())
  ApplySyncText(wanted)
  local needTop = gen.bottomMode == "details"
  ApplyWantedCards(wanted, needTop)
  ApplyFeedLines()
  if needTop then
    ApplyBottomLayout()
  end
end

function UI:RefreshGeneral()
  if not generalPanel then return end
  UI._generalPaintCount = (UI._generalPaintCount or 0) + 1

  local guildName = GetGuildInfo and GetGuildInfo("player")
  if gen.guildText then
    if guildName and guildName ~= "" then
      gen.guildText:SetText(string.format(U.L("GENERAL_GUILD"), guildName))
    else
      gen.guildText:SetText(U.L("NOT_IN_GUILD"))
    end
  end

  if gen.versionText then
    gen.versionText:SetText(string.format(U.L("GENERAL_VERSION"), tostring(GR.VERSION or "?")))
  end

  local wanted = WantedModule()
  local n, v2, newest = 0, 0, nil
  if GR.Comm and GR.Comm.Peers then
    n, v2, newest = GR.Comm:Peers(600)
  end
  ApplyPeerPinCards(n, v2, newest, CountPins())
  ApplySyncText(wanted)

  -- Full refresh always resolves Wanted (and top for details text).
  InvalidateGenWantedCache()
  ApplyWantedCards(wanted, true)

  if gen.detailsShares and GR.db and GR.db.privacy then
    local p = GR.db.privacy
    gen.detailsShares:SetText(string.format(U.L("GENERAL_SHARES"),
      OnOffLabel(p.sharePosition), OnOffLabel(p.shareDeath), OnOffLabel(p.shareProfessions),
      OnOffLabel(p.shareSightings ~= false), OnOffLabel(p.shareLevelUp)))
  end
  if gen.bottomMode == "details" then
    ApplyBottomLayout()
  end

  ApplyPrivacyButtons()
  UI:UpdateSyncButtons()
  ApplyGuildJobCards()
  ApplyForYouCards()
  LayoutOverviewSections()
  ApplyFeedLines()
end

local function ScheduleGeneralPosRefresh()
  if genPosRefreshPending then return end
  genPosRefreshPending = true
  C_Timer.After(GEN_POS_DEBOUNCE, function()
    genPosRefreshPending = false
    if UI:IsTabShown("general") then
      UI:RefreshGeneralPos()
    end
  end)
end

local function EnsureDiscordPopup()
  if StaticPopupDialogs and StaticPopupDialogs["ANGRYMURLOCS_DISCORD"] then return end
  if not StaticPopupDialogs then return end
  StaticPopupDialogs["ANGRYMURLOCS_DISCORD"] = {
    text = U.L("GENERAL_DISCORD_POPUP"),
    button1 = OKAY or "OK",
    hasEditBox = true,
    editBoxWidth = 280,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
    OnShow = function(dialog)
      local url = GR.DISCORD_INVITE or ""
      local box = dialog.editBox or (dialog.GetEditBox and dialog:GetEditBox())
      if box then
        box:SetText(url)
        box:HighlightText()
        box:SetFocus()
      end
    end,
    EditBoxOnEscapePressed = function(editBox)
      editBox:GetParent():Hide()
    end,
  }
end

local function CopyDiscordInvite()
  local url = GR.DISCORD_INVITE
  if not url or url == "" then return end
  if SetClipboardData then
    pcall(SetClipboardData, url)
  end
  U.Print(U.L("GENERAL_DISCORD_COPIED"))
  EnsureDiscordPopup()
  if StaticPopup_Show then
    StaticPopup_Show("ANGRYMURLOCS_DISCORD")
  end
end

local function BuildGeneralPanel(parent)
  -- A) Header
  gen.guildText = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  gen.guildText:SetPoint("TOPLEFT", T.INSET, -4)
  gen.guildText:SetWidth(400)
  gen.guildText:SetJustifyH("LEFT")

  gen.discordBtn = CreateFrame("Button", nil, parent)
  gen.discordBtn._amSkipButtonStyle = true
  gen.discordBtn:SetSize(32, 32)
  gen.discordBtn:SetPoint("TOPRIGHT", -T.INSET, -2)
  gen.discordBtn:SetNormalTexture("Interface\\AddOns\\AngryMurlocs\\Media\\Discord")
  gen.discordBtn:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  gen.discordBtn:SetScript("OnClick", CopyDiscordInvite)
  gen.discordBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(U.L("GENERAL_DISCORD_TIP"), 1, 1, 1)
    GameTooltip:Show()
  end)
  gen.discordBtn:SetScript("OnLeave", GameTooltip_Hide)

  gen.versionText = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  gen.versionText:SetPoint("TOPRIGHT", gen.discordBtn, "TOPLEFT", -6, -4)
  gen.versionText:SetJustifyH("RIGHT")

  gen.syncText = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  gen.syncText:SetPoint("TOPLEFT", T.INSET, -22)
  gen.syncText:SetPoint("RIGHT", parent, "RIGHT", -T.INSET, 0)
  gen.syncText:SetJustifyH("LEFT")
  T.SetTextColor(gen.syncText, T.MUTED)

  local function MakeOverviewJobRow(host, index)
    local row = CreateFrame("Frame", nil, host)
    row:SetHeight(FOR_YOU_ROW_H - 4)
    row:SetPoint("TOPLEFT", 0, -((index - 1) * FOR_YOU_ROW_H))
    row:SetPoint("TOPRIGHT", 0, -((index - 1) * FOR_YOU_ROW_H))
    T.ApplyPanelBackdrop(row, T.BG_ALT)
    local baseLevel = (row.GetFrameLevel and row:GetFrameLevel()) or 1
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT", 6, 0)
    row.icon:SetTexture("Interface\\Icons\\INV_Misc_Bag")
    if row.icon.SetDrawLayer then row.icon:SetDrawLayer("ARTWORK", 1) end
    row.goBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.goBtn:SetSize(110, 22)
    row.goBtn:SetPoint("RIGHT", -6, 0)
    row.goBtn:SetText(U.L("GENERAL_TO_JOB"))
    if row.goBtn.SetFrameLevel then row.goBtn:SetFrameLevel(baseLevel + 5) end
    WireOverviewJobRow(row)
    row.titleFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.titleFS:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 2)
    row.titleFS:SetWidth(200)
    row.titleFS:SetJustifyH("LEFT")
    row.titleFS:SetWordWrap(false)
    row.metaFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.metaFS:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, -2)
    row.metaFS:SetWidth(200)
    row.metaFS:SetJustifyH("LEFT")
    row.metaFS:SetWordWrap(false)
    T.SetTextColor(row.metaFS, T.TEXT_BODY or T.TEXT)
    row:SetScript("OnSizeChanged", function(self)
      LayoutOverviewJobRowText(self)
    end)
    row:Hide()
    return row
  end

  -- B) For you (workshop pledges) — then guild jobs — then feed (PNG order)
  local topY = -22 - T.GAP
  gen.forYouHdr = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  gen.forYouHdr:SetPoint("TOPLEFT", T.INSET, topY)
  gen.forYouHdr:SetText(U.L("GENERAL_FOR_YOU"))
  T.SetTextColor(gen.forYouHdr, T.GOLD)

  gen.forYouShowAll = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  gen.forYouShowAll:SetSize(110, 18)
  gen.forYouShowAll:SetPoint("TOPRIGHT", -T.INSET, topY + 2)
  gen.forYouShowAll:SetText(U.L("GENERAL_SHOW_ALL"))
  gen.forYouShowAll:Hide()
  gen.forYouShowAll:SetScript("OnClick", function() OpenOverviewShowAll("forYou") end)

  gen.forYouHost = CreateFrame("Frame", nil, parent)
  gen.forYouHost:SetPoint("TOPLEFT", T.INSET, topY - 18)
  gen.forYouHost:SetPoint("TOPRIGHT", -T.INSET, topY - 18)
  gen.forYouHost:SetHeight(FOR_YOU_ROWS_MAX * FOR_YOU_ROW_H)

  gen.forYouRows = {}
  for i = 1, FOR_YOU_ROWS_MAX do
    gen.forYouRows[i] = MakeOverviewJobRow(gen.forYouHost, i)
  end

  gen.forYouEmpty = gen.forYouHost:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  gen.forYouEmpty:SetPoint("TOPLEFT", 4, -4)
  gen.forYouEmpty:SetText(U.L("GENERAL_FOR_YOU_EMPTY"))

  local guildY = topY - 18 - (FOR_YOU_ROWS_MAX * FOR_YOU_ROW_H) - T.GAP
  gen.guildJobHdr = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  gen.guildJobHdr:SetPoint("TOPLEFT", T.INSET, guildY)
  gen.guildJobHdr:SetText(U.L("GENERAL_GUILD_JOBS"))
  T.SetTextColor(gen.guildJobHdr, T.GOLD)

  gen.guildJobShowAll = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  gen.guildJobShowAll:SetSize(110, 18)
  gen.guildJobShowAll:SetPoint("TOPRIGHT", -T.INSET, guildY + 2)
  gen.guildJobShowAll:SetText(U.L("GENERAL_SHOW_ALL"))
  gen.guildJobShowAll:Hide()
  gen.guildJobShowAll:SetScript("OnClick", function() OpenOverviewShowAll("guildJobs") end)

  gen.guildJobHost = CreateFrame("Frame", nil, parent)
  gen.guildJobHost:SetPoint("TOPLEFT", T.INSET, guildY - 18)
  gen.guildJobHost:SetPoint("TOPRIGHT", -T.INSET, guildY - 18)
  gen.guildJobHost:SetHeight(GUILD_JOB_ROWS_MAX * FOR_YOU_ROW_H)

  gen.guildJobRows = {}
  for i = 1, GUILD_JOB_ROWS_MAX do
    gen.guildJobRows[i] = MakeOverviewJobRow(gen.guildJobHost, i)
  end

  gen.guildJobEmpty = gen.guildJobHost:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  gen.guildJobEmpty:SetPoint("TOPLEFT", 4, -4)
  gen.guildJobEmpty:SetText(U.L("GENERAL_GUILD_JOBS_EMPTY"))

  -- Show-all subview (ListForYou / ListOverviewGuild — not board filters)
  gen.showAllHost = CreateFrame("Frame", nil, parent)
  gen.showAllHost:SetAllPoints()
  gen.showAllHost:Hide()
  gen.showAllBack = CreateFrame("Button", nil, gen.showAllHost, "UIPanelButtonTemplate")
  gen.showAllBack:SetSize(120, 22)
  gen.showAllBack:SetPoint("TOPLEFT", T.INSET, -4)
  gen.showAllBack:SetText(U.L("GENERAL_SHOW_ALL_BACK"))
  gen.showAllBack:SetScript("OnClick", CloseOverviewShowAll)
  gen.showAllTitle = gen.showAllHost:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  gen.showAllTitle:SetPoint("LEFT", gen.showAllBack, "RIGHT", 12, 0)
  T.SetTextColor(gen.showAllTitle, T.GOLD)
  gen.showAllScroll = CreateFrame("ScrollFrame", nil, gen.showAllHost, "UIPanelScrollFrameTemplate")
  gen.showAllScroll:SetPoint("TOPLEFT", T.INSET, -32)
  gen.showAllScroll:SetPoint("BOTTOMRIGHT", -28, 36)
  gen.showAllChild = CreateFrame("Frame", nil, gen.showAllScroll)
  gen.showAllChild:SetSize(580, 10 * FOR_YOU_ROW_H)
  gen.showAllScroll:SetScrollChild(gen.showAllChild)
  gen.showAllRows = {}
  gen.MakeShowAllRow = function(index)
    return MakeOverviewJobRow(gen.showAllChild, index)
  end
  for i = 1, 10 do
    gen.showAllRows[i] = gen.MakeShowAllRow(i)
  end

  -- C) Guild news feed
  local feedHdrY = guildY - 18 - (GUILD_JOB_ROWS_MAX * FOR_YOU_ROW_H) - T.GAP
  gen.feedHdr = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  gen.feedHdr:SetPoint("TOPLEFT", T.INSET, feedHdrY)
  gen.feedHdr:SetText(U.L("GENERAL_FEED"))
  T.SetTextColor(gen.feedHdr, T.GOLD)

  gen.feedTopY = feedHdrY - 16
  gen.feedScroll = CreateFrame("ScrollFrame", "AngryMurlocsFeedScroll", parent, "UIPanelScrollFrameTemplate")
  gen.feedScroll:SetPoint("TOPLEFT", T.INSET, gen.feedTopY)
  gen.feedScroll:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -28, 32)

  gen.feedChild = CreateFrame("Frame", nil, gen.feedScroll)
  gen.feedChild:SetSize(560, FEED_ROWS * FEED_LINE_H)
  gen.feedScroll:SetScrollChild(gen.feedChild)

  gen.feedLines = {}
  for i = 1, FEED_ROWS do
    local fs = gen.feedChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", 0, -((i - 1) * FEED_LINE_H))
    fs:SetWidth(540)
    fs:SetJustifyH("LEFT")
    T.SetTextColor(fs, T.TEXT_BODY or T.TEXT)
    fs:Hide()
    gen.feedLines[i] = fs
  end

  gen.feedEmpty = gen.feedChild:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  gen.feedEmpty:SetPoint("TOPLEFT", 0, 0)
  gen.feedEmpty:SetText(U.L("GENERAL_FEED_EMPTY"))

  -- Bottom: Details / Help (+ status cards & quick actions live inside Details)
  gen.bottomPanel = CreateFrame("Frame", nil, parent)
  gen.bottomPanel:SetHeight(58)
  T.ApplyPanelBackdrop(gen.bottomPanel, T.BG_ALT)
  gen.bottomPanel:Hide()

  gen.bottomScroll = CreateFrame("ScrollFrame", "AngryMurlocsGeneralBottomScroll", gen.bottomPanel, "UIPanelScrollFrameTemplate")
  gen.bottomScroll:SetPoint("TOPLEFT", 4, -4)
  gen.bottomScroll:SetPoint("BOTTOMRIGHT", -24, 4)

  gen.bottomChild = CreateFrame("Frame", nil, gen.bottomScroll)
  gen.bottomChild:SetSize(520, 200)
  gen.bottomScroll:SetScrollChild(gen.bottomChild)

  local contentParent = gen.bottomChild

  gen.statusHdr = contentParent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  gen.statusHdr:SetPoint("TOPLEFT", T.INSET, -2)
  gen.statusHdr:SetText(U.L("GENERAL_STATUS_HDR"))
  T.SetTextColor(gen.statusHdr, T.GOLD)

  local cardW, cardH = 160, 48
  gen.cardActive = T.StatusCard(contentParent, cardW, cardH)
  gen.cardActive:SetPoint("TOPLEFT", gen.statusHdr, "BOTTOMLEFT", 0, -6)
  gen.cardActive.label:SetText(U.L("GENERAL_CARD_ACTIVE"))
  gen.cardActive:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(U.L("GENERAL_CARD_ACTIVE_TIP"), nil, nil, nil, nil, true)
    GameTooltip:Show()
  end)
  gen.cardActive:SetScript("OnLeave", GameTooltip_Hide)

  gen.cardPins = T.StatusCard(contentParent, cardW, cardH)
  gen.cardPins:SetPoint("LEFT", gen.cardActive, "RIGHT", T.INSET, 0)
  gen.cardPins.label:SetText(U.L("GENERAL_CARD_PINS"))
  gen.cardPins:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(U.L("GENERAL_CARD_PINS_TIP"), nil, nil, nil, nil, true)
    GameTooltip:Show()
  end)
  gen.cardPins:SetScript("OnLeave", GameTooltip_Hide)

  gen.cardWanted = T.StatusCard(contentParent, cardW, cardH)
  gen.cardWanted:SetPoint("LEFT", gen.cardPins, "RIGHT", T.INSET, 0)
  gen.cardWanted.label:SetText(U.L("GENERAL_CARD_WANTED"))
  gen.cardWanted:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(U.L("GENERAL_CARD_WANTED_TIP"), nil, nil, nil, nil, true)
    GameTooltip:Show()
  end)
  gen.cardWanted:SetScript("OnLeave", GameTooltip_Hide)

  gen.posBtn = CreateFrame("Button", nil, contentParent, "UIPanelButtonTemplate")
  gen.posBtn:SetSize(160, 22)
  gen.posBtn:SetPoint("TOPLEFT", gen.cardActive, "BOTTOMLEFT", 0, -8)
  gen.posBtn:SetScript("OnClick", function()
    if not GR.db or not GR.db.privacy then return end
    GR.db.privacy.sharePosition = not GR.db.privacy.sharePosition
    GR:SendMessage("SHARE_POS_CHANGED")
    UI:RefreshGeneral()
  end)

  gen.pinsBtn = CreateFrame("Button", nil, contentParent, "UIPanelButtonTemplate")
  gen.pinsBtn:SetSize(160, 22)
  gen.pinsBtn:SetPoint("LEFT", gen.posBtn, "RIGHT", T.INSET, 0)
  gen.pinsBtn:SetScript("OnClick", function()
    if not GR.db or not GR.db.map then return end
    GR.db.map.showPins = not GR.db.map.showPins
    GR:SendMessage("MAP_SETTINGS_CHANGED")
    UI:RefreshGeneral()
  end)

  gen.syncBtn = CreateFrame("Button", nil, contentParent, "UIPanelButtonTemplate")
  gen.syncBtn:SetSize(160, 22)
  gen.syncBtn:SetPoint("LEFT", gen.pinsBtn, "RIGHT", T.INSET, 0)
  gen.syncBtn:SetText(U.L("GENERAL_SYNC"))
  gen.syncBtn._amIsGeneralSync = true
  gen.syncBtn:SetScript("OnClick", function()
    UI:RunGuildDataSync()
    UI:RefreshGeneral()
  end)
  UI:RegisterSyncButton(gen.syncBtn)

  gen.detailsProto = contentParent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  gen.detailsProto:SetPoint("TOPLEFT", gen.posBtn, "BOTTOMLEFT", 0, -8)
  gen.detailsProto:SetJustifyH("LEFT")

  gen.detailsWanted = contentParent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  gen.detailsWanted:SetPoint("TOPLEFT", gen.detailsProto, "BOTTOMLEFT", 0, -4)
  gen.detailsWanted:SetJustifyH("LEFT")

  gen.detailsShares = contentParent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  gen.detailsShares:SetPoint("TOPLEFT", gen.detailsWanted, "BOTTOMLEFT", 0, -4)
  gen.detailsShares:SetJustifyH("LEFT")

  gen.commandsHdr = contentParent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  gen.commandsHdr:SetPoint("TOPLEFT", T.INSET, -2)
  gen.commandsHdr:SetText(U.L("GENERAL_COMMANDS_HDR"))
  T.SetTextColor(gen.commandsHdr, T.GOLD)
  gen.commandsHdr:Hide()

  gen.helpText = contentParent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  gen.helpText:SetPoint("TOPLEFT", gen.commandsHdr, "BOTTOMLEFT", 0, -4)
  gen.helpText:SetJustifyH("LEFT")
  if gen.helpText.SetWordWrap then gen.helpText:SetWordWrap(true) end
  gen.helpText:Hide()

  gen.detailsBtn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  gen.detailsBtn:SetSize(90, 20)
  gen.detailsBtn:SetPoint("TOPRIGHT", gen.versionText, "TOPLEFT", -8, 2)
  gen.detailsBtn:SetText(U.L("GENERAL_DETAILS"))
  gen.detailsBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(U.L("GENERAL_DETAILS_TIP"), 1, 1, 1)
    GameTooltip:Show()
  end)
  gen.detailsBtn:SetScript("OnLeave", GameTooltip_Hide)
  gen.detailsBtn:SetScript("OnClick", function()
    SetBottomMode("details")
  end)

  gen.helpBtn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  gen.helpBtn:SetSize(90, 20)
  gen.helpBtn:SetPoint("RIGHT", gen.detailsBtn, "LEFT", -6, 0)
  gen.helpBtn:SetText(U.L("GENERAL_HELP_BTN"))
  gen.helpBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    if gen.bottomMode == "help" then
      GameTooltip:SetText(U.L("GENERAL_HELP_HIDE"), 1, 1, 1)
    else
      GameTooltip:SetText(U.L("GENERAL_HELP_SHOW"), 1, 1, 1)
    end
    GameTooltip:Show()
  end)
  gen.helpBtn:SetScript("OnLeave", GameTooltip_Hide)
  gen.helpBtn:SetScript("OnClick", function()
    SetBottomMode("help")
  end)

  if not gen.bottomMode then
    gen.bottomMode = "closed"
  end
  ApplyBottomLayout()

  parent:HookScript("OnSizeChanged", function()
    if gen.bottomMode and gen.bottomMode ~= "closed" then
      ApplyBottomLayout()
    end
  end)
end

local function IsProfOnline(name, me)
  if name == me or U.IsSelfName(name) then return true end
  local age = GR.Comm and GR.Comm.PeerAge and GR.Comm:PeerAge(name)
  return age ~= nil and age <= PROF_ONLINE_SEC
end

local profOnlineSeen = {}
UI._profRebuilds = 0

local function ProfOnlineChanged(name)
  if type(name) ~= "string" or name == "" then return false end
  local me = U.NormalizeName and U.NormalizeName(U.PlayerName and U.PlayerName() or "") or ""
  local nowOn = IsProfOnline(name, me)
  local prev = profOnlineSeen[name]
  profOnlineSeen[name] = nowOn
  if prev == nil then return nowOn end
  return prev ~= nowOn
end

local function ProfKeyLabel()
  if not profKeyFilter or profKeyFilter == "" then
    return U.L("PROF_ALL")
  end
  local prof = GR:GetModule("Professions")
  return (prof and prof.DisplayName and prof.DisplayName(profKeyFilter)) or profKeyFilter
end

local function HideProfMenu()
  if profMenu then profMenu:Hide() end
end

local function HideWhisperMenu()
  if whisperMenu then whisperMenu:Hide() end
end

local function TrimSearchQuery(s)
  s = tostring(s or "")
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function ResetSearchScroll()
  local scroll = searchHost and searchHost.scroll
  if scroll and scroll.SetVerticalScroll then
    scroll:SetVerticalScroll(0)
  end
end

local function ClearSearchRow(row)
  if not row then return end
  row.recipeId = nil
  row.profKey = nil
  row.crafters = nil
  row._amRecipeName = nil
  row._amProfBrowseKey = nil
  row._amBrowseRecipeCount = nil
  row._amBrowseCrafterCount = nil
  row._amCatKey = nil
  row._amRowKind = nil
end

function searchCat.GetExpanded(profKey)
  profKey = tostring(profKey or "")
  if profKey == "" then return {} end
  if not searchCat.expandedByProf[profKey] then
    searchCat.expandedByProf[profKey] = {}
  end
  return searchCat.expandedByProf[profKey]
end

function searchCat.CaptureScroll()
  if searchHost and searchHost.scroll and searchHost.scroll.GetVerticalScroll then
    searchCat.scrollY = searchHost.scroll:GetVerticalScroll() or 0
  end
end

function searchCat.BindRows(profMod)
  local visible = searchCat.visibleRows or {}
  local total = #visible
  local RLV = GR.RecipeListView
  if searchHost and searchHost.scrollChild then
    searchHost.scrollChild:SetHeight((RLV and RLV.ContentHeight and RLV.ContentHeight(total, SEARCH_ROW_H))
      or math.max(total, 1) * SEARCH_ROW_H)
  end
  local scrollY = searchCat.scrollY or 0
  if searchHost and searchHost.scroll and searchHost.scroll.GetVerticalScrollRange then
    local maxY = searchHost.scroll:GetVerticalScrollRange() or 0
    if scrollY > maxY then scrollY = maxY end
  end
  if scrollY < 0 then scrollY = 0 end
  searchCat.scrollY = scrollY
  local first = 1
  if RLV and RLV.FirstVisibleIndex then
    first = RLV.FirstVisibleIndex(scrollY, SEARCH_ROW_H, total)
  else
    first = math.floor(scrollY / SEARCH_ROW_H) + 1
  end
  for i = 1, SEARCH_NUM_ROWS do
    local row = searchRows[i]
    ClearSearchRow(row)
    local idx = first + i - 1
    local data = visible[idx]
    if data then
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 0, -((idx - 1) * SEARCH_ROW_H))
      if data.kind == "category" then
        row._amRowKind = "category"
        row._amCatKey = data.key
        if data.expanded then
          row.nameFS:SetText(string.format("▼ %s", data.name or data.key or "?"))
        else
          row.nameFS:SetText(string.format("▶ %s", data.name or data.key or "?"))
        end
        row.profFS:SetText("")
        row.countFS:SetText(tostring(data.count or 0))
        row.icon:SetTexture("Interface\\Buttons\\UI-MinusButton-UP")
      else
        local recipe = data.recipe
        row._amRowKind = "recipe"
        row.recipeId = recipe and recipe.recipeId
        row.profKey = recipe and recipe.profKey
        row.crafters = recipe and recipe.crafters
        row._amRecipeName = recipe and recipe.name
        row.nameFS:SetText(recipe and recipe.name or "")
        row.profFS:SetText((profMod and profMod.DisplayName and profMod.DisplayName(row.profKey)) or (row.profKey or ""))
        local n = #((recipe and recipe.crafters) or {})
        if n <= 1 then
          row.countFS:SetText(U.L("PROF_CRAFTER_COUNT_ONE"))
        else
          row.countFS:SetText(string.format(U.L("PROF_CRAFTER_COUNT"), n))
        end
        row.icon:SetTexture((recipe and recipe.icon) or "Interface\\Icons\\INV_Misc_QuestionMark")
      end
      T.ApplyRowChrome(row, idx, false)
      row:Show()
    else
      row:Hide()
    end
  end
end

-- Aggregate index into profession categories (unique crafters per category).
local function BuildSearchProfessionCategories(index, prof)
  local R = GR:GetModule("ProfRecipes")
  local byKey = {}
  for i = 1, #index do
    local row = index[i]
    local pk = row.profKey
    if type(pk) == "string" and not (R and R.IsGathering and R.IsGathering(pk)) then
      local cat = byKey[pk]
      if not cat then
        cat = { profKey = pk, recipeCount = 0, crafters = {}, _seen = {} }
        byKey[pk] = cat
      end
      cat.recipeCount = cat.recipeCount + 1
      local crafters = row.crafters or {}
      for ci = 1, #crafters do
        local name = crafters[ci]
        if name and not cat._seen[name] then
          cat._seen[name] = true
          cat.crafters[#cat.crafters + 1] = name
        end
      end
    end
  end

  local order, known = {}, {}
  local keys = (prof and prof.ProfessionKeys and prof.ProfessionKeys()) or {}
  for i = 1, #keys do
    local k = keys[i]
    if byKey[k] then
      order[#order + 1] = byKey[k]
      known[k] = true
    end
  end
  local extras = {}
  for k, cat in pairs(byKey) do
    if not known[k] then extras[#extras + 1] = cat end
  end
  table.sort(extras, function(a, b)
    local na = string.lower((prof and prof.DisplayName and prof.DisplayName(a.profKey)) or a.profKey or "")
    local nb = string.lower((prof and prof.DisplayName and prof.DisplayName(b.profKey)) or b.profKey or "")
    if na ~= nb then return na < nb end
    return tostring(a.profKey) < tostring(b.profKey)
  end)
  for i = 1, #extras do order[#order + 1] = extras[i] end
  for i = 1, #order do
    order[i]._seen = nil
    table.sort(order[i].crafters, function(a, b)
      return string.lower(tostring(a)) < string.lower(tostring(b))
    end)
  end
  return order
end

-- Members-overview profession filter only (recipe search uses categories + Back).
local function EnsureProfMenu(parent)
  if not profMenu then
    profMenu = CreateFrame("Frame", "AngryMurlocsProfMenu", parent)
    profMenu:SetFrameStrata("DIALOG")
    profMenu:SetSize(180, 280)
    T.ApplyPanelBackdrop(profMenu, T.BG)
    profMenu:Hide()
    profMenu:EnableMouse(true)
    -- No OnLeave auto-hide: hovering child buttons fires parent OnLeave and closes the menu.
    profMenu.buttons = {}

    local keys = { "" }
    local prof = GR:GetModule("Professions")
    local list = prof and prof.ProfessionKeys and prof.ProfessionKeys() or {}
    for i = 1, #list do keys[#keys + 1] = list[i] end

    local y = -4
    for i = 1, #keys do
      local key = keys[i]
      local b = CreateFrame("Button", nil, profMenu, "UIPanelButtonTemplate")
      b:SetSize(168, 18)
      b:SetPoint("TOPLEFT", 6, y)
      if key == "" then
        b:SetText(U.L("PROF_ALL"))
      else
        b:SetText((prof and prof.DisplayName and prof.DisplayName(key)) or key)
      end
      b._amKey = key
      b:SetScript("OnClick", function()
        profKeyFilter = key
        profPage = 1
        if profKeyBtn then profKeyBtn:SetText(ProfKeyLabel()) end
        HideProfMenu()
        UI:RefreshList()
      end)
      profMenu.buttons[i] = b
      y = y - 20
    end
    profMenu:SetHeight(math.abs(y) + 8)
  end
  return profMenu
end

local function UpdateSearchBackChrome()
  if not searchRecipeStatusFS then return end
  local refresh = searchHost and searchHost._amRefreshBtn
  local drilled = searchProfKey ~= ""
  if searchBackBtn then
    if drilled then searchBackBtn:Show() else searchBackBtn:Hide() end
  end
  searchRecipeStatusFS:ClearAllPoints()
  if drilled and searchBackBtn then
    searchRecipeStatusFS:SetPoint("LEFT", searchBackBtn, "RIGHT", 8, 0)
  else
    searchRecipeStatusFS:SetPoint("TOPLEFT", T.INSET, -28)
  end
  if refresh then
    searchRecipeStatusFS:SetPoint("RIGHT", refresh, "LEFT", -8, 0)
  end
end

local function EnsureWhisperMenu(parent)
  if whisperMenu then return whisperMenu end
  whisperMenu = CreateFrame("Frame", "AngryMurlocsWhisperMenu", parent)
  whisperMenu:SetFrameStrata("DIALOG")
  whisperMenu:SetSize(120, 28)
  T.ApplyPanelBackdrop(whisperMenu, T.BG)
  whisperMenu:Hide()
  local b = CreateFrame("Button", nil, whisperMenu, "UIPanelButtonTemplate")
  b:SetSize(108, 20)
  b:SetPoint("CENTER")
  b:SetText(U.L("PROF_WHISPER"))
  whisperMenu.btn = b
  b:SetScript("OnClick", function()
    local name = whisperMenu.targetName
    HideWhisperMenu()
    if not name or name == "" then return end
    U.OpenWhisper(U.ShortName(name))
  end)
  return whisperMenu
end

local function HideProfFilterPopup()
  local popup = membersHost and membersHost._amFilterPopup
  if popup and popup.Hide then
    popup:Hide()
  end
end

local function UpdateProfFilterStatus()
  local fs = membersHost and membersHost._amFilterStatus
  if not fs then return end
  local parts = {}
  if profMinSkill then
    parts[#parts + 1] = string.format(U.L("PROF_FILTER_STATUS_MIN"), profMinSkill)
  end
  if profActiveOnly then
    parts[#parts + 1] = U.L("PROF_FILTER_STATUS_ACTIVE")
  end
  if profSortBy and profSortBy ~= "online" then
    local sortLabel = U.L("PROF_SORT_NAME")
    parts[#parts + 1] = string.format(U.L("PROF_FILTER_STATUS_SORT"), sortLabel)
  end
  if #parts == 0 then
    fs:SetText("")
    fs:Hide()
  else
    fs:SetText(table.concat(parts, " · "))
    fs:Show()
  end
end

local function ResetProfFilters()
  profKeyFilter = ""
  profMinSkill = nil
  profActiveOnly = false
  profSortBy = "online"
  profPage = 1
  if filterBox then filterBox:SetText("") end
  if profMinBox then profMinBox:SetText("") end
  if profActiveCb then profActiveCb:SetChecked(false) end
  if profKeyBtn then profKeyBtn:SetText(ProfKeyLabel()) end
  HideProfFilterPopup()
  UpdateProfFilterStatus()
  UI:RefreshList()
end

local function MarkWorkshopNav()
  local active = workshopChrome.activeNav or "matching"
  for id, btn in pairs(workshopChrome.navBtns or {}) do
    local on = (id == active)
    btn._amNavActive = on
    if T and T.StyleNavRow then
      T.StyleNavRow(btn, on)
    end
  end
  if workshopChrome.titleFS then
    local key = "WORKSHOP_NAV_MATCHING"
    if active == "all_open" then key = "WORKSHOP_NAV_ALL_OPEN"
    elseif active == "mine" then key = "WORKSHOP_NAV_MINE"
    elseif active == "archive" then key = "WORKSHOP_NAV_ARCHIVE"
    elseif active == "members" then key = "PROF_SUB_MEMBERS"
    elseif active == "search" then key = "PROF_SUB_SEARCH"
    end
    workshopChrome.titleFS:SetText(U.L(key))
  end
end

-- Compat: old horizontal sub-tab chrome markers.
local function MarkProfSubTabs()
  MarkWorkshopNav()
end

local function SetWorkshopNavVisible(show)
  if workshopChrome.nav then
    if show then workshopChrome.nav:Show() else workshopChrome.nav:Hide() end
  end
  if workshopChrome.body then
    workshopChrome.body:ClearAllPoints()
    if show and workshopChrome.nav then
      local gap = (T and T.GAP) or 16
      workshopChrome.body:SetPoint("TOPLEFT", workshopChrome.nav, "TOPRIGHT", gap, 0)
      workshopChrome.body:SetPoint("BOTTOMRIGHT", 0, 0)
    else
      workshopChrome.body:SetPoint("TOPLEFT", 0, 0)
      workshopChrome.body:SetPoint("BOTTOMRIGHT", 0, 0)
    end
  end
end

function UI.SetWorkshopNavVisible(show)
  SetWorkshopNavVisible(show and true or false)
end

local function NavIdToSubFilter(navId)
  if navId == "members" then return "members", nil end
  if navId == "search" then return "search", nil end
  if navId == "all_open" then return "board", "all" end
  if navId == "mine" then return "board", "mine" end
  if navId == "archive" then return "board", "done" end
  return "board", "open" -- matching
end

local function SubFilterToNavId(subTab, filterId)
  if subTab == "members" then return "members" end
  if subTab == "search" then return "search" end
  if filterId == "all" then return "all_open" end
  if filterId == "mine" then return "mine" end
  if filterId == "done" then return "archive" end
  return "matching"
end

local function WorkshopUiBag()
  local scope = U.GetScopeDB and U.GetScopeDB()
  if not scope then return nil end
  if U.EnsureScopeTable then U.EnsureScopeTable(scope) end
  return scope.workshop and scope.workshop.ui
end

local function PersistProfSubTab(id)
  local uiBag = WorkshopUiBag()
  if uiBag then uiBag.lastSubTab = id end
end

--- Central workshop navigation. Explicit nav wins over saved filter snap.
-- opts.keepScroll: keep board scroll; opts.fromSnap: loading saved UI (do not reset scroll).
function UI:ShowWorkshopNav(navId, opts)
  opts = opts or {}
  local sub, filt = NavIdToSubFilter(navId)
  workshopChrome.activeNav = navId or "matching"
  if self.IsRecipeCatalogOpen and self:IsRecipeCatalogOpen() then
    self:CloseRecipeCatalog(false)
  end
  HideProfFilterPopup()
  HideProfMenu()
  HideWhisperMenu()
  SetWorkshopNavVisible(true)
  if filt and UI.SetWorkshopFilter then
    UI.SetWorkshopFilter(filt, {
      resetScroll = not opts.keepScroll and not opts.fromSnap,
      skipRefresh = true,
    })
  end
  profSubTab = sub
  PersistProfSubTab(sub)
  MarkWorkshopNav()
  self:RefreshProfSubTab()
end

local function SavedProfSubTab()
  local ui = WorkshopUiBag()
  local id = ui and ui.lastSubTab
  if id == "board" or id == "members" or id == "search" then return id end
  return nil
end

local function SplitPrimarySecondary(list)
  local primary = {}
  local secondary = {}
  local secKeys = { cook = true, aid = true, fish = true }
  for i = 1, #(list or {}) do
    local p = list[i]
    if p and p.key then
      if secKeys[p.key] then
        secondary[#secondary + 1] = p
      else
        primary[#primary + 1] = p
      end
    end
  end
  return primary, secondary
end

local function WireProfIconButton(btn, row)
  btn:RegisterForClicks("LeftButtonUp")
  btn:SetScript("OnEnter", function(self)
    T.RowHoverEnter(row)
    if not self.profKey or not row.fullName then return end
    local prof = GR:GetModule("Professions")
    local recipes = GR:GetModule("ProfRecipes")
    local label = (prof and prof.DisplayName and prof.DisplayName(self.profKey)) or self.profKey
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.skill then
      GameTooltip:AddLine(string.format(U.L("PROF_SKILL_SEP"), label, self.skill), 1, 1, 1)
    else
      GameTooltip:AddLine(label, 1, 1, 1)
    end
    local me = U.NormalizeName(U.PlayerName())
    local isSelf = row.fullName == me or U.IsSelfName(row.fullName)
    local status = recipes and recipes.GetStatus and recipes.GetStatus(row.fullName, self.profKey)
    if isSelf and status == "none" and recipes and not recipes.IsGathering(self.profKey) then
      GameTooltip:AddLine(string.format(U.L("PROF_RECIPE_NOT_SCANNED"), label), 1, 0.82, 0)
      GameTooltip:AddLine(U.L("PROF_RECIPE_OPEN_SKILL"), T.FRESH[1], T.FRESH[2], T.FRESH[3])
    else
      GameTooltip:AddLine(string.format(U.L("PROF_RECIPE_OPEN_TIP"), label), T.FRESH[1], T.FRESH[2], T.FRESH[3])
    end
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function()
    T.RowHoverLeave(row)
    GameTooltip_Hide()
  end)
  btn:SetScript("OnClick", function(self)
    if not row.fullName or not self.profKey then return end
    local recipes = GR:GetModule("ProfRecipes")
    local me = U.NormalizeName(U.PlayerName())
    local isSelf = row.fullName == me or U.IsSelfName(row.fullName)
    local status = recipes and recipes.GetStatus and recipes.GetStatus(row.fullName, self.profKey)
    if isSelf and status == "none" and recipes and recipes.TryOpenTradeSkillForKey
        and not recipes.IsGathering(self.profKey) then
      HideWhisperMenu()
      recipes:TryOpenTradeSkillForKey(self.profKey)
      return
    end
    if UI.OpenRecipeCatalog then
      HideWhisperMenu()
      UI:OpenRecipeCatalog(row.fullName, self.profKey)
    end
  end)
end

local function BuildProfPanel(parent)
  local navW = (T and T.NAV_W) or 130
  local navRowH = (T and T.NAV_ROW_H) or 30
  local navRowGap = (T and T.NAV_ROW_GAP) or 2
  local gap = (T and T.GAP) or 16

  workshopChrome.nav = CreateFrame("Frame", nil, parent)
  workshopChrome.nav:SetPoint("TOPLEFT", 0, 0)
  workshopChrome.nav:SetPoint("BOTTOMLEFT", 0, 0)
  workshopChrome.nav:SetWidth(navW)

  workshopChrome.body = CreateFrame("Frame", nil, parent)
  workshopChrome.body:SetPoint("TOPLEFT", workshopChrome.nav, "TOPRIGHT", gap, 0)
  workshopChrome.body:SetPoint("BOTTOMRIGHT", 0, 0)

  local navY = -4
  local function NavHeader(key)
    local h = workshopChrome.nav:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    h:SetPoint("TOPLEFT", 8, navY - 4)
    h:SetWidth(navW - 12)
    h:SetJustifyH("LEFT")
    h:SetText(U.L(key))
    if T and T.SetTextColor and T.MUTED then T.SetTextColor(h, T.MUTED) end
    navY = navY - 18
    return h
  end
  local function NavButton(id, key)
    local b = CreateFrame("Button", nil, workshopChrome.nav)
    b:SetSize(navW - 4, navRowH)
    b:SetPoint("TOPLEFT", 2, navY)
    b._amNavText = U.L(key)
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnClick", function()
      UI:ShowWorkshopNav(id)
    end)
    if T and T.WireNavRowHover then T.WireNavRowHover(b) end
    if T and T.StyleNavRow then T.StyleNavRow(b, false) end
    workshopChrome.navBtns[id] = b
    navY = navY - (navRowH + navRowGap)
    return b
  end
  NavHeader("WORKSHOP_NAV_SECTION_JOBS")
  NavButton("matching", "WORKSHOP_NAV_MATCHING")
  NavButton("all_open", "WORKSHOP_NAV_ALL_OPEN")
  NavButton("mine", "WORKSHOP_NAV_MINE")
  NavButton("archive", "WORKSHOP_NAV_ARCHIVE")
  navY = navY - 8
  NavHeader("WORKSHOP_NAV_SECTION_CRAFT")
  NavButton("members", "PROF_SUB_MEMBERS")
  NavButton("search", "PROF_SUB_SEARCH")

  workshopChrome.boardHost = CreateFrame("Frame", nil, workshopChrome.body)
  workshopChrome.boardHost:SetPoint("TOPLEFT", 0, 0)
  workshopChrome.boardHost:SetPoint("BOTTOMRIGHT", 0, 0)
  workshopChrome.boardHost:Hide()
  if UI.AttachWorkshopBoard then
    UI.AttachWorkshopBoard(workshopChrome.boardHost)
  end

  membersHost = CreateFrame("Frame", nil, workshopChrome.body)
  membersHost:SetPoint("TOPLEFT", 0, 0)
  membersHost:SetPoint("BOTTOMRIGHT", 0, 0)

  searchHost = CreateFrame("Frame", nil, workshopChrome.body)
  searchHost:SetPoint("TOPLEFT", 0, 0)
  searchHost:SetPoint("BOTTOMRIGHT", 0, 0)
  searchHost:Hide()

  -- ===== Members chrome =====
  local filterLabel = membersHost:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  filterLabel:SetPoint("TOPLEFT", T.INSET, -4)
  filterLabel:SetText(U.L("PROF_SEARCH"))

  filterBox = CreateFrame("EditBox", nil, membersHost, "InputBoxTemplate")
  filterBox:SetSize(140, 20)
  filterBox:SetPoint("LEFT", filterLabel, "RIGHT", 6, 0)
  filterBox:SetAutoFocus(false)
  filterBox:SetScript("OnTextChanged", function()
    profPage = 1
    UI:RefreshList()
  end)

  profKeyBtn = CreateFrame("Button", nil, membersHost, "UIPanelButtonTemplate")
  profKeyBtn:SetSize(120, 20)
  profKeyBtn:SetPoint("LEFT", filterBox, "RIGHT", T.INSET, 0)
  profKeyBtn:SetText(ProfKeyLabel())
  profKeyBtn:SetScript("OnClick", function(self)
    HideProfFilterPopup()
    local menu = EnsureProfMenu(parent)
    if menu:IsShown() then
      menu:Hide()
    else
      menu:ClearAllPoints()
      menu:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -2)
      menu:Show()
    end
  end)

  local profFilterBtn = CreateFrame("Button", nil, membersHost, "UIPanelButtonTemplate")
  profFilterBtn:SetSize(70, 20)
  profFilterBtn:SetPoint("LEFT", profKeyBtn, "RIGHT", T.INSET, 0)
  profFilterBtn:SetText(U.L("PROF_FILTER"))

  local refreshBtn = CreateFrame("Button", nil, membersHost, "UIPanelButtonTemplate")
  refreshBtn:SetSize(80, 20)
  refreshBtn:SetPoint("TOPRIGHT", -4, -2)
  refreshBtn:SetText(U.L("GENERAL_SYNC"))
  refreshBtn:SetScript("OnClick", function()
    UI:RunGuildDataSync()
    UI:RefreshList()
  end)
  UI:RegisterSyncButton(refreshBtn)

  -- Extra filters live in a dismissible popup (min skill / active-only / sort / reset).
  local profFilterPopup = CreateFrame("Frame", "AngryMurlocsProfFilterPopup", membersHost)
  profFilterPopup:SetSize(280, 118)
  profFilterPopup:SetPoint("TOPLEFT", profFilterBtn, "BOTTOMLEFT", 0, -2)
  profFilterPopup:SetFrameStrata("DIALOG")
  if T and T.ApplyPanelBackdrop then
    T.ApplyPanelBackdrop(profFilterPopup, T.BG)
  end
  profFilterPopup:Hide()
  membersHost._amFilterPopup = profFilterPopup
  profFilterBtn:SetScript("OnClick", function()
    if profFilterPopup:IsShown() then
      HideProfFilterPopup()
    else
      HideProfMenu()
      HideWhisperMenu()
      profFilterPopup:Show()
    end
  end)

  local minLabel = profFilterPopup:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  minLabel:SetPoint("TOPLEFT", 10, -12)
  minLabel:SetText(U.L("PROF_MIN_SKILL"))

  profMinBox = CreateFrame("EditBox", nil, profFilterPopup, "InputBoxTemplate")
  profMinBox:SetSize(48, 20)
  profMinBox:SetPoint("LEFT", minLabel, "RIGHT", 6, 0)
  profMinBox:SetAutoFocus(false)
  profMinBox:SetNumeric(true)
  profMinBox:SetScript("OnTextChanged", function(self)
    local t = self:GetText() or ""
    if t == "" then
      profMinSkill = nil
    else
      profMinSkill = tonumber(t)
    end
    profPage = 1
    UpdateProfFilterStatus()
    UI:RefreshList()
  end)

  profActiveCb = CreateFrame("CheckButton", nil, profFilterPopup, "UICheckButtonTemplate")
  profActiveCb:SetSize(24, 24)
  profActiveCb:SetPoint("TOPLEFT", 6, -38)
  profActiveCb:SetScript("OnClick", function(self)
    profActiveOnly = self:GetChecked() and true or false
    profPage = 1
    UpdateProfFilterStatus()
    UI:RefreshList()
  end)
  local activeLabel = profFilterPopup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  activeLabel:SetPoint("LEFT", profActiveCb, "RIGHT", 2, 0)
  activeLabel:SetWidth(230)
  activeLabel:SetJustifyH("LEFT")
  activeLabel:SetText(U.L("PROF_ACTIVE_ONLY"))

  profSortBtn = CreateFrame("Button", nil, profFilterPopup, "UIPanelButtonTemplate")
  profSortBtn:SetSize(160, 20)
  profSortBtn:SetPoint("TOPLEFT", 10, -68)
  profSortBtn:SetScript("OnClick", function()
    profSortBy = (profSortBy == "online") and "name" or "online"
    profPage = 1
    UpdateProfFilterStatus()
    UI:RefreshList()
  end)

  local resetBtn = CreateFrame("Button", nil, profFilterPopup, "UIPanelButtonTemplate")
  resetBtn:SetSize(90, 20)
  resetBtn:SetPoint("LEFT", profSortBtn, "RIGHT", 6, 0)
  resetBtn:SetText(U.L("PROF_FILTER_CLEAR"))
  resetBtn:SetScript("OnClick", ResetProfFilters)

  local profFilterStatusFS = membersHost:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  profFilterStatusFS:SetPoint("TOPLEFT", T.INSET, -28)
  profFilterStatusFS:SetPoint("RIGHT", membersHost, "RIGHT", -12, 0)
  profFilterStatusFS:SetJustifyH("LEFT")
  T.SetTextColor(profFilterStatusFS, T.MUTED)
  profFilterStatusFS:Hide()
  membersHost._amFilterStatus = profFilterStatusFS

  local nameHdr = membersHost:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  nameHdr:SetPoint("TOPLEFT", 8, -48)
  nameHdr:SetWidth(150)
  nameHdr:SetJustifyH("LEFT")
  nameHdr:SetText(U.L("COL_NAME"))
  T.SetTextColor(nameHdr, T.ACCENT)

  local profHdr = membersHost:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  profHdr:SetPoint("TOPLEFT", 162, -48)
  profHdr:SetText(U.L("TAB_PROF"))
  T.SetTextColor(profHdr, T.ACCENT)

  local scroll = CreateFrame("ScrollFrame", "AngryMurlocsProfMemberScroll", membersHost, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 4, -68)
  scroll:SetPoint("BOTTOMRIGHT", -24, 28)

  scrollChild = CreateFrame("Frame", nil, scroll)
  local memberListW = function()
    local w = membersHost and membersHost.GetWidth and membersHost:GetWidth() or 0
    local sb = (T and T.SCROLLBAR_W) or 24
    if w and w > 100 then return math.max(120, w - sb - 8) end
    return 462
  end
  scrollChild:SetSize(memberListW(), NUM_ROWS * ROW_H)
  scroll:SetScrollChild(scrollChild)
  membersHost._amListWidth = memberListW
  membersHost:HookScript("OnSizeChanged", function()
    local w = memberListW()
    if scrollChild then scrollChild:SetWidth(w) end
    for ri = 1, NUM_ROWS do
      if rows[ri] then rows[ri]:SetWidth(w) end
    end
  end)

  for i = 1, NUM_ROWS do
    local row = CreateFrame("Button", nil, scrollChild)
    row:SetSize(memberListW(), ROW_H)
    row:SetPoint("TOPLEFT", 0, -((i - 1) * ROW_H))
    row:RegisterForClicks("LeftButtonUp")
    row.nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.nameFS:SetPoint("LEFT", 4, 0)
    row.nameFS:SetWidth(150)
    row.nameFS:SetJustifyH("LEFT")
    if row.nameFS.SetWordWrap then row.nameFS:SetWordWrap(false) end

    row.primary = {}
    for s = 1, 2 do
      local slot = CreateFrame("Button", nil, row)
      slot:SetSize(PROF_SLOT_W, ROW_H)
      slot:SetPoint("LEFT", 158 + (s - 1) * (PROF_SLOT_W + 4), 0)
      slot.icon = slot:CreateTexture(nil, "ARTWORK")
      slot.icon:SetSize(PROF_ICON, PROF_ICON)
      slot.icon:SetPoint("LEFT", 2, 0)
      slot.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      slot.skillFS = slot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      slot.skillFS:SetPoint("LEFT", slot.icon, "RIGHT", 3, 0)
      slot.skillFS:SetWidth(64)
      slot.skillFS:SetJustifyH("LEFT")
      WireProfIconButton(slot, row)
      slot:Hide()
      row.primary[s] = slot
    end

    row.secondary = {}
    for s = 1, PROF_SEC_MAX do
      local slot = CreateFrame("Button", nil, row)
      slot:SetSize(PROF_ICON + 4, ROW_H)
      slot:SetPoint("LEFT", 158 + 2 * (PROF_SLOT_W + 4) + 8 + (s - 1) * (PROF_ICON + 6), 0)
      slot.icon = slot:CreateTexture(nil, "ARTWORK")
      slot.icon:SetSize(PROF_ICON, PROF_ICON)
      slot.icon:SetPoint("CENTER")
      slot.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      WireProfIconButton(slot, row)
      slot:Hide()
      row.secondary[s] = slot
    end

    row:SetScript("OnEnter", function(self)
      T.RowHoverEnter(self)
      if not self.fullName then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(self.fullName, 1, 1, 1)
      if self.online then
        GameTooltip:AddLine(U.L("PROF_ONLINE"), T.FRESH[1], T.FRESH[2], T.FRESH[3])
      else
        GameTooltip:AddLine(U.L("PROF_OFFLINE"), T.MUTED[1], T.MUTED[2], T.MUTED[3])
      end
      if self.tipProfs then
        GameTooltip:AddLine(self.tipProfs, T.TEXT[1], T.TEXT[2], T.TEXT[3], true)
      end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(self)
      T.RowHoverLeave(self)
      GameTooltip_Hide()
    end)
    row:SetScript("OnClick", function(self)
      if not self.fullName then return end
      local menu = EnsureWhisperMenu(parent)
      menu.targetName = self.fullName
      menu:ClearAllPoints()
      menu:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 40, 0)
      menu:Show()
    end)
    rows[i] = row
  end

  emptyText = membersHost:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  emptyText:SetPoint("CENTER", scroll, "CENTER", 0, 10)
  emptyText:SetText(U.L("PROF_EMPTY"))
  emptyText:Hide()

  emptyResetBtn = CreateFrame("Button", nil, membersHost, "UIPanelButtonTemplate")
  emptyResetBtn:SetSize(140, 20)
  emptyResetBtn:SetPoint("TOP", emptyText, "BOTTOM", 0, -8)
  emptyResetBtn:SetText(U.L("PROF_RESET"))
  emptyResetBtn:Hide()
  emptyResetBtn:SetScript("OnClick", ResetProfFilters)

  profPageText = membersHost:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  profPageText:SetPoint("BOTTOMLEFT", T.INSET, 8)
  profPageText:SetWidth(400)
  profPageText:SetJustifyH("LEFT")

  profPrevBtn = CreateFrame("Button", nil, membersHost, "UIPanelButtonTemplate")
  profPrevBtn:SetSize(24, 20)
  profPrevBtn:SetPoint("BOTTOMRIGHT", -56, 6)
  profPrevBtn:SetText("<")
  profPrevBtn:SetScript("OnClick", function()
    profPage = math.max(1, profPage - 1)
    UI:RefreshList()
  end)

  profNextBtn = CreateFrame("Button", nil, membersHost, "UIPanelButtonTemplate")
  profNextBtn:SetSize(24, 20)
  profNextBtn:SetPoint("LEFT", profPrevBtn, "RIGHT", 4, 0)
  profNextBtn:SetText(">")
  profNextBtn:SetScript("OnClick", function()
    profPage = profPage + 1
    UI:RefreshList()
  end)

  for i = #profMemberChrome, 1, -1 do profMemberChrome[i] = nil end
  profMemberChrome[#profMemberChrome + 1] = membersHost

  -- ===== Recipe search chrome =====
  -- Row 1: search label + box (categories replace profession dropdown).
  local sLabel = searchHost:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  sLabel:SetPoint("TOPLEFT", T.INSET, -4)
  sLabel:SetText(U.L("PROF_SEARCH_ITEM"))

  searchFilterBox = CreateFrame("EditBox", nil, searchHost, "InputBoxTemplate")
  searchFilterBox:SetSize(340, 20)
  searchFilterBox:SetPoint("LEFT", sLabel, "RIGHT", 6, 0)
  searchFilterBox:SetAutoFocus(false)
  searchFilterBox:SetScript("OnTextChanged", function()
    searchPage = 1
    ResetSearchScroll()
    UI:RefreshSearchList()
  end)

  -- Row 2: Back (when drilled) + coverage/status left, refresh right.
  local sRefresh = CreateFrame("Button", nil, searchHost, "UIPanelButtonTemplate")
  sRefresh:SetSize(180, 20)
  sRefresh:SetPoint("TOPRIGHT", -4, -26)
  sRefresh:SetText(U.L("PROF_RECIPE_DATA_REFRESH"))
  sRefresh:SetScript("OnClick", function()
    UI:RunRecipeDataRefresh()
  end)
  searchHost._amRefreshBtn = sRefresh

  searchBackBtn = CreateFrame("Button", nil, searchHost, "UIPanelButtonTemplate")
  searchBackBtn:SetSize(80, 20)
  searchBackBtn:SetPoint("TOPLEFT", T.INSET, -26)
  searchBackBtn:SetText(U.L("PROF_RECIPE_BACK"))
  searchBackBtn:Hide()
  searchBackBtn:SetScript("OnClick", function()
    searchProfKey = ""
    searchPage = 1
    searchCat.visibleRows = nil
    searchCat.scrollY = 0
    ResetSearchScroll()
    UI:RefreshSearchList()
  end)

  searchRecipeStatusFS = searchHost:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  searchRecipeStatusFS:SetJustifyH("LEFT")
  searchRecipeStatusFS:SetText("")
  UpdateSearchBackChrome()

  searchNameHdr = searchHost:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  searchNameHdr:SetPoint("TOPLEFT", 8, -54)
  searchNameHdr:SetWidth(260)
  searchNameHdr:SetJustifyH("LEFT")
  searchNameHdr:SetText(U.L("PROF_COL_RECIPE"))
  T.SetTextColor(searchNameHdr, T.ACCENT)

  searchProfHdr = searchHost:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  searchProfHdr:SetPoint("TOPLEFT", 280, -54)
  searchProfHdr:SetWidth(140)
  searchProfHdr:SetJustifyH("LEFT")
  searchProfHdr:SetText(U.L("PROF_COL_PROF"))
  T.SetTextColor(searchProfHdr, T.ACCENT)

  searchCraftHdr = searchHost:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  searchCraftHdr:SetPoint("TOPLEFT", 430, -54)
  searchCraftHdr:SetWidth(120)
  searchCraftHdr:SetJustifyH("RIGHT")
  searchCraftHdr:SetText(U.L("PROF_COL_CRAFTERS"))
  T.SetTextColor(searchCraftHdr, T.ACCENT)

  local sScroll = CreateFrame("ScrollFrame", "AngryMurlocsProfSearchScroll", searchHost, "UIPanelScrollFrameTemplate")
  sScroll:SetPoint("TOPLEFT", 4, -74)
  sScroll:SetPoint("BOTTOMRIGHT", -24, 28)
  local sChild = CreateFrame("Frame", nil, sScroll)
  local function searchListW()
    local w = searchHost and searchHost.GetWidth and searchHost:GetWidth() or 0
    local sb = (T and T.SCROLLBAR_W) or 24
    if w and w > 100 then return math.max(120, w - sb - 8) end
    return 462
  end
  sChild:SetSize(searchListW(), SEARCH_NUM_ROWS * SEARCH_ROW_H)
  searchHost:HookScript("OnSizeChanged", function()
    local w = searchListW()
    if sChild then sChild:SetWidth(w) end
    for ri = 1, SEARCH_NUM_ROWS do
      if searchRows[ri] then searchRows[ri]:SetWidth(w) end
    end
  end)
  sScroll:SetScrollChild(sChild)
  searchHost.scroll = sScroll
  searchHost.scrollChild = sChild
  sScroll:SetScript("OnVerticalScroll", function(self, offset)
    searchCat.scrollY = offset or 0
    if searchProfKey ~= "" and searchCat.visibleRows then
      local prof = GR:GetModule("Professions")
      searchCat.BindRows(prof)
    end
  end)

  for i = 1, SEARCH_NUM_ROWS do
    local row = CreateFrame("Button", nil, sChild)
    row:SetSize(searchListW(), SEARCH_ROW_H)
    row:SetPoint("TOPLEFT", 0, -((i - 1) * SEARCH_ROW_H))
    row:RegisterForClicks("LeftButtonUp")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 4, 0)
    row.nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.nameFS:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.nameFS:SetWidth(240)
    row.nameFS:SetJustifyH("LEFT")
    row.profFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.profFS:SetPoint("LEFT", 280, 0)
    row.profFS:SetWidth(140)
    row.profFS:SetJustifyH("LEFT")
    row.countFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.countFS:SetPoint("LEFT", 430, 0)
    row.countFS:SetWidth(120)
    row.countFS:SetJustifyH("RIGHT")
    row:SetScript("OnEnter", function(self)
      T.RowHoverEnter(self)
      if self._amRowKind == "category" then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.nameFS and self.nameFS:GetText() or "", 1, 1, 1)
        GameTooltip:Show()
        return
      end
      if self._amProfBrowseKey then
        local prof = GR:GetModule("Professions")
        local title = (prof and prof.DisplayName and prof.DisplayName(self._amProfBrowseKey)) or self._amProfBrowseKey
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title or "", 1, 1, 1)
        local rc = tonumber(self._amBrowseRecipeCount) or 0
        local cc = tonumber(self._amBrowseCrafterCount) or 0
        local recipeLine = rc == 1 and U.L("PROF_RECIPE_COUNT_ONE") or string.format(U.L("PROF_RECIPE_COUNT"), rc)
        local craftLine = cc == 1 and U.L("PROF_CRAFTER_COUNT_ONE") or string.format(U.L("PROF_CRAFTER_COUNT"), cc)
        GameTooltip:AddLine(recipeLine .. " · " .. craftLine, T.TEXT[1], T.TEXT[2], T.TEXT[3])
        GameTooltip:Show()
        return
      end
      if not self.recipeId then return end
      local R = GR:GetModule("ProfRecipes")
      if R and R.ShowRecipeResultTooltip then
        local meta = R.GetMeta and R.GetMeta(self.recipeId)
        local calc = R.ComputeCrafts and R.ComputeCrafts(1, meta and meta.qtyMin, meta and meta.qtyMax)
        local appendLines = {}
        if calc then
          if calc.mode == "fixed" then
            appendLines[#appendLines + 1] = string.format(U.L("PROF_RECIPE_YIELD_FIXED"), calc.crafts, calc.qtyPer, calc.yieldMin)
          elseif calc.mode == "range" then
            appendLines[#appendLines + 1] = string.format(U.L("PROF_RECIPE_YIELD_RANGE"), calc.crafts, calc.yieldMin or 0, calc.yieldMax or 0)
          else
            appendLines[#appendLines + 1] = string.format(U.L("PROF_RECIPE_YIELD_CRAFTS"), calc.crafts)
          end
        end
        if self.crafters then
          for ci = 1, #self.crafters do
            appendLines[#appendLines + 1] = U.ShortName(self.crafters[ci])
          end
        end
        local gen = R.BeginHover and R.BeginHover("recipe", self.recipeId, {
          owner = self,
          appendLines = appendLines,
          recipeId = self.recipeId,
        })
        self._amHoverGen = gen
        R.ShowRecipeResultTooltip(self, self.recipeId, nil, appendLines)
      else
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self._amRecipeName or "", 1, 1, 1)
        if self.crafters then
          for ci = 1, #self.crafters do
            GameTooltip:AddLine(U.ShortName(self.crafters[ci]), T.TEXT[1], T.TEXT[2], T.TEXT[3])
          end
        end
        GameTooltip:Show()
      end
    end)
    row:SetScript("OnLeave", function(self)
      T.RowHoverLeave(self)
      local R = GR:GetModule("ProfRecipes")
      if R and R.EndHover and self._amHoverGen then
        R.EndHover(self._amHoverGen)
        self._amHoverGen = nil
      elseif R and R.ClearHover then
        R.ClearHover()
      end
      GameTooltip_Hide()
    end)
    row:SetScript("OnClick", function(self)
      if self._amRowKind == "category" and self._amCatKey and searchProfKey ~= "" then
        local map = searchCat.GetExpanded(searchProfKey)
        if map[self._amCatKey] then
          map[self._amCatKey] = nil
        else
          map[self._amCatKey] = true
        end
        searchCat.CaptureScroll()
        UI:RefreshSearchList()
        return
      end
      if self._amProfBrowseKey then
        searchProfKey = self._amProfBrowseKey
        searchPage = 1
        searchCat.scrollY = 0
        ResetSearchScroll()
        UI:RefreshSearchList()
        return
      end
      if not self.recipeId or not self.profKey or not self.crafters then return end
      if UI.OpenRecipeDetail then
        UI:OpenRecipeDetail(self.recipeId, self.profKey, self.crafters)
      end
    end)
    searchRows[i] = row
  end

  searchEmptyText = searchHost:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  searchEmptyText:SetPoint("CENTER", sScroll, "CENTER", 0, 0)
  searchEmptyText:SetWidth(420)
  searchEmptyText:Hide()

  searchPageText = searchHost:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  searchPageText:SetPoint("BOTTOMLEFT", T.INSET, 8)
  searchPageText:SetWidth(400)
  searchPageText:SetJustifyH("LEFT")

  searchPrevBtn = CreateFrame("Button", nil, searchHost, "UIPanelButtonTemplate")
  searchPrevBtn:SetSize(24, 20)
  searchPrevBtn:SetPoint("BOTTOMRIGHT", -56, 6)
  searchPrevBtn:SetText("<")
  searchPrevBtn:SetScript("OnClick", function()
    searchPage = math.max(1, searchPage - 1)
    UI:RefreshSearchList()
  end)

  searchNextBtn = CreateFrame("Button", nil, searchHost, "UIPanelButtonTemplate")
  searchNextBtn:SetSize(24, 20)
  searchNextBtn:SetPoint("LEFT", searchPrevBtn, "RIGHT", 4, 0)
  searchNextBtn:SetText(">")
  searchNextBtn:SetScript("OnClick", function()
    searchPage = searchPage + 1
    UI:RefreshSearchList()
  end)

  for i = #profSearchChrome, 1, -1 do profSearchChrome[i] = nil end
  profSearchChrome[#profSearchChrome + 1] = searchHost

  MarkProfSubTabs()
end

local function BuildAdminPanel(parent)
  local hint = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  hint:SetPoint("TOPLEFT", 12, -12)
  hint:SetPoint("TOPRIGHT", -12, -12)
  hint:SetJustifyH("LEFT")
  hint:SetJustifyV("TOP")
  hint:SetText(U.L("ADMIN_PLACEHOLDER"))
end

local function EnsureFrame()
  if frame then return frame end

  frame = CreateFrame("Frame", "AngryMurlocsFrame", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(640, 460)
  GR.db.frames = GR.db.frames or {}
  GR.db.frames.main = GR.db.frames.main or {}
  U.MakeMovable(frame, {
    getPoint = MainPointGet,
    setPoint = MainPointSet,
    defaultFn = function(f) f:SetPoint("CENTER", UIParent, "CENTER", 0, 0) end,
  })
  frame:Hide()
  tinsert(UISpecialFrames, "AngryMurlocsFrame")
  frame:HookScript("OnHide", function()
    HideProfFilterPopup()
    HideProfMenu()
    HideWhisperMenu()
    local options = GR:GetModule("Options")
    if options and options.DismissOverlays then
      options:DismissOverlays()
    elseif options and options.EndLayoutEdit then
      options:EndLayoutEdit()
    end
  end)

  frame.TitleText:SetText(U.L("WINDOW_TITLE"))

  local tabH = (T and T.TAB_H) or 30
  local tabY = (T and T.TAB_Y) or -26
  local function TabBtn(id, labelKey, x, w)
    local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    b:SetSize(w or 85, tabH)
    b:SetPoint("TOPLEFT", x, tabY)
    b:SetText(U.L(labelKey))
    b:SetScript("OnClick", function()
      if activeTab == id then return end
      UI:ShowTab(id)
    end)
    tabBtns[id] = b
    return b
  end
  -- Overview · Guild Workshop · Wanted · Settings (~640 wide); fixed x positions
  TabBtn("general", "TAB_GENERAL", 10, 88)
  TabBtn("prof", "TAB_PROF", 102, 128)
  TabBtn("wanted", "TAB_WANTED", 234, 78)
  TabBtn("opt", "TAB_OPT", 316, 110)
  local adminBtn = TabBtn("admin", "TAB_ADMIN", 432, 70)
  adminBtn:Hide()

  generalPanel = MakeContentPanel(frame)
  profPanel = MakeContentPanel(frame)
  wantedPanel = MakeContentPanel(frame)
  optPanel = MakeContentPanel(frame)
  adminPanel = MakeContentPanel(frame)

  BuildGeneralPanel(generalPanel)
  BuildProfPanel(profPanel)
  BuildAdminPanel(adminPanel)
  if UI.AttachRecipePanel then
    UI:AttachRecipePanel(profPanel)
  end

  local wanted = GR:GetModule("Wanted")
  if wanted and wanted.AttachPanel then
    wanted:AttachPanel(wantedPanel)
  end

  local options = GR:GetModule("Options")
  if options and options.AttachPanel then
    options:AttachPanel(optPanel)
  end

  ApplyAdminTabButton()
  if T and T.StyleButtonsUnder then
    T.StyleButtonsUnder(frame)
  end
  frame:HookScript("OnShow", function(self)
    if T and T.StyleButtonsUnder then
      T.StyleButtonsUnder(self)
    end
  end)
  return frame
end

local function FormatProfs(list)
  if not list or #list == 0 then
    return "-", "-", "-", "", nil, nil, nil
  end
  local prof = GR:GetModule("Professions")
  local displayName = prof and prof.DisplayName
  local primary = {}
  local primaryKeys = {}
  local secondary = {}
  local secondaryKeys = {}
  local tip = {}
  local secKeys = { cook = true, aid = true, fish = true }
  for i = 1, #list do
    local p = list[i]
    local labelName = (displayName and p.key and displayName(p.key)) or p.name or p.key
    local label = string.format(U.L("PROF_SKILL_SEP"), labelName, tonumber(p.skill) or 0)
    tip[#tip + 1] = label
    if secKeys[p.key] then
      secondary[#secondary + 1] = label
      secondaryKeys[#secondaryKeys + 1] = p.key
    else
      primary[#primary + 1] = label
      primaryKeys[#primaryKeys + 1] = p.key
    end
  end
  return primary[1] or "-", primary[2] or "-",
    (#secondary > 0 and table.concat(secondary, ", ") or "-"),
    table.concat(tip, "\n"),
    primaryKeys[1], primaryKeys[2], secondaryKeys[1]
end

function UI:SetProfMemberListVisible(visible)
  -- Back-compat alias
  self:SetProfBaseListsVisible(visible)
end

function UI:SetProfBaseListsVisible(visible)
  if visible then
    SetWorkshopNavVisible(true)
    UpdateProfFilterStatus()
    self:RefreshProfSubTab()
  else
    HideProfFilterPopup()
    SetWorkshopNavVisible(false)
    if workshopChrome.boardHost then workshopChrome.boardHost:Hide() end
    if membersHost then membersHost:Hide() end
    if searchHost then searchHost:Hide() end
    if emptyText then emptyText:Hide() end
    if emptyResetBtn then emptyResetBtn:Hide() end
    if searchEmptyText then searchEmptyText:Hide() end
  end
end

function UI:CaptureProfNav()
  local memberScrollY = 0
  if scrollChild and scrollChild.GetParent then
    local sf = scrollChild:GetParent()
    if sf and sf.GetVerticalScroll then
      memberScrollY = sf:GetVerticalScroll() or 0
    end
  end
  local searchScrollY = 0
  if searchHost and searchHost.scroll and searchHost.scroll.GetVerticalScroll then
    searchScrollY = searchHost.scroll:GetVerticalScroll() or 0
  end
  profNavSnap = {
    subTab = profSubTab,
    filter = filterBox and filterBox:GetText() or "",
    profKey = profKeyFilter,
    minSkill = profMinSkill,
    activeOnly = profActiveOnly,
    sortBy = profSortBy,
    page = profPage,
    memberScrollY = memberScrollY,
    searchFilter = searchFilterBox and searchFilterBox:GetText() or "",
    searchProfKey = searchProfKey,
    searchPage = searchPage,
    searchScrollY = searchScrollY,
    searchCatScrollY = searchCat.scrollY,
    searchExpanded = (function()
      if searchProfKey == "" then return nil end
      local src = searchCat.GetExpanded(searchProfKey)
      local copy = {}
      for k, v in pairs(src) do copy[k] = v end
      return copy
    end)(),
  }
end

function UI:RestoreProfNav()
  local snap = profNavSnap
  if not snap then
    self:RefreshProfSubTab()
    return
  end
  profSubTab = snap.subTab or "members"
  profKeyFilter = snap.profKey or ""
  profMinSkill = snap.minSkill
  profActiveOnly = snap.activeOnly and true or false
  profSortBy = snap.sortBy or "online"
  profPage = snap.page or 1
  searchProfKey = snap.searchProfKey or ""
  searchPage = snap.searchPage or 1
  searchCat.scrollY = snap.searchCatScrollY or 0
  if searchProfKey ~= "" and type(snap.searchExpanded) == "table" then
    searchCat.expandedByProf[searchProfKey] = snap.searchExpanded
  end
  if filterBox then filterBox:SetText(snap.filter or "") end
  if profMinBox then
    if snap.minSkill then
      profMinBox:SetText(tostring(snap.minSkill))
    else
      profMinBox:SetText("")
    end
  end
  if profActiveCb then profActiveCb:SetChecked(profActiveOnly) end
  if profKeyBtn then profKeyBtn:SetText(ProfKeyLabel()) end
  if searchFilterBox then searchFilterBox:SetText(snap.searchFilter or "") end
  UpdateProfFilterStatus()
  self:RefreshProfSubTab()
  C_Timer.After(0, function()
    if snap.subTab == "search" then
      if searchHost and searchHost.scroll and searchHost.scroll.SetVerticalScroll then
        searchHost.scroll:SetVerticalScroll(snap.searchScrollY or 0)
      end
    else
      if scrollChild and scrollChild.GetParent then
        local sf = scrollChild:GetParent()
        if sf and sf.SetVerticalScroll then
          sf:SetVerticalScroll(snap.memberScrollY or 0)
        end
      end
    end
  end)
end

function UI:ShowProfSubTab(id)
  if id ~= "search" and id ~= "board" then id = "members" end
  -- Compat entry: map old sub-tab ids onto left-nav targets (keep saved board filter).
  local navId
  if id == "search" then
    navId = "search"
  elseif id == "members" then
    navId = "members"
  else
    local filt = (UI.GetWorkshopFilter and UI.GetWorkshopFilter()) or "open"
    navId = SubFilterToNavId("board", filt)
  end
  self:ShowWorkshopNav(navId, { keepScroll = true })
end

function UI:RefreshProfSubTab()
  MarkWorkshopNav()
  SetWorkshopNavVisible(true)
  local mode = profSubTab or "members"
  if workshopChrome.boardHost then workshopChrome.boardHost:Hide() end
  if membersHost then membersHost:Hide() end
  if searchHost then searchHost:Hide() end
  if mode == "search" then
    if searchHost then searchHost:Show() end
    self:RefreshSearchList()
  elseif mode == "board" then
    if workshopChrome.boardHost then workshopChrome.boardHost:Show() end
    if UI.ShowWorkshopBoard then UI.ShowWorkshopBoard() end
    if UI.RefreshWorkshopBoard then UI.RefreshWorkshopBoard() end
  else
    if membersHost then membersHost:Show() end
    self:RefreshList()
  end
end

function UI:CaptureWorkshopReturnCtx(kind)
  workshopReturnCtx = {
    kind = kind or "board",
    nav = workshopChrome.activeNav,
    subTab = profSubTab,
    searchText = searchFilterBox and searchFilterBox:GetText() or "",
    searchScrollY = searchCat and searchCat.scrollY or 0,
    searchProfKey = searchProfKey,
    boardScrollY = (UI.GetWorkshopScrollY and UI.GetWorkshopScrollY()) or 0,
    boardFilter = (UI.GetWorkshopFilter and UI.GetWorkshopFilter()) or "open",
  }
end

function UI:RestoreWorkshopReturnCtx()
  local ctx = workshopReturnCtx
  workshopReturnCtx = nil
  if not ctx then
    if UI.ShowWorkshopNav then UI:ShowWorkshopNav(workshopChrome.activeNav or "matching", { keepScroll = true }) end
    return
  end
  if ctx.kind == "general" then
    if UI.ShowTab then UI:ShowTab("general") end
    return
  end
  local nav = ctx.nav or SubFilterToNavId(ctx.subTab, ctx.boardFilter)
  if UI.ShowWorkshopNav then
    UI:ShowWorkshopNav(nav, { keepScroll = true, fromSnap = true })
  end
  if ctx.kind == "search" or nav == "search" then
    if searchFilterBox then searchFilterBox:SetText(ctx.searchText or "") end
    searchProfKey = ctx.searchProfKey or ""
    searchCat.scrollY = ctx.searchScrollY or 0
    if UI.RefreshSearchList then UI:RefreshSearchList() end
    if searchHost and searchHost.scroll and searchHost.scroll.SetVerticalScroll then
      searchHost.scroll:SetVerticalScroll(searchCat.scrollY or 0)
    end
  elseif ctx.kind == "board" or nav == "matching" or nav == "all_open" or nav == "mine" or nav == "archive" then
    if UI.SetWorkshopScrollY then UI.SetWorkshopScrollY(ctx.boardScrollY or 0) end
    if UI.RefreshWorkshopBoard then UI.RefreshWorkshopBoard() end
  end
end

function UI:SetSearchFilterText(text)
  if not searchFilterBox then return end
  searchFilterBox:SetText(text or "")
  searchPage = 1
  if ResetSearchScroll then ResetSearchScroll() end
  self:RefreshSearchList()
end

function UI:RefreshSearchList()
  if not frame or not self:IsTabShown("prof") then return end
  if self.IsRecipeCatalogOpen and self:IsRecipeCatalogOpen() then return end
  if (profSubTab or "members") ~= "search" then return end
  local R = GR:GetModule("ProfRecipes")
  local prof = GR:GetModule("Professions")

  -- Gathering is not recipe-capable; clear stale filter if somehow set.
  if searchProfKey ~= "" and R and R.IsGathering and R.IsGathering(searchProfKey) then
    searchProfKey = ""
  end

  UpdateSearchBackChrome()

  local index = (R and R.BuildGuildRecipeIndex and R.BuildGuildRecipeIndex()) or {}
  local q = TrimSearchQuery(searchFilterBox and searchFilterBox:GetText() or "")
  local browseCats = (q == "" and searchProfKey == "")

  if searchNameHdr and searchProfHdr and searchCraftHdr then
    if browseCats then
      searchNameHdr:SetText(U.L("PROF_COL_PROF"))
      searchProfHdr:SetText(U.L("PROF_COL_RECIPES"))
      searchCraftHdr:SetText(U.L("PROF_COL_CRAFTERS"))
    else
      searchNameHdr:SetText(U.L("PROF_COL_RECIPE"))
      searchProfHdr:SetText(U.L("PROF_COL_PROF"))
      searchCraftHdr:SetText(U.L("PROF_COL_CRAFTERS"))
    end
  end

  -- Profession drill-down: collapsible WoW recipe categories + scroll (no paging).
  local useRecipeCategories = (searchProfKey ~= "")
  if useRecipeCategories then
    if searchNameHdr then
      searchNameHdr:SetText(U.L("PROF_COL_RECIPE"))
      searchProfHdr:SetText(U.L("PROF_COL_PROF"))
      searchCraftHdr:SetText(U.L("PROF_COL_CRAFTERS"))
    end
    local rows = {}
    for i = 1, #index do
      local row = index[i]
      if row.profKey == searchProfKey then
        local meta = R.GetMeta and R.GetMeta(row.recipeId)
        local name = (meta and meta.name) or string.format(U.L("PROF_RECIPE_ID"), row.recipeId)
        local outputName = nil
        if q ~= "" and meta and meta.outputItemID and R.ResolveItemName then
          outputName = select(1, R.ResolveItemName(meta.outputItemID, nil))
        end
        local ok, rank = true, 1
        if R.MatchRecipeQuery then
          ok, rank = R.MatchRecipeQuery(q, {
            recipeId = row.recipeId,
            name = name,
            outputItemID = meta and meta.outputItemID,
            outputName = outputName,
          })
        end
        if ok then
          rows[#rows + 1] = {
            recipeId = row.recipeId,
            profKey = row.profKey,
            crafters = row.crafters,
            name = name,
            rank = rank or 1,
            icon = (meta and meta.icon) or (R.ResolveRecipeIcon and R.ResolveRecipeIcon(row.recipeId, meta)) or "Interface\\Icons\\INV_Misc_QuestionMark",
          }
        end
      end
    end
    local RC = GR.RecipeCategories
    local searching = q ~= ""
    local groups = {}
    if RC and RC.Group then
      groups = RC.Group(rows, function(row)
        if R.ResolveRecipeCategory then
          return R.ResolveRecipeCategory(row.recipeId, searchProfKey)
        end
        return "other", U.L("PROF_RECIPE_CAT_OTHER")
      end)
      if searching and RC.SortGroupRecipes then
        RC.SortGroupRecipes(groups, true)
      end
    end
    searchCat.visibleRows = (RC and RC.Flatten and RC.Flatten(groups, searchCat.GetExpanded(searchProfKey), searching)) or {}
    searchCat.recipeCount = #rows
    searchCat.categoryCount = #groups
    if R and R.EnsureCategoriesForIds and #rows > 0 then
      local catIds = {}
      for i = 1, #rows do catIds[i] = rows[i].recipeId end
      R.EnsureCategoriesForIds(catIds)
    end

    if searchRecipeStatusFS and R then
      ApplyStickyOrCoverageStatus()
    end
    if searchPageText then
      if searchCat.recipeCount > 0 then
        searchPageText:SetText(string.format(U.L("PROF_RECIPE_CAT_FOOTER"), searchCat.recipeCount, searchCat.categoryCount))
      else
        searchPageText:SetText("")
      end
    end
    if searchPrevBtn then searchPrevBtn:Hide() end
    if searchNextBtn then searchNextBtn:Hide() end

    if searchCat.recipeCount == 0 then
      searchEmptyText:Show()
      if #index == 0 then
        searchEmptyText:SetText(U.L("PROF_SEARCH_EMPTY"))
      else
        searchEmptyText:SetText(U.L("PROF_SEARCH_NO_MATCH"))
      end
    else
      searchEmptyText:Hide()
    end

    searchCat.CaptureScroll()
    searchCat.BindRows(prof)
    return
  end

  searchCat.visibleRows = nil
  if searchPrevBtn then searchPrevBtn:Show() end
  if searchNextBtn then searchNextBtn:Show() end

  local filtered = {}
  if browseCats then
    filtered = BuildSearchProfessionCategories(index, prof)
  else
    for i = 1, #index do
      local row = index[i]
      local meta = R.GetMeta and R.GetMeta(row.recipeId)
      local name = (meta and meta.name) or string.format(U.L("PROF_RECIPE_ID"), row.recipeId)
      local outputName = nil
      if q ~= "" and meta and meta.outputItemID and R.ResolveItemName then
        outputName = select(1, R.ResolveItemName(meta.outputItemID, nil))
      end
      local ok, rank = true, 1
      if R.MatchRecipeQuery then
        ok, rank = R.MatchRecipeQuery(q, {
          recipeId = row.recipeId,
          name = name,
          outputItemID = meta and meta.outputItemID,
          outputName = outputName,
        })
      end
      if ok then
        filtered[#filtered + 1] = {
          recipeId = row.recipeId,
          profKey = row.profKey,
          crafters = row.crafters,
          name = name,
          rank = rank or 1,
          icon = (meta and meta.icon) or (R.ResolveRecipeIcon and R.ResolveRecipeIcon(row.recipeId, meta)) or "Interface\\Icons\\INV_Misc_QuestionMark",
        }
      end
    end
    table.sort(filtered, function(a, b)
      if a.rank ~= b.rank then return a.rank < b.rank end
      local na = string.lower(a.name or "")
      local nb = string.lower(b.name or "")
      if na ~= nb then return na < nb end
      return (a.recipeId or 0) < (b.recipeId or 0)
    end)
    if R and R.EnsureCategoriesForIds and #filtered > 0 then
      local catIds = {}
      for i = 1, #filtered do catIds[i] = filtered[i].recipeId end
      R.EnsureCategoriesForIds(catIds)
    end
  end

  local total = #filtered
  local pages = math.max(1, math.ceil(total / SEARCH_NUM_ROWS))
  if searchPage > pages then searchPage = pages end
  if searchPage < 1 then searchPage = 1 end
  local first = (searchPage - 1) * SEARCH_NUM_ROWS + 1
  local last = math.min(total, searchPage * SEARCH_NUM_ROWS)

  if searchRecipeStatusFS and R then
    ApplyStickyOrCoverageStatus()
  end

  if searchPageText then
    if total == 0 then
      searchPageText:SetText("")
    else
      searchPageText:SetText(string.format(U.L("PROF_PAGE_RANGE"), first, last, total, searchPage, pages))
    end
  end
  if searchPrevBtn then
    if searchPage <= 1 then searchPrevBtn:Disable() else searchPrevBtn:Enable() end
  end
  if searchNextBtn then
    if searchPage >= pages then searchNextBtn:Disable() else searchNextBtn:Enable() end
  end

  if searchHost and searchHost.scrollChild then
    searchHost.scrollChild:SetHeight(math.max(last - first + 1, 1) * SEARCH_ROW_H)
  end

  if total == 0 then
    searchEmptyText:Show()
    if #index == 0 then
      searchEmptyText:SetText(U.L("PROF_SEARCH_EMPTY"))
    else
      searchEmptyText:SetText(U.L("PROF_SEARCH_NO_MATCH"))
    end
  else
    searchEmptyText:Hide()
  end

  for i = 1, SEARCH_NUM_ROWS do
    local row = searchRows[i]
    ClearSearchRow(row)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -((i - 1) * SEARCH_ROW_H))
    local data = filtered[first + i - 1]
    if data and (first + i - 1) <= last then
      if browseCats then
        row._amProfBrowseKey = data.profKey
        row._amBrowseRecipeCount = data.recipeCount
        row._amBrowseCrafterCount = #(data.crafters or {})
        row.nameFS:SetText((prof and prof.DisplayName and prof.DisplayName(data.profKey)) or data.profKey)
        local rc = data.recipeCount or 0
        if rc == 1 then
          row.profFS:SetText(U.L("PROF_RECIPE_COUNT_ONE"))
        else
          row.profFS:SetText(string.format(U.L("PROF_RECIPE_COUNT"), rc))
        end
        local n = #(data.crafters or {})
        if n <= 1 then
          row.countFS:SetText(U.L("PROF_CRAFTER_COUNT_ONE"))
        else
          row.countFS:SetText(string.format(U.L("PROF_CRAFTER_COUNT"), n))
        end
        row.icon:SetTexture((prof and prof.IconPath and prof.IconPath(data.profKey)) or "Interface\\Icons\\INV_Misc_QuestionMark")
      else
        row.recipeId = data.recipeId
        row.profKey = data.profKey
        row.crafters = data.crafters
        row._amRecipeName = data.name
        row.nameFS:SetText(data.name)
        row.profFS:SetText((prof and prof.DisplayName and prof.DisplayName(data.profKey)) or data.profKey)
        local n = #(data.crafters or {})
        if n <= 1 then
          row.countFS:SetText(U.L("PROF_CRAFTER_COUNT_ONE"))
        else
          row.countFS:SetText(string.format(U.L("PROF_CRAFTER_COUNT"), n))
        end
        row.icon:SetTexture(data.icon)
      end
      T.ApplyRowChrome(row, i, false)
      row:Show()
    else
      row:Hide()
    end
  end
end

-- Test helper for profession-scoped category flatten (no frame required beyond module load).
function UI._TestBuildGuildProfCategoryRows(profKey, filter, expandedMap)
  local R = GR:GetModule("ProfRecipes")
  local index = (R and R.BuildGuildRecipeIndex and R.BuildGuildRecipeIndex()) or {}
  local q = TrimSearchQuery(filter or "")
  local rows = {}
  for i = 1, #index do
    local row = index[i]
    if row.profKey == profKey then
      local meta = R.GetMeta and R.GetMeta(row.recipeId)
      local name = (meta and meta.name) or string.format(U.L("PROF_RECIPE_ID"), row.recipeId)
      local ok, rank = true, 1
      if R.MatchRecipeQuery then
        ok, rank = R.MatchRecipeQuery(q, {
          recipeId = row.recipeId,
          name = name,
          outputItemID = meta and meta.outputItemID,
        })
      end
      if ok then
        rows[#rows + 1] = {
          recipeId = row.recipeId,
          profKey = row.profKey,
          crafters = row.crafters,
          name = name,
          rank = rank or 1,
        }
      end
    end
  end
  local RC = GR.RecipeCategories
  local searching = q ~= ""
  local groups = RC and RC.Group and RC.Group(rows, function(row)
    return R.ResolveRecipeCategory(row.recipeId, profKey)
  end) or {}
  if searching and RC and RC.SortGroupRecipes then
    RC.SortGroupRecipes(groups, true)
  end
  local flat = RC and RC.Flatten and RC.Flatten(groups, expandedMap or {}, searching) or {}
  return flat, #rows, #groups
end

function UI:GetFrame()
  return EnsureFrame()
end

function UI:IsMainWindowShown()
  return frame and frame:IsShown() and true or false
end

function UI:IsTabShown(id)
  return frame and frame:IsShown() and activeTab == id
end

function UI:GetActiveTab()
  return activeTab
end

function UI:RefreshAdminTabVisibility()
  if not frame then return end
  ApplyAdminTabButton()
  if activeTab == "admin" and not CanShowAdminTab() then
    self:ShowTab("general")
  else
    UpdateTabButtons()
  end
end

function UI:ShowTab(id)
  if IsInCombat() then return end
  EnsureFrame()
  if id == "admin" and not CanShowAdminTab() then
    id = "general"
  elseif id ~= "general" and id ~= "prof" and id ~= "wanted"
      and id ~= "opt" and id ~= "admin" then
    id = "general"
  end
  if id ~= "prof" and self.IsRecipeCatalogOpen and self:IsRecipeCatalogOpen() then
    self:CloseRecipeCatalog()
  end
  activeTab = id
  HideProfFilterPopup()
  HideProfMenu()
  HideWhisperMenu()
  if id ~= "opt" then
    local options = GR:GetModule("Options")
    if options and options.DismissOverlays then
      options:DismissOverlays()
    elseif options and options.EndLayoutEdit then
      options:EndLayoutEdit()
    end
  end

  if generalPanel then
    if id == "general" then generalPanel:Show() else generalPanel:Hide() end
  end
  if profPanel then
    if id == "prof" then profPanel:Show() else profPanel:Hide() end
  end
  if wantedPanel then
    if id == "wanted" then wantedPanel:Show() else wantedPanel:Hide() end
  end
  if optPanel then
    if id == "opt" then optPanel:Show() else optPanel:Hide() end
  end
  if adminPanel then
    if id == "admin" then adminPanel:Show() else adminPanel:Hide() end
  end

  UpdateTabButtons()

  local titleKey = TAB_TITLES[id]
  if titleKey then
    frame.TitleText:SetText(U.L("WINDOW_TITLE") .. " — " .. U.L(titleKey))
  else
    frame.TitleText:SetText(U.L("WINDOW_TITLE"))
  end

  frame:Show()

  if id == "general" then
    self:RefreshGeneral()
    UI._workshopDirty = false
  elseif id == "prof" then
    local prof = GR:GetModule("Professions")
    if prof then
      if prof.ClearEmptyRemoteStubs then prof:ClearEmptyRemoteStubs() end
      prof:Broadcast(false)
      prof:RequestAll()
    end
    -- Restore last workshop nav from snap (sub-tab + board filter).
    if self.IsRecipeCatalogOpen and self:IsRecipeCatalogOpen() then
      self:RefreshRecipeCatalog()
    else
      local sub = SavedProfSubTab() or "board"
      local filt = (UI.GetWorkshopFilter and UI.GetWorkshopFilter()) or "open"
      if UI.LoadWorkshopUiSnap then UI.LoadWorkshopUiSnap() end
      filt = (UI.GetWorkshopFilter and UI.GetWorkshopFilter()) or filt
      local navId = SubFilterToNavId(sub, filt)
      self:ShowWorkshopNav(navId, { fromSnap = true, keepScroll = true })
    end
    UI._workshopDirty = false
  elseif id == "wanted" then
    local wanted = GR:GetModule("Wanted")
    if wanted and wanted.Refresh then
      wanted:Refresh()
    end
  elseif id == "opt" then
    if optPanel then
      optPanel:Hide()
      optPanel:Show()
    end
  end
end

-- Class for name coloring: cached on entry, else Positions (exact / fuzzy), then persist.
local function ResolveProfClass(name, entry)
  if entry and entry.classFile then
    return entry.classFile
  end
  local pos = GR:GetModule("Positions")
  if not pos then return nil end
  local p = pos.Get and pos:Get(name)
  if p and p.classFile then
    if entry then entry.classFile = p.classFile end
    return p.classFile
  end
  local pc = pos.GetCache and pos:GetCache()
  if type(pc) == "table" then
    local short = string.lower(U.ShortName(name) or "")
    for pname, pdata in pairs(pc) do
      if pdata and pdata.classFile then
        if U.SameCharacter(pname, name)
            or string.lower(U.ShortName(pname) or "") == short then
          if entry then entry.classFile = pdata.classFile end
          return pdata.classFile
        end
      end
    end
  end
  return nil
end

function UI:RefreshList()
  if not frame or not self:IsTabShown("prof") then return end
  if self.IsRecipeCatalogOpen and self:IsRecipeCatalogOpen() then
    return
  end
  if (profSubTab or "members") ~= "members" then return end
  local prof = GR:GetModule("Professions")
  local cache = prof and prof:GetAll() or {}
  local filter = filterBox and filterBox:GetText() or ""
  local hasFilters = (filter ~= "") or (profKeyFilter ~= "") or (profMinSkill ~= nil) or profActiveOnly

  local me = U.NormalizeName(U.PlayerName())
  local names = {}
  local totalCache = 0
  local function profListScore(list)
    if type(list) ~= "table" then return 0, 0 end
    local n, sum = 0, 0
    for i = 1, #list do
      local row = list[i]
      if type(row) == "table" then
        n = n + 1
        sum = sum + (tonumber(row.skill) or 0)
      end
    end
    return n, sum
  end
  -- Defense: one row per CharIdentity if the cache still holds alias keys.
  local bestById = {}
  for name, entry in pairs(cache) do
    totalCache = totalCache + 1
    if not (U.IsSelfName(name) and name ~= me) then
      local id = (U.CharIdentity and U.CharIdentity(name)) or name
      local prevName = bestById[id]
      if not prevName then
        bestById[id] = name
      else
        local prev = cache[prevName]
        local pt, nt = tonumber(prev and prev.time) or 0, tonumber(entry and entry.time) or 0
        local pn, ps = profListScore(prev and prev.list)
        local nn, ns = profListScore(entry and entry.list)
        if (me and name == me)
            or nt > pt
            or (nt == pt and (nn > pn or (nn == pn and ns > ps))) then
          bestById[id] = name
        end
      end
    end
  end
  local onlineByName = {}
  local function OnlineCached(name)
    local hit = onlineByName[name]
    if hit == nil then
      hit = IsProfOnline(name, me) and true or false
      onlineByName[name] = hit
    end
    return hit
  end
  for _, name in pairs(bestById) do
    local entry = cache[name]
    if UI.MatchesProfessionFilter(name, entry, {
      text = filter,
      profKey = profKeyFilter,
      minSkill = profMinSkill,
      activeOnly = profActiveOnly,
      me = me,
      isOnline = OnlineCached,
    }) then
      names[#names + 1] = name
    end
  end
  -- Online flags are already filled. The comparator must not scan peers.
  table.sort(names, function(a, b)
    if profSortBy == "online" then
      local oa, ob = OnlineCached(a), OnlineCached(b)
      if oa ~= ob then return oa end
    end
    return string.lower(U.ShortName(a)) < string.lower(U.ShortName(b))
  end)

  local total = #names
  local pages = math.max(1, math.ceil(total / NUM_ROWS))
  if profPage > pages then profPage = pages end
  if profPage < 1 then profPage = 1 end
  local first = (profPage - 1) * NUM_ROWS + 1
  local last = math.min(total, profPage * NUM_ROWS)

  if profSortBtn then
    if profSortBtn then
      profSortBtn:SetText(profSortBy == "online" and U.L("PROF_SORT_ONLINE") or U.L("PROF_SORT_NAME"))
    end
    UpdateProfFilterStatus()
  end
  if profPageText then
    if total == 0 then
      profPageText:SetText("")
    else
      profPageText:SetText(string.format(U.L("PROF_PAGE_RANGE"), first, last, total, profPage, pages))
    end
  end
  if profPrevBtn then
    if profPage <= 1 then profPrevBtn:Disable() else profPrevBtn:Enable() end
  end
  if profNextBtn then
    if profPage >= pages then profNextBtn:Disable() else profNextBtn:Enable() end
  end

  if total == 0 then
    emptyText:Show()
    if totalCache == 0 then
      emptyText:SetText(U.L("PROF_EMPTY"))
      emptyResetBtn:Hide()
    else
      emptyText:SetText(U.L("PROF_EMPTY_FILTER"))
      if hasFilters then emptyResetBtn:Show() else emptyResetBtn:Hide() end
    end
  else
    emptyText:Hide()
    emptyResetBtn:Hide()
  end

  if scrollChild then
    scrollChild:SetHeight(math.max(last - first + 1, 1) * ROW_H)
  end

  for i = 1, NUM_ROWS do
    local name = names[first + i - 1]
    if name and (first + i - 1) <= last then
      local entry = cache[name]
      local _, _, _, tip = FormatProfs(entry.list)
      local primary, secondary = SplitPrimarySecondary(entry.list)
      local online = OnlineCached(name)
      local short = U.ShortName(name)
      if name == me or U.IsSelfName(name) then
        short = U.ShortName(me) .. " (" .. U.L("YOU") .. ")"
      end
      local mark = online and "*" or "·"
      short = mark .. " " .. short
      local classFile = ResolveProfClass(name, entry)
      local r, g, b = U.ClassColor(classFile)
      rows[i].fullName = name
      rows[i].online = online
      rows[i].tipProfs = tip
      T.ApplyRowChrome(rows[i], i, false)
      if rows[i].nameFS then
        local sn = short
        if #sn > 22 then sn = sn:sub(1, 21) .. "..." end
        rows[i].nameFS:SetText(sn)
        rows[i].nameFS:SetTextColor(r, g, b)
      end
      for s = 1, 2 do
        local slot = rows[i].primary and rows[i].primary[s]
        local p = primary[s]
        if slot then
          if p and p.key then
            slot.profKey = p.key
            slot.skill = tonumber(p.skill) or 0
            slot.icon:SetTexture((prof and prof.IconPath and prof.IconPath(p.key)) or "Interface\\Icons\\INV_Misc_QuestionMark")
            slot.skillFS:SetText(tostring(slot.skill))
            slot:Show()
          else
            slot.profKey = nil
            slot.skill = nil
            slot:Hide()
          end
        end
      end
      for s = 1, PROF_SEC_MAX do
        local slot = rows[i].secondary and rows[i].secondary[s]
        local p = secondary[s]
        if slot then
          if p and p.key then
            slot.profKey = p.key
            slot.skill = tonumber(p.skill) or 0
            slot.icon:SetTexture((prof and prof.IconPath and prof.IconPath(p.key)) or "Interface\\Icons\\INV_Misc_QuestionMark")
            slot:Show()
          else
            slot.profKey = nil
            slot.skill = nil
            slot:Hide()
          end
        end
      end
      rows[i]:Show()
    else
      rows[i].fullName = nil
      rows[i].online = nil
      rows[i].tipProfs = nil
      if rows[i].primary then
        for s = 1, 2 do
          if rows[i].primary[s] then
            rows[i].primary[s].profKey = nil
            rows[i].primary[s]:Hide()
          end
        end
      end
      if rows[i].secondary then
        for s = 1, PROF_SEC_MAX do
          if rows[i].secondary[s] then
            rows[i].secondary[s].profKey = nil
            rows[i].secondary[s]:Hide()
          end
        end
      end
      rows[i]:Hide()
    end
  end
end

function UI:Toggle()
  EnsureFrame()
  if frame:IsShown() then
    frame:Hide()
  elseif not IsInCombat() then
    self:ShowTab(activeTab or "general")
  end
end

function UI:ShowProf()
  self:ShowTab("prof")
end

function UI:OnEnable()
  if self.enabled then return end
  self.enabled = true

  local function RefreshAdminAccess()
    UI:RefreshAdminTabVisibility()
  end
  GR:BindMessage(self, "GUILD_UPDATE", function()
    searchCat.expandedByProf = {}
    searchCat.visibleRows = nil
    searchCat.scrollY = 0
    searchProfKey = ""
    InvalidateGenWantedCache()
    RefreshAdminAccess()
    if UI:IsTabShown("general") then
      ScheduleGeneralPosRefresh()
    end
    if UI:IsTabShown("prof") or UI:IsTabShown("wanted") then
      ScheduleProfViewRefresh()
    end
    if UI:IsTabShown("wanted") and UI.RefreshWanted then
      UI:RefreshWanted()
    elseif UI:IsTabShown("general") and UI.RefreshGeneral then
      UI:RefreshGeneral()
    end
  end)

  GR:BindMessage(self, "PROF_RECIPE_CATEGORY_CHANGED", function()
    ScheduleProfViewRefresh()
  end)

  if not adminEvents then
    adminEvents = CreateFrame("Frame")
    adminEvents:SetScript("OnEvent", RefreshAdminAccess)
  end
  U.SafeRegisterEvent(adminEvents, "GUILD_ROSTER_UPDATE")
  U.SafeRegisterEvent(adminEvents, "GUILD_RANKS_UPDATE")
  U.SafeRegisterEvent(adminEvents, "GUILD_RANKS_UPDATE_ACTIVE_PLAYER")
  RefreshAdminAccess()

  if not combatEvents then
    combatEvents = CreateFrame("Frame")
    combatEvents:SetScript("OnEvent", function()
      if frame and frame:IsShown() then
        frame:Hide()
      end
    end)
  end
  self._combatFrame = combatEvents
  U.SafeRegisterEvent(combatEvents, "PLAYER_REGEN_DISABLED")

  -- Stacked with ProfRecipePanel handlers (BindMessage appends). Catalog-closed
  -- panel early-return must not prevent search/members refresh.
  GR:BindMessage(self, "PROF_CACHE_CHANGED", function()
    ScheduleProfViewRefresh()
  end)
  GR:BindMessage(self, "PROF_RECIPES_CHANGED", function()
    ScheduleProfViewRefresh()
  end)
  GR:BindMessage(self, "PROF_RECIPE_META_CHANGED", function()
    ScheduleProfViewRefresh()
  end)
  GR:BindMessage(self, "PROF_RECIPE_REFRESH_STATUS", function(_, status, members, catalogs)
    UI:UpdateRecipeDataRefreshStatus(status, members, catalogs)
  end)

  GR:BindMessage(self, "POS_CACHE_CHANGED", function(_, sender)
    if UI:IsTabShown("general") then
      ScheduleGeneralPosRefresh()
    end
    if sender and ProfOnlineChanged(sender) and UI:IsTabShown("prof") then
      ScheduleProfViewRefresh()
    end
  end)
  GR:BindMessage(self, "POS_REMOVED", function()
    if UI:IsTabShown("general") then
      ScheduleGeneralPosRefresh()
    end
  end)
  GR:BindMessage(self, "POS_CACHE_CLEARED", function()
    InvalidateGenWantedCache()
    if UI:IsTabShown("general") then
      ScheduleGeneralPosRefresh()
    end
  end)
  GR:BindMessage(self, "SHARE_POS_CHANGED", function()
    if UI:IsTabShown("general") then
      UI:RefreshGeneral()
    end
  end)
  GR:BindMessage(self, "MAP_SETTINGS_CHANGED", function()
    if UI:IsTabShown("general") then
      UI:RefreshGeneral()
    end
  end)

  GR:BindMessage(self, "SIGHT_APPLIED", function(_, target, zone, reporter)
    PushActivity({
      kind = "sight",
      player = target or "?",
      zone = zone,
      reporter = reporter,
      at = U.WallTime(),
    })
  end)

  GR:BindMessage(self, "DEATH_UPDATE", function(_, victim, data)
    if U.IsSelfName(victim) then return end
    data = data or {}
    PushActivity({
      kind = "death",
      player = victim or "?",
      at = U.WallTime(),
      eventId = data.eventId,
      zone = data.zone,
    })
  end)

  GR:BindMessage(self, "LVL_UPDATE", function(_, sender, level)
    if U.IsSelfName(sender) then return end
    PushActivity({ kind = "lvl", player = sender or "?", level = tonumber(level) or 0, at = U.WallTime() })
  end)

  GR:BindMessage(self, "WANTED_KILL", function(_, killer, origin, level, kind)
    PushActivity({
      kind = kind == "own" and "wanted_own" or "wanted",
      player = killer or "?",
      origin = origin,
      level = tonumber(level) or 0,
      at = U.WallTime(),
    })
  end)

  local function RefreshGeneralIfShown()
    InvalidateGenWantedCache()
    if UI:IsTabShown("general") then
      UI:RefreshGeneral()
    end
  end
  GR:BindMessage(self, "SYNC_STATUS", function()
    UI:UpdateSyncButtons()
    if UI:IsTabShown("general") then
      ApplySyncText(WantedModule())
    end
  end)
  GR:BindMessage(self, "WANTED_CHANGED", RefreshGeneralIfShown)
  GR:BindMessage(self, "PRIVACY_CHANGED", function()
    if not UI:IsTabShown("general") then return end
    if gen.detailsShares and GR.db and GR.db.privacy then
      local p = GR.db.privacy
      gen.detailsShares:SetText(string.format(U.L("GENERAL_SHARES"),
        OnOffLabel(p.sharePosition), OnOffLabel(p.shareDeath), OnOffLabel(p.shareProfessions),
        OnOffLabel(p.shareSightings ~= false), OnOffLabel(p.shareLevelUp)))
    end
    ApplyPrivacyButtons()
    UI:UpdateSyncButtons()
  end)
  local workshopOverviewPending = false
  GR:BindMessage(self, "WORKSHOP_CHANGED", function()
    if not frame or not frame:IsShown() then
      UI._workshopDirty = true
      return
    end
    if not UI:IsTabShown("general") then
      UI._workshopDirty = true
      return
    end
    if workshopOverviewPending then return end
    workshopOverviewPending = true
    C_Timer.After(0.1, function()
      workshopOverviewPending = false
      if not UI:IsTabShown("general") then
        UI._workshopDirty = true
        return
      end
      UI._workshopDirty = false
      ApplyGuildJobCards()
      ApplyForYouCards()
      LayoutOverviewSections()
    end)
  end)
end

function UI:OnDisable()
  if not self.enabled then return end
  self.enabled = false
  GR:UnbindMessages(self)
  if adminEvents then
    adminEvents:UnregisterAllEvents()
  end
  GR:ReleaseEventFrame(self._combatFrame)
  self._combatFrame = nil
  combatEvents = nil
end
