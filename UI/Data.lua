-- Questions the 2.0 pages ask the data layer. Pages never touch saved tables.
local GR = AngryMurlocs
local U = GR.Util
local D = {}
GR.Data = D

local MAIN_PROF = { alch = true, bs = true, ench = true, eng = true, herb = true, lw = true, mine = true,
  skin = true, tail = true }
local SIDE_PROF = { cook = true, aid = true, fish = true }

local function Scope()
  return U.GetScopeDB and U.GetScopeDB()
end

function D.Ready()
  return U.GuildScopeKey and U.GuildScopeKey() ~= nil and Scope() ~= nil
end

local function Roster()
  return GR.GuildRoster.Snapshot()
end

function D.Ago(t)
  local s = math.max(0, U.WallTime() - (tonumber(t) or 0))
  if s < 60 then return U.L("V2_NOW") end
  if s < 3600 then return string.format(U.L("V2_AGO_MIN"), math.floor(s / 60)) end
  return D.AgoHours(s / 3600)
end

function D.AgoHours(h)
  if h < 1 then return U.L("V2_AGO_UNDER_HOUR") end
  if h < 24 then return string.format(U.L("V2_AGO_HOURS"), math.floor(h)) end
  if h < 48 then return U.L("V2_AGO_DAY") end
  if h < 60 * 24 then return string.format(U.L("V2_AGO_DAYS"), math.floor(h / 24)) end
  return string.format(U.L("V2_AGO_MONTHS"), math.floor(h / 730))
end

function D.Kills(n)
  return n == 1 and U.L("V2_KILLS_ONE") or string.format(U.L("V2_KILLS"), n or 0)
end

-- Members ------------------------------------------------------------------

function D.OnlineCount()
  local n = 0
  for _, m in ipairs(Roster().members) do
    if m.online then n = n + 1 end
  end
  return n
end

-- { main = { { key, name, skill, spec } }, side = cooking and the like } per character.
local NO_PROFS = { main = {}, side = {} }
local function ProfessionsByKey()
  local out = {}
  local prof = GR:GetModule("Professions")
  for name, entry in pairs(prof and prof:GetAll() or {}) do
    local key = U.CharKey(name)
    if key and type(entry) == "table" and type(entry.list) == "table" then
      local main, side = {}, {}
      for _, p in ipairs(entry.list) do
        local list = type(p) == "table" and (MAIN_PROF[p.key] and main or SIDE_PROF[p.key] and side)
        if list then
          list[#list + 1] = { key = p.key, name = prof.DisplayName(p.key), skill = tonumber(p.skill) or 0,
            spec = prof.ValidSpec(p.key, p.spec) and U.L("V2_SPEC_" .. p.spec:upper()) or nil }
        end
      end
      if #main > 0 or not out[key] then out[key] = { main = main, side = side } end
    end
  end
  return out
end

-- What lists and the profile show of one row of the roster.
local function View(m, People, store, profs)
  local who = People:Get(m.name, store)
  return {
    name = m.name, display = U.DisplayCharName(m.name), level = m.level, classFile = m.classFile,
    zone = m.zone, online = m.online, lastOnline = m.lastOnline,
    role = who.role, role2 = who.role2, main = who.main and U.DisplayCharName(who.main) or nil, mainName = who.main,
    rank = m.rankName, profs = profs[U.CharKey(m.name)] or NO_PROFS, isSelf = U.IsSelfName(m.name),
    roleBy = who.roleBy, mainBy = who.mainBy, ownRole = who.ownRole, ownMain = who.ownMain,
  }
end

-- "Damage, also Tank", or nil.
function D.RoleText(m)
  if (m.role or "") == "" then return nil end
  local role = U.L("V2_ROLE_" .. m.role)
  return (m.role2 or "") ~= "" and string.format(U.L("V2_ROLE_ALSO"), role, U.L("V2_ROLE_" .. m.role2)) or role
end

-- One member, or nil when not in the guild.
function D.Member(name)
  local m = GR.GuildRoster.Member(name)
  local People = GR:GetModule("People")
  return m and View(m, People, People:Store(), ProfessionsByKey()) or nil
end

