-- Colours, fonts and files of the 2.0 look (docs/2027-01-01-addon-v2-design.md).
-- Everything in UI/ is measured in pixels of the design; the window is scaled.
local GR = AngryMurlocs
local S = {}
GR.Style = S

local MEDIA = "Interface\\AddOns\\AngryMurlocs\\Media\\"
S.SCALE = 0.8

local function Hex(h)
  return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255 }
end

S.Color = {
  edge = Hex("0d0a09"), ground = Hex("1b1614"), row = Hex("271e1a"), field = Hex("30251f"),
  line = Hex("3a2d26"), hover = Hex("4a3a31"), track = Hex("120e0c"),
  darkred = Hex("6d0d12"), cream = Hex("f6e6c6"), muted = Hex("bba98d"),
  green = Hex("9acb2b"), onGreen = Hex("16200a"), gold = Hex("f5c518"), red = Hex("ff8a7a"),
  blood = Hex("8c1015"), paper = Hex("ecd6a8"), sand = Hex("cfb07a"), ink = Hex("2a1a10"),
  white = { 1, 1, 1 },
}

local FONTS = {
  head = MEDIA .. "Fonts\\ProtestStrike-Regular.ttf",
  bold = MEDIA .. "Fonts\\SourceSans3-Bold.ttf",
  text = MEDIA .. "Fonts\\SourceSans3-Regular.ttf",
}

function S.Texture(name)
  return MEDIA .. "V2\\" .. name
end

-- Our fonts cover Latin, Greek and Cyrillic. Other scripts use the game font.
function S.NeedsGameFont(text)
  for i = 1, #(text or "") do
    local b = text:byte(i)
    if b >= 0xD4 and b ~= 0xE1 and b ~= 0xE2 then return true end
  end
  return false
end

function S.SetFont(fs, kind, size, text)
  fs:SetFont(S.NeedsGameFont(text) and STANDARD_TEXT_FONT or FONTS[kind], size, "")
  if not fs:GetFont() then fs:SetFont(STANDARD_TEXT_FONT, size, "") end
end

-- Class colour as text; dark ones (shaman, warlock) are lifted to stay readable.
function S.ClassText(classFile)
  local r, g, b = GR.Util.ClassColor(classFile)
  local light = 0.2 * r + 0.7 * g + 0.1 * b
  local mix = light < 0.55 and (0.55 - light) / (1 - light) or 0
  return r + (1 - r) * mix, g + (1 - g) * mix, b + (1 - b) * mix
end

return S
