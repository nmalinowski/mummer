local _, ns = ...

-- The waiting line card: while a line waits for a key press or a click (Prime), a small card shows
-- what it says. A click on the card says it now, its close button drops it, and a drag moves the
-- card (the place is kept). Under the hint, the seconds left before the line is dropped unsaid; they
-- stand still while the mouse rests on the card or a box has the keyboard (Prime.kept). The Look
-- settings can turn it off; the chat note stays either way.
-- Built on first use. Lua 5.1 only.
local PrimeCard = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local WIDTH = 260
local TEXT_MAX = 120   -- bytes of the line shown; the rest is cut with "..."

local card    -- { frame, title, text, hint, left, close, kept }

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function shorten(text)
  text = tostring(text or "")
  if #text <= TEXT_MAX then return text end
  return ns.Schema.cut(text, TEXT_MAX) .. "..."
end

local function hint()
  if ns.Store.settings().speakKey then
    local key = ns.Client.bindingText("MUMMER_SPEAK")
    return key and L("PRIME_CARD_HINT_KEY", key) or L.PRIME_CARD_HINT_SPEAK
  end
  return L.PRIME_CARD_HINT
end

local function leftText(seconds, kept)
  seconds = seconds or ns.Prime.left() or 0
  return kept and L("PRIME_CARD_KEPT", seconds) or L("PRIME_CARD_LEFT", seconds)
end

local function layout()
  local pad, gap = Theme.metric("pad"), Theme.metric("gap")
  local w = WIDTH - 2 * pad
  card.title:setWidth(w - Theme.metric("row") - gap)
  card.text:setWidth(w)
  card.hint:setWidth(w)
  card.left:setWidth(w)
  card.title.frame:ClearAllPoints()
  card.title.frame:SetPoint("TOPLEFT", card.frame, "TOPLEFT", pad, -pad)
  card.close.frame:ClearAllPoints()
  card.close.frame:SetPoint("TOPRIGHT", card.frame, "TOPRIGHT", -pad / 2, -pad / 2)
  local y = pad + card.title.frame:GetHeight() + gap
  card.text.frame:ClearAllPoints()
  card.text.frame:SetPoint("TOPLEFT", card.frame, "TOPLEFT", pad, -y)
  y = y + card.text.frame:GetHeight() + gap
  card.hint.frame:ClearAllPoints()
  card.hint.frame:SetPoint("TOPLEFT", card.frame, "TOPLEFT", pad, -y)
  y = y + card.hint.frame:GetHeight() + gap
  card.left.frame:ClearAllPoints()
  card.left.frame:SetPoint("TOPLEFT", card.frame, "TOPLEFT", pad, -y)
  y = y + card.left.frame:GetHeight() + pad
  card.frame:SetSize(WIDTH, y)
end

local function place()
  local at = ns.Store.settings().primeCardAt
  card.frame:ClearAllPoints()
  if at then card.frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", at.x, at.y)
  else card.frame:SetPoint("TOP", UIParent, "TOP", 0, -140) end
end

local function build()
  card = {}
  local f = CreateFrame("Button", "MummerPrimeCard", UIParent)
  card.frame = f
  card.border = UI.border(f, "accent", "bg", "bg")
  f:SetFrameStrata("DIALOG")
  f:EnableMouse(true)
  f:RegisterForClicks("LeftButtonUp")
  f:SetMovable(true)
  if f.SetClampedToScreen then f:SetClampedToScreen(true) end
  f:Hide()
  -- Pressed and moved, the card follows the mouse; let go, it stays there (and says nothing).
  script(f, "OnMouseDown", function(_, button)
    if button ~= "LeftButton" then return end
    card.from = { f:GetCenter() }
    f:StartMoving()
  end, "PrimeCard.drag")
  script(f, "OnMouseUp", function()
    f:StopMovingOrSizing()
    local x, y = f:GetCenter()
    local from = card.from or {}
    card.from = nil
    card.moved = x and from[1] and (math.abs(x - from[1]) > 3 or math.abs(y - from[2]) > 3) or false
    if card.moved then ns.Store.setPrimeCardAt(x, y) end
    place()
  end, "PrimeCard.drop")
  -- A click is a key press as far as the game is concerned: the line can go from here.
  script(f, "OnClick", function()
    if card.moved then card.moved = false return end
    ns.Prime.flush()
  end, "PrimeCard.say")
  card.title = UI.Label(f, { font = "small", color = "accent", wrap = true })
  card.text = UI.Label(f, { wrap = true })
  card.hint = UI.Label(f, { font = "small", color = "muted", wrap = true })
  card.left = UI.Label(f, { font = "small", color = "muted", wrap = true })
  card.close = UI.IconButton(f, { glyph = L.GLYPH_CLOSE, tooltip = L.PRIME_CARD_DROP_TIP,
    onClick = function() ns.Prime.clear() end })
  UI.Tooltip.attach(f, L.PRIME_CARD_TIP)
  UI.restyle(function() if card.frame:IsShown() then layout() end end)
end

function PrimeCard.show(text, sceneName)
  if ns.Store.settings().primeCard == false then return end
  if not card then build() end
  card.title:setText(sceneName and L("PRIME_CARD_TITLE", ns.ScenePage.inert(sceneName)) or L.PRIME_CARD_TITLE_PLAIN)
  card.text:setText(text and text ~= "" and ns.ScenePage.inert(shorten(text)) or L.PRIME_CARD_EMOTE)
  card.hint:setText(hint())
  card.kept = ns.Prime.kept() and true or false
  card.left:setText(leftText(nil, card.kept))
  layout()
  place()
  card.frame:Show()
end

function PrimeCard.hide()
  if card and card.frame:IsShown() then card.frame:Hide() end
end

function PrimeCard.isShown() return card ~= nil and card.frame:IsShown() end

-- Whether the mouse rests on the card (it keeps the waiting line's time standing still).
function PrimeCard.hovered()
  if not (card and card.frame:IsShown() and card.frame.IsMouseOver) then return false end
  return card.frame:IsMouseOver() and true or false
end

-- The card's parts, or nil before it was first shown (for tests).
function PrimeCard.parts() return card end

ns.Bus.on("prime.held", function(text, sceneName) PrimeCard.show(text, sceneName) end)
ns.Bus.on("prime.gone", function() PrimeCard.hide() end)
ns.Bus.on("prime.tick", function(seconds, kept)
  if not (card and card.frame:IsShown()) then return end
  card.left:setText(leftText(seconds, kept))
  -- The paused wording is longer and may wrap: the card grows or shrinks to fit when it changes.
  if (kept and true or false) ~= card.kept then card.kept = kept and true or false; layout() end
end)
ns.Bus.on("settings.changed", function(what)
  if what ~= "primeCard" then return end
  if ns.Store.settings().primeCard == false then PrimeCard.hide()
  elseif ns.Prime.pending() then PrimeCard.show(ns.Prime.waiting()) end
end)

ns.PrimeCard = PrimeCard
