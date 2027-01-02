-- From repo root: luajit Tests/ToastQueue_test.lua
AngryMurlocs = AngryMurlocs or {}
dofile("Core/Toasts.lua")

local T = AngryMurlocs.ToastQueue
local fails = 0
local function check(name, cond, extra)
  if cond then print("OK  " .. name) else fails = fails + 1 print("FAIL " .. name .. (extra and (" " .. tostring(extra)) or "")) end
end

-- Push ordering
do
  local q = {}
  T.Push(q, { kind = "lvl", id = 1 }, 20)
  T.Push(q, { kind = "lvl", id = 2 }, 20)
  T.Push(q, { kind = "death", id = "d1" }, 20)
  check("death before lvls", q[1].kind == "death" and q[2].id == 1 and q[3].id == 2)
  T.Push(q, { kind = "death", id = "d2" }, 20)
  check("second death before lvls", q[1].id == "d1" and q[2].id == "d2" and q[3].kind == "lvl")
end

-- Cap drops oldest lvl first
do
  local q = {}
  for i = 1, 18 do T.Push(q, { kind = "death", id = "d" .. i }, 20) end
  T.Push(q, { kind = "lvl", id = "L1" }, 20)
  T.Push(q, { kind = "lvl", id = "L2" }, 20)
  T.Push(q, { kind = "lvl", id = "L3" }, 20)
  check("cap 20", #q == 20)
  local hasL1 = false
  for i = 1, #q do if q[i].id == "L1" then hasL1 = true end end
  check("oldest lvl dropped", not hasL1)
  local hasL3 = false
  for i = 1, #q do if q[i].id == "L3" then hasL3 = true end end
  check("newest lvl kept", hasL3)
end

-- Cap with only deaths: drop oldest
do
  local q = {}
  for i = 1, 22 do T.Push(q, { kind = "death", id = i }, 20) end
  check("death-only cap", #q == 20 and q[1].id == 3 and q[20].id == 22)
end

-- Sightings are as urgent as deaths, orders are not
do
  local q = {}
  for _, k in ipairs({ "lvl", "job", "sight", "death" }) do T.Push(q, { kind = k }, 20) end
  check("urgent first", q[1].kind == "sight" and q[2].kind == "death" and q[3].kind == "lvl" and q[4].kind == "job")
end

-- After a fight: three messages and one line for the rest
do
  local function Late(n)
    local q = {}
    for i = 1, n do q[i] = { kind = "lvl", id = i, late = true } end
    return q
  end
  check("three stay three", #T.Shorten(Late(3)) == 3)
  local s = T.Shorten(Late(7), 2)
  check("rest is one line", #s == 4 and s[3].id == 3 and s[4].kind == "more" and s[4].n == 6, #s)
  check("flag is gone", s[1].late == nil and #T.Shorten(s) == 4)
  local mixed = Late(4)
  table.insert(mixed, 1, { kind = "death", id = "before the fight" })
  s = T.Shorten(mixed)
  check("older messages do not count", #s == 5 and s[5].n == 1, #s)
end

-- The same through the running queue
do
  T._ResetForTest()
  local shown, combat, clock = {}, true, 1000
  _G.GetTime = function() return clock end
  _G.UnitAffectingCombat = function() return combat end
  for _, k in ipairs({ "lvl", "more" }) do
    T.Register(k, function(item, done) shown[#shown + 1] = item done() end)
  end
  for i = 1, 25 do T.Enqueue({ kind = "lvl", id = i }) end
  check("quiet in combat", #shown == 0)
  combat = false
  T.OnCombatEnd()
  for _ = 1, 9 do clock = clock + 2 T.OnCombatEnd() end
  check("three and one line", #shown == 4 and shown[4].kind == "more" and shown[4].n == 22, #shown)
end

-- CanShow gates
do
  local st = { items = { { kind = "lvl" } }, showing = false, lastAt = 0 }
  check("can show", T.CanShow(st, 10, false, 1.5))
  check("blocked combat", not T.CanShow(st, 10, true, 1.5))
  st.showing = true
  check("blocked showing", not T.CanShow(st, 10, false, 1.5))
  st.showing = false
  st.lastAt = 9
  check("blocked cooldown", not T.CanShow(st, 10, false, 1.5))
  check("cooldown elapsed", T.CanShow(st, 10.5, false, 1.5))
  st.items = {}
  check("blocked empty", not T.CanShow(st, 100, false, 1.5))
end

-- Runtime enqueue with stub handlers
do
  T._ResetForTest()
  local shown = {}
  T.Register("death", function(item, done)
    shown[#shown + 1] = item
    done()
  end)
  T.Register("lvl", function(item, done)
    shown[#shown + 1] = item
    done()
  end)
  -- No GetTime/C_Timer in this env: drain still runs synchronously when cooldown allows
  _G.GetTime = function() return 100 end
  _G.UnitAffectingCombat = function() return false end
  T.Enqueue({ kind = "lvl", id = "a" })
  T.Enqueue({ kind = "death", id = "b" })
  -- first enqueue drained immediately; second may be blocked by cooldown (lastAt just set)
  local st = T._StateForTest()
  check("runtime queued remaining under cooldown", T.Size() + (st.showing and 1 or 0) >= 1)
  check("first shown was death or lvl", shown[1] and (shown[1].kind == "death" or shown[1].kind == "lvl"))
end

-- Pause / Resume / FinishCurrent
do
  T._ResetForTest()
  _G.GetTime = function() return 200 end
  _G.UnitAffectingCombat = function() return false end
  local finished = 0
  local shown = 0
  local pendingDone
  T.Register("lvl", function(item, done)
    shown = shown + 1
    pendingDone = done
    -- do not auto-complete
  end)
  T.RegisterFinishHook("lvl", function()
    finished = finished + 1
    if pendingDone then
      local d = pendingDone
      pendingDone = nil
      d()
    end
  end)
  T.Enqueue({ kind = "lvl", id = 1 })
  check("showing after enqueue", T.IsShowing())
  T.Pause()
  check("paused", T.IsPaused())
  T.Enqueue({ kind = "lvl", id = 2 })
  check("enqueue while paused keeps size", T.Size() >= 1)
  T.FinishCurrent()
  check("finish hook ran", finished >= 1)
  check("not showing after finish", not T.IsShowing())
  -- advance clock past cooldown so Resume can drain
  _G.GetTime = function() return 220 end
  T.Resume()
  check("resumed drains queued item", shown >= 2)
end

print(string.format("\n%d failures", fails))
if fails > 0 then error(fails .. " test failures") end
