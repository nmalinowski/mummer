local _, ns = ...

-- Starter scenes for a new voice and the optional class set. Premade scenes carry premade = "starter"
-- or "class" until the player edits them (Store clears the field on any edit). Lua 5.1 only.
local Premades = {}

local function localised(data)
  local locale = type(GetLocale) == "function" and GetLocale() or "enUS"
  return data and (data[locale] or data.enUS) or {}
end

local function addScene(def, kind)
  local scene = ns.Store.addScene(def.name)
  if not scene then return nil end   -- the name is taken (or reserved): this scene is skipped
  ns.Store.updateScene(scene.id, { channel = def.channel, tags = def.tags })
  for _, text in ipairs(def.lines) do ns.Store.addLine(scene.id, text) end
  scene.premade = kind   -- set last: building the scene went through the editing functions
  return scene
end

-- The player's race token (UnitRace's second return, "Troll"), or nil when the client hides it.
local function raceToken()
  return ns.Client.readString((select(2, UnitRace("player"))))
end

-- Race tokens some clients report under another name than the one the data is keyed by. The
-- haranir's client files spell the race "Harronir"; which one UnitRace gives is still to be seen.
local RACE_ALIASES = { Earthen = "EarthenDwarf", Harronir = "Haranir" }

-- The race's entry in a set of race data, by its token or the token's alias; nil when it has none.
local function raceEntry(data, token)
  if not token or type(data) ~= "table" then return nil end
  return data[token] or (RACE_ALIASES[token] and data[RACE_ALIASES[token]]) or nil
end

-- The name of the spell a racial scene is tied to: one id or a list of them (a racial has an id per
-- class or client). The first id the player knows, where the client can say; where it cannot, the
-- first id the client can name. Nil when the player knows none of them.
local function racialSpellName(spell)
  local ids = type(spell) == "table" and spell or { spell }
  local fallback
  for _, id in ipairs(ids) do
    local name = ns.Client.spellName(id)
    if name then
      local known = ns.Client.knowsSpell(id)
      if known == true then return name end
      if known == nil and not fallback then fallback = name end
    end
  end
  return fallback
end

-- Whether the player is in the world, so the spellbook can be asked. The first voice is made at
-- ADDON_LOADED, before PLAYER_LOGIN, when the spellbook may still read as empty.
local function loggedIn()
  if type(IsLoggedIn) ~= "function" then return true end
  local ok, value = pcall(IsLoggedIn)
  if not ok then return true end
  return ns.Client.readBool(value) ~= false
end

local function installRaceScene(def)
  local spellName
  if def.spell then
    spellName = racialSpellName(def.spell)
    if not spellName then return end   -- not a spell this character knows: the scene goes with it
  end
  local scene = addScene(def, "race")
  local momentType = def.moment and def.moment.type or (def.spell and "spell.cast" or nil)
  if scene and momentType then
    local filters = {}
    for k, v in pairs(def.moment and def.moment.filters or {}) do filters[k] = v end
    -- A home ground is named by the client in its own language where it can say, else in English.
    local zone = def.moment and def.moment.map and ns.Client.mapName(def.moment.map)
    if zone then filters.zone = zone end
    if spellName then filters.spell = spellName end
    ns.Store.addMoment(momentType, scene.id, filters)
  end
end

local pendingRacials   -- { voice, defs }: racial scenes waiting for PLAYER_LOGIN to ask the spellbook

ns.Client.listen("PLAYER_LOGIN", function()
  local pending = pendingRacials
  pendingRacials = nil
  if not pending or not ns.Store.ready() or ns.Store.voice() ~= pending.voice then return end
  for _, def in ipairs(pending.defs) do installRaceScene(def) end
end)

