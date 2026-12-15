local _, ns = ...

-- Social memory: the people this character has met, kept on the character (charDb.memory) so lines
-- can speak to familiarity — first meetings differently from old friends. An encounter is counted
-- when a player character becomes the target having been someone else (or after a long while), so
-- tabbing on and off the same person does not inflate the count. Lua 5.1 only.
local Memory = {}

local MAX_ENTRIES = 200
local RECOUNT_SECONDS = 300

local function isNumber(v) return type(v) == "number" and v == v end

local function bare(name)
  name = ns.Client.readString(name)
  if not name then return nil end
  return (name:gsub("%-.*$", ""))
end

local function qualified(unit)
  local name, realm = UnitName(unit)
  name, realm = ns.Client.readString(name), ns.Client.readString(realm)
  if not name or name == "" then return nil end
  if not realm or realm == "" then
    realm = GetNormalizedRealmName and ns.Client.readString(GetNormalizedRealmName()) or nil
  end
  local bareName = bare(name)
  if realm and realm ~= "" then realm = realm:gsub("[%s%.%-]", "") end
  return bareName, (realm and realm ~= "" and (bareName .. "-" .. realm) or name)
end

local function entries()
  local char = ns.Store.char()
  return char and type(char.memory) == "table" and char.memory or nil
end

local function prune(memory)
  local count = 0
  for _ in pairs(memory) do count = count + 1 end
  while count > MAX_ENTRIES do
    local oldestKey, oldestLast
    for key, entry in pairs(memory) do
      if type(entry) == "table" and (not oldestLast or (tonumber(entry.last) or 0) < oldestLast) then
        oldestKey, oldestLast = key, tonumber(entry.last) or 0
      end
    end
    if not oldestKey then break end
    memory[oldestKey] = nil
    count = count - 1
  end
end

function Memory.entryForKey(key)
  local memory = entries()
  local entry = memory and rawget(memory, key)
  if type(entry) == "table" and isNumber(entry.count) then return entry end
end

-- The key a name is kept under ("Name-Realm", the realm as GetNormalizedRealmName writes it), or
-- nil when the name carries no realm.
local function keyOf(name)
  local bareName, realm = name:match("^([^%-]+)%-(.+)$")
  if not bareName then return nil end
  realm = realm:gsub("[%s%.%-]", "")
  if realm == "" then return nil end
  return bareName .. "-" .. realm
end

-- Whether entry (under key) was met more recently than best (under bestKey); a tie goes to the
-- lower key, so the same data always gives the same answer.
local function newer(entry, key, best, bestKey)
  if not best then return true end
  local a, b = tonumber(entry.last) or 0, tonumber(best.last) or 0
  if a ~= b then return a > b end
  return tostring(key) < tostring(bestKey)
end

-- The entry for a name: with its realm ("Name-Realm"), that character's entry only; a bare name
-- ("Name") is the most recently met character of that name on any realm. Case is ignored.
local function lookup(name)
  name = ns.Client.readString(name)
  if not name or name == "" then return nil end
  local memory = entries()
  if not memory then return nil end
  local key = keyOf(name)
  if key then
    local entry = rawget(memory, key)
    if type(entry) == "table" then return entry end
  end
  local wanted = (key or name):lower()
  local best, bestKey
  for k, entry in pairs(memory) do
    if type(entry) == "table" then
      local fits
      if key then fits = type(k) == "string" and k:lower() == wanted
      else fits = type(entry.name) == "string" and entry.name:lower() == wanted end
      if fits and newer(entry, k, best, bestKey) then best, bestKey = entry, k end
    end
  end
  return best
end

-- The entry for the person: the unit's own character when it is a player in view (its realm is
-- known then), else by name as above. nil when never met.
function Memory.find(name, unit)
  if type(unit) == "string" and UnitExists(unit) and ns.Client.readBool(UnitIsPlayer(unit)) == true then
    local _, key = qualified(unit)
    if key then return lookup(key) end
  end
  return lookup(name)
end

function Memory.countForName(name, unit)
  local entry = Memory.find(name, unit)
  return entry and math.floor(tonumber(entry.count) or 0) or 0
end

function Memory.entryForName(name, unit)
  return Memory.find(name, unit)
end

-- Record an encounter with the unit's player. Returns the entry and whether it is a first meeting,
-- or nil when the unit has no readable player name or this is the same encounter still.
local lastKey, lastAt
function Memory.recordUnit(unit)
  local memory = entries()
  if not memory or type(unit) ~= "string" then return nil end
  local bareName, key = qualified(unit)
  if not bareName or not key then return nil end
  local now = GetTime()
  if lastKey == key and lastAt and now - lastAt < RECOUNT_SECONDS then
    return Memory.entryForKey(key), false
  end
  lastKey, lastAt = key, now
  local entry = rawget(memory, key)
  if type(entry) ~= "table" then
    entry = { name = bareName, count = 0, last = time() }
    memory[key] = entry
    prune(memory)
  end
  entry.count = (tonumber(entry.count) or 0) + 1
  entry.last = time()
  return entry, entry.count == 1
end

-- First meetings and meetings again are moments in their own right. One listener records the
-- encounter (both detectors recording would count it twice), then fires the matching moment. The
-- line is chosen after the meeting is counted, so ctx.metBefore says whether they had met before it.
local meetFires = {}
local function meetMoment(momentType)
  ns.Moments.define({
    type = momentType, group = "social", family = "social", label = "MOMENT_" .. momentType,
    sentence = ns.Moments.plain("MOMENT_SENTENCE_" .. momentType), tags = { "friendlyTarget" },
    available = function() return ns.Client.supports("PLAYER_TARGET_CHANGED") and ns.Client.has("UnitIsPlayer") end,
    start = function(fire) meetFires[momentType] = fire end,
  })
end
meetMoment("social.firstMeet")
meetMoment("social.meetAgain")

ns.Client.listen("PLAYER_TARGET_CHANGED", function()
  -- Myself (my own portrait, a self-cast) is nobody met; a hidden answer counts as myself.
  if not (UnitExists("target") and ns.Client.readBool(UnitIsPlayer("target")) == true)
      or ns.Client.readBool(UnitIsUnit("target", "player")) ~= false then
    lastKey, lastAt = nil, nil   -- no other player targeted: the encounter is over
    return
  end
  local entry, isNew = Memory.recordUnit("target")
  if not entry then return end
  local fire = meetFires[isNew and "social.firstMeet" or "social.meetAgain"]
  if fire then
    fire({ targetName = entry.name, targetUnit = "target", memoryCount = entry.count, metBefore = not isNew })
  end
end)

ns.Memory = Memory
