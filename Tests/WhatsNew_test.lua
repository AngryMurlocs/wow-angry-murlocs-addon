-- The page "What is new?": texts complete and short, pictures and pages exist.
-- How to write entries: .claude/skills/whats-new/SKILL.md
-- From repo root: luajit Tests/WhatsNew_test.lua
AngryMurlocs = {}
dofile("UI/WhatsNew.lua")
local fails = 0
local function check(name, cond, extra)
  if cond then print("OK  " .. name) else
    fails = fails + 1
    print("FAIL " .. name .. (extra ~= nil and (" (" .. tostring(extra) .. ")") or ""))
  end
end
local function Length(s) return select(2, s:gsub("[^\128-\191]", "")) end
local function Number(v)
  local a, b, c = tostring(v):match("^(%d+)%.(%d+)%.(%d+)$")
  return a and a * 1e6 + b * 1e3 + c
end

-- pages are the ones registered with Window:AddPage
local pages = {}
for line in io.lines("AngryMurlocs.toc") do
  local path = line:gsub("\r", ""):gsub("\\", "/")
  if path:match("^UI/.+%.lua$") then
    local f = assert(io.open(path, "rb"))
    for id in f:read("*a"):gmatch('Window:AddPage%("(%w+)"') do pages[id] = true end
    f:close()
  end
end
local TABS = { me = true, toasts = true, map = true, window = true }

local list = AngryMurlocs.WhatsNew
check("one to ten versions", #list >= 1 and #list <= 10, #list)
for i, v in ipairs(list) do
  local name = tostring(v.version)
  check(name .. " is X.Y.Z", Number(v.version) ~= nil)
  check(name .. " newest first", i == 1 or (Number(v.version) or 0) < (Number(list[i - 1].version) or 0))
  check(name .. " one to eight entries", #v >= 1 and #v <= 8, #v)
  for n, e in ipairs(v) do
    local at = name .. " entry " .. n
    local f = io.open("Media/V2/Icon" .. tostring(e.icon) .. ".tga", "rb")
    check(at .. " picture exists", f ~= nil, e.icon)
    if f then f:close() end
    check(at .. " page exists", pages[e.page] == true, e.page)
    check(at .. " settings area exists", e.tab == nil or e.page == "options" and TABS[e.tab] == true, e.tab)
    for _, lang in ipairs({ "de", "en" }) do
      local title, text = (e[lang] or {})[1] or "", (e[lang] or {})[2] or ""
      check(at .. " title " .. lang, title ~= "" and Length(title) <= 32, Length(title))
      check(at .. " sentence " .. lang, text ~= "" and Length(text) <= 80, Length(text))
    end
  end
end
print(fails .. " failures")
os.exit(fails == 0 and 0 or 1)
