local _, ns = ...

-- Theme registry and token lookup. A theme is a table of tokens (colors, fonts, textures, metrics);
-- every widget reads its look through Theme.color/font/tex/metric and repaints on "theme.changed".
-- The saved choice is Store.settings().theme: a theme's name, or "auto" (EllesmereUI's theme when it
-- has been registered and is available, otherwise Storybook).
local Theme = {}

local AUTO, DEFAULT, PREFERRED = "auto", "storybook", "ellesmere"
local COLORS = { "bg", "page", "side", "title", "titleInk", "ink", "muted", "accent", "line", "stripe", "sel", "selInk",
                 "chip", "chipInk", "btn", "btnInk", "btnPlain", "btnPlainInk", "danger", "ok", "shadow",
                 "toggleOff", "segBg", "cardBg", "badgeBg" }
local FONTS = { "head", "body", "small" }
local TEXTURES = { "bg", "page", "side", "title", "button", "edge" }
local METRICS = { "pad", "gap", "row", "edge", "titleBar",
                  "toggleW", "toggleH", "segH", "cardW", "cardH", "cardStage" }

local themes, order = {}, {}
local early = AUTO   -- the choice made before the saved data was there; never saved
local drawn          -- the theme the token lookups read, worked out once per repaint pass (nil: not yet)

-- The saved settings, or nil before Store.load has run.
local function saved()
  local ok, settings = pcall(ns.Store.settings)
  if ok and type(settings) == "table" then return settings end
  return nil
end

-- { r, g, b, a }, each from 0 to 1.
local function isColor(color)
  if type(color) ~= "table" or #color ~= 4 then return false end
  for i = 1, 4 do
    if type(color[i]) ~= "number" or not (color[i] >= 0 and color[i] <= 1) then return false end
  end
  return true
end

-- { file, size, flags }.
local function isFont(font)
  return type(font) == "table" and type(font[1]) == "string" and font[1] ~= ""
    and type(font[2]) == "number" and font[2] > 0 and type(font[3]) == "string"
end

-- A file path, or false for a flat color.
local function isTexture(texture)
  return texture == false or (type(texture) == "string" and texture ~= "")
end

local function isMetric(metric)
  return type(metric) == "number" and metric > 0
end

-- Whether every key of keys passes isValid in tokens.
local function allValid(tokens, keys, isValid)
  for _, key in ipairs(keys) do if not isValid(tokens[key]) then return false end end
  return true
end

-- Whether theme has every token, each well formed, and its optional parts are the right kind.
local function isComplete(theme)
  if type(theme) ~= "table" or type(theme.label) ~= "string" then return false end
  if type(theme.colors) ~= "table" or type(theme.fonts) ~= "table"
      or type(theme.textures) ~= "table" or type(theme.metrics) ~= "table" then return false end
  if not (allValid(theme.colors, COLORS, isColor) and allValid(theme.fonts, FONTS, isFont)
      and allValid(theme.textures, TEXTURES, isTexture) and allValid(theme.metrics, METRICS, isMetric)) then
    return false
  end
  if theme.untinted ~= nil and type(theme.untinted) ~= "table" then return false end
  if theme.available ~= nil and type(theme.available) ~= "function" then return false end
  return true
end

-- Whether a registered theme can be drawn now: a theme with an available() function (one that
-- depends on another addon) asks it each time; an error in it counts as not available.
local function canDraw(name)
  local theme = themes[name]
  if not theme then return false end
  if not theme.available then return true end
  local ok, yes = pcall(theme.available)
  return ok and yes and true or false
end

-- Register (or replace) a theme. def = { label = locale key, colors, fonts, textures, metrics,
-- untinted = { [textureKey] = true } (optional: textures drawn in their own colors rather than
-- multiplied by the color token), available = function() -> bool (optional: a theme that can come
-- and go, such as one another addon supplies; while it answers false the theme is not listed, cannot
-- be chosen and "auto" passes it by) }. Every token must be there; returns false when one is not.
-- The table is kept as given, not copied.
function Theme.register(name, def)
  if type(name) ~= "string" or name == "" or name == AUTO or not isComplete(def) then return false end
  if not themes[name] then order[#order + 1] = name end
  themes[name] = def
  drawn = nil   -- "auto" may draw it now
  return true
end

-- { { name = , label = }, ... } in the order registered, of the themes available now; label is the
-- localized text.
function Theme.list()
  local out = {}
  for _, name in ipairs(order) do
    if canDraw(name) then out[#out + 1] = { name = name, label = ns.L[themes[name].label] } end
  end
  return out
end

-- Whether name is a theme that can be chosen now.
function Theme.available(name)
  return canDraw(name)
end

-- The definition table of a theme (do not change it), or nil.
function Theme.get(name) return themes[name] end

local function deepCopy(value)
  if type(value) ~= "table" then return value end
  local out = {}
  for k, v in pairs(value) do out[k] = deepCopy(v) end
  return out
end

-- A copy of a theme's definition to change and register under another name, or nil.
function Theme.copy(name)
  local theme = themes[name]
  return theme and deepCopy(theme) or nil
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
  if canDraw(choice) then return choice end
  if canDraw(PREFERRED) then return PREFERRED end
  if canDraw(DEFAULT) then return DEFAULT end
  for _, name in ipairs(order) do if canDraw(name) then return name end end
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
  if type(name) ~= "string" or (name ~= AUTO and not canDraw(name)) then return false end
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

local function tokensOf(kind)
  local theme = active()
  return theme and theme[kind]
end

-- r, g, b, a. An unknown key is magenta, so it shows.
function Theme.color(key)
  local colors = tokensOf("colors")
  local color = colors and colors[key]
  if not color then return 1, 0, 1, 1 end
  return color[1], color[2], color[3], color[4]
end

-- file, size, flags. An unknown key is the body font.
function Theme.font(key)
  local fonts = tokensOf("fonts")
  local font = fonts and (fonts[key] or fonts.body)
  if not font then return "Fonts\\FRIZQT__.TTF", 12, "" end
  return font[1], font[2], font[3]
end

-- path, or false for a flat color (and for an unknown key).
function Theme.tex(key)
  local theme = active()
  return theme and theme.textures[key] or false
end

-- Whether the color token should tint the texture of key: true unless the theme lists it as
-- untinted. false where there is no texture to tint.
function Theme.texTint(key)
  local theme = active()
  if not (theme and theme.textures[key]) then return false end
  return not (theme.untinted and theme.untinted[key])
end

-- A number; 0 for an unknown key.
function Theme.metric(key)
  local metrics = tokensOf("metrics")
  return metrics and metrics[key] or 0
end

ns.Bus.on("addon.loaded", function() Theme.refresh() end)

ns.Theme = Theme
