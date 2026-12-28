local _, ns = ...

-- A voice can speak a tongue the player writes: the words they send are scrambled, and another
-- Mummer player hears more of the original as their fluency in that tongue rises. No word list
-- ships with the addon. Off during a play unless the director turns it on. Lua 5.1 only.
local Tongue = {}

local CACHE_SECONDS, CACHE_MAX = 10, 40
local MOD = 2147483647

local cache = {}
local warned = false

local function mix(text)
  local h = 0
  for i = 1, #text do h = (h * 33 + text:byte(i)) % MOD end
  return h
end

local function digest(text)
  return string.format("%08x", mix(text) % 4294967296)
end

local function matchCase(source, repl)
  local letters = source:gsub("%A", "")
  if #letters >= 2 and letters:upper() == letters then return repl:upper() end
  if source:sub(1, 1):find("%u") then
    return repl:sub(1, 1):upper() .. repl:sub(2):lower()
  end
  return repl:lower()
end

local WORD_RUN = "[%w'\128-\255]+"

-- A rule's from as the words it looks for, lower case; nil when the from holds anything but words
-- and whitespace, or no word at all: such a rule can never match a whole word or phrase.
local function ruleWords(from)
  if type(from) ~= "string" or not from:match("^[%w'\128-\255%s]+$") then return nil end
  local words = {}
  for word in from:gmatch(WORD_RUN) do words[#words + 1] = word:lower() end
  if #words == 0 then return nil end
  return words
end

-- Whether a rule's from can ever match: words and whitespace only, at least one word. The builder
-- uses this to say when a row it saved can never fire.
function Tongue.matchable(from)
  return ruleWords(from) ~= nil
end

-- The rules compiled for matching: first word (lower case) -> the rules starting there, longest
-- first, so a phrase wins over the single word it starts with. One rule per word sequence, the
-- first saved. Memoized on the rules' content, the way the dialect engine memoizes its lists.
local compiled, compiledKey = nil, nil

local function rulesKey(rules)
  if type(rules) ~= "table" or #rules == 0 then return "" end
  local parts = {}
  for _, rule in ipairs(rules) do
    if type(rule) == "table" then
      parts[#parts + 1] = tostring(rule.from or "") .. "\0" .. tostring(rule.to or "")
    else
      parts[#parts + 1] = ""
    end
  end
  return table.concat(parts, "\1")
end

local function compile(rules)
  local key = rulesKey(rules)
  if key == "" then return nil end
  if compiled and key == compiledKey then return compiled end
  local byFirst, seen = {}, {}
  for _, rule in ipairs(rules) do
    if type(rule) == "table" and type(rule.to) == "string" and rule.to ~= "" and not rule.to:find("[%c|]") then
      local words = ruleWords(rule.from)
      if words then
        local sig = table.concat(words, " ")
        if not seen[sig] then
          seen[sig] = true
          local list = byFirst[words[1]]
          if not list then list = {}; byFirst[words[1]] = list end
          list[#list + 1] = { words = words, to = rule.to }
        end
      end
    end
  end
  for _, list in pairs(byFirst) do
    table.sort(list, function(a, b) return #a.words > #b.words end)
  end
  compiled, compiledKey = byFirst, key
  return byFirst
end

-- Words are replaced whole, a rule first and the scramble list behind it: a word a rule names
-- takes the rule's replacement, and every other word takes a word of the list, chosen by its hash
-- as before. A rule's from may be a phrase; it matches whole words with nothing but whitespace
-- between them, and the longest from wins. With neither rules nor list the text is unchanged.
function Tongue.scramble(text, words, rules)
  if type(text) ~= "string" then return text end
  local byFirst = compile(rules)
  local n = type(words) == "table" and #words or 0
  if not byFirst and n == 0 then return text end
  local out, pos = {}, 1
  while pos <= #text do
    local a, b = text:find(WORD_RUN, pos)
    if not a then
      out[#out + 1] = text:sub(pos)
      break
    end
    out[#out + 1] = text:sub(pos, a - 1)
    local word = text:sub(a, b)
    local list = byFirst and byFirst[word:lower()]
    local placed = false
    if list then
      for _, entry in ipairs(list) do
        local k = #entry.words
        local p, ok = b + 1, true
        for i = 2, k do
          local sa, sb = text:find(WORD_RUN, p)
          if not sa or text:sub(p, sa - 1):find("%S") or text:sub(sa, sb):lower() ~= entry.words[i] then
            ok = false
            break
          end
          p = sb + 1
        end
        if ok then
          out[#out + 1] = matchCase(word, entry.to)
          pos = p
          placed = true
          break
        end
      end
    end
    if not placed then
      local repl = n > 0 and words[(mix(word:lower()) % n) + 1] or nil
      out[#out + 1] = repl and matchCase(word, repl) or word
      pos = b + 1
    end
  end
  return table.concat(out)
end

function Tongue.scrambleText(text, voice)
  if type(text) ~= "string" or text == "" or not ns.Dialect then return text end
  local shielded, kept = ns.Dialect.shielded(text, voice and voice.keepWords)
  return ns.Dialect.restored(Tongue.scramble(shielded, voice and voice.tongueWords, voice and voice.tongueRules), kept)
end

function Tongue.blend(original, translated, fluency)
  fluency = tonumber(fluency) or 0
  if fluency >= 100 then return original end
  if fluency <= 0 then return translated end
  local ow, tw = ns.Split.atoms(original), ns.Split.atoms(translated)
  if #ow ~= #tw then return fluency >= 50 and original or translated end
  local seed = mix(original)
  if seed == 0 then seed = 1 end
  local out = {}
  for i = 1, #ow do
    if ow[i]:find("^%s") then
      out[#out + 1] = ow[i]
    else
      seed = (seed * 16807) % MOD
      out[#out + 1] = (seed % 100) < fluency and ow[i] or tw[i]
    end
  end
  return table.concat(out)
end

-- The original belongs to this send, not to the displayed text. Many words can scramble alike.
function Tongue.package(original, scrambled, voice, wrap)
  local name = voice.tongueName
  local tag = "[" .. name .. "] "
  local extra = wrap and #wrap("") or 0
  local bodyBudget = 255 - #tag - extra
  local origBudget = 255 - #("MUM1:" .. name .. ":12345678:") - extra
  local parts, shown = {}, {}
  local function add(source, body)
    if wrap then source, body = wrap(source), wrap(body) end
    local tagged = tag .. body
    parts[#parts + 1] = { name = name, original = source, body = body, hash = digest(body), tagged = tagged }
    shown[#shown + 1] = tagged
  end
  local function splitPair(source, body)
    local originals = ns.Split.chunks(source, origBudget)
    local bodies = source == body and originals or ns.Split.chunks(body, bodyBudget)
    for i = 1, math.max(#originals, #bodies) do
      add(originals[i] or "…", bodies[i] or "…")
    end
  end
  original, scrambled = ns.Schema.trim(original), ns.Schema.trim(scrambled)
  if scrambled == "" then return original end
  local ow, sw = ns.Split.atoms(original), ns.Split.atoms(scrambled)
  if #ow ~= #sw then
    splitPair(original, scrambled)
  else
    local source, body, space = "", "", ""
    local function flush()
      if body ~= "" then add(source, body) end
      source, body, space = "", "", ""
    end
    for i, piece in ipairs(sw) do
      local word = ow[i]
      if piece:find("^%s") then
        space = piece
      elseif #piece > bodyBudget or #word > origBudget then
        flush()
        splitPair(word, piece)
      else
        if #body + #space + #piece > bodyBudget or #source + #space + #word > origBudget then flush() end
        if body == "" then space = "" end
        source, body = source .. space .. word, body .. space .. piece
        space = ""
      end
    end
    flush()
  end
  return table.concat(shown, " "), parts
end

function Tongue.ready(voice)
  if type(voice) ~= "table" or voice.tongueOn ~= true then return false end
  if type(voice.tongueName) ~= "string" or voice.tongueName == "" then return false end
  if type(voice.tongueWords) == "table" and #voice.tongueWords > 0 then return true end
  local byFirst = compile(voice.tongueRules)
  return byFirst ~= nil and next(byFirst) ~= nil
end

function Tongue.speaking(voice)
  if not Tongue.ready(voice) then return false end
  if ns.Stage and ns.Stage.performing() then
    return ns.Stage.current().tongue == true
  end
  return true
end

function Tongue.fluency(name)
  local char = ns.Store.ready() and ns.Store.char()
  local map = char and char.tongueFluency
  local value = type(map) == "table" and tonumber(map[name]) or 0
  if not value or value < 0 then return 0 end
  if value > 100 then return 100 end
  return value
end

function Tongue.claim(name)
  local char = ns.Store.ready() and ns.Store.char()
  if not char or type(name) ~= "string" or name == "" then return end
  char.tongueFluency = char.tongueFluency or {}
  if (tonumber(char.tongueFluency[name]) or 0) < 100 then char.tongueFluency[name] = 100 end
end

function Tongue.consider(name, sender)
  if type(name) ~= "string" or name == "" then return end
  local me = ns.Comm and ns.Comm.me()
  if sender and me and sender == me then return end
  local char = ns.Store.ready() and ns.Store.char()
  if not char or char.tongueLearn == false then return end
  if ns.random(10) ~= 1 then return end
  local cur = Tongue.fluency(name)
  local gain = 1 - cur / 120
  if gain < 0.5 then gain = 0.5 end
  char.tongueFluency[name] = math.min(100, cur + gain)
end

local PUBLIC = { SAY = true, YELL = true, EMOTE = true }
local function route(channel)
  if PUBLIC[channel] then return "LOCAL" end
  if channel == "RAID_WARNING" then return "RAID" end
  return (channel:gsub("_LEADER$", ""))
end

function Tongue.remember(sender, name, hash, original, channel)
  sender = ns.Comm.fullName(sender)
  if not sender or type(name) ~= "string" or name == "" or #name > 32 or name:find("[%c|%[%]]") then return end
  if type(hash) ~= "string" or #hash ~= 8 or not hash:find("^%x+$") then return end
  if type(original) ~= "string" or #original > 255 or original:find("%c") then return end
  cache[#cache + 1] = { sender = sender, name = name, hash = hash, original = ns.Schema.stripEscapes(original, "double"),
    channel = channel, at = GetTime() }
  if #cache > CACHE_MAX then table.remove(cache, 1) end
end

function Tongue.recall(sender, name, body, channel, lineId)
  if #cache == 0 then return end
  local want, hash, now = ns.Comm.fullName(sender), digest(body), GetTime()
  while cache[1] and now - cache[1].at > CACHE_SECONDS do table.remove(cache, 1) end
  for _, item in ipairs(cache) do
    if item.sender == want and item.name == name and item.hash == hash
        and (not channel or not item.channel or item.channel == channel)
        and (not lineId or not item.lineId or item.lineId == lineId) then
      return item.original, item
    end
  end
end

local function realmAndFaction()
  local realm = (GetRealmName and GetRealmName()) or "Realm"
  local faction = "N"
  if UnitFactionGroup then
    local group = UnitFactionGroup("player")
    if type(group) == "string" and group ~= "" then faction = group:sub(1, 1) end
  end
  return realm, faction
end

local function strippedName(realm, faction)
  local raw = ("Mummer" .. faction .. tostring(realm)):gsub("[^%w]", "")
  if #raw < 2 then raw = "MummerTongue" end
  return raw
end

function Tongue.channelName()
  local realm, faction = realmAndFaction()
  local raw = strippedName(realm, faction)
  -- A short hash of the full realm name and faction rides at the end, so two realms whose
  -- names strip or truncate to the same prefix still never share a channel.
  local suffix = digest(tostring(realm) .. "|" .. faction):sub(1, 5)
  if #raw > 31 - #suffix then raw = raw:sub(1, 31 - #suffix) end
  return raw .. suffix
end

-- The name before the realm hash rode on it. A member of that channel can still be seated
-- when this Mummer loads: an update taken mid-session keeps the membership across a reload,
-- and a client with no temporary channels saved it with the chat settings.
local function legacyChannelName()
  local raw = strippedName(realmAndFaction())
  if #raw > 31 then raw = raw:sub(1, 31) end
  return raw
end

local function channelId(name)
  local id = GetChannelName and GetChannelName(name or Tongue.channelName())
  if type(id) == "number" and id > 0 then return id end
end

local function leaveChannel(name)
  if LeaveChannelByName then pcall(LeaveChannelByName, name) end
end

-- The tongue channel must never take channel 1, where General belongs: a custom channel
-- takes the lowest free slot, so joining before the game's own channels have settled
-- would push General off /1 for the whole session. Joining waits until slot 1 is held,
-- retries on channel updates and on a short timer, and gives up quietly rather than
-- steal the slot. Healing runs the other way too: a channel already found in slot 1
-- (joined by an older Mummer) is left at once and rejoined only under the same rule.
local joinWanted, joinPending, joinTries = false, false, 0
local JOIN_RETRY_SECONDS, JOIN_RETRY_MAX = 2, 15

local function defaultsReady()
  if not GetChannelName then return nil end
  local ok, id, name = pcall(GetChannelName, 1)
  if not ok then return false end
  return type(id) == "number" and id > 0 and type(name) == "string" and name ~= ""
end

local function scheduleJoinRetry()
  if joinPending or joinTries >= JOIN_RETRY_MAX then return end
  if not (ns.Client and ns.Client.after) then return end
  joinPending = true
  ns.Client.after(JOIN_RETRY_SECONDS, function()
    joinPending = false
    joinTries = joinTries + 1
    Tongue.join()
  end)
end

function Tongue.join()
  joinWanted = true
  local name = Tongue.channelName()
  -- Give up the channel named the old way first: this Mummer will never speak on it again.
  -- A leave does not change the roster at once, so while the old channel still reads as
  -- slot 1 nothing is handed back and nothing is joined behind it this call; whichever
  -- channel took the slot, a sender given 1 would put tongue payloads into /1 itself.
  local legacy = legacyChannelName()
  if legacy ~= name then
    local legacyId = channelId(legacy)
    if legacyId then
      leaveChannel(legacy)
      if legacyId == 1 then scheduleJoinRetry() return end
    end
  end
  local id = channelId(name)
  if id == 1 then
    leaveChannel(name)
    scheduleJoinRetry()
    return
  end
  if id then joinWanted = false return id end
  local join = JoinTemporaryChannel or JoinChannelByName
  if not join then return end
  if defaultsReady() ~= true then
    scheduleJoinRetry()
    return
  end
  joinTries = 0
  pcall(join, name)
  local frame = rawget(_G, "DEFAULT_CHAT_FRAME")
  if frame then
    if type(frame.RemoveChannel) == "function" then pcall(frame.RemoveChannel, frame, name)
    elseif ChatFrame_RemoveChannel then pcall(ChatFrame_RemoveChannel, frame, name) end
  end
  id = channelId(name)
  if id == 1 then   -- slot 1 freed itself between the check and the join; do not stay there
    leaveChannel(name)
    scheduleJoinRetry()
    return
  end
  if id then joinWanted = false end
  return id
end

local function warnChannel()
  if warned then return end
  warned = true
  print(ns.L("TONGUE_CHANNEL_FULL"))
end

local function channelSend(part)
  local id = Tongue.join()
  -- A lone pipe is a WoW escape, not a safe chat delimiter.
  local payload = "MUM1:" .. part.name .. ":" .. part.hash .. ":" .. part.original
  if not id or #payload > 255 or not pcall(ns.Client.chat, payload, "CHANNEL", tostring(id)) then warnChannel() end
end

-- The recipient's filter runs synchronously with the visible line. Publish its original first.
function Tongue.publish(part, channel, target)
  local dest = route(channel)
  Tongue.remember(ns.Comm.me(), part.name, part.hash, part.original, dest)
  if dest == "LOCAL" then return channelSend(part) end
  local payload = { n = part.name, h = part.hash, o = part.original }
  if dest == "WHISPER" then
    if target then ns.Comm.send("tongue", payload, target, { high = true }) end
  else
    ns.Comm.send("tongue", payload, nil, { channel = dest, high = true })
  end
end

function Tongue.channelData(text, id)
  if not text or not text:find("^MUM1[:|]") then return end
  if not id or id ~= channelId() then return end
  return text:match("^MUM1[:|](.-)[:|](%x%x%x%x%x%x%x%x)[:|](.*)$")
end

function Tongue.filter(_, event, msg, author, ...)
  if event ~= "CHAT_MSG_CHANNEL" and #cache == 0 then return false end
  msg = ns.Client.readString(msg)
  if not msg then return false end
  if event == "CHAT_MSG_CHANNEL" then
    if not msg:find("^MUM1[:|]") then return false end
    return Tongue.channelData(msg, ns.Client.readNumber(select(6, ...))) ~= nil
  end
  local name, body = msg:match("^%[([^%]]+)%]%s+(.*)$")
  if not name then return false end
  local inform = event == "CHAT_MSG_WHISPER_INFORM"
  local sender = inform and ns.Comm.me() or ns.Comm.fullName(author)
  if not sender then return false end
  local lineId = ns.Client.readNumber(select(9, ...))
  local chan = inform and "WHISPER" or route(event:sub(10))
  local original, item = Tongue.recall(sender, name, body, chan, lineId)
  if not original then return false end
  -- WoW calls the filter once per chat frame for the same line.
  if not item.shown then
    local own = inform or sender == ns.Comm.me()
    item.lineId = lineId
    item.shown = Tongue.blend(original, body, own and 100 or Tongue.fluency(name))
    if not own then Tongue.consider(name, sender) end
  end
  return false, item.shown, author, ...
end

ns.Bus.on("comm.message", function(kind, value, sender, channel)
  if kind ~= "tongue" or type(value) ~= "table" or type(channel) ~= "string" then return end
  Tongue.remember(sender, value.n, value.h, value.o, route(channel))
end)
ns.Client.listen("CHAT_MSG_CHANNEL", function(text, sender, _, _, _, _, _, id)
  text = ns.Client.readString(text)
  if not text or not text:find("^MUM1[:|]") then return end
  local name, hash, original = Tongue.channelData(text, ns.Client.readNumber(id))
  if name and ns.Comm.fullName(sender) ~= ns.Comm.me() then
    Tongue.remember(sender, name, hash, original, "LOCAL")
  end
end)
ns.Client.listen("PLAYER_ENTERING_WORLD", function()
  if ns.Store.ready() and (ns.Store.char().tongueLearn or next(ns.Store.char().tongueFluency)) then Tongue.join() end
end)
ns.Client.listen("CHANNEL_UI_UPDATE", function()
  -- The default channels settling is the signal a deferred join was waiting for, and a
  -- tongue channel noticed in slot 1 is healed the moment the layout changes.
  if channelId() == 1 or joinWanted then Tongue.join() end
end)

local FILTERS = {
  "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
  "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING", "CHAT_MSG_INSTANCE_CHAT",
  "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_WHISPER",
  "CHAT_MSG_WHISPER_INFORM", "CHAT_MSG_CHANNEL",
}
local addFilter = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
if addFilter then
  local wrapped = ns.Guard.wrap(Tongue.filter, "Tongue.filter")
  for _, event in ipairs(FILTERS) do addFilter(event, wrapped) end
end

ns.Tongue = Tongue
