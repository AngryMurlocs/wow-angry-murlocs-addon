-- Rules for bank contents and requests. From repo root: luajit Tests/BankRequests_test.lua
AngryMurlocs = {}
dofile("Core/BankStock.lua")
dofile("Core/BankRequests.lua")
local S, R = AngryMurlocs.BankStock, AngryMurlocs.BankRequests
local fails = 0
local function check(name, cond, extra)
  if cond then print("OK  " .. name) else
    fails = fails + 1
    print("FAIL " .. name .. (extra ~= nil and (" (" .. tostring(extra) .. ")") or ""))
  end
end
local now = 1700000000
local function Body(msg) return (msg:gsub("^%u+|", "", 1)) end

-- contents
local rec = S.Record(now, { [100] = 25, [7] = 1 })
local tab, back, name = S.Decode(Body(S.Encode(2, rec, "Kräuter|")), now)
check("tab comes back", tab == 2 and back.items[100] == 25 and back.items[7] == 1 and back.h == rec.h and back.t == now and name == "Kräuter")
check("empty tab", next(select(2, S.Decode(Body(S.Encode(1, S.Record(now, {}), "")), now)).items) == nil)
for _, bad in ipairs({ "", "1|0|5||1:1", "1|1|" .. (now + 999) .. "||1:1", "1|1|5||1:0", "1|1|5||1:1,1:2", "1|1|5||1", "2|1|5||1:1" }) do
  check("contents refused: " .. bad, S.Decode(bad, now) == nil)
end
local st = {}
check("first reading", S.Put(st, 1, S.Record(now - 50, { [1] = 2 })) == "new")
check("older refused", S.Put(st, 1, S.Record(now - 60, { [1] = 9 })) == nil and st.stock[1].items[1] == 2)
check("same again only newer", S.Put(st, 1, S.Record(now, { [1] = 2 })) == "time")
st.balance = { t = now, money = 12840000 }
local list = S.DecodeList(Body(S.EncodeList(st, true)), now)
check("list", list.asking and list.tabs[1].t == now and list.tabs[1].h == st.stock[1].h and list.balance.money == 12840000)
check("empty list", next(S.DecodeList(Body(S.EncodeList({}, false)), now).tabs) == nil)
check("broken list", S.DecodeList("1|1|1,2|", now) == nil and S.DecodeList(nil, now) == nil)

-- rights
local rights = {}
check("rights", S.PutRight(rights, "Jäger", now, "21") == "new" and S.Right(rights, "Jäger", 1) == 2 and S.Right(rights, "Jäger", 2) == 1
  and S.Right(rights, "Jäger", 5) == 0)
check("other rank: not known", S.Right(rights, "Orakel", 1) == nil and S.Right({}, nil, 1) == nil)
check("older reading loses", S.PutRight(rights, "Jäger", now - 1, "00") == nil and S.Right(rights, "Jäger", 1) == 2)
check("the same again on the same day is no news", S.SeenRight(rights, "Jäger", now + 60, "21") == nil)
check("but a change is", S.SeenRight(rights, "Jäger", now + 60, "11") == "new" and S.Right(rights, "Jäger", 1) == 1)
for i = 1, 30 do S.PutRight(rights, "Rang" .. i, i, "1") end
local ranks = 0
for _ in pairs(rights.rights) do ranks = ranks + 1 end
check("old ranks are dropped", ranks == 20 and S.Right(rights, "Jäger", 1) == 1, ranks)

-- requests
local same = function(a, b) return a == b end
local store = {}
local function New(who, count) return R.New(store, { who = who, item = 100, count = count or 5, tab = 2, note = "Für|Raid" }, now, math.random(1e6), same) end
local r = New("Mira")
check("open", r.s == "open" and r.note == "Für Raid")
check("nobody decides the own one", R.Act(store, r.id, "approve", "Mira", now, nil, same) == nil and R.Act(store, r.id, "give", "Mira", now, nil, same) == nil)
check("nobody cancels another's", R.Act(store, r.id, "cancel", "Anna", now, nil, same) == nil)
check("nothing reserved yet", ((R.Reserved(store)[2] or {})[100] or 0) == 0)
R.Act(store, r.id, "approve", "Anna", now + 5, nil, same)
check("approved and reserved", r.s == "approved" and r.by == "Anna" and ((R.Reserved(store)[2] or {})[100] or 0) == 5 and ((R.Reserved(store)[1] or {})[100] or 0) == 0)
check("approved once", R.Act(store, r.id, "approve", "Bert", now + 6, nil, same) == nil)
R.Act(store, r.id, "give", "Bert", now + 9, nil, same)
check("handed over", r.s == "given" and r.by == "Anna" and r.giver == "Bert" and ((R.Reserved(store)[2] or {})[100] or 0) == 0)
check("over is over", R.Act(store, r.id, "cancel", "Mira", now + 10, nil, same) == nil)
local d, live = R.Decode(Body(R.Encode(r, true)), now + 20)
check("wire", live and d.who == "Mira" and d.giver == "Bert" and d.given == now + 9 and d.at == now + 5 and d.note == "Für Raid" and R.Encode(d) == R.Encode(r))
for i, bad in ipairs({ "", "1|1|x|M|1|1|1|5||open|||||", "1|1|5-1|M|1|0|1|5||open|||||", "1|1|5-1|M|1|1|1|5||approved|||||",
  "1|1|5-1|M|1|1|1|5||given|A|6||||", "1|1|5-1||1|1|1|5||open|||||", "1|1|5-1|M|1|1|1|5||weg|||||", "1|1|5-1|M|1|1|1|9||approved|A|6|||" }) do
  check("request refused " .. i, R.Decode(bad, now) == nil)
