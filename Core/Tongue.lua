local _, ns = ...

-- A voice can speak a tongue the player writes: the words they send are scrambled, and another
-- Mummer player hears more of the original as their fluency in that tongue rises. No word list
-- ships with the addon. Off during a play unless the director turns it on. Lua 5.1 only.
local Tongue = {}

local CACHE_SECONDS, CACHE_MAX = 10, 40
local MOD = 2147483647

local cache = {}
local notes, noteOrder = {}, {}
local warned = false
local joined = false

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

function Tongue.scramble(text, words)
  if type(text) ~= "string" or type(words) ~= "table" or #words == 0 then return text end
  local n = #words
  local out, pos = {}, 1
  while pos <= #text do
    local a, b = text:find("[%w'\128-\255]+", pos)
    if not a then
      out[#out + 1] = text:sub(pos)
      break
    end
    out[#out + 1] = text:sub(pos, a - 1)
    local word = text:sub(a, b)
    local repl = words[(mix(word:lower()) % n) + 1]
    out[#out + 1] = matchCase(word, repl)
    pos = b + 1
  end
  return table.concat(out)
end

function Tongue.scrambleText(text, voice)
  if type(text) ~= "string" or text == "" or not ns.Dialect then return text end
  local shielded, kept = ns.Dialect.shielded(text, voice and voice.keepWords)
  return ns.Dialect.restored(Tongue.scramble(shielded, voice.tongueWords), kept)
end

local function pieces(text)
  local out, pos = {}, 1
  while pos <= #text do
    local s, e = text:find("%s+", pos)
    if s == pos then
      out[#out + 1] = text:sub(s, e)
      pos = e + 1
    else
      local stop = s and (s - 1) or #text
      if stop >= pos then out[#out + 1] = text:sub(pos, stop) end
      pos = stop + 1
    end
  end
  return out
end

local function safe(text)
  if not ns.Schema then return text end
  text = ns.Schema.stripEscapes(tostring(text or ""), "double")
  return ns.Schema.trim((text:gsub("%c", " ")))
end

function Tongue.blend(original, translated, fluency)
  fluency = tonumber(fluency) or 0
  if fluency >= 100 then return original end
  if fluency <= 0 then return translated end
  local ow, tw = pieces(original), pieces(translated)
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

local function rememberNote(display, parts)
  if notes[display] then return end
  notes[display] = parts
  noteOrder[#noteOrder + 1] = display
  if #noteOrder > 30 then notes[table.remove(noteOrder, 1)] = nil end
end

function Tongue.partsFor(text)
  return notes[text]
end

-- Pair original and scrambled text into chat-sized pieces. Each piece carries the tongue's name
-- in brackets. The original travels beside it so a listener can blend. A piece must fit both the
-- chat line (tag + scrambled body) and the hidden channel payload (MUM1|name|hash|original), so
-- the original's bytes are budgeted too: scrambling can shrink words and free room the original
-- then needs.
function Tongue.package(original, scrambled, voice)
  local name = voice.tongueName
  local tag = "[" .. name .. "] "
  local bodyBudget = 255 - #tag
  local origBudget = 255 - (#("MUM1|" .. name .. "|") + 9)   -- hash is 8 hex digits and a pipe
  if bodyBudget < 8 then bodyBudget = 8 end
  if origBudget < 8 then origBudget = 8 end
  local ow, sw = pieces(original), pieces(scrambled)
  if #ow ~= #sw then
    local body = safe(scrambled)
    if #tag + #body > 255 and ns.Dialect then body = ns.Dialect.fit(body, bodyBudget) end
    local source = safe(original)
    if #source > origBudget and ns.Dialect then source = ns.Dialect.fit(source, origBudget) end
    local tagged = tag .. body
    local parts = { { name = name, body = body, original = source, hash = digest(body), tagged = tagged } }
    rememberNote(tagged, parts)
    return tagged
  end
  local parts, ob, sb, size, osize = {}, {}, {}, 0, 0
  local function flush()
    if #sb == 0 then return end
    local body = safe(table.concat(sb))
    local source = safe(table.concat(ob))
    ob, sb, size, osize = {}, {}, 0, 0
    if body == "" then return end
    parts[#parts + 1] = {
      name = name, body = body, original = source, hash = digest(body), tagged = tag .. body,
    }
  end
  for i = 1, #sw do
    local piece, source = sw[i], ow[i]
    if piece:find("^%s") then
      if size > 0 and size + #piece <= bodyBudget and osize + #source <= origBudget then
        sb[#sb + 1] = piece
        ob[#ob + 1] = source
        size = size + #piece
        osize = osize + #source
      end
    elseif #piece > bodyBudget or #source > origBudget then
      flush()
      local fitted = ns.Dialect and ns.Dialect.fit(piece, bodyBudget) or piece:sub(1, bodyBudget)
      local fittedSource = ns.Dialect and ns.Dialect.fit(source, origBudget) or source:sub(1, origBudget)
      sb[1], ob[1], size, osize = fitted, fittedSource, #fitted, #fittedSource
      flush()
    elseif size > 0 and (size + #piece > bodyBudget or osize + #source > origBudget) then
      flush()
      sb[1], ob[1], size, osize = piece, source, #piece, #source
    else
      sb[#sb + 1], ob[#ob + 1] = piece, source
      size = size + #piece
      osize = osize + #source
    end
  end
  flush()
  if #parts == 0 then return original end
  local shown = {}
  for i, part in ipairs(parts) do shown[i] = part.tagged end
  local display = table.concat(shown, " ")
  rememberNote(display, parts)
  return display
end

function Tongue.ready(voice)
  return type(voice) == "table" and voice.tongueOn == true
    and type(voice.tongueName) == "string" and voice.tongueName ~= ""
    and type(voice.tongueWords) == "table" and #voice.tongueWords > 0
end

function Tongue.speaking(voice)
  if not Tongue.ready(voice) then return false end
  if ns.Stage and ns.Stage.performing() then
    local settings = ns.Store.settings()
    return settings and settings.stageTongue == true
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

local function senderKey(sender)
  if ns.Comm and ns.Comm.fullName then return ns.Comm.fullName(sender) or sender end
  return sender
end

function Tongue.remember(sender, name, hash, original)
  if type(hash) ~= "string" or type(original) ~= "string" then return end
  local now = GetTime and GetTime() or 0
  cache[#cache + 1] = { sender = senderKey(sender), name = name, hash = hash, original = original, at = now }
  while #cache > CACHE_MAX do table.remove(cache, 1) end
end

function Tongue.recall(sender, name, body)
  local want = senderKey(sender)
  local hash = digest(body)
  local now = GetTime and GetTime() or 0
  for i = #cache, 1, -1 do
    local item = cache[i]
    if now - item.at > CACHE_SECONDS then
      table.remove(cache, i)
    elseif item.sender == want and item.name == name and item.hash == hash then
      return item.original
    end
  end
end

function Tongue.channelName()
  local realm = (GetRealmName and GetRealmName()) or "Realm"
  local faction = "N"
  if UnitFactionGroup then
    local group = UnitFactionGroup("player")
    if type(group) == "string" and group ~= "" then faction = group:sub(1, 1) end
  end
  local raw = ("Mummer" .. faction .. tostring(realm)):gsub("[^%w]", "")
  if #raw > 31 then raw = raw:sub(1, 31) end
  if #raw < 2 then raw = "MummerTongue" end
  return raw
end

function Tongue.join()
  local name = Tongue.channelName()
  if GetChannelName then
    local id = GetChannelName(name)
    if type(id) == "number" and id > 0 then return id end
  end
  if JoinChannelByName then pcall(JoinChannelByName, name) end
  local frame = rawget(_G, "DEFAULT_CHAT_FRAME")
  if frame and ChatFrame_RemoveChannel then pcall(ChatFrame_RemoveChannel, frame, name) end
  return nil
end

local function warnChannel()
  if warned then return end
  warned = true
  print(ns.L("TONGUE_CHANNEL_FULL"))
end

local function channelSend(part)
  if not joined then
    joined = true
    Tongue.join()
  end
  local id = GetChannelName and GetChannelName(Tongue.channelName())
  if type(id) ~= "number" or id <= 0 then
    warnChannel()
    return
  end
  local payload = "MUM1|" .. part.name .. "|" .. part.hash .. "|" .. part.original
  if #payload > 255 then
    warnChannel()
    return
  end
  ns.Client.chat(payload, "CHANNEL", tostring(id))
end

local GROUP = {
  PARTY = true, PARTY_LEADER = true, RAID = true, RAID_LEADER = true, RAID_WARNING = true,
  INSTANCE_CHAT = true, INSTANCE_CHAT_LEADER = true,
}

function Tongue.publish(parts, channel, target)
  if type(parts) ~= "table" then return end
  local me = ns.Comm and ns.Comm.me()
  for _, part in ipairs(parts) do
    if me then Tongue.remember(me, part.name, part.hash, part.original) end
    local payload = { n = part.name, h = part.hash, o = part.original }
    if channel == "SAY" or channel == "YELL" or channel == "EMOTE" then
      channelSend(part)
      if ns.Comm and ns.Comm.groupChannel and ns.Comm.groupChannel() then ns.Comm.send("tongue", payload) end
    elseif channel == "GUILD" or channel == "OFFICER" then
      if ns.Comm then ns.Comm.send("tongue", payload, nil, { channel = channel }) end
    elseif GROUP[channel] then
      if ns.Comm then ns.Comm.send("tongue", payload) end
    elseif channel == "WHISPER" and target and ns.Comm then
      ns.Comm.send("tongue", payload, target)
    end
  end
end

function Tongue.filter(_, msg, author, ...)
  if type(msg) ~= "string" then return false end
  if msg:sub(1, 5) == "MUM1|" then return true end
  local name, body = msg:match("^%[([^%]]+)%]%s+(.*)$")
  if not name or body == nil then return false end
  local sender = senderKey(author)
  local original = Tongue.recall(sender, name, body)
  if not original then return false end
  local fluency = Tongue.fluency(name)
  local me = ns.Comm and ns.Comm.me()
  if me and sender == me then fluency = 100 end
  local shown = Tongue.blend(original, body, fluency)
  if not (me and sender == me) then Tongue.consider(name, sender) end
  return false, shown, author, ...
end

local function onComm(kind, value, sender)
  if kind ~= "tongue" or type(value) ~= "table" then return end
  if type(value.n) ~= "string" or type(value.h) ~= "string" or type(value.o) ~= "string" then return end
  Tongue.remember(sender, value.n, value.h, value.o)
end

local function onChannel(text, sender)
  text = ns.Client.readString(text)
  if type(text) ~= "string" then return end
  local name, hash, original = text:match("^MUM1|([^|]+)|(%x%x%x%x%x%x%x%x)|(.*)$")
  if not name then return end
  Tongue.remember(sender, name, hash, original)
end

if ns.Bus and ns.Bus.on then ns.Bus.on("comm.message", onComm) end
ns.Client.listen("CHAT_MSG_CHANNEL", function(text, sender) onChannel(text, sender) end)

local FILTERS = {
  "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
  "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING", "CHAT_MSG_INSTANCE_CHAT",
  "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_WHISPER",
  "CHAT_MSG_CHANNEL",
}
if ChatFrame_AddMessageEventFilter then
  local wrapped = ns.Guard.wrap(Tongue.filter, "Tongue.filter")
  for _, event in ipairs(FILTERS) do ChatFrame_AddMessageEventFilter(event, wrapped) end
end

ns.Tongue = Tongue
