local _, ns = ...

-- In-character state, the optional RP data provider slot and pronoun reading. Lua 5.1 only.
-- Pronouns are read only from profile text, never from the game's sex or character model.
local Persona = {}

local provider
-- The manual IC/OOC override: nil follows the provider; true is out of character, false in character.
-- Run-time only, never saved: it ends with the session and never follows another character.
local manualOOC

local PRONOUNS = {
  she = { they = "she", them = "her", their = "her", key = "HONORIFIC_F" },
  her = { they = "she", them = "her", their = "her", key = "HONORIFIC_F" },
  he  = { they = "he", them = "him", their = "his", key = "HONORIFIC_M" },
  him = { they = "he", them = "him", their = "his", key = "HONORIFIC_M" },
}

function Persona.setProvider(newProvider) provider = newProvider end

-- Call a provider function; a missing function or one that throws reads as nil.
local function ask(name, ...)
  if type(provider) ~= "table" or type(provider[name]) ~= "function" then return nil end
  local ok, value = pcall(provider[name], ...)
  if ok then return value end
  return nil
end

-- Set the RP profile's Currently text (Total RP 3 or MyRolePlay); true when a provider took it or
-- the profile already says it. Each line a scene says sets it, and every set makes the roleplay
-- addon publish the profile again; one it already says is left as it is. The profile's own text is
-- asked each time rather than remembered, so a Currently the player wrote there is still replaced.
function Persona.setCurrently(text)
  if type(text) ~= "string" or text == "" then return false end
  if ask("currently") == text then return true end
  return ask("setCurrently", text) == true
end

local function nonEmptyString(value)
  if type(value) == "string" and value ~= "" then return value end
end

function Persona.myName() return nonEmptyString(ask("myName")) end

function Persona.myTitle() return nonEmptyString(ask("myTitle")) end

function Persona.myProfile()
  local name = ask("myProfile")
  if type(name) == "string" then return name end
end

-- The personality traits of the followed profile, as a list of { id, left, right, value } (value 0 to
-- 1, the left trait's weight), or nil when the addon has none to give.
function Persona.myTraits()
  local traits = ask("myTraits")
  if type(traits) == "table" then return traits end
end

function Persona.about(unit)
  local profile = ask("about", unit)
  if type(profile) == "table" then return profile end
end

function Persona.isIC()
  if manualOOC ~= nil then return manualOOC == false end
  return ask("myStatus") ~= "ooc"
end

function Persona.manual() return manualOOC end

function Persona.setManual(ooc)
  if ooc ~= nil and type(ooc) ~= "boolean" then return end
  manualOOC = ooc
  -- Setting in/out of character here sets it in the roleplay addon too, when one is followed:
  -- the provider writes its own status, and its next change clears this manual override above.
  if manualOOC ~= nil then ask("setIC", manualOOC == false) end
  ns.Bus.emit("persona.changed")
end

function Persona.providerStatusChanged()
  manualOOC = nil
  ns.Bus.emit("persona.changed")
end

local NEUTRAL = { they = true, them = true, their = true }

-- Whole words only. Words from one set give that set; words from both ("he/she"), any they, them or
-- their ("she/they" too), empty and nil give nil (neutral).
function Persona.pronouns(text)
  if type(text) ~= "string" then return nil end
  local found
  for word in text:lower():gmatch("%a+") do
    if NEUTRAL[word] then return nil end
    local set = PRONOUNS[word]
    if set then
      if found and found.key ~= set.key then return nil end
      found = set
    end
  end
  if not found then return nil end
  return { they = found.they, them = found.them, their = found.their, honorific = ns.L(found.key) }
end

ns.Persona = Persona
