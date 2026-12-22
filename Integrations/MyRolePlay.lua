local _, ns = ...

-- RP data provider backed by MyRolePlay and its bundled MSP library. MyRolePlay is optional and
-- GPL: only its globals are read here, nothing is copied. Lua 5.1 only.
--
-- What is read (confirmed against the MyRolePlay source):
--   mrpSaved.SelectedProfile  the selected profile name (string); mrpSaved.Profiles is keyed by name
--   msp.my[code]              the player's own fields; msp.char["Name-Realm"].field[code] other players'
--   NA name, NT title, RA race, RC class, PN pronouns, FC status ("1" out of character, "2" in character)
-- Everything is read with rawget: msp.char creates an entry on a plain index, and these tables belong
-- to another addon, so any unexpected shape reads as no data.
-- When Total RP 3 (Integrations/TotalRP3.lua) or Kinship (Integrations/Kinship.lua) is present it is
-- followed instead: this provider is set only while both are absent, and its poll stops if either
-- appears after it started.
local MRP = {}

local ADDON = "MyRolePlay"
local POLL_SECONDS = 1

-- Private accessors: the only code that knows MyRolePlay's shapes ---------------------------------

local function savedTable()
  local saved = rawget(_G, "mrpSaved")
  if type(saved) == "table" then return saved end
end

local function ownFields()
  local msp = rawget(_G, "msp")
  if type(msp) ~= "table" then return nil end
  local my = rawget(msp, "my")
  if type(my) == "table" then return my end
end

local function fieldOf(fields, code)
  local value = rawget(fields, code)
  if type(value) == "string" then return value end
end

local function otherFields(unit)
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
  local saved = savedTable()
  local name = saved and rawget(saved, "SelectedProfile")
  if type(name) == "string" and name ~= "" then return name end
end

