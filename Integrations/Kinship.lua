local _, ns = ...

-- RP data provider backed by Kinship RP and the API it publishes as the KinshipRP global. Kinship RP
-- is optional: only its global is read here, nothing is copied. Lua 5.1 only.
--
-- What is read (confirmed against the Kinship RP source):
--   KinshipRP:MyProfiles()  { active = name, list = { [name] = profile } } for this character
--   KinshipRP:Profile()     the active profile: rpName, prefix (title before the name), epithet
--                           (full title), race, class, pronouns, status ("ic", "lfrp" or "ooc")
--   KinshipRP:ProfileNames() every profile name
-- Other players are read from the MSP fields Kinship (like Total RP 3 and MyRolePlay) publishes
-- through LibMSP: NA name with the title before it in PX, NT title, RA race, RC class, PN pronouns.
-- Everything is read with rawget and its methods are pcall'd: these tables belong to another addon,
-- its database is not ready until it has logged in, and any unexpected shape reads as no data.
-- Precedence, as in Integrations/TotalRP3.lua: Total RP 3 when present (Kinship itself then follows
-- Total RP 3), else Kinship, else MyRolePlay (which steps aside for both).
local Kinship = {}

local ADDON = "KinshipRP"
local POLL_SECONDS = 1

-- Private accessors: the only code that knows Kinship's shapes ------------------------------------

local function api()
  local value = rawget(_G, "KinshipRP")
  if type(value) == "table" then return value end
end

-- A Kinship method, called with Kinship as its self, or nil when it is missing or throws.
local function call(name, ...)
  local root = api()
  local fn = root and rawget(root, name)
  if type(fn) ~= "function" then return nil end
  local ok, value = pcall(fn, root, ...)
  if ok then return value end
end

local function myProfiles()
  local value = call("MyProfiles")
  if type(value) == "table" and type(rawget(value, "list")) == "table" then return value end
end

local function ownProfile()
  local value = call("Profile")
  if type(value) == "table" then return value end
end

local function fieldOf(fields, code)
  local value = rawget(fields, code)
  if type(value) == "string" then return value end
end

-- Text clean-up ------------------------------------------------------------------------------------

-- Other players write these fields, so they are cut before any work is done on them.
local MAX_FIELD = 300

-- Color codes and the other | escapes never reach chat: links keep their text, textures go.
-- One linear pass (Schema.stripEscapes); every pipe left over is dropped.
local function clean(text)
  if type(text) ~= "string" then return nil end
  text = ns.Schema.stripEscapes(ns.Schema.cut(text, MAX_FIELD), "drop")
  text = ns.Schema.trim(text)
  if text == "" then return nil end
  return text
end

-- The prefix title before the roleplay name, as Kinship shows it. No roleplay name, no RP name.
local function composeName(prefix, name)
  if not name then return nil end
  return (prefix and (prefix .. " ") or "") .. name
end

local function ownName(own)
  return composeName(clean(fieldOf(own, "prefix")), clean(fieldOf(own, "rpName")))
end

-- What a profile tells about its character, or nil when it tells nothing.
local function aboutOrNil(about)
  if not (about.name or about.race or about.class or about.pronouns) then return nil end
  return about
end

local function statusOf()
  local own = ownProfile()
  local status = own and rawget(own, "status")
  if status == "ooc" then return "ooc" end
  if status == "ic" or status == "lfrp" then return "ic" end   -- looking for RP is in character too
end

-- The MSP fields of another player, as in Integrations/MyRolePlay.lua: msp.char is read with rawget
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
  local profiles = myProfiles()
  local name = profiles and rawget(profiles, "active")
  if type(name) == "string" and name ~= "" then return name end
end

