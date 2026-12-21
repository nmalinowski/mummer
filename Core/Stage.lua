local _, ns = ...

-- Plays performed together. One player stages a play (the director): the play is offered to the
-- party or raid, players with Mummer join and are cast in roles, and the director starts it. Every
-- client follows the same place in the play. When a line is the player's own, it waits for their
-- key press or click (Core/Prime.lua, with no time running out), as the game asks of every line an
-- addon says outdoors; once it is said, everyone's place moves on and the next actor's line waits
-- for them. Lines of a role nobody plays are the director's. Stage directions and headings are
-- shown, never said: the director's client moves past them after a short pause.
--
-- The director is the authority: who plays what, whether the play is running, and where it is
-- (a skip or a step back) come from the director only. A line said moves everyone on at once
-- ("said"); a player whose client cannot send addon messages (a trial account) is followed by
-- hearing them speak. A rehearsal is the same play on this client alone: the player's own lines
-- wait for their key and are only shown in their chat, the other roles' lines go by on their own.
-- Lua 5.1 only.
local Stage = {}

local DIRECTION_PAUSE = 3     -- seconds a stage direction shows before the play goes on
local HEADING_PAUSE = 1.5     -- seconds for a heading ("Act 2, Scene 1")
local READ_BASE, READ_PER_BYTE = 1.5, 0.05   -- rehearsal: seconds to read another role's line
local READ_MAX = 12
local PLACES = 10             -- seconds of "Places!" before the curtain goes up
local OFFER_KEEP = 600        -- seconds an offer stays open
local REOFFER_GAP = 10        -- seconds between offers sent again for new members

local session   -- the play this client is in, or nil (fields below, in newSession)
local offers = {}   -- [session id] = { id, director, name, roles, count, fingerprint, at }
local lastReoffer

local function L(key, ...) return ns.L(key, ...) end
local function me() return ns.Comm.me() end
local function emit(what) ns.Bus.emit("stage.changed", what) end
local function say(text) print(text) end

local function rows() return session and session.play and session.play.rows or {} end

-- The role's name, as the play (or the offer, before the play arrived) gives it.
local function roleName(index)
  local roles = session and (session.play and session.play.roles or session.roles) or {}
  return roles[index] or "?"
end

