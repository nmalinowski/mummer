local _, ns = ...

-- Addon messages between players who both have Mummer: a value (a table) goes out under one kind
-- ("offer", "state", ...) to the group or to one player, and arrives as Bus "comm.message"
-- (kind, value, sender, channel) on their side. Plays use it (Core/Stage.lua); nothing else does.
--
-- On the wire a value is encoded as a pack is (Core/Pack.lua: parsed, never run) and cut into
-- pieces that fit one addon message:  "1|kind|message id|piece number|pieces|text". The game keeps
-- an allowance of about ten messages per prefix that comes back at one a second (whispers outside
-- an instance are left out of it), so messages wait in a queue and go out within it; a message the
-- game turns away for the allowance is tried again later. Small messages (priority "high") go
-- before long ones. During a boss fight, a Mythic+ run or a rated match the game sends no addon
-- message at all: those are dropped and Bus "comm.locked" is announced. Lua 5.1 only.
local Comm = {}

local PREFIX = "MummerStage"
local WIRE = "1"
local PIECE = 220              -- bytes of encoded text in one message (the header takes the rest of 255)
local MAX_PIECES = 400         -- the most pieces one message may come in (about 88 KB)
local KEEP_PARTS = 120         -- seconds a half-arrived message is kept for its other pieces
local MAX_ASSEMBLING = 20      -- half-arrived messages kept at once, from everyone
local GROUP_BURST = 8          -- messages that may go at once (the game allows ten)
local GROUP_EVERY = 1.1        -- seconds for one more (the game gives one a second)
local WHISPER_EVERY = 0.25     -- seconds between whispers, which the game does not count
local PUMP_EVERY = 0.1

-- Enum.SendAddonMessageResult: the ones that mean try again later, and the one for lockdown.
local THROTTLED = { [3] = true, [8] = true }
local LOCKDOWN = 11

local queue = {}               -- one entry per message, with its next unsent piece
local tokens, refilled = GROUP_BURST, nil
local nextWhisper = 0
local pump                     -- the ticker while the queue has anything
local messageId = 0
local assembling = {}          -- [sender .. "|" .. id] = { parts, count, n, kind, at }
local registered = false

local function now() return GetTime() end

local function api()
  if ns.Client.has("C_ChatInfo.SendAddonMessage") then return C_ChatInfo.SendAddonMessage end
  return rawget(_G, "SendAddonMessage")
end

local function registerApi()
  if ns.Client.has("C_ChatInfo.RegisterAddonMessagePrefix") then return C_ChatInfo.RegisterAddonMessagePrefix end
  return rawget(_G, "RegisterAddonMessagePrefix")
end

function Comm.available() return api() ~= nil and registerApi() ~= nil end

-- Whether this account may send addon messages: since 12.1.7 (and 1.60.1 on the Forever client)
-- trial and veteran accounts cannot. They still hear them.
function Comm.canSend()
  if not Comm.available() then return false end
  if ns.Client.flavor ~= "retail" and ns.Client.flavor ~= "forever" then return true end
  for _, name in ipairs({ "IsTrialAccount", "IsVeteranTrialAccount" }) do
    local fn = rawget(_G, name)
    if type(fn) == "function" then
      local ok, limited = pcall(fn)
      if ok and ns.Client.readBool(limited) == true then return false end
    end
  end
  return true
end

-- Names ------------------------------------------------------------------

local function myRealm()
  local realm = GetNormalizedRealmName and ns.Client.readString(GetNormalizedRealmName()) or nil
  if not realm or realm == "" then
    realm = GetRealmName and ns.Client.readString(GetRealmName()) or nil
    realm = realm and (realm:gsub("[%s%-%.]", "")) or nil
  end
  return realm
end

