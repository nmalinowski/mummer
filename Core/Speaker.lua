local _, ns = ...

-- Chooses the channel, resolves a line and sends it. Outdoors the game lets an addon /say, /yell
-- and /e only from a key press or click (an event handler does not count, even one during a click),
-- so a triggered Say, Yell or Emote line, its emote token with it, is primed there: held for the
-- next key press or click and sent on its own channel from that handler. Lua 5.1 only.
local Speaker = {}

local lastPlayed = {}   -- [sceneId] = GetTime() of the last said or primed line

-- The channels that need a key press outdoors; a group channel goes at once.
local RESTRICTED = { SAY = true, YELL = true, EMOTE = true }
-- How a line went, in the debug message.
local HOW = { aloud = "DEBUG_ALOUD", primed = "DEBUG_PRIMED" }

local function inGroup(category)
  if not IsInGroup then return false end
  return ns.Client.readable(IsInGroup(category)) and true or false
end

function Speaker.channelFor(scene)
  if scene.channel == "INSTANCE" then return "INSTANCE_CHAT" end
  if scene.channel ~= "AUTO" then return scene.channel end
  if inGroup(LE_PARTY_CATEGORY_INSTANCE or 2) then return "INSTANCE_CHAT" end
  if IsInRaid and ns.Client.readable(IsInRaid()) then return "RAID" end
  if inGroup() then return "PARTY" end
  return "SAY"
end

-- Whether the player is in the kind of group a fixed group channel needs; true for the others.
local function groupFits(channel)
  if channel == "PARTY" then return inGroup() end
  if channel == "RAID" then return IsInRaid and ns.Client.readable(IsInRaid()) and true or false end
  if channel == "INSTANCE" then return inGroup(LE_PARTY_CATEGORY_INSTANCE or 2) end
  return true
end

local function emoteFor(scene, line) return line.emote or scene.emote end

function Speaker.preview(scene, ctx, line)
  line = line or ns.Rotation.peek(scene)
  if not line then return nil, nil, Speaker.channelFor(scene) end
  return ns.Variables.resolve(line.text, ctx), emoteFor(scene, line), Speaker.channelFor(scene)
end

-- Seconds until the scene may speak again; 0 when it may.
function Speaker.cooldownLeft(scene)
  local last = lastPlayed[scene.id]
  if not last or (scene.cooldown or 0) <= 0 then return 0 end
  return math.max(0, scene.cooldown - (GetTime() - last))
end

function Speaker.play(scene, ctx, opts)
  opts = opts or {}
  if not scene then return "noscene" end
  if not scene.enabled then return "disabled" end
  if not opts.ignoreCooldown and Speaker.cooldownLeft(scene) > 0 then return "cooldown" end
  if not groupFits(scene.channel) then return "nogroup" end
  -- Chat closed to addons for now (Retail 12, in an encounter or a match): nothing is sent, nor
  -- a line used up.
  if ns.Client.chatLocked() then return "locked" end

  local chosen, chosenText
  local line = ns.Rotation.next(scene, function(candidate)
    local text = ns.Variables.resolve(candidate.text, ctx)
    if text ~= "" or emoteFor(scene, candidate) then
      chosen, chosenText = candidate, text
      return true
    end
    return false
  end)
  if not line then return "nolines" end

  local text, emote, channel = chosenText, emoteFor(scene, chosen), Speaker.channelFor(scene)
  local how = "aloud"
  -- "said", or "blocked" when the game stopped the send: it raises no error then, only
  -- ADDON_ACTION_BLOCKED (or FORBIDDEN) during the call, which Debug counts.
  local function send()
    local blocks = ns.Debug.blocks()
    if text ~= "" then ns.Client.chat(text, channel) end
    if emote then ns.Client.emote(emote) end
    if ns.Debug.blocks() ~= blocks then
      ns.Debug.trace(ns.L("DEBUG_SEND_BLOCKED", channel))
      return "blocked"
    end
    lastPlayed[scene.id] = GetTime()   -- the cooldown starts once the send has gone through
    ns.Debug.trace(ns.L("DEBUG_SEND", channel, ns.L((opts.hardware or how == "primed") and "DEBUG_HARDWARE" or "DEBUG_NO_HARDWARE"), ns.L(HOW[how])))
    return "said"
  end

  if RESTRICTED[channel] and not opts.hardware and ns.Client.chatNeedsHardware() then
    -- Held, with its emote token (or as that token alone), for the next key press or click, and
    -- sent from that handler (Prime), while the game counts it as the player's own action.
    local onResult = opts.onResult
    how = "primed"
    ns.Prime.hold(function()
      if ns.Client.chatLocked() then
        if onResult then onResult("locked", text) end
        return
      end
      local result = send()
      if onResult then onResult(result, text) end
    end, function()
      if onResult then onResult("expired", text) end
    end)
    return "primed", text, emote, channel
  end
  return send(), text, emote, channel
end

ns.Speaker = Speaker
