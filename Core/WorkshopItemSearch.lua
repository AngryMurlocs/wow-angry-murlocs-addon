-- Pure Guild Workshop item-search helpers (no WoW APIs). CLI-testable.
local GR = AngryMurlocs or {}
AngryMurlocs = GR
local WIS = {}
GR.WorkshopItemSearch = WIS

WIS.MAX_SUGGESTIONS = 8

local function Trim(s)
  s = tostring(s or "")
  return (s:match("^%s*(.-)%s*$")) or s
end

function WIS.Normalize(s)
  s = tostring(s or "")
  s = string.lower(s)
  s = s:gsub("ä", "ae"):gsub("ö", "oe"):gsub("ü", "ue"):gsub("ß", "ss")
  s = s:gsub("%s+", " ")
  return Trim(s)
end

-- Parse item id from hyperlink, item:123, or plain digits. Rejects decimals / junk.
function WIS.ParseItemId(text)
  text = Trim(text)
  if text == "" then return nil end
  local id = text:match("|Hitem:(%d+)")
  if id then return tonumber(id) end
  id = text:match("^item:(%d+)$")
  if id then return tonumber(id) end
  id = text:match("item:(%d+)")
  if id and not text:find("%s") then return tonumber(id) end
  -- Plain numeric id: entire string must be digits (no decimal, no signs).
  if text:match("^%d+$") then
    local n = tonumber(text)
    if n and n >= 1 and n == math.floor(n) then return n end
  end
  return nil
end

-- Manual numeric id validity (display / publish gate).
function WIS.IsValidItemId(id)
  id = tonumber(id)
  if not id then return false end
  if id < 1 then return false end
  if id ~= math.floor(id) then return false end
  -- Guard absurd values (same order as WorkshopLogic MAX_PLEDGE scale for ids is loose).
  if id > 2147483647 then return false end
  return true
end

function WIS.SelectionStillValid(text, selectedId, selectedLabel)
  selectedId = tonumber(selectedId)
  if not selectedId then return false end
  text = Trim(text)
  if text == "" then return false end
  if selectedLabel and Trim(selectedLabel) == text then return true end
  local parsed = WIS.ParseItemId(text)
  return parsed == selectedId
end

