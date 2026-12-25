local _, ns = ...

-- Modern Dark: layered dark-slate surfaces, soft hairlines, and one mint accent.
-- Also the base the EllesmereUI skin recolors.
local FONT = "Fonts\\ARIALN.TTF"
local side = { 0.075, 0.095, 0.12, 1 }
local accent = { 0.31, 0.82, 0.71, 1 }
local selInk = { 0.94, 0.97, 0.99, 1 }
local ink = { 0.90, 0.93, 0.95, 1 }

ns.Theme.register("modern", {
  label = "THEME_MODERN",
  colors = {
    bg = { 0.06, 0.08, 0.10, 1 }, page = { 0.06, 0.08, 0.10, 1 }, side = side,
    title = side, titleInk = { 0.95, 0.97, 0.99, 1 },
    ink = ink, muted = { 0.52, 0.57, 0.63, 1 }, accent = accent, line = { 0.20, 0.25, 0.30, 0.55 },
    stripe = { 1, 1, 1, 0.03 }, sel = { 0.11, 0.18, 0.20, 1 }, selInk = selInk,
    chip = { 0.11, 0.18, 0.20, 1 }, chipInk = { 0.50, 0.94, 0.84, 1 },
    btn = accent, btnInk = { 0.04, 0.10, 0.08, 1 }, btnPlain = { 0.12, 0.15, 0.19, 1 }, btnPlainInk = ink,
    danger = { 0.92, 0.38, 0.38, 1 }, ok = { 0.29, 0.84, 0.56, 1 }, shadow = { 0, 0, 0, 0.7 },
    toggleOff = { 0.16, 0.20, 0.25, 0.95 }, segBg = { 0.08, 0.10, 0.13, 0.98 },
    cardBg = { 0.095, 0.12, 0.15, 1 }, badgeBg = { 0.12, 0.15, 0.19, 1 },
  },
  fonts = {
    head = { FONT, 16, "" },
    body = { FONT, 12, "" },
    small = { FONT, 10, "" },
  },
  textures = { bg = false, page = false, side = false, title = false, button = false, edge = false },
  metrics = { pad = 12, gap = 6, row = 22, edge = 1, titleBar = 48,
              toggleW = 40, toggleH = 20, segH = 28, cardW = 148, cardH = 104, cardStage = 54 },
})
