local _, ns = ...

-- Pacing presets: the chance and cooldown actually in force for a moment. Lua 5.1 only.
local Pacing = {}

local NAMES = { "quiet", "moderate", "chatty", "custom" }
local CHOICES = { quiet = true, moderate = true, chatty = true, custom = true }

-- family = { quiet, moderate, chatty }, each { chance %, cooldown seconds, everyDistrict }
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

function Pacing.current() return ns.Store.settings().pacing end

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
