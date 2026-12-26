local _, ns = ...

-- The one place that talks to the game client's API: which client this is (its flavor), chat and
-- emotes, events and timers (each handler guarded), and reads that turn a value the client hides
-- from addons (a secret value) into nil. Lua 5.1 only.
local Client = {}

-- Client flavors by WOW_PROJECT_ID.
local FLAVORS = { [1] = "retail", [2] = "era", [5] = "tbc", [11] = "wrath", [14] = "cata", [19] = "mop" }
-- The Forever client's project id, for a build that lacks the WOW_PROJECT_CAMELOT constant.
local FOREVER_PROJECT_ID = 18

local function detectFlavor()
  local id = WOW_PROJECT_ID
  if id == (WOW_PROJECT_CAMELOT or FOREVER_PROJECT_ID) then return "forever" end
  return FLAVORS[id] or "retail"
end

Client.flavor = detectFlavor()

-- Walk a dotted global path ("C_ChatInfo.SendChatMessage") without allocating or erroring.
local function resolve(path)
  if type(path) ~= "string" then return nil end
  local dot = path:find(".", 1, true)
  if not dot then return _G[path] end
  local node, pos = _G, 1
  while true do
    if type(node) ~= "table" then return nil end
    if dot ~= pos then
      node = node[dot and path:sub(pos, dot - 1) or path:sub(pos)]
      if node == nil then return nil end
    end
    if not dot then return node end
    pos = dot + 1
    dot = path:find(".", pos, true)
  end
end

-- Walk a dotted global path ("C_ChatInfo.SendChatMessage") without erroring; true if it exists.
function Client.has(path)
  return resolve(path) ~= nil
end

function Client.chat(text, channel, target, language)
  if Client.has("C_ChatInfo.SendChatMessage") then
    ns.Debug.run("SendChatMessage " .. tostring(channel), C_ChatInfo.SendChatMessage, text, channel, language, target)
  elseif SendChatMessage then
    ns.Debug.run("SendChatMessage " .. tostring(channel), SendChatMessage, text, channel, language, target)
  end
end

function Client.emote(token)
  if Client.has("C_ChatInfo.PerformEmote") then
    ns.Debug.run("PerformEmote", C_ChatInfo.PerformEmote, token)
  elseif DoEmote then
    ns.Debug.run("DoEmote", DoEmote, token)
  end
end

-- Whether the game has closed chat to addons for now (an encounter or a rated match on Retail 12).
function Client.chatLocked()
  if not Client.has("C_ChatInfo.InChatMessagingLockdown") then return false end
  local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
  return ok and Client.readable(locked) == true
end

-- Outdoors the game lets an addon /say, /yell or /e only from a key press or click; inside an
-- instance it does not ask for one. Player housing (a neighborhood or a house's inside) reads as
-- an instance but is open world for chat, so it asks for one too.
-- (AreOutgoingAddonChatMessagesRestricted is about addon messages, not chat, so it says nothing here.)
local HOUSING = { neighborhood = true, interior = true }
function Client.chatNeedsHardware()
  if not IsInInstance then return true end
  local inside, kind = IsInInstance()
  return not inside or HOUSING[kind] == true
end

-- Whether a text box has the keyboard (the chat box, say): key presses go there, not to the game.
function Client.typing()
  local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
  return focus ~= nil
end

local frame, handlers

local function ensureFrame()
  if frame then return end
  handlers = {}
  frame = CreateFrame("Frame")
  frame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do list[i](...) end
  end)
end

-- Register fn for a client event. Returns false (registering nothing) if the client rejects the event.
function Client.listen(event, fn)
  if Client.closed(event) then return false end
  ensureFrame()
  if not handlers[event] then
    local blocks = ns.Debug.blocks()
    if not pcall(ns.Debug.run, "RegisterEvent " .. event, frame.RegisterEvent, frame, event)
        or ns.Debug.blocks() ~= blocks then
      return false
    end
    handlers[event] = {}
  end
  local list = handlers[event]
  list[#list + 1] = ns.Guard.wrap(fn, "Client:" .. tostring(event))
  return true
end

-- Register fn for a unit event of one unit only, so other units' events (a raid's UNIT_AURA, say)
-- never reach it. fn gets the same arguments as with listen, the unit first. Uses RegisterUnitEvent
-- where the frame has it; elsewhere a plain registration with the unit checked first.
local unitLists = {}   -- [event .. "|" .. unit] = handlers
-- A frame whose unit registration failed, kept for the next try: the game never frees a frame.
local spareFrame

