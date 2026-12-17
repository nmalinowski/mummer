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

function Persona.setProvider(p) provider = p end

-- Call a provider function; a missing function or one that throws reads as nil.
local function ask(name, ...)
  if type(provider) ~= "table" or type(provider[name]) ~= "function" then return nil end
  local ok, value = pcall(provider[name], ...)
  if ok then return value end
  return nil
end

-- Set the RP profile's Currently text (Total RP 3 or MyRolePlay); true when a provider took it.
function Persona.setCurrently(text)
  if type(text) ~= "string" or text == "" then return false end
  return ask("setCurrently", text) == true
end

function Persona.myName()
  local v = ask("myName")
  if type(v) == "string" and v ~= "" then return v end
end

function Persona.myTitle()
  local v = ask("myTitle")
  if type(v) == "string" and v ~= "" then return v end
end

function Persona.myProfile()
  local v = ask("myProfile")
  if type(v) == "string" then return v end
end

-- The personality traits of the followed profile, as a list of { id, left, right, value } (value 0 to
-- 1, the left trait's weight), or nil when the addon has none to give.
function Persona.myTraits()
  local v = ask("myTraits")
  if type(v) == "table" then return v end
end

function Persona.about(unit)
  local v = ask("about", unit)
  if type(v) == "table" then return v end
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
  ask("setIC", manualOOC == false)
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
    local p = PRONOUNS[word]
    if p then
      if found and found.key ~= p.key then return nil end
      found = p
    end
  end
  if not found then return nil end
  return { they = found.they, them = found.them, their = found.their, honorific = ns.L(found.key) }
end

ns.Persona = Persona
