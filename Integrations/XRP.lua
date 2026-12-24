local _, ns = ...

-- RP data provider backed by XRP Roleplay Profiles (github.com/wow-rp-addons/XRP) and the MSP
-- library it bundles. XRP is optional and GPL: only its globals are read here, nothing is copied.
-- Lua 5.1 only.
--
-- What is read (confirmed against the XRP source, API version 2):
--   xrpSaved.selected             the selected profile's name
--   AddOn_XRP.GetProfileList()    every profile's name, sorted
--   AddOn_XRP.SetStatus("ic"|"ooc"), AddOn_XRP.SetField(code, text)  set in character, Currently
--   msp.my[code]                  the player's own live fields; msp.char["Name-Realm"].field[code]
--                                 other players' (as XRP publishes and receives them)
--   NA name, NT title, RA race, RC class, PN pronouns, FC status ("1" out of character; "2" in
--   character, "3" looking for contact and "4" storyteller are in character too), CU Currently.
-- Everything is read with rawget and XRP's functions are pcall'd: these tables belong to another
-- addon, and any unexpected shape reads as no data.
-- Precedence: Total RP 3, then Kinship, then XRP, then MyRolePlay (Integrations/MyRolePlay.lua
-- steps aside for this one).
local XRP = {}

local ADDON = "XRP"
local POLL_SECONDS = 1
local MAX_FIELD = 300

-- Private accessors: the only code that knows XRP's shapes ----------------------------------------

local function api()
  local value = rawget(_G, "AddOn_XRP")
  if type(value) == "table" then return value end
end

local function call(name, ...)
  local root = api()
  local fn = root and rawget(root, name)
  if type(fn) ~= "function" then return nil end
  local ok, value = pcall(fn, ...)
  if ok then return value end
end

local function savedTable()
  local saved = rawget(_G, "xrpSaved")
  if type(saved) == "table" then return saved end
end

local function mspTable()
  local msp = rawget(_G, "msp")
  if type(msp) == "table" then return msp end
end

local function ownFields()
  local msp = mspTable()
  local my = msp and rawget(msp, "my")
  if type(my) == "table" then return my end
end

local function fieldOf(fields, code)
  local value = rawget(fields, code)
  if type(value) == "string" then return value end
end

local function otherFields(unit)
  local msp = mspTable()
  local chars = msp and rawget(msp, "char")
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
  local name = saved and rawget(saved, "selected")
  if type(name) == "string" and name ~= "" then return name end
end

local function profileNames()
  local list = call("GetProfileList")
  local names = {}
  if type(list) == "table" then
    for _, name in ipairs(list) do
      if type(name) == "string" and name ~= "" then names[#names + 1] = name end
    end
  end
  table.sort(names)
  return names
end

local function available()
  return api() ~= nil and savedTable() ~= nil and ownFields() ~= nil
end

-- Other players write these fields, so they are cut and cleaned before any work is done on them.
local function clean(text)
  if type(text) ~= "string" then return nil end
  text = ns.Schema.stripEscapes(ns.Schema.cut(text, MAX_FIELD), "drop")
  text = ns.Schema.trim(text)
  if text == "" then return nil end
  return text
end

local IN_CHARACTER = { ["2"] = true, ["3"] = true, ["4"] = true }

local function statusOf()
  local my = ownFields()
  local status = my and fieldOf(my, "FC")
  if status == "1" then return "ooc" end
  if status and IN_CHARACTER[status] then return "ic" end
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

-- Setting in or out of character in Mummer sets it in XRP itself.
function provider.setIC(ic) call("SetStatus", ic and "ic" or "ooc") end

-- A scene's Currently text goes to XRP's CU field.
function provider.setCurrently(text)
  local root = api()
  local fn = root and rawget(root, "SetField")
  if type(fn) ~= "function" then return false end
  return pcall(fn, "CU", text) == true
end

function provider.currently()
  local my = ownFields()
  return my and fieldOf(my, "CU") or nil
end

-- The profile's personality traits, from the MSP PS field.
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

XRP.profiles = profileNames

-- Whether XRP's data is there to read (the addon is loaded and has its tables).
XRP.present = function() return available() end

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
    local link = ns.Client.addonLink("xrplink:" .. encodeName(name), ns.L.MRP_LINK_LABEL)
    if link then print(ns.L("XRP_UNLINKED_CLICK", name, link)) else print(ns.L("XRP_UNLINKED", name)) end
  end
  ns.Bus.emit("persona.unlinked", name)
end

-- Total RP 3 or Kinship, when present, is followed instead.
local function outranked()
  return (ns.TotalRP3 and ns.TotalRP3.present()) or (ns.Kinship and ns.Kinship.present())
end

local function poll()
  if outranked() then
    if ticker and type(ticker.Cancel) == "function" then pcall(ticker.Cancel, ticker); ticker = nil end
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

local function trySetup()
  if started or not ready or not available() then return end
  if outranked() then return end
  started = true
  ns.Persona.setProvider(provider)
  lastStatus, lastProfile = statusOf(), selectedProfile()
  if lastProfile and (ns.Store.voiceForProfile(lastProfile) or anyLink()) then profileChanged(lastProfile) end
  ticker = ns.Client.every(POLL_SECONDS, poll)
end

ns.Client.onAddonLink("xrplink", function(encoded, button)
  if button ~= "LeftButton" then return end
  if type(encoded) ~= "string" or encoded == "" then
    if ns.Slash then ns.Slash.handle("link") end
    return
  end
  local name = decodeName(encoded)
  local exists = false
  for _, profile in ipairs(profileNames()) do if profile == name then exists = true break end end
  if not exists then print(ns.L("XRP_LINK_GONE", name)) return end
  local voice = ns.Store.voice()
  ns.Store.linkProfile(voice.key, name)
  if selectedProfile() == name then ns.Moments.setPaused(false) end
  print(ns.L("SLASH_LINK_DONE", name, voice.name))
end)

ns.Bus.on("addon.loaded", function() ready = true; trySetup() end)
ns.Client.listen("PLAYER_LOGIN", trySetup)
ns.Client.listen("ADDON_LOADED", function(addon) if addon == ADDON then trySetup() end end)

ns.XRP = XRP