function Client.listenUnit(event, unit, fn)
  if Client.closed(event) then return false end
  local key = event .. "|" .. unit
  local list = unitLists[key]
  if not list then
    local unitFrame = spareFrame or CreateFrame("Frame")
    spareFrame = nil
    local blocks = ns.Debug.blocks()
    local registered = unitFrame.RegisterUnitEvent
      and pcall(ns.Debug.run, "RegisterEvent " .. event, unitFrame.RegisterUnitEvent, unitFrame, event, unit)
    if ns.Debug.blocks() ~= blocks then
      spareFrame = unitFrame
      return false
    end
    if not registered then
      spareFrame = unitFrame
      return Client.listen(event, function(eventUnit, ...)
        if eventUnit == unit then return fn(eventUnit, ...) end
      end)
    end
    list = {}
    unitLists[key] = list
    unitFrame:SetScript("OnEvent", function(_, _, ...)
      for i = 1, #list do list[i](...) end
    end)
  end
  list[#list + 1] = ns.Guard.wrap(fn, "Client:" .. tostring(event))
  return true
end

-- A value the client hides from addons (a secret value on Retail and the Forever client) reads as
-- nil, "unknown": callers neither compare, change nor do arithmetic on it. The value is handed to
-- issecretvalue before anything else touches it: no comparison, type check, index or concatenation
-- happens on a value that has not passed. A failing check reads as secret.
function Client.isSecret(value)
  local check = _G.issecretvalue
  if not check then return false end
  local ok, hidden = pcall(check, value)
  return not ok or hidden == true
end

function Client.readable(value)
  if Client.isSecret(value) then return nil end
  return value
end

-- A readable string, or nil. The type is looked at only after the secret check.
function Client.readString(value)
  if Client.isSecret(value) then return nil end
  if type(value) ~= "string" then return nil end
  return value
end

-- A readable flag as true or false, or nil when the client hides it. A plain truth test: clients
-- that answer 1 or nil read as true or false too.
function Client.readBool(value)
  if Client.isSecret(value) then return nil end
  return value and true or false
end

-- A readable number, or nil.
function Client.readNumber(value)
  if Client.isSecret(value) then return nil end
  if type(value) ~= "number" then return nil end
  return value
end

function Client.after(seconds, fn)
  return C_Timer.After(seconds, ns.Guard.wrap(fn, "Client.after"))
end

function Client.every(seconds, fn)
  return C_Timer.NewTicker(seconds, ns.Guard.wrap(fn, "Client.every"))
end

-- Health values are hidden from addons in combat on retail and the newest client.
function Client.healthHidden()
  if Client.flavor ~= "retail" and Client.flavor ~= "forever" then return false end
  local combat = UnitAffectingCombat("player")
  if Client.isSecret(combat) then return true end   -- a hidden combat state hides the health too
  return combat and true or false
end

-- Events the clients with secret values (Retail 12 and the Forever client built on it) close to
-- addons: registering one is an action only the game's own UI may take, and the game says the addon
-- was blocked, pcall or not. They are never registered there, not even to see if they exist.
local CLOSED = { COMBAT_LOG_EVENT_UNFILTERED = true }

-- Whether this is a client with secret values: issecretvalue exists there. The Classic clients
-- may carry the function too, but their combat log is open, so they count only on Retail and Forever.
function Client.secretValues()
  return Client.has("issecretvalue") and (Client.flavor == "retail" or Client.flavor == "forever")
end

-- Why an event is not to be registered, without asking the client, or nil: "closed" (above), or
-- "blocked" when the game forbade registering it on this build before (Debug.isBlocked).
function Client.closed(event)
  if CLOSED[event] and Client.secretValues() then return "closed" end
  if ns.Debug.isBlocked("RegisterEvent " .. tostring(event)) then return "blocked" end
  return nil
end

-- The latest event supports() turned down and why ("closed", "blocked", "rejected"), so a caller can say
-- what made a detector unavailable. Cleared with Client.clearRefusal().
local refusal
function Client.refusal() return refusal end
function Client.clearRefusal() refusal = nil end

-- True when the client accepts every named event, so a detector can report itself unavailable.
local probe
function Client.supports(...)
  for i = 1, select("#", ...) do
    local event = select(i, ...)
    local why = Client.closed(event)
    if why then refusal = { event = event, why = why } return false end
  end
  if not probe then probe = CreateFrame("Frame") end
  for i = 1, select("#", ...) do
    local event = select(i, ...)
    local blocks = ns.Debug.blocks()
    if not pcall(ns.Debug.run, "RegisterEvent " .. event, probe.RegisterEvent, probe, event) then
      refusal = { event = event, why = "rejected" }
      return false
    end
    pcall(probe.UnregisterEvent, probe, event)
    if ns.Debug.blocks() ~= blocks then
      refusal = { event = event, why = "blocked" }
      return false
    end
  end
  return true
end

-- The name of the player's pet, or nil when none is out: the combat pet (a hunter's beast, a
-- warlock's demon) first, else the companion following the player where the client's pet journal
-- says which (its own name if the player gave it one, else its kind's).
function Client.petName()
  if Client.readable(UnitExists("pet")) then
    local name = Client.readString((UnitName("pet")))
    if name and name ~= "" and name ~= rawget(_G, "UNKNOWNOBJECT") then return name end
  end
  if not (Client.has("C_PetJournal.GetSummonedPetGUID") and Client.has("C_PetJournal.GetPetInfoByPetID")) then return nil end
  local ok, guid = pcall(C_PetJournal.GetSummonedPetGUID)
  guid = ok and Client.readString(guid) or nil
  if not guid or guid == "" then return nil end
  local found, _, custom, _, _, _, _, _, kind = pcall(C_PetJournal.GetPetInfoByPetID, guid)
  if not found then return nil end
  custom, kind = Client.readString(custom), Client.readString(kind)
  if custom and custom ~= "" then return custom end
  if kind and kind ~= "" then return kind end
  return nil
end

-- The game's own low-health warning (the red screen edge), for where health values are hidden.
function Client.lowHealthWarning()
  local frame = _G.LowHealthFrame
  if type(frame) ~= "table" or type(frame.IsShown) ~= "function" then return false end
  local ok, shown = pcall(frame.IsShown, frame)
  return ok and Client.readBool(shown) == true
end

-- Whether a full-screen panel (the maximized world map) is open. The game shows its low-health
-- warning in combat while one is, at any health.
function Client.fullscreenPanel()
  local get = rawget(_G, "GetUIPanel")
  if type(get) ~= "function" then return false end
  local ok, panel = pcall(get, "fullscreen")
  return ok and not Client.isSecret(panel) and panel ~= nil
end

-- Whether a UNIT_AURA may have added or removed an aura, from its update info (the event's second
-- argument where the client gives one). Only info that plainly says neither happened (a duration or
-- stack count refreshed) reads as false; no info, hidden info or a full update reads as true.
function Client.auraListChanged(info)
  if Client.isSecret(info) or type(info) ~= "table" then return true end
  local full, added, removed = rawget(info, "isFullUpdate"), rawget(info, "addedAuras"), rawget(info, "removedAuraInstanceIDs")
  if Client.isSecret(full) or Client.isSecret(added) or Client.isSecret(removed) then return true end
  return full == true or added ~= nil or removed ~= nil
end

-- The readable, non-empty name fn(...) gives first, or nil (also when fn is no function or throws).
local function named(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, name = pcall(fn, ...)
  name = ok and Client.readString(name) or nil
  if name and name ~= "" then return name end
  return nil
end

-- The client's own name for a spell id, or nil.
function Client.spellName(id)
  if type(id) ~= "number" then return nil end
  if Client.has("C_Spell.GetSpellName") then
    local name = named(C_Spell.GetSpellName, id)
    if name then return name end
  end
  if Client.has("C_Spell.GetSpellInfo") then
    local ok, info = pcall(C_Spell.GetSpellInfo, id)
    local name = ok and not Client.isSecret(info) and type(info) == "table" and Client.readString(info.name)
    if name and name ~= "" then return name end
  end
  if GetSpellInfo then return named(GetSpellInfo, id) end
end

-- Whether the player knows a spell: true or false, or nil where the client has no way to say (or
-- hides the answer). IsPlayerSpell where the client has it, else C_SpellBook.IsSpellKnown (Retail
-- 11+), else the old IsSpellKnown.
local KNOWS = { "IsPlayerSpell", "C_SpellBook.IsSpellKnown", "IsSpellKnown" }

function Client.knowsSpell(id)
  if type(id) ~= "number" then return nil end
  for _, path in ipairs(KNOWS) do
    local fn = resolve(path)
    if type(fn) == "function" then
      local ok, known = pcall(fn, id)
      if ok then
        known = Client.readBool(known)
        if known ~= nil then return known end
      end
    end
  end
  return nil
end

-- The uiMapID numbering each client uses: the Classic clients on the 1.13 engine number the old
-- world from 1411 (Durotar), Retail and Mists Classic from 1. The Forever client redrew its maps,
-- and their numbers are not known here, so it reads none.
local MAP_NUMBERING = { retail = "modern", cata = "modern", mop = "modern", era = "classic", tbc = "classic", wrath = "classic" }

-- The client's own (localized) name for a map given as { modern = uiMapID, classic = uiMapID }, or
-- nil where this client has no such map or cannot say.
function Client.mapName(ids)
  if type(ids) ~= "table" or not Client.has("C_Map.GetMapInfo") then return nil end
  local id = ids[MAP_NUMBERING[Client.flavor] or "none"]
  if type(id) ~= "number" then return nil end
  local ok, info = pcall(C_Map.GetMapInfo, id)
  if not ok or Client.isSecret(info) or type(info) ~= "table" then return nil end
  local name = Client.readString(info.name)
  if name and name ~= "" then return name end
  return nil
end

-- A spell on the cursor: by its id (C_Spell on Retail, GetSpellInfo on Classic), else by its slot
-- (C_SpellBook on Retail 11+, GetSpellBookItemName on Classic).
local function cursorSpellName(slot, book, spellId)
  local name = Client.spellName(tonumber(spellId))
  if name then return name end
  slot = tonumber(slot)
  if not slot then return nil end
  if Client.has("C_SpellBook.GetSpellBookItemName") then
    local banks = type(Enum) == "table" and type(Enum.SpellBookSpellBank) == "table" and Enum.SpellBookSpellBank or nil
    local bank = (book == "pet" or book == 1) and (banks and banks.Pet or 1) or (banks and banks.Player or 0)
    name = named(C_SpellBook.GetSpellBookItemName, slot, bank)
    if name then return name end
  end
  return named(_G.GetSpellBookItemName, slot, book)
end

-- An item on the cursor: by its link, else C_Item.GetItemNameByID, else GetItemInfo.
local function cursorItemName(itemId, link)
  local name = type(link) == "string" and link:match("%[(.-)%]") or nil
  if name and name ~= "" then return name end
  if Client.has("C_Item.GetItemNameByID") then
    name = named(C_Item.GetItemNameByID, itemId)
    if name then return name end
  end
  return named(_G.GetItemInfo, itemId)
end

-- The name of the spell or item on the cursor (dragged from the spellbook or the bags), or nil.
-- GetCursorInfo gives "spell", slot, book, spellID (the id on Retail and the Classic clients
-- since 1.13; the slot elsewhere) or "item", itemID, link.
function Client.cursorSpellOrItem()
  if type(GetCursorInfo) ~= "function" then return nil end
  local ok, kind, first, second, third = pcall(GetCursorInfo)
  if not ok then return nil end
  kind = Client.readString(kind)
  first, second, third = Client.readable(first), Client.readable(second), Client.readable(third)
  if kind == "spell" then return cursorSpellName(first, second, third) end
  if kind == "item" then return cursorItemName(first, second) end
  return nil
end

-- Links in chat that call back into the addon. A click on a link runs the game's SetItemRef, which
-- an addon may follow with hooksecurefunc (a safe post-hook: nothing of the game's is replaced).
-- The link type is "garrmission", which Retail's SetItemRef takes and quietly ignores for an id
-- that is not a number; the Classic clients have no such branch and would hand it to the item
-- tooltip, so there the caller writes its notice without a link.
local LINK_PREFIX = "garrmission:mummer:"
local linkHandlers

-- Whether this client can carry a clickable addon link in chat.
function Client.addonLinks()
  return (Client.flavor == "retail" or Client.flavor == "forever")
    and type(_G.hooksecurefunc) == "function" and type(_G.SetItemRef) == "function"
end

-- The chat text of a link that calls the handler for payload when clicked, drawn as [label]; nil
-- where the client cannot carry one.
function Client.addonLink(payload, label)
  if not Client.addonLinks() then return nil end
  return "|cff71d5ff|H" .. LINK_PREFIX .. tostring(payload) .. "|h[" .. tostring(label) .. "]|h|r"
end

-- Call fn(rest, button) when a link made by addonLink is clicked whose payload is name, or name
-- followed by ":" and more (rest is what follows the ":", nil when nothing does); button is the
-- mouse button ("LeftButton"). False where links are not carried.
function Client.onAddonLink(name, fn)
  if not Client.addonLinks() then return false end
  if not linkHandlers then
    linkHandlers = {}
    hooksecurefunc("SetItemRef", ns.Guard.wrap(function(link, _, button)
      link = Client.readString(link)
      if not link then return end
      if link:sub(1, #LINK_PREFIX) ~= LINK_PREFIX then return end
      local payload = link:sub(#LINK_PREFIX + 1)
      local head, rest = payload:match("^([^:]*):(.*)$")
      local handler = linkHandlers[head or payload]
      if handler then handler(rest, Client.readString(button)) end
    end, "Client.link"))
  end
  linkHandlers[tostring(name)] = ns.Guard.wrap(fn, "Client.link:" .. tostring(name))
  return true
end

-- A field of an addon's TOC ("Version"), or nil. C_AddOns.GetAddOnMetadata where the client has it
-- (Retail removed the old global), else the old global GetAddOnMetadata.
function Client.addonMetadata(addon, field)
  local value
  if Client.has("C_AddOns.GetAddOnMetadata") then
    local ok, v = pcall(C_AddOns.GetAddOnMetadata, addon, field)
    if ok then value = Client.readString(v) end
  end
  if (value == nil or value == "") and type(GetAddOnMetadata) == "function" then
    local ok, v = pcall(GetAddOnMetadata, addon, field)
    if ok then value = Client.readString(v) end
  end
  if value == "" then return nil end
  return value
end

-- The addon's version for the player: the TOC's Version as the packager wrote it, or "dev" in a copy
-- straight from the repository (the @project-version@ keyword unreplaced) or where it cannot be read.
function Client.addonVersion()
  local version = Client.addonMetadata("Mummer", "Version")
  if not version or version:find("^@.*@$") then return "dev" end
  return version
end

-- The key bound to a binding command ("MUMMER_SPEAK") as the game writes it for the player, or nil.
function Client.bindingText(command)
  if type(GetBindingKey) ~= "function" then return nil end
  local ok, key = pcall(GetBindingKey, command)
  key = ok and Client.readString(key) or nil
  if not key or key == "" then return nil end
  if type(GetBindingText) == "function" then
    local ok2, text = pcall(GetBindingText, key)
    text = ok2 and Client.readString(text) or nil
    if text and text ~= "" then return text end
  end
  return key
end

ns.Client = Client
