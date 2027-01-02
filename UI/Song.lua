-- The guild's own song, to listen to: started in the settings, with /am song or by a click on the
-- murloc of the banner. Goes on while the window is closed; as long as it plays, a small bar at the
-- top of the screen turns it off with one click. The game can only start and stop a file,
-- so there is no pause and no jumping.
local GR = AngryMurlocs
local U, S, W = GR.Util, GR.Style, GR.Widgets
local C = S.Color
local Song = {}
GR.Song = Song

local FILE = "Interface\\AddOns\\AngryMurlocs\\Media\\Gildenlied.ogg"
-- Measured in the file, in seconds: length, one beat, and a moment that is exactly on a beat.
Song.LENGTH = 194.4
local BEAT, ON = 0.4115, 50.48

local handle, started, bar

-- Seconds since the start, nil = silent.
function Song.Position()
  if handle and GetTime() - started >= Song.LENGTH then handle = nil end
  return handle and GetTime() - started or nil
end

-- 1 on the beat, then down to 0
function Song.Beat()
  local at = Song.Position()
  return at and 1 - (at - ON) % BEAT / BEAT or 0
end

function Song.Stop(fade)
  if handle then StopSound(handle, fade or 800) end
  handle = nil
  if bar then bar:Hide() end
end

local function BuildBar()
  bar = CreateFrame("Frame", "AngryMurlocsSong", UIParent)
  bar:Hide()
  bar:SetSize(286, 52)
  bar:SetScale(S.SCALE)
  bar:SetFrameStrata("MEDIUM") -- below the window
  bar:SetClampedToScreen(true)
  U.MakeMovable(bar, {
    getPoint = function() return GR.db.songPoint end,
    setPoint = function(pt) GR.db.songPoint = pt end,
    defaultFn = function(f) f:SetPoint("TOP", UIParent, "TOP", 0, -24) end,
  })
  W.Paint(W.Fill(bar, C.ground, "Round"), C.ground, 0.95)
  local head = bar:CreateTexture(nil, "ARTWORK")
  head:SetTexture(S.Texture("Head"), nil, nil, "TRILINEAR")
  head:SetPoint("CENTER", bar, "LEFT", 30, 0)
  local name = W.Text(bar, "bold", 18)
  name:SetPoint("LEFT", 58, 0)
  name:Put(U.L("V2_SONG_NAME"))
  local off = W.Button(bar, 100, 38, "green", 17)
  off:SetPoint("RIGHT", -7, 0)
  off.label:Put(U.L("V2_SONG_STOP"))
  off:SetScript("OnClick", function() Song.Stop() end)
  bar:SetScript("OnUpdate", function(self)
    if not Song.Position() then return self:Hide() end
    local beat = Song.Beat()
    head:SetSize(32 + 4 * beat, 40 + 5 * beat)
  end)
end

function Song.Toggle()
  if Song.Position() then return Song.Stop() end
  local ok, _, h = pcall(PlaySoundFile, FILE, GR.Sounds.Channel())
  handle, started = ok and h or nil, GetTime()
  if not handle then return U.Print(U.L("V2_SONG_SILENT")) end
  if not bar then BuildBar() end
  bar:Show()
  W.Settle()
end

function Song.Clock(seconds)
  return string.format("%d:%02d", math.floor(seconds / 60), math.floor(seconds % 60))
end
