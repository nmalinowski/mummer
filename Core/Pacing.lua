local _, ns = ...

-- Pacing presets: the chance and cooldown actually in force for a moment. Lua 5.1 only.
local Pacing = {}

local NAMES = { "quiet", "moderate", "chatty", "custom" }
local CHOICES = { quiet = true, moderate = true, chatty = true, custom = true }

-- family = { quiet, moderate, chatty }, each { chance %, cooldown seconds, everyDistrict (optional) }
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

-- The chatter budget: speaking tokens earned over time, spent by non-urgent lines (Core/Moments).
-- A voice with many moments cannot out-talk its pacing, but bursts after quiet spells still land,
-- and urgent moments (below) never wait on the budget at all.
Pacing.BUCKET_CAP = 3            -- tokens held at most: the burst allowance after quiet
Pacing.CUSTOM_MAX_RATE = 0.06    -- tokens per second at Custom 100% (3.6 a minute)

-- Tokens earned per second under each preset.
local EARN_RATES = { quiet = 0.010, moderate = 0.025, chatty = 0.050 }

-- What a line costs, by priority: urgent is free, ordinary lines half a token, ambient a whole one.
local COSTS = { urgent = 0, normal = 0.5, ambient = 1 }

-- The priority a family carries when a moment does not choose its own.
local FAMILY_PRIORITY = {
  alarm = "urgent", milestone = "urgent",
  routine = "ambient",
}

function Pacing.current() return ns.Store.settings().pacing end

local function clampPercent(value)
  if value < 0 then return 0 elseif value > 100 then return 100 end
  return value
end

-- Tokens earned per second in force: the preset's rate, or under Custom a percentage (the player's
-- own, settings.globalChance, starting at 100) of the fastest rate.
function Pacing.earnRate()
  local preset = Pacing.current()
  if preset == "custom" then
    local value = ns.Store.settings().globalChance
    if type(value) ~= "number" or value ~= value then value = 100 end
    return clampPercent(value) / 100 * Pacing.CUSTOM_MAX_RATE
  end
  return EARN_RATES[preset] or EARN_RATES.moderate
end

-- Set the player's own chatter percentage (the one Custom uses), held to 0..100. Anything that is
-- not a finite number is refused and nothing changes. Announces pacing.changed.
function Pacing.setChatterRate(value)
  if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then return false end
  ns.Store.settings().globalChance = clampPercent(value)
  ns.Bus.emit("pacing.changed", Pacing.current())
  return true
end
Pacing.setGlobalChance = Pacing.setChatterRate   -- the stored field keeps its old name

-- The priority in force for a moment: its own choice when it has one, else its family's.
function Pacing.priorityOf(moment, def)
  local own = moment and moment.priority
  if own == "urgent" or own == "normal" or own == "ambient" then return own end
  return (def and FAMILY_PRIORITY[def.family]) or "normal"
end

-- An auto attack (Shoot, Auto Shot, Auto Attack, Throw) goes off every swing or shot, so a line it
-- raises costs four ordinary ones, unless the player made the moment urgent.
Pacing.AUTO_ATTACK_COST = 2

function Pacing.cost(priority, ctx)
  local cost = COSTS[priority] or COSTS.normal
  if ctx and ctx.autoAttack and cost > 0 and cost < Pacing.AUTO_ATTACK_COST then cost = Pacing.AUTO_ATTACK_COST end
  return cost
end

-- The chance, cooldown and every-district flag in force for this moment.
function Pacing.timing(moment, def)
  local row = Pacing.presets[Pacing.current()]
  row = row and not moment.pinned and def and def.family and row[def.family]
  if not row then return moment.chance, moment.cooldown, false end
  return row.chance, row.cooldown, row.everyDistrict
end

function Pacing.set(name)
  if type(name) ~= "string" or not CHOICES[name] then return false end
  ns.Store.settings().pacing = name
  ns.Bus.emit("pacing.changed", name)
  return true
end

ns.Pacing = Pacing
