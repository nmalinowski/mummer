local _, ns = ...

-- Chooses the channel, resolves a line and sends it. Outdoors the game lets an addon /say, /yell
-- and /e only from a key press or click (an event handler does not count, even one during a click),
-- so a triggered Say, Yell or Emote line, its emote token with it, is primed there: held for the
-- next key press or click and sent on its own channel from that handler. Lua 5.1 only.
local Speaker = {}

local lastPlayed = {}   -- [sceneId] = GetTime() of the last said or primed line
local lastSaid   -- { sceneId, lineId } of the line said last (Speaker.lastSaid)
local scripts = {}   -- [token] = true for each script still playing, whoever started it

-- The channels that need a key press outdoors; a group channel goes at once.
local RESTRICTED = { SAY = true, YELL = true, EMOTE = true }
-- How a line went, in the debug message.
local HOW = { aloud = "DEBUG_ALOUD", primed = "DEBUG_PRIMED" }
local FRAGMENT_GROUPS = { "lead", "speech", "close" }
local MAX_FRAGMENTS = 20   -- per group
local MAX_STEPS = 10       -- in a script
local MAX_STEP_WAIT = 30   -- seconds before a script step
local EMOTE_GAP = 0.3      -- seconds between an emote step and the next: the game drops emotes sent closer

-- Gesture echo: the emote token performed back when a scene with echoGesture answers a social
-- gesture. The keys are the gesture kinds Moments/Social.lua detects; the values are the game's
-- emote tokens.
local GESTURE_EMOTE = {
  wave = "WAVE", bow = "BOW", salute = "SALUTE", laugh = "LAUGH", rude = "RUDE",
  nod = "NOD", point = "POINT", cheer = "CHEER", clap = "CLAP",
}

-- The emote token to echo for a context carrying a gesture, or nil. Only when the scene asked
-- for the echo (scene.echoGesture == true; nil means no echo, so pre-migration data is safe),
-- the context names a gesture with a known token, AND the scene is wired to a social.gesture
-- moment in the active voice.
local function echoEmoteFor(scene, ctx)
  if not scene or scene.echoGesture ~= true then return nil end
  local kind = ctx and ctx.gesture
  if type(kind) ~= "string" then return nil end
  local token = GESTURE_EMOTE[kind]
  if not token then return nil end
  local voice = ns.Store.voice()
  if not voice then return nil end
  for _, moment in ipairs(voice.moments) do
    if moment.type == "social.gesture" and moment.enabled and moment.sceneId == scene.id then
      return token
    end
  end
  return nil
end
-- The game's group categories, read when called rather than at load.
local function instanceCategory() return LE_PARTY_CATEGORY_INSTANCE or 2 end   -- a group the finders made
local function homeCategory() return LE_PARTY_CATEGORY_HOME or 1 end           -- a group of the player's own

local function inGroup(category)
  if not IsInGroup then return false end
  return ns.Client.readable(IsInGroup(category)) and true or false
end

-- In a group the dungeon finder, raid finder or a battleground made, with no party of the player's
-- own, the game's Party and Raid channels answer "You aren't in a party": that group's channel is
-- the instance one.
local function finderOnly()
  return inGroup(instanceCategory()) and not inGroup(homeCategory())
end

function Speaker.channelFor(scene)
  if scene.channel == "INSTANCE" then return "INSTANCE_CHAT" end
  if (scene.channel == "PARTY" or scene.channel == "RAID") and finderOnly() then return "INSTANCE_CHAT" end
  if scene.channel == "PET" then return "EMOTE" end   -- the pet's lines go out as the player's emote
  if scene.channel ~= "AUTO" then return scene.channel end
  if inGroup(instanceCategory()) then return "INSTANCE_CHAT" end
  if IsInRaid and ns.Client.readable(IsInRaid()) then return "RAID" end
  if inGroup() then return "PARTY" end
  return "SAY"
end

-- Whether the player is in the kind of group a fixed group channel needs; true for the others.
local function groupFits(channel)
  if channel == "PARTY" then return inGroup() end
  if channel == "RAID" then return IsInRaid and ns.Client.readable(IsInRaid()) and true or false end
  if channel == "INSTANCE" or channel == "INSTANCE_CHAT" then return inGroup(instanceCategory()) end
  return true
end

local function emoteFor(scene, line) return line.emote or scene.emote end

