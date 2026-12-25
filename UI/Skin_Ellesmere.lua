local _, ns = ...

-- The EllesmereUI theme. Through EllesmereUI's public skinning API (SKINNING_API.md,
-- EllesmereUI.RegisterSkin) Mummer is handed the skin facade S once per session at login, and
-- only while the user has EllesmereUI's skinning on for Mummer. From it a fourth theme,
-- "ellesmere", is made: Modern's tokens with EllesmereUI's accent color, panel color and UI font
-- put over them, made again whenever S.OnLooksChanged says the user changed them. The theme is
-- available while S.IsEnabled() says yes, so "auto" falls back to Storybook when the user turns
-- our skin off. Our own frames are drawn by our own widgets from these tokens; no S primitive is
-- applied to them. Without EllesmereUI nothing here runs and no such theme exists.
local Theme = ns.Theme
local Guard = ns.Guard

local NAME, BASE, ADDON = "ellesmere", "modern", "Mummer"
local WHITE = { 1, 1, 1, 1 }
local DARK_INK = { 0.05, 0.05, 0.06, 1 }

local skin    -- the facade S
local theme   -- the registered theme's table, changed in place

local LIGHT = 0.5   -- a color above this luminance is a light one: text on it goes dark

local function isUnit(v) return type(v) == "number" and v >= 0 and v <= 1 end

-- r, g, b, a from one of the facade's color getters, or nil when it is missing, fails or answers
-- something that is not a color. a is nil when the getter gives none or a bad one.
local function color(getter)
  if type(getter) ~= "function" then return nil end
  local ok, r, g, b, a = pcall(getter)
  if not (ok and isUnit(r) and isUnit(g) and isUnit(b)) then return nil end
  return r, g, b, isUnit(a) and a or nil
end

-- The color from, moved toward the color to by amount (0 to 1); opaque.
local function mix(from, to, amount)
  return { from[1] + (to[1] - from[1]) * amount, from[2] + (to[2] - from[2]) * amount,
           from[3] + (to[3] - from[3]) * amount, 1 }
end

-- The color c moved toward white by amount, its alpha kept.
local function lighten(c, amount)
  return { c[1] + (1 - c[1]) * amount, c[2] + (1 - c[2]) * amount, c[3] + (1 - c[3]) * amount, c[4] }
end

-- The color c with each channel scaled by factor, its alpha kept.
local function darken(c, factor)
  return { c[1] * factor, c[2] * factor, c[3] * factor, c[4] }
end

local function luminance(c) return 0.299 * c[1] + 0.587 * c[2] + 0.114 * c[3] end

local function copy(c) return { c[1], c[2], c[3], c[4] } end

-- Color the panels after the skin's panel color, and the text the opposite lightness to them.
-- Returns whether the panel is a light one (false when the skin gives no panel color).
local function paintPanel(colors)
  local r, g, b, a = color(skin.GetPanelColor)
  if not r then return false end
  local panel = { r, g, b, a or 1 }
  local light = luminance(panel) > LIGHT
  colors.bg = panel
  if light then
    -- A light panel: the page a shade lighter still, the side and title bar a shade darker.
    colors.page = lighten(panel, 0.3)
    colors.side = darken(panel, 0.9)
    colors.cardBg = lighten(panel, 0.18)
    colors.badgeBg = darken(panel, 0.88)
    colors.segBg = darken(panel, 0.86)
    colors.toggleOff = mix(panel, DARK_INK, 0.35)
  else
    colors.page = copy(panel)
    colors.side = lighten(panel, 0.025)
    colors.cardBg = lighten(panel, 0.05)
    colors.badgeBg = lighten(panel, 0.09)
    colors.segBg = darken(panel, 0.85)
    colors.toggleOff = lighten(panel, 0.14)
    colors.btnPlain = lighten(panel, 0.08)
    local edge = lighten(panel, 0.22)
    colors.line = { edge[1], edge[2], edge[3], 0.50 }
  end
  colors.title = colors.side
  if light then
    colors.ink = copy(DARK_INK)
    colors.titleInk = copy(DARK_INK)
    colors.btnPlainInk = copy(DARK_INK)
    colors.muted = mix(DARK_INK, panel, 0.45)
    colors.selInk = copy(DARK_INK)
    colors.chipInk = copy(DARK_INK)
    -- Modern's dark plain buttons, rules and stripes would sit on it as black bars.
    colors.btnPlain = mix(panel, DARK_INK, 0.12)
    colors.line = mix(panel, DARK_INK, 0.25)
    colors.stripe = { 0, 0, 0, 0.04 }
  else
    colors.ink = { 0.90, 0.93, 0.95, 1 }
    colors.titleInk = { 0.95, 0.97, 0.99, 1 }
    colors.btnPlainInk = { 0.90, 0.93, 0.95, 1 }
    colors.muted = mix(colors.ink, panel, 0.36)
  end
  return light
