local _, ns = ...

-- Translations. The packager fills each block from the CurseForge localisation page when it builds
-- a release; in a copy straight from the repository they are empty and enUS.lua is all there is.
-- Do not edit the blocks: translate on CurseForge, where the phrases come from Locale/enUS.lua.
-- Lua 5.1 only.
local L = ns.L

if GetLocale() == "deDE" then
--@localization(locale="deDE", format="lua_additive_table", table-name="L", handle-unlocalized="ignore")@
end

if GetLocale() == "frFR" then
--@localization(locale="frFR", format="lua_additive_table", table-name="L", handle-unlocalized="ignore")@
end

if GetLocale() == "esES" then
--@localization(locale="esES", format="lua_additive_table", table-name="L", handle-unlocalized="ignore")@
end

if GetLocale() == "esMX" then
--@localization(locale="esMX", format="lua_additive_table", table-name="L", handle-unlocalized="ignore")@
end

if GetLocale() == "itIT" then
--@localization(locale="itIT", format="lua_additive_table", table-name="L", handle-unlocalized="ignore")@
end

if GetLocale() == "ptBR" then
--@localization(locale="ptBR", format="lua_additive_table", table-name="L", handle-unlocalized="ignore")@
end

if GetLocale() == "ruRU" then
--@localization(locale="ruRU", format="lua_additive_table", table-name="L", handle-unlocalized="ignore")@
end

if GetLocale() == "koKR" then
--@localization(locale="koKR", format="lua_additive_table", table-name="L", handle-unlocalized="ignore")@
end

if GetLocale() == "zhCN" then
--@localization(locale="zhCN", format="lua_additive_table", table-name="L", handle-unlocalized="ignore")@
end

if GetLocale() == "zhTW" then
--@localization(locale="zhTW", format="lua_additive_table", table-name="L", handle-unlocalized="ignore")@
end

-- The key binding names are read by the game from globals: set them again from any translation.
BINDING_HEADER_MUMMER = L.BINDING_HEADER
BINDING_NAME_MUMMER_SPEAK = L.BINDING_SPEAK
BINDING_NAME_MUMMER_TOGGLE = L.BINDING_TOGGLE
BINDING_NAME_MUMMER_WHEEL = L.BINDING_WHEEL