-- What goes to the chat must hold no escape code, control character or lone "|": any of them
-- makes the send throw. Variables cleans a line, but the dialect runs after it (and a player's or
-- an imported rule may put a "|" back), so every line is cleaned again here, last: escapes go, a
-- lone pipe is sent as a literal one ("||"), and the cut to a chat line never splits a "||".
local MAX_TEXT = 255
local function chatSafe(text)
  text = ns.Schema.stripEscapes(tostring(text or ""), "double")
  text = ns.Schema.trim((text:gsub("%c", " ")))
  return ns.Variables.fit(text, MAX_TEXT)
end
Speaker.chatSafe = chatSafe

local function speechSafe(text)
  text = ns.Schema.stripEscapes(tostring(text or ""), "double")
  return ns.Schema.trim((text:gsub("%c", " ")))
end

-- Manner, drink, wounds, and (when asked) the tongue. Dialect is applied by the caller first.
-- An emote's narration is left plain: only the quoted speech is changed.
function Speaker.finish(text, channel, voice, useTongue, wrap)
  voice = voice or ns.Store.voice()
  if not voice or not ns.Dialect or type(text) ~= "string" then return text end
  local function pipe(piece)
    local out = ns.Dialect.manner(piece, voice.manner, voice.mannerLevel, voice.keepWords)
    if ns.Condition then out = ns.Condition.affect(out, voice, true) end
    return out
  end
  if channel == "EMOTE" then
    if not useTongue or not (ns.Tongue and ns.Tongue.ready(voice)) then
      return ns.Dialect.quoted(text, pipe, true)
    end
    local original = ns.Dialect.quoted(text, pipe, true)
    local hasQuote = false
    local scrambled = ns.Dialect.quoted(original, function(piece)
      hasQuote = true
      return ns.Tongue.scrambleText(piece, voice)
    end, true)
    if not hasQuote then return original end
    return ns.Tongue.package(original, scrambled, voice, wrap)
  end
  local original = pipe(text)
  if not useTongue or not (ns.Tongue and ns.Tongue.ready(voice)) then return original end
  return ns.Tongue.package(original, ns.Tongue.scrambleText(original, voice), voice, wrap)
end

-- The active voice's dialect, applied to a resolved line just before it is shown or sent. An
-- emote is mostly stage direction, so only the words in double quotes are translated there; the
-- narration stays plain for everyone else to read. mode "tongue" scrambles instead of dialecting,
-- "accent" never does, and nil follows the voice (off during a play unless the director allows it).
local function dialect(text, channel, mode, wrap)
  local voice = ns.Store.voice()
  if not voice or not ns.Dialect then return chatSafe(text) end
  local useTongue
  if mode == "tongue" then useTongue = ns.Tongue and ns.Tongue.ready(voice)
  elseif mode == "accent" then useTongue = false
  else useTongue = ns.Tongue and ns.Tongue.speaking(voice) or false end
  local function translate(piece)
    if useTongue then return piece end
    local out = ns.Dialect.applyWhole(piece, voice.dialect, voice.dialectCustom, voice.dialectStrength,
      voice.dialectWords, voice.dialectSounds, nil, voice.keepWords)
    if voice.dialectAccept then out = ns.Dialect.external(out, true) end
    return out
  end
  local base = useTongue and speechSafe(text) or text
  if not useTongue then
    if channel == "EMOTE" then base = ns.Dialect.quoted(text, translate, true)
    else base = translate(text) end
  end
  local result, parts = Speaker.finish(base, channel, voice, useTongue, wrap)
  if parts then return result, parts end
  return speechSafe(result)
end

-- A pet scene's lines are the pet's, not the character's. The game has no way for an addon to make
-- a pet talk, so the line goes out as the player's emote about the pet: "'s Fang growls." reads
-- "Tester 's Fang growls." in chat (the game puts a space before an emote that starts with "'s"; the
-- PetEmote addon lives with the same). The line is written as an emote is, after the pet's name; one
-- that starts with a quote is speech alone and gets "says,". The voice's accent, slur and wounds are
-- the character's, so none of them reach it. With no pet out it says nothing.
function Speaker.petLine(text, name)
  name = name or ns.Client.petName()
  if not name then return "" end
  text = ns.Schema.trim(tostring(text or ""))
  if text == "" then return "" end
  if text:find('^"') or text:find("^\226\128\156") then text = ns.L("PET_SAYS", text) end
  return chatSafe(ns.L("PET_EMOTE", name, text))
end

-- A line as its scene says it: a pet scene's as the pet's, any other in the voice's dialect. A
-- preview (preview true) of a pet line with no pet out names a stand-in, so the player can still
-- see how the line reads.
local function spoken(scene, text, channel, preview)
  if scene.channel == "PET" then
    return Speaker.petLine(text, preview and (ns.Client.petName() or ns.L("PET_STANDIN")) or nil)
  end
  return dialect(text, channel)
end

