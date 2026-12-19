-- Pure WorkshopItemSearch tests.
-- From repo root: luajit Tests/WorkshopItemSearch_test.lua
dofile("Core/WorkshopItemSearch.lua")
local WIS = AngryMurlocs.WorkshopItemSearch

local fails = 0
local function check(name, cond, extra)
  if cond then
    print("OK  " .. name)
  else
    fails = fails + 1
    print("FAIL " .. name .. (extra and (" (" .. tostring(extra) .. ")") or ""))
  end
end

check("parse link", WIS.ParseItemId("|cffffffff|Hitem:118:0:0:0|h[Potion]|h|r") == 118)
check("parse item: colon", WIS.ParseItemId("item:929") == 929)
check("parse plain id", WIS.ParseItemId("118") == 118)
check("reject decimal", WIS.ParseItemId("118.5") == nil)
check("reject zero", WIS.ParseItemId("0") == nil)
check("reject empty", WIS.ParseItemId("") == nil)
check("reject junk", WIS.ParseItemId("abc") == nil)
check("valid id ok", WIS.IsValidItemId(118) == true)
check("valid id reject 0", WIS.IsValidItemId(0) == false)
check("valid id reject nil", WIS.IsValidItemId(nil) == false)

local catalog = WIS.DedupeByItemId({
  { itemId = 118, name = "Minor Healing Potion" },
  { itemId = 118, name = "" }, -- dup weaker
  { itemId = 2447, name = "Peacebloom" },
  { itemId = 765, name = "Silverleaf" },
  { itemId = 99999, name = "" },
})
check("dedupe keeps one 118", #catalog == 4)
local names118 = 0
for i = 1, #catalog do
  if catalog[i].itemId == 118 and catalog[i].name == "Minor Healing Potion" then names118 = names118 + 1 end
end
check("dedupe prefers name", names118 == 1)

local hits = WIS.Filter("heil", {
  { itemId = 118, name = "Heiltrank" },
  { itemId = 858, name = "Geringer Heiltrank" },
  { itemId = 2447, name = "Friedensblume" },
}, 8)
check("name heil hits", #hits >= 2)
check("stable first is exact-ish rank", hits[1].itemId == 118 or hits[1].nameN == nil)
-- Stable: Heiltrank rank1 prefix of "heil"? "heiltrank" starts with heil → rank 1; Geringer has substring → rank 2
check("heiltrank before geringer", hits[1].itemId == 118)

-- Empty query matches all (rank 3); stable name then itemId, then truncate.
local truncated = WIS.Filter("", {
  { itemId = 3, name = "ccc" },
  { itemId = 1, name = "aaa" },
  { itemId = 2, name = "bbb" },
  { itemId = 4, name = "ddd" },
  { itemId = 5, name = "eee" },
}, 3)
check("truncate after stable sort", #truncated == 3)
check("sort by name then id", truncated[1].itemId == 1 and truncated[2].itemId == 2 and truncated[3].itemId == 3)

local herb = WIS.Filter("peace", catalog, 8)
check("herb reagent in catalog", #herb >= 1 and herb[1].itemId == 2447)

local unk = WIS.Filter("|Hitem:424242|h[x]|h", catalog, 8)
check("unknown link synthesizes", #unk >= 1 and unk[1].itemId == 424242)

check("selection valid label", WIS.SelectionStillValid("Heiltrank", 118, "Heiltrank") == true)
check("selection cleared on edit", WIS.SelectionStillValid("Heiltrankx", 118, "Heiltrank") == false)
check("selection valid via id text", WIS.SelectionStillValid("118", 118, "Heiltrank") == true)

local st = { loadToken = 0 }
local tA = WIS.NextLoadToken(st)
local tB = WIS.NextLoadToken(st)
check("stale A ignored after B", WIS.ShouldApplyLoad(tA, st.loadToken) == false)
check("B applies", WIS.ShouldApplyLoad(tB, st.loadToken) == true)

local gbank = WIS.BuildPublishFields({
  kind = "help",
  title = "bank job",
  items = { { itemId = 118, targetQty = 40 } },
  deliveryMethod = "guildbank",
  tabIndex = 3,
})
check("gbank fields tab", gbank and gbank.destination and gbank.destination.tabIndex == 3)

local mailAfter = WIS.BuildPublishFields({
  kind = "help",
  title = "mail job",
  items = { { itemId = 118, targetQty = 10 } },
  deliveryMethod = "mail",
  tabIndex = 3, -- leftover UI state must not stick
})
check("mail drops destination", mailAfter and mailAfter.destination == nil and mailAfter.deliveryMethod == "mail")

local term = WIS.BuildPublishFields({
  kind = "offer",
  title = "Enchant Thursday",
  items = {},
  deliveryMethod = "guildbank",
  tabIndex = 2,
})
check("empty items strips delivery", term and term.targetQty == nil and term.itemId == nil
  and term.deliveryMethod == nil and term.destination == nil and term.items == nil)

local merged = WIS.BuildPublishFields({
  kind = "help",
  title = "merge",
  items = {
    { itemId = 118, targetQty = 10 },
    { itemId = 2447, targetQty = 5 },
    { itemId = 118, targetQty = 15 },
  },
  deliveryMethod = "mail",
})
check("merge same id", merged and #merged.items == 2 and merged.items[1].targetQty == 25)
check("legacy sum target", merged and merged.targetQty == 30 and merged.itemId == 118)
check("encode spec", WIS.EncodeItemSpec(merged.items) == "118:25,2447:5")
check("decode spec", #WIS.DecodeItemSpec("118:25,2447:5") == 2)

local badId = WIS.BuildPublishFields({
  title = "x", items = { { itemId = 0, targetQty = 5 } }, deliveryMethod = "mail",
})
check("bad item becomes appointment", badId and badId.items == nil and badId.targetQty == nil)

local maxP = (AngryMurlocs.WorkshopLogic and AngryMurlocs.WorkshopLogic.MAX_PLEDGE) or 1000000
local over, oerr = WIS.BuildPublishFields({
  title = "over",
  items = { { itemId = 118, targetQty = maxP }, { itemId = 118, targetQty = 1 } },
  deliveryMethod = "mail",
})
check("merge overflow rejected", over == nil and oerr == "qty_overflow", oerr)

print(string.format("%d failures", fails))
if fails > 0 then os.exit(1) end
