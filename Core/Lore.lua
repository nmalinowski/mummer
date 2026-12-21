local _, ns = ...

-- Zone lore: a short tale about the zone the player stands in, for the {lore} variable, the "Local
-- lore" starter scene and /mum lore. A zone's tales take turns at random, never the same one twice
-- running. Lua 5.1 only.
local Lore = {}

local lastPick = {}   -- [zone] = the number of the tale told last, so it is not told twice running

local function tales(zone)
  local data = ns.Data and ns.Data.Lore
  if not data or type(zone) ~= "string" then return nil end
  local locale = type(GetLocale) == "function" and GetLocale() or "enUS"
  local list = (data[locale] and data[locale][zone]) or (data.enUS and data.enUS[zone])
  if type(list) == "table" and #list > 0 then return list end
end

local function currentZone()
  return ns.Client.readString(GetRealZoneText and GetRealZoneText() or nil)
end

-- Whether there are tales for a zone (the current one when none is given).
function Lore.has(zone) return tales(zone or currentZone()) ~= nil end

local function hear(zone, pick)
  lastPick[zone] = pick
  ns.Store.markLoreHeard(zone, pick)   -- the lore journal
end

-- A tale about a zone (the current one when none is given), or nil when it has none.
-- peek: a preview's look (the scene page, the wheel, /mum test), which neither moves the no-repeat
-- pick nor counts the tale as heard in the journal.
-- heard: a list the tale is noted in instead of being heard now, for a line that may wait for a key
-- press and never be said; Lore.hear counts it once the line is said.
function Lore.tale(zone, peek, heard)
  zone = zone or currentZone()
  local list = tales(zone)
  if not list then return nil end
  local pick = ns.random(#list)
  if #list > 1 and pick == lastPick[zone] then pick = pick % #list + 1 end
  if peek then return list[pick] end
  if heard then heard[#heard + 1] = { zone, pick } else hear(zone, pick) end
  return list[pick]
end

-- Count the tales noted in heard (see Lore.tale) as told.
function Lore.hear(heard)
  for _, told in ipairs(heard or {}) do hear(told[1], told[2]) end
end

ns.Lore = Lore
