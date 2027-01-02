-- Performance regressions: scope fold, POS burst, UI refresh, recipe frames.
-- From repo root: luajit Tests/ScopePerf_test.lua
local Sim = dofile("Tests/sim.lua")

local fails = 0
local function check(name, cond, extra)
  if cond then
    print("OK  " .. name)
  else
    fails = fails + 1
    print("FAIL " .. name .. (extra and (" (" .. tostring(extra) .. ")") or ""))
  end
end

local function CountKeys(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
end

-- 500 wanted reads do not refold. Replaced table and late realm do.
do
  local realm = "Realm"
  local sim = Sim.New(11)
  local bob = sim:AddClient("Bob", {
    guildClubId = "77",
    extraFiles = { "Modules/Wanted.lua", "Modules/WantedSync.lua" },
    env = {
      GetNormalizedRealmName = function() return realm end,
      GetRealmName = function() return realm end,
    },
  })
  local U = bob.GR.Util
  local scope = U.GetScopeDB()
  check("scope ready", scope ~= nil)
  for i = 1, 500 do
    scope.wanted["Foe" .. i .. "-Realm"] = {
      schema = 2, legacy = 1, origins = {}, count = 1,
      lastKillTime = 1, lastSeenTime = 0,
    }
  end
  local folds = U._scopeFoldCount
  for _ = 1, 20 do
    U.GetScopeDB()
    bob.Wanted:State()
  end
  check("500 wanted reads do not refold", U._scopeFoldCount == folds, U._scopeFoldCount - folds)

  local key = U.GuildScopeKey()
  local replacement = {
    wanted = {
      ["Rok"] = { schema = 2, legacy = 1, origins = {}, count = 1 },
      ["Rok-Realm"] = { schema = 2, legacy = 2, origins = {}, count = 2 },
    },
    wantedHidden = {},
    wantedSelf = {},
  }
  bob.GR.db.scopes[key] = replacement
  local afterReplace = U.GetScopeDB()
  check("replaced scope table refolds", U._scopeFoldCount == folds + 1, U._scopeFoldCount - folds)
  check("replaced scope keeps one Rok", CountKeys(afterReplace.wanted) == 1, CountKeys(afterReplace.wanted))
  local kept = afterReplace.wanted["Rok"] or afterReplace.wanted["Rok-Realm"]
  check("replaced scope keeps higher legacy", kept and (kept.legacy == 2 or kept.count == 2), kept and kept.legacy)

  realm = nil
  local late = U.GetScopeDB()
  late.wanted["Ann"] = { schema = 2, legacy = 1, origins = {}, count = 1 }
  late.wanted["Ann-Late"] = { schema = 2, legacy = 3, origins = {}, count = 3 }
  local beforeLate = U._scopeFoldCount
  U.GetScopeDB()
  check("same club key without realm does not loop fold", U._scopeFoldCount == beforeLate)
  realm = "Late"
  U.GetScopeDB()
  check("late realm refolds same club key", U._scopeFoldCount == beforeLate + 1, U._scopeFoldCount - beforeLate)

  U.ResetScopeFoldMark()
  local origFold = U.FoldScopeCharacterKeys
  U.FoldScopeCharacterKeys = function()
    error("fold failed")
  end
  local failedScope = U.GetScopeDB()
  check("failed fold returns scope", failedScope ~= nil)
  U.FoldScopeCharacterKeys = origFold
  local beforeRecover = U._scopeFoldCount
  U.GetScopeDB()
  check("failed fold retries next read", U._scopeFoldCount == beforeRecover + 1, U._scopeFoldCount - beforeRecover)
  local afterRecover = U._scopeFoldCount
  U.GetScopeDB()
  check("successful fold sets marker", U._scopeFoldCount == afterRecover, U._scopeFoldCount - afterRecover)

  local destKey = U.GuildScopeKey()
  local liveBefore = bob.GR.db.scopes[destKey]
  local srcKey = "Late::Angry Murlocs"
  bob.GR.db.scopes[srcKey] = {
    wanted = {
      ["Zed"] = { schema = 2, legacy = 1, origins = {}, count = 1 },
      ["Zed-Late"] = { schema = 2, legacy = 4, origins = {}, count = 4 },
    },
    wantedHidden = {},
    wantedSelf = {},
  }
  local imported, importErr = U.ImportScope(srcKey)
  check("import same club key", imported == true, importErr)
  check("import replaces scope table", bob.GR.db.scopes[destKey] ~= liveBefore)
  local afterImport = U._scopeFoldCount
  U.GetScopeDB()
  check("import marker skips later reads", U._scopeFoldCount == afterImport, U._scopeFoldCount - afterImport)
  local importedScope = U.GetScopeDB()
  local zed = importedScope.wanted["Zed"] or importedScope.wanted["Zed-Late"]
  check("import folds alias keys", zed ~= nil and CountKeys(importedScope.wanted) >= 1)
end

-- 5000 POS from many senders, all accepted, no fold.
do
  local sim = Sim.New(12)
  local bob = sim:AddClient("Bob", {
    extraFiles = { "Modules/Positions.lua", "Modules/Professions.lua", "Modules/Wanted.lua" },
  })
  local GR = bob.GR
  local U = GR.Util
  U.GetScopeDB()
  local scope = U.GetScopeDB()
  for i = 1, 500 do
    scope.wanted["Foe" .. i .. "-Realm"] = {
      schema = 2, legacy = 1, origins = {}, count = 1, lastKillTime = 1, lastSeenTime = 0,
    }
  end
  U.GetScopeDB()
  local folds = U._scopeFoldCount
  local recv0 = (GR.Diag.counters and GR.Diag.counters.recv) or 0
  local prefix = GR.PREFIX
  local accepted = 0
  -- 250 senders, 20 messages each. 0.6s between a sender's messages stays under 24 / 10s.
  for round = 1, 20 do
    for sender = 1, 250 do
      local before = (GR.Diag.counters and GR.Diag.counters.recv) or 0
      GR.Comm:OnAddonMessage(prefix, "POS|1429|0.5000|0.5000|Elwynn|0|MAGE|60", "GUILD", "P" .. sender .. "-Realm")
      local after = (GR.Diag.counters and GR.Diag.counters.recv) or 0
      if after == before + 1 then accepted = accepted + 1 end
    end
    sim.clock = sim.clock + 0.6
  end
  local recv1 = (GR.Diag.counters and GR.Diag.counters.recv) or 0
  check("5000 POS accepted", accepted == 5000, accepted)
  check("5000 POS recv counter", recv1 - recv0 == 5000, recv1 - recv0)
  check("5000 POS no fold", U._scopeFoldCount == folds, U._scopeFoldCount - folds)
  local pins = 0
  for _ in pairs(GR:GetModule("Positions"):GetCache()) do pins = pins + 1 end
  check("250 position senders cached", pins == 250, pins)
end

-- Identical roster does not schedule another wanted refresh.
do
  local names = { "Bob", "Ann-Realm", "Cid-Realm" }
  local sim = Sim.New(13)
  local bob = sim:AddClient("Bob", {
    extraFiles = { "Modules/Wanted.lua" },
    env = {
      GetNumGuildMembers = function() return #names end,
      GetGuildRosterInfo = function(i) return names[i] end,
    },
  })
  local Wanted = bob.Wanted
  Wanted:RefreshGuildMembers()
  sim:Step(1.1)
  local scheduled = 0
  local realAfter = bob.env.C_Timer.After
  bob.env.C_Timer.After = function(delay, fn)
    if delay == 1 then scheduled = scheduled + 1 end
    return realAfter(delay, fn)
  end
  Wanted:RefreshGuildMembers()
  check("identical roster no refresh", scheduled == 0, scheduled)
  names[#names + 1] = "New-Realm"
  Wanted:RefreshGuildMembers()
  check("changed roster schedules refresh", scheduled == 1, scheduled)
end

-- Recipe frames: budget per explicit frame, not drained by chained After(0).
do
  local sim = Sim.New(16)
  local bob = sim:AddClient("Bob", {
    extraFiles = { "Modules/Professions.lua", "Modules/ProfRecipes.lua" },
    env = {
      C_TradeSkillUI = {
        GetRecipeInfo = function(id)
          return { name = "Recipe " .. id, categoryID = 1, learned = true }
        end,
        GetRecipeSchematic = function(id)
          return { name = "Recipe " .. id, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {} }
        end,
        GetCategoryInfo = function() return { name = "Potions" } end,
      },
    },
  })
  local R = bob.GR:GetModule("ProfRecipes")
  R.enabled = true
  bob.GR.db.prof.recipeMeta = {}
  R.AbortAllBackgroundWork()
  local ids = {}
  for i = 1, 20 do ids[i] = 3000 + i end
  R.EnsureMetaForIds(ids)
  local resolved = 0
  for i = 1, 20 do
    if R.IsMetaComplete(R.GetMeta(3000 + i)) then resolved = resolved + 1 end
  end
  check("first recipe frame limited", resolved == R.RESOLVE_PER_FRAME, resolved)
  check("recipe queue remains", R.ResolveQueueLength() > 0, R.ResolveQueueLength())
  -- One Step(0) must not finish the queue: next slice waits for the frame delay.
  sim:Step(0)
  local still = 0
  for i = 1, 20 do
    if R.IsMetaComplete(R.GetMeta(3000 + i)) then still = still + 1 end
  end
  check("Step(0) does not drain recipe queue", still == R.RESOLVE_PER_FRAME, still)
  sim:Step(0.05)
  local after = 0
  for i = 1, 20 do
    if R.IsMetaComplete(R.GetMeta(3000 + i)) then after = after + 1 end
  end
  check("next recipe frame continues", after == R.RESOLVE_PER_FRAME * 2, after)

  R.AbortAllBackgroundWork()
  bob.GR.db.prof.recipeMeta = {}
  local dup = {}
  for i = 1, 20 do
    dup[#dup + 1] = 4000 + i
    dup[#dup + 1] = 4000 + i
  end
  R.EnsureMetaForIds(dup)
  check("duplicate recipe ids merge", R.ResolveQueueLength() == 20 - R.RESOLVE_PER_FRAME, R.ResolveQueueLength())
  bob.GR:SendMessage("GUILD_UPDATE")
  check("guild change empties recipe queue", R.ResolveQueueLength() == 0, R.ResolveQueueLength())
  sim:Step(0.2)
  local leaked = 0
  for i = 1, 20 do
    if R.IsMetaComplete(R.GetMeta(4000 + i)) then leaked = leaked + 1 end
  end
  check("stale recipe timer does not continue", leaked == R.RESOLVE_PER_FRAME, leaked)
end

-- Unchanged catalog ACKs, keeps index, still updates recv time.
do
  local sim = Sim.New(17)
  local bob = sim:AddClient("Bob", {
    extraFiles = { "Modules/Professions.lua", "Modules/ProfRecipes.lua" },
  })
  local R = bob.GR:GetModule("ProfRecipes")
  local scope = bob.GR.Util.GetScopeDB()
  scope.prof.cache["Ann-Realm"] = { list = { { key = "alch", skill = 300 } }, time = 1, recipes = {} }
  local data = { profKey = "alch", complete = true, ids = { 11, 12 }, rev = 1, epoch = 1, scanAt = 50 }
  R:OnRecipeUpdate("Ann-Realm", data, "direct")
  local gen = R.IndexGeneration()
  local recv = scope.prof.cache["Ann-Realm"].recipes.alch.recvAt
  sim.clock = sim.clock + 5
  local acks = 0
  bob.GR:RegisterMessage("PROF_RECIPES_ACK", function() acks = acks + 1 end)
  local changed = 0
  bob.GR:RegisterMessage("PROF_RECIPES_CHANGED", function() changed = changed + 1 end)
  R:OnRecipeUpdate("Ann-Realm", data, "direct")
  check("unchanged catalog ack", acks == 1, acks)
  check("unchanged catalog keeps index", R.IndexGeneration() == gen, R.IndexGeneration())
  check("unchanged catalog updates recvAt", scope.prof.cache["Ann-Realm"].recipes.alch.recvAt ~= recv)
  check("unchanged catalog skips content event", changed == 0, changed)
end

-- Session dedupe expires; pending sync headers expire and clear on guild change.
do
  local sim = Sim.New(18)
  local bob = sim:AddClient("Bob", {
    extraFiles = { "Modules/Wanted.lua", "Modules/WantedSync.lua", "Modules/Death.lua" },
  })
  local Death = bob.GR:GetModule("Death")
  check("toast claim", Death.TryClaimToast("Vic-Realm", "e1") == true)
  check("toast dedupe", Death.TryClaimToast("Vic-Realm", "e1") == false)
  sim.clock = sim.clock + 3601
  check("toast claim expires", Death.TryClaimToast("Vic-Realm", "e1") == true)

  local P = bob.GR.Protocol
  local prefix = bob.GR.PREFIX
  bob.GR.Comm:OnAddonMessage(prefix, P.EncodeWSEntry("r1", "Ghost-Realm", 0, 0, "", ""), "GUILD", "Ann-Realm")
  check("pending header parked", bob.Wanted:_PendingHeaderCountForTest() == 1, bob.Wanted:_PendingHeaderCountForTest())
  sim.clock = sim.clock + 31
  bob.GR.Comm:OnAddonMessage(prefix, P.EncodeWSEntry("r2", "Other-Realm", 0, 0, "", ""), "GUILD", "Ann-Realm")
  check("expired header dropped", bob.Wanted:_PendingHeaderCountForTest() == 1, bob.Wanted:_PendingHeaderCountForTest())
  bob.GR:SendMessage("GUILD_UPDATE")
  check("guild change clears headers", bob.Wanted:_PendingHeaderCountForTest() == 0, bob.Wanted:_PendingHeaderCountForTest())
  bob.GR.Comm:OnAddonMessage(prefix, P.EncodeWSEntry("r3", "Park-Realm", 0, 0, "", ""), "GUILD", "Ann-Realm")
  check("header parked again", bob.Wanted:_PendingHeaderCountForTest() == 1, bob.Wanted:_PendingHeaderCountForTest())
  bob.Wanted:OnDisable()
  check("disable clears headers", bob.Wanted:_PendingHeaderCountForTest() == 0, bob.Wanted:_PendingHeaderCountForTest())
end

print(string.format("%d failures", fails))
if fails > 0 then os.exit(1) end