local function profileNames()
  local saved = savedTable()
  local profiles = saved and rawget(saved, "Profiles")
  local names = {}
  if type(profiles) == "table" then
    for name, profile in pairs(profiles) do
      if type(name) == "string" and name ~= "" and type(profile) == "table" then names[#names + 1] = name end
    end
  end
  table.sort(names)
  return names
end

local function available()
  return savedTable() ~= nil and ownFields() ~= nil
end

-- Sets an MSP field on the selected saved profile, so it lasts past this session.
local function setSelectedProfileField(code, value)
  local saved = savedTable()
  local profiles = saved and rawget(saved, "Profiles")
  local name = selectedProfile()
  local profile = name and type(profiles) == "table" and rawget(profiles, name)
  if type(profile) == "table" then rawset(profile, code, value) end
end

-- Republishes the live MSP fields so other addons see a change at once.
local function republish()
  local msp = rawget(_G, "msp")
  local update = type(msp) == "table" and rawget(msp, "Update")
  if type(update) == "function" then pcall(update, msp) end
end

-- Text clean-up ----------------------------------------------------------------------------------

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

local MSP_OUT_OF_CHARACTER, MSP_IN_CHARACTER = "1", "2"   -- the FC field's values

local function statusOf()
  local my = ownFields()
  local status = my and fieldOf(my, "FC")
  if status == MSP_OUT_OF_CHARACTER then return "ooc" end
  if status == MSP_IN_CHARACTER then return "ic" end
end

-- The provider -----------------------------------------------------------------------------------

local provider = {}

function provider.myName()
  local my = ownFields()
  return my and clean(fieldOf(my, "NA")) or nil
end

function provider.myTitle()
  local my = ownFields()
  return my and clean(fieldOf(my, "NT")) or nil
end

-- Setting in/out of character in Mummer sets it in MyRolePlay itself: the selected profile's FC
-- field, and the live MSP field republished so other addons see it at once.
function provider.setIC(ic)
  local status = ic and MSP_IN_CHARACTER or MSP_OUT_OF_CHARACTER
  local my = ownFields()
  if my then rawset(my, "FC", status) end
  setSelectedProfileField("FC", status)
  republish()
end

-- A scene's Currently text goes to the MSP CU field: the selected profile's and the live one,
-- republished so other addons see it at once.
function provider.setCurrently(text)
  local my = ownFields()
  if not my then return false end
  rawset(my, "CU", text)
  setSelectedProfileField("CU", text)
  republish()
  return true
end

function provider.currently()
  local my = ownFields()
  return my and fieldOf(my, "CU") or nil
end

-- The profile's personality traits, from the MSP PS field MyRolePlay keeps.
function provider.myTraits()
  local own = ownFields()
  local text = own and fieldOf(own, "PS")
  if not text then return nil end
  return ns.Personality.parseMSP(text)
end

function provider.myStatus() return statusOf() end
function provider.myProfile() return selectedProfile() end

function provider.about(unit)
  if type(unit) ~= "string" or not UnitIsPlayer or ns.Client.readBool(UnitIsPlayer(unit)) ~= true then return nil end
  local mine = false
  if UnitIsUnit then mine = ns.Client.readBool(UnitIsUnit(unit, "player")) end
  if mine == nil then return nil end   -- hidden: whose profile it is is unknown
  local fields
  if mine then fields = ownFields() else fields = otherFields(unit) end
  if not fields then return nil end
  local about = {
    name = clean(fieldOf(fields, "NA")), race = clean(fieldOf(fields, "RA")),
    class = clean(fieldOf(fields, "RC")), pronouns = clean(fieldOf(fields, "PN")),
  }
  if not (about.name or about.race or about.class or about.pronouns) then return nil end
  return about
end

function provider.profiles() return profileNames() end

MRP.profiles = profileNames

-- Whether MyRolePlay's data is there to read (the addon is loaded and has its tables).
MRP.present = function() return available() end

-- Following the selected profile and status ------------------------------------------------------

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
local function decodeName(text)
  return (text:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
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
    if link then print(ns.L("MRP_UNLINKED_CLICK", name, link)) else print(ns.L("MRP_UNLINKED", name)) end
  end
  ns.Bus.emit("persona.unlinked", name)
end

-- Total RP 3, Kinship or XRP, when present, is followed instead (Integrations/TotalRP3.lua,
-- Integrations/Kinship.lua, Integrations/XRP.lua).
local function outranked()
  return (ns.TotalRP3 and ns.TotalRP3.present()) or (ns.Kinship and ns.Kinship.present())
    or (ns.XRP and ns.XRP.present())
end

-- Every second: two reads and two comparisons, no allocation unless something changed. If a
-- provider that outranks this one appeared after this poll started, stop rather than have both
-- polls switching voices.
local function poll()
  if outranked() then
    if type(ticker) == "table" and type(ticker.Cancel) == "function" then pcall(ticker.Cancel, ticker) end
    return
  end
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

-- Needs our saved data (ready) and MyRolePlay's tables; tried again at each event that may supply either.
local function trySetup()
  if started or not ready or not available() then return end
  if outranked() then return end
  started = true
  ns.Persona.setProvider(provider)
  lastStatus, lastProfile = statusOf(), selectedProfile()
  -- A linked profile selects its voice. An unlinked one is treated like a switch to an unlinked
  -- profile, but only once the player has linked something: a player who never has is not paused.
  if lastProfile and (ns.Store.voiceForProfile(lastProfile) or anyLink()) then profileChanged(lastProfile) end
  ticker = ns.Client.every(POLL_SECONDS, poll)
end

-- A left click on the notice's link links the profile it named (if MyRolePlay still has it) to
-- the active voice; moments speak again if that profile is the one chosen now.
ns.Client.onAddonLink("link", function(encoded, button)
  if button ~= "LeftButton" then return end
  if type(encoded) ~= "string" or encoded == "" then
    if ns.Slash then ns.Slash.handle("link") end
    return
  end
  local name = decodeName(encoded)
  local exists = false
  for _, profile in ipairs(profileNames()) do if profile == name then exists = true break end end
  if not exists then print(ns.L("MRP_LINK_GONE", name)) return end
  local voice = ns.Store.voice()
  ns.Store.linkProfile(voice.key, name)
  if selectedProfile() == name then ns.Moments.setPaused(false) end
  print(ns.L("SLASH_LINK_DONE", name, voice.name))
end)

ns.Bus.on("addon.loaded", function() ready = true; trySetup() end)
ns.Client.listen("PLAYER_LOGIN", trySetup)
ns.Client.listen("ADDON_LOADED", function(addon) if addon == ADDON then trySetup() end end)

ns.MyRolePlay = MRP
