local _, ns = ...

-- Pacing presets: the chance and cooldown actually in force for a moment. Lua 5.1 only.
-- Smart pacing: a deep voice (many scenes, many moments) is not allowed to out-talk its presets
-- just because it has more triggers wired. Chance is diluted by how many moments share a type,
-- the chatter budget's earn rate scales down with total enabled moments, and a type that just
-- spoke gets a short diversity penalty before it can speak again.
local Pacing = {}

local NAMES = { "quiet", "moderate", "chatty", "custom" }
local CHOICES = { quiet = true, moderate = true, chatty = true, custom = true }

local ROWS = {
  spell     = { { 15, 180 },  { 25, 90 },   { 40, 45 } },
  combat    = { { 20, 120 },  { 30, 60 },   { 50, 30 } },
  gather    = { { 25, 180 },  { 35, 120 },  { 50, 60 } },
  place     = { { 100, 600 }, { 100, 300 }, { 100, 120, true } },
  target    = { { 25, 180 },  { 40, 90 },   { 60, 45 } },
  social    = { { 40, 120 },  { 60, 60 },   { 80, 30 } },
  alarm     = { { 50, 120 },  { 75, 60 },   { 100, 30 } },
  routine   = { { 10, 300 },  { 20, 120 },  { 35, 60 } },
  milestone = { { 100, 0 },   { 100, 0 },   { 100, 0 } },
}

Pacing.names = NAMES
Pacing.presets = { quiet = {}, moderate = {}, chatty = {} }
for family, row in pairs(ROWS) do
  for i, preset in ipairs({ "quiet", "moderate", "chatty" }) do
    local cell = row[i]
    Pacing.presets[preset][family] = { chance = cell[1], cooldown = cell[2], everyDistrict = cell[3] == true }
  end
end

Pacing.BUCKET_CAP = 3
Pacing.CUSTOM_MAX_RATE = 0.06
Pacing.FAMILIES = { "spell", "combat", "gather", "place", "target", "social", "alarm", "routine", "milestone" }

local FAMILY_SET = {}
for _, f in ipairs(Pacing.FAMILIES) do FAMILY_SET[f] = true end

local EARN_RATES = { quiet = 0.010, moderate = 0.025, chatty = 0.050 }
local COSTS = { urgent = 0, normal = 0.5, ambient = 1 }
local FAMILY_PRIORITY = { alarm = "urgent", milestone = "urgent", routine = "ambient" }

local LOAD_FREE = 3
local LOAD_FREE_TOTAL = 20
local DEEP_EARN_FLOOR = 0.20
local DEEP_CHANCE_FLOOR = 0.15

Pacing.DIVERSITY_SECONDS = 30
Pacing.DIVERSITY_MULTIPLIER = 0.5
Pacing.FLOOR_SECONDS = 2
Pacing.QUIET_MIN_GAP = 30
Pacing.QUIET_DEEP_GAP = 45
Pacing.MODERATE_DEEP_GAP = 15

function Pacing.current() return ns.Store.settings().pacing end

local function clampPercent(value)
  if value < 0 then return 0 elseif value > 100 then return 100 end
  return value
end

local function clampCooldown(value)
  if value < 0 then return 0 elseif value > 3600 then return 3600 end
  return math.floor(value + 0.5)
end

local loadCache, loadVoiceKey, loadTotal = {}, nil, 0

local function buildLoad()
  local voice = ns.Store.voice()
  local counts, total = {}, 0
  if voice then
    for _, moment in ipairs(voice.moments) do
      if moment.enabled then
        counts[moment.type] = (counts[moment.type] or 0) + 1
        total = total + 1
      end
    end
  end
  loadCache, loadTotal = counts, total
end

local function ensureLoad()
  local voice = ns.Store.voice()
  local key = voice and voice.key or nil
  if key ~= loadVoiceKey then
    loadVoiceKey = key
    buildLoad()
  end
end

ns.Bus.on("store.changed", function(what)
  if what == "moment" or what == "voice" or what == "active" then
    loadVoiceKey = nil
  end
end)

function Pacing.typeLoad(momentType)
  ensureLoad()
  return loadCache[momentType] or 0
end

function Pacing.totalEnabled()
  ensureLoad()
  return loadTotal
end

function Pacing.loadScale(count)
  if count <= LOAD_FREE then return 1 end
  return math.sqrt(LOAD_FREE / count)
end

-- Overall voice-depth chance scale: a small voice (<= 20 moments) is untouched, while a deep
-- voice with dozens or hundreds of moments spread across many types has non-urgent chance scaled
-- down so it does not out-talk its preset.
function Pacing.voiceScale()
  local total = Pacing.totalEnabled()
  if total <= LOAD_FREE_TOTAL then return 1 end
  return math.max(DEEP_CHANCE_FLOOR, math.sqrt(LOAD_FREE_TOTAL / total))
end

-- Maximum chatter tokens the bucket can hold. Deep voices on Quiet cap bursts at 2 tokens
-- (still enough for an auto-attack cost of 2), while small voices and other presets use BUCKET_CAP.
function Pacing.bucketCap()
  if Pacing.current() == "quiet" and Pacing.totalEnabled() > LOAD_FREE_TOTAL then
    return Pacing.AUTO_ATTACK_COST
  end
  return Pacing.BUCKET_CAP
end

