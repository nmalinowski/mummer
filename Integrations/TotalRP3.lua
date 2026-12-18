local _, ns = ...

-- RP data provider backed by Total RP 3 and the public API it publishes as the TRP3_API global.
-- Total RP 3 is optional and Apache-2.0: only its globals are read here, nothing is copied.
-- Lua 5.1 only.
--
-- What is read (confirmed against the Total RP 3 3.5.x source):
--   TRP3_API.profile.getPlayerCurrentProfile()  { profileName, player = { characteristics, character, misc, about } }
--   TRP3_API.profile.getProfiles()              { [profileID] = profile } for every profile on the account
--   characteristics: FN/LN first/last name, TI title before the name, FT full title, RA race, CL class,
--                    MI misc info entries ({ ID, NA, VA }; the pronouns entry has ID 7)
--   character.RP        roleplay status: 1 in character, 2 out of character (AddOn_TotalRP3 enum)
--   TRP3_API.register.getUnitID(unit)           "Name-Realm" for a character unit
--   TRP3_API.register.getUnitIDCurrentProfile(unitID)  that character's profile (asserts when unknown)
-- Total RP 3 also speaks MSP through LibMSP, so other players it has no register profile for yet (someone
-- still on MyRolePlay, say) are read from msp.char with the same field codes MyRolePlay uses.
-- Everything is read with rawget and calls are pcall'd: these tables belong to another addon, some of its
-- accessors assert on an unknown character, and any unexpected shape reads as no data. When Total RP 3 is
-- present it is the provider Mummer follows (see Integrations/MyRolePlay.lua, which steps aside for it).
local TRP3 = {}

local ADDON = "totalRP3"
local POLL_SECONDS = 1

-- Private accessors: the only code that knows Total RP 3's shapes -----------------------------------

local function api()
  local value = rawget(_G, "TRP3_API")
  if type(value) == "table" then return value end
end

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, value = pcall(fn, ...)
  if ok then return value end
end

local function profileApi()
  local root = api()
  local profile = root and rawget(root, "profile")
  if type(profile) == "table" then return profile end
end

local function registerApi()
  local root = api()
  local register = root and rawget(root, "register")
  if type(register) == "table" then return register end
end

local function currentProfile()
  local profile = profileApi()
  local value = call(profile and rawget(profile, "getPlayerCurrentProfile"))
  if type(value) == "table" then return value end
end

-- One of the current profile's own tables (characteristics, character, misc, about), or nil.
local function ownSub(name)
  local profile = currentProfile()
  local player = profile and rawget(profile, "player")
  local sub = type(player) == "table" and rawget(player, name)
  if type(sub) == "table" then return sub end
end

local function fieldOf(fields, code)
  local v = rawget(fields, code)
  if type(v) == "string" then return v end
end

-- Text clean-up ------------------------------------------------------------------------------------

-- Other players write these fields, so they are cut before any work is done on them.
local MAX_FIELD = 300

-- Colour codes and the other | escapes never reach chat: links keep their text, textures go.
-- One linear pass (Schema.stripEscapes); every pipe left over is dropped.
local function clean(text)
  if type(text) ~= "string" then return nil end
  text = ns.Schema.stripEscapes(ns.Schema.cut(text, MAX_FIELD), "drop")
  text = ns.Schema.trim(text)
  if text == "" then return nil end
  return text
end

-- TI title before the name, then FN and LN: the name Total RP 3 itself shows. No first name, no RP name.
local function composeName(characteristics)
  local first = clean(fieldOf(characteristics, "FN"))
  if not first then return nil end
  local title, last = clean(fieldOf(characteristics, "TI")), clean(fieldOf(characteristics, "LN"))
  return (title and (title .. " ") or "") .. first .. (last and (" " .. last) or "")
end

