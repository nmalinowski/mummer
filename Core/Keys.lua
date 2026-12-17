local _, ns = ...

-- Keys for saying something on a whim: a line from any scene, a quirk, or an emote. Each is a key
-- press (hardware), so a line goes out at once, cooldowns aside. Lua 5.1 only.
local Keys = {}

local CTX = {}   -- a key press has no event behind it: no context, as /mum <scene>

-- The scene the quirk key plays: the one named as the Quirks starter is.
Keys.QUIRK_SCENE = "Quirks"

local function hasLine(scene)
  for _, line in ipairs(scene.lines or {}) do
    if line.enabled ~= false then return true end
  end
  return #(scene.script or {}) > 0
end

local function play(scene)
  local outcome, text = ns.Speaker.play(scene, CTX, { hardware = true, ignoreCooldown = true,
    onResult = function(result, sentText) ns.Log.add({ outcome = result, sceneId = scene.id, text = sentText }) end })
  if outcome == "primed" then return outcome end
  ns.Log.add({ outcome = outcome, sceneId = scene.id, text = text })
  return outcome
end

-- The scenes the random line key can pick: switched on, with a line to say.
function Keys.candidates()
  local list = {}
  if not ns.Store.ready() then return list end
  for _, scene in ipairs(ns.Store.voice().scenes) do
    if scene.enabled ~= false and hasLine(scene) then list[#list + 1] = scene end
  end
  return list
end

-- Say a line from a scene picked at random. Returns the outcome, or nil when there is no scene.
function Keys.randomLine()
  local list = Keys.candidates()
  if #list == 0 then print(ns.L("KEYS_NO_SCENE")); return nil end
  return play(list[ns.random(#list)])
end

-- Play the Quirks scene. Returns the outcome, or nil when this voice has none.
function Keys.quirk()
  if not ns.Store.ready() then return nil end
  local scene = ns.Store.scene(Keys.QUIRK_SCENE)
  if not scene then print(ns.L("KEYS_NO_QUIRKS", Keys.QUIRK_SCENE)); return nil end
  return play(scene)
end

-- Do an emote picked at random from the favourites, or from the friendly, happy and silly ones.
-- Returns the token, or nil.
function Keys.randomEmote()
  local token = ns.EmoteBook.randomToken()
  if not token then return nil end
  ns.Client.emote(token)
  return token
end

Mummer_RandomLine = ns.Guard.wrap(function() Keys.randomLine() end, "Mummer_RandomLine")
Mummer_Quirk = ns.Guard.wrap(function() Keys.quirk() end, "Mummer_Quirk")
Mummer_RandomEmote = ns.Guard.wrap(function() Keys.randomEmote() end, "Mummer_RandomEmote")

ns.Keys = Keys
