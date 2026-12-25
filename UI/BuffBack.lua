local _, ns = ...

-- The buff back card, after Manners by Sacha (MIT license, github.com/fpsacha/Manners): when
-- somebody's buff landed on you and you know one to give them (Core/Favours.lua), a small card
-- names them and the buff. A click on it, or the "Buff them back" key, targets them, casts it
-- and gives your own target back. Its close button lets the favor go; a right-button drag moves
-- the card (the place is kept).
--
-- Only the game's own secure button may cast a spell from a click, so this card is the addon's
-- one secure frame (SecureActionButtonTemplate, the exception CONTRIBUTING.md names). The game
-- freezes it in a fight: what it shows when combat starts stays until it ends, and then it
-- catches up. Lua 5.1 only.
local BuffBack = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local WIDTH = 240
local ICON = 32
local DEFAULT_TOP = 220    -- below the screen's top, until the player drags the card elsewhere
local TICK_SECONDS = 30    -- how often an owed favor's age is looked at again
local PREVIEW_ICON = 135932

local card        -- { frame, icon, title, text, hint, close }
local shown       -- { favor, gift } on the card now
local preview     -- true while showing the draggable positioning placeholder
local behind      -- something changed in a fight: look again when it ends
local ticker      -- the one timer that looks at an owed favor's age again
local clicksBehind -- the game's key-down setting changed in a fight: apply it when it ends

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function locked() return InCombatLockdown and InCombatLockdown() end

local LOOK_UNITS = { "target", "mouseover" }   -- built once, not per favour looked up
-- The unit token for a favor's giver, when the client has one: your target, the mouse's, or
-- somebody in your group.
local function unitOf(favour)
  for _, unit in ipairs(LOOK_UNITS) do
    if UnitExists(unit) and ns.Comm.fullName(UnitName(unit)) == favour.name then return unit end
  end
  for _, member in ipairs(ns.Comm.roster()) do
    if member.name == favour.name then return member.unit end
  end
  return nil
end

-- What to offer now: an ask for water, a portal or a summon (Core/Services.lua), which will not
-- wait, else the newest owed favor you can give something to. Returns { favor, gift } or
-- { ask }, or nil.
function BuffBack.offer()
  if ns.Services.enabled() then
    local ask = ns.Services.asks()[1]
    if ask then return { ask = ask } end
  end
  if not ns.Favours.enabled() then return nil end
  for _, favour in ipairs(ns.Favours.owed()) do
    local gift = ns.Favours.giftFor(unitOf(favour))
    if gift then return { favour = favour, gift = gift } end
  end
  return nil
end

local function spellIcon(id)
  if ns.Client.has("C_Spell.GetSpellTexture") then
    local ok, icon = pcall(C_Spell.GetSpellTexture, id)
    if ok and icon then return icon end
  end
  if GetSpellTexture then
    local ok, icon = pcall(GetSpellTexture, id)
    if ok then return icon end
  end
  return nil
end

local function hint()
  local key = ns.Client.bindingText("CLICK MummerBuffBack:LeftButton")
  return key and L("BUFF_BACK_HINT_KEY", key) or L.BUFF_BACK_HINT
end

local function layout()
  local pad, gap = Theme.metric("pad"), Theme.metric("gap")
  local inner = WIDTH - 2 * pad - ICON - gap
  local closeSize = card.close.frame:GetWidth()
  card.title:setWidth(inner - closeSize - gap)
  card.text:setWidth(inner)
  card.hint:setWidth(inner)
  card.icon:ClearAllPoints()
  card.icon:SetPoint("TOPLEFT", card.frame, "TOPLEFT", pad, -pad)
  card.icon:SetSize(ICON, ICON)
  card.close.frame:ClearAllPoints()
  card.close.frame:SetPoint("TOPRIGHT", card.frame, "TOPRIGHT", -pad / 2, -pad / 2)
  local x, y = pad + ICON + gap, pad
  for _, label in ipairs({ card.title, card.text, card.hint }) do
    label.frame:ClearAllPoints()
    label.frame:SetPoint("TOPLEFT", card.frame, "TOPLEFT", x, -y)
    y = y + label.frame:GetHeight() + gap / 2
    if label == card.title then y = math.max(y, pad / 2 + closeSize + gap / 2) end
  end
  card.frame:SetSize(WIDTH, math.max(y, pad + ICON) + pad)