-- A player's name with the realm always written, as "Name-Realm": the game leaves the realm off
-- for players of the player's own. nil for a name the client hides or none.
function Comm.fullName(name, realm)
  name = ns.Client.readString(name)
  if not name or name == "" then return nil end
  -- A chat sender already includes the realm ("Bob-Burning Blade"). Character names have no
  -- hyphen, so the first one starts the realm. Spell that realm as the unit API does.
  local bare, embedded = name:match("^(.-)%-(.+)$")
  if bare and bare ~= "" then
    local clean = embedded:gsub("[%s%-%.]", "")
    if clean ~= "" then return bare .. "-" .. clean end
  end
  if name:find("-", 1, true) then return name end
  realm = ns.Client.readString(realm)
  if not realm or realm == "" then realm = myRealm() end
  if not realm or realm == "" then return name end
  return name .. "-" .. (realm:gsub("[%s%-%.]", ""))
end

function Comm.me()
  return Comm.fullName(UnitName("player"))
end

-- A full name as a player reads it: without the realm when it is the player's own.
function Comm.shortName(full)
  if type(full) ~= "string" then return "" end
  local name, realm = full:match("^(.-)%-(.+)$")
  if not name then return full end
  if realm == myRealm() then return name end
  return full
end

-- The members of my party or raid, me first: { { name = full name, unit = token }, ... }, and true
-- when a member's name could not be read yet ("Unknown" while they load in), so the list is short.
function Comm.roster()
  local out, seen, unsure = {}, {}, false
  local me = Comm.me()
  if me then out[1] = { name = me, unit = "player" }; seen[me] = true end
  if not (IsInGroup and ns.Client.readable(IsInGroup())) then
    if not (IsInGroup and ns.Client.readable(IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2))) then return out end
  end
  local raid = IsInRaid and ns.Client.readable(IsInRaid())
  local prefix, count = raid and "raid" or "party", raid and 40 or 4
  for i = 1, count do
    local unit = prefix .. i
    if ns.Client.readable(UnitExists(unit)) then
      local name, realm = UnitName(unit)
      local bare = ns.Client.readString(name)
      local full = Comm.fullName(name, realm)
      if not bare or bare == "" or bare == rawget(_G, "UNKNOWNOBJECT") then
        unsure = true
      elseif full and not seen[full] then
        seen[full] = true
        out[#out + 1] = { name = full, unit = unit }
      end
    end
  end
  return out, unsure
end

-- Whether a full name is in my party or raid (me included).
function Comm.inGroup(full)
  if not full then return false end
  if full == Comm.me() then return true end
  if not (IsInGroup and (ns.Client.readable(IsInGroup()) or ns.Client.readable(IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2)))) then
    return false
  end
  for _, member in ipairs(Comm.roster()) do
    if member.name == full then return true end
  end
  return false
end

-- Whether a whisper reaches this member of my group: someone of my own or a connected realm. A
-- member from another realm (a finder group) is reached through the group instead.
function Comm.whisperable(full)
  for _, member in ipairs(Comm.roster()) do
    if member.name == full then
      local same = rawget(_G, "UnitIsSameServer")
      if type(same) == "function" then
        local ok, answer = pcall(same, member.unit)
        if ok and ns.Client.readBool(answer) ~= nil then return ns.Client.readBool(answer) end
      end
      local _, realm = full:match("^(.-)%-(.+)$")
      return realm == nil or realm == myRealm()
    end
  end
  return false
end

-- The channel that reaches my group, or nil when I have none: a group the finders made answers
-- only on the instance channel.
function Comm.groupChannel()
  local function inGroup(category)
    return IsInGroup and ns.Client.readable(IsInGroup(category)) and true or false
  end
  local home, instance = inGroup(LE_PARTY_CATEGORY_HOME or 1), inGroup(LE_PARTY_CATEGORY_INSTANCE or 2)
  if instance and not home then return "INSTANCE_CHAT" end
  if not (home or inGroup()) then return nil end
  if IsInRaid and ns.Client.readable(IsInRaid()) then return "RAID" end
  return "PARTY"
end

-- Sending ----------------------------------------------------------------

local function inInstance()
  if not IsInInstance then return false end
  return ns.Client.readable((IsInInstance())) and true or false
end

