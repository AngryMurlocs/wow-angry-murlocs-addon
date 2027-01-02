-- From repo root: luajit Tests/run_all.lua   (or lua5.1 Tests/run_all.lua)
local exe = arg and arg[-1] or "luajit"
local tests = {
  "Tests/WantedLogic_test.lua",
  "Tests/BankLog_test.lua",
  "Tests/People_test.lua",
  "Tests/Feed_test.lua",
  "Tests/PeopleSync_sim_test.lua",
  "Tests/UIWindow_test.lua",
  "Tests/UIToast_test.lua",
  "Tests/Boot_test.lua",
  "Tests/Mixed_sim_test.lua",
  "Tests/WorkshopLogic_test.lua",
  "Tests/WorkshopDelivery_test.lua",
  "Tests/WorkshopChat_test.lua",
  "Tests/WorkshopItemSearch_test.lua",
  "Tests/WorkshopSync_sim_test.lua",
  "Tests/WorkshopDeepFix_sim_test.lua",
  "Tests/WorkshopEasyUX_test.lua",
  "Tests/WorkshopCreateForm_test.lua",
  "Tests/Protocol_test.lua",
  "Tests/Queue_test.lua",
  "Tests/Attribution_test.lua",
  "Tests/DeathRegression_test.lua",
  "Tests/DeathGuildScope_test.lua",
  "Tests/WantedGuild_test.lua",
  "Tests/DeathLocale_test.lua",
  "Tests/VersionNag_test.lua",
  "Tests/Sync_sim_test.lua",
  "Tests/PrivacyScope_test.lua",
  "Tests/GuildOfficer_test.lua",
  "Tests/ProfessionLocale_test.lua",
  "Tests/ProfOwnerFold_test.lua",
  "Tests/RecipeCategories_test.lua",
  "Tests/ProfRecipes_test.lua",
  "Tests/ActivityLog_test.lua",
  "Tests/Freshness_test.lua",
  "Tests/PinFade_test.lua",
  "Tests/SightPins_test.lua",
  "Tests/PinCluster_test.lua",
  "Tests/PinLayer_test.lua",
  "Tests/ToastQueue_test.lua",
  "Tests/Sounds_test.lua",
  "Tests/WhatsNew_test.lua",
  "Tests/UIIntro_test.lua",
  "Tests/WorkshopData_test.lua",
  "Tests/WantedData_test.lua",
  "Tests/BankShare_test.lua",
  "Tests/BankRequests_test.lua",
  "Tests/BankSync_sim_test.lua",
  "Tests/L10n_test.lua",
  "Tests/Version_test.lua",
  "Tests/SendThrottle_test.lua",
  "Tests/CommTransport_test.lua",
  "Tests/MetaReplyPolicy_test.lua",
  "Tests/MetaSync_sim_test.lua",
  "Tests/RecipeCategorySync_test.lua",
  "Tests/ProfReplySync_test.lua",
  "Tests/RecipeCatalogRelay_test.lua",
  "Tests/RecipeSyncLogic_test.lua",
  "Tests/RecipeEpochPersist_test.lua",
  "Tests/LevelCap_test.lua",
  "Tests/GuildChangePositions_test.lua",
  "Tests/PerfHotpath_test.lua",
  "Tests/ScopePerf_test.lua",
  "Tests/LoginHitch_test.lua",
  "Tests/LoginHitchPerf_test.lua",
  "Tests/SecretTarget_test.lua",
  "Tests/FragTimeout_test.lua",
  "Tests/Whisper_test.lua",
  "Tests/ForeverApi_test.lua",
  "Tests/ToastDodge_test.lua",
  "Tests/GuildRoster_test.lua",
  "Tests/LastPing_test.lua",
}

local failed = {}
for _, t in ipairs(tests) do
  local p = assert(io.popen('"' .. exe .. '" ' .. t .. " 2>&1"))
  local out = p:read("*a")
  p:close()
  local summary = out:match("(%d+ failures)") or "?"
  local fail = out:find("FAIL") ~= nil or out:find("%f[%d]0 failures") == nil
  if fail then failed[#failed + 1] = t end
  print(string.format("%-34s %s %s", t, fail and "FAIL" or "ok  ", summary))
  if fail then print(out) end
end

print(string.format("\n%d/%d test files passed", #tests - #failed, #tests))
if #failed > 0 then os.exit(1) end
