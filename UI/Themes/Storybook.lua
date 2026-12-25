local _, ns = ...

-- Storybook: parchment, ink and a burgundy spine. The default look.
local PARCHMENT = "Interface\\AddOns\\Mummer\\Media\\parchment"
local accent = { 0.54, 0.16, 0.09, 1 }
local selInk = { 0.96, 0.92, 0.82, 1 }
local ink = { 0.23, 0.16, 0.10, 1 }

ns.Theme.register("storybook", {
  label = "THEME_STORYBOOK",
  colors = {
    bg = { 0.91, 0.86, 0.75, 1 }, page = { 0.95, 0.91, 0.81, 1 }, side = { 0.86, 0.80, 0.66, 1 },
    title = { 0.29, 0.13, 0.08, 1 }, titleInk = { 0.95, 0.87, 0.71, 1 },
    ink = ink, muted = { 0.50, 0.42, 0.31, 1 }, accent = accent, line = { 0.72, 0.61, 0.43, 1 },
    stripe = { 0, 0, 0, 0.04 }, sel = { 0.48, 0.16, 0.09, 1 }, selInk = selInk,
    chip = { 0.97, 0.94, 0.85, 1 }, chipInk = { 0.48, 0.16, 0.09, 1 },
    btn = accent, btnInk = selInk, btnPlain = { 0.83, 0.76, 0.61, 1 }, btnPlainInk = ink,
    danger = { 0.60, 0.10, 0.10, 1 }, ok = { 0.25, 0.45, 0.20, 1 }, shadow = { 0, 0, 0, 0.55 },
    toggleOff = { 0.45, 0.38, 0.27, 0.65 }, segBg = { 0.83, 0.76, 0.61, 0.95 },
    cardBg = { 0.92, 0.88, 0.78, 1 }, badgeBg = { 0.84, 0.78, 0.64, 1 },
  },
  fonts = {
    head = { "Fonts\\MORPHEUS.TTF", 18, "" },
    body = { "Fonts\\FRIZQT__.TTF", 12, "" },
    small = { "Fonts\\FRIZQT__.TTF", 10, "" },
  },
  textures = { bg = PARCHMENT, page = PARCHMENT, side = false, title = false, button = false, edge = false },
  metrics = { pad = 12, gap = 6, row = 22, edge = 3, titleBar = 30,
              toggleW = 40, toggleH = 20, segH = 28, cardW = 148, cardH = 104, cardStage = 54 },
})
