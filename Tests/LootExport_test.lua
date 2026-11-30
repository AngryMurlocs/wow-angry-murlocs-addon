-- From repo root: luajit Tests/LootExport_test.lua
-- Builds the shared fixture (Tests/fixtures, same files as the website repo)
-- through LootLogic and checks the export string byte for byte.
AngryMurlocs = AngryMurlocs or {}
dofile("Core/LootLogic.lua")
dofile("Core/LootExport.lua")

local LL = AngryMurlocs.LootLogic
local X = AngryMurlocs.LootExport

local fails = 0
local function check(name, cond)
  if cond then
    print("OK  " .. name)
  else
    fails = fails + 1
    print("FAIL " .. name)
  end
end

local function Read(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end

local FIX_PAYLOAD = Read("Tests/fixtures/loot-export-fixture.payload.txt")
local FIX_STRING = Read("Tests/fixtures/loot-export-fixture.txt")

check("fixture files have no CR (byte-identical copies)", not FIX_PAYLOAD:find("\r") and not FIX_STRING:find("\r"))

-- Primitives --------------------------------------------------------------
check("base64 empty", X.Base64("") == "")
check("base64 f", X.Base64("f") == "Zg==")
check("base64 fo", X.Base64("fo") == "Zm8=")
check("base64 foo", X.Base64("foo") == "Zm9v")
check("base64 foobar", X.Base64("foobar") == "Zm9vYmFy")
check("base64 high bytes", X.Base64("\255\254\253") == "//79")
check("base64 round trip utf8", X.Base64Decode(X.Base64("Jörn Äxtebrecher")) == "Jörn Äxtebrecher")
check("adler32 Wikipedia", X.Adler32("Wikipedia") == "11e60398")
check("adler32 empty", X.Adler32("") == "00000001")
check("field strips pipe and control chars", X.Field("a|b\nc\td\1e") == "abcde")
check("field nil is empty", X.Field(nil) == "")
check("field number is integer", X.Field(1796062260) == "1796062260")
check("field keeps utf8", X.Field("Jörn") == "Jörn")

-- Fixture through LootLogic -------------------------------------------------
local MASTER = "Grubb Steinfaust"
local ev = LL.NewEvening(MASTER, 1796061600, "Geschmolzener Kern")
LL.AddBoss(ev, 663, "Lucifron", 1796062200)
check("boss dedup", LL.AddBoss(ev, 663, "Lucifron", 1796062210) == nil)

local enc = LL.RecentEncounter(ev, 1796062260)
check("drop belongs to last boss", enc == 663)
local e1 = LL.AddItem(ev, { itemId = 18870, name = "Helm der Lavawut", quality = 4, encounterId = enc }, 1796062260)
local e2 = LL.AddItem(ev, { itemId = 16800, name = "Arkanistenstiefel", quality = 4, encounterId = enc }, 1796062260)
check("entry id format", e1.id == "Grubb Steinfaust-1796062260-1" and e2.id == "Grubb Steinfaust-1796062260-2")

local raid = { isRaider = true }
LL.StartRoll(e1, 1796062280, 20)
LL.SetEquipped(e1, "Mira Sturmklinge", 16866)
check("roll mira", LL.AddRoll(e1, "Mira Sturmklinge", 87, 1, 100, 1796062290, raid))
check("roll tok", LL.AddRoll(e1, "Tok Eisenzahn", 42, 1, 100, 1796062291, raid))
check("roll jörn", LL.AddRoll(e1, "Jörn Äxtebrecher", 87, 1, 100, 1796062293, raid))
local res = LL.FinishRoll(e1)
check("tie detected", res.kind == "tie" and #res.players == 2 and res.roll == 87)
LL.StartRoll(e1, 1796062305, 20, res.players)
check("tok may not re-roll", not LL.AddRoll(e1, "Tok Eisenzahn", 99, 1, 100, 1796062310, raid))
check("re-roll mira", LL.AddRoll(e1, "Mira Sturmklinge", 95, 1, 100, 1796062320, raid))
check("re-roll jörn", LL.AddRoll(e1, "Jörn Äxtebrecher", 12, 1, 100, 1796062322, raid))
res = LL.FinishRoll(e1)
check("winner after re-roll", res.kind == "winner" and res.player == "Mira Sturmklinge" and res.roll == 95)
check("state confirm", e1.state == "confirm")
LL.Award(e1, res.player, "roll", 1796062330, {
  roll = res.roll, prevId = LL.EquippedFor(e1, res.player), prevName = "Helm des Wildherzens",
})
check("state awarded", e1.state == "awarded")

LL.Award(e2, "Tok Eisenzahn", "manual", 1796062400)

-- Trade of the helm to Mira settles the award.
local tr = LL.MatchTrade(ev, "Mira Sturmklinge", { 18870 }, 1796062500)
check("trade delivers award", #tr == 1 and tr[1].action == "delivered" and e1.state == "delivered")

local e3 = LL.AddItem(ev, { itemId = 17010, name = "Feuerkern", quality = 3,
  encounterId = LL.RecentEncounter(ev, 1796063100) }, 1796063100)
check("old boss not attached", e3.encounterId == nil and e3.id == "Grubb Steinfaust-1796063100-3")
LL.Award(e3, MASTER, "bank", 1796063110, { keep = true })
check("bank keeps item", e3.state == "delivered" and #e3.deliveries == 0)
LL.EndEvening(ev, 1796076000)

local meta = { exportedAt = 1796076000, version = "0.12.0" }
local payload = X.BuildPayload(ev, meta)
check("payload matches fixture", payload == FIX_PAYLOAD)
if payload ~= FIX_PAYLOAD then
  print("--- got ---\n" .. payload .. "\n--- want ---\n" .. FIX_PAYLOAD)
end
local str = X.Build(ev, meta)
check("string matches fixture", str == FIX_STRING)
check("open round trip", X.Open(FIX_STRING) == FIX_PAYLOAD)
check("open ignores whitespace", X.Open(FIX_STRING:sub(1, 40) .. "\n  " .. FIX_STRING:sub(41)) == FIX_PAYLOAD)
local broken = FIX_STRING:gsub("!(%x+)$", "!00000000")
check("open detects checksum", select(2, X.Open(broken)) == "checksum")

-- Running evening: empty end field; hostile names are cleaned.
local ev2 = LL.NewEvening("Grubb", 100, "Ony|xia")
local e = LL.AddItem(ev2, { itemId = 1, name = "Bad|Name\n", quality = 9 }, 101)
LL.Award(e, "Evil|Guy", "manual", 102)
local p2 = X.BuildPayload(ev2, { exportedAt = 103, version = "1" })
check("running evening has empty end", p2:find("\nR|100||Onyxia\n", 1, true) ~= nil)
check("pipes stripped from names", p2:find("\nW|Grubb-101-1|EvilGuy|102|manual|||", 1, true) ~= nil)
check("no trailing newline", p2:sub(-1) ~= "\n")
check("item line", p2:find("\nI|Grubb-101-1|1|BadName|9|101|\n", 1, true) ~= nil)

print(string.format("\n%d failures", fails))
if fails > 0 then
  error(fails .. " test failures")
end
