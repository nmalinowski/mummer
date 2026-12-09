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

-- Called by Store when it creates a character's first voice (the active voice at that point).
function Premades.installStarter(voice)
  if ns.Store.voice() ~= voice then return end
  for _, def in ipairs(localised(ns.Data and ns.Data.Starter)) do addScene(def, "starter") end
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

local function installClassSet()
  for _, def in ipairs(localised(ns.Data and ns.Data.Classes)[classToken()] or {}) do
    local spell = ns.Client.spellName(def.spell)
    local taken = ns.Store.scene(def.name)
    if spell and not taken then
      local scene = addScene(def, "class")
      if scene then ns.Store.addMoment("spell.cast", scene.id, { spell = spell }) end
    end
  end
end

-- A moment that arrived with its class scene: the spell cast it was installed with, unpinned, with
-- no other filter.
local function installedMoment(moment)
  if moment.type ~= "spell.cast" or moment.pinned then return false end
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
