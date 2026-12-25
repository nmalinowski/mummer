local _, ns = ...

-- Social moments: emotes and words aimed at the player, groups, trades and duels. Lua 5.1 only.
-- Detector state is run-time only and is set silently on PLAYER_ENTERING_WORLD, so nothing
-- fires for something that was already true when the addon loaded or the world was entered.
-- Chat text can be unreadable by addons (restricted values); an unreadable message is ignored.
local Client, Moments = ns.Client, ns.Moments

local DUEL_REQUEST_SECONDS = 60
local SELF_CAST_SECONDS = 2   -- a buff this soon after the player cast that spell is their own
local MAX_AURAS = 255         -- a safe upper bound: the scan stops at the last aura

-- A string the addon may read, or nil (Client.readString: a hidden value reads as nil).
local readString = Client.readString

-- A name without its realm; nil for a missing or hidden (secret) name.
local function bare(name)
  name = Client.readString(name)
  if not name then return nil end
  return (name:gsub("%-.*$", ""))
end

-- A chat message and its sender, or nil when either is hidden or the sender is blank.
local function readSpeech(text, sender)
  local message, from = readString(text), readString(sender)
  if not message or not from or from == "" then return nil end
  return message, from
end

local function myName()
  return bare((UnitName("player")))
end

local function isMe(sender)
  local mine = myName()
  return mine ~= nil and bare(sender) == mine
end

-- Whether a unit token stands for the player or the player's pet under another name ("raid3" for
-- the player in a raid, say). A hidden answer is no proof either way and reads as not mine.
local function isMine(unit)
  if type(UnitIsUnit) ~= "function" then return false end
  return Client.readBool(UnitIsUnit(unit, "player")) == true or Client.readBool(UnitIsUnit(unit, "pet")) == true
end

-- The unit tokens a name may stand for, built once.
local LOOK_UNITS = { "target", "mouseover" }

-- The unit token a name stands for, or nil.
local function unitFor(name)
  local wanted = bare(name)
  if not wanted or wanted == "" then return nil end
  for _, unit in ipairs(LOOK_UNITS) do
    if UnitExists(unit) and bare((UnitName(unit))) == wanted then return unit end
  end
end

local function isWordChar(char)
  return char:find("^[%w_]") ~= nil or char:byte() >= 128
end

-- Whole-word, case-insensitive: the word is not touched by a letter, digit or UTF-8 byte on either side.
local function hasWord(text, word)
  if type(word) ~= "string" or word == "" then return false end
  text, word = text:lower(), word:lower()
  local pos = 1
  while true do
    local first, last = text:find(word, pos, true)
    if not first then return false end
    local before, after = first > 1 and text:sub(first - 1, first - 1), last < #text and text:sub(last + 1, last + 1)
    if not (before and isWordChar(before)) and not (after and isWordChar(after)) then return true end
    pos = first + 1
  end
end

-- An emote aimed at the player names them: "you" in the game's language, or their name.
local function aimedAtMe(message)
  return hasWord(message, ns.L("YOU")) or hasWord(message, myName())
end

-- A pattern built from a client global string (Core/Moments.lua).
local matcherFor = Moments.matcherFor

-- social.emoteAtMe ----------------------------------------------------------------------------------

Moments.define({
  type = "social.emoteAtMe", group = "social", family = "social", label = "MOMENT_social.emoteAtMe",
  sentence = function(filters)
    local emote = Moments.filterText(filters, "emote")
    return ns.L("MOMENT_SENTENCE_social.emoteAtMe" .. (emote and "Named" or ""), emote)
  end, tags = { "friendlyTarget" },
  filters = { { key = "emote", kind = "text", default = "", label = "FILTER_emote" } },
  available = function() return Client.supports("CHAT_MSG_TEXT_EMOTE") end,
  start = function(fire)
    Client.listen("CHAT_MSG_TEXT_EMOTE", function(text, sender)
      if not Moments.wanted("social.emoteAtMe") then return end
      local message, from = readSpeech(text, sender)
      if not message or isMe(from) then return end
      if not aimedAtMe(message) then return end
      fire({ targetName = from, targetUnit = unitFor(from) }, function(filters)
        local wanted = filters and filters.emote
        if type(wanted) == "string" and wanted ~= "" and not message:lower():find(wanted:lower(), 1, true) then return false end
        return true
      end)
    end)
  end,
})