end

local function place()
  local at = ns.Store.settings().buffBackAt
  card.frame:ClearAllPoints()
  if at then card.frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", at.x, at.y)
  else card.frame:SetPoint("TOP", UIParent, "TOP", 0, -DEFAULT_TOP) end
end

local function clickButtons()
  local down = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
  return down and "LeftButtonDown" or "LeftButtonUp"
end

local function build()
  card = {}
  local frame = CreateFrame("Button", "MummerBuffBack", UIParent, "SecureActionButtonTemplate")
  card.frame = frame
  card.border = UI.border(frame, "accent", "bg", "bg")
  frame:SetFrameStrata("DIALOG")
  frame:RegisterForClicks(clickButtons())
  frame:RegisterForDrag("RightButton")
  frame:SetMovable(true)
  if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
  frame:SetAttribute("type", "macro")
  frame:Hide()
  script(frame, "PreClick", function()
    if shown and shown.favour then ns.Favours.pressed(shown.favour, shown.gift) end
  end, "BuffBack.press")
  -- An ask is answered by the press: it goes, and the card shows what is next.
  script(frame, "PostClick", function()
    if shown and shown.ask then ns.Services.letGo(shown.ask) end
  end, "BuffBack.answered")
  local dragging = false
  local function endDrag(save)
    if not dragging then return end
    dragging = false
    if not locked() then pcall(frame.StopMovingOrSizing, frame) end
    if save then
      ns.Store.setBuffBackAt(frame:GetCenter())
      if locked() then behind = true else place() end
    end
  end
  card.endDrag = endDrag
  script(frame, "OnDragStart", function()
    if locked() then return end
    dragging = true
    frame:StartMoving()
  end, "BuffBack.drag")
  -- A drag that a fight caught halfway: the place is kept, and the card is set there once it ends.
  script(frame, "OnDragStop", function()
    if dragging then
      endDrag(true)
    else
      if not locked() then pcall(frame.StopMovingOrSizing, frame) end
      ns.Store.setBuffBackAt(frame:GetCenter())
      if locked() then behind = true else place() end
    end
  end, "BuffBack.drop")
  script(frame, "OnHide", function() endDrag(false) end, "BuffBack.hide")
  card.icon = frame:CreateTexture(nil, "ARTWORK")
  card.title = UI.Label(frame, { font = "small", color = "accent", wrap = true })
  card.text = UI.Label(frame, { wrap = true })
  card.hint = UI.Label(frame, { font = "small", color = "muted", wrap = true })
  card.close = UI.IconButton(frame, { glyph = L.GLYPH_CLOSE, tooltip = L.BUFF_BACK_LET_GO_TIP,
    onClick = function()
      if preview then BuffBack.setPreview(false)
      elseif shown and shown.ask then ns.Services.letGo(shown.ask)
      elseif shown then ns.Favours.letGo(shown.favour.id) end
    end })
  UI.Tooltip.attach(frame, L.BUFF_BACK_TIP)
  UI.restyle(function()
    if not card.frame:IsShown() then return end
    if locked() then behind = true else layout() end
  end)
end

local function hide()
  shown = nil
  if card then
    card.frame:SetAttribute("macrotext", nil)
    card.frame:Hide()
  end
end

local ASK_KEYS = { water = "SERVICE_WATER", portal = "SERVICE_PORTAL", summon = "SERVICE_SUMMON" }

local function nameOf(full) return ns.ScenePage.inert(ns.Comm.shortName(full) or full) end

-- The macro, icon and words for what the card offers.
local function wordsFor(entry, hadTarget)
  if entry.ask then
    local ask = entry.ask
    return ns.Services.macro(ask, hadTarget), ask.spellId, L(ASK_KEYS[ask.kind], nameOf(ask.name)),
      L(ask.kind == "water" and "SERVICE_TEXT_WATER" or "SERVICE_TEXT", ask.spell)
  end
  local favour, gift = entry.favour, entry.gift
  return ns.Favours.macro(favour, gift, hadTarget), gift.id, L("BUFF_BACK_TITLE", nameOf(favour.name)),
    favour.buff and L("BUFF_BACK_TEXT", ns.ScenePage.inert(favour.buff), gift.spell) or L("BUFF_BACK_TEXT_PLAIN", gift.spell)
