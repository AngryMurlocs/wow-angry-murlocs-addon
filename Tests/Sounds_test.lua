-- From repo root: luajit Tests/Sounds_test.lua
AngryMurlocs = AngryMurlocs or {}
AngryMurlocs.db = {}
dofile("Core/Sounds.lua")

local S = AngryMurlocs.Sounds
local fails = 0
local function check(name, cond, extra)
  if cond then print("OK  " .. name) else fails = fails + 1 print("FAIL " .. name .. (extra and (" " .. tostring(extra)) or "")) end
end

S.Ensure()
local lvl = S.Get("lvl")
for _, kind in ipairs({ "lvl", "death", "sight", "job", "bank" }) do
  check("murloc by default: " .. kind, S.Get(kind).enabled == true and S.Get(kind).id == "murloc")
end
S.SetEnabled("lvl", false)
check("default lvl id set", lvl.id == "murloc")

-- Play with default off stays silent (no error without PlaySound)
local played = S.Play("lvl")
check("play while disabled returns false", played == false)

-- Preview ignores enabled
_G.PlaySound = function() return true end
check("preview plays while disabled", S.Preview("lvl") == true)

S.SetEnabled("lvl", true)
check("play when enabled", S.Play("lvl") == true)

check("invalid id silent", S.PlayId("nope") == false)

-- Missing API safe
_G.PlaySound = nil
check("missing API no error", pcall(function() S.PlayId("levelup") end))

-- Ensure fills nil tables
AngryMurlocs.db.sounds = {}
S.Ensure()
check("ensure fills death", AngryMurlocs.db.sounds.death and AngryMurlocs.db.sounds.death.enabled == true)

AngryMurlocs.db = { sounds = { lvl = { enabled = false, id = "levelup" }, death = { enabled = true, id = "raidwarn" } } }
check("choice from version 1 is replaced", S.Get("lvl").enabled and S.Get("lvl").id == "murloc" and S.Get("death").id == "murloc")
S.SetId("lvl", "coins")
S.SetEnabled("death", false)
check("a later choice stays", S.Get("lvl").id == "coins" and not S.Get("death").enabled)

print(string.format("\n%d failures", fails))
if fails > 0 then error(fails .. " test failures") end
