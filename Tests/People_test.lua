-- Pure role/main rules. From repo root: luajit Tests/People_test.lua
AngryMurlocs = {}
dofile("Core/Protocol.lua")
dofile("Core/BankStock.lua")
dofile("Core/People.lua")
local P = AngryMurlocs.People
local fails = 0
local function check(name, cond, extra)
  if cond then print("OK  " .. name) else
    fails = fails + 1
    print("FAIL " .. name .. (extra ~= nil and (" (" .. tostring(extra) .. ")") or ""))
  end
end
local key = function(n) return n and n ~= "" and n:lower() or nil end
local function member(k) return k ~= "gone" end

check("encode", P.Encode("TANK", "Mira-Zahn", 5) == "ME|1|TANK|Mira-Zahn|5||")
check("encode empty", P.Encode(nil, nil, 7) == "ME|1|||7||")
check("encode drops unknown role", P.Encode("KING", "", 7) == "ME|1|||7||")
local r = P.Decode("1|HEAL|Mira-Zahn|9")
check("decode", r and r.role == "HEAL" and r.main == "Mira-Zahn" and r.t == 9)
check("decode empty", P.Decode("1|||9") ~= nil)
for _, bad in ipairs({ "", "1|HEAL", "1|KING|a|9", "1|HEAL|a|0", "1|HEAL|a|x", "x|HEAL|a|9",
  "1|HEAL|" .. ("a"):rep(120) .. "|9", "1|HEAL|a|9.5", "1|HEAL|a\1|9" }) do
  check("decode rejects " .. bad:sub(1, 14), P.Decode(bad) == nil)
end
check("later version may append fields", P.Decode("2|DPS|a|9|new") ~= nil)

local long = ("Ж"):rep(12) .. " " .. ("Ж"):rep(12) .. "-Realmname"
check("long Cyrillic main survives", P.Decode(P.Encode("", long, 9):sub(4)).main == long)

local s = {}
check("put new", P.Put(s, "a", { role = "DPS", main = "", t = 10 }) == true)
check("put same is unchanged", P.Put(s, "a", { role = "DPS", main = "", t = 10 }) == false)
check("older ignored", P.Put(s, "a", { role = "TANK", main = "", t = 9 }) == false and s.a.role == "DPS")
check("newer wins", P.Put(s, "a", { role = "TANK", main = "", t = 11 }) == true and s.a.role == "TANK")
check("no key", P.Put(s, nil, { role = "TANK", main = "", t = 11 }) == false)

s = { twink = { role = "", main = "Boss", t = 1 }, x = { role = "", main = "Y", t = 1 },
  y = { role = "", main = "X", t = 1 }, me = { role = "", main = "Me", t = 1 },
  left = { role = "", main = "Gone", t = 1 }, chain = { role = "", main = "Twink", t = 1 } }
check("main shown", P.MainOf(s, "twink", key, member) == "Boss")
check("circle hidden", P.MainOf(s, "x", key, member) == nil)
check("self hidden", P.MainOf(s, "me", key, member) == nil)
check("main left guild", P.MainOf(s, "left", key, member) == nil)
check("chain hidden", P.MainOf(s, "chain", key, member) == nil)
check("unknown", P.MainOf(s, "nobody", key, member) == nil)

-- second role
r = P.Decode(P.Encode("DPS", "", 9, "TANK", true):sub(4))
check("second role and answered main", r.role2 == "TANK" and r.said == true)
check("second role equal to the first is dropped", P.Encode("DPS", "", 9, "DPS") == "ME|1|DPS||9||")
check("only a second role is none", P.Encode("", "", 9, "DPS") == "ME|1|||9||")
check("message without the new fields", P.Decode("1|DPS||9").role2 == "" and not P.Decode("1|DPS||9").said)

-- officers only fill gaps
local set = { a = { role = "TANK", role2 = "DPS", main = "Boss", by = "Chef", t = 5 } }
local e = P.Effective({}, set, "a")
check("gap filled", e.role == "TANK" and e.role2 == "DPS" and e.main == "Boss" and e.roleBy == "Chef" and e.mainBy == "Chef")
e = P.Effective({ a = { role = "HEAL", main = "", t = 1 } }, set, "a")
check("own role wins, even if older", e.role == "HEAL" and e.role2 == "" and e.ownRole and not e.roleBy and e.main == "Boss")
e = P.Effective({ a = { role = "", main = "", said = true, t = 1 } }, set, "a")
check("own main wins", e.main == "" and e.ownMain and e.role == "TANK")
check("main of an entry", P.MainOf({}, "a", key, member, set) == "Boss")

local function Rec(name, t, role, by) return { name = name, role = role or "DPS", role2 = "", main = "", by = by or "Chef", t = t } end
local one, two = {}, {}
P.PutSet(one, "a", Rec("A", 5, "DPS")) P.PutSet(one, "a", Rec("A", 5, "TANK"))
P.PutSet(two, "a", Rec("A", 5, "TANK")) P.PutSet(two, "a", Rec("A", 5, "DPS"))
check("same second: same result everywhere", one.a.role == two.a.role and not P.Differ(P.SetSums(one), P.SetSums(two)))
check("older entry ignored", not P.PutSet(one, "a", Rec("A", 4)))
check("separators refused", not P.PutSet(one, "b", Rec("B;x", 4)) and not P.PutSet(one, "b", Rec("B", 4, "DPS", "")))
local many = {}
for i = 1, 30 do many[i] = Rec("Murloc Nummer" .. i .. "-Realm", i) end
local back, longest = {}, 0
for _, msg in ipairs(P.EncodeSet(many)) do
  longest = math.max(longest, #msg)
  for _, got in ipairs(P.DecodeSet(msg:sub(5))) do back[#back + 1] = got end
end
check("list survives the wire", #back == 30 and back[30].name == many[30].name and back[30].t == 30 and longest <= 250, longest)
check("broken entries left out", #P.DecodeSet("1|A,KING,,,B,5;A,DPS,,,B,5;x") == 1 and #P.DecodeSet("") == 0)
local sums, asking = P.DecodeSums(P.EncodeSums(P.SetSums(one), true):sub(5))
check("checksums survive the wire", asking and not P.Differ(sums, P.SetSums(one)) and P.Differ(sums, P.SetSums({})) ~= nil)
check("broken checksums", P.DecodeSums("1|1|5,6") == nil and P.DecodeSums("x") == nil)
print(fails .. " failures")
os.exit(fails == 0 and 0 or 1)
