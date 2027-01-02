-- Per-kind notification sounds (lvl / death / sight / job / bank).
-- Default: the murloc call for all of them.
local GR = AngryMurlocs or {}
AngryMurlocs = GR

GR.Sounds = GR.Sounds or {}
local S = GR.Sounds

-- kit: number of the sound in the game. File names of the game's own sounds stay silent
-- in the current client, so they must not be used.
local CATALOG = {
  { id = "murloc", kit = 416 },
  { id = "murlocdeath", kit = 420 },
  { id = "murlocattack", kit = 417 },
  { id = "murlocwound", kit = 418 },
  { id = "peon", kit = 6199 },
  { id = "hordeflag", kit = 8213 },
  { id = "hordewin", kit = 8454 },
  { id = "levelup", kit = 888 },
  { id = "raidwarn", kit = 8959 },
  { id = "ready", kit = 8960 },
  { id = "quest", kit = 878 },
  { id = "coins", kit = 120 },
  { id = "tell", kit = 3081 },
  { id = "auction", kit = 5274 },
  { id = "mapping", kit = 3175 },
}

-- Whose volume in the sound settings of the game counts.
S.CHANNELS = { "Master", "SFX", "Music", "Ambience", "Dialog" }

function S.Channel()
  for _, id in ipairs(S.CHANNELS) do
    if GR.db and GR.db.soundChannel == id then return id end
  end
  return "Master"
end

function S.SetChannel(id)
  GR.db.soundChannel = id
end

local KINDS = { "lvl", "death", "sight", "job", "bank" }
local DEFAULT = "murloc"

local function CatalogById(id)
  for i = 1, #CATALOG do
    if CATALOG[i].id == id then return CATALOG[i] end
  end
end

function S.List()
  return CATALOG
end

function S.Ensure()
  GR.db = GR.db or {}
  GR.db.migrations = GR.db.migrations or {}
  -- Version 2 starts with the murloc call everywhere, once, whatever was chosen before.
  if not GR.db.migrations.soundsV2 then
    GR.db.migrations.soundsV2 = true
    GR.db.sounds = nil
  end
  GR.db.sounds = GR.db.sounds or {}
  local root = GR.db.sounds
  for _, kind in ipairs(KINDS) do
    if type(root[kind]) ~= "table" then root[kind] = {} end
    local cur = root[kind]
    if cur.enabled == nil then cur.enabled = true end
    if cur.id == nil or cur.id == "" then cur.id = DEFAULT end
  end
  return root
end

function S.Get(kind)
  return S.Ensure()[kind]
end

-- Play catalog id (no enabled check). Invalid id = silent.
function S.PlayId(id)
  local entry = CatalogById(id)
  if not entry then return false end
  return pcall(PlaySound, entry.kit, S.Channel())
end

-- Real alerts: only if enabled == true.
function S.Play(kind)
  local cfg = S.Get(kind)
  if not cfg or cfg.enabled ~= true then return false end
  return S.PlayId(cfg.id)
end

-- Probehören: ignores enabled switch.
function S.Preview(kind)
  local cfg = S.Get(kind)
  if not cfg then return false end
  return S.PlayId(cfg.id)
end

function S.SetEnabled(kind, on)
  local cfg = S.Get(kind)
  cfg.enabled = on and true or false
end

function S.SetId(kind, id)
  if not CatalogById(id) then return false end
  local cfg = S.Get(kind)
  cfg.id = id
  return true
end
