-- Collects guild news for the overview (rules: Core/Feed.lua).
local GR = AngryMurlocs
local U = GR.Util

local Feed = GR:NewModule("Feed")

function Feed:Store()
  local scope = U.GetScopeDB and U.GetScopeDB()
  if not scope then return nil end
  scope.feed = type(scope.feed) == "table" and scope.feed or {}
  GR.Feed.Prune(scope.feed, U.WallTime())
  return scope.feed
end

local function Push(entry)
  local now = U.WallTime()
  entry.at = now
  if GR.Feed.Add(Feed:Store(), entry, now) then GR:SendMessage("FEED_CHANGED") end
end

function Feed:OnEnable()
  if self.enabled then return end
  self.enabled = true
  GR:BindMessage(self, "SIGHT_APPLIED", function(_, target, zone, _, quiet)
    if quiet then return end
    Push({ kind = "sight", player = target or "?", zone = zone })
  end)
  GR:BindMessage(self, "DEATH_UPDATE", function(_, victim, data)
    if U.IsSelfName(victim) then return end
    data = data or {}
    Push({ kind = "death", player = victim or "?", zone = data.zone, eventId = data.eventId, mapId = data.mapId,
      cause = data.cause, killer = data.killer, pet = data.pet, spell = data.spell, spellKind = data.spellKind,
      spellId = data.spellId, displayKind = data.displayKind, displayName = data.displayName })
  end)
  GR:BindMessage(self, "LVL_UPDATE", function(_, sender, level)
    if U.IsSelfName(sender) then return end
    Push({ kind = "lvl", player = sender or "?", level = tonumber(level) or 0 })
  end)
  GR:BindMessage(self, "WANTED_KILL", function(_, killer, origin, level)
    Push({ kind = "wanted", player = killer or "?", origin = origin, level = tonumber(level) or 0 })
  end)
end

function Feed:OnDisable()
  self.enabled = false
  GR:UnbindMessages(self)
end
