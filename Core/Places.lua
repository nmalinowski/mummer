local _, ns = ...

-- A voice for each kind of place, after Manners' profiles that switch by themselves (Manners by
-- Sacha, MIT license): this character can pick a voice for the world, dungeons, raids and
-- battlegrounds, and Mummer switches to it on going into that kind of place. Only a change of
-- place switches: a voice you choose by hand stays until you go somewhere else (a /reload is no
-- change of place), and a place with no voice picked leaves the voice as it is. Lua 5.1 only.
local Places = {}
local L = ns.L

Places.KINDS = { "world", "dungeon", "raid", "pvp" }

local function picks()
  local char = ns.Store.ready() and ns.Store.char()
  return char and char.placeVoices or nil
end

-- The voice picked for a kind of place, or nil.
function Places.voiceFor(kind)
  local map = picks()
  local key = map and map[kind]
  if key and ns.Store.voiceByKey(key) then return key end
  return nil
end

-- Pick a voice for a kind of place (nil: none).
function Places.pick(kind, key)
  local map = picks()
  if not map then return false end
  local valid = false
  for _, k in ipairs(Places.KINDS) do if k == kind then valid = true end end
  if not valid then return false end
  map[kind] = type(key) == "string" and key or nil
  ns.Bus.emit("settings.changed", "placeVoices")
  return true
end

-- Look where the player is, and switch voice when the kind of place changed and has a voice.
function Places.look()
  if not ns.Store.ready() then return end
  local kind = ns.Moments.whereNow()
  -- Kept for the character, so a /reload (or a login where you logged out) changes nothing.
  local char = ns.Store.char()
  if not char or kind == char.lastPlace then return end
  char.lastPlace = kind
  local key = Places.voiceFor(kind)
  if not key or key == ns.Store.voice().key then return end
  ns.Store.useVoice(key)
  print(L("PLACE_SWITCHED", ns.ScenePage and ns.ScenePage.inert(ns.Store.voice().name) or ns.Store.voice().name,
    L["PLACE_" .. kind:upper()]))
end

ns.Client.listen("PLAYER_ENTERING_WORLD", function() Places.look() end)
ns.Client.listen("ZONE_CHANGED_NEW_AREA", function() Places.look() end)

ns.Places = Places
