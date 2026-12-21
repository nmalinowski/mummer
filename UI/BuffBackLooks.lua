local _, ns = ...

-- Looks for the buff back card, after the looks of Manners' prompt (Manners by Sacha, MIT
-- licence): the same thirty names, drawn here in code (a ground, an edge, a stripe at the left and
-- the colours of the three lines) rather than with Manners' paintings. "theme" (the default)
-- follows Mummer's theme. Each look's name is LOOK_<KEY>. Lua 5.1 only.
local Looks = {}

-- key, ground, edge, stripe, title, text, hint (hex RGB), ground opacity, edge thickness.
local LIST = {
  { "plain", "1c1c1c", "5a5a5a", "8a8a8a", "e0e0e0", "ffffff", "a0a0a0", 0.92, 1 },
  { "minimal", "000000", "000000", "ffd100", "ffd100", "ffffff", "b0b0b0", 0.55, 0 },
  { "glass", "a8c8e0", "e8f4ff", "ffffff", "ffffff", "ffffff", "dfefff", 0.35, 1 },
  { "framed", "2a2118", "c8a464", "c8a464", "f0d898", "f4ecd8", "bfa880", 0.95, 3 },
  { "luxe", "140f0a", "d4af37", "d4af37", "f5d77a", "fff6dc", "c8b07a", 0.95, 2 },
  { "toast", "262626", "3c3c3c", "4fa3ff", "4fa3ff", "ffffff", "9a9a9a", 0.95, 1 },
  { "arcane", "1a0f33", "a66bff", "e0b3ff", "e0b3ff", "f2e6ff", "b399d9", 0.94, 2 },
  { "ribbon", "4a0f14", "e0b050", "e0b050", "ffd98a", "fff0e0", "d9a8a0", 0.95, 2 },
  { "letter", "efe2c0", "8a6a3a", "8a3a2a", "5a2a10", "2a1a0a", "6a5030", 0.98, 1 },
  { "leather", "3a2414", "7a5230", "b07a48", "e8c08a", "f4e4cc", "b89a78", 0.97, 3 },
  { "forge", "1e1a18", "ff7a1a", "ff7a1a", "ffb066", "ffeedd", "c09070", 0.96, 2 },
  { "archmage", "0d1a3a", "6fa8ff", "c0d8ff", "c0d8ff", "ffffff", "8aa8d8", 0.95, 2 },
  { "lightbringer", "2a2410", "ffe08a", "fff2c0", "fff2c0", "ffffff", "d8c890", 0.95, 2 },
  { "fel", "0f1a0a", "5aff3a", "5aff3a", "9aff7a", "e8ffe0", "8ac878", 0.95, 2 },
  { "wild", "142410", "7ab04a", "c8a050", "c8e0a0", "f0f8e0", "a0b888", 0.95, 2 },
  { "stormcaller", "0f1a2a", "48d0ff", "ffffff", "9ae8ff", "f0fbff", "88b8d0", 0.95, 2 },
  { "ebon", "0a0f14", "6ab0d0", "b0e0f0", "b0e0f0", "e8f6ff", "7898a8", 0.96, 2 },
  { "warchief", "2a0a08", "b02010", "e0a020", "ffcc55", "fff0dd", "c89880", 0.96, 3 },
  { "gearworks", "222428", "b08a48", "8ab0c8", "e8c888", "f0f0f0", "a8a8a8", 0.96, 3 },
  { "frost", "0f2030", "a8e0ff", "e8f8ff", "d0f0ff", "ffffff", "98c0d8", 0.94, 2 },
  { "firemage", "2a0f08", "ff5a1a", "ffb02a", "ffb066", "fff0e0", "d09870", 0.95, 2 },
  { "priest", "f4f4f0", "c8c8c0", "e8d070", "806010", "202020", "707068", 0.96, 1 },
  { "rogue", "1a1a10", "fff569", "fff569", "fff569", "f0f0e8", "a8a890", 0.95, 1 },
  { "monk", "0f2a20", "00ff98", "00ff98", "7affc8", "e8fff6", "88c8b0", 0.95, 2 },
  { "demonhunter", "1a0a24", "a330c9", "6aff3a", "d080ff", "f4e8ff", "a888b8", 0.95, 2 },
  { "evoker", "0a201e", "33937f", "d0a040", "70d8c0", "e8fffa", "88b8b0", 0.95, 2 },
  { "ghost", "e8f0ff", "ffffff", "ffffff", "ffffff", "ffffff", "e0e8ff", 0.18, 1 },
  { "hairline", "000000", "ffffff", "ffffff", "ffffff", "ffffff", "d0d0d0", 0.70, 1 },
  { "pill", "303438", "505860", "70b8ff", "a8d4ff", "ffffff", "a0a8b0", 0.90, 1 },
  { "slate", "2c3036", "4a5058", "8a96a4", "d0d8e0", "f0f4f8", "9aa4b0", 0.95, 2 },
}

Looks.THEME = "theme"

local function rgb(hex)
  local r, g, b = hex:match("^(%x%x)(%x%x)(%x%x)$")
  return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255
end

local byKey, keys = {}, {}
for _, row in ipairs(LIST) do
  local look = { key = row[1], ground = { rgb(row[2]) }, edge = { rgb(row[3]) }, stripe = { rgb(row[4]) },
    title = { rgb(row[5]) }, text = { rgb(row[6]) }, hint = { rgb(row[7]) }, alpha = row[8], thickness = row[9] }
  byKey[look.key] = look
  keys[#keys + 1] = look.key
end

-- Every look's key, in the picker's order.
function Looks.keys() return keys end

-- The look with this key, or nil (the theme's own colours).
function Looks.get(key) return byKey[key] end

-- The look picked for the card, or nil to follow the theme.
function Looks.current() return byKey[ns.Store.settings().buffBackLook] end

function Looks.name(key)
  if key == Looks.THEME then return ns.L.LOOK_THEME end
  return ns.L["LOOK_" .. key:upper()]
end

-- Lay a look over a card built with the theme's colours: { frame, border, stripe, title, text,
-- hint }. With no look, the theme's own colours come back.
local function themed(card)
  if card.stripe then card.stripe:Hide() end
  for _, side in ipairs({ "top", "bottom", "left", "right" }) do
    if card.border[side] then card.border[side]:Show() end
  end
  card.border:paint()
  for _, label in ipairs({ card.title, card.text, card.hint }) do label:setColor(label.color) end
end

function Looks.apply(card, look)
  if not look then return themed(card) end
  local border = card.border
  local g, e = look.ground, look.edge
  if border.bg then ns.UI.fill(border.bg, g[1], g[2], g[3], look.alpha) end
  for _, side in ipairs({ "top", "bottom", "left", "right" }) do
    local tex = border[side]
    if tex then
      if look.thickness > 0 then ns.UI.fill(tex, e[1], e[2], e[3], 1); tex:Show() else tex:Hide() end
    end
  end
  if card.stripe then
    local s = look.stripe
    ns.UI.fill(card.stripe, s[1], s[2], s[3], 1)
    card.stripe:Show()
  end
  card.title.fontString:SetTextColor(look.title[1], look.title[2], look.title[3], 1)
  card.text.fontString:SetTextColor(look.text[1], look.text[2], look.text[3], 1)
  card.hint.fontString:SetTextColor(look.hint[1], look.hint[2], look.hint[3], 1)
end

ns.BuffBackLooks = Looks
