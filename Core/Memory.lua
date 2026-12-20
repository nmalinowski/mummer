local _, ns = ...

-- Social memory: the people this character has met, kept on the character (charDb.memory) so lines
-- can speak to familiarity — first meetings differently from old friends. A meeting takes a roleplay
-- signal, never a target change alone: Moments/Social.lua calls Memory.meet when someone aims an emote
-- at me or speaks my name, or when I aim an emote at someone or speak with them targeted. Nobody is
-- met inside an instance or while grouped with them, so dungeon and quest parties stay quiet. Signals
-- from one person less than RECOUNT_SECONDS apart are one encounter. Joining a party or raid is one
-- meeting with each member, counted once for as long as they stay in it: someone who leaves and
-- joins again, or a new group, counts again (charDb.grouped holds who was counted). Battleground
-- and arena teams are no group of the player's choosing and are not counted. Lua 5.1 only.
local Memory = {}

local MAX_ENTRIES = 1000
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

-- Keep at most MAX_ENTRIES people: the ones seen longest ago go first (a tie goes by key, so the same
-- data always keeps the same people). One sort for however many go, so a raid joined at the limit
-- costs one pass, not one scan of everyone for each person dropped.
local function prune(memory)
  local count, list = 0, nil
  for _ in pairs(memory) do count = count + 1 end
  if count <= MAX_ENTRIES then return end
  list = {}
  for key, entry in pairs(memory) do
    if type(entry) == "table" then list[#list + 1] = { key = key, last = tonumber(entry.last) or 0 } end
  end
  table.sort(list, function(a, b)
    if a.last ~= b.last then return a.last < b.last end
    return tostring(a.key) < tostring(b.key)
  end)
  for n = 1, math.min(count - MAX_ENTRIES, #list) do memory[list[n].key] = nil end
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

-- Whether name (or unit) is someone in my party or raid. A hidden name matches nobody.
function Memory.inMyGroup(name, unit)
  if type(IsInGroup) ~= "function" or not ns.Client.readable(IsInGroup()) then return false end
  local wanted = bare(name)
  if not wanted and type(unit) == "string" and UnitExists(unit) then wanted = bare((UnitName(unit))) end
  if not wanted then return false end
  local units = {}
  for i = 1, 4 do units[#units + 1] = "party" .. i end
  if type(IsInRaid) == "function" and ns.Client.readable(IsInRaid()) then
    for i = 1, 40 do units[#units + 1] = "raid" .. i end
  end
  for _, u in ipairs(units) do
    if UnitExists(u) and bare((UnitName(u))) == wanted then return true end
  end
  return false
end

-- Whether a meeting can happen here: out in the world, never in a dungeon, raid, battleground,
-- arena or scenario, where the people around are a group at work rather than strangers.
function Memory.meetingsHere()
  return ns.Moments.whereNow() == "world"
end

-- The bare name and the "Name-Realm" key of the person: the unit's own character when the unit is
-- still that person, else the name with its realm (my own realm when it carries none).
local function identify(name, unit)
  local wanted = bare(name)
  if type(unit) == "string" and UnitExists(unit) and ns.Client.readBool(UnitIsPlayer(unit)) == true then
    local bareName, key = qualified(unit)
    if bareName and (not wanted or bareName == wanted) then return bareName, key, unit end
  end
  if not wanted or wanted == "" then return nil end
  name = ns.Client.readString(name)
  local key = keyOf(name)
  if not key then
    local realm = GetNormalizedRealmName and ns.Client.readString(GetNormalizedRealmName()) or nil
    if not realm or realm == "" then return nil end
    key = wanted .. "-" .. realm:gsub("[%s%.%-]", "")
  end
  return wanted, key, nil
end

-- Record an encounter. Returns the entry and whether it is a first meeting, or nil when there is no
-- readable name. A signal less than RECOUNT_SECONDS after the last one from the same person is the
-- same encounter still: the entry with false, and nothing counted.
local recent = {}   -- [key] = GetTime() of the latest signal from that person
local function record(bareName, key)
  local memory = entries()
  if not memory then return nil end
  local now = GetTime()
  local last = recent[key]
  recent[key] = now
  if last and now - last < RECOUNT_SECONDS then return Memory.entryForKey(key), false, true end
  local entry = rawget(memory, key)
  local before   -- when we last met, before this meeting (nil for a first one)
  if type(entry) ~= "table" then
    entry = { name = bareName, count = 0, last = time() }
    memory[key] = entry
    prune(memory)
  else
    before = tonumber(entry.last)
  end
  entry.count = (tonumber(entry.count) or 0) + 1
  entry.last = time()
  return entry, entry.count == 1, false, before
end

-- First meetings and meetings again are moments in their own right. Memory.meet records the
-- encounter, then fires the matching moment. The line is chosen after the meeting is counted, so
-- ctx.metBefore says whether they had met before it.
local meetFires = {}
local function meetMoment(momentType)
  ns.Moments.define({
    type = momentType, group = "social", family = "social", label = "MOMENT_" .. momentType,
    sentence = ns.Moments.plain("MOMENT_SENTENCE_" .. momentType), tags = { "friendlyTarget" },
    available = function() return ns.Client.supports("CHAT_MSG_TEXT_EMOTE") and ns.Client.has("UnitIsPlayer") end,
    start = function(fire) meetFires[momentType] = fire end,
  })
end
meetMoment("social.firstMeet")
meetMoment("social.meetAgain")

-- Listeners told of every roleplay signal that would make a meeting (an emote or words between me
-- and someone out in the world, outside my group), counted or not: fn(bareName, key, unit), unit
-- nil when no token names them. "I meet a roleplayer" (Moments/Target.lua) listens.
local signalListeners = {}
function Memory.onSignal(fn) signalListeners[#signalListeners + 1] = ns.Guard.wrap(fn, "Memory.onSignal") end

-- A meeting with the player called name (unit, when known, is a token for them). Nothing happens
-- inside an instance, with myself, or with someone in my group. Returns whether a new encounter
-- was counted.
function Memory.meet(name, unit)
  if not Memory.meetingsHere() then return false end
  local bareName, key, known = identify(name, unit)
  if not bareName then return false end
  local mine = bare((UnitName("player")))
  if mine and bareName == mine then return false end   -- myself is nobody met
  if Memory.inMyGroup(bareName, known) then return false end
  for i = 1, #signalListeners do signalListeners[i](bareName, key, known) end
  local entry, isNew, same, before = record(bareName, key)
  if not entry or same then return false end
  local fire = meetFires[isNew and "social.firstMeet" or "social.meetAgain"]
  if fire then
    -- lastSeen: the meeting before this one, so {memory.lastSeen} in a meeting line is not today.
    fire({ targetName = entry.name, targetUnit = known, memoryCount = entry.count, metBefore = not isNew,
           lastSeen = before })
  end
  return true
end

-- Groups ------------------------------------------------------------------------------------------

-- The other members of my party or raid: { bareName, key, unit }, in roster order. A member whose
-- name the client hasn't loaded yet (UNKNOWNOBJECT) is left for the next roster update.
local function roster()
  local out, seen = {}, {}
  local units = {}
  if type(IsInRaid) == "function" and ns.Client.readable(IsInRaid()) then
    for i = 1, 40 do units[#units + 1] = "raid" .. i end
  else
    for i = 1, 4 do units[#units + 1] = "party" .. i end
  end
  local unknown = ns.Client.readString(_G.UNKNOWNOBJECT)
  for _, u in ipairs(units) do
    if UnitExists(u) and ns.Client.readBool(UnitIsUnit(u, "player")) ~= true
        and ns.Client.readBool(UnitIsPlayer(u)) == true then
      local bareName, key = qualified(u)
      if bareName and bareName ~= unknown and key and not seen[key] then
        seen[key] = true
        out[#out + 1] = { bareName = bareName, key = key, unit = u }
      end
    end
  end
  return out
end

local function inGroup()
  return type(IsInGroup) == "function" and ns.Client.readable(IsInGroup()) and true or false
end

-- Count the members who joined since the last look; forget the ones who left, so they count again
-- if they come back. One line speaks for the whole join (the first member met for the first time,
-- else the first new member), out in the world only; silent counts at world entry say nothing.
local function rosterChanged(silent)
  local char = ns.Store.char()
  if not char then return end
  if type(char.grouped) ~= "table" then char.grouped = {} end
  local counted = char.grouped
  if not inGroup() then
    for key in pairs(counted) do counted[key] = nil end
    return
  end
  if ns.Moments.whereNow() == "pvp" then return end   -- a battleground or arena team
  local members = roster()
  local present = {}
  for _, m in ipairs(members) do present[m.key] = true end
  for key in pairs(counted) do
    if not present[key] then counted[key] = nil end
  end
  local first, again
  for _, m in ipairs(members) do
    if not counted[m.key] then
      counted[m.key] = true
      local entry, isNew, same, before = record(m.bareName, m.key)
      if entry and not same then
        local met = { entry = entry, unit = m.unit, isNew = isNew, before = before }
        if isNew and not first then first = met end
        if not again then again = met end
      end
    end
  end
  local pick = first or again
  if not pick or silent or not Memory.meetingsHere() then return end
  local fire = meetFires[pick.isNew and "social.firstMeet" or "social.meetAgain"]
  if fire then
    fire({ targetName = pick.entry.name, targetUnit = pick.unit, memoryCount = pick.entry.count,
           metBefore = not pick.isNew, lastSeen = pick.before, group = true })
  end
end

if ns.Client.supports("GROUP_ROSTER_UPDATE") then
  ns.Client.listen("GROUP_ROSTER_UPDATE", function() rosterChanged(false) end)
  -- Logging in or reloading in a group is no new meeting: whoever was counted stays counted, and
  -- anyone new by then is counted without a word.
  ns.Client.listen("PLAYER_ENTERING_WORLD", function() rosterChanged(true) end)
end

ns.Memory = Memory
