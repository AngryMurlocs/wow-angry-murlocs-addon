-- Own level-ups go to the guild, those of others become a notification (UI/Toast.lua).
local GR = AngryMurlocs
local U = GR.Util
local Comm = GR.Comm

local LevelUp = GR:NewModule("LevelUp")

function LevelUp:OnEnable()
  if self.enabled then return end
  self.enabled = true

  GR:BindMessage(self, "LVL_UPDATE", function(_, sender, level)
    if U.IsSelfName(sender) then return end
    if GR.db.levelUp and GR.db.levelUp.showToasts == false then return end
    if GR.db.levelUp and GR.db.levelUp.tens and (tonumber(level) or 1) % 10 ~= 0 then return end
    GR.ToastQueue.Enqueue({ kind = "lvl", name = sender, level = tonumber(level) or 1 })
  end)

  local f = CreateFrame("Frame")
  self._eventFrame = f
  U.SafeRegisterEvent(f, "PLAYER_LEVEL_UP")
  f:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LEVEL_UP" then
      local level = ...
      level = tonumber(level) or UnitLevel("player")
      -- Guildmates see the level-up. This character does not toast or list its own.
      GR:SendMessage("LVL_UPDATE", U.PlayerName(), level)
      if GR.db and GR.db.privacy and GR.db.privacy.shareLevelUp and IsInGuild and IsInGuild() then
        Comm:Send("LVL|" .. tostring(level), "ctrl", "lvl")
      end
    end
  end)
end

function LevelUp:OnDisable()
  if not self.enabled then return end
  self.enabled = false
  GR:UnbindMessages(self)
  GR:ReleaseEventFrame(self._eventFrame)
  self._eventFrame = nil
end
