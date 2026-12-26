local _, ns = ...

-- First-run setup: a small dialog that asks for the three choices that shape a new voice most, a
-- personality, a dialect and the key that holds the wheel open. It shows the first time the window
-- opens on an account that has not seen it, and again on /mum setup. Done saves the choices, Skip
-- saves none; either way it does not come back by itself. Built on first use.
local Setup = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local WIDTH = 360
local FIELD_W = 200
local RAISE = 80   -- the dialog sits this far above the screen's middle

local dialog   -- { frame, title, intro, personality, dialect, key, done, skip, ... }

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
  local labelW = inner - FIELD_W - gap
  dialog.title:setWidth(inner)
  dialog.intro:setWidth(inner)
  dialog.personalityLabel:setWidth(labelW)
  dialog.dialectLabel:setWidth(labelW)
  dialog.keyNow:setWidth(labelW)
  local y = pad
  local function put(part)
    part:ClearAllPoints()
    part:SetPoint("TOPLEFT", dialog.frame, "TOPLEFT", pad, -y)
    y = y + part:GetHeight() + gap
  end
  put(dialog.title.frame)
  put(dialog.intro.frame)
  local fields = { { dialog.personalityLabel, dialog.personality }, { dialog.dialectLabel, dialog.dialect },
                   { dialog.keyNow, dialog.key } }
  for _, field in ipairs(fields) do
    local label, widget = field[1], field[2]
    local step = math.max(row, label.frame:GetHeight())
    label.frame:ClearAllPoints()
    label.frame:SetPoint("LEFT", dialog.frame, "TOPLEFT", pad, -(y + step / 2))
    widget.frame:ClearAllPoints()
    widget.frame:SetPoint("RIGHT", dialog.frame, "TOPRIGHT", -pad, -(y + step / 2))
    widget.frame:SetWidth(FIELD_W)
    y = y + step + gap
  end
  y = y + gap
  dialog.done.frame:ClearAllPoints()
  dialog.done.frame:SetPoint("TOPRIGHT", dialog.frame, "TOPRIGHT", -pad, -y)
  dialog.skip.frame:ClearAllPoints()
  dialog.skip.frame:SetPoint("TOPRIGHT", dialog.done.frame, "TOPLEFT", -gap, 0)
  y = y + row + pad
  dialog.frame:SetSize(WIDTH, y)
end

local finishing = false
local function finish(save)
  if finishing then return end
  finishing = true
  if save then
    local voice = ns.Store.voice()
    if dialog.dialect.value ~= voice.dialect then ns.Store.updateVoice(voice.key, { dialect = dialog.dialect.value }) end
    if dialog.personality.value ~= voice.personality then
      ns.Personality.choose(dialog.personality.value ~= "none" and dialog.personality.value or nil)
    end
  end
  ns.Store.setSetting("setupDone", true)
  -- A new account has no release to catch up on: the What's new note is for updates.
  if ns.News and ns.Store.settings().newsSeen == "" then ns.Store.setSetting("newsSeen", ns.News.VERSION) end
  dialog.frame:Hide()
  finishing = false
end

local function build()
  dialog = {}
  local frame = CreateFrame("Frame", "MummerSetup", UIParent)
  dialog.frame = frame
  dialog.border = UI.border(frame, "accent", "bg", "bg")
  frame:SetFrameStrata("DIALOG")
  frame:SetPoint("CENTER", UIParent, "CENTER", 0, RAISE)
  frame:EnableMouse(true)
  if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
  frame:Hide()
  dialog.title = UI.Label(frame, { text = L.SETUP_TITLE, font = "head", color = "accent", wrap = true })
  dialog.intro = UI.Label(frame, { text = L.SETUP_INTRO, wrap = true })
  dialog.personalityLabel = UI.Label(frame, { text = L.SETTINGS_PERSONALITY })
  dialog.personality = UI.Dropdown(frame, { width = FIELD_W, options = personalityOptions,
                                            tooltip = L.SETTINGS_PERSONALITY_TIP })
  dialog.dialectLabel = UI.Label(frame, { text = L.SETUP_DIALECT })
  dialog.dialect = UI.Dropdown(frame, { width = FIELD_W, options = dialectOptions, tooltip = L.SETUP_DIALECT_TIP })
  dialog.keyNow = UI.Label(frame, { text = "", wrap = true })
  -- Choosing the key happens in the Wheel view, where the key press is caught; the choices made
  -- here are saved first.
  dialog.key = UI.Button(frame, { text = L.SETUP_KEY, width = FIELD_W, tooltip = L.SETUP_KEY_TIP, onClick = function()
    finish(true)
    ns.WheelView.chooseKey()
  end })
  dialog.done = UI.Button(frame, { text = L.SETUP_DONE, kind = "primary", onClick = function() finish(true) end })
  dialog.skip = UI.Button(frame, { text = L.SETUP_SKIP, kind = "plain", tooltip = L.SETUP_SKIP_TIP,
                                   onClick = function() finish(false) end })
  UI.onEscape(frame, function() finish(false) end)
  UI.escapePopup(frame, function() finish(false) end)
  UI.restyle(function() if dialog.frame:IsShown() then layout() end end)
end

function Setup.open()
  if not ns.Store.ready() then return false end
  if not dialog then build() end
  local voice = ns.Store.voice()
  dialog.personality:set(voice.personality or "none")
  dialog.dialect:set(voice.dialect or "none")
  dialog.keyNow:setText(keyText())
  layout()
  dialog.frame:Show()
  dialog.frame:Raise()
  return true
end

function Setup.isOpen() return dialog ~= nil and dialog.frame:IsShown() end

-- The dialog's parts, or nil before it was first opened (for tests).
function Setup.parts() return dialog end

-- The first time the window opens on an account that has not been set up.
function Setup.maybeOpen()
  if ns.Store.ready() and not ns.Store.settings().setupDone and not Setup.isOpen() then Setup.open() end
end

ns.Setup = Setup
