local _, ns = ...

-- What other players' Mummer says about a play (Core/Stage.lua), one handler for each kind of
-- message. Only the director may say who plays what, how the play stands or where it is; anyone may
-- say they said their own line. A message about a play this client is not in, or from someone who
-- has no say in it, changes nothing. Lua 5.1 only.
local Core = ns.StageCore
local handlers = {}

local function L(key, ...) return ns.L(key, ...) end

-- The session, when value is about it.
local function about(value)
  local session = Core.session()
  if session and value.s == session.id then return session end
  return nil
end

local function toDirector(value)
  local session = about(value)
  if session and session.isDirector then return session end
  return nil
end

local function fromDirector(value, sender)
  local session = about(value)
  if session and not session.isDirector and sender == session.director then return session end
  return nil
end

local function roleByName(session, name)
  if type(name) ~= "string" then return nil end
  local lower = name:lower()
  for i, role in ipairs(session.roles) do
    if role:lower() == lower then return i end
  end
  return nil
end

local function offeredRoles(raw)
  local roles = {}
  if type(raw) ~= "table" then return roles end
  for i, name in ipairs(raw) do
    if i > ns.Play.MAX_ROLES then break end
    if type(name) == "string" then roles[#roles + 1] = ns.Schema.cut(ns.Schema.trim(name), ns.Play.MAX_ROLE) end
  end
  return roles
end

-- To everyone -------------------------------------------------------------------------------------

function handlers.offer(value, sender)
  if type(value.s) ~= "string" or type(value.n) ~= "string" or type(value.f) ~= "string" then return end
  if not ns.Comm.inGroup(sender) or about(value) then return end
  local isNew = Core.offers[value.s] == nil
  local offer = { id = value.s, director = sender, name = ns.Play.cleanName(value.n), roles = offeredRoles(value.r),
    count = tonumber(value.c) or 0, fingerprint = value.f, private = value.pv == true, at = GetTime() }
  Core.offers[value.s] = offer
  if isNew then Core.say(L("STAGE_OFFER_CHAT", ns.Comm.shortName(sender), offer.name)) end
  Core.emit("offer")
end

-- Anyone in the play said their line: whoever is cast in it moves everyone on.
function handlers.said(value, sender)
  local session = about(value)
  if not session or type(value.i) ~= "number" or not session.play then return end
  if Core.ownerOf(value.i) ~= sender then return end
  if value.i >= session.at then Core.setAt(value.i + 1, false) end
end

-- To the director ---------------------------------------------------------------------------------

function handlers.join(value, sender)
  local session = toDirector(value)
  if not session or session.state == "ended" or not ns.Comm.inGroup(sender) then return end
  session.company[sender] = { want = type(value.w) == "string" and value.w or nil }
  if value.h == session.fingerprint then session.ready[sender] = true
  elseif not session.sentTo[sender] then Core.sendPlayTo(sender) end
  local wanted = roleByName(session, value.w)
  if wanted and not session.cast[wanted] then session.cast[wanted] = sender end
  Core.broadcastState()
  Core.emit("company")
  Core.cue()
end

function handlers.got(value, sender)
  local session = toDirector(value)
  if not session or value.f ~= session.fingerprint then return end
  session.ready[sender] = true
  Core.broadcastState()
  Core.emit("company")
end

-- An actor who leaves is uncast: the director reads their lines from then on.
function handlers.leave(value, sender)
  local session = toDirector(value)
  if not session then return end
  session.company[sender], session.ready[sender] = nil, nil
  for index, name in pairs(session.cast) do
    if name == sender then session.cast[index] = nil end
  end
  Core.broadcastState()
  Core.emit("company")
  Core.cue()
end

-- From the director -------------------------------------------------------------------------------

-- The play arrives. One sent before the player joined (the director cast them first) waits with
-- its offer. Either way it must be the play the offer named.
function handlers.play(value, sender)
  local offer = type(value.s) == "string" and Core.offers[value.s] or nil
  if offer and offer.director == sender and not about(value) then
    local play = ns.Play.clean(value.p)
    if play and ns.Play.fingerprint(play) == offer.fingerprint then offer.play = play end
    return
  end
  local session = fromDirector(value, sender)
  if not session or session.play then return end
  local play = ns.Play.clean(value.p)
  if not play or ns.Play.fingerprint(play) ~= session.fingerprint then return end
  session.play, session.roles, session.count = play, play.roles, #play.rows
  Core.send("got", { s = session.id, f = session.fingerprint })
  Core.emit("play")
  Core.cue()
end

local function readCast(raw)
  local cast = {}
  for _, pair in ipairs(type(raw) == "table" and raw or {}) do
    if type(pair) == "table" and type(pair[1]) == "number" and type(pair[2]) == "string" then cast[pair[1]] = pair[2] end
  end
  return cast
end

local function readNames(raw)
  local names = {}
  for _, name in ipairs(type(raw) == "table" and raw or {}) do
    if type(name) == "string" then names[name] = true end
  end
  return names
end

local STATES = { casting = true, places = true, playing = true, paused = true, ended = true }

-- The director's state is taken as it comes: a change says so in chat where it matters.
local function takeState(session, value)
  local before = session.state
  if STATES[value.st] then session.state = value.st end
  session.placesUntil = session.state == "places" and type(value.pl) == "number" and GetTime() + value.pl or nil
  if session.state == before then return end
  Core.bump()
  if session.state ~= "playing" then Core.dropHeld() end
  if session.state == "places" then Core.say(L("STAGE_PLACES_CHAT", session.name, Core.placesLeft() or 0)) end
  if session.state == "ended" then
    Core.say(L("STAGE_THE_END", session.name))
    Core.emit("ended")
  end
end

function handlers.state(value, sender)
  local session = fromDirector(value, sender)
  if not session or (type(value.f) == "string" and value.f ~= session.fingerprint) then return end
  session.cast = readCast(value.ca)
  session.ready = readNames(value.rd)
  session.private = value.pv == true
  takeState(session, value)
  Core.emit("state")
  if type(value.at) == "number" and value.at ~= session.at then
    Core.setAt(value.at, false)
  else
    if session.held and Core.ownerOf(session.held) ~= Core.me() then Core.dropHeld() end
    Core.cue()
  end
end

function handlers.at(value, sender)
  if fromDirector(value, sender) and type(value.i) == "number" then Core.setAt(value.i, false) end
end

-- One message from another player (Bus "comm.message"). Exposed for tests.
function ns.Stage.receive(kind, value, sender)
  local handler = handlers[kind]
  if handler and type(value) == "table" and type(sender) == "string" then handler(value, sender) end
end

ns.Bus.on("comm.message", function(kind, value, sender) ns.Stage.receive(kind, value, sender) end)

-- A play whose whisper could not go (another realm, an offline player) goes through the group.
ns.Bus.on("comm.failed", function(kind, target)
  local session = Core.session()
  if kind ~= "play" or not (session and session.isDirector and target) then return end
  if session.sentTo[target] ~= "whisper" then return end
  session.sentTo[target] = "group"
  Core.send("play", Core.playMessage())
end)

ns.Bus.on("comm.locked", function()
  local session = Core.session()
  if session and not session.rehearsal then Core.emit("locked") end
end)
