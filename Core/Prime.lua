local _, ns = ...

-- Holds one line until the next hardware event (key press or click), because outdoor Say, Yell
-- and Emote may only be sent from one. Lua 5.1 only.
local Prime = {}

local pending   -- { send = fn, onExpire = fn|nil }

local function expire()
  local held = pending
  pending = nil
  if held and held.onExpire then held.onExpire() end
end

function Prime.hold(sendFn, onExpire)
  local previous = pending
  local held = { send = sendFn, onExpire = onExpire }
  pending = held
  if previous and previous.onExpire then previous.onExpire() end
  ns.Client.after(ns.Store.settings().primeExpiry, function()
    if pending == held then expire() end
  end)
end

function Prime.flush()
  local held = pending
  if not held then return end
  pending = nil
  held.send()
end

function Prime.pending() return pending ~= nil end

ns.Client.listen("PLAYER_DEAD", expire)

-- The key binding is the only trigger once the user turns the speak key on.
local function hardware()
  local ok, speakKey = pcall(function() return ns.Store.settings().speakKey end)
  if ok and speakKey then return end
  Prime.flush()
end

InCharacter_Speak = ns.Guard.wrap(function() Prime.flush() end, "InCharacter_Speak")

local function hookKeyboard()
  local frame = CreateFrame("Frame")
  if not (frame.EnableKeyboard and frame.SetPropagateKeyboardInput) then return end
  frame:SetPropagateKeyboardInput(true)   -- once, here; never in combat (it is protected there)
  frame:EnableKeyboard(true)
  frame:SetScript("OnKeyUp", ns.Guard.wrap(hardware, "Prime:OnKeyUp"))
end

if InCombatLockdown and InCombatLockdown() then
  local done = false
  ns.Client.listen("PLAYER_REGEN_ENABLED", function()
    if done then return end
    done = true
    hookKeyboard()
  end)
else
  hookKeyboard()
end

if WorldFrame and WorldFrame.HookScript then
  WorldFrame:HookScript("OnMouseUp", ns.Guard.wrap(hardware, "Prime:OnMouseUp"))
end

ns.Prime = Prime