-- social.nameSpoken -----------------------------------------------------------------------------------

local function listOf(words)
  local out = {}
  if type(words) ~= "string" then return out end
  for word in words:gmatch("[^,]+") do
    word = word:match("^%s*(.-)%s*$")
    if word ~= "" then out[#out + 1] = word end
  end
  return out
end

-- A name filter's word list, parsed once per distinct text and kept: every /say, /yell and /emote
-- heard in a busy town would otherwise re-parse it for every moment and every candidate. Keyed by
-- the text itself, so an edit reads as a new list; the cache is bounded and wiped when it fills.
local wordLists, wordListKeys = {}, 0
local WORD_LISTS_MAX = 64
local NO_WORDS = {}
local function wordsOf(filters)
  local raw = filters and filters.words
  if type(raw) ~= "string" then return NO_WORDS end
  local words = wordLists[raw]
  if not words then
    if wordListKeys >= WORD_LISTS_MAX then wipe(wordLists); wordListKeys = 0 end
    words = listOf(raw)
    wordLists[raw], wordListKeys = words, wordListKeys + 1
  end
  return words
end

-- Titles an RP name may open with; the name the player answers to is the word after them.
local HONORIFICS = {
  sir = true, dame = true, lady = true, lord = true, master = true, mistress = true, madam = true,
  madame = true, miss = true, mister = true, mr = true, ["mr."] = true, mrs = true, ["mrs."] = true,
  ms = true, ["ms."] = true, dr = true, ["dr."] = true, doctor = true, captain = true, commander = true,
  general = true, sergeant = true, lieutenant = true, father = true, mother = true, brother = true,
  sister = true, king = true, queen = true, prince = true, princess = true, baron = true,
  baroness = true, count = true, countess = true, duke = true, duchess = true, archmage = true,
  magister = true, high = true, elder = true, the = true,
}

-- The names the player answers to: the game name, the whole RP name, and the RP name's first word
-- that is not a title ("Sir Aldric Vane" answers to "Aldric", never to "sir").
-- Asked of the roleplay addon at most every NAMES_SECONDS (every /say, /yell and /emote heard asks
-- for them, several a second in a busy town), and again at once when the profile changes.
local NAMES_SECONDS = 5
local namesCache, namesAt
local function ownNames()
  local now = GetTime()
  if namesCache and namesAt and now - namesAt < NAMES_SECONDS then return namesCache end
  local names = { myName() }
  local rp = ns.Persona.myName()
  if type(rp) == "string" and rp:find("%S") then
    names[#names + 1] = rp:match("^%s*(.-)%s*$")
    for word in rp:gmatch("%S+") do
      if not HONORIFICS[word:lower()] then names[#names + 1] = word break end
    end
  end
  namesCache, namesAt = names, now
  return names
end
local function forgetNames() namesCache = nil end
ns.Bus.on("persona.changed", forgetNames)
ns.Bus.on("persona.profileChanged", forgetNames)

local function anyWord(text, words)
  for _, word in ipairs(words) do
    if hasWord(text, word) then return true end
  end
  return false
end

Moments.define({
  type = "social.nameSpoken", group = "social", family = "social", label = "MOMENT_social.nameSpoken",
  sentence = function(filters)
    local words = Moments.filterText(filters, "words")
    return ns.L("MOMENT_SENTENCE_social.nameSpoken" .. (words and "Words" or ""), words)
  end, tags = { "friendlyTarget" },
  filters = { { key = "words", kind = "text", default = "", label = "FILTER_words" } },
  available = function() return Client.supports("CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE") end,
  start = function(fire)
    local function heard(text, sender)
      if not Moments.wanted("social.nameSpoken") then return end   -- every /say nearby otherwise
      local message, from = readSpeech(text, sender)
      if not message or isMe(from) then return end
      local named = anyWord(message, ownNames())
      local any = named
      if not any then
        for _, moment in ipairs(ns.Store.voice().moments) do
          if moment.type == "social.nameSpoken" and moment.enabled
              and anyWord(message, wordsOf(moment.filters)) then
            any = true
            break
          end
        end
      end
      if not any then return end
      fire({ targetName = from, targetUnit = unitFor(from) }, function(filters)
        return named or anyWord(message, wordsOf(filters))
      end)
    end
    for _, event in ipairs({ "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE" }) do Client.listen(event, heard) end
  end,
})

-- social.gesture --------------------------------------------------------------------------------------

-- The common aimed gestures, by the words the client's own emote text uses for them. The text is the
-- client's, so this reads the player's game language; clients in another language fall back on the
-- generic social.emoteAtMe above, whose filter is free text.
local GESTURES = {
  wave = { "waves at you", "waves to you" },
  bow = { "bows to you", "bows before you" },
  salute = { "salutes you" },
  laugh = { "laughs at you", "laughs with you" },
  rude = { "rude gesture", "obscene gesture", "tongue out at you" },
  nod = { "nods at you", "nods to you" },
  point = { "points at you" },
  cheer = { "cheers for you", "cheers you on" },
  clap = { "claps for you", "applauds you" },
}

local function gestureKind(message)
  local lowered = message:lower()
  for kind, phrases in pairs(GESTURES) do
    for _, phrase in ipairs(phrases) do
      if lowered:find(phrase, 1, true) then return kind end
    end
  end
end

Moments.define({
  type = "social.gesture", group = "social", family = "social", label = "MOMENT_social.gesture",
  sentence = function(filters)
    local kind = Moments.filterChoice(filters, "kind")
    return ns.L("MOMENT_SENTENCE_social.gesture" .. (kind and ("_" .. kind) or ""))
  end, tags = { "friendlyTarget" },
  filters = { { key = "kind", kind = "choice", default = "any",
    choices = { "any", "wave", "bow", "salute", "laugh", "rude", "nod", "point", "cheer", "clap" },
    label = "FILTER_gesture" } },
  available = function() return Client.supports("CHAT_MSG_TEXT_EMOTE") end,
  start = function(fire)
    Client.listen("CHAT_MSG_TEXT_EMOTE", function(text, sender)
      if not Moments.wanted("social.gesture") then return end
      local message, from = readSpeech(text, sender)
      if not message or isMe(from) then return end
      if not aimedAtMe(message) then return end
      local kind = gestureKind(message)
      if not kind then return end
      fire({ targetName = from, targetUnit = unitFor(from), gesture = kind }, function(filters)
        local wanted = filters and filters.kind
        return wanted == nil or wanted == "" or wanted == "any" or wanted == kind
      end)
    end)
  end,
})

-- social.buffed -------------------------------------------------------------------------------------

-- Someone casts a helpful spell on you: a helpful aura appears that you did not cast yourself.
-- Self-casts are recognized by their source where the client says, and otherwise by a spell you
-- just successfully cast yourself. The aura's name travels in ctx.buffName ({buff}).
-- Helpful aura at index i: done = true past the last aura; otherwise done = false with readable
-- name/spellId/source/unowned (name == nil when hidden).
local function readAuraAt(modern, i)
  if modern then
    local data = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
    if not data then return true end
    local fromPlayer = Client.readBool(data.isFromPlayerOrPlayerPet) == true
    return false, readString(data.name), Client.readNumber(data.spellId), readString(data.sourceUnit), not fromPlayer
  end
  -- name, icon, count, dispelType, duration, expires, caster, stealable, nameplateShowPersonal,
  -- spellId, canApplyAura, isBossAura, castByPlayer (the flag AuraData calls isFromPlayerOrPlayerPet).
  local auraName, _, _, _, _, _, caster, _, _, auraId, _, _, castByPlayer = UnitAura("player", i, "HELPFUL")
  if not auraName then return true end
  return false, readString(auraName), Client.readNumber(auraId), readString(caster), Client.readable(castByPlayer) == false
end

-- Scans helpful auras into outKeys (reused across looks) and allocates an entry only for auras
-- absent from before, so routine UNIT_AURA refreshes allocate nothing.
local function scanAuras(outKeys, before)
  local modern = Client.has("C_UnitAuras.GetAuraDataByIndex")
  if not modern and type(UnitAura) ~= "function" then return false end
  wipe(outKeys)
  local added
  for i = 1, MAX_AURAS do
    local ok, done, name, spellId, source, unowned = pcall(readAuraAt, modern, i)
    if not ok then return false end
    if done then break end                                               -- past the last aura
    if name == nil then return false end                                 -- a hidden aura: skip this look
    local key = spellId and ("id" .. spellId) or name
    outKeys[key] = true
    if before and not before[key] then
      added = added or {}
      added[#added + 1] = { key = key, name = name, source = source, unowned = unowned }
    end
  end
  return true, added
end

-- Who gave a buff: { short, name (with realm when not yours), target (as /target spells it),
-- unit, buff }. With no name for the caster (a passer-by the client has no unit for, a hidden name,
-- a client that cannot say), the line has nobody to name: {target.name} is the voice's fallback
-- word, never whoever happens to be targeted, which is often the player.
local function giftOf(aura)
  if not (aura.source and UnitExists(aura.source)) then return { buff = aura.name } end
  -- A pet's buff (an imp's Blood Pact) is thanked, but no pet is owed a buff back.
  if UnitIsPlayer and Client.readBool(UnitIsPlayer(aura.source)) == false then return { buff = aura.name } end
  local name, realm = UnitName(aura.source)
  name, realm = readString(name), readString(realm)
  if not name then return { buff = aura.name } end
  local target = realm and realm ~= "" and (name .. "-" .. realm) or name
  return { short = bare(name), name = target, target = target, unit = aura.source, buff = aura.name }
end

Moments.define({
  type = "social.buffed", group = "social", family = "social", label = "MOMENT_social.buffed",
  sentence = function(filters)
    local name = Moments.filterText(filters, "name")
    return ns.L("MOMENT_SENTENCE_social.buffed" .. (name and "Named" or ""), name)
  end, tags = { "friendlyTarget" },
  filters = { { key = "name", kind = "text", default = "", label = "FILTER_name" } },
  available = function()
    return Client.supports("UNIT_AURA", "UNIT_SPELLCAST_SUCCEEDED", "PLAYER_ENTERING_WORLD")
      and (Client.has("C_UnitAuras.GetAuraDataByIndex") or Client.has("UnitAura"))
  end,
  start = function(fire)
    local keysA, keysB = {}, {}
    local previous   -- points to keysA or keysB at the last good look; nil until one is read
    local selfCasts = {}   -- [key] = GetTime() of a spell the player just cast successfully
    -- Every aura scan is skipped while no buffed moment is switched on, and the state is forgotten
    -- then: the first look after one is switched on only seeds it, so no old buff fires.
    -- Favors (Core/Favours.lua) hear every buff too, while the buff back card is on.
    local function wanted()
      if Moments.wanted("social.buffed") or (ns.Favours and ns.Favours.enabled()) then return true end
      previous = nil
      return false
    end
    local function nextSlot() return previous == keysA and keysB or keysA end
    local function baseline()
      wipe(selfCasts)
      if not wanted() then return end
      local slot = nextSlot()
      if not scanAuras(slot) then wipe(slot) end
      previous = slot
    end
    Client.listen("PLAYER_ENTERING_WORLD", baseline)
    -- The fight's buffs become the baseline the moment combat ends, so the first buff after it is heard.
    Client.listen("PLAYER_REGEN_ENABLED", function()
      if not wanted() then return end
      local slot = nextSlot()
      if scanAuras(slot) then previous = slot end
    end)
    -- Modern clients send (unit, castGUID, spellID); older ones (unit, spell, rank, lineID, spellID).
    Client.listenUnit("UNIT_SPELLCAST_SUCCEEDED", "player", function(unit, _, spellId, _, olderSpellId)
      if readString(unit) ~= "player" or not wanted() or Client.readable(UnitAffectingCombat("player")) then return end
      local id = Client.readNumber(spellId) or Client.readNumber(olderSpellId)
      local at = GetTime()
      if id then selfCasts["id" .. id] = at end
      local name = id and Client.spellName(id)
      if name then selfCasts[name] = at end
    end)
    Client.listenUnit("UNIT_AURA", "player", function(unit, info)
      if unit ~= "player" or not wanted() then return end
      -- Like self.eat, the scan waits until combat ends: auras change most there, and a buff picked
      -- up mid-fight simply becomes part of the next baseline instead of firing late.
      if Client.readable(UnitAffectingCombat("player")) then previous = nil return end
      if previous and not Client.auraListChanged(info) then return end   -- only a refresh: nothing new
      local before = previous
      local slot = nextSlot()
      local ok, added = scanAuras(slot, before)
      if not ok then previous = nil return end
      previous = slot
      if not before or not added then return end   -- seeding, or nothing new
      local at = GetTime()
      local said = false
      for _, aura in ipairs(added) do
        local selfCast = aura.unowned or aura.source == "player" or aura.source == "pet"
          or (aura.source and isMine(aura.source))
          or (selfCasts[aura.key] and at - selfCasts[aura.key] < SELF_CAST_SECONDS)
        if not selfCast then
          local gift = giftOf(aura)
          ns.Bus.emit("favour.gift", gift)
          -- One line for one look, however many buffs it found.
          if not said and Moments.wanted("social.buffed") then
            local outcome = fire({ buffName = aura.name, targetName = gift.short, targetUnit = gift.unit,
                   targetUnknown = gift.short == nil or nil }, function(filters)
              local wantedName = filters and filters.name
              if type(wantedName) == "string" and wantedName ~= ""
                and not aura.name:lower():find(wantedName:lower(), 1, true) then
                return false
              end
              return true
            end)
            if outcome then said = true end
          end
        end
      end
    end)
  end,
})

-- social.resurrected and social.cured ---------------------------------------------------------------

-- Somebody raised you (their offer, then you are alive again: Core/Favours.lua) or took a curse,
-- poison, disease or magic off you (the combat log, where it is open, read only while the moment
-- is on). {target.name} is who did it; the favor ledger keeps both.
local function thank(fire, name)
  local short = bare(name)
  if short then fire({ targetName = short, targetUnit = unitFor(short) }) end
end

local function logOpen()
  return Client.supports("COMBAT_LOG_EVENT_UNFILTERED") and Client.has("CombatLogGetCurrentEventInfo")
end

local FRIENDLY = 16   -- COMBATLOG_OBJECT_REACTION_FRIENDLY (0x10), a bit of a unit's flags

-- A friendly player's dispel that took a curse, poison, disease or magic off you: their name and
-- the spell, or nil. An enemy's purge of your buff is no cure.
local function dispelOnMe()
  local ok, _, subevent, _, sourceGuid, sourceName, sourceFlags, _, destGuid, _, _, _, _, spellName,
    _, _, _, _, auraType = pcall(CombatLogGetCurrentEventInfo)
  if not ok or Client.readable(subevent) ~= "SPELL_DISPEL" then return nil end
  if Client.readable(auraType) ~= "DEBUFF" then return nil end
  local flags = Client.readable(sourceFlags)
  if type(flags) ~= "number" or math.floor(flags / FRIENDLY) % 2 == 0 then return nil end
  local me = readString(UnitGUID("player"))
  if not me or readString(destGuid) ~= me then return nil end
  local source = readString(sourceGuid)
  if not source or source == me or not source:find("^Player%-") then return nil end
  return readString(sourceName), readString(spellName)
end

Moments.define({
  type = "social.resurrected", group = "social", family = "social", label = "MOMENT_social.resurrected",
  sentence = Moments.plain("MOMENT_SENTENCE_social.resurrected"), tags = { "friendlyTarget" },
  available = function() return Client.supports("RESURRECT_REQUEST", "PLAYER_ALIVE", "PLAYER_UNGHOST") end,
  start = function(fire) ns.Bus.on("favour.raised", function(name) thank(fire, name) end) end,
})

Moments.define({
  type = "social.buffedBack", group = "social", family = "social", label = "MOMENT_social.buffedBack",
  sentence = Moments.plain("MOMENT_SENTENCE_social.buffedBack"), tags = { "friendlyTarget" },
  available = function() return Client.supports("UNIT_SPELLCAST_SUCCEEDED") end,
  start = function(fire) ns.Bus.on("favour.returned", function(name) thank(fire, name) end) end,
})

Moments.define({
  type = "social.cured", group = "social", family = "social", label = "MOMENT_social.cured",
  sentence = Moments.plain("MOMENT_SENTENCE_social.cured"), tags = { "friendlyTarget" },
  available = logOpen,
  start = function(fire)
    local wantCured = false
    local function refreshCured()
      wantCured = ns.Store and ns.Store.ready() and Moments.wanted("social.cured") or false
    end
    Client.listen("PLAYER_ENTERING_WORLD", refreshCured)
    ns.Bus.on("store.loaded", refreshCured)
    ns.Bus.on("store.changed", function(what)
      if what == "moment" or what == "scene" or what == "voice" or what == "active" then refreshCured() end
    end)
    refreshCured()
    Client.listen("COMBAT_LOG_EVENT_UNFILTERED", function()
      if not wantCured then return end
      local name, spell = dispelOnMe()
      if not name then return end
      ns.Bus.emit("favour.cured", name, spell)
      thank(fire, name)
    end)
  end,
})

-- social.whisper ------------------------------------------------------------------------------------

Moments.define({
  type = "social.whisper", group = "social", family = "social", label = "MOMENT_social.whisper",
  sentence = Moments.plain("MOMENT_SENTENCE_social.whisper"), tags = { "friendlyTarget" },
  available = function() return Client.supports("CHAT_MSG_WHISPER") end,
  start = function(fire)
    Client.listen("CHAT_MSG_WHISPER", function(text, sender)
      if not Moments.wanted("social.whisper") then return end
      local message, from = readSpeech(text, sender)
      if not message or isMe(from) then return end
      fire({ targetName = from, targetUnit = unitFor(from), whisper = message })
    end)
  end,
})

-- Groups --------------------------------------------------------------------------------------------

local function groupMoment(momentType, joining)
  Moments.define({
    type = momentType, group = "social", family = "social", label = "MOMENT_" .. momentType, sentence = Moments.plain("MOMENT_SENTENCE_" .. momentType),
    available = function() return Client.supports("GROUP_ROSTER_UPDATE") and Client.has("IsInGroup") end,
    start = function(fire)
      local previous   -- whether the player was in a group at the last look; nil before the world is entered
      Client.listen("PLAYER_ENTERING_WORLD", function() previous = Client.readable(IsInGroup()) and true or false end)
      Client.listen("GROUP_ROSTER_UPDATE", function()
        local now = Client.readable(IsInGroup()) and true or false
        local before = previous
        previous = now
        if before == nil or before == now then return end
        if now == joining then fire({}) end
      end)
    end,
  })
end
groupMoment("social.groupJoin", true)
groupMoment("social.groupLeave", false)

-- social.trade --------------------------------------------------------------------------------------

Moments.define({
  type = "social.trade", group = "social", family = "social", label = "MOMENT_social.trade",
  sentence = Moments.plain("MOMENT_SENTENCE_social.trade"),
  available = function() return Client.supports("TRADE_SHOW") end,
  start = function(fire)
    Client.listen("TRADE_SHOW", function()
      local name = UnitExists("npc") and readString((UnitName("npc"))) or nil
      if name and name ~= "" then
        fire({ targetName = name, targetUnit = "npc" })
      else
        fire({})
      end
    end)
  end,
})

-- Duels ---------------------------------------------------------------------------------------------

Moments.define({
  type = "social.duelStart", group = "social", family = "social", label = "MOMENT_social.duelStart",
  sentence = Moments.plain("MOMENT_SENTENCE_social.duelStart"),
  available = function() return Client.supports("DUEL_REQUESTED", "START_TIMER") end,
  start = function(fire)
    local challenger, asked   -- the other duellist, and GetTime() when the duel was asked for
    local function requested(name) challenger, asked = readString(name), GetTime() end
    Client.listen("DUEL_REQUESTED", requested)
    -- Retail asks for a duel to the death with an event of its own.
    if Client.supports("DUEL_TO_THE_DEATH_REQUESTED") then Client.listen("DUEL_TO_THE_DEATH_REQUESTED", requested) end
    -- A duel the player asks for raises no DUEL_REQUESTED on their side; a post-hook on StartDuel
    -- (unit token or name) arms the same state. hooksecurefunc replaces nothing of the game's.
    if type(rawget(_G, "StartDuel")) == "function" and type(_G.hooksecurefunc) == "function" then
      hooksecurefunc("StartDuel", ns.Guard.wrap(function(who)
        local name = readString(who)
        -- /duel typed alone passes its empty text, and the game challenges the target.
        local bareCommand = name == "" or (name == nil and not Client.isSecret(who) and who == nil)
        if bareCommand then name = "target" end
        if not name then return end
        if UnitExists(name) then
          name = readString((UnitName(name)))
        elseif bareCommand then
          return   -- no target: no duel
        end
        challenger, asked = name and bare(name), GetTime()
      end, "StartDuel"))
    end
    if Client.supports("DUEL_FINISHED") then
      Client.listen("DUEL_FINISHED", function() challenger, asked = nil, nil end)
    end
    -- The duel's countdown is the PvP one (Enum.StartTimerType.PvPBeginTimer, 0); a group's
    -- /countdown or a keystone's is another type and leaves the request standing.
    local pvpTimer = 0
    pcall(function()
      local value = Client.readNumber(Enum.StartTimerType.PvPBeginTimer)
      if value then pvpTimer = value end
    end)
    Client.listen("START_TIMER", function(timerType)
      if not asked then return end
      if timerType ~= nil and Client.readNumber(timerType) ~= pvpTimer then return end
      local name, at = challenger, asked
      challenger, asked = nil, nil
      if GetTime() - at > DUEL_REQUEST_SECONDS then return end
      fire({ targetName = name, targetUnit = name and unitFor(name) or nil })
    end)
  end,
})

local function duelResult(momentType, playerWins)
  Moments.define({
    type = momentType, group = "social", family = "milestone", label = "MOMENT_" .. momentType, sentence = Moments.plain("MOMENT_SENTENCE_" .. momentType),
    available = function()
      return Client.supports("CHAT_MSG_SYSTEM")
        and (matcherFor(_G.DUEL_WINNER_KNOCKOUT) ~= nil or matcherFor(_G.DUEL_WINNER_RETREAT) ~= nil)
    end,
    start = function(fire)
      -- Both strings put the winner first (%1$s) and the loser second, whatever the word order.
      local matchers = {}
      local knockout = matcherFor(_G.DUEL_WINNER_KNOCKOUT)
      if knockout then matchers[#matchers + 1] = knockout end
      local retreat = matcherFor(_G.DUEL_WINNER_RETREAT)
      if retreat then matchers[#matchers + 1] = retreat end
      Client.listen("CHAT_MSG_SYSTEM", function(text)
        if not Moments.wanted(momentType) then return end
        local message = readString(text)
        if not message then return end
        local found
        for _, match in ipairs(matchers) do
          found = match(message)
          if found then break end
        end
        if not found then return end
        local winner, loser = found[1], found[2]
        if type(winner) ~= "string" or type(loser) ~= "string" then return end
        local other
        if playerWins and isMe(winner) then other = loser end
        if not playerWins and isMe(loser) then other = winner end
        if not other then return end
        fire({ targetName = other, targetUnit = unitFor(other) })
      end)
    end,
  })
end
duelResult("social.duelWon", true)
duelResult("social.duelLost", false)

-- Meetings -------------------------------------------------------------------------------------------

-- A meeting (social.firstMeet, social.meetAgain, defined in Core/Memory.lua) takes a roleplay signal,
-- never a click on someone: they aim an emote at me or speak my name in /say or /e, or I aim an emote
-- at a player or speak in /say or /e with a player near me targeted. Memory.meet then leaves out
-- instances, myself and my group, and counts each person once an encounter.

-- CheckInteractDistance index 4 reaches about 28 yards, about as far as /say carries.
local NEAR_INDEX = 4

-- The target when it is a player other than me, by name; nil otherwise.
local function otherPlayerTarget()
  if not UnitExists("target") or Client.readBool(UnitIsPlayer("target")) ~= true or isMine("target") then return nil end
  return readString((UnitName("target")))
end

-- Whether the target is near enough to hear /say. Unknown (no API, combat, a hidden answer) counts
-- as near: the target and the words are the signal, the distance only rules out the far away.
local function targetNear()
  if type(CheckInteractDistance) ~= "function" or InCombatLockdown() then return true end
  local ok, near = pcall(CheckInteractDistance, "target", NEAR_INDEX)
  if not ok then return true end
  return Client.readBool(near) ~= false
end

local function meetingSignal(event, text, sender)
  if not ns.Memory.meetingsHere() then return end   -- nobody is met in an instance: no look at all
  local message, from = readSpeech(text, sender)
  if not message then return end
  if isMe(from) then
    -- My own words or emote: a meeting with the player I have targeted, when it reaches them.
    local name = otherPlayerTarget()
    if not name then return end
    if event == "CHAT_MSG_TEXT_EMOTE" then
      -- A game emote aimed at the target names them ("You wave at Vex.").
      if not hasWord(message, bare(name)) then return end
    elseif not targetNear() then
      return
    end
    ns.Memory.meet(name, "target")
    return
  end
  local aimed
  if event == "CHAT_MSG_TEXT_EMOTE" then
    aimed = aimedAtMe(message)
  else
    aimed = anyWord(message, ownNames())
  end
  if aimed then ns.Memory.meet(from, unitFor(from)) end
end

for _, event in ipairs({ "CHAT_MSG_TEXT_EMOTE", "CHAT_MSG_SAY", "CHAT_MSG_EMOTE" }) do
  Client.listen(event, function(text, sender) meetingSignal(event, text, sender) end)
end