-- Send a line and its emote token: "said", or "blocked" when the game stopped the send (it raises
-- no error then, only ADDON_ACTION_BLOCKED or FORBIDDEN during the call, which Debug counts) or the
-- send threw. An error never escapes: the caller still logs the line and keeps its timers right.
local function sendOne(text, emote, channel)
  local blocks = ns.Debug.blocks()
  local ok, err = pcall(function()
    if text ~= "" then ns.Client.chat(text, channel) end
    if emote then ns.Client.emote(emote) end
  end)
  if not ok then
    -- Reported as any error is (once in a while), but the send counts as blocked.
    ns.Guard.wrap(function() error(err, 0) end, "Speaker.send")()
    return "blocked"
  end
  if ns.Debug.blocks() ~= blocks then
    ns.Debug.trace(ns.L("DEBUG_SEND_BLOCKED", channel))
    return "blocked"
  end
  return "said"
end

-- Every piece goes out in this call, still inside the player's key press. The emote token rides
-- on the first piece only.
local function sendLine(text, emote, channel, parts)
  if parts and #parts > 0 then
    for i, part in ipairs(parts) do
      ns.Tongue.publish(part, channel)
      local status = sendOne(part.tagged, i == 1 and emote or nil, channel)
      if status ~= "said" then return status end
    end
    return "said"
  end
  if #text <= MAX_TEXT or not ns.Split then return sendOne(text, emote, channel) end
  local chunks = ns.Split.chunks(text, MAX_TEXT)
  if #chunks <= 1 then return sendOne(chunks[1] or text, emote, channel) end
  for i, chunk in ipairs(chunks) do
    local status = sendOne(chunk, i == 1 and emote or nil, channel)
    if status ~= "said" then return status end
  end
  return "said"
end

-- A play's line (Core/Stage.lua) as it will be said: the script's own words, made safe for chat,
-- in the voice's accent only when asked (accent). tongue scrambles it when this voice has a tongue.
-- Worked out once, when the line is cued, so what the prompter shows is what goes out.
function Speaker.playText(text, channel, accent, tongue, wrap)
  local voice = ns.Store.voice()
  if tongue and voice and ns.Tongue and ns.Tongue.ready(voice) then return dialect(text, channel, "tongue", wrap) end
  if accent then return dialect(text, channel, "accent") end
  return chatSafe(text)
end

-- Send a play's line as prepared by playText: "said", "locked" while the game has closed chat to
-- addons, or "blocked".
function Speaker.sayPrepared(text, channel, parts)
  if ns.Client.chatLocked() then return "locked" end
  if text == "" then return "said" end
  return sendLine(text, nil, channel, parts)
end

-- Fragment-composing lines. A line may carry fragments instead of (or as well as) its text: three
-- pools, lead, speech and close. Each showing picks one fragment from each pool that has any and
-- joins them, so a scene written once keeps sounding unscripted. pick(i) chooses within a pool:
-- the random roll normally, the first fragment when a caller wants a stable sample.