-- Minimum seconds between automatic lines. Urgent and pinned moments always use the 2 s floor;
-- Quiet enforces a breather between non-urgent lines (longer on deep voices), and Moderate adds a
-- short breather on deep voices.
function Pacing.minGap(priority, pinned)
  if priority == "urgent" or pinned then return Pacing.FLOOR_SECONDS end
  local preset = Pacing.current()
  local deep = Pacing.totalEnabled() > LOAD_FREE_TOTAL
  if preset == "quiet" then return deep and Pacing.QUIET_DEEP_GAP or Pacing.QUIET_MIN_GAP end
  if preset == "moderate" and deep then return Pacing.MODERATE_DEEP_GAP end
  return Pacing.FLOOR_SECONDS
end

function Pacing.earnRate()
  local preset = Pacing.current()
  local base
  if preset == "custom" then
    local value = ns.Store.settings().globalChance
    if type(value) ~= "number" or value ~= value then value = 100 end
    base = clampPercent(value) / 100 * Pacing.CUSTOM_MAX_RATE
  else
    base = EARN_RATES[preset] or EARN_RATES.moderate
  end
  local total = Pacing.totalEnabled()
  if total > LOAD_FREE_TOTAL then
    base = base * math.max(DEEP_EARN_FLOOR, LOAD_FREE_TOTAL / total)
  end
  return base
end

function Pacing.customFamily(family)
  if not FAMILY_SET[family] then return nil end
  local map = ns.Store.settings().customFamilies
  local row = type(map) == "table" and map[family] or nil
  if type(row) == "table" and type(row.chance) == "number" and type(row.cooldown) == "number" then
    return row
  end
  return nil
end

function Pacing.setCustomFamily(family, chance, cooldown)
  if not FAMILY_SET[family] then return false end
  if type(chance) ~= "number" or chance ~= chance or chance == math.huge or chance == -math.huge then return false end
  if type(cooldown) ~= "number" or cooldown ~= cooldown or cooldown == math.huge or cooldown == -math.huge then return false end
  local s = ns.Store.settings()
  if type(s.customFamilies) ~= "table" then s.customFamilies = {} end
  s.customFamilies[family] = {
    chance = math.floor(clampPercent(chance) + 0.5),
    cooldown = clampCooldown(cooldown),
  }
  ns.Bus.emit("pacing.changed", Pacing.current())
  return true
end

function Pacing.clearCustomFamily(family)
  if not FAMILY_SET[family] then return false end
  local map = ns.Store.settings().customFamilies
  if type(map) == "table" then map[family] = nil end
  ns.Bus.emit("pacing.changed", Pacing.current())
  return true
end

function Pacing.seedCustomFrom(preset)
  local src = Pacing.presets[preset]
  if not src then return false end
  local s = ns.Store.settings()
  local map = {}
  for _, family in ipairs(Pacing.FAMILIES) do
    local cell = src[family]
    if cell then map[family] = { chance = cell.chance, cooldown = cell.cooldown } end
  end
  s.customFamilies = map
  ns.Bus.emit("pacing.changed", Pacing.current())
  return true
end

function Pacing.resetCustomFamilies()
  ns.Store.settings().customFamilies = {}
  ns.Bus.emit("pacing.changed", Pacing.current())
  return true
end

function Pacing.setChatterRate(value)
  if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then return false end
  ns.Store.settings().globalChance = clampPercent(value)
  ns.Bus.emit("pacing.changed", Pacing.current())
  return true
end
Pacing.setGlobalChance = Pacing.setChatterRate

function Pacing.priorityOf(moment, def)
  local own = moment and moment.priority
  if own == "urgent" or own == "normal" or own == "ambient" then return own end
  return (def and FAMILY_PRIORITY[def.family]) or "normal"
end

Pacing.AUTO_ATTACK_COST = 2

function Pacing.cost(priority, ctx)
  local cost = COSTS[priority] or COSTS.normal
  if ctx and ctx.autoAttack and cost > 0 and cost < Pacing.AUTO_ATTACK_COST then cost = Pacing.AUTO_ATTACK_COST end
  return cost
end

local recentFires = {}

function Pacing.noteFired(momentType)
  if type(momentType) == "string" then recentFires[momentType] = GetTime() end
end

function Pacing.diversityScale(momentType, priority)
  if priority == "urgent" then return 1 end
  local at = recentFires[momentType]
  if not at then return 1 end
  if GetTime() - at < Pacing.DIVERSITY_SECONDS then return Pacing.DIVERSITY_MULTIPLIER end
  return 1
end

function Pacing.timing(moment, def)
  local preset = Pacing.current()
  local row = Pacing.presets[preset]
  row = row and not moment.pinned and def and def.family and row[def.family]
  local chance, cooldown, everyDistrict
  if row then
    chance, cooldown, everyDistrict = row.chance, row.cooldown, row.everyDistrict
  elseif preset == "custom" and not moment.pinned and def and def.family then
    local customRow = Pacing.customFamily(def.family)
    if customRow then
      chance, cooldown, everyDistrict = customRow.chance, customRow.cooldown, false
    else
      chance, cooldown, everyDistrict = moment.chance, moment.cooldown, false
    end
  else
    chance, cooldown, everyDistrict = moment.chance, moment.cooldown, false
  end
  if not moment.pinned and def and def.type then
    local priority = Pacing.priorityOf(moment, def)
    chance = chance * Pacing.loadScale(Pacing.typeLoad(def.type))
    if priority ~= "urgent" then chance = chance * Pacing.voiceScale() end
    chance = chance * Pacing.diversityScale(def.type, priority)
  end
  return chance, cooldown, everyDistrict
end

function Pacing.set(name)
  if type(name) ~= "string" or not CHOICES[name] then return false end
  ns.Store.settings().pacing = name
  ns.Bus.emit("pacing.changed", name)
  return true
end

ns.Pacing = Pacing