-- The race's own scenes: a home-ground scene tied to its starting zone, and its racial ability
-- tied by spell id, installed only where the player knows the spell (asked once in the world).
local function installRaceSet(voice)
  local defs = raceEntry(localised(ns.Data and ns.Data.Races), raceToken())
  if not defs then return end
  local waiting = {}
  for _, def in ipairs(defs) do
    if def.spell and not loggedIn() then waiting[#waiting + 1] = def else installRaceScene(def) end
  end
  if #waiting > 0 then pendingRacials = { voice = voice, defs = waiting } end
end

local installClassSet   -- defined below with the class set it installs

-- The fused race-and-class scene: five lines in the race's voice naming this character's class,
-- played on login. Built from the character's own race and class, so every playable combination
-- has one and no impossible combination can be made.
local function installComboScene()
  local token = raceToken()
  local def = raceEntry(localised(ns.Data and ns.Data.Combos).races, token)
  if not def then return end
  local classLocal = ns.Client.readString((UnitClass("player")))
  if not classLocal or classLocal == "" then return end
  local lines = {}
  for _, text in ipairs(def.lines) do
    lines[#lines + 1] = text:gsub("{class}", function() return classLocal end)
  end
  local scene = addScene({ name = def.epithet .. " " .. classLocal, channel = "SAY", tags = {}, lines = lines }, "race")
  if scene then ns.Store.addMoment("self.login", scene.id) end
end

-- A starter scene, with the moment it comes with (if it has one).
local function installStarterScene(def)
  local scene = addScene(def, "starter")
  if scene and def.moment then ns.Store.addMoment(def.moment.type, scene.id, def.moment.filters) end
  return scene
end

-- Adds to the active voice every starter scene it has no scene of that name for (a voice made before
-- a starter scene was shipped gets it this way). Returns how many were added.
function Premades.addMissingStarters()
  local added = 0
  for _, def in ipairs(localised(ns.Data and ns.Data.Starter)) do
    if not ns.Store.scene(def.name) and installStarterScene(def) then added = added + 1 end
  end
  return added
end

-- Called by Store when it creates a character's first voice (the active voice at that point).
function Premades.installStarter(voice)
  if ns.Store.voice() ~= voice then return end
  for _, def in ipairs(localised(ns.Data and ns.Data.Starter)) do installStarterScene(def) end
  installRaceSet(voice)
  installComboScene()
  installClassSet()   -- the class set comes with the voice; /mum classes off still removes it
end

-- True when the active voice holds class scenes (the state lives in the voice, so a voice switch shows its own).
function Premades.hasClassSet()
  for _, scene in ipairs(ns.Store.voice().scenes) do
    if scene.premade == "class" then return true end
  end
  return false
end

-- The player's class token ("PRIEST"), or nil when the client hides it.
local function classToken()
  return ns.Client.readString((select(2, UnitClass("player"))))
end

-- True when this character's class has a set of scenes.
function Premades.classAvailable()
  local token = classToken()
  local sets = token and localised(ns.Data and ns.Data.Classes)[token] or nil
  return sets ~= nil and #sets > 0
end

installClassSet = function()
  for _, def in ipairs(localised(ns.Data and ns.Data.Classes)[classToken()] or {}) do
    local spell = ns.Client.spellName(def.spell)
    local taken = ns.Store.scene(def.name)
    if spell and not taken then
      local scene = addScene(def, "class")
      if scene and def.moment then ns.Store.addMoment(def.moment.type, scene.id, {})
      elseif scene then ns.Store.addMoment("spell.cast", scene.id, { spell = spell }) end
    end
  end
end

-- A moment that arrived with its class scene: the spell cast it was installed with (or its own
-- moment, with no filters), unpinned, with no other filter.
local function installedMoment(moment)
  if moment.pinned then return false end
  if moment.type == "social.buffedBack" then return next(moment.filters) == nil end
  if moment.type ~= "spell.cast" then return false end
  for key in pairs(moment.filters) do
    if key ~= "spell" then return false end
  end
  return true
end

local function removeClassSet()
  local doomed = {}
  for _, scene in ipairs(ns.Store.voice().scenes) do
    if scene.premade == "class" then
      local moments, plain = ns.Store.momentsFor(scene.id), true
      for _, moment in ipairs(moments) do
        if not installedMoment(moment) then plain = false end
      end
      if plain then doomed[#doomed + 1] = { scene = scene, moments = moments } else scene.premade = nil end
    end
  end
  for _, entry in ipairs(doomed) do
    for _, moment in ipairs(entry.moments) do ns.Store.deleteMoment(moment.id) end
    ns.Store.deleteScene(entry.scene.id)
  end
end

-- On copies this class's scenes into the active voice; off removes the ones still untouched and
-- hands any it keeps (because the player added a moment to them) over to the player.
function Premades.setClassSet(on)
  if on then installClassSet() else removeClassSet() end
  return Premades.hasClassSet()
end

ns.Premades = Premades
