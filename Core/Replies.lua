local _, ns = ...

-- Conversational replies: when someone nearby says a word or phrase a scene listens for, the
-- scene it points at is spoken in reply. The engine matches whole words and phrases against
-- overheard chat, rates the senders it has replied to recently so a conversation cannot loop
-- forever, and hands off to the normal Speaker pipeline (chatter budget, prime outdoors).
-- Lua 5.1 only.
local Replies = {}

-- Per-sender cooldown: how long after replying to someone before their words can trigger another
-- reply (seconds). Prevents a single chatty stranger from keeping the character talking all night.
local SENDER_COOLDOWN = 30

-- Per-pair loop guard: the shortest time between a reply to someone and another reply triggered
-- by that same someone (seconds). Two Mummer users whose replies match each other settle into
-- this rhythm rather than firing every time either speaks.
local PAIR_COOLDOWN = 10

-- How long a sender is remembered after their last word (seconds).
local SENDER_KEEP = 300

local recentSender = {}   -- [fullName] = time of the last reply
local recentPair = {}     -- [fullName] = time of the message that triggered it
local turns = {}          -- [fullName] = last scene spoken to this player that expects an answer
local WINDOW = 120
local PRUNE_EVERY = 30
local prunedAt = 0

-- Active reply rules cached longest-first with pre-lowercased match phrases; invalidated on store changes.
local cachedRules

local function activeRules()
  if cachedRules then return cachedRules end
  local voice = ns.Store.ready() and ns.Store.voice()
  if not voice then return {} end
  local byId = {}
  for _, scene in ipairs(voice.scenes) do byId[scene.id] = scene end
  local list = {}
  for _, scene in ipairs(voice.scenes) do
    if scene.enabled and scene.replies then
      for _, rule in ipairs(scene.replies) do
        local target = byId[rule.sceneId]
        if target and target.enabled and type(rule.match) == "string" and rule.match ~= "" then
          list[#list + 1] = { source = scene, rule = rule, lower = rule.match:lower() }
        end
      end
    end
  end
  table.sort(list, function(a, b) return #a.lower > #b.lower end)
  cachedRules = list
  return list
end

local function invalidate() cachedRules = nil end

local function isWordChar(char)
  return char:find("^[%w_]") ~= nil or char:byte() >= 128
end

-- Whole-word, case-insensitive: the match is not touched by a letter, digit or UTF-8 byte on
-- either side. A multi-word phrase matches as a substring with word boundaries at each end.
local function hasPhrase(text, phrase)
  if type(phrase) ~= "string" or phrase == "" then return false end
  local pos = 1
  while true do
    local first, last = text:find(phrase, pos, true)
    if not first then return false end
    local before = first > 1 and text:sub(first - 1, first - 1) or ""
    local after = last < #text and text:sub(last + 1, last + 1) or ""
    if not (before ~= "" and isWordChar(before)) and not (after ~= "" and isWordChar(after)) then
      return true
    end
    pos = first + 1
  end
end

-- Every reply rule in the active voice whose match phrase appears in the message. Returns an
-- array of { source, rule } pairs, longest match first (a specific phrase beats a generic word).
local function matchingRules(message, turn)
  local rules = activeRules()
  if #rules == 0 then return nil end
  message = message:lower()
  local found
  for _, entry in ipairs(rules) do
    if (not entry.rule.afterScene or turn and turn.scene == entry.source) and hasPhrase(message, entry.lower) then
      found = found or {}
      found[#found + 1] = entry
    end
  end
  return found
end

-- Whether a reply to this sender may fire now: the sender cooldown and the pair loop guard.
local function senderOk(name, now)
  local lastReply = recentSender[name]
  if lastReply and now - lastReply < SENDER_COOLDOWN then return false end
  local lastHeard = recentPair[name]
  if lastHeard and now - lastHeard < PAIR_COOLDOWN then return false end
  return true
end

-- Prune senders not heard from in SENDER_KEEP seconds.
local function prune(now)
  if now - prunedAt < PRUNE_EVERY then return end
  prunedAt = now
  for name, turn in pairs(turns) do
    if now >= turn.untilTime then turns[name] = nil end
  end
  for name, at in pairs(recentSender) do
    if now - at > SENDER_KEEP then recentSender[name] = nil end
  end
  for name, at in pairs(recentPair) do
    if now - at > SENDER_KEEP then recentPair[name] = nil end
  end
end

-- Capture the addressee before a held line or a delayed script can outlive its target.
function Replies.partner(scene, ctx)
  if not scene.replies and not next(turns) then return nil end
  local name = ctx and ns.Client.readString(ctx.meetingKey or ctx.targetName)
  if name and name:find("-", 1, true) then return ns.Comm.fullName(name) end
  local unit = ns.Variables.targetUnit(ctx)
  if unit and UnitExists(unit) and ns.Client.readBool(UnitIsPlayer(unit)) then
    return ns.Comm.fullName(UnitName(unit))
  end
  return ns.Comm.fullName(name)
end

function Replies.said(scene, name)
  if not name or name == ns.Comm.me() then return end
  turns[name] = nil
  if not scene.replies then return end
  for _, rule in ipairs(scene.replies) do
    if rule.afterScene then
      local now = GetTime()
      prune(now)
      turns[name] = { scene = scene, untilTime = now + WINDOW }
      return
    end
  end
end

-- Handle one overheard chat message. Returns true when a reply was fired (or primed).
function Replies.hear(message, sender)
  if type(message) ~= "string" or message == "" then return false end
  local name = ns.Comm.fullName(sender)
  if not name or name == ns.Comm.me() then return false end

  local now = GetTime()
  prune(now)
  if not senderOk(name, now) then return false end

  local turn = turns[name]
  if turn and now >= turn.untilTime then turns[name], turn = nil, nil end
  local found = matchingRules(message, turn)
  if not found then return false end

  for _, entry in ipairs(found) do
    local source, rule = entry.source, entry.rule
    local moment = { type = "social.reply", sceneId = rule.sceneId, icOnly = true,
                     pinned = true, chance = 100, cooldown = 0 }
    local result = ns.Moments.evaluate(moment, { targetName = name, replyTo = message }, {
      live = function()
        if rule.afterScene and (turns[name] ~= turn or GetTime() >= turn.untilTime) then return false end
        if not source.enabled or not source.replies or ns.Store.scene(source.id) ~= source then return false end
        for _, current in ipairs(source.replies) do
          if current == rule then return true end
        end
        return false
      end,
      onResult = function(outcome)
        if recentPair[name] ~= now then return end
        if outcome == "said" then recentSender[name] = GetTime()
        else recentSender[name], recentPair[name] = nil, nil end
      end,
    })
    if result.outcome == "said" or result.outcome == "primed" then
      recentSender[name], recentPair[name] = GetTime(), now
      return true
    end
    if not result.roll then break end
  end
  return false
end

-- Forget all sender state (on world entry, so a zone change starts fresh).
function Replies.reset()
  wipe(turns)
  wipe(recentSender)
  wipe(recentPair)
  prunedAt = 0
end

-- Whether any scene in the active voice has at least one reply rule.
function Replies.wanted()
  return #activeRules() > 0
end

ns.Bus.on("store.loaded", invalidate)
ns.Bus.on("store.changed", function(what)
  if what == "active" then wipe(turns) end
  if what == "scene" or what == "voice" or what == "active" or what == "import" then invalidate() end
end)

ns.Replies = Replies