-- The main and all twinks of a member, main first. Empty when nothing else is known.
function D.Characters(name)
  local People = GR:GetModule("People")
  local store = People:Store()
  local main = U.CharKey(People:Get(name, store).main or name)
  local out, found = {}, false
  for _, m in ipairs(Roster().members) do
    local isMain = U.CharKey(m.name) == main
    local of = not isMain and People:Get(m.name, store).main
    if isMain or of and U.CharKey(of) == main then
      found = found or not isMain
      out[#out + 1] = { name = m.name, display = U.DisplayCharName(m.name), level = m.level, classFile = m.classFile,
        online = m.online, isMain = isMain, shown = U.SameCharacter(m.name, name) }
    end
  end
  table.sort(out, function(a, b)
    if a.isMain ~= b.isMain then return a.isMain end
    return a.display < b.display
  end)
  return found and out or {}
end

-- opts: { online = bool, role = "TANK"|"HEAL"|"DPS"|nil }. Online first, then by name.
-- With a role: first who mainly plays it, then who also does.
function D.Members(opts)
  opts = opts or {}
  local People = GR:GetModule("People")
  local store = People:Store()
  local profs = ProfessionsByKey()
  local out = {}
  for _, m in ipairs(Roster().members) do
    if m.online or not opts.online then
      local row = View(m, People, store, profs)
      if not opts.role or row.role == opts.role or row.role2 == opts.role then out[#out + 1] = row end
    end
  end
  table.sort(out, function(a, b)
    if (a.online and true or false) ~= (b.online and true or false) then return a.online and true or false end
    if opts.role and (a.role == opts.role) ~= (b.role == opts.role) then return a.role == opts.role end
    return a.display < b.display
  end)
  return out
end

-- Characters that may be picked as main, filtered by typed text.
function D.MainCandidates(text, whom)
  local People = GR:GetModule("People")
  local store = People:Store()
  text = (text or ""):lower()
  local out = {}
  for _, m in ipairs(Roster().members) do
    local display = U.DisplayCharName(m.name)
    if not U.SameCharacter(m.name, whom or U.PlayerName()) and People:CanBeMain(m.name, store) and display:lower():find(text, 1, true) then
      out[#out + 1] = { name = m.name, display = display, classFile = m.classFile, level = m.level }
    end
  end
  table.sort(out, function(a, b) return a.display < b.display end)
  return out
end

local function Workshop()
  local sync = GR:GetModule("WorkshopSync")
  return sync and sync:GetBag()
end

-- News ---------------------------------------------------------------------

-- Name of the item in a bank record; those from other members only carry its number.
function D.BankItemName(rec)
  return D.ItemName(rec.item) or tostring(rec.name or ""):match("%[(.-)%]") or rec.name ~= "" and rec.name or U.L("V2_AN_ITEM")
end

-- Saved feed plus new orders and deposits into tabs this character sees. Withdrawals are no news.
function D.News(limit)
  local now = U.WallTime()
  local out = {}
  for _, n in ipairs(GR:GetModule("Feed"):Store() or {}) do out[#out + 1] = n end
  for id, e in pairs((Workshop() or {}).entries or {}) do
    if type(e) == "table" and e.status == "open" and not e.removed and e.kind ~= "offer" then
      out[#out + 1] = { kind = "job", id = id, player = e.creatorKey, at = D.JobTime(e),
        what = D.JobTitle(e) }
    end
  end
  local bank = (Scope() or {}).bank or {}
  local see = D.TabFilter()
  local stacks = {} -- equal items put in together are one line
  for _, r in ipairs(bank.items or {}) do
    if r.kind == "deposit" and now - r.t <= GR.Feed.KEEP and see(r.tab) then
      local key = r.who .. "|" .. r.item .. "|" .. r.t
      if stacks[key] then
        stacks[key].count = stacks[key].count + r.count
      else
        stacks[key] = { kind = "bank", player = r.who, at = r.t, count = r.count, what = D.BankItemName(r) }
        out[#out + 1] = stacks[key]
      end
    end
  end
  for _, r in ipairs(bank.gold or {}) do
    if r.kind == "depositMoney" and now - r.t <= GR.Feed.KEEP and r.money >= 10000 then
      out[#out + 1] = { kind = "gold", player = r.who, at = r.t, count = math.floor(r.money / 10000) }
    end
  end
  for i = #out, 1, -1 do
    if now - (out[i].at or 0) > GR.Feed.KEEP then table.remove(out, i) end
  end
  table.sort(out, function(a, b)
    if a.at ~= b.at then return a.at > b.at end
    return tostring(a.player) < tostring(b.player)
  end)
  for i = #out, (limit or #out) + 1, -1 do out[i] = nil end
  return out
end

-- "is now level 58", without the name.
function D.NewsText(n)
  if n.kind == "lvl" then return string.format(U.L("V2_NEWS_LEVEL"), n.level or 0) end
  if n.kind == "job" then return string.format(U.L("V2_NEWS_JOB"), n.what) end
  if n.kind == "bank" then return string.format(U.L("V2_NEWS_BANK"), n.count or 1, n.what) end
  if n.kind == "gold" then return string.format(U.L("V2_NEWS_GOLD"), n.count or 0) end
  if n.kind == "wanted" then return string.format(U.L("V2_NEWS_WANTED"), D.Kills(n.level)) end
  local zone = n.zone and n.zone ~= "" and n.zone
  if n.kind == "death" then
    return zone and string.format(U.L("V2_NEWS_DEATH_IN"), zone) or U.L("V2_NEWS_DEATH")
  end
  return zone and string.format(U.L("V2_NEWS_SIGHT_IN"), zone) or U.L("V2_NEWS_SIGHT")
end

-- Page and argument behind a piece of news.
function D.NewsGoal(n)
  if n.kind == "lvl" then return "profile", { name = D.MemberName(n.player) } end
  if n.kind == "death" then return "deaths", { id = n.eventId } end
  if n.kind == "job" then return "workshop", { view = "job", id = n.id } end
  if n.kind == "bank" or n.kind == "gold" then return "bank" end
  return "wanted", { name = n.player }
end

-- Newest first: level-ups, deaths and what went into or out of the bank. Each:
-- { at, text, symbol | icon, itemId, page, arg }.
function D.MemberNews(name)
  local out = D.BankOf(name)
  for _, n in ipairs(GR:GetModule("Feed"):Store() or {}) do
    if (n.kind == "lvl" or n.kind == "death") and U.SameCharacter(n.player, name) then
      local death = n.kind == "death"
      local zone = death and n.zone and n.zone ~= "" and n.zone
      out[#out + 1] = { at = n.at, symbol = death and "Tod" or "Auf",
        text = not death and string.format(U.L("V2_P_LEVEL"), n.level or 0)
          or zone and string.format(U.L("V2_P_DEATH_IN"), zone) or U.L("V2_P_DEATH"),
        page = death and "deaths" or nil, arg = death and { id = n.eventId } or nil }
    end
  end
  table.sort(out, function(a, b)
    if a.at ~= b.at then return a.at > b.at end
    return a.text < b.text
  end)
  return out
end

-- The name as the guild list writes it.
function D.MemberName(name)
  local row = GR.GuildRoster.Member(name)
  return row and row.name or name
end

-- Deaths --------------------------------------------------------------------

function D.OpenMap(mapId)
  if C_Map and C_Map.OpenWorldMap then C_Map.OpenWorldMap(mapId) else OpenWorldMap(mapId) end
end

-- "by X (melee)" for a death from the notification or the feed.
function D.DeathCause(d)
  return (select(2, GR:GetModule("Death").FormatToastBody(d):match("^(.-)\n(.-)\n(.*)$")))
end

-- Newest first. Deaths saved before 2.0 knew their cause only have a place.
function D.Deaths()
  local out = {}
  for _, n in ipairs(GR:GetModule("Feed"):Store() or {}) do
    if n.kind == "death" then
      local key = n.cause == "player" and type(n.killer) == "string" and U.NormalizeName(n.killer)
      out[#out + 1] = { id = n.eventId, at = n.at, name = GR.GuildRoster.Member(n.player) and n.player or nil, display = U.DisplayCharName(n.player), zone = n.zone ~= "" and n.zone or nil,
        how = n.cause and D.DeathCause(n) or U.L("DEATH_TOAST_UNKNOWN"),
        mapId = (tonumber(n.mapId) or 0) > 0 and n.mapId or nil, wanted = key and D.WantedOne(key) and key or nil }
    end
  end
  return out
end

return D
