local _, ns = ...

-- Modern Dark: flat panels and one accent. Also the base the EllesmereUI skin recolors.
local FONT = "Fonts\\ARIALN.TTF"
local side = { 0.08, 0.08, 0.10, 1 }
local accent = { 0.31, 0.82, 0.71, 1 }
local selInk = { 0.50, 0.94, 0.84, 1 }
local ink = { 0.89, 0.89, 0.91, 1 }

ns.Theme.register("modern", {
  label = "THEME_MODERN",
  colors = {
    bg = { 0.09, 0.09, 0.11, 1 }, page = { 0.11, 0.11, 0.13, 1 }, side = side,
    title = side, titleInk = { 1, 1, 1, 1 },
    ink = ink, muted = { 0.50, 0.51, 0.56, 1 }, accent = accent, line = { 0.20, 0.20, 0.25, 1 },
    stripe = { 1, 1, 1, 0.03 }, sel = { 0.14, 0.23, 0.22, 1 }, selInk = selInk,
    chip = { 0.13, 0.20, 0.23, 1 }, chipInk = selInk,
    btn = accent, btnInk = { 0.05, 0.10, 0.09, 1 }, btnPlain = { 0.17, 0.18, 0.22, 1 }, btnPlainInk = ink,
    danger = { 0.90, 0.36, 0.36, 1 }, ok = { 0.35, 0.76, 0.42, 1 }, shadow = { 0, 0, 0, 0.7 },
    toggleOff = { 0.27, 0.27, 0.27, 0.65 }, segBg = { 0.125, 0.125, 0.137, 0.95 },
    cardBg = { 0.13, 0.14, 0.17, 1 }, badgeBg = { 0.16, 0.17, 0.21, 1 },
  },
  fonts = {
    head = { FONT, 16, "" },
    body = { FONT, 12, "" },
    small = { FONT, 10, "" },
  },
  textures = { bg = false, page = false, side = false, title = false, button = false, edge = false },
  metrics = { pad = 12, gap = 6, row = 22, edge = 1, titleBar = 30,
              toggleW = 40, toggleH = 20, segH = 28, cardW = 148, cardH = 104, cardStage = 54 },
})
