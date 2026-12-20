local _, ns = ...

-- Action bar buttons for scenes. A scene's button is a per-character macro named for the scene
-- that runs "/mum <scene name>", with the scene's icon; Macro.pickUp makes it (or brings an
-- existing one up to date) and puts it on the cursor, to be dropped on any action bar.
-- Only a macro Mummer made is ever changed: one whose text is a single "/mum" line. The game
-- refuses to make or change macros in combat, so this waits for it to end. Lua 5.1 only.
local Macro = {}
local L = ns.L

local NAME_MAX = 16        -- the game's longest macro name
local BODY_MAX = 255       -- the game's longest macro text
local CHARACTER_MACROS = 18   -- per-character macro slots, where the client does not say
local MAX_NUMBERED = 9     -- the highest number a clashing macro name is given
local DEFAULT_ICON = "INV_Misc_QuestionMark"
local PREFIX = "/mum "

local function api(name)
  local fn = _G[name]
  return type(fn) == "function" and fn or nil
end

local function inCombat() return InCombatLockdown ~= nil and InCombatLockdown() and true or false end

-- The macro's name and text for a scene.
function Macro.nameFor(scene) return ns.Schema.cut(scene.name, NAME_MAX) end
function Macro.bodyFor(scene) return PREFIX .. scene.name end

-- Whether a macro's text is one Mummer wrote: a single "/mum" line and nothing else.
local function ours(body)
  return type(body) == "string" and body:sub(1, #PREFIX) == PREFIX and not body:find("\n", 1, true)
end

-- How many per-character macros there are room for, and how many there are.
local function characterRoom()
  local most = tonumber(_G.MAX_CHARACTER_MACROS) or CHARACTER_MACROS
  local characterCount = 0
  local count = api("GetNumMacros")
  if count then characterCount = select(2, count()) end
  return most, characterCount or 0
end

-- Make or update the scene's macro and put it on the cursor. Returns true, or nil and a message
-- for the player.
function Macro.pickUp(sceneId)
  local scene = ns.Store.scene(sceneId)
  if not scene then return nil, L.MACRO_NO_SCENE end
  local create, edit, pickup, find = api("CreateMacro"), api("EditMacro"), api("PickupMacro"), api("GetMacroIndexByName")
  if not (create and edit and pickup and find) then return nil, L.MACRO_UNSUPPORTED end
  if inCombat() then return nil, L.MACRO_COMBAT end
  local name, body = Macro.nameFor(scene), Macro.bodyFor(scene)
  if #body > BODY_MAX then return nil, L.MACRO_TOO_LONG end
  local icon = scene.icon or DEFAULT_ICON
  local info = api("GetMacroInfo")
  local function bodyAt(i)
    if info then return (select(3, info(i))) end
  end
  -- Two scenes whose names share their first 16 bytes ("Morning greeting" and "Morning greeting
  -- (copy)") would get one macro name: a macro of ours that plays another scene still there is
  -- that scene's button, so this one is numbered ("Morning greet 2") rather than taking it over.
  local function anotherScenes(oldBody)
    if not ours(oldBody) or oldBody == body then return false end
    local other = ns.Store.scene(oldBody:sub(#PREFIX + 1))
    return other ~= nil and other.id ~= scene.id
  end
  local index = find(name)
  local n = 1
  while index and index > 0 and anotherScenes(bodyAt(index)) and n < MAX_NUMBERED do
    n = n + 1
    local suffix = " " .. n
    name = ns.Schema.cut(scene.name, NAME_MAX - #suffix):gsub("%s+$", "") .. suffix
    index = find(name)
  end
  if index and index > 0 then
    local oldBody = bodyAt(index)
    if not ours(oldBody) or anotherScenes(oldBody) then
      return nil, L("MACRO_NAME_TAKEN", ns.ScenePage and ns.ScenePage.inert(name) or name)
    end
    index = edit(index, name, icon, body) or index
  else
    local most, have = characterRoom()
    if have >= most then return nil, L.MACRO_FULL end
    index = create(name, icon, body, true)
    if not index or index == 0 then return nil, L.MACRO_FULL end
  end
  pickup(index)
  return true
end

ns.Macro = Macro
