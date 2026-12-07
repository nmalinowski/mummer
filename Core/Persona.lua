local _, ns = ...

-- In-character state, the optional RP data provider slot and pronoun reading. Lua 5.1 only.
-- Pronouns are read only from profile text, never from the game's sex or character model.
local Persona = {}

local provider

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

function Persona.about(unit)
  local v = ask("about", unit)
  if type(v) == "table" then return v end
end

function Persona.isIC()
  local manual = ns.Store.settings().manualOOC
  if manual ~= nil then return manual == false end
  return ask("myStatus") ~= "ooc"
end

function Persona.setManual(ooc)
  if ooc ~= nil and type(ooc) ~= "boolean" then return end
  ns.Store.settings().manualOOC = ooc
  ns.Bus.emit("persona.changed")
end

function Persona.providerStatusChanged()
  ns.Store.settings().manualOOC = nil
  ns.Bus.emit("persona.changed")
end

-- Whole words only, first match wins; anything else (they/them, empty, nil) gives nil.
function Persona.pronouns(text)
  if type(text) ~= "string" then return nil end
  for word in text:lower():gmatch("%a+") do
    local p = PRONOUNS[word]
    if p then
      return { they = p.they, them = p.them, their = p.their, honorific = ns.L(p.key) }
    end
  end
  return nil
end

ns.Persona = Persona
