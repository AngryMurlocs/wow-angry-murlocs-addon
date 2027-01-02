-- Pure guild news feed rules. From repo root: luajit Tests/Feed_test.lua
AngryMurlocs = {}
dofile("Core/Feed.lua")
local F = AngryMurlocs.Feed
local fails = 0
local function check(name, cond, extra)
  if cond then print("OK  " .. name) else
    fails = fails + 1
    print("FAIL " .. name .. (extra ~= nil and (" (" .. tostring(extra) .. ")") or ""))
  end
end
local now = 1000000
local s = {}
check("add", F.Add(s, { kind = "lvl", player = "A", level = 5, at = now }, now))
check("duplicate dropped", not F.Add(s, { kind = "lvl", player = "A", level = 5, at = now + 3 }, now + 3))
check("other level kept", F.Add(s, { kind = "lvl", player = "A", level = 6, at = now + 4 }, now + 4))
check("newest first", s[1].level == 6)
check("same death id dropped", F.Add(s, { kind = "death", player = "B", eventId = "1", at = now }, now)
  and not F.Add(s, { kind = "death", player = "B", eventId = "1", at = now + 500 }, now + 500))
check("two deaths same second kept", F.Add(s, { kind = "death", player = "B", eventId = "2", at = now }, now))
check("unknown kind refused", not F.Add(s, { kind = "withdraw", player = "B", at = now }, now))
check("nil refused", not F.Add(s, nil, now) and not F.Add(nil, { kind = "lvl", player = "A" }, now))
for i = 1, F.MAX + 30 do F.Add(s, { kind = "lvl", player = "P" .. i, level = i, at = now + 10 + i }, now + 10 + i) end
check("not endless", #s == F.MAX, #s)
F.Prune(s, now + 9 * 86400)
check("older than 7 days gone", #s == 0, #s)
print(fails .. " failures")
os.exit(fails == 0 and 0 or 1)
