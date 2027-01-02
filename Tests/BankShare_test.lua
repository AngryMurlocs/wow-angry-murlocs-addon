-- Wire format for the bank log. From repo root: luajit Tests/BankShare_test.lua
AngryMurlocs = {}
dofile("Core/BankLog.lua")
dofile("Core/BankStock.lua")
dofile("Core/BankShare.lua")
local S, B = AngryMurlocs.BankShare, AngryMurlocs.BankLog
local fails = 0
local function check(name, cond, extra)
  if cond then print("OK  " .. name) else
    fails = fails + 1
    print("FAIL " .. name .. (extra ~= nil and (" (" .. tostring(extra) .. ")") or ""))
  end
end
local now = 1700000000
local function Body(msg) return (msg:gsub("^BKD|", "")) end
local item = { t = now - 7200, tab = 2, kind = "deposit", who = "Мира", item = 100, name = "[Trank]", count = 5 }
local gold = { t = now - 3600, kind = "depositMoney", who = "Grimm", money = 123456789 }

local out = S.Encode({ item, gold })
check("one message", #out == 1 and out[1]:match("^BKD|1|") ~= nil)
local back = S.Decode(Body(out[1]), now)
check("item back", back[1].kind == "deposit" and back[1].who == "Мира" and back[1].item == 100 and back[1].count == 5
  and back[1].tab == 2 and back[1].t == item.t)
check("gold back", back[2].kind == "depositMoney" and back[2].money == 123456789 and back[2].who == "Grimm")

-- every kind goes out and comes back as it was
for _, kind in ipairs({ "deposit", "withdraw", "move", "depositMoney", "withdrawMoney", "repair", "buyTab", "withdrawForTab" }) do
  local r = S.Decode(Body(S.Encode({ { t = now, tab = 1, kind = kind, who = "Mira", item = 1, count = 1, money = 5 } })[1]), now)[1]
  check("there and back: " .. kind, r.kind == kind and r.who == "Mira" and (r.money == 5 or r.item == 1))
end
check("unknown kind", #S.Encode({ { t = now, kind = "x", who = "Mira", money = 5 } }) == 0)
check("odd names refused", #S.Encode({ { t = now, tab = 1, kind = "deposit", who = "a;b", item = 1, count = 1 } }) == 0)

-- broken, old and future input
for _, bad in ipairs({ "", "1|", "2|i,1,1,1,1,x,1", "1|x," .. now .. ",1,1,1,x,1", "1|i," .. now .. ",1,1,x,1", "1|i,,,,,",
  "1|g," .. now .. ",0,x,1", "1|i," .. now .. ",1,1,0,x,1", "1|i," .. now .. ",99,1,1,x,1", "1|i," .. (now + 9999) .. ",1,1,1,x,1",
  "1|i," .. (now - S.KEEP - 10) .. ",1,1,1,x,1", "1|i," .. now .. ",1,1,1,a|cb,1" }) do
  check("refused: " .. bad, #S.Decode(bad, now) == 0)
end
check("good one next to a broken one", #S.Decode("1|kaputt;g," .. now .. ",5,Mira,1", now) == 1)
check("nil", #S.Decode(nil, now) == 0)

check("no amount", #S.Decode("1|i," .. now .. ",1,1,1,x", now) == 0 and #S.Decode("1|i," .. now .. ",1,1,1,x,0", now) == 0
  and #S.Decode("1|i," .. now .. ",1,1,1,x,101", now) == 0)
check("valid one passes", #S.Decode("1|i," .. now .. ",1,1,1,x,1", now) == 1)

-- equal stacks
local five = { item, item, item, item, item, gold }
local packed = S.Encode(five)
check("equal stacks in one record", #packed == 1 and packed[1]:find("Мира,5", 1, true) ~= nil, packed[1])
check("five come back", #S.Decode(Body(packed[1]), now) == 6)

-- size and amount
local store = B.Ensure({})
for i = 1, 400 do
  B.Add(store, { t = now - i * 60, tab = 1, kind = "deposit", who = "Nessa Kiemenklau" .. i, item = 100000 + i, name = "", count = 20 })
  B.Add(store, { t = now - i * 60, tab = 1, kind = "withdraw", who = "Geheimer" .. i, item = 100000 + i, name = "", count = 20 })
end
local recent = S.Recent(store, now)
check("all of them", #recent == 800, #recent)
check("newest first", recent[1].t == now - 60)
local msgs, got = S.Encode(recent), 0
for _, m in ipairs(msgs) do
  if #m > 250 then check("fits one message", false, #m) end
  got = got + #S.Decode(Body(m), now)
end
check("all arrive", got == #recent, got)

check("impossible item number", #S.Decode("1|i," .. now .. ",1,2147483648,1,Mira,1", now) == 0
  and #S.Decode("1|i," .. now .. ",1,2147483647,1,Mira,1", now) == 1)

-- checksums by day
do
  local D = 86400
  local function With(list) local st = B.Ensure({}) B.Merge(st, list, now) return st end
  local function R(t, who, count) return { t = t, tab = 1, kind = "deposit", who = who, item = 7, name = "", count = count or 1 } end
  local a = With({ R(now - 60, "A"), R(now - 2 * D, "B"), R(now - 9 * D, "C") })
  local b = With({ R(now - 9 * D, "C"), R(now - 60, "A"), R(now - 2 * D, "X") })
  local day = math.floor((now - 2 * D) / D)
  local diff = S.Differ(S.Sums(a, now), S.Sums(b, now))
  check("only the day that differs", diff and diff[day] and next(diff, next(diff)) == nil)
  check("equal ones do not differ", S.Differ(S.Sums(a, now), S.Sums(With(a.items), now)) == nil)
  check("nor a day later", S.Differ(S.Sums(a, now), S.Sums(a, now + D)) == nil)
  check("five equal are not four", S.Differ(S.Sums(With({ R(now, "A"), R(now, "A") }), now), S.Sums(With({ R(now, "A") }), now)) ~= nil)
  local msg = S.EncodeSums(S.Sums(a, now), true)
  local back, asking = S.DecodeSums((msg:gsub("^BKQ|", "")))
  check("there and back in one message", #msg <= 250 and asking and S.Differ(back, S.Sums(a, now)) == nil, #msg)
  check("broken question", S.DecodeSums("1|1|5|abc") == nil and S.DecodeSums(nil) == nil and S.DecodeSums("1|0|0") == nil)
  check("missing: only that day", #S.Missing(a, now, diff, {}) == 1 and S.Missing(a, now, diff, {})[1].who == "B")
  check("heard: nothing missing", #S.Missing(a, now, diff, { [S.Text(a.items[2])] = 1 }) == 0)
  local two = With({ R(now, "A"), R(now, "A") })
  check("equal ones go together", #S.Missing(two, now, { [math.floor(now / D)] = true }, { [S.Text(two.items[1])] = 1 }) == 2)
  B.Merge(a, { R(now - 900, "A") }, now)
  check("own reading keeps the time", a.items[1].t == now - 60)
  B.Merge(a, { R(now - 900, "A") }, now, true)
  check("from others the earlier time stays", a.items[1].t == now - 900 and #a.items == 3)
end

print("\n" .. fails .. " failures")
os.exit(fails == 0 and 0 or 1)
