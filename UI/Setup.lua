local _, ns = ...

-- First-run setup: a small dialog that asks for the three choices that shape a new voice most, a
-- personality, a dialect and the key that holds the wheel open. It shows the first time the window
-- opens on an account that has not seen it, and again on /mum setup. Done saves the choices, Skip
-- saves none; either way it does not come back by itself. Built on first use. Lua 5.1 only.
local Setup = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local WIDTH = 360
local FIELD_W = 200

local d   -- { frame, title, intro, personality, dialect, key, done, skip, ... }

local function personalityOptions()
  local options = { { value = "none", text = L.SETTINGS_PERSONALITY_NONE } }
  for _, key in ipairs(ns.Personality.list()) do
    options[#options + 1] = { value = key, text = ns.Personality.label(key) or key }
  end
  return options
end

-- The voice's own dialect is offered too, by the name the player gave it, so a voice that speaks
-- it does not show an empty box.
local function dialectOptions()
  local options = {}
  local voice = ns.Store.ready() and ns.Store.voice()
  local own = voice and voice.dialectCustomName
  if voice and voice.dialect == "custom" and (own == nil or own == "") then own = L.DIALECT_custom end
  for _, item in ipairs(ns.Dialect.list(own)) do options[#options + 1] = { value = item.name, text = item.label } end
  return options
end

local function keyText()
  local key = ns.Client.bindingText("MUMMER_WHEEL")
  return key and L("SETUP_KEY_NOW", key) or L.SETUP_KEY_NONE
end

local function layout()
  local pad, gap, row = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  local inner = WIDTH - 2 * pad
  d.title:setWidth(inner)
  d.intro:setWidth(inner)
  d.keyNow:setWidth(inner - FIELD_W - gap)
  local y = pad
  local function put(f, h)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", d.frame, "TOPLEFT", pad, -y)
    y = y + (h or f:GetHeight()) + gap
  end
  put(d.title.frame)
  put(d.intro.frame)
  for _, field in ipairs({ { d.personalityLabel, d.personality }, { d.dialectLabel, d.dialect }, { d.keyNow, d.key } }) do
    local label, widget = field[1], field[2]
    label.frame:ClearAllPoints()
    label.frame:SetPoint("LEFT", d.frame, "TOPLEFT", pad, -(y + row / 2))
    widget.frame:ClearAllPoints()
    widget.frame:SetPoint("TOPRIGHT", d.frame, "TOPRIGHT", -pad, -y)
    widget.frame:SetWidth(FIELD_W)
    y = y + row + gap
  end
  y = y + gap
  d.done.frame:ClearAllPoints()
  d.done.frame:SetPoint("TOPRIGHT", d.frame, "TOPRIGHT", -pad, -y)
  d.skip.frame:ClearAllPoints()
  d.skip.frame:SetPoint("TOPRIGHT", d.done.frame, "TOPLEFT", -gap, 0)
  y = y + row + pad
  d.frame:SetSize(WIDTH, y)
end

local function finish(save)
  if save then
    local voice = ns.Store.voice()
    if d.dialect.value ~= voice.dialect then ns.Store.updateVoice(voice.key, { dialect = d.dialect.value }) end
    if d.personality.value ~= voice.personality then
      ns.Personality.choose(d.personality.value ~= "none" and d.personality.value or nil)
    end
  end
  ns.Store.setSetting("setupDone", true)
  -- A new account has no release to catch up on: the What's new note is for updates.
  if ns.News and ns.Store.settings().newsSeen == "" then ns.Store.setSetting("newsSeen", ns.News.VERSION) end
  d.frame:Hide()
end

local function build()
  d = {}
  local f = CreateFrame("Frame", "MummerSetup", UIParent)
  d.frame = f
  d.border = UI.border(f, "accent", "bg", "bg")
  f:SetFrameStrata("DIALOG")
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
  f:EnableMouse(true)
  if f.SetClampedToScreen then f:SetClampedToScreen(true) end
  f:Hide()
  d.title = UI.Label(f, { text = L.SETUP_TITLE, font = "head", color = "accent", wrap = true })
  d.intro = UI.Label(f, { text = L.SETUP_INTRO, wrap = true })
  d.personalityLabel = UI.Label(f, { text = L.SETTINGS_PERSONALITY })
  d.personality = UI.Dropdown(f, { width = FIELD_W, options = personalityOptions, tooltip = L.SETTINGS_PERSONALITY_TIP })
  d.dialectLabel = UI.Label(f, { text = L.SETUP_DIALECT })
  d.dialect = UI.Dropdown(f, { width = FIELD_W, options = dialectOptions, tooltip = L.SETUP_DIALECT_TIP })
  d.keyNow = UI.Label(f, { text = "", wrap = true })
  -- Choosing the key happens in the Wheel view, where the key press is caught; the choices made
  -- here are saved first.
  d.key = UI.Button(f, { text = L.SETUP_KEY, width = FIELD_W, tooltip = L.SETUP_KEY_TIP, onClick = function()
    finish(true)
    ns.WheelView.chooseKey()
  end })
  d.done = UI.Button(f, { text = L.SETUP_DONE, kind = "primary", onClick = function() finish(true) end })
  d.skip = UI.Button(f, { text = L.SETUP_SKIP, kind = "plain", tooltip = L.SETUP_SKIP_TIP, onClick = function() finish(false) end })
  UI.onEscape(f, function() finish(false) end)
  UI.restyle(function() if d.frame:IsShown() then layout() end end)
end

function Setup.open()
  if not ns.Store.ready() then return false end
  if not d then build() end
  local voice = ns.Store.voice()
  d.personality:set(voice.personality or "none")
  d.dialect:set(voice.dialect or "none")
  d.keyNow:setText(keyText())
  layout()
  d.frame:Show()
  d.frame:Raise()
  return true
end

function Setup.isOpen() return d ~= nil and d.frame:IsShown() end

-- The dialog's parts, or nil before it was first opened (for tests).
function Setup.parts() return d end

-- The first time the window opens on an account that has not been set up.
function Setup.maybeOpen()
  if ns.Store.ready() and not ns.Store.settings().setupDone and not Setup.isOpen() then Setup.open() end
end

ns.Setup = Setup
