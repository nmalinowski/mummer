local _, ns = ...

-- Favors, after Manners by Sacha (MIT license, github.com/fpsacha/Manners): who buffed you,
-- resurrected you or cured you, and whether you gave a buff back. A favor is owed when somebody
-- else's buff lands on you and you know a buff to give them (Data/Courtesy.lua); the buff back
-- card (UI/BuffBack.lua) offers it, and a cast of that buff on them marks it returned. Owed
-- favors are forgotten as owed after OWED_SECONDS; the ledger keeps the newest MAX_FAVOURS.
-- A polite ask whispers one line to a friendly player whose class gives a buff you lack.
-- Each favor: { id, owner, kind = "buff"/"rez"/"cure", name, target, buff, at, state =
-- "owed"/"returned"/"letgo"/"thanked" }. Lua 5.1 only.
local Favours = {}
local Client = ns.Client
local L = ns.L

Favours.OWED_SECONDS = 3600       -- an owed favor older than this is no longer offered
local REZ_SECONDS = 120           -- coming back to life this soon after an offer: that player raised you
local CAST_SECONDS = 5            -- a cast this soon after a press of the card is the return

local function settings() return ns.Store.settings() end
-- The card and the ledger are on, unless switched off or Manners does the buffing back.
function Favours.enabled()
  return ns.Store.ready() and settings().buffBack ~= false and not (ns.Manners and ns.Manners.handlesBuffBack())
end

----------------------------------------------------------------------------------------------------
-- What you can give
----------------------------------------------------------------------------------------------------

local function myClass()
  local _, class = UnitClass("player")
  return Client.readString(class)
end

-- Whether the unit lives by mana. A druid does, even in cat or bear form, where the bar shows
-- energy or rage.
local function hasMana(unit)
  if not (unit and UnitExists(unit) and UnitPowerType) then return true end
  local _, class = UnitClass(unit)
  if Client.readString(class) == "DRUID" then return true end
  local ok, power = pcall(UnitPowerType, unit)
  return not ok or Client.readable(power) == nil or Client.readable(power) == 0
end

local MAX_AURAS = 255

-- Helpful aura name at index i: string when readable, false when hidden, nil past the last aura.
local function auraNameAt(modern, unit, i)
  if modern then
    local data = C_UnitAuras.GetAuraDataByIndex(unit, i, "HELPFUL")
    if Client.isSecret(data) then return false end
    if type(data) ~= "table" then return nil end
    return Client.readString(data.name) or false
  end
  local auraName = UnitAura(unit, i, "HELPFUL")
  if Client.isSecret(auraName) then return false end
  if not auraName then return nil end
  return Client.readString(auraName) or false
end

-- Whether the unit wears an aura of that name. Unknown (no unit, hidden auras) reads as no.
function Favours.wears(unit, spellName)
  if not (unit and spellName and UnitExists(unit)) then return false end
  local modern = Client.has("C_UnitAuras.GetAuraDataByIndex")
  if not modern and type(UnitAura) ~= "function" then return false end
  for i = 1, MAX_AURAS do
    local ok, name = pcall(auraNameAt, modern, unit, i)
    if not ok or name == nil then return false end
    if name == spellName then return true end
  end
  return false
end

-- A blessing a paladin knows for a class: the one picked for it on the Favors page, else Might
-- or Wisdom as the class lives by weapons or by mana.
function Favours.blessingFor(class)
  local data = ns.Data.Blessings
  local picked = settings().blessings[class]
  if picked and Client.knowsSpell(picked) then return picked end
  local default = data.wisdom[class] and data.WISDOM or data.MIGHT
  if Client.knowsSpell(default) then return default end
  return nil
end

-- Pick the blessing a class is offered first (nil: back to the default).
function Favours.pickBlessing(class, spellId) ns.Store.setBlessing(class, spellId) end

local function unitClass(unit)
  if not (unit and UnitExists(unit)) then return nil end
  local _, class = UnitClass(unit)
  return Client.readString(class)
end

local function giftOf(id, unit, buff)
  if buff and buff.clients and not buff.clients[Client.flavor] then return nil end
  local spell = Client.knowsSpell(id) and Client.spellName(id)
  if not spell or (buff and buff.manaOnly and not hasMana(unit)) or Favours.wears(unit, spell) then return nil end
  return { id = id, spell = spell, selfCast = buff ~= nil and buff.selfCast == true }