local function profileNames()
  local value = call("ProfileNames")
  local names = {}
  if type(value) == "table" then
    for _, name in ipairs(value) do
      if type(name) == "string" and name ~= "" then names[#names + 1] = name end
    end
  end
  table.sort(names)
  return names
end

local function available()
  return myProfiles() ~= nil and ownProfile() ~= nil
end

-- The provider -----------------------------------------------------------------------------------

local provider = {}

function provider.myName()
  local own = ownProfile()
  if not own then return nil end
  return ownName(own)
end

function provider.myTitle()
  local own = ownProfile()
  return own and clean(fieldOf(own, "epithet")) or nil
end

-- Setting in/out of character in Mummer sets it in Kinship itself.
function provider.setIC(ic) call("SetStatus", ic and "ic" or "ooc") end

-- The profile's personality traits: Kinship keeps them on its profile as left and right names and a
-- value, the left trait's points out of TRAIT_POINTS. Without them, the MSP PS field it publishes.
local MAX_TRAITS = 40
local TRAIT_POINTS = 20
local TRAIT_POINTS_DEFAULT = 10   -- half of TRAIT_POINTS: an even balance between the two

function provider.myTraits()
  local profile = ownProfile()
  local list = profile and rawget(profile, "traits")
  if type(list) == "table" then
    local traits = {}
    for i = 1, math.min(#list, MAX_TRAITS) do
      local trait = list[i]
      if type(trait) == "table" then
        local points = tonumber(rawget(trait, "value")) or TRAIT_POINTS_DEFAULT
        traits[#traits + 1] = { left = rawget(trait, "left"), right = rawget(trait, "right"), value = points / TRAIT_POINTS }
      end
    end
    return traits
  end
  local msp = rawget(_G, "msp")
  local my = type(msp) == "table" and rawget(msp, "my")
  local text = type(my) == "table" and fieldOf(my, "PS")
  if text then return ns.Personality.parseMSP(text) end
  return nil
end

function provider.myStatus() return statusOf() end
function provider.myProfile() return selectedProfile() end

function provider.about(unit)
  if type(unit) ~= "string" or not UnitIsPlayer or ns.Client.readBool(UnitIsPlayer(unit)) ~= true then return nil end
  local mine = false
  if UnitIsUnit then mine = ns.Client.readBool(UnitIsUnit(unit, "player")) end
  if mine == nil then return nil end   -- hidden: whose profile it is is unknown
  if mine then
    local own = ownProfile()
    if not own then return nil end
    return aboutOrNil({
      name = ownName(own),
      race = clean(fieldOf(own, "race")), class = clean(fieldOf(own, "class")),
      pronouns = clean(fieldOf(own, "pronouns")),
    })
  end
  local fields = mspOtherFields(unit)
  if not fields then return nil end
  local name = clean(fieldOf(fields, "NA"))
  -- Kinship keeps the title before the name in PX, apart from NA: put it back where it is not there.
  local prefix = clean(fieldOf(fields, "PX"))
  if name and prefix and name:sub(1, #prefix + 1) ~= prefix .. " " then name = prefix .. " " .. name end
  return aboutOrNil({
    name = name, race = clean(fieldOf(fields, "RA")),
    class = clean(fieldOf(fields, "RC")), pronouns = clean(fieldOf(fields, "PN")),
  })
end

function provider.profiles() return profileNames() end

Kinship.profiles = profileNames

-- Whether Kinship's data is there to read (the addon is loaded and its profiles are ready).
Kinship.present = function() return available() end

-- Following the selected profile and status ------------------------------------------------------
-- This mirrors Integrations/TotalRP3.lua: the same pause, notice and chat link, in Kinship's names.
-- Profiles are followed by profile name, so renaming a Kinship profile breaks its link until it is
-- linked again with /mum link.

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
  return (name:gsub("[^%w]", function(char) return string.format("%%%02X", char:byte()) end))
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
    if link then print(ns.L("KINSHIP_UNLINKED_CLICK", name, link)) else print(ns.L("KINSHIP_UNLINKED", name)) end
  end
  ns.Bus.emit("persona.unlinked", name)
end

local function trySetup()
  if started or not ready or not available() then return end
  if ns.TotalRP3 and ns.TotalRP3.present() then return end   -- Total RP 3 is followed instead
  started = true
  ns.Persona.setProvider(provider)
  lastStatus, lastProfile = statusOf(), selectedProfile()
  -- A linked profile selects its voice. An unlinked one is treated like a switch to an unlinked
  -- profile, but only once the player has linked something: a player who never has is not paused.
  if lastProfile and (ns.Store.voiceForProfile(lastProfile) or anyLink()) then profileChanged(lastProfile) end
end

-- Every second: two reads and two comparisons, no allocation unless something changed. The ticker
-- starts as soon as Mummer's saved data is ready and keeps trying until Kinship has profiles to
-- read: Kinship loads its database during login, which may run after Mummer's own PLAYER_LOGIN
-- handler, so one attempt at login is not always enough. Total RP 3 appearing later stops this
-- poll, as it is then followed instead.
local function poll()
  if ns.TotalRP3 and ns.TotalRP3.present() then
    if ticker and type(ticker.Cancel) == "function" then pcall(ticker.Cancel, ticker); ticker = nil end
    return
  end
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

local function addonLoaded()
  if api() ~= nil then return true end
  local isLoaded = (rawget(_G, "C_AddOns") and C_AddOns.IsAddOnLoaded) or rawget(_G, "IsAddOnLoaded")
  if type(isLoaded) ~= "function" then return true end
  local ok, yes = pcall(isLoaded, ADDON)
  return ok and ns.Client.readable(yes) and true or false
end

local function ensureTicker()
  if not ticker and addonLoaded() and not (ns.TotalRP3 and ns.TotalRP3.present()) then
    ticker = ns.Client.every(POLL_SECONDS, poll)
  end
end

ns.Bus.on("addon.loaded", function()
  ready = true
  trySetup()
  ensureTicker()
end)
ns.Client.listen("PLAYER_LOGIN", function() trySetup(); ensureTicker() end)
ns.Client.listen("ADDON_LOADED", function(addon) if addon == ADDON then trySetup(); ensureTicker() end end)

ns.Kinship = Kinship