local function fragmentText(line, pick)
  local frags = line and line.fragments
  if type(frags) ~= "table" then return line and line.text or "" end
  local parts = {}
  for _, group in ipairs(FRAGMENT_GROUPS) do
    local pool = frags[group]
    if type(pool) == "table" and #pool > 0 then
      local chosen = pool[pick(#pool)]
      if type(chosen) == "string" and chosen ~= "" then parts[#parts + 1] = chosen end
    end
  end
  if #parts == 0 then return line.text or "" end
  return table.concat(parts, " ")
end

function Speaker.assemble(line, firsts)
  if type(line) ~= "table" then return "" end
  if firsts then return fragmentText(line, function() return 1 end) end
  return fragmentText(line, function(n) return ns.random(n) end)
end

-- Parse the editor's marker format into fragments, or nil when the text is not composed. Groups
-- are opened by a line holding only @lead, @speech or @close; every other non-blank row is one
-- alternative in the open group. Fragments before the first marker belong to no group and are
-- ignored, so a plain line (no markers) parses as nil and stays a plain line.
function Speaker.parseFragments(text)
  if type(text) ~= "string" or not text:find("@%a") then return nil end
  local frags, group = {}, nil
  local function clean(s) return ns.Schema.trim((s:gsub("[\r\n]+", " "))) end
  for row in (text .. "\n"):gmatch("(.-)\r?\n") do
    local marker = row:match("^%s*@(%a+)%s*$")
    if marker == "lead" or marker == "speech" or marker == "close" then
      group = marker
      frags[group] = frags[group] or {}
    elseif group and ns.Schema.trim(row) ~= "" then
      local frag = clean(row)
      if #frag > MAX_TEXT then frag = ns.Schema.cut(frag, MAX_TEXT) end
      if #frags[group] < MAX_FRAGMENTS then frags[group][#frags[group] + 1] = frag end
    end
  end
  for _, name in ipairs(FRAGMENT_GROUPS) do
    if frags[name] and #frags[name] == 0 then frags[name] = nil end
  end
  if not (frags.lead or frags.speech or frags.close) then return nil end
  return frags
end

-- Whether the person a line is about was met before. A meeting moment carries whether they had met
-- before this meeting (ctx.metBefore): the meeting is counted before its line is chosen, so a fresh
-- count would say they had. Otherwise a name the event carried is about that person; the default
-- unit only when there is none.
local function metBefore(ctx, unit)
  if ctx and ctx.metBefore ~= nil then return ctx.metBefore and true or false end
  local count = 0
  if ns.Memory then
    if ctx and ctx.targetName then count = ns.Memory.countForName(ctx.targetName, ctx.targetUnit)
    else count = ns.Memory.countForName(nil, unit) end
  end
  return count > 0
end

local function combatFits(wanted)
  local inCombat = ns.Client.readBool(UnitAffectingCombat("player"))
  if inCombat == nil then return false end
  if wanted == "in" then return inCombat end
  if wanted == "out" then return not inCombat end
  return true
end

local function targetFits(wanted, unit)
  if not (unit and UnitExists(unit)) then return false end
  if wanted == "friend" then return ns.Client.readBool(UnitIsFriend("player", unit)) == true end
  if wanted == "enemy" then return ns.Client.readBool(UnitCanAttack("player", unit)) == true end
  return true
end

-- Line conditions: when a line may be said. A condition the client cannot read (a hidden level,
-- say) fails closed: the line is simply not eligible this time.
local function conditionsFit(line, ctx)
  local conditions = line and line.conditions
  if type(conditions) ~= "table" then return true end
  if conditions.minLevel ~= nil then
    -- A level-up carries the new level: UnitLevel can lag behind PLAYER_LEVEL_UP.
    local level = (ctx and ns.Client.readNumber(ctx.level)) or ns.Client.readNumber(UnitLevel("player"))
    if not level or level < conditions.minLevel then return false, "!level", conditions.minLevel end
  end
  if conditions.combat ~= nil and not combatFits(conditions.combat) then return false, "!combat", conditions.combat end
  -- The person the moment is about, as the line's variables read them: a token that no longer names
  -- them, someone the client could not name, or a name with no token behind it, is no unit; with no
  -- one named at all, the current target.
  local unit = "target"
  if ctx and (ctx.targetUnit or ctx.targetUnknown or ctx.targetName) then unit = ns.Variables.targetUnit(ctx) end
  if conditions.target ~= nil and not targetFits(conditions.target, unit) then return false, "!target", conditions.target end
  if conditions.metBefore ~= nil and metBefore(ctx, unit) ~= conditions.metBefore then return false, "!met", conditions.metBefore end
  if conditions.moodMin ~= nil or conditions.moodMax ~= nil then
    local mood = ns.Mood and ns.Mood.value() or 0
    if conditions.moodMin ~= nil and mood < conditions.moodMin then return false, "!moodmin", conditions.moodMin end
    if conditions.moodMax ~= nil and mood > conditions.moodMax then return false, "!moodmax", conditions.moodMax end
  end
  return true
end
Speaker.conditionsFit = conditionsFit

-- The editor's condition directives, as leading rows of a line's text:
--   !level 20   !combat in|out   !target friend|enemy   !met true|false   !moodmin 20   !moodmax -20
-- Returns the conditions (or nil) and the remaining body text.
function Speaker.parseDirectives(text)
  if type(text) ~= "string" then return nil, text end
  local conditions, body = {}, {}
  local failed = false
  for row in (text .. "\n"):gmatch("(.-)\r?\n") do
    local directive, arg = row:match("^%s*!([%a]+)%s+(.-)%s*$")
    if directive then
      arg = arg:lower()
      if directive == "level" then
        local n = tonumber(arg)
        if n then conditions.minLevel = math.floor(n) else failed = true end
      elseif directive == "combat" and (arg == "in" or arg == "out") then
        conditions.combat = arg
      elseif directive == "target" and (arg == "friend" or arg == "enemy") then
        conditions.target = arg
      elseif directive == "met" or directive == "metbefore" then
        if arg == "true" then conditions.metBefore = true
        elseif arg == "false" then conditions.metBefore = false
        else failed = true end
      elseif directive == "moodmin" or directive == "moodmax" then
        local n = tonumber(arg)
        if n then conditions[directive == "moodmin" and "moodMin" or "moodMax"] = math.floor(n) else failed = true end
      else
        failed = true
      end
    else
      body[#body + 1] = row
    end
  end
  if failed then return nil, text end   -- an unrecognized directive: the whole text stays a plain line
  if not next(conditions) then return nil, text end
  return conditions, table.concat(body, "\n")
end

-- Another addon's slash command that a scripted step may run: the SlashCmdList key whose SLASH_
-- names hold the command's word, or nil. Only commands an addon registered count: Blizzard's own
-- (/run, /script, /logout and the rest) are secure variables. A scene cannot start another scene or
-- control a play. A client that cannot tell secure from not runs none.
function Speaker.findCommand(text)
  local word = type(text) == "string" and text:match("^/([%w_]+)%f[%s%z]")
  if not word or type(SlashCmdList) ~= "table" or type(issecurevariable) ~= "function" then return nil end
  word = "/" .. word:lower()
  for key in pairs(SlashCmdList) do
    if type(key) == "string" and key ~= "MUMMER" and key ~= "MUMMERPLAY" then
      for i = 1, 20 do
        local name = rawget(_G, "SLASH_" .. key .. i)
        if type(name) ~= "string" then break end
        if name:lower() == word then
          local ok, secure = pcall(issecurevariable, SlashCmdList, key)
          if ok and secure == false and type(SlashCmdList[key]) == "function" then return key end
          return nil
        end
      end
    end
  end
end

-- Run a scripted step's slash command; false (with a printed reason) when it is not one to run.
function Speaker.runCommand(text)
  local key = Speaker.findCommand(text)
  if not key then
    print(ns.L("SCRIPT_COMMAND_REFUSED", (text:match("^/%S+") or text)))
    return false
  end
  local args = text:match("^/[%w_]+%s+(.-)%s*$") or ""
  local box = rawget(_G, "DEFAULT_CHAT_FRAME") and DEFAULT_CHAT_FRAME.editBox or nil
  local ok = pcall(SlashCmdList[key], args, box)
  return ok
end

-- The game's own chat commands. Every step is said on the scene's own channel, so a row such as
-- "/e bows deeply." can't play: parseScript names it, for the script box to say so.
local CHAT_COMMANDS = { e = true, em = true, me = true, emote = true, s = true, say = true, y = true, yell = true }

-- The script popup's format, one step per row: an optional wait in seconds, then an emote ("/wave"),
-- another addon's slash command ("/dice 20"), or the text to say. Returns the steps, or nil when
-- there are none, and the chat commands of rows that won't play ({ "/e" }), or nil when there are none.
function Speaker.parseScript(text)
  if type(text) ~= "string" then return nil end
  local steps, unplayable = {}, nil
  for row in (text .. "\n"):gmatch("(.-)\r?\n") do
    local trimmed = ns.Schema.trim(row)
    if trimmed ~= "" and #steps < MAX_STEPS then
      local wait, rest = trimmed:match("^(%d+)%s+(.-)$")
      wait = wait and math.min(MAX_STEP_WAIT, tonumber(wait)) or 0
      rest = rest or trimmed
      local chat = rest:match("^/(%a+)%s+%S")
      if chat and CHAT_COMMANDS[chat:lower()] then
        unplayable = unplayable or {}
        unplayable[#unplayable + 1] = "/" .. chat
      end
      local token = rest:match("^/([%w_]+)$")
      -- A malformed command stays a command to refuse, never a line to send to chat.
      if rest:match("^/[%w_]") and (not token or Speaker.findCommand(rest)) then
        steps[#steps + 1] = { wait = wait, command = ns.Schema.cut(rest, MAX_TEXT) }
      elseif token then
        steps[#steps + 1] = { wait = wait, emote = token }
      elseif rest ~= "" then
        steps[#steps + 1] = { wait = wait, text = ns.Schema.cut(rest, MAX_TEXT) }
      end
    end
  end
  return #steps > 0 and steps or nil, unplayable
end

function Speaker.scriptText(script)
  if type(script) ~= "table" then return "" end
  local rows = {}
  for _, step in ipairs(script) do
    local body = step.command or (step.emote and ("/" .. step.emote)) or (step.text or "")
    local wait = step.wait and step.wait > 0 and step.wait or 0
    -- A text that starts with a number keeps its "0 ", or it would read back as a wait.
    local waitText = (wait > 0 or body:find("^%d+%s")) and (wait .. " ") or ""
    rows[#rows + 1] = waitText .. body
  end
  return table.concat(rows, "\n")
end

-- A preview's ctx says so (ctx.preview), so a variable that records what was said (a lore tale in
-- the journal) only looks.
local function previewCtx(ctx)
  local copy = { preview = true }
  if type(ctx) == "table" then for k, v in pairs(ctx) do copy[k] = v end end
  return copy
end

-- A line resolved to be said: its text, and the {lore} tales it tells, which count as heard
-- (hearSaid) only once it is said, since a line held for a key press may never be.
local function resolveToSay(text, ctx)
  local own = {}
  if type(ctx) == "table" then for k, v in pairs(ctx) do own[k] = v end end
  own.loreHeard = {}
  return ns.Variables.resolve(text, own, true), own.loreHeard
end

local function hearSaid(heard)
  if ns.Lore then ns.Lore.hear(heard) end
end

function Speaker.preview(scene, ctx, line)
  ctx = previewCtx(ctx)
  local channel = Speaker.channelFor(scene)
  if not line and type(scene.script) == "table" and #scene.script > 0 then
    local first = scene.script[1]
    return spoken(scene, ns.Variables.resolve(first.text or "", ctx, true), channel, true), first.emote, channel
  end
  local text, emote, why
  local function sample(candidate)
    local raw = candidate.fragments and Speaker.assemble(candidate) or candidate.text
    text = spoken(scene, ns.Variables.resolve(raw, ctx, true), channel, true)
    emote = emoteFor(scene, candidate)
    return text ~= "" or emote
  end
  if line then
    sample(line)   -- the editor always shows the exact draft or hovered line
  else
    line = ns.Rotation.peek(scene, function(candidate)
      local fits, key, value = conditionsFit(candidate, ctx)
      if not fits and key and not why then why = key .. " " .. tostring(value) end
      return fits and sample(candidate)
    end)
    if not line then return nil, nil, channel, why end
    emote = echoEmoteFor(scene, ctx) or emote
  end
  return text, emote, channel
end

local function stepWait(steps, index)
  local wait = steps[index].wait or 0
  if wait > 0 then return wait end
  return index > 1 and steps[index - 1].emote and EMOTE_GAP or 0
end

-- The earliest time for each cue. A hardware wait can extend any public step.
function Speaker.previewScript(scene, ctx)
  local rows, elapsed = {}, 0
  local channel = Speaker.channelFor(scene)
  ctx = previewCtx(ctx)
  for i, step in ipairs(scene.script) do
    elapsed = elapsed + stepWait(scene.script, i)
    local text = spoken(scene, ns.Variables.resolve(step.text or "", ctx, true), channel, true)
    rows[i] = { at = elapsed, text = text, emote = step.emote, command = step.command }
  end
  return rows
end

-- Whether a scripted scene is still playing (a step still to come or held for a key press), from a
-- moment, the wheel, /mum or a key. Moments do not talk over it; the wheel and /mum are not held
-- back by it.
function Speaker.scriptPlaying() return next(scripts) ~= nil end

-- A held line or later step must still belong to the active voice and its moment. Check the
-- original destination: resolving AUTO again after leaving a group could turn private chat into Say.
local function stopReason(scene, opts, channel, pet)
  if ns.Store.scene(scene.id) ~= scene or not scene.enabled then return "expired" end
  if opts.live and not opts.live() then return "expired" end
  if not groupFits(channel) or ((channel == "PARTY" or channel == "RAID") and finderOnly()) then return "nogroup" end
  if pet then
    local current = ns.Client.petName()
    if not current then return "nopet" end
    if current ~= pet then return "expired" end
  end
end

-- Seconds until the scene may speak again; 0 when it may.
function Speaker.cooldownLeft(scene)
  local last = lastPlayed[scene.id]
  if not last or (scene.cooldown or 0) <= 0 then return 0 end
  return math.max(0, scene.cooldown - (GetTime() - last))
end

-- A scene with its own Currently text sets it in the RP profile once one of its lines is heard.
local function noteSaid(scene, partner)
  ns.Replies.said(scene, partner)
  if scene.currently then ns.Persona.setCurrently(scene.currently) end
end

-- A scripted scene: its steps in order, each after its wait, each said on the scene's channel.
-- Outdoors a step that needs a key press is primed like any line, and the script pauses until it
-- is sent or expires; the first step of a wheel or /mum play may go straight out on that press.
-- Returns "primed" at once (the scene's cooldown and the caller's timers start then); opts.onResult
-- is called once, when the last step is sent ("said") or the script is given up ("expired" when a
-- primed step timed out or the scene went away, "muted" when the player muted Mummer during a
-- script a moment started (the wheel and /mum still speak while muted), "paused" or "ooc" when,
-- for a moment kept to in-character play (opts.icOnly), the player paused moments or went out of
-- character, "locked"/"blocked" as in a single line). Once any step has been sent the script
-- counts as said, however it ends: its opening must not be repeated as if it had never been heard.
-- Every script counts as playing (Speaker.scriptPlaying) until it ends.
local function playScript(scene, ctx, opts, partner, pet)
  local steps = scene.script
  local channel = Speaker.channelFor(scene)
  local first = steps[1]
  local firstResolved, firstHeard = resolveToSay(first.text or "", ctx)
  local firstText, firstParts = spoken(scene, firstResolved, channel)
  local previousPlayed = lastPlayed[scene.id]
  local startedAt = GetTime()
  lastPlayed[scene.id] = startedAt
  local finished, returned, queued = false, false, nil
  local anySent, ranCommand = false, false
  local token = {}
  scripts[token] = true
  local function finish(result, text)
    if finished then return end
    finished = true
    scripts[token] = nil
    if anySent then
      result, text = "said", firstText
      noteSaid(scene, partner)
    elseif result ~= "said" and lastPlayed[scene.id] == startedAt then
      lastPlayed[scene.id] = previousPlayed   -- nothing was heard: no scene cooldown either
    end
    if not opts.onResult then return end
    if returned then opts.onResult(result, text)
    else queued = { result, text } end
  end
  -- Why the script may not go on now, or nil.
  local function stopped()
    local reason = stopReason(scene, opts, channel, pet)
    if reason then return reason end
    if opts.fromMoment and ns.Stage.performing() then return "expired" end
    if opts.fromMoment and ns.Store.settings().muted then return "muted" end
    if opts.fromMoment and ns.Moments.quietHere() then return "quiet" end
    if opts.icOnly then
      if ns.Moments and ns.Moments.paused() then return "paused" end
      if ns.Persona and not ns.Persona.isIC() then return "ooc" end
    end
  end
  local run
  -- hardware: the step goes out inside the key press or click that played the scene.
  local function sendStep(step, text, parts, heard, done, hardware)
    if ns.Client.chatLocked() then finish("locked", text) return end
    -- A wait can carry this step into a quiet instance, even before it waits for a key.
    local why = stopped()
    if why then finish(why, text) return end
    if step.command then
      if Speaker.runCommand(step.command) then ranCommand = true end
      done()
      return
    end
    if text == "" and not step.emote then done() return end
    local function now()
      local result = sendLine(text, step.emote, channel, parts)
      if result == "blocked" then finish("blocked", text) return end
      anySent = true
      hearSaid(heard)
      ns.Debug.trace(ns.L("DEBUG_SEND", channel, ns.L("DEBUG_NO_HARDWARE"), ns.L("DEBUG_ALOUD")))
      done()
    end
    -- Public tongue lines also post to the hidden realm channel, which needs a hardware event even in instances.
    if RESTRICTED[channel] and not hardware and (ns.Client.chatNeedsHardware() or (parts and #parts > 0)) then
      -- A moment's later step never takes the place of a line the player is waiting to say.
      if opts.fromMoment and ns.Prime.heldByPlayer() then finish("expired", text) return end
      ns.Prime.hold(function()
        if ns.Client.chatLocked() then finish("locked", text) return end
        local reason = stopped()
        if reason then finish(reason, text) return end
        now()
      end, function() finish("expired", text) end, { fromMoment = opts.fromMoment, text = text, scene = scene.name })
    else
      now()
    end
  end
  run = function(index)
    if finished then return end
    if index > #steps then finish((anySent or ranCommand) and "said" or "nolines", firstText) return end
    local why = stopped()
    if why then finish(why, firstText) return end
    local step = steps[index]
    -- The first step was resolved once already (firstText): a second resolve could pick another
    -- {lore} tale than the one the log shows.
    local text, parts, heard = firstText, firstParts, firstHeard
    if index > 1 then
      local resolved
      resolved, heard = resolveToSay(step.text or "", ctx)
      text, parts = spoken(scene, resolved, channel)
    end
    local wait = stepWait(steps, index)
    -- Only a first step sent at once is still inside the press that played the scene; after a
    -- wait (a timer) that press is over, so the step waits for the next one like any other.
    local hardware = opts.hardware and index == 1 and wait == 0
    local function dispatch()
      if finished then return end
      -- An error in a step must still end the script, or it would count as playing (and hold
      -- every moment back) until a reload. The error goes on to the caller's guard.
      local ok, err = pcall(sendStep, step, text, parts, heard, function() run(index + 1) end, hardware)
      if not ok then finish("blocked", text) error(err, 0) end
    end
    if wait > 0 then ns.Client.after(wait, dispatch)
    else dispatch() end
  end
  run(1)
  returned = true
  if queued then
    local result, text = queued[1], queued[2]
    ns.Client.after(0, function() if opts.onResult then opts.onResult(result, text) end end)
  end
  return "primed", firstText, first.emote, channel
end

function Speaker.play(scene, ctx, opts)
  opts = opts or {}
  if not scene then return "noscene" end
  if not scene.enabled then return "disabled" end
  if not opts.ignoreCooldown and Speaker.cooldownLeft(scene) > 0 then return "cooldown" end
  if not groupFits(scene.channel) then return "nogroup" end
  -- A pet scene with no pet out has nobody to speak for: nothing is sent, nor a line used up.
  local pet = scene.channel == "PET" and ns.Client.petName()
  if scene.channel == "PET" and not pet then return "nopet" end
  -- Chat closed to addons for now (Retail 12, in an encounter or a match): nothing is sent, nor
  -- a line used up.
  if ns.Client.chatLocked() then return "locked" end

  -- A scripted scene plays its steps instead of a rotating line (below, after the shared checks).
  local partner = ns.Replies.partner(scene, ctx)
  if type(scene.script) == "table" and #scene.script > 0 and not opts.noScript then
    return playScript(scene, ctx, opts, partner, pet)
  end

  local chosen, chosenText, chosenHeard, chosenParts
  local channel = Speaker.channelFor(scene)
  local line = ns.Rotation.next(scene, function(candidate)
    if not conditionsFit(candidate, ctx) then return false end
    local raw = candidate.fragments and Speaker.assemble(candidate) or candidate.text
    local resolved, heard = resolveToSay(raw, ctx)
    local text, parts = spoken(scene, resolved, channel)
    if text ~= "" or emoteFor(scene, candidate) then
      chosen, chosenText, chosenHeard, chosenParts = candidate, text, heard, parts
      return true
    end
    return false
  end)
  if not line then return "nolines" end

  local text, emote = chosenText, emoteFor(scene, chosen)
  -- Gesture echo: a scene wired to a social.gesture moment that asked for it (echoGesture) answers
  -- the gesture with the matching emote token. The echo replaces the line's own emote when both
  -- exist: one hardware event sends one emote, and the echo is the more specific response.
  local echoEmote = echoEmoteFor(scene, ctx)
  if echoEmote then emote = echoEmote end
  local how = "aloud"
  -- "said", or "blocked" when the game stopped the send or it failed (sendLine).
  local function send()
    if sendLine(text, emote, channel, chosenParts) == "blocked" then return "blocked" end
    lastPlayed[scene.id] = GetTime()   -- the cooldown starts once the send has gone through
    hearSaid(chosenHeard)
    if chosen and chosen.id then lastSaid = { sceneId = scene.id, lineId = chosen.id } end
    noteSaid(scene, partner)
    ns.Debug.trace(ns.L("DEBUG_SEND", channel, ns.L((opts.hardware or how == "primed") and "DEBUG_HARDWARE" or "DEBUG_NO_HARDWARE"), ns.L(HOW[how])))
    return "said"
  end

  if RESTRICTED[channel] and not opts.hardware and (ns.Client.chatNeedsHardware() or (chosenParts and #chosenParts > 0)) then
    -- Held, with its emote token (or as that token alone), for the next key press or click, and
    -- sent from that handler (Prime), while the game counts it as the player's own action. Not
    -- sent if, by then, its scene was deleted or switched off, or its moment switched off.
    local onResult = opts.onResult
    how = "primed"
    ns.Prime.hold(function()
      local reason = stopReason(scene, opts, channel, pet)
      if reason then
        if onResult then onResult(reason, text) end
        return
      end
      if opts.fromMoment and ns.Moments.quietHere() then
        if onResult then onResult("quiet", text) end
        return
      end
      if ns.Client.chatLocked() then
        if onResult then onResult("locked", text) end
        return
      end
      local result = send()
      if onResult then onResult(result, text) end
    end, function()
      if onResult then onResult("expired", text) end
    end, { fromMoment = opts.fromMoment, text = text ~= "" and text or nil, scene = scene.name })
    return "primed", text, emote, channel
  end
  return send(), text, emote, channel
end

-- The scene and line said last this session, { sceneId, lineId }, while both are still in the active
-- voice; else nil. For /mum last.
function Speaker.lastSaid()
  if not lastSaid or not ns.Store.ready() then return nil end
  local scene = ns.Store.scene(lastSaid.sceneId)
  if not scene then return nil end
  for _, line in ipairs(scene.lines or {}) do
    if line.id == lastSaid.lineId then return lastSaid end
  end
  return nil
end

ns.Speaker = Speaker