end
for _ = 1, R.MAX_OPEN do New("Viel") end
local none, why = New("Viel")
check("limit of open ones", none == nil and why == "many")

-- receiving
local function Who(sender, isLive) return { sender = sender, live = isLive, same = same, may = function(n) if n == "Zulu" then return false end end } end
local function Copy(x) local c = {} for k, v in pairs(x) do c[k] = v end return c end
local function With(x, t) x = Copy(x) for k, v in pairs(t) do x[k] = v end return x end
local base = { id = "5-1", who = "Mira", item = 1, count = 2, tab = 1, t = now, note = "", s = "open" }
local other = {}
check("somebody else cannot ask for Mira", R.Take(other, Copy(base), Who("Zul", true)) == nil)
check("asked", R.Take(other, Copy(base), Who("Mira", true)) ~= nil)
check("again: nothing new", R.Take(other, Copy(base), Who("Mira", true)) == nil)
local yes = With(base, { s = "approved", by = "Anna", at = now + 9 })
check("decision only from its author", R.Take(other, Copy(yes), Who("Zul", true)) == nil)
check("own approval refused", R.Take(other, With(yes, { by = "Mira" }), Who("Mira", true)) == nil)
check("known without the right: refused", R.Take({}, With(yes, { by = "Zulu" }), Who("Zulu", true)) == nil)
check("any rank may decide", R.Take({}, With(yes, { by = "Neu" }), Who("Neu", true)) ~= nil)
check("other amount refused", R.Take(other, With(yes, { count = 50 }), Who("Anna", true)) == nil)
check("approved arrives", R.Take(other, Copy(yes), Who("Anna", true)) ~= nil)
check("earlier decision wins", R.Take(other, With(yes, { by = "Bert", at = now + 3 }), Who("Bert", true)) ~= nil and other.requests["5-1"].by == "Bert")
check("later one loses", R.Take(other, Copy(yes), Who("Anna", true)) == nil)
check("step back refused", R.Take(other, Copy(base), Who("Mira", true)) == nil)
check("passed on by anybody", R.Take({}, Copy(yes), Who("Zul", false)) ~= nil)

-- two orders of arrival, one result
local no = With(base, { s = "declined", by = "Bert", at = now + 9, reason = "x" })
local a, b = {}, {}
for _, x in ipairs({ base, yes, no }) do R.Take(a, Copy(x), Who("Z", false)) end
for _, x in ipairs({ no, yes, base }) do R.Take(b, Copy(x), Who("Z", false)) end
check("same result everywhere", R.Sums(a) == R.Sums(b) and a.requests["5-1"].s == "declined")

-- checksums
check("equal: nothing differs", R.Differ(R.Sums(a), R.Sums(b)) == nil)
R.Take(b, With(base, { id = "6-2" }), Who("Z", false))
local diff = R.Differ(R.Sums(a), R.Sums(b))
local n = 0
for _ in pairs(diff) do n = n + 1 end
check("one more: one group", n == 1 and diff[R.Group("6-2")])
local sums, asking = R.DecodeSums(Body(R.EncodeSums(b, true)))
check("question", sums == R.Sums(b) and asking)
check("question fits one message", #R.EncodeSums(b, true) <= 250 and R.DecodeSums("1|1|abc") == nil)

-- history stays, but not for ever
local big = {}
for i = 1, R.KEEP_CLOSED + 50 do
  R.Take(big, { id = i .. "-1", who = "M" .. i, item = 1, count = 1, tab = 1, t = i, note = "", s = "canceled", by = "M" .. i, at = i }, Who("Z", false))
end
n = 0
for _ in pairs(big.requests) do n = n + 1 end
check("oldest closed ones go", n == R.KEEP_CLOSED and big.requests["1-1"] == nil and big.requests[(R.KEEP_CLOSED + 50) .. "-1"] ~= nil)

print("\n" .. fails .. " failures")
os.exit(fails == 0 and 0 or 1)
