local _, ns = ...

-- Holds one line until the next hardware event (key press or click), because outdoor Say and Yell
-- may only be sent from one. Used only with the outdoor wait setting on. Lua 5.1 only.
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

-- Drops the held line without sending it; its onExpire runs as if it had timed out.
function Prime.clear()
  if pending then expire() end
end

-- A held line must not outlive the state that chose it: going out of character or a voice switch.
ns.Bus.on("persona.changed", function()
  if pending and not ns.Persona.isIC() then Prime.clear() end
end)
ns.Bus.on("store.changed", function(what)
  if what == "active" then Prime.clear() end
end)

ns.Client.listen("PLAYER_DEAD", expire)

-- The key binding is the only trigger once the user turns the speak key on.
-- Runs on every key release and click: with nothing held it returns before any other work.
local function hardware()
  if not pending then return end
  if ns.Store.settings().speakKey then return end
  Prime.flush()
end

Mummer_Speak = ns.Guard.wrap(function() Prime.flush() end, "Mummer_Speak")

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
