local _, ns = ...

-- Theme registry and token lookup. A theme is a table of tokens (colours, fonts, textures, metrics);
-- every widget reads its look through Theme.color/font/tex/metric and repaints on "theme.changed".
-- The saved choice is Store.settings().theme: a theme's name, or "auto" (EllesmereUI's theme when it
-- has been registered and is available, otherwise Storybook). Lua 5.1 only.
local Theme = {}

local AUTO, DEFAULT, PREFERRED = "auto", "storybook", "ellesmere"
local COLORS = { "bg", "page", "side", "title", "titleInk", "ink", "muted", "accent", "line", "stripe", "sel", "selInk",
                 "chip", "chipInk", "btn", "btnInk", "btnPlain", "btnPlainInk", "danger", "ok", "shadow" }
local FONTS = { "head", "body", "small" }
local TEXTURES = { "bg", "page", "side", "title", "button", "edge" }
local METRICS = { "pad", "gap", "row", "edge", "titleBar" }

local themes, order = {}, {}
local early = AUTO   -- the choice made before the saved data was there; never saved
local drawn          -- the theme the token lookups read, worked out once per repaint pass (nil: not yet)

-- The saved settings, or nil before Store.load has run.
local function saved()
  local ok, settings = pcall(ns.Store.settings)
  if ok and type(settings) == "table" then return settings end
  return nil
end

local function isColor(c)
  if type(c) ~= "table" or #c ~= 4 then return false end
  for i = 1, 4 do
    if type(c[i]) ~= "number" or not (c[i] >= 0 and c[i] <= 1) then return false end
  end
  return true
end

local function isFont(f)
  return type(f) == "table" and type(f[1]) == "string" and f[1] ~= ""
    and type(f[2]) == "number" and f[2] > 0 and type(f[3]) == "string"
end

local function complete(def)
  if type(def) ~= "table" or type(def.label) ~= "string" then return false end
  if type(def.colors) ~= "table" or type(def.fonts) ~= "table"
      or type(def.textures) ~= "table" or type(def.metrics) ~= "table" then return false end
  for _, key in ipairs(COLORS) do if not isColor(def.colors[key]) then return false end end
  for _, key in ipairs(FONTS) do if not isFont(def.fonts[key]) then return false end end
  for _, key in ipairs(TEXTURES) do
    local t = def.textures[key]
    if t ~= false and not (type(t) == "string" and t ~= "") then return false end
  end
  for _, key in ipairs(METRICS) do
    local m = def.metrics[key]
    if type(m) ~= "number" or not (m > 0) then return false end
  end
  if def.untinted ~= nil and type(def.untinted) ~= "table" then return false end
  if def.available ~= nil and type(def.available) ~= "function" then return false end
  return true
end

-- Whether a registered theme can be drawn now: a theme with an available() function (one that
-- depends on another addon) asks it each time; an error in it counts as not available.
local function usable(name)
  local def = themes[name]
  if not def then return false end
  if not def.available then return true end
  local ok, yes = pcall(def.available)
  return ok and yes and true or false
end

-- Register (or replace) a theme. def = { label = locale key, colors, fonts, textures, metrics,
-- untinted = { [textureKey] = true } (optional: textures drawn in their own colours rather than
-- multiplied by the colour token), available = function() -> bool (optional: a theme that can come
-- and go, such as one another addon supplies; while it answers false the theme is not listed, cannot
-- be chosen and "auto" passes it by) }. Every token must be there; returns false when one is not.
-- The table is kept as given, not copied.
function Theme.register(name, def)
  if type(name) ~= "string" or name == "" or name == AUTO or not complete(def) then return false end
  if not themes[name] then order[#order + 1] = name end
  themes[name] = def
  drawn = nil   -- "auto" may draw it now
  return true
end

-- { { name = , label = }, ... } in the order registered, of the themes available now; label is the
-- localised text.
function Theme.list()
  local out = {}
  for _, name in ipairs(order) do
    if usable(name) then out[#out + 1] = { name = name, label = ns.L[themes[name].label] } end
  end
  return out
end

-- Whether name is a theme that can be chosen now.
function Theme.available(name)
  return usable(name)
end

-- The definition table of a theme (do not change it), or nil.
function Theme.get(name) return themes[name] end

local function deepCopy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = deepCopy(v) end
  return out
end

-- A copy of a theme's definition to change and register under another name, or nil.
function Theme.copy(name)
  local def = themes[name]
  return def and deepCopy(def) or nil
end

-- The saved choice: a theme's name or "auto".
function Theme.setting()
  local settings = saved()
  local choice = settings and settings.theme or early
  if type(choice) ~= "string" then return AUTO end
  return choice
end

-- The theme being drawn. A choice that is not registered on this client draws as "auto".
-- Worked out afresh on each call (a theme's available() is asked); the token lookups below read
-- the answer kept from the last repaint pass instead.
function Theme.current()
  local choice = Theme.setting()
  if usable(choice) then return choice end
  if usable(PREFERRED) then return PREFERRED end
  if usable(DEFAULT) then return DEFAULT end
  for _, name in ipairs(order) do if usable(name) then return name end end
  return order[1]
end

-- Tell everything to repaint (a theme's tokens changed in place, or the saved data arrived).
function Theme.refresh()
  drawn = Theme.current()
  ns.Bus.emit("theme.changed", drawn)
end

-- Choose a registered theme or "auto". Saves the choice and emits "theme.changed" with the name
-- of the theme now drawn. Returns false, changing nothing, for anything else.
function Theme.use(name)
  if type(name) ~= "string" or (name ~= AUTO and not usable(name)) then return false end
  local settings = saved()
  if settings then settings.theme = name else early = name end
  Theme.refresh()
  return true
end

-- The definition the lookups read: the theme drawn as of the last repaint pass (Theme.refresh,
-- which every theme.changed comes from), so a lookup never asks another addon whether its theme is
-- still there. Whatever can change the answer (a choice, a registration, the saved data arriving,
-- another addon's theme coming or going) goes through Theme.refresh or clears it.
local function active()
  if not drawn or not themes[drawn] then drawn = Theme.current() end
  return themes[drawn]
end

local function tokens(kind)
  local def = active()
  return def and def[kind]
end

-- r, g, b, a. An unknown key is magenta, so it shows.
function Theme.color(key)
  local c = tokens("colors")
  c = c and c[key]
  if not c then return 1, 0, 1, 1 end
  return c[1], c[2], c[3], c[4]
end

-- file, size, flags. An unknown key is the body font.
function Theme.font(key)
  local fonts = tokens("fonts")
  local f = fonts and (fonts[key] or fonts.body)
  if not f then return "Fonts\\FRIZQT__.TTF", 12, "" end
  return f[1], f[2], f[3]
end

-- path, or false for a flat colour (and for an unknown key).
function Theme.tex(key)
  local def = active()
  return def and def.textures[key] or false
end

-- Whether the colour token should tint the texture of key: true unless the theme lists it as
-- untinted. false where there is no texture to tint.
function Theme.texTint(key)
  local def = active()
  if not (def and def.textures[key]) then return false end
  return not (def.untinted and def.untinted[key])
end

-- A number; 0 for an unknown key.
function Theme.metric(key)
  local m = tokens("metrics")
  return m and m[key] or 0
end

ns.Bus.on("addon.loaded", function() Theme.refresh() end)

ns.Theme = Theme