end

-- Color the accent, buttons, selections and chips after the skin's accent color.
local function paintAccent(colors, light)
  local r, g, b = color(skin.GetAccentColor)
  if not r then return end
  local accent = { r, g, b, 1 }
  local page = colors.page
  colors.accent = accent
  colors.btn = copy(accent)
  colors.btnInk = luminance(accent) > LIGHT and copy(DARK_INK) or copy(WHITE)
  -- Selected rows and chips: the accent pulled toward the text's side so it reads on the panel.
  local toward = light and DARK_INK or WHITE
  colors.selInk = mix(accent, toward, light and 0.6 or 0.35)
  colors.chipInk = mix(accent, toward, light and 0.6 or 0.35)
  colors.sel = mix(page, accent, 0.25)
  colors.chip = mix(page, accent, 0.15)
  colors.sel[4], colors.chip[4] = 1, 1
end

-- Draw every font token in the skin's UI font, sizes kept.
local function paintFonts(fonts)
  if type(skin.GetFont) ~= "function" then return end
  local ok, path, flag = pcall(skin.GetFont)
  if ok and type(path) == "string" and path ~= "" then
    if type(flag) ~= "string" then flag = "" end
    for _, font in pairs(fonts) do font[1], font[3] = path, flag end
  end
end

-- Make the tokens again from Modern's and what the skin says now. The copy above carries
-- Modern's metrics with it (the toggle, segmented and card sizes among them), and the color
-- copy below carries its toggleOff and segBg, so the new widgets draw in this theme too; the
-- panel and accent repaint then recolors them like every other token.
local function paint()
  local base = Theme.get(BASE)
  if not (base and theme) then return end
  local colors, fonts = theme.colors, theme.fonts
  for key, c in pairs(base.colors) do colors[key] = copy(c) end
  for key, font in pairs(base.fonts) do fonts[key] = { font[1], font[2], font[3] } end
  local light = paintPanel(colors)
  paintAccent(colors, light)
  paintFonts(fonts)
end

-- Whether the user still has our skin on in EllesmereUI. An error in asking counts as off.
local function enabled()
  if type(skin.IsEnabled) ~= "function" then return true end
  local ok, on = pcall(skin.IsEnabled)
  return ok and on ~= false
end

local wasOn   -- what enabled() said when last looked at

-- Whether the user turned our skin on or off in EllesmereUI since the last look.
local function flipped()
  if not theme then return false end
  local on = enabled()
  if on == wasOn then return false end
  wasOn = on
  return true
end

-- Looked at when EllesmereUI says its looks changed, when combat ends and when an addon loads (the
-- moments its options can have been changed), not every frame: a flip repaints everything, in the
-- fallback theme when the skin went off.
local function recheck()
  if flipped() then Theme.refresh() end
end

-- The skin callback: EllesmereUI calls it once, at login (or at once when registered later).
local function onSkin(S)
  if type(S) ~= "table" or theme then return end
  skin = S
  theme = Theme.copy(BASE)
  if not theme then return end
  theme.label = "THEME_ELLESMERE"
  theme.available = enabled
  paint()
  if not Theme.register(NAME, theme) then theme = nil return end
  wasOn = enabled()
  if type(S.OnLooksChanged) == "function" then
    S.OnLooksChanged(Guard.wrap(function()
      paint()
      if flipped() or Theme.current() == NAME then Theme.refresh() end
    end, "EllesmereUI looks"))
  end
  ns.Client.listen("PLAYER_REGEN_ENABLED", recheck)
  ns.Client.listen("ADDON_LOADED", recheck)
  Theme.refresh()   -- "auto" now draws this theme
end

local registered = false

-- Hand EllesmereUI our callback, once, if its skinning API is there.
local function register()
  if registered then return end
  local eui = EllesmereUI
  if type(eui) ~= "table" or type(eui.RegisterSkin) ~= "function" then return end
  registered = true
  eui.RegisterSkin(ADDON, Guard.wrap(onSkin, "EllesmereUI skin"))
end

local safeRegister = Guard.wrap(register, "EllesmereUI skin")
safeRegister()
-- EllesmereUI is an optional dependency so it loads first; should it load later, try again.
ns.Bus.on("addon.loaded", safeRegister)
