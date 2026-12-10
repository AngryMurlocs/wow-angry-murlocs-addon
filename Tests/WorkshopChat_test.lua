-- Stage 4: per-entry chat isolation, dedup, caps; privacy via Sync sim.
-- From repo root: luajit Tests/WorkshopChat_test.lua
dofile("Core/WorkshopLogic.lua")
local WL = AngryMurlocs.WorkshopLogic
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

do
  local ws = WL.Ensure({})
  local a = WL.ApplyAction(ws, { op = "publish", kind = "help", title = "Entry A" }, "Alice-Realm", nil, 100)
  local b = WL.ApplyAction(ws, { op = "publish", kind = "help", title = "Entry B" }, "Alice-Realm", nil, 101)
  local m1 = WL.ApplyAction(ws, { op = "chat", entryId = a.id, text = "hello A", msgId = "m1" }, "Bob-Realm", nil, 102)
  local m2 = WL.ApplyAction(ws, { op = "chat", entryId = b.id, text = "hello B", msgId = "m2" }, "Bob-Realm", nil, 103)
  check("chat a", m1 and m1.text == "hello A")
  check("chat b", m2 and m2.text == "hello B")
  local la = WL.ListChat(ws, a.id)
  local lb = WL.ListChat(ws, b.id)
  check("A has only A msg", #la == 1 and la[1].text == "hello A")
  check("B has only B msg", #lb == 1 and lb[1].text == "hello B")
  local _, err = WL.ApplyAction(ws, { op = "chat", entryId = a.id, text = "hello A", msgId = "m1" }, "Bob-Realm", nil, 104)
  check("dedup same msgId", err == "dup")
  check("still one in A", #WL.ListChat(ws, a.id) == 1)
  -- Chat does not touch assignees
  check("no assignee side effect", a.assignees == nil or next(a.assignees) == nil)
end

do
  local ws = WL.Ensure({})
  local e = WL.ApplyAction(ws, { op = "publish", kind = "help", title = "Cap" }, "Alice-Realm", nil, 200)
  for i = 1, WL.MAX_CHAT_HISTORY + 5 do
    WL.ApplyAction(ws, {
      op = "chat", entryId = e.id, text = "n" .. i, msgId = "c" .. i,
    }, "Bob-Realm", nil, 200 + i)
  end
  local msgs = WL.ListChat(ws, e.id)
  check("history capped", #msgs == WL.MAX_CHAT_HISTORY)
  check("oldest dropped", msgs[1].text == "n6", msgs[1] and msgs[1].text)
end

do
  local sim = Sim.New(50)
  local files = { "Modules/WorkshopSync.lua" }
  local alice = sim:AddClient("Alice", { extraFiles = files })
  local bob = sim:AddClient("Bob", { extraFiles = files })
  alice.GR.db.privacy.shareWorkshop = true
  bob.GR.db.privacy.shareWorkshop = true
  alice.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  bob.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  local aSync = alice.GR:GetModule("WorkshopSync")
  local bSync = bob.GR:GetModule("WorkshopSync")
  aSync:OnEnable()
  bSync:OnEnable()
  local e = aSync:Publish({ kind = "help", title = "Chat job" })
  sim:Run(3)
  local e2 = aSync:Publish({ kind = "help", title = "Other job" })
  sim:Run(3)
  bSync:PostChat(e.id, "only for first")
  sim:Run(3)
  local aBag = aSync:GetBag()
  local msgsA = alice.GR.WorkshopLogic.ListChat(aBag, e.id)
  local msgsB = alice.GR.WorkshopLogic.ListChat(aBag, e2.id)
  check("wire chat on A", #msgsA == 1 and msgsA[1].text == "only for first")
  check("other entry empty", #msgsB == 0)
  bob.GR.db.privacy.shareWorkshop = false
  bob.GR:SendMessage("SHARE_WORKSHOP_CHANGED")
  local _, err = bSync:PostChat(e.id, "blocked")
  check("privacy blocks WPM", err == "privacy")
end

print(string.format("%d failures", fails))
if fails > 0 then os.exit(1) end
