local _, ns = ...

-- Holds one line until the next hardware event (key press or click), because outdoors Say, Yell and
-- Emote may only be sent from one. Prime.flush is called only straight from the hardware handlers
-- below (a key release, a click on the world, the Speak binding), never through a timer or an
-- event, so the send stays inside the key press or click the game allows it from. Lua 5.1 only.
local Prime = {}

local pending   -- { send = fn, onExpire = fn|nil, fromMoment = true|nil, text, scene, left, kept, ticker }

-- While the player can't send the line (typing in a box, where no key press reaches us) or is
-- looking at it (the mouse on the waiting line card), its time stands still, for up to this many
-- seconds in all, so a line can't wait forever behind a chat box left open.
local MAX_KEPT = 120

-- The waiting line card (UI/PrimeCard) hears "prime.held" (text, scene name) when a line starts to
-- wait, "prime.tick" (seconds left, kept) each second it waits, and "prime.gone" when nothing waits
-- any more, however it went.
local function gone() ns.Bus.emit("prime.gone") end

local function stopTicker(held)
  if held and held.ticker then held.ticker:Cancel(); held.ticker = nil end
end

local function expire()
  local held = pending
  pending = nil
  stopTicker(held)
  if held and held.onExpire then held.onExpire() end
  if held and not pending then gone() end
end

-- Whether the waiting line's time stands still now: a box has the keyboard (a key press there types,
-- it doesn't send) or the mouse rests on the waiting line card.
function Prime.kept()
  if ns.Client.typing() then return true end
  return ns.PrimeCard ~= nil and ns.PrimeCard.hovered()
end

local function tick(held)
  if pending ~= held then stopTicker(held) return end
  -- A play's line (opts.endless) waits for its actor however long it takes: no time runs out.
  if held.endless then return end
  local kept = held.kept < MAX_KEPT and Prime.kept()
  if kept then held.kept = held.kept + 1 else held.left = held.left - 1 end
  if held.left <= 0 then expire() return end
  ns.Bus.emit("prime.tick", held.left, kept)
end

-- opts.fromMoment marks a line a moment chose (not one the player played from the wheel or /mum),
-- which Prime.clear(true) drops.
-- opts.text and opts.scene: what the line says and its scene's name, for the waiting line card.
-- opts.endless: the line waits until it is sent or cleared, with no time running out (a play's
-- line, Core/Stage.lua). opts.tag: anything the caller knows its own line by (Prime.tag).
function Prime.hold(sendFn, onExpire, opts)
  local previous = pending
  local held = { send = sendFn, onExpire = onExpire, fromMoment = opts and opts.fromMoment and true or nil,
                 text = opts and opts.text, scene = opts and opts.scene,
                 endless = opts and opts.endless and true or nil, tag = opts and opts.tag,
                 left = ns.Store.settings().primeExpiry, kept = 0 }
  pending = held
  stopTicker(previous)
  if previous and previous.onExpire then previous.onExpire() end
  ns.Bus.emit("prime.held", held.text, held.scene)
  -- Counted down a second at a time, so time spent typing or reading the card isn't counted.
  if not held.endless then held.ticker = ns.Client.every(1, function() tick(held) end) end
end

function Prime.flush()
  local held = pending
  if not held then return end
  pending = nil
  stopTicker(held)
  held.send()
  if not pending then gone() end
end

function Prime.pending() return pending ~= nil end

-- Whether the waiting line is one the player played (the wheel, /mum, a key or their script's step),
-- which no moment may take the place of.
function Prime.heldByPlayer() return pending ~= nil and not pending.fromMoment end

-- What the waiting line says and its scene's name, or nil with nothing waiting.
function Prime.waiting()
  if not pending then return nil end
  return pending.text, pending.scene
end

-- Whether the waiting line waits with no time running out (opts.endless).
function Prime.endless() return pending ~= nil and pending.endless == true end

-- The tag the waiting line was held with (opts.tag), or nil.
function Prime.tag() return pending and pending.tag end

-- Seconds before the waiting line is dropped unsaid, or nil with nothing waiting.
function Prime.left()
  return pending and pending.left or nil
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

ns.Bus.on("stage.changed", function()
  if pending and pending.fromMoment and ns.Stage.performing() then Prime.clear(true) end
end)

ns.Client.listen("PLAYER_DEAD", expire)

-- The key binding is the only trigger once the user turns the speak key on. A play's line
-- (opts.endless) never goes on any key or click: the actor reads it first, then clicks its card or
-- presses the Speak key, so walking or turning the camera says nothing.
-- Runs on every key release and click: with nothing held it returns before any other work.
local function hardware()
  if not pending then return end
  if pending.endless or ns.Store.settings().speakKey then return end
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
  local blocks = ns.Debug.blocks()
  ns.Debug.run("SetPropagateKeyboardInput", frame.SetPropagateKeyboardInput, frame, true)
  if ns.Debug.blocks() ~= blocks then return end
  frame:EnableKeyboard(true)
  frame:SetScript("OnKeyUp", ns.Guard.wrap(hardware, "Prime:OnKeyUp"))
end

ns.Bus.on("store.loaded", hookKeyboard)
ns.Client.listen("PLAYER_REGEN_ENABLED", hookKeyboard)

if WorldFrame and WorldFrame.HookScript then
  WorldFrame:HookScript("OnMouseUp", ns.Guard.wrap(hardware, "Prime:OnMouseUp"))
end

ns.Prime = Prime
