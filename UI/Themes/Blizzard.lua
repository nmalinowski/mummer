local _, ns = ...

-- Blizzard: the game's gold on dark, with the dialog background every client ships.
local FONT = "Fonts\\FRIZQT__.TTF"
local gold = { 1, 0.82, 0, 1 }

ns.Theme.register("blizzard", {
  label = "THEME_BLIZZARD",
  colors = {
    bg = { 0.10, 0.08, 0.06, 1 }, page = { 0.07, 0.05, 0.04, 1 }, side = { 0.12, 0.09, 0.07, 1 },
    title = { 0.23, 0.16, 0.09, 1 }, titleInk = gold,
    ink = { 0.95, 0.90, 0.79, 1 }, muted = { 0.63, 0.56, 0.42, 1 }, accent = gold, line = { 0.35, 0.29, 0.18, 1 },
    stripe = { 1, 1, 1, 0.03 }, sel = { 0.42, 0.06, 0.06, 1 }, selInk = gold,
    chip = { 0.16, 0.13, 0.06, 1 }, chipInk = gold,
    btn = { 0.54, 0.08, 0.08, 1 }, btnInk = gold, btnPlain = { 0.23, 0.16, 0.09, 1 }, btnPlainInk = gold,
    danger = { 1, 0.25, 0.25, 1 }, ok = { 0.25, 0.85, 0.25, 1 }, shadow = { 0, 0, 0, 0.7 },
    toggleOff = { 0.27, 0.27, 0.27, 0.65 }, segBg = { 0.13, 0.11, 0.09, 0.95 },
    cardBg = { 0.11, 0.09, 0.07, 1 }, badgeBg = { 0.17, 0.13, 0.08, 1 },
  },
  fonts = {
    head = { FONT, 16, "" },
    body = { FONT, 12, "" },
    small = { FONT, 10, "" },
  },
  textures = {
    bg = "Interface\\DialogFrame\\UI-DialogBox-Background",
    page = false, side = false, title = false, button = false, edge = false,
  },
  -- The game's own art is drawn in its own colors.
  untinted = { bg = true },
  metrics = { pad = 12, gap = 6, row = 22, edge = 2, titleBar = 30,
              toggleW = 40, toggleH = 20, segH = 28, cardW = 148, cardH = 104, cardStage = 54 },
})
