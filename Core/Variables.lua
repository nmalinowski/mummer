local _, ns = ...

-- Variable registry, tokenizer and resolver. Stored text uses {key}. Lua 5.1 only.
local Variables = {}

local MAX_TEXT = 255
local PIPE_BYTE = 124        -- "|"
local SECONDS_PER_DAY = 86400

local function L(key) return ns.L(key) end

local function bareName(name)
  if type(name) ~= "string" then return nil end
  return (name:gsub("%-.*$", ""))
end

-- Whether unit is the person a name stands for: the same name and, when the name carries a realm
-- ("Name-Realm"), the same realm (the player's own when the unit's has none).
local function isNamed(unit, wanted)
  local name, realm = UnitName(unit)
  name, realm = ns.Client.readString(name), ns.Client.readString(realm)
  if not name or not wanted or bareName(name) ~= bareName(wanted) then return false end
  local wantedRealm = wanted:match("%-(.+)$")
  if not wantedRealm then return true end
  if not realm or realm == "" then realm = GetNormalizedRealmName and ns.Client.readString(GetNormalizedRealmName()) end
  if not realm or realm == "" then return true end
  local function normal(realmName) return (realmName:gsub("[%s%.%-]", "")):lower() end
  return normal(realm) == normal(wantedRealm)
end

-- Whether a unit token a moment handed over still stands for the person it named. The token was
-- right when the moment fired, but a held line or a script's later step is read after a key press
-- or a click, and by then "mouseover" or "target" may be someone else, the player included. A
-- name the client hides cannot be checked, so the token is kept as it was.
local function stillNamed(unit, wanted)
  if not UnitExists(unit) then return true end   -- nobody there: nothing is read from it anyway
  local name = ns.Client.readString((UnitName(unit)))
  if not name then return true end
  return isNamed(unit, wanted)
end

local LOOK_AGAIN = { "target", "mouseover", "focus" }

-- The unit to read target details from, or nil for none. A cast target sent by name only
-- is read from "target" only while "target" really is that person. A moment about someone the
-- client cannot name (ctx.targetUnknown: a buff from a passer-by) has no unit: the current
-- target is somebody else, often the player.
local function targetUnit(ctx)
  if ctx and ctx.targetUnknown then return nil end
  if ctx and ctx.targetUnit then
    local wanted = ns.Client.readString(ctx.targetName)
    if wanted and not stillNamed(ctx.targetUnit, wanted) then
      -- Moved on: the person may still be in view under another token; otherwise only their name is known.
      for _, unit in ipairs(LOOK_AGAIN) do
        if unit ~= ctx.targetUnit and UnitExists(unit) and isNamed(unit, wanted) then return unit end
      end
      return nil
    end
    return ctx.targetUnit
  end
  if ctx and ctx.targetName then
    if UnitExists("target") and isNamed("target", ns.Client.readString(ctx.targetName)) then
      return "target"
    end
    return nil
  end
  return "target"
end

-- During one resolve the provider is asked about each unit once: several variables read it.
-- The cache is a fresh table per resolve call, saved and restored around the gsub, so a resolve
-- reached from inside a variable's getter (an RP provider calling back) cannot corrupt the
-- outer resolve's cache.
local aboutCache          -- [unit] = about table or false, only while resolve runs

local function about(ctx)
  local unit = targetUnit(ctx)
  if not unit or not UnitExists(unit) then return nil end
  if not aboutCache then return ns.Persona.about(unit) end
  local hit = aboutCache[unit]
  if hit == nil then
    hit = ns.Persona.about(unit) or false
    aboutCache[unit] = hit
  end
  return hit or nil
end

-- The first thing fn(unit) gives (UnitName's name, UnitClass's class name), when it is readable.
local function unitText(unit, fn)
  if not unit or not UnitExists(unit) then return nil end
  return ns.Client.readString((fn(unit)))
end

local function className(unit) return (UnitClass(unit)) end
local function raceName(unit) return (UnitRace(unit)) end

local function nonEmpty(v)
  if v == nil or v == "" then return nil end
  return v
end

local function pronounOf(profile, field, fallback)
  local pronouns = ns.Persona.pronouns(profile and profile.pronouns)
  return pronouns and pronouns[field] or fallback
end

local function pronoun(ctx, field, fallback) return pronounOf(about(ctx), field, fallback) end