local function newSession(fields)
  local s = {
    id = fields.id, director = fields.director, isDirector = fields.isDirector or false,
    rehearsal = fields.rehearsal or false,
    name = fields.name, play = fields.play, fingerprint = fields.fingerprint,
    count = fields.count or (fields.play and #fields.play.rows) or 0,
    roles = fields.roles or (fields.play and fields.play.roles) or {},
    cast = {},        -- [role index] = full name
    company = {},     -- director: [full name] = { want = role name or nil }
    ready = {},       -- [full name] = true for each player who has the play (and can send)
    state = "casting",   -- "casting", "places", "playing", "paused" or "ended"
    at = 1,           -- the row the play has come to
    seq = 0,          -- bumped whenever the place or the state changes: a late timer then does nothing
    sentTo = {},      -- director: [full name] = how the play was sent to them ("whisper" or "group")
  }
  return s
end

-- Who says row i: the player cast in its role, else the director; nil for a row nobody says (a
-- direction, a heading, or in a rehearsal a role the player did not take).
local function ownerOf(i)
  local row = rows()[i]
  if not row or row.k ~= "l" then return nil end
  local cast = session.cast[row.r]
  if cast then return cast end
  if session.rehearsal then return nil end
  return session.director
end
Stage.ownerOf = function(i) return session and ownerOf(i) end

local function send(kind, value, to, high)
  if not session or session.rehearsal then return false end
  return ns.Comm.send(kind, value, to, { high = high })
end

-- The cast as sent: a list of { role index, full name }.
local function castList()
  local out = {}
  for index, name in pairs(session.cast) do out[#out + 1] = { index, name } end
  table.sort(out, function(a, b) return a[1] < b[1] end)
  return out
end

local function readyList()
  local out = {}
  for name in pairs(session.ready) do out[#out + 1] = name end
  table.sort(out)
  return out
end

local function placesLeft()
  if session.state ~= "places" or not session.placesUntil then return nil end
  return math.max(0, math.ceil(session.placesUntil - GetTime()))
end

-- The director tells everyone how things stand: the play, its cast, who has it, and where it is.
local function broadcastState()
  if not (session and session.isDirector) then return end
  send("state", {
    s = session.id, n = session.name, c = session.count, f = session.fingerprint, r = session.roles,
    st = session.state, at = session.at, ca = castList(), rd = readyList(), pl = placesLeft(),
  }, nil, true)
end

local function sendOffer()
  if not (session and session.isDirector) then return false end
  return send("offer", { s = session.id, n = session.name, r = session.roles, c = session.count, f = session.fingerprint }, nil, true)
end

-- Holding the player's line ---------------------------------------------------------------------

local cue   -- defined below

local function dropHeld()
  if not session or not session.holdTag then return end
  local tag = session.holdTag
  session.held, session.holdTag = nil, nil
  if ns.Prime.tag() == tag then ns.Prime.clear() end
end

-- Move to row i (and cue it). announce: the director tells everyone (a skip, a step back).
local function setAt(i, announce)
  if not session then return end
  local count = #rows() > 0 and #rows() or session.count
  if i < 1 then i = 1 end
  if i > count + 1 then i = count + 1 end
  if session.held and session.held ~= i then dropHeld() end
  if session.at ~= i then session.dropped = nil end
  session.at = i
  session.seq = session.seq + 1
  if announce and session.isDirector then send("at", { s = session.id, i = i }, nil, true) end
  emit("at")
  cue()
end

local function finished()
  if not session then return end
  dropHeld()
  session.state = "ended"
  session.seq = session.seq + 1
  broadcastState()
  emit("ended")
  say(L("STAGE_THE_END", session.name))
end

-- After seconds, move on from row i if the play is still there and running.
local function after(seconds, i)
  local seq = session.seq
  ns.Client.after(seconds, function()
    if session and session.seq == seq and session.state == "playing" and session.at == i then
      setAt(i + 1, true)
    end
  end)
end

local function readTime(text)
  return math.min(READ_MAX, READ_BASE + #(text or "") * READ_PER_BYTE)
end

local function sayHeld(i, text, channel, tag)
  if not session or session.holdTag ~= tag or session.at ~= i or session.state ~= "playing" then return end
  session.held, session.holdTag = nil, nil
  local result
  if session.rehearsal then
    say(L("STAGE_REHEARSAL_LINE", roleName(rows()[i].r), text))
    result = "said"
  else
    result = ns.Speaker.sayPrepared(text, channel)
  end
  if result ~= "said" then
    session.dropped = i
    say(L(result == "locked" and "STAGE_LINE_LOCKED" or "STAGE_LINE_BLOCKED"))
    emit("dropped")
    return
  end
  send("said", { s = session.id, i = i }, nil, true)
  setAt(i + 1, false)
end

local function hold(i)
  if session.held == i and session.holdTag and ns.Prime.tag() == session.holdTag then return end
  local row = rows()[i]
  local text = ns.Speaker.playText(row.t, row.c, ns.Store.settings().stageAccent)
  local tag = { session = session.id, i = i }
  session.held, session.holdTag, session.dropped = i, tag, nil
  ns.Prime.hold(function() sayHeld(i, text, row.c, tag) end, function()
    if not session or session.holdTag ~= tag then return end
    session.held, session.holdTag = nil, nil
    if session.at == i and session.state == "playing" then
      session.dropped = i
      emit("dropped")
    end
  end, { text = text, scene = L("STAGE_CARD_TITLE", roleName(row.r)), endless = true, tag = tag })
  emit("cue")
end

-- What the play does at its current row: wait for the player's key on their own line, go on by
-- itself past a direction or heading (the director's client) or another role's line in a rehearsal.
cue = function()
  if not session or session.state ~= "playing" or not session.play then return end
  local i = session.at
  local list = rows()
  if i > #list then
    if session.isDirector then finished() end
    return
  end
  local row = list[i]
  if row.k ~= "l" then
    if session.isDirector then after(row.k == "h" and HEADING_PAUSE or DIRECTION_PAUSE, i) end
    return
  end
  local owner = ownerOf(i)
  if owner == me() then hold(i)
  elseif owner == nil and session.rehearsal then after(readTime(row.t), i) end
end

-- Reading the session -----------------------------------------------------------------------------

-- The play this client is in, or nil. Read only: change it through the functions here.
function Stage.current() return session end

-- Whether a play the player is in is under way (it keeps moments quiet): places, playing or paused.
function Stage.performing()
  if not session then return false end
  return session.state == "places" or session.state == "playing" or session.state == "paused"
end

function Stage.roleName(index) return roleName(index) end

-- The roles the player plays.
function Stage.myRoles()
  local out = {}
  if not session then return out end
  local myName = me()
  for index, name in pairs(session.cast) do
    if name == myName then out[#out + 1] = index end
  end
  table.sort(out)
  return out
end

-- How many lines come before the player's next one: 0 when it is the line now, nil when they have
-- none left.
function Stage.linesUntilMine()
  if not session or not session.play then return nil end
  local myName, count = me(), 0
  for i = session.at, #rows() do
    local row = rows()[i]
    if row.k == "l" then
      if ownerOf(i) == myName then return count end
      count = count + 1
    end
  end
  return nil
end

-- Seconds of "Places!" left, or nil.
function Stage.placesLeft() return session and placesLeft() end

-- The open offers, newest first, leaving out the one the player is already in.
function Stage.offers()
  local out = {}
  local t = GetTime()
  for id, offer in pairs(offers) do
    if t - offer.at > OFFER_KEEP or not ns.Comm.inGroup(offer.director) then offers[id] = nil
    elseif not (session and session.id == id) then out[#out + 1] = offer end
  end
  table.sort(out, function(a, b) return a.at > b.at end)
  return out
end

function Stage.dismissOffer(id)
  offers[id] = nil
  emit("offer")
end

-- Starting --------------------------------------------------------------------------------------

local sessionCount = 0
local function newId()
  sessionCount = sessionCount + 1
  return (me() or "?") .. ":" .. math.floor(GetTime() * 10) .. ":" .. sessionCount
end

-- Stage a saved play as its director: it is offered to the group (if any). Returns true, or nil
-- and a message.
function Stage.direct(playId)
  if session then return nil, L("STAGE_ALREADY") end
  local saved = ns.Store.play(playId)
  if not saved then return nil, L("STAGE_PLAY_GONE") end
  local play = ns.Play.copy(saved)
  session = newSession({ id = newId(), director = me(), isDirector = true, name = saved.name, play = play,
    fingerprint = ns.Play.fingerprint(play) })
  session.ready[me()] = true
  if ns.Comm.groupChannel() then
    if not ns.Comm.canSend() then say(L("STAGE_CANNOT_SEND")) end
    sendOffer()
  end
  emit("start")
  return true
end

-- Rehearse a saved play alone, as the role at roleIndex (nil: read it through, every line going
-- by on its own). Returns true, or nil and a message.
function Stage.rehearse(playId, roleIndex)
  if session then return nil, L("STAGE_ALREADY") end
  local saved = ns.Store.play(playId)
  if not saved then return nil, L("STAGE_PLAY_GONE") end
  local play = ns.Play.copy(saved)
  session = newSession({ id = newId(), director = me(), isDirector = true, rehearsal = true, name = saved.name,
    play = play, fingerprint = ns.Play.fingerprint(play) })
  if roleIndex and play.roles[roleIndex] then session.cast[roleIndex] = me() end
  emit("start")
  return true
end

-- Join an offered play, asking for a role by name (nil: any). Returns true, or nil and a message.
function Stage.join(offerId, wanted)
  if session then return nil, L("STAGE_ALREADY") end
  local offer = offers[offerId]
  if not offer then return nil, L("STAGE_OFFER_GONE") end
  offers[offerId] = nil
  session = newSession({ id = offer.id, director = offer.director, name = offer.name, roles = offer.roles,
    count = offer.count, fingerprint = offer.fingerprint })
  local kept = ns.Store.playByFingerprint(offer.fingerprint)
  if kept then session.play = ns.Play.copy(kept)
  elseif offer.play then session.play = offer.play end
  if ns.Comm.canSend() then
    send("join", { s = session.id, w = wanted, h = kept and offer.fingerprint or nil }, nil, true)
  else
    say(L("STAGE_CANNOT_SEND"))
  end
  emit("start")
  return true
end

-- Leave the play: an actor leaves its cast; the director's leaving ends it for everyone.
function Stage.leave()
  if not session then return end
  if session.isDirector then
    if session.state ~= "ended" and not session.rehearsal then finished() end
  else
    send("leave", { s = session.id }, nil, true)
  end
  dropHeld()
  session = nil
  emit("left")
end

-- Keep the play the director sent as one of the player's own plays. Returns its id, or nil and a
-- message.
function Stage.keep()
  if not (session and session.play) then return nil, L("STAGE_NO_PLAY_YET") end
  return ns.Store.savePlay(nil, session.name, session.play)
end

-- Say the player's line again after it was dropped (their key was never pressed in time for
-- another reason: they went out of character, switched voice, or chat was closed).
function Stage.cueAgain()
  if not session or session.state ~= "playing" then return false end
  if ownerOf(session.at) ~= me() then return false end
  session.held, session.holdTag = nil, nil
  hold(session.at)
  return true
end

-- The director's controls ------------------------------------------------------------------------

-- Send the play to one player: by whisper, which the game does not count against its allowance,
-- or through the group to someone a whisper cannot reach (another realm).
local function sendPlayTo(name)
  local value = { s = session.id, p = { roles = session.play.roles, rows = session.play.rows } }
  if ns.Comm.whisperable(name) then
    session.sentTo[name] = "whisper"
    send("play", value, name)
  else
    session.sentTo[name] = "group"
    send("play", value)
  end
end

local function directing()
  return session and session.isDirector and session.state ~= "ended"
end

-- Cast the role at index: name is a full name, or nil for nobody (the director reads it).
function Stage.cast(index, name)
  if not directing() or not rows() or not session.roles[index] then return false end
  session.cast[index] = name
  -- Someone cast who never asked to join (an account that cannot send) gets the play all the same.
  if name and name ~= me() and not session.sentTo[name] and not session.ready[name] and not session.rehearsal then
    sendPlayTo(name)
  end
  broadcastState()
  emit("cast")
  if session.state == "playing" then
    if session.held and ownerOf(session.held) ~= me() then dropHeld() end
    cue()
  end
  return true
end

-- Offer the play to the group again (for players who joined the group later).
function Stage.reoffer()
  if not directing() or session.rehearsal then return false end
  lastReoffer = GetTime()
  return sendOffer()
end

-- "Places!": a countdown everyone sees, then the play starts.
function Stage.places(seconds)
  if not directing() then return false end
  seconds = tonumber(seconds) or PLACES
  if seconds < 1 then return Stage.start() end
  session.state = "places"
  session.placesUntil = GetTime() + seconds
  session.seq = session.seq + 1
  local seq = session.seq
  broadcastState()
  say(L("STAGE_PLACES_CHAT", session.name, seconds))
  emit("places")
  ns.Client.after(seconds, function()
    if session and session.seq == seq and session.state == "places" then Stage.start() end
  end)
  return true
end

-- Start the play, or go on after a pause. A play that had ended starts again from the top.
function Stage.start()
  if not (session and session.isDirector) then return false end
  if session.state == "ended" or session.at > #rows() then session.at = 1 end
  session.state = "playing"
  session.placesUntil = nil
  session.seq = session.seq + 1
  broadcastState()
  emit("playing")
  cue()
  return true
end

function Stage.pause()
  if not directing() or session.state ~= "playing" then return false end
  session.state = "paused"
  session.seq = session.seq + 1
  dropHeld()
  broadcastState()
  emit("paused")
  return true
end

-- Move to row i (any row): a step back, a skip, or a jump to a scene.
function Stage.jump(i)
  if not directing() then return false end
  setAt(i, true)
  return true
end

function Stage.back() return session and Stage.jump(session.at - 1) or false end
function Stage.skip() return session and Stage.jump(session.at + 1) or false end

-- End the play now.
function Stage.finish()
  if not directing() then return false end
  finished()
  return true
end

-- Messages from other players -------------------------------------------------------------------

local handlers = {}

function handlers.offer(value, sender)
  if type(value.s) ~= "string" or type(value.n) ~= "string" or type(value.f) ~= "string" then return end
  if not ns.Comm.inGroup(sender) then return end
  if session and session.id == value.s then return end
  local isNew = offers[value.s] == nil
  local roles = {}
  if type(value.r) == "table" then
    for i, name in ipairs(value.r) do
      if i > ns.Play.MAX_ROLES then break end
      if type(name) == "string" then roles[#roles + 1] = ns.Schema.cut(ns.Schema.trim(name), ns.Play.MAX_ROLE) end
    end
  end
  offers[value.s] = { id = value.s, director = sender, name = ns.Play.cleanName(value.n), roles = roles,
    count = tonumber(value.c) or 0, fingerprint = value.f, at = GetTime() }
  if isNew then say(L("STAGE_OFFER_CHAT", ns.Comm.shortName(sender), offers[value.s].name)) end
  emit("offer")
end

local function roleByName(name)
  if type(name) ~= "string" then return nil end
  local lower = name:lower()
  for i, role in ipairs(session.roles) do
    if role:lower() == lower then return i end
  end
  return nil
end

function handlers.join(value, sender)
  if not (session and session.isDirector and value.s == session.id) or session.state == "ended" then return end
  if not ns.Comm.inGroup(sender) then return end
  session.company[sender] = { want = type(value.w) == "string" and value.w or nil }
  if value.h == session.fingerprint then
    session.ready[sender] = true
  elseif not session.sentTo[sender] then
    sendPlayTo(sender)
  end
  local wanted = roleByName(value.w)
  if wanted and not session.cast[wanted] then session.cast[wanted] = sender end
  broadcastState()
  emit("company")
  if session.state == "playing" then cue() end
end

function handlers.got(value, sender)
  if not (session and session.isDirector and value.s == session.id) then return end
  if value.f ~= session.fingerprint then return end
  session.ready[sender] = true
  broadcastState()
  emit("company")
end

function handlers.leave(value, sender)
  if not (session and session.isDirector and value.s == session.id) then return end
  session.company[sender], session.ready[sender] = nil, nil
  for index, name in pairs(session.cast) do
    if name == sender then session.cast[index] = nil end
  end
  broadcastState()
  emit("company")
  if session.state == "playing" then cue() end
end

function handlers.play(value, sender)
  -- A play sent before the player joined (the director cast them first) waits with its offer.
  local offer = type(value.s) == "string" and offers[value.s]
  if offer and offer.director == sender and not (session and session.id == value.s) then
    local play = ns.Play.clean(value.p)
    if play and ns.Play.fingerprint(play) == offer.fingerprint then offer.play = play end
    return
  end
  if not (session and not session.isDirector and value.s == session.id and sender == session.director) then return end
  if session.play then return end
  local play = ns.Play.clean(value.p)
  if not play or ns.Play.fingerprint(play) ~= session.fingerprint then return end
  session.play = play
  session.roles = play.roles
  session.count = #play.rows
  send("got", { s = session.id, f = session.fingerprint }, nil, true)
  emit("play")
  cue()
end

function handlers.state(value, sender)
  if not session or session.isDirector or value.s ~= session.id or sender ~= session.director then return end
  if type(value.f) == "string" and value.f ~= session.fingerprint then return end
  local cast = {}
  if type(value.ca) == "table" then
    for _, pair in ipairs(value.ca) do
      if type(pair) == "table" and type(pair[1]) == "number" and type(pair[2]) == "string" then cast[pair[1]] = pair[2] end
    end
  end
  session.cast = cast
  local ready = {}
  if type(value.rd) == "table" then
    for _, name in ipairs(value.rd) do if type(name) == "string" then ready[name] = true end end
  end
  session.ready = ready
  local states = { casting = true, places = true, playing = true, paused = true, ended = true }
  local before = session.state
  if states[value.st] then session.state = value.st end
  if session.state == "places" and type(value.pl) == "number" then session.placesUntil = GetTime() + value.pl
  else session.placesUntil = nil end
  if session.state ~= before then
    session.seq = session.seq + 1
    if session.state ~= "playing" then dropHeld() end
    if session.state == "places" then say(L("STAGE_PLACES_CHAT", session.name, placesLeft() or 0)) end
    if session.state == "ended" then say(L("STAGE_THE_END", session.name)) end
  end
  emit("state")
  if type(value.at) == "number" and value.at ~= session.at then setAt(value.at, false)
  else
    if session.held and ownerOf(session.held) ~= me() then dropHeld() end
    cue()
  end
end

function handlers.at(value, sender)
  if not session or session.isDirector or value.s ~= session.id or sender ~= session.director then return end
  if type(value.i) ~= "number" then return end
  setAt(value.i, false)
end

function handlers.said(value, sender)
  if not session or value.s ~= session.id or type(value.i) ~= "number" or not session.play then return end
  if ownerOf(value.i) ~= sender then return end
  if value.i >= session.at then setAt(value.i + 1, false) end
end

-- One message from another player (Bus "comm.message"). Exposed for tests.
function Stage.receive(kind, value, sender)
  local handler = handlers[kind]
  if handler and type(value) == "table" and type(sender) == "string" then handler(value, sender) end
end

ns.Bus.on("comm.message", function(kind, value, sender) Stage.receive(kind, value, sender) end)

-- A play sent by whisper that could not go (another realm, an offline player) goes to the group.
ns.Bus.on("comm.failed", function(kind, target)
  if kind ~= "play" or not (session and session.isDirector and target) then return end
  if session.sentTo[target] ~= "whisper" then return end
  session.sentTo[target] = "group"
  send("play", { s = session.id, p = { roles = session.play.roles, rows = session.play.rows } })
end)

ns.Bus.on("comm.locked", function()
  if session and not session.rehearsal then emit("locked") end
end)

-- Hearing the cast. A player who never said they have the play (a trial account cannot send
-- addon messages) is followed by their own words: whatever they say, yell or emote while it is
-- their line counts as the line.
local function heard(_, sender)
  if not session or session.state ~= "playing" or session.rehearsal or not session.play then return end
  local full = ns.Comm.fullName(sender)
  if not full or full == me() then return end
  local i = session.at
  if ownerOf(i) ~= full or session.ready[full] then return end
  setAt(i + 1, session.isDirector)
end
for _, event in ipairs({ "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE" }) do
  ns.Client.listen(event, heard)
end

-- The group changed: an actor who left is uncast (the director reads their lines), new members
-- are offered the play, and a director who left ends it for everyone else.
ns.Client.listen("GROUP_ROSTER_UPDATE", function()
  if not session or session.rehearsal then return end
  if session.isDirector then
    local changed = false
    for index, name in pairs(session.cast) do
      if name ~= me() and not ns.Comm.inGroup(name) then session.cast[index] = nil; changed = true end
    end
    for name in pairs(session.company) do
      if not ns.Comm.inGroup(name) then session.company[name], session.ready[name] = nil, nil; changed = true end
    end
    if changed then broadcastState(); emit("company") end
    if session.state ~= "ended" and (not lastReoffer or GetTime() - lastReoffer >= REOFFER_GAP) then
      local new = false
      for _, member in ipairs(ns.Comm.roster()) do
        if member.name ~= me() and not session.company[member.name] then new = true end
      end
      if new then Stage.reoffer() end
    end
  elseif not ns.Comm.inGroup(session.director) and session.state ~= "ended" then
    dropHeld()
    session.state = "ended"
    session.seq = session.seq + 1
    say(L("STAGE_DIRECTOR_LEFT", ns.Comm.shortName(session.director)))
    emit("ended")
  end
end)

ns.Stage = Stage
