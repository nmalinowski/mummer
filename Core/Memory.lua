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

function Memory.countForName(name)
  local wanted = bare(name)
  if not wanted then return 0 end
  local memory = entries()
  if not memory then return 0 end
  for _, entry in pairs(memory) do
    if type(entry) == "table" and type(entry.name) == "string" and entry.name:lower() == wanted:lower() then
      return math.floor(tonumber(entry.count) or 0)
    end
  end
  return 0
end

function Memory.entryForName(name)
  local wanted = bare(name)
  if not wanted then return nil end
  local memory = entries()
  if not memory then return nil end
  for _, entry in pairs(memory) do
    if type(entry) == "table" and type(entry.name) == "string" and entry.name:lower() == wanted:lower() then
      return entry
    end
  end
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
-- encounter (both detectors recording would count it twice), then fires the matching moment.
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
  if not (UnitExists("target") and ns.Client.readBool(UnitIsPlayer("target")) == true) then
    lastKey, lastAt = nil, nil   -- no player targeted: the encounter is over
    return
  end
  local entry, isNew = Memory.recordUnit("target")
  if not entry then return end
  local fire = meetFires[isNew and "social.firstMeet" or "social.meetAgain"]
  if fire then fire({ targetName = entry.name, targetUnit = "target", memoryCount = entry.count }) end
end)

ns.Memory = Memory
