-- Pure WorkshopLogic create-form helpers (due/date/qty/item rows).
-- From repo root: luajit Tests/WorkshopCreateForm_test.lua
dofile("Core/WorkshopLogic.lua")
local WL = AngryMurlocs.WorkshopLogic

local fails = 0
local function check(name, cond, extra)
  if cond then
    print("OK  " .. name)
  else
    fails = fails + 1
    print("FAIL " .. name .. (extra and (" (" .. tostring(extra) .. ")") or ""))
  end
end

-- FormatDueAt tones
do
  check("FormatDueAt nil due", WL.FormatDueAt(nil, 100) == nil)
  check("FormatDueAt zero due", WL.FormatDueAt(0, 100) == nil)
  check("FormatDueAt neg due", WL.FormatDueAt(-1, 100) == nil)

  local now = os.time({ year = 2024, month = 6, day = 15, hour = 12, min = 0, sec = 0, isdst = false })
  local earlier = now - 3600
  local laterSameDay = now + 3600
  local tomorrow = now + 86400
  local yesterday = now - 86400

  local text, tone = WL.FormatDueAt(earlier, now)
  check("FormatDueAt overdue tone", tone == "overdue", tone)
  check("FormatDueAt overdue text local", type(text) == "string" and not text:find("^%d%d%d%d%d%d%d%d+$"), text)
  check("FormatDueAt overdue has date dots", text and text:find("%d%d%.%d%d%.%d%d%d%d"), text)

  text, tone = WL.FormatDueAt(laterSameDay, now)
  check("FormatDueAt today tone", tone == "today", tone)

  text, tone = WL.FormatDueAt(tomorrow, now)
  check("FormatDueAt future tone", tone == "future", tone)

  text, tone = WL.FormatDueAt(yesterday, now)
  check("FormatDueAt yesterday overdue", tone == "overdue", tone)

  -- Same calendar day but already past → overdue wins over today
  text, tone = WL.FormatDueAt(earlier, now)
  check("FormatDueAt past-today is overdue", tone == "overdue", tone)
end

-- ParseLocalDateTime good/bad
do
  -- Winter date avoids DST hour skew when os.time uses isdst=false.
  local t, err = WL.ParseLocalDateTime("15.01.2024", "14:30")
  check("ParseLocalDateTime good", type(t) == "number" and err == nil, err)
  local back = os.date("*t", t)
  check("ParseLocalDateTime fields", back.year == 2024 and back.month == 1 and back.day == 15
    and back.hour == 14 and back.min == 30)

  t, err = WL.ParseLocalDateTime("15.01.2024", "9:5")
  check("ParseLocalDateTime H:M ok", type(t) == "number" and err == nil, err)
  back = os.date("*t", t)
  check("ParseLocalDateTime H:M fields", back.hour == 9 and back.min == 5)

  t, err = WL.ParseLocalDateTime("15.6.2024", "14:30")
  check("ParseLocalDateTime bad_date short month", t == nil and err == "bad_date", err)

  t, err = WL.ParseLocalDateTime("15.06.24", "14:30")
  check("ParseLocalDateTime bad_date short year", t == nil and err == "bad_date", err)

  t, err = WL.ParseLocalDateTime("15.06.2024", "25:00")
  check("ParseLocalDateTime bad_time hour", t == nil and err == "bad_time", err)

  t, err = WL.ParseLocalDateTime("15.06.2024", "12:60")
  check("ParseLocalDateTime bad_time min", t == nil and err == "bad_time", err)

  t, err = WL.ParseLocalDateTime("15.06.2024", "noon")
  check("ParseLocalDateTime bad_time junk", t == nil and err == "bad_time", err)

  t, err = WL.ParseLocalDateTime("31.02.2024", "12:00")
  check("ParseLocalDateTime invalid day", t == nil and err == "invalid", err)
end

-- FormatLocalDateTimeParts round-trip
do
  local due = WL.ParseLocalDateTime("03.01.2025", "08:05")
  local d, tm = WL.FormatLocalDateTimeParts(due)
  check("FormatLocalDateTimeParts date", d == "03.01.2025", d)
  check("FormatLocalDateTimeParts time", tm == "08:05", tm)
  check("FormatLocalDateTimeParts nil", WL.FormatLocalDateTimeParts(nil) == nil)
end

-- qty: 1000 valid, MAX_PLEDGE+1 invalid (no silent clamp)
do
  check("ParseCreateQty 1000", WL.ParseCreateQty("1000") == 1000)
  check("IsValidCreateQty 1000", WL.IsValidCreateQty(1000) == true)
  check("ParseCreateQty MAX+1", WL.ParseCreateQty(tostring(WL.MAX_PLEDGE + 1)) == WL.MAX_PLEDGE + 1)
  check("IsValidCreateQty MAX+1", WL.IsValidCreateQty(WL.MAX_PLEDGE + 1) == false)
  check("IsValidCreateQty MAX", WL.IsValidCreateQty(WL.MAX_PLEDGE) == true)
  check("IsValidCreateQty 0", WL.IsValidCreateQty(0) == false)
  check("ParseCreateQty junk", WL.ParseCreateQty("abc") == nil)
  check("ParseCreateQty empty", WL.ParseCreateQty("") == nil)
end

-- ValidateCreateItemRows: incomplete row 2
do
  local items, err, idx = WL.ValidateCreateItemRows({
    { itemId = 118, qty = 10, text = "potion" },
    { text = "flask", itemId = nil, qty = 5 },
  })
  check("incomplete row2 need_item", items == nil and err == "need_item" and idx == 2, err)

  items, err, idx = WL.ValidateCreateItemRows({
    { itemId = 118, qty = 10 },
    { itemId = 2287, qty = nil, text = "ration" },
  })
  check("incomplete row2 need_qty", items == nil and err == "need_qty" and idx == 2, err)

  items, err = WL.ValidateCreateItemRows({
    { text = "", itemId = nil },
    { itemId = 118, qty = 3 },
  })
  check("skip empty then ok", items and #items == 1 and items[1].itemId == 118 and items[1].targetQty == 3, err)

  items, err = WL.ValidateCreateItemRows({})
  check("no rows need_items", items == nil and err == "need_items", err)
end

-- merge overflow
do
  local half = math.floor(WL.MAX_PLEDGE / 2) + 1
  local items, err, id = WL.ValidateCreateItemRows({
    { itemId = 118, qty = half },
    { itemId = 118, qty = half },
  })
  check("merge overflow", items == nil and err == "qty_overflow" and id == 118, err)

  items, err = WL.ValidateCreateItemRows({
    { itemId = 118, qty = 10 },
    { itemId = 118, qty = 5 },
    { itemId = 2287, qty = 2 },
  })
  check("merge sum ok", items and #items == 2, err)
  check("merge 118=15", items and items[1].itemId == 118 and items[1].targetQty == 15)
  check("merge 2287=2", items and items[2].itemId == 2287 and items[2].targetQty == 2)
end

print(string.format("%d failures", fails))
os.exit(fails == 0 and 0 or 1)