local function refill()
  local t = now()
  if refilled then tokens = math.min(GROUP_BURST, tokens + (t - refilled) / GROUP_EVERY) end
  refilled = t
end

-- Whether a message may go now within the game's allowance, and take its share.
local function allowed(item)
  if item.channel == "WHISPER" and not inInstance() then
    if now() < nextWhisper then return false end
    nextWhisper = now() + WHISPER_EVERY
    return true
  end
  refill()
  if tokens < 1 then return false end
  tokens = tokens - 1
  return true
end

-- The result of a send as a word: "sent", "later" (the allowance ran out) or "locked"/"failed".
local function result(...)
  local count = select("#", ...)
  if count == 0 then return "sent" end
  local value = select(count, ...)
  if value == true or value == 0 or value == nil then return "sent" end
  if value == false then return "failed" end
  if type(value) == "number" then
    if THROTTLED[value] then return "later" end
    if value == LOCKDOWN then return "locked" end
    return "failed"
  end
  return "sent"
end

local function sendPiece(send, item)
  return result(send(PREFIX, item.pieces[item.index], item.channel, item.target))
end

local function stopPump()
  if pump then pump:Cancel(); pump = nil end
end

-- Send what the allowance lets go now, in order. Returns false when the game said to wait.
local function sendNext()
  local item = queue[1]
  if not item or not allowed(item) then return false end
  local send = api()
  if not send then queue = {} return false end
  local ok, outcome = pcall(sendPiece, send, item)
  outcome = ok and outcome or "failed"
  if outcome == "later" then
    -- A whisper outside an instance never drew from the group's allowance (its throttle is its
    -- own), so its wait must not empty the group's bucket and stall the messages behind it.
    if not (item.channel == "WHISPER" and not inInstance()) then tokens = 0 end
    return false
  end
  if outcome == "sent" and item.index < #item.pieces then
    item.index = item.index + 1
    return true
  end
  -- A missing piece makes the rest unusable. Drop the message before a listener can retry it.
  table.remove(queue, 1)
  if outcome == "locked" then
    ns.Bus.emit("comm.locked")
  elseif outcome == "failed" then
    ns.Bus.emit("comm.failed", item.kind, item.target)
  end
  return true
end

local function pumpOnce()
  while sendNext() do end
  if #queue == 0 then stopPump() end
end

local function startPump()
  if pump then return end
  pumpOnce()
  if #queue > 0 and not pump then pump = ns.Client.every(PUMP_EVERY, pumpOnce) end
end