-- The pronouns misc info entry (ID 7 in Total RP 3's MiscInfoType), by its type or its ID.
local function pronounsOf(characteristics)
  local misc = rawget(characteristics, "MI")
  if type(misc) ~= "table" then return nil end
  local root = api()
  local types = root and rawget(root, "MiscInfoType")
  local wanted = (type(types) == "table" and rawget(types, "Pronouns")) or 7
  local fromData = root and rawget(root, "GetMiscInfoTypeFromData")
  for _, entry in ipairs(misc) do
    if type(entry) == "table" then
      local kind = call(fromData, entry)
      if kind == nil then kind = rawget(entry, "ID") end
      if kind == wanted then return clean(fieldOf(entry, "VA")) end
    end
  end
end

local function statusOf()
  local character = ownSub("character")
  local rp = character and ns.Client.readNumber(rawget(character, "RP"))
  if rp == nil then return nil end
  local inChar, outChar = 1, 2   -- AddOn_TotalRP3.Enums.ROLEPLAY_STATUS, where the addon publishes it
  local addons = rawget(_G, "AddOn_TotalRP3")
  local enums = type(addons) == "table" and rawget(addons, "Enums")
  local roles = type(enums) == "table" and rawget(enums, "ROLEPLAY_STATUS")
  if type(roles) == "table" then
    inChar = rawget(roles, "IN_CHARACTER") or inChar
    outChar = rawget(roles, "OUT_OF_CHARACTER") or outChar
  end
  if rp == outChar then return "ooc" end
  if rp == inChar then return "ic" end
end

-- The MSP fallback for other players, as in Integrations/MyRolePlay.lua: msp.char is read with rawget
-- (a plain index would create an entry in another addon's table).
local function mspOtherFields(unit)
  local msp = rawget(_G, "msp")
  if type(msp) ~= "table" then return nil end
  local chars = rawget(msp, "char")
  if type(chars) ~= "table" then return nil end
  local name, realm = UnitName(unit)
  name, realm = ns.Client.readString(name), ns.Client.readString(realm)   -- a hidden name is no name
  if not name or name == "" then return nil end
  if not realm or realm == "" then
    realm = GetNormalizedRealmName and ns.Client.readString(GetNormalizedRealmName()) or nil
  end
  -- MSP keys are "Name-Realm" with spaces, dots and hyphens removed from the realm.
  if type(realm) == "string" then realm = realm:gsub("[%s%.%-]", "") end
  local char = realm and rawget(chars, name .. "-" .. realm) or rawget(chars, name)
  if type(char) ~= "table" then return nil end
  local fields = rawget(char, "field")
  if type(fields) == "table" then return fields end
end

local function selectedProfile()
  local profile = currentProfile()
  local name = profile and rawget(profile, "profileName")
  if type(name) == "string" and name ~= "" then return name end
end

local function profileNames()
  local profile = profileApi()
  local all = call(profile and rawget(profile, "getProfiles"))
  local names = {}
  if type(all) == "table" then
    for _, entry in pairs(all) do
      local name = type(entry) == "table" and rawget(entry, "profileName")
      if type(name) == "string" and name ~= "" then names[#names + 1] = name end
    end
  end
  table.sort(names)
  return names
end

local function available()
  return currentProfile() ~= nil and ownSub("characteristics") ~= nil
end

-- The register profile of another character, or nil. The register's getters assert on an unknown
-- character, so they are asked only about a character the register says it knows and has a profile for.
local function registerProfile(unit)
  local register = registerApi()
  if not register then return nil end
  local unitID = call(rawget(register, "getUnitID"), unit)
  if type(unitID) ~= "string" or unitID == "" then return nil end
  if call(rawget(register, "isUnitIDKnown"), unitID) ~= true then return nil end
  if call(rawget(register, "hasProfile"), unitID) ~= true then return nil end
  local profile = call(rawget(register, "getUnitIDCurrentProfile"), unitID)
  if type(profile) == "table" then return profile end
end

-- The provider -----------------------------------------------------------------------------------

local provider = {}

function provider.myName()
  local own = ownSub("characteristics")
  return own and composeName(own) or nil
end

function provider.myTitle()
  local own = ownSub("characteristics")
  return own and clean(fieldOf(own, "FT")) or nil
end

-- The current user, Total RP 3's own Player object for this character, or nil. AddOn_TotalRP3.Player
-- is a middleclass class: its static functions, GetCurrentUser among them, live in the class's hidden
-- method table and are reached only through its metatable, so a rawget finds nothing there. The
-- lookup is a plain index instead, pcall'd like every other call into Total RP 3.
local function currentUser()
  local addons = rawget(_G, "AddOn_TotalRP3")
  local Player = type(addons) == "table" and rawget(addons, "Player")
  if type(Player) ~= "table" then return nil end
  local ok, getUser = pcall(function() return Player.GetCurrentUser end)
  local user = ok and call(getUser) or nil
  if type(user) == "table" then return user end
end

-- Setting in/out of character in Mummer sets it in Total RP 3 itself, through the current user's own
-- setter so Total RP 3 shows the change and sends it to others.
function provider.setIC(ic)
  local user = currentUser()
  if not user then return end
  local ok, setter = pcall(function() return user.SetRoleplayStatus end)
  if not ok or type(setter) ~= "function" then return end
  local addons = rawget(_G, "AddOn_TotalRP3")
  local enums = rawget(addons, "Enums")
  local roles = type(enums) == "table" and rawget(enums, "ROLEPLAY_STATUS")
  local value = ic and (roles and rawget(roles, "IN_CHARACTER") or 1) or (roles and rawget(roles, "OUT_OF_CHARACTER") or 2)
  pcall(setter, user, value)
end

-- A scene's Currently text goes to the profile's Currently field (character CU), through the
-- current user's own setter so Total RP 3 sends the change to others.
function provider.setCurrently(text)
  local user = currentUser()
  if not user then return false end
  local ok, setter = pcall(function() return user.SetCurrentlyText end)
  if not ok or type(setter) ~= "function" then return false end
  return pcall(setter, user, text) and true or false
end

-- The profile's personality traits: Total RP 3 keeps them under characteristics.PS, each with a
-- built-in pair's ID or its own LT and RT names, and V2, the left trait's points out of 20.
function provider.myTraits()
  local own = ownSub("characteristics")
  local list = own and rawget(own, "PS")
  if type(list) ~= "table" then return nil end
  local traits = {}
  for i = 1, math.min(#list, 40) do
    local t = list[i]
    if type(t) == "table" then
      local points = tonumber(rawget(t, "V2")) or 10
      traits[#traits + 1] = { id = tonumber(rawget(t, "ID")), left = rawget(t, "LT"), right = rawget(t, "RT"), value = points / 20 }
    end
  end
  return traits
end

function provider.myStatus() return statusOf() end
function provider.myProfile() return selectedProfile() end

function provider.about(unit)
  if type(unit) ~= "string" or not UnitIsPlayer or ns.Client.readBool(UnitIsPlayer(unit)) ~= true then return nil end
  local mine = false
  if UnitIsUnit then mine = ns.Client.readBool(UnitIsUnit(unit, "player")) end
  if mine == nil then return nil end   -- hidden: whose profile it is is unknown
  local characteristics
  if mine then
    characteristics = ownSub("characteristics")
  else
    local profile = registerProfile(unit)
    characteristics = profile and rawget(profile, "characteristics")
    if type(characteristics) ~= "table" then characteristics = nil end
  end
  if characteristics then
    local about = {
      name = composeName(characteristics), race = clean(fieldOf(characteristics, "RA")),
      class = clean(fieldOf(characteristics, "CL")), pronouns = pronounsOf(characteristics),
    }
    if about.name or about.race or about.class or about.pronouns then return about end
  end
  if mine then return nil end
  local fields = mspOtherFields(unit)   -- no register profile (yet): the MSP fields they broadcast
  if not fields then return nil end
  local about = {
    name = clean(fieldOf(fields, "NA")), race = clean(fieldOf(fields, "RA")),
    class = clean(fieldOf(fields, "RC")), pronouns = clean(fieldOf(fields, "PN")),
  }
  if not (about.name or about.race or about.class or about.pronouns) then return nil end
  return about
end

function provider.profiles() return profileNames() end

TRP3.profiles = profileNames

-- Whether Total RP 3's data is there to read (the addon is loaded and has chosen a profile).
TRP3.present = function() return available() end

-- Following the selected profile and status ------------------------------------------------------
-- This mirrors Integrations/MyRolePlay.lua: the same pause, notice and chat link, in Total RP 3's
-- names. Profiles are followed by profile name, as MyRolePlay names are followed, so renaming a
-- Total RP 3 profile breaks its link until it is linked again with /mum link.

local function anyLink()
  for _, voice in ipairs(ns.Store.voices()) do
    if #voice.rpProfiles > 0 then return true end
  end
  return false
end

local ready, started, ticker
local lastStatus, lastProfile
local warned = {}

-- A profile name as it travels in a chat link: every byte but a letter or digit as %XX, so no
-- "|", ":" or "]" in the name can break the link.
local function encodeName(name)
  return (name:gsub("[^%w]", function(c) return string.format("%%%02X", c:byte()) end))
end
local function decodeName(text)
  return (text:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function profileChanged(name)
  local key = ns.Store.voiceForProfile(name)
  if key then
    local active = ns.Store.voice()
    if not active or active.key ~= key then ns.Store.useVoice(key) end
    ns.Moments.setPaused(false)
    return
  end
  ns.Moments.setPaused(true)
  if not warned[name] then
    warned[name] = true
    local link = ns.Client.addonLink("link:" .. encodeName(name), ns.L.MRP_LINK_LABEL)
    if link then print(ns.L("TRP3_UNLINKED_CLICK", name, link)) else print(ns.L("TRP3_UNLINKED", name)) end
  end
  ns.Bus.emit("persona.unlinked", name)
end

-- Every second: two reads and two comparisons, no allocation unless something changed. The ticker
-- starts as soon as Mummer's saved data is ready and keeps trying until Total RP 3 has a profile to
-- read: Total RP 3 chooses its profile during the login sequence, which may run after Mummer's own
-- PLAYER_LOGIN handler, so one attempt at login is not always enough.
-- Needs our saved data (ready) and Total RP 3's profile; tried again at each event that may supply either.
local function trySetup()
  if started or not ready or not available() then return end
  started = true
  ns.Persona.setProvider(provider)
  lastStatus, lastProfile = statusOf(), selectedProfile()
  -- A linked profile selects its voice. An unlinked one is treated like a switch to an unlinked
  -- profile, but only once the player has linked something: a player who never has is not paused.
  if lastProfile and (ns.Store.voiceForProfile(lastProfile) or anyLink()) then profileChanged(lastProfile) end
end

local function poll()
  if not started then trySetup() return end
  local status = statusOf()
  if status ~= lastStatus then
    lastStatus = status
    ns.Persona.providerStatusChanged()
  end
  local profile = selectedProfile()
  if profile and profile ~= lastProfile then
    lastProfile = profile
    profileChanged(profile)
    ns.Bus.emit("persona.profileChanged", profile)
  end
end

local function ensureTicker()
  if not ticker then ticker = ns.Client.every(POLL_SECONDS, poll) end
end

-- A left click on the notice's link links the profile it named (if the roleplay addon in use still
-- has it) to the active voice; moments speak again if that profile is the one chosen now. This
-- registration replaces the one in Integrations/MyRolePlay.lua (one handler per link name), so it
-- answers for whichever addon is followed, in precedence order: Total RP 3, then Kinship, then
-- MyRolePlay.
ns.Client.onAddonLink("link", function(encoded, button)
  if button ~= "LeftButton" then return end
  if type(encoded) ~= "string" or encoded == "" then
    if ns.Slash then ns.Slash.handle("link") end
    return
  end
  local name = decodeName(encoded)
  local trp3 = TRP3.present()
  local kinship = not trp3 and ns.Kinship and ns.Kinship.present() and true or false
  local names = trp3 and profileNames()
    or kinship and ns.Kinship.profiles()
    or (ns.MyRolePlay and ns.MyRolePlay.profiles()) or {}
  local exists = false
  for _, profile in ipairs(names) do if profile == name then exists = true break end end
  if not exists then
    print(ns.L(trp3 and "TRP3_LINK_GONE" or kinship and "KINSHIP_LINK_GONE" or "MRP_LINK_GONE", name))
    return
  end
  local voice = ns.Store.voice()
  ns.Store.linkProfile(voice.key, name)
  if ns.Persona.myProfile() == name then ns.Moments.setPaused(false) end
  print(ns.L("SLASH_LINK_DONE", name, voice.name))
end)

ns.Bus.on("addon.loaded", function()
  ready = true
  trySetup()
  ensureTicker()
end)
ns.Client.listen("PLAYER_LOGIN", trySetup)
ns.Client.listen("ADDON_LOADED", function(addon) if addon == ADDON then trySetup() end end)

ns.TotalRP3 = TRP3