-- My own pronouns, from my roleplay profile (a voice shared by characters says each one's own).
local function myPronoun(field, fallback) return pronounOf(ns.Persona.about("player"), field, fallback) end

-- When I last met the target: in a meeting's own line, the meeting before it (nil for a first one).
local function lastSeen(ctx)
  if ctx and ctx.metBefore ~= nil then return ctx.metBefore and tonumber(ctx.lastSeen) or nil end
  local entry = ns.Memory and ns.Memory.find(ctx and ctx.targetName, targetUnit(ctx))
  return entry and tonumber(entry.last) or nil
end

local WEATHER_KEYS = {
  clear = "WEATHER_CLEAR", rain = "WEATHER_RAIN", snow = "WEATHER_SNOW", sandstorm = "WEATHER_SANDSTORM",
  misc = "WEATHER_MISC",
}

local function timeOfDay()
  local hour = GetGameTime()
  if hour >= 5 and hour <= 11 then return L("TIME_MORNING") end
  if hour >= 12 and hour <= 16 then return L("TIME_AFTERNOON") end
  if hour >= 17 and hour <= 20 then return L("TIME_EVENING") end
  return L("TIME_NIGHT")
end

-- A hidden (secret) health value is unknown: the variable is blank.
local function healthText()
  if ns.Client.healthHidden() then return "" end
  local max = ns.Client.readNumber(UnitHealthMax("player"))
  local health = ns.Client.readNumber(UnitHealth("player"))
  if not max or not health or max <= 0 then return "" end
  return math.floor(health / max * 100) .. "%"
end

-- Menu order. Each get(ctx) returns a string or nil (nil resolves to blank).
local DEFS = {
  { "player.name", "PLAYER", function() return ns.Persona.myName() or UnitName("player") end },
  { "player.title", "PLAYER", function() return ns.Persona.myTitle() end },
  { "player.gameName", "PLAYER", function() return UnitName("player") end },
  { "player.class", "PLAYER", function() return className("player") end },
  { "player.race", "PLAYER", function() return raceName("player") end },
  { "player.they", "PLAYER", function() return myPronoun("they", "they") end },
  { "player.them", "PLAYER", function() return myPronoun("them", "them") end },
  { "player.their", "PLAYER", function() return myPronoun("their", "their") end },
  -- A level-up carries the new level: UnitLevel can lag behind PLAYER_LEVEL_UP.
  { "player.level", "PLAYER", function(ctx) return tostring(ctx and ctx.level or UnitLevel("player")) end },
  { "player.guild", "PLAYER", function() return (GetGuildInfo("player")) end },
  { "player.health", "PLAYER", healthText },
  { "pet.name", "PLAYER", function() return ns.Client.petName() end },
  { "target.name", "TARGET", function(ctx)
      local profile = about(ctx)
      -- A name from a chat event carries its realm ("Name-Realm"); only the name is spoken.
      return nonEmpty(profile and profile.name) or nonEmpty(bareName(ctx and ctx.targetName))
        or nonEmpty(unitText(targetUnit(ctx), UnitName)) or ns.Store.voice().fallbackTarget
    end },
  { "target.gameName", "TARGET", function(ctx) return unitText(targetUnit(ctx), UnitName) end },
  { "target.class", "TARGET", function(ctx)
      local profile = about(ctx)
      return nonEmpty(profile and profile.class) or unitText(targetUnit(ctx), UnitClass)
    end },
  { "target.race", "TARGET", function(ctx)
      local profile = about(ctx)
      return nonEmpty(profile and profile.race) or unitText(targetUnit(ctx), UnitRace)
    end },
  { "target.they", "TARGET", function(ctx) return pronoun(ctx, "they", "they") end },
  { "target.them", "TARGET", function(ctx) return pronoun(ctx, "them", "them") end },
  { "target.their", "TARGET", function(ctx) return pronoun(ctx, "their", "their") end },
  { "target.honorific", "TARGET", function(ctx)
      return pronoun(ctx, "honorific", ns.Store.voice().neutralHonorific)
    end },
  -- Memory keeps the in-game name (an RP name is not one): the target's own character when it is
  -- in view, else the name the event carried, with its realm when it has one.
  { "memory.times", "TARGET", function(ctx)
      local entry = ns.Memory and ns.Memory.find(ctx and ctx.targetName, targetUnit(ctx))
      local count = entry and math.floor(tonumber(entry.count) or 0) or 0
      if count <= 0 then return nil end
      return tostring(count)
    end },
  -- In a meeting's own line (ctx.metBefore set) it is the meeting before this one, none for a first.
  { "memory.lastSeen", "TARGET", function(ctx)
      local at = lastSeen(ctx)
      return at and date("%d %b %Y", at) or nil
    end },
  { "memory.ago", "TARGET", function(ctx)
      local at = lastSeen(ctx)
      if not at then return nil end
      local days = math.floor((time() - at) / SECONDS_PER_DAY)
      if days <= 0 then return L("MEMORY_AGO_TODAY") end
      if days == 1 then return L("MEMORY_AGO_YESTERDAY") end
      return ns.L("MEMORY_AGO_DAYS", days)
    end },
  { "mouseover.name", "TARGET", function() return unitText("mouseover", UnitName) end },
  { "zone", "PLACE", function() return GetRealZoneText() end },
  { "lore", "PLACE", function(ctx) return ns.Lore and ns.Lore.tale(nil, ctx and ctx.preview, ctx and ctx.loreHeard) end },
  { "subzone", "PLACE", function()
      return nonEmpty(GetSubZoneText()) or GetRealZoneText()
    end },
  { "time", "WORLD", timeOfDay },
  { "weather", "WORLD", function(ctx)
      local kind = ctx and ctx.weather
      return WEATHER_KEYS[kind] and ns.L(WEATHER_KEYS[kind])
    end },
  { "spell", "WORLD", function(ctx) return ctx and ctx.spellName end },
  { "skill", "WORLD", function(ctx) return ctx and ctx.skillName end },
  { "steps", "WORLD", function() return tostring(math.floor(ns.Store.char().steps or 0)) end },
  { "kills", "WORLD", function()
      local char = ns.Store.char()
      return tostring(math.floor(char and char.sessionKills or 0))
    end },
  { "killsTotal", "WORLD", function()
      local char = ns.Store.char()
      return tostring(math.floor(char and char.kills or 0))
    end },
  { "mood", "WORLD", function() return ns.Mood and ns.Mood.word() end },
  { "buff", "WORLD", function(ctx) return ctx and ctx.buffName end },
  { "boss", "WORLD", function(ctx) return ctx and ctx.boss end },
  { "faction", "WORLD", function(ctx) return ctx and ctx.faction end },
  { "standing", "WORLD", function(ctx) return ctx and ctx.standing end },
  { "whisper", "WORLD", function(ctx) return ctx and ctx.whisper end },
  { "item.name", "WORLD", function(ctx) return ctx and ctx.itemName end },
  { "item.quality", "WORLD", function(ctx)
      local q = ctx and ctx.itemQuality
      return q and ns.L("QUALITY_" .. q) or nil
    end },
  { "presence.count", "WORLD", function(ctx)
      local n = ctx and ctx.presentCount
      return n and tostring(n) or nil
    end },
  { "presence.state", "WORLD", function(ctx)
      local s = ctx and ctx.presence
      return s and ns.L("PRESENCE_" .. s:upper()) or nil
    end },
  { "gesture", "WORLD", function(ctx) return ctx and ctx.gesture end },
}

local BY_KEY = {}
for _, def in ipairs(DEFS) do BY_KEY[def[1]] = def end

function Variables.list()
  local out = {}
  for _, def in ipairs(DEFS) do
    out[#out + 1] = { key = def[1], label = L("VAR_" .. def[1]), group = L("VARGROUP_" .. def[2]) }
  end
  return out
end

local function canonicalKey(key)
  if BY_KEY[key] then return key end
  if key:find("^%u") then
    local lower = key:sub(1, 1):lower() .. key:sub(2)
    if BY_KEY[lower] then return lower end
  end
  return nil
end

function Variables.tokens(text)
  local out = {}
  text = tostring(text or "")
  local pos = 1
  while true do
    local first, last, key = text:find("{([%w%.]+)}", pos)
    if not first then break end
    if first > pos then out[#out + 1] = { text = text:sub(pos, first - 1) } end
    local canonical = canonicalKey(key)
    out[#out + 1] = { var = key, key = canonical, known = canonical ~= nil }
    pos = last + 1
  end
  if pos <= #text then out[#out + 1] = { text = text:sub(pos) } end
  return out
end

function Variables.resolve(text, ctx, whole)
  text = tostring(text or "")
  if text:find("{", 1, true) then
    local savedCache = aboutCache
    aboutCache = {}
    text = text:gsub("{([%w%.]+)}", function(key)
      local def = BY_KEY[key]
      -- {Target.they} at the start of a sentence: the same variable, its first letter a capital.
      local capital = false
      if not def and key:find("^%u") then
        def = BY_KEY[key:sub(1, 1):lower() .. key:sub(2)]
        capital = def ~= nil
      end
      if not def then return nil end   -- unknown: left as typed
      local ok, value = pcall(def[3], ctx)
      if not ok then return "" end
      value = ns.Client.readable(value)   -- a hidden value says nothing
      if value == nil then return "" end
      value = tostring(value)
      if capital then value = value:sub(1, 1):upper() .. value:sub(2) end
      return value
    end)
    aboutCache = savedCache
  end
  -- A stray "|" makes the chat send throw; escapes go and a lone pipe is sent as a literal one.
  text = ns.Schema.stripEscapes(text, "double")
  text = text:gsub("%c+", " "):gsub(" +", " "):gsub("^ ", ""):gsub(" $", "")
  if whole then return text end
  return Variables.fit(text, MAX_TEXT)
end

-- A resolved line cut to at most maxBytes, on a character boundary and without splitting a "||".
function Variables.fit(text, maxBytes)
  text = ns.Schema.cut(text, maxBytes)
  -- Every pipe left is one of a "||" pair; the cut may have split the last pair.
  local last = #text
  while last > 0 and text:byte(last) == PIPE_BYTE do last = last - 1 end
  if (#text - last) % 2 == 1 then text = text:sub(1, -2) end
  return text
end

-- The unit a line's target details are read from (see targetUnit above); Speaker's line conditions
-- read the same one.
Variables.targetUnit = targetUnit

ns.Variables = Variables
