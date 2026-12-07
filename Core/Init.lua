local _, ns = ...

-- Loads the saved data once the game has read it. The saved tables are the live tables, so
-- nothing needs writing back at logout. Lua 5.1 only.
local ADDON = "InCharacter"

local function characterKey()
  local name = UnitName("player")
  local realm = GetNormalizedRealmName and GetNormalizedRealmName()
  if not realm or realm == "" then realm = tostring(GetRealmName() or ""):gsub("%s", "") end
  return tostring(name) .. "-" .. realm
end

ns.Client.listen("ADDON_LOADED", function(addon)
  if addon ~= ADDON then return end
  InCharacterDB, InCharacterCharDB = ns.Store.load(InCharacterDB, InCharacterCharDB, characterKey())
  ns.Bus.emit("addon.loaded")
end)