end

local function fill(entry)
  if not card then build() end
  shown = entry
  local macro, icon, title, text = wordsFor(entry, UnitExists("target") and true or false)
  card.frame:SetAttribute("macrotext", macro)
  card.icon:SetTexture(spellIcon(icon))
  card.title:setText(title)
  card.text:setText(text)
  card.hint:setText(hint())
  layout()
  place()
  card.frame:Show()
end

-- Show a draggable placeholder of the buff back card so the player can position it on screen.
function BuffBack.setPreview(on)
  on = on and true or false
  if on == (preview and true or false) then return true end
  if on and locked() then return false, L.BUFF_BACK_PREVIEW_COMBAT end
  preview = on
  if preview then
    if not card then build() end
    shown = nil
    card.frame:SetAttribute("macrotext", nil)
    card.frame:RegisterForDrag("LeftButton", "RightButton")
    card.icon:SetTexture(PREVIEW_ICON)
    card.title:setText(L.BUFF_BACK_PREVIEW_TITLE)
    card.text:setText(L.BUFF_BACK_PREVIEW_TEXT)
    card.hint:setText(L.BUFF_BACK_PREVIEW_HINT)
    layout()
    place()
    card.frame:Show()
  else
    if card and not locked() then card.frame:RegisterForDrag("RightButton") end
    BuffBack.refresh()
  end
  ns.Bus.emit("buffback.preview", preview)
  return true
end

function BuffBack.previewing() return preview and true or false end

function BuffBack.resetPosition()
  ns.Store.setBuffBackAt(nil)
  if card and card.frame:IsShown() then
    if locked() then behind = true else place() end
  end
  ns.Bus.emit("buffback.preview", preview and true or false)
end

-- Show the favor to return now, or hide the card. In a fight nothing changes until it ends.
function BuffBack.refresh()
  if preview then return end
  if locked() then behind = true return end
  behind = false
  local entry = BuffBack.offer()
  if entry then fill(entry) else hide() end
end

function BuffBack.isShown() return card ~= nil and card.frame:IsShown() end

-- The card's parts and what it shows, or nil before it was first shown (for tests).
function BuffBack.parts() return card, shown end

ns.Bus.on("store.changed", function(what) if what == "favours" then BuffBack.refresh() end end)
ns.Bus.on("services.changed", function() BuffBack.refresh() end)
ns.Bus.on("settings.changed", function(what)
  if what == "buffBack" or what == "blessings" or what == "services" then BuffBack.refresh() end
end)
ns.Client.listen("PLAYER_TARGET_CHANGED", function() if shown or behind then BuffBack.refresh() end end)
-- The game's "cast on key down" setting decides which half of a click casts.
local function applyClicks()
  if not card then return end
  if locked() then clicksBehind = true return end
  clicksBehind = false
  card.frame:RegisterForClicks(clickButtons())
end

ns.Client.listen("CVAR_UPDATE", function(name)
  if ns.Client.readString(name) == "ActionButtonUseKeyDown" then applyClicks() end
end)
ns.Client.listen("PLAYER_REGEN_DISABLED", function()
  if card and card.endDrag then card.endDrag(true) end
  if preview then
    preview = false
    behind = true
    ns.Bus.emit("buffback.preview", false)
  end
end)
ns.Client.listen("PLAYER_REGEN_ENABLED", function()
  if clicksBehind then applyClicks() end
  if card and not preview then card.frame:RegisterForDrag("RightButton") end
  if behind then BuffBack.refresh() end
end)
ns.Client.listen("PLAYER_ENTERING_WORLD", function()
  BuffBack.refresh()
  if not ticker then ticker = ns.Client.every(TICK_SECONDS, function() if shown then BuffBack.refresh() end end) end
end)

ns.BuffBack = BuffBack
