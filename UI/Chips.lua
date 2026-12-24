local _, ns = ...

-- Variables in a line, as the player sees them. A wrapping font string cannot hold real chip frames,
-- so a chip is the variable's label in the theme's chip ink, in thin brackets, inside the text; a
-- variable the addon does not know stays as typed, in the danger color.
local Chips = {}
local L = ns.L

-- A color token as the six hex digits of a |c color code.
local function hex(colorKey)
  local r, g, b = ns.Theme.color(colorKey)
  local function byte(channel)
    local value = math.floor((tonumber(channel) or 0) * 255 + 0.5)
    if value < 0 then value = 0 elseif value > 255 then value = 255 end
    return value
  end
  return string.format("%02x%02x%02x", byte(r), byte(g), byte(b))
end

-- Every "|" doubled, so the client draws it and never reads it as the start of an escape sequence.
local function inert(text)
  return (tostring(text):gsub("|", "||"))
end

-- The line text for showing: each known {key} as its colored label, each unknown one marked, and
-- the player's own text drawn exactly as typed (no color, link or texture code in it takes effect).
function Chips.display(text)
  if text == nil then return "" end
  local parts = {}
  for _, piece in ipairs(ns.Variables.tokens(text)) do
    if piece.var and piece.known then
      parts[#parts + 1] = L("CHIP", hex("chipInk"), inert(L["VAR_" .. (piece.key or piece.var)]))
    elseif piece.var then
      parts[#parts + 1] = L("CHIP_UNKNOWN", hex("danger"), inert(piece.var))
    else
      parts[#parts + 1] = inert(piece.text)
    end
  end
  return table.concat(parts)
end

-- Open a menu of every variable under anchor, grouped under headings in the registry's order; a
-- choice calls onPick("{key}"). Returns what UI.Menu.open does.
function Chips.menu(anchor, onPick)
  local items, groups, byGroup = {}, {}, {}
  for _, var in ipairs(ns.Variables.list()) do
    if not byGroup[var.group] then
      byGroup[var.group] = {}
      groups[#groups + 1] = var.group
    end
    local list = byGroup[var.group]
    list[#list + 1] = var
  end
  for _, group in ipairs(groups) do
    items[#items + 1] = { text = group, header = true }
    for _, var in ipairs(byGroup[group]) do
      local token = "{" .. var.key .. "}"
      items[#items + 1] = { text = var.label, onClick = function() if onPick then onPick(token) end end }
    end
  end
  return ns.UI.Menu.open(anchor, items)
end

ns.Chips = Chips
