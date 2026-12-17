local _, ns = ...

-- Holds one line until the next hardware event (key press or click), because outdoors Say, Yell and
-- Emote may only be sent from one. Prime.flush is called only straight from the hardware handlers
-- below (a key release, a click on the world, the Speak binding), never through a timer or an
-- event, so the send stays inside the key press or click the game allows it from. Lua 5.1 only.
local Prime = {}

local pending   -- { send = fn, onExpire = fn|nil, fromMoment = true|nil, text, scene }

-- The waiting line card (UI/PrimeCard) hears "prime.held" (text, scene name) when a line starts to
-- wait and "prime.gone" when nothing waits any more, however it went.
local function gone() ns.Bus.emit("prime.gone") end

local function expire()
  local held = pending
  pending = nil
  if held and held.onExpire then held.onExpire() end
  if held and not pending then gone() end
end

-- opts.fromMoment marks a line a moment chose (not one the player played from the wheel or /mum),
-- which Prime.clear(true) drops.
-- opts.text and opts.scene: what the line says and its scene's name, for the waiting line card.
function Prime.hold(sendFn, onExpire, opts)
  local previous = pending
  local held = { send = sendFn, onExpire = onExpire, fromMoment = opts and opts.fromMoment and true or nil,
                 text = opts and opts.text, scene = opts and opts.scene }
  pending = held
  if previous and previous.onExpire then previous.onExpire() end
  ns.Bus.emit("prime.held", held.text, held.scene)
  ns.Client.after(ns.Store.settings().primeExpiry, function()
    if pending == held then expire() end
  end)
end

function Prime.flush()
  local held = pending
  if not held then return end
  pending = nil
  held.send()
  if not pending then gone() end
end

function Prime.pending() return pending ~= nil end

-- What the waiting line says and its scene's name, or nil with nothing waiting.
function Prime.waiting()
  if not pending then return nil end
  return pending.text, pending.scene
end

-- Drops the held line without sending it; its onExpire runs as if it had timed out. With
-- onlyMoments, only a line a moment chose: one the player played from the wheel or /mum stays.
function Prime.clear(onlyMoments)
  if not pending then return end
  if onlyMoments and not pending.fromMoment then return end
  expire()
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

-- Hooked once the saved data is loaded, so a build where the game forbade the keyboard call is
-- known (Debug.isBlocked); there no key is heard and a waiting line goes with a click or the Speak
-- key. Never in combat (the call is protected there): then once combat ends.
local hooked = false
local function hookKeyboard()
  if hooked or (InCombatLockdown and InCombatLockdown()) then return end
  hooked = true
  if ns.Debug.isBlocked("SetPropagateKeyboardInput") then return end
  local frame = CreateFrame("Frame")
  if not (frame.EnableKeyboard and frame.SetPropagateKeyboardInput) then return end
  ns.Debug.run("SetPropagateKeyboardInput", frame.SetPropagateKeyboardInput, frame, true)
  frame:EnableKeyboard(true)
  frame:SetScript("OnKeyUp", ns.Guard.wrap(hardware, "Prime:OnKeyUp"))
end

ns.Bus.on("store.loaded", hookKeyboard)
ns.Client.listen("PLAYER_REGEN_ENABLED", hookKeyboard)

if WorldFrame and WorldFrame.HookScript then
  WorldFrame:HookScript("OnMouseUp", ns.Guard.wrap(hardware, "Prime:OnMouseUp"))
end

ns.Prime = Prime