end

-- The buff to give somebody: { id, spell, selfCast }, or nil when you know none they would want.
-- unit, when known, rules out a buff they already wear or one that needs a mana bar they lack; a
-- paladin gives a class its own blessing first.
function Favours.giftFor(unit)
  local class = myClass()
  local theirs = class == "PALADIN" and unitClass(unit)
  local blessing = theirs and Favours.blessingFor(theirs)
  local gift = blessing and giftOf(blessing, unit, nil)
  if gift then return gift end
  for _, buff in ipairs(ns.Data.Courtesy[class or ""] or {}) do
    gift = giftOf(buff.id, unit, buff)
    if gift then return gift end
  end
  return nil
end

----------------------------------------------------------------------------------------------------
-- The ledger
----------------------------------------------------------------------------------------------------

local function record(kind, who, buff, state)
  return ns.Store.addFavour({ owner = ns.Comm.me(), kind = kind, name = who.name, target = who.target,
    buff = buff, at = time(), state = state })
end

-- This character's favors, newest first.
function Favours.ledger()
  local out, me, all = {}, ns.Comm.me(), ns.Store.favours()
  for i = #all, 1, -1 do
    local favour = all[i]
    if favour.owner == me then out[#out + 1] = favour end
  end
  return out
end

-- The favors still owed and still offered, newest first.
function Favours.owed()
  local out, now = {}, time()
  for _, favour in ipairs(Favours.ledger()) do
    if favour.state == "owed" and now - favour.at <= Favours.OWED_SECONDS then out[#out + 1] = favour end
  end
  return out
end

function Favours.letGo(id) ns.Store.updateFavour(id, { state = "letgo" }) end

-- Forget this character's ledger.
function Favours.clear()
  ns.Store.forgetFavoursOf(ns.Comm.me())
end

local function namedFrom(info)
  if type(info) ~= "table" or type(info.name) ~= "string" or info.name == "" then return nil end
  return { name = ns.Comm.fullName(info.name), target = info.target or info.name }
end

-- Somebody else's buff landed on you: info = { name, target, unit, buff }. An earlier favor of
-- theirs still owed is folded into this one, so a person is owed once.
function Favours.gift(info)
  local who = Favours.enabled() and namedFrom(info)
  if not who or who.name == ns.Comm.me() then return nil end
  for _, favour in ipairs(Favours.owed()) do
    if favour.name == who.name then ns.Store.updateFavour(favour.id, { state = "thanked" }) end
  end
  local state = Favours.giftFor(info.unit) and "owed" or "thanked"
  return record("buff", who, info.buff, state)
end

----------------------------------------------------------------------------------------------------
-- Returning a favor
----------------------------------------------------------------------------------------------------

local pressed   -- { favor id, spell, at } after a press of the card, until the cast is seen

-- The card was pressed for this favor and this buff.
function Favours.pressed(favour, gift)
  pressed = { id = favour.id, spell = gift.spell, at = GetTime() }
end

local function castSeen(spellId)
  if not pressed or GetTime() - pressed.at > CAST_SECONDS then pressed = nil return end
  local name = spellId and Client.spellName(spellId)
  if name ~= pressed.spell then return end
  ns.Store.updateFavour(pressed.id, { state = "returned", gave = pressed.spell })
  local favour = ns.Store.favour(pressed.id)
  pressed = nil
  if favour then ns.Bus.emit("favour.returned", favour.name, favour.gave) end
end

-- The macro a press runs: target them, cast, and give your own target back (or clear it when you
-- had none). A shout is cast as it is. [help] keeps a /target that found nobody from casting on
-- you or on an enemy.
function Favours.macro(favour, gift, hadTarget)
  if gift.selfCast then return "/cast " .. gift.spell end
  return table.concat({ "/targetexact " .. favour.target, "/cast [help] " .. gift.spell,
    hadTarget and "/targetlasttarget" or "/cleartarget" }, "\n")
end

----------------------------------------------------------------------------------------------------
-- Resurrections and cures
----------------------------------------------------------------------------------------------------

local rezOffer   -- { name, at } from the latest offer to raise you

local function alive()
  local ghost = UnitIsGhost and Client.readable(UnitIsGhost("player"))
  return not ghost and not Client.readable(UnitIsDead("player"))
end

local function raised()
  local offer = rezOffer
  rezOffer = nil
  if not (offer and GetTime() - offer.at <= REZ_SECONDS and alive()) then return end
  local who = namedFrom({ name = offer.name })
  if not who then return end
  if Favours.enabled() then record("rez", who, nil, "thanked") end
  ns.Bus.emit("favour.raised", offer.name)
end

-- Another player took a curse, poison, disease or magic off you. The "Someone cures me" moment
-- hears it in the combat log (Moments/Social.lua), only while it is switched on, so the log is not
-- read for every event of a raid otherwise.
local function cured(name, spell)
  local who = namedFrom({ name = name })
  if who and Favours.enabled() then record("cure", who, spell, "thanked") end
end

----------------------------------------------------------------------------------------------------
-- Asking politely
----------------------------------------------------------------------------------------------------

local function wearsMine(spell) return Favours.wears("player", spell) end

-- The buff a friendly player's class could give you that you lack: its name, or nil.
function Favours.wanted(unit)
  local _, class = UnitClass(unit)
  for _, buff in ipairs(ns.Data.Courtesy[Client.readString(class) or ""] or {}) do
    if not buff.selfCast
        and not (buff.clients and not buff.clients[Client.flavor])
        and not (buff.manaOnly and not hasMana("player")) then
      local spell = Client.spellName(buff.id)
      if spell and not wearsMine(spell) then return spell end
    end
  end
  return nil
end

local function askable(unit)
  return UnitExists(unit) and Client.readBool(UnitIsPlayer(unit)) == true
    and Client.readBool(UnitIsFriend("player", unit)) == true
    and Client.readBool(UnitIsUnit(unit, "player")) == false
end

-- Whisper your target one polite line asking for a buff their class gives and you lack. Returns
-- true and what was asked, or nil and a message.
function Favours.ask(unit)
  unit = unit or "target"
  if not askable(unit) then return nil, L.FAVOUR_ASK_NOBODY end
  local spell = Favours.wanted(unit)
  if not spell then return nil, L.FAVOUR_ASK_NOTHING end
  local name, realm = UnitName(unit)
  name, realm = Client.readString(name), Client.readString(realm)
  if not name then return nil, L.FAVOUR_ASK_NOBODY end
  local to = realm and realm ~= "" and (name .. "-" .. realm) or name
  local line = L("FAVOUR_ASK_LINE", spell)
  local send = Client.has("C_ChatInfo.SendChatMessage") and C_ChatInfo.SendChatMessage or SendChatMessage
  if not send or Client.chatLocked() then return nil, L.FAVOUR_ASK_FAILED end
  local blocks = ns.Debug.blocks()
  local ok, result = pcall(ns.Debug.run, "SendChatMessage WHISPER", send, line, "WHISPER", nil, to)
  if not ok or result == false or ns.Debug.blocks() ~= blocks then return nil, L.FAVOUR_ASK_FAILED end
  ns.Bus.emit("favour.asked", to)
  return true, L("FAVOUR_ASKED", name, spell)
end

----------------------------------------------------------------------------------------------------
-- Listening
----------------------------------------------------------------------------------------------------

ns.Bus.on("favour.gift", function(info) Favours.gift(info) end)
Client.listen("RESURRECT_REQUEST", function(inviter)
  local name = Client.readString(inviter)
  if name then rezOffer = { name = name, at = GetTime() } end
end)
Client.listen("PLAYER_ALIVE", raised)
Client.listen("PLAYER_UNGHOST", raised)
-- Modern clients send (unit, castGUID, spellID); older ones (unit, spell, rank, lineID, spellID).
Client.listenUnit("UNIT_SPELLCAST_SUCCEEDED", "player", function(unit, _, spellId, _, olderSpellId)
  if Client.readString(unit) == "player"
    then castSeen(Client.readNumber(spellId) or Client.readNumber(olderSpellId)) end
end)
ns.Bus.on("favour.cured", cured)

-- The "Ask my target for a buff" key binding.
Mummer_Ask = ns.Guard.wrap(function()
  local _, message = Favours.ask("target")
  if message then print(message) end
end, "Mummer_Ask")

ns.Favours = Favours
