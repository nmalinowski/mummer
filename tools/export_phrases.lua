-- The English phrases of Locale/enUS.lua as CurseForge's localization import takes them, one
-- L["KEY"] = "text" row each, sorted by key (the "TableAdditions" format). Run by
-- tools/export_phrases.js in the release workflow, which uploads the result so translators on the
-- CurseForge localization page always have every phrase. Works in Lua 5.1 and fengari.
-- EXPORT_SOURCE: the text of Locale/enUS.lua. Returns the rows as one string.
local source = assert(EXPORT_SOURCE, "EXPORT_SOURCE is not set")
local load = loadstring or load
local chunk = assert(load(source, "=Locale/enUS.lua"))
local ns = {}
-- Running the file also sets the game's key binding names as globals; only ns.L holds phrases.
chunk("Mummer", ns)
local L = assert(ns.L, "Locale/enUS.lua set no ns.L")

local function quote(text)
  return '"' .. text:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\r", "\\r"):gsub("\t", "\\t") .. '"'
end

local keys = {}
for key, value in pairs(L) do
  if type(key) == "string" and type(value) == "string" then keys[#keys + 1] = key end
end
table.sort(keys)
local rows = {}
for i, key in ipairs(keys) do rows[i] = "L[" .. quote(key) .. "] = " .. quote(rawget(L, key)) end
return table.concat(rows, "\n") .. "\n"