local function enqueue(item)
  if item.high then
    local at = 1
    while queue[at] and queue[at].high do at = at + 1 end
    table.insert(queue, at, item)
  else
    queue[#queue + 1] = item
  end
  startPump()
end

-- A staged play is immutable. Prepare it once before offering it, then reuse it for each actor.
function Comm.prepare(value)
  local encoded = ns.Pack.encode(value)
  if not encoded then return nil end
  encoded = encoded:gsub("^!Mummer:%d+!", "")
  if #encoded <= PIECE * MAX_PIECES then return encoded end
end

-- Send value under kind. to: a full name (a whisper) or nil (the group). opts.high puts it before
-- long messages. Returns false (sending nothing) when there is no group to reach, the account
-- cannot send, or the value is too big.
function Comm.send(kind, value, to, opts)
  return Comm.sendPrepared(kind, Comm.prepare(value), to, opts)
end

function Comm.sendPrepared(kind, encoded, to, opts)
  if not encoded or not Comm.canSend() or type(kind) ~= "string" or not kind:find("^%a+$") then return false end
  local channel, target
  if opts and type(opts.channel) == "string" then
    channel, target = opts.channel, to
  elseif to then
    channel, target = "WHISPER", to
  else
    channel = Comm.groupChannel()
    if not channel then return false end
  end
  local n = math.max(1, math.ceil(#encoded / PIECE))
  if n > MAX_PIECES then return false end
  messageId = messageId % 99999 + 1
  local pieces = {}
  local prefix = WIRE .. "|" .. kind .. "|" .. messageId .. "|"
  for i = 1, n do
    pieces[i] = prefix .. i .. "|" .. n .. "|" .. encoded:sub((i - 1) * PIECE + 1, i * PIECE)
  end
  enqueue({ channel = channel, target = target, kind = kind, high = opts and opts.high, pieces = pieces, index = 1 })
  return true
end

function Comm.pending()
  local count = 0
  for _, item in ipairs(queue) do count = count + #item.pieces - item.index + 1 end
  return count
end

-- Receiving --------------------------------------------------------------

-- Half-arrived messages kept too long are dropped, and at the limit the oldest goes.
local function forget(t)
  local oldestKey, oldestAt, count = nil, nil, 0
  for key, entry in pairs(assembling) do
    if t - entry.at > KEEP_PARTS then assembling[key] = nil
    else
      count = count + 1
      if not oldestAt or entry.at < oldestAt then oldestKey, oldestAt = key, entry.at end
    end
  end
  if count >= MAX_ASSEMBLING and oldestKey then assembling[oldestKey] = nil end
end

local function deliver(kind, encoded, sender, channel)
  local value = ns.Pack.decode("!Mummer:1!" .. encoded)
  if type(value) ~= "table" then return end
  ns.Bus.emit("comm.message", kind, value, sender, channel)
end

-- A piece in the wire format, or nil: { kind, id, i, n, text }.
local function parsePiece(text)
  local wire, kind, id, i, n, piece = text:match("^(%d+)|(%a+)|(%d+)|(%d+)|(%d+)|(.*)$")
  if wire ~= WIRE then return nil end
  i, n = tonumber(i), tonumber(n)
  if not (i and n) or n < 1 or n > MAX_PIECES or i < 1 or i > n then return nil end
  return { kind = kind, id = id, i = i, n = n, text = piece }
end

-- Keep a piece of a long message; returns the whole text once every piece is in.
local function collect(sender, piece)
  local t = now()
  local key = sender .. "|" .. piece.id
  local entry = assembling[key]
  if entry and (t - entry.at > KEEP_PARTS or entry.n ~= piece.n or entry.kind ~= piece.kind) then entry = nil end
  if not entry then
    forget(t)
    entry = { parts = {}, count = 0, n = piece.n, kind = piece.kind, at = t }
    assembling[key] = entry
  end
  if entry.parts[piece.i] == nil then
    entry.parts[piece.i] = piece.text
    entry.count = entry.count + 1
    entry.at = t
  end
  if entry.count < piece.n then return nil end
  assembling[key] = nil
  return table.concat(entry.parts)
end

-- One addon message arrived (CHAT_MSG_ADDON). Exposed for tests.
function Comm.receive(prefix, text, channel, sender)
  prefix = ns.Client.readString(prefix)
  if prefix ~= PREFIX then return end
  text, channel = ns.Client.readString(text), ns.Client.readString(channel)
  if not text or not channel then return end
  sender = Comm.fullName(sender)
  if not sender or sender == Comm.me() then return end
  local piece = parsePiece(text)
  if not piece then return end
  local whole = piece.n == 1 and piece.text or collect(sender, piece)
  if whole then deliver(piece.kind, whole, sender, channel) end
end

-- How far a long message from sender has come: pieces arrived and pieces in all, of the newest
-- one of that kind, or nil.
function Comm.progress(sender, kind)
  local best
  local t, prefix = now(), sender .. "|"
  for key, entry in pairs(assembling) do
    if t - entry.at > KEEP_PARTS then
      assembling[key] = nil
    elseif entry.kind == kind and key:sub(1, #prefix) == prefix and (not best or entry.at > best.at) then
      best = entry
    end
  end
  if not best then return nil end
  return best.count, best.n
end

local function register()
  if registered then return end
  local fn = registerApi()
  if not fn then return end
  registered = pcall(fn, PREFIX) and true or false
end

register()
ns.Client.listen("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
  Comm.receive(prefix, text, channel, sender)
end)

Comm.PREFIX = PREFIX
ns.Comm = Comm
