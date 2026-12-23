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
  return type(voice) == "table" and voice.tongueOn == true
    and type(voice.tongueName) == "string" and voice.tongueName ~= ""
    and type(voice.tongueWords) == "table" and #voice.tongueWords > 0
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

local function channelId()
  local id = GetChannelName and GetChannelName(Tongue.channelName())
  if type(id) == "number" and id > 0 then return id end
end

function Tongue.join()
  local id = channelId()
  if id then return id end
  local join = JoinTemporaryChannel or JoinChannelByName
  if not join then return end
  local name = Tongue.channelName()
  pcall(join, name)
  local frame = rawget(_G, "DEFAULT_CHAT_FRAME")
  if frame and ChatFrame_RemoveChannel then pcall(ChatFrame_RemoveChannel, frame, name) end
  return channelId()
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
    if target then ns.Comm.send("tongue", payload, target) end
  else
    ns.Comm.send("tongue", payload, nil, { channel = dest })
  end
end

function Tongue.channelData(text, id)
  if not text or not text:find("^MUM1[:|]") then return end
  if not id or id ~= channelId() then return end
  return text:match("^MUM1[:|](.-)[:|](%x%x%x%x%x%x%x%x)[:|](.*)$")
end

function Tongue.filter(_, event, msg, author, ...)
  msg = ns.Client.readString(msg)
  if not msg then return false end
  if event == "CHAT_MSG_CHANNEL" then
    return Tongue.channelData(msg, ns.Client.readNumber(select(6, ...))) ~= nil
  end
  local name, body = msg:match("^%[([^%]]+)%]%s+(.*)$")
  if not name then return false end
  local sender = ns.Comm.fullName(author)
  if not sender then return false end
  local lineId = ns.Client.readNumber(select(9, ...))
  local original, item = Tongue.recall(sender, name, body, route(event:sub(10)), lineId)
  if not original then return false end
  -- WoW calls the filter once per chat frame for the same line.
  if not item.shown then
    local own = sender == ns.Comm.me()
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
  local name, hash, original = Tongue.channelData(ns.Client.readString(text), ns.Client.readNumber(id))
  if name and ns.Comm.fullName(sender) ~= ns.Comm.me() then
    Tongue.remember(sender, name, hash, original, "LOCAL")
  end
end)
ns.Client.listen("PLAYER_ENTERING_WORLD", function()
  if ns.Store.ready() and (ns.Store.char().tongueLearn or next(ns.Store.char().tongueFluency)) then Tongue.join() end
end)

local FILTERS = {
  "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
  "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING", "CHAT_MSG_INSTANCE_CHAT",
  "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_WHISPER",
  "CHAT_MSG_CHANNEL",
}
local addFilter = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
if addFilter then
  local wrapped = ns.Guard.wrap(Tongue.filter, "Tongue.filter")
  for _, event in ipairs(FILTERS) do addFilter(event, wrapped) end
end

ns.Tongue = Tongue
