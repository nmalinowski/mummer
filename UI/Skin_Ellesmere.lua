local _, ns = ...

-- The EllesmereUI theme. Through EllesmereUI's public skinning API (SKINNING_API.md,
-- EllesmereUI.RegisterSkin) Mummer is handed the skin facade S once per session at login, and
-- only while the user has EllesmereUI's skinning on for Mummer. From it a fourth theme,
-- "ellesmere", is made: Modern's tokens with EllesmereUI's accent colour, panel colour and UI font
-- put over them, made again whenever S.OnLooksChanged says the user changed them. The theme is
-- available while S.IsEnabled() says yes, so "auto" falls back to Storybook when the user turns
-- our skin off. Our own frames are drawn by our own widgets from these tokens; no S primitive is
-- applied to them. Without EllesmereUI nothing here runs and no such theme exists.
-- Lua 5.1 only.
local Theme = ns.Theme
local Guard = ns.Guard

local NAME, BASE, ADDON = "ellesmere", "modern", "Mummer"
local WHITE = { 1, 1, 1, 1 }
local DARK_INK = { 0.05, 0.05, 0.06, 1 }

local skin   -- the facade S
local def    -- the registered theme's table, changed in place

local function unit(v) return type(v) == "number" and v >= 0 and v <= 1 end

-- r, g, b, a from one of the facade's colour getters, or nil when it is missing, fails or answers
-- something that is not a colour. a is nil when the getter gives none or a bad one.
local function color(getter)
  if type(getter) ~= "function" then return nil end
  local ok, r, g, b, a = pcall(getter)
  if not (ok and unit(r) and unit(g) and unit(b)) then return nil end
  return r, g, b, unit(a) and a or nil
end

local function mix(a, b, t)
  return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, 1 }
end

local function luminance(c) return 0.299 * c[1] + 0.587 * c[2] + 0.114 * c[3] end

local function copy(c) return { c[1], c[2], c[3], c[4] } end

-- Make the tokens again from Modern's and what the skin says now.
local function paint()
  local base = Theme.get(BASE)
  if not (base and def) then return end
  local colors, fonts = def.colors, def.fonts
  for key, c in pairs(base.colors) do colors[key] = copy(c) end
  for key, f in pairs(base.fonts) do fonts[key] = { f[1], f[2], f[3] } end

  local light = false   -- whether the text goes dark: the panel is a light one
  local pr, pg, pb, pa = color(skin.GetPanelColor)
  if pr then
    local panel = { pr, pg, pb, pa or 1 }
    light = luminance(panel) > 0.5
    colors.bg = panel
    if light then
      -- A light panel: the page a shade lighter still, the side and title bar a shade darker.
      colors.page = { pr + (1 - pr) * 0.3, pg + (1 - pg) * 0.3, pb + (1 - pb) * 0.3, panel[4] }
      colors.side = { pr * 0.9, pg * 0.9, pb * 0.9, panel[4] }
    else
      colors.page = { pr + (1 - pr) * 0.04, pg + (1 - pg) * 0.04, pb + (1 - pb) * 0.04, panel[4] }
      colors.side = { pr * 0.75, pg * 0.75, pb * 0.75, panel[4] }
    end
    colors.title = colors.side
    -- The text takes the opposite lightness to the panel it is drawn on.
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
      colors.ink = { 0.92, 0.92, 0.93, 1 }
      colors.titleInk = { 0.95, 0.95, 0.96, 1 }
      colors.btnPlainInk = { 0.92, 0.92, 0.93, 1 }
      colors.muted = mix(colors.ink, panel, 0.4)
    end
  end

  local r, g, b = color(skin.GetAccentColor)
  if r then
    local accent = { r, g, b, 1 }
    local page = colors.page
    colors.accent = accent
    colors.btn = copy(accent)
    colors.btnInk = luminance(accent) > 0.5 and copy(DARK_INK) or copy(WHITE)
    -- Selected rows and chips: the accent pulled toward the text's side so it reads on the panel.
    local toward = light and DARK_INK or WHITE
    colors.selInk = mix(accent, toward, light and 0.6 or 0.35)
    colors.chipInk = mix(accent, toward, light and 0.6 or 0.35)
    colors.sel = mix(page, accent, 0.25)
    colors.chip = mix(page, accent, 0.15)
    colors.sel[4], colors.chip[4] = 1, 1
  end
  if type(skin.GetFont) == "function" then
    local ok, path, flag = pcall(skin.GetFont)
    if ok and type(path) == "string" and path ~= "" then
      if type(flag) ~= "string" then flag = "" end
      for _, f in pairs(fonts) do f[1], f[3] = path, flag end
    end
  end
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
  if not def then return false end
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
  if type(S) ~= "table" or def then return end
  skin = S
  def = Theme.copy(BASE)
  if not def then return end
  def.label = "THEME_ELLESMERE"
  def.available = enabled
  paint()
  if not Theme.register(NAME, def) then def = nil return end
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

register()
-- EllesmereUI is an optional dependency so it loads first; should it load later, try again.
ns.Bus.on("addon.loaded", Guard.wrap(register, "EllesmereUI skin"))
