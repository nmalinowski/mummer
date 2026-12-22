local _, ns = ...

-- Manners (by Sacha, MIT licence, github.com/fpsacha/Manners), when it is installed and enabled:
-- it already buffs back with its own prompt, so Mummer's buff back card stays off and Mummer
-- listens to what Manners does instead. A favour Manners settles says your "I buff someone back"
-- lines in your voice and counts toward your goals; a buff Manners hears and an ask it sends
-- count too. With its Services module on, Mummer's services step aside for it.
-- Only the MannersAPI global it publishes for other addons is read (Modules.lua there):
--   MannersAPI:RegisterCallback(event, fn, owner)  fn(owner, ...) on
--     "Favour.Settled" (name, wasOwed, pending, spellId)  you buffed somebody, owed or not
--     "Favour.Received" (seen)                          seen.name buffed you
--     "Ask.Sent" (name)                                 a polite ask went to name
--   MannersAPI:IsModuleEnabled(id), MannersAPI:OpenLedger()
-- Every call is pcall'd: the table belongs to another addon, and an unexpected shape reads as
-- nothing. Lua 5.1 only.
local Manners = {}

local ADDON = "Manners"
local hooked = false

local function api()
  local value = rawget(_G, "MannersAPI")
  if type(value) == "table" then return value end
  return nil
end

local function call(name, ...)
  local root = api()
  local fn = root and rawget(root, name)
  if type(fn) ~= "function" then return nil end
  local ok, value = pcall(fn, root, ...)
  if ok then return value end
  return nil
end

local function loaded()
  local isLoaded = (rawget(_G, "C_AddOns") and C_AddOns.IsAddOnLoaded) or rawget(_G, "IsAddOnLoaded")
  if type(isLoaded) ~= "function" then return api() ~= nil end
  local ok, yes = pcall(isLoaded, ADDON)
  return ok and ns.Client.readable(yes) and true or false
end

-- Whether Manners is installed, enabled and loaded.
function Manners.present()
  return api() ~= nil and loaded()
end

-- Whether Manners does the buffing back, so Mummer's card stays off.
function Manners.handlesBuffBack() return Manners.present() end

-- Whether Manners' Services module (water, portals, summons) is on.
function Manners.handlesServices()
  return Manners.present() and call("IsModuleEnabled", "services") == true
end

-- Open Manners' own favour ledger. Returns true when it opened.
function Manners.openLedger() return call("OpenLedger") == true end

local function settled(_, name, wasOwed, _, spellId)
  if type(name) ~= "string" or name == "" or not wasOwed then return end
  ns.Bus.emit("favour.returned", ns.Comm.fullName(name), spellId and ns.Client.spellName(spellId))
end

local function received(_, seen)
  if type(seen) ~= "table" or type(seen.name) ~= "string" or seen.name == "" then return end
  if ns.Achievements then ns.Achievements.add("received", ns.Comm.fullName(seen.name)) end
end

local function asked(_, name)
  if type(name) == "string" and name ~= "" then ns.Bus.emit("favour.asked", name) end
end

-- Listen to Manners once it is there.
function Manners.hook()
  if hooked or not Manners.present() then return false end
  hooked = true
  call("RegisterCallback", "Favour.Settled", ns.Guard.wrap(settled, "Manners.settled"), Manners)
  call("RegisterCallback", "Favour.Received", ns.Guard.wrap(received, "Manners.received"), Manners)
  call("RegisterCallback", "Ask.Sent", ns.Guard.wrap(asked, "Manners.asked"), Manners)
  ns.Bus.emit("settings.changed", "buffBack")
  return true
end

ns.Client.listen("PLAYER_LOGIN", function() Manners.hook() end)
ns.Client.listen("PLAYER_ENTERING_WORLD", function() Manners.hook() end)

ns.Manners = Manners
