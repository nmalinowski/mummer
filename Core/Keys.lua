local _, ns = ...

-- Keys for saying something on a whim: a line from any scene, a quirk, or an emote; ten keys for
-- the favorite scenes; and a key that opens the emote search. Each is a key press (hardware), so
-- a line goes out at once (the whim keys ignore cooldowns; a favorite keeps its scene's).
-- Lua 5.1 only.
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

-- Logs how a scene's waiting line went, once it is said or expires.
local function logResultOf(scene)
  return function(result, sentText) ns.Log.add({ outcome = result, sceneId = scene.id, text = sentText }) end
end

local function play(scene)
  local outcome, text = ns.Speaker.play(scene, CTX, { hardware = true, ignoreCooldown = true,
    onResult = logResultOf(scene) })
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

-- While the game has chat closed to addons an emote is not sent either: says so and returns true.
local function emoteLocked()
  if not ns.Client.chatLocked() then return false end
  print(ns.L("KEYS_EMOTE_LOCKED"))
  return true
end

-- Do an emote picked at random from the favorites, or from the friendly, happy and silly ones.
-- Returns the token, false when chat is closed to addons (and says so), or nil when there is none.
function Keys.randomEmote()
  if emoteLocked() then return false end
  local token = ns.EmoteBook.randomToken()
  if not token then return nil end
  ns.Client.emote(token)
  return token
end

-- Play favorite scene n (1 to 10), as the wheel would. Returns the outcome, or nil when that
-- place has no scene.
function Keys.favourite(n)
  if not ns.Store.ready() then return nil end
  local id = ns.Store.sceneKeys()[n]
  local scene = id and ns.Store.scene(id)
  if not scene then print(ns.L("KEYS_NO_FAVOURITE", n)); return nil end
  ns.Store.countUse("scene", scene.id)
  local outcome, text = ns.Speaker.play(scene, CTX, { hardware = true, onResult = logResultOf(scene) })
  if outcome == "primed" then return outcome end
  local wait = outcome == "cooldown" and ns.Speaker.cooldownLeft(scene) or nil
  ns.Log.add({ outcome = outcome, sceneId = scene.id, text = text, wait = wait })
  return outcome
end

-- A specific emote chosen from the wheel, a quick menu or the emote search.
function Keys.playEmote(token)
  if type(token) ~= "string" or token == "" or emoteLocked() then return end
  ns.Client.emote(token)
  ns.Store.countUse("emote", token)
end

-- Open the emote search in the middle of the screen; the emote chosen is done at once.
function Keys.emoteSearch()
  if not ns.Store.ready() or not ns.Pickers then return false end
  return ns.Pickers.emote(nil, nil, Keys.playEmote, nil, { fromKey = true })
end

Mummer_RandomLine = ns.Guard.wrap(function() Keys.randomLine() end, "Mummer_RandomLine")
Mummer_Quirk = ns.Guard.wrap(function() Keys.quirk() end, "Mummer_Quirk")
Mummer_RandomEmote = ns.Guard.wrap(function() Keys.randomEmote() end, "Mummer_RandomEmote")

Mummer_SceneKey = ns.Guard.wrap(function(n) Keys.favourite(n) end, "Mummer_SceneKey")
Mummer_Emotes = ns.Guard.wrap(function() Keys.emoteSearch() end, "Mummer_Emotes")

ns.Keys = Keys