-- Deduplicate by itemId; prefer entry with non-empty name.
function WIS.DedupeByItemId(entries)
  local byId = {}
  local order = {}
  for i = 1, #(entries or {}) do
    local e = entries[i]
    local id = tonumber(e and e.itemId)
    if id and id >= 1 then
      local prev = byId[id]
      if not prev then
        byId[id] = {
          itemId = id,
          name = tostring(e.name or ""),
          icon = e.icon,
        }
        order[#order + 1] = id
      else
        local newName = tostring(e.name or "")
        if (prev.name == "" or prev.name == nil) and newName ~= "" then
          prev.name = newName
        end
        if not prev.icon and e.icon then prev.icon = e.icon end
      end
    end
  end
  local out = {}
  for i = 1, #order do
    out[#out + 1] = byId[order[i]]
  end
  return out
end

local function RankMatch(queryN, nameN, itemId)
  if queryN == "" then return 3 end
  local idStr = tostring(itemId)
  if queryN == idStr or queryN == nameN then return 0 end
  if nameN:sub(1, #queryN) == queryN then return 1 end
  if nameN:find(queryN, 1, true) or idStr:find(queryN, 1, true) then return 2 end
  return nil
end

-- Stable sort by rank, name, itemId — then truncate to maxN.
function WIS.Filter(query, index, maxN)
  maxN = tonumber(maxN) or WIS.MAX_SUGGESTIONS
  if maxN < 1 then maxN = WIS.MAX_SUGGESTIONS end
  local q = WIS.Normalize(query)
  local parsed = WIS.ParseItemId(query)
  local hits = {}
  for i = 1, #(index or {}) do
    local e = index[i]
    local id = tonumber(e.itemId)
    if id then
      local nameN = WIS.Normalize(e.name)
      local rank = RankMatch(q, nameN, id)
      if rank == nil and parsed and parsed == id then
        rank = 0
      end
      if rank ~= nil then
        hits[#hits + 1] = {
          itemId = id,
          name = e.name or "",
          icon = e.icon,
          rank = rank,
          nameN = nameN,
        }
      end
    end
  end
  -- If query is a valid id not in catalog, synthesize a hit so Enter can select it.
  if parsed and WIS.IsValidItemId(parsed) then
    local found = false
    for i = 1, #hits do
      if hits[i].itemId == parsed then found = true break end
    end
    if not found then
      hits[#hits + 1] = {
        itemId = parsed,
        name = "",
        icon = nil,
        rank = 0,
        nameN = "",
      }
    end
  end
  table.sort(hits, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    if a.nameN ~= b.nameN then return a.nameN < b.nameN end
    return a.itemId < b.itemId
  end)
  local out = {}
  for i = 1, math.min(#hits, maxN) do
    out[i] = {
      itemId = hits[i].itemId,
      name = hits[i].name,
      icon = hits[i].icon,
      rank = hits[i].rank,
    }
  end
  return out
end

-- Async load tokens: ignore stale responses after user picks another item.
function WIS.NextLoadToken(state)
  state = state or {}
  state.loadToken = (tonumber(state.loadToken) or 0) + 1
  return state.loadToken
end

function WIS.ShouldApplyLoad(token, current)
  token = tonumber(token)
  current = tonumber(current)
  if not token or not current then return false end
  return token == current
end

WIS.MAX_ITEMS = 8

-- Encode items for WPP: "id:qty,id:qty" (empty string if none).
function WIS.EncodeItemSpec(items)
  if type(items) ~= "table" or #items == 0 then return "" end
  local parts = {}
  for i = 1, #items do
    local id = tonumber(items[i].itemId)
    local qty = tonumber(items[i].targetQty or items[i].qty)
    if id and qty and id >= 1 and qty >= 1 then
      parts[#parts + 1] = string.format("%d:%d", math.floor(id), math.floor(qty))
    end
  end
  return table.concat(parts, ",")
end

function WIS.DecodeItemSpec(spec)
  spec = tostring(spec or "")
  if spec == "" then return {} end
  local items = {}
  for part in string.gmatch(spec, "[^,]+") do
    local id, qty = part:match("^(%d+):(%d+)$")
    id, qty = tonumber(id), tonumber(qty)
    if id and qty and id >= 1 and qty >= 1 then
      items[#items + 1] = { itemId = id, targetQty = qty }
    end
  end
  return items
end

-- Build publish fields from items[] (or legacy single item). Empty items → appointment (no delivery).
function WIS.BuildPublishFields(opts)
  opts = opts or {}
  local fields = {
    kind = opts.kind == "offer" and "offer" or "help",
    title = tostring(opts.title or ""),
    body = tostring(opts.body or ""),
    profKey = opts.profKey,
    recipeId = opts.recipeId,
    dueAt = opts.dueAt,
  }
  if opts.raidPin then
    fields.raidPin = true
  end
  local raw = opts.items
  if type(raw) ~= "table" or #raw == 0 then
    -- Legacy single-item path when qtyJob / itemId still passed.
    if opts.qtyJob and WIS.IsValidItemId(opts.itemId) and tonumber(opts.targetQty) and tonumber(opts.targetQty) >= 1 then
      raw = { { itemId = opts.itemId, targetQty = opts.targetQty } }
    else
      return fields -- appointment (may still be raid-pinned)
    end
  end
  -- Merge duplicate ids (sum qtys). No silent clamp over MAX_PLEDGE.
  local maxPledge = (GR.WorkshopLogic and GR.WorkshopLogic.MAX_PLEDGE) or 1000000
  local byId, order = {}, {}
  for i = 1, #raw do
    local row = raw[i]
    local id = tonumber(row and row.itemId)
    local qty = tonumber(row and (row.targetQty or row.qty))
    if WIS.IsValidItemId(id) and qty and qty >= 1 then
      id = math.floor(id)
      qty = math.floor(qty)
      if not byId[id] then
        byId[id] = qty
        order[#order + 1] = id
      else
        byId[id] = byId[id] + qty
      end
      if byId[id] > maxPledge then
        return nil, "qty_overflow"
      end
    end
  end
  if #order == 0 then
    return fields -- appointment
  end
  if #order > WIS.MAX_ITEMS then
    return nil, "too_many_items"
  end
  local method = opts.deliveryMethod
  if method ~= "mail" and method ~= "guildbank" and method ~= "manual" then
    return nil, "bad_method"
  end
  local items = {}
  local sum = 0
  for i = 1, #order do
    local id = order[i]
    local qty = byId[id]
    items[#items + 1] = { itemId = id, targetQty = qty }
    sum = sum + qty
  end
  fields.items = items
  fields.itemId = items[1].itemId
  fields.targetQty = sum
  fields.deliveryMethod = method
  if method == "guildbank" then
    local tab = tonumber(opts.tabIndex) or 1
    if tab < 1 then tab = 1 end
    fields.destination = { tabIndex = math.floor(tab) }
  end
  return fields
end

return WIS
