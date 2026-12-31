local _, ns = ...

-- Plays performed together. One player stages a play (the director): it is offered to the party or
-- raid, players with Mummer join and are cast in roles, and the director starts it. Every client
-- follows the same place in the play. A line of the player's own waits for their key press or click
-- (Core/Prime.lua, with no time running out), as the game asks of every line an addon says
-- outdoors; once it is said, everyone moves on. A role nobody plays is the director's. Directions
-- and headings are shown, never said: the director's client moves past them after a short pause.
-- A rehearsal is the same play on this client alone, with the player's lines shown only to them. A
-- private rehearsal is a staged play whose lines go to the group's own chat instead of /say, /yell
-- and /e, so only the cast hears them.
--
-- The director is the authority on the cast, the state and the place. This file holds the session
-- and the performance; Core/StageMessages.lua answers other players' messages and
-- Core/StageWatch.lua follows the group and players who cannot send. They reach the session
-- through ns.StageCore, which nothing else uses. Lua 5.1 only.
local Stage = {}
local Core = {}

local DIRECTION_PAUSE = 3     -- seconds a stage direction shows
local HEADING_PAUSE = 1.5     -- seconds a heading ("Act 2, Scene 1") shows
local READ_BASE, READ_PER_BYTE, READ_MAX = 1.5, 0.05, 12   -- a rehearsal's time to read another role's line
local PLACES = 10             -- seconds of "Places!" before the curtain goes up
local OFFER_KEEP = 600        -- seconds an offer stays open
local MAX_CHAT = 255          -- bytes in one chat message

local session   -- the play this client is in, or nil (see newSession)
local offers = {}   -- [session id] = { id, director, name, roles, count, fingerprint, at, play }
local lastReoffer
local declined = {}   -- [session id] = true for each offer the player said Not now to

local function L(key, ...) return ns.L(key, ...) end
local function me() return ns.Comm.me() end
local function emit(what) ns.Bus.emit("stage.changed", what) end
local function say(text) print(text) end

local function rows() return session and session.play and session.play.rows or {} end

local function roleName(index)
  local roles = session and (session.play and session.play.roles or session.roles) or {}
  return roles[index] or "?"
end

local function newSession(fields)
  return {
    id = fields.id, director = fields.director, isDirector = fields.isDirector or false,
    rehearsal = fields.rehearsal or false,
    tongue = fields.tongue == true,
    private = fields.private or false,   -- lines go to party or raid chat, not out loud
    name = fields.name, play = fields.play, fingerprint = fields.fingerprint,
    count = fields.count or (fields.play and #fields.play.rows) or 0,
    -- The roles as the offer named them, until the play itself arrives.
    roles = fields.roles or (fields.play and fields.play.roles) or {},
    cast = {},        -- [role index] = full name
    company = {},     -- director: [full name] = { want = role name or nil }, everyone who joined
    ready = {},       -- [full name] = true for each player known to have the play
    state = "casting",   -- "casting", "places", "playing", "paused" or "ended"
    at = 1,           -- the row the play has come to
    seq = 0,          -- bumped at every change of place or state, so a late timer does nothing
    -- Bumped by the director at every move it chooses (a skip, a step back, a restart) and sent with
    -- the place, so a late message never sends anyone back to a line already said.
    move = 0,
    stay = nil,       -- director: a stage direction gone back to, which waits for a skip
    offeredTo = {},   -- director: [full name] = true for each member the play was offered to
    sentTo = {},      -- director: [full name] = "whisper" or "group", how the play went to them
  }
end

-- Who says row i: its role's player, else the director; nil for a direction, a heading, or (in a
-- rehearsal) a role the player did not take.
local function ownerOf(i)
  local row = rows()[i]
  if not row or row.k ~= "l" then return nil end
  if session.cast[row.r] then return session.cast[row.r] end
  if session.rehearsal then return nil end
  return session.director
end

-- Everything but the play itself goes before long messages waiting in the queue.
local function send(kind, value, to)
  if not session or session.rehearsal then return false end
  return ns.Comm.send(kind, value, to, { high = kind ~= "play" })
end

local function placesLeft()
  if session.state ~= "places" or not session.placesUntil then return nil end
  return math.max(0, math.ceil(session.placesUntil - GetTime()))
end

-- Messages ---------------------------------------------------------------------------------------

local function sortedCast()
  local out = {}
  for index, name in pairs(session.cast) do out[#out + 1] = { index, name } end
  table.sort(out, function(a, b) return a[1] < b[1] end)
  return out
end

local function sortedReady()
  local out = {}
  for name in pairs(session.ready) do out[#out + 1] = name end
  table.sort(out)
  return out
end

local function broadcastState()
  if not (session and session.isDirector) then return end
  send("state", {
    s = session.id, n = session.name, c = session.count, f = session.fingerprint, r = session.roles,
    st = session.state, at = session.at, m = session.move, ca = sortedCast(), rd = sortedReady(), pl = placesLeft(),
    pv = session.private or nil, tongue = session.tongue or nil,
  })
end

-- byHand: the director chose to offer it again, so it shows even to players who said Not now.
local function sendOffer(byHand, roster)
  if not (session and session.isDirector) then return false end
  for _, member in ipairs(roster or ns.Comm.roster()) do session.offeredTo[member.name] = true end
  return send("offer", { s = session.id, n = session.name, r = session.roles, c = session.count, f = session.fingerprint,
    pv = session.private or nil, a = byHand or nil })
end

-- By whisper, which the game leaves out of its allowance, or through the group to someone a whisper
-- cannot reach (another realm).
local function sendPlayTo(name, throughGroup)
  local target = not throughGroup and ns.Comm.whisperable(name) and name or nil
  -- A failed whisper can trigger the group fallback synchronously, before sendPrepared returns.
  session.sentTo[name] = target and "whisper" or "group"
  if not ns.Comm.sendPrepared("play", session.encodedPlay, target) then
    session.sentTo[name] = nil
    say(L("STAGE_CANNOT_SEND"))
  end
end

-- The performance --------------------------------------------------------------------------------

local cue

local function dropHeld()
  if not session or not session.holdTag then return end
  local tag = session.holdTag
  session.held, session.holdTag = nil, nil
  if ns.Prime.tag() == tag then ns.Prime.clear() end
end

local function bump() session.seq = session.seq + 1 end

-- Move to row i and cue it. announce: the director tells everyone where the play is; "move" when
-- the director chose it (a skip or a step back), which then outranks a line said at the same time.
local function setAt(i, announce)
  if not session then return end
  local count = #rows() > 0 and #rows() or session.count
  i = math.max(1, math.min(count + 1, i))
  if session.held and session.held ~= i then dropHeld() end
  if session.at ~= i then session.dropped = nil end
  if session.stay ~= i then session.stay = nil end
  session.at = i
  -- Played to its end (not stopped early): what Core/Achievements.lua counts as a play finished.
  session.reachedEnd = i > count and count > 0
  bump()
  if announce and session.isDirector then
    if announce == "move" then session.move = session.move + 1 end
    send("at", { s = session.id, i = i, m = session.move })
  end
  emit("at")
  cue()
end

-- The play is over, and (from the director) everyone is told.
local function finished()
  if not session then return end
  dropHeld()
  session.dropped = nil
  session.state = "ended"
  bump()
  broadcastState()
  emit("ended")
  say(L("STAGE_THE_END", session.name))
end

-- After seconds, go on past row i, unless the play has moved or stopped since.
local function moveOnAfter(seconds, i, destination)
  local current, seq = session, session.seq
  ns.Client.after(seconds, function()
    if session == current and session.seq == seq and session.state == "playing" and session.at == i then
      setAt(destination or i + 1, destination and "move" or true)
    end
  end)
end

local function readTime(text)
  return math.min(READ_MAX, READ_BASE + #(text or "") * READ_PER_BYTE)
end

local function lineDropped(i)
  session.dropped = i
  emit("dropped")
end

-- Where the line goes: out loud on its own channel, the group's chat in a private rehearsal, or
-- nowhere but the player's own chat (a rehearsal alone, or a private one with no group left).
local function destination(channel)
  if session.rehearsal then return nil end
  if session.private then return ns.Comm.groupChannel() end
  return channel
end

local function sayHeld(i, text, channel, tag, parts)
  if not session or session.holdTag ~= tag or session.at ~= i or session.state ~= "playing" then return end
  session.held, session.holdTag = nil, nil
  local result = "said"
  local target = destination(channel)
  if target then result = ns.Speaker.sayPrepared(text, target, parts)
  else say(L("STAGE_REHEARSAL_LINE", roleName(rows()[i].r), text)) end
  if result ~= "said" then
    say(L(result == "locked" and "STAGE_LINE_LOCKED" or "STAGE_LINE_BLOCKED"))
    lineDropped(i)
    return
  end
  send("said", { s = session.id, i = i, m = session.move })
  setAt(i + 1, false)
end

local function groupEmote(text) return L("STAGE_GROUP_EMOTE", text) end

-- The line is worked out once, here, so what the card shows is what goes out.
local function hold(i)
  if session.held == i and session.holdTag and ns.Prime.tag() == session.holdTag then return end
  local row = rows()[i]
  local settings = ns.Store.settings()
  local wrap = session.private and row.c == "EMOTE" and groupEmote or nil
  local text, parts = ns.Speaker.playText(row.t, row.c, settings.stageAccent, session.tongue, wrap)
  if wrap and not parts then text = wrap(ns.Variables.fit(text, MAX_CHAT - #wrap(""))) end
  local tag = { session = session.id, i = i }
  session.held, session.holdTag, session.dropped = i, tag, nil
  local function putAway()
    if not session or session.holdTag ~= tag then return end
    session.held, session.holdTag = nil, nil
    if session.at == i and session.state == "playing" then lineDropped(i) end
  end
  ns.Prime.hold(function() sayHeld(i, text, row.c, tag, parts) end, putAway,
    { text = text, scene = L("STAGE_CARD_TITLE", roleName(row.r)), endless = true, tag = tag })
  emit("cue")
end

-- At the current row: the player's own line waits for their key; a direction or heading goes by on
-- the director's client; in a rehearsal, another role's line goes by once it could be read.
cue = function()
  if not session or session.state ~= "playing" or not session.play then return end
  local i = session.at
  local row = rows()[i]
  if not row then
    if session.isDirector then finished() end
    return
  end
  if row.k ~= "l" then
    if session.isDirector and session.stay ~= i then
      local route = session.routes and session.routes[i]
      if route and #route > 1 then return end
      moveOnAfter(row.k == "h" and HEADING_PAUSE or DIRECTION_PAUSE, i, route and route[1])
    end
    return
  end
  local owner = ownerOf(i)
  local mine = owner and owner == me()
  if session.held and (session.held ~= i or not mine) then dropHeld() end
  -- A cast update is not a request to restore a line the player put away.
  if session.dropped == i then
    if mine then return end
    session.dropped = nil
    emit("cue")
  end
  if mine then hold(i)
  elseif owner == nil and session.rehearsal then moveOnAfter(readTime(row.t), i) end
end

ns.Bus.on("settings.changed", function(what)
  if what ~= "stageTongue" or not (session and session.isDirector) then return end
  session.tongue = ns.Store.settings().stageTongue
  dropHeld()
  broadcastState()
  cue()
end)

-- Reading the session -----------------------------------------------------------------------------

-- The play this client is in, or nil. Read only: change it through the functions here.
function Stage.current() return session end

-- Places, playing or paused: moments keep quiet meanwhile.
function Stage.performing()
  if not session then return false end
  return session.state == "places" or session.state == "playing" or session.state == "paused"
end

function Stage.roleName(index) return roleName(index) end
function Stage.ownerOf(i) return session and ownerOf(i) end
function Stage.placesLeft() return session and placesLeft() end

function Stage.myRoles()
  local out = {}
  if not session then return out end
  local player = me()
  for index, name in pairs(session.cast) do
    if name == player then out[#out + 1] = index end
  end
  table.sort(out)
  return out
end

-- How many lines come before the player's next one: 0 when it is the line now, nil when they have
-- none left.
function Stage.linesUntilMine()
  if not session or not session.play then return nil end
  local player = me()
  local count = 0
  local i = session.at
  while i <= #rows() do
    local route = session.routes and session.routes[i]
    if route and #route > 1 then return nil, true end
    if rows()[i].k == "l" then
      if player and ownerOf(i) == player then return count end
      count = count + 1
    end
    i = route and route[1] or i + 1
  end
  return nil
end

local function offerOpen(offer)
  return GetTime() - offer.at <= OFFER_KEEP and ns.Comm.inGroup(offer.director)
end

-- The open offers, newest first, without the one the player is in. An old offer, or one whose
-- director has left the group, is forgotten.
function Stage.offers()
  local out = {}
  for id, offer in pairs(offers) do
    if not offerOpen(offer) then offers[id] = nil
    elseif not (session and session.id == id) then out[#out + 1] = offer end
  end
  table.sort(out, function(a, b) return a.at > b.at end)
  return out
end

function Stage.dismissOffer(id)
  offers[id] = nil
  declined[id] = true
  emit("offer")
end

-- Starting and leaving ---------------------------------------------------------------------------

local sessionCount = 0
local function newId(player)
  sessionCount = sessionCount + 1
  return player .. ":" .. math.floor(GetTime() * 10) .. ":" .. sessionCount
end

-- A session of the player's own, on a copy of a saved play (so editing it changes nothing here).
local function openOwn(playId, fields)
  if session then return nil, L("STAGE_ALREADY") end
  local saved = ns.Store.play(playId)
  if not saved then return nil, L("STAGE_PLAY_GONE") end
  local player = me()
  if not player then return nil, L("STAGE_NO_PLAYER") end
  local play = ns.Play.copy(saved)
  local routes, badRow = ns.Play.branches(play)
  if not routes then return nil, L("STAGE_BAD_BRANCH", badRow) end
  fields.id, fields.director, fields.isDirector = newId(player), player, true
  fields.tongue = ns.Store.settings().stageTongue
  fields.name, fields.play, fields.fingerprint = saved.name, play, ns.Play.fingerprint(play)
  session = newSession(fields)
  session.routes = routes
  return session
end

-- Stage a saved play as its director, offered to the group if there is one. opts.private: a
-- private rehearsal, its lines in the group's chat. Returns true, or nil and a message.
function Stage.direct(playId, opts)
  local opened, err = openOwn(playId, { private = opts and opts.private and true or false })
  if not opened then return nil, err end
  session.encodedPlay = ns.Comm.prepare({ s = session.id, p = { roles = session.play.roles, rows = session.play.rows } })
  if not session.encodedPlay then
    session = nil
    return nil, L("STAGE_PLAY_TOO_BIG")
  end
  session.ready[session.director] = true
  if ns.Comm.groupChannel() then
    if not ns.Comm.canSend() then say(L("STAGE_CANNOT_SEND")) end
    sendOffer()
  end
  emit("start")
  return true
end

-- Rehearse a saved play alone, as the role at roleIndex, or (nil) reading it through. Returns
-- true, or nil and a message.
function Stage.rehearse(playId, roleIndex)
  local opened, err = openOwn(playId, { rehearsal = true })
  if not opened then return nil, err end
  if roleIndex and session.play.roles[roleIndex] then session.cast[roleIndex] = session.director end
  emit("start")
  return true
end

-- Join an offered play, asking for a role by name (nil: any). A copy the player keeps, or one the
-- director sent before they joined, means nothing needs sending. Returns true, or nil and a message.
function Stage.join(offerId, wanted)
  if session then return nil, L("STAGE_ALREADY") end
  local offer = offers[offerId]
  if not offer then return nil, L("STAGE_OFFER_GONE") end
  offers[offerId] = nil
  if not offerOpen(offer) then return nil, L("STAGE_OFFER_GONE") end
  session = newSession({ id = offer.id, director = offer.director, name = offer.name, roles = offer.roles,
    count = offer.count, fingerprint = offer.fingerprint, private = offer.private })
  local kept = ns.Store.playByFingerprint(offer.fingerprint)
  session.play = kept and ns.Play.copy(kept) or offer.play
  if session.play then session.routes = ns.Play.branches(session.play) end
  if ns.Comm.canSend() then
    send("join", { s = session.id, w = wanted, h = session.play and offer.fingerprint or nil })
  else
    say(L("STAGE_CANNOT_SEND"))
  end
  emit("start")
  return true
end

-- An actor leaves the cast; the director's leaving ends the play for everyone.
function Stage.leave()
  if not session then return end
  if not session.isDirector then send("leave", { s = session.id })
  elseif session.state ~= "ended" and not session.rehearsal then finished() end
  dropHeld()
  session = nil
  emit("left")
end

-- Keep the play the director sent as one of the player's own. Returns its id, or nil and a message.
function Stage.keep()
  if not (session and session.play) then return nil, L("STAGE_NO_PLAY_YET") end
  return ns.Store.savePlay(nil, session.name, session.play)
end

-- Have the player's line wait for their key again after it was put away (out of character, another
-- voice, or chat closed).
function Stage.cueAgain()
  local owner = session and session.state == "playing" and ownerOf(session.at)
  if not owner or owner ~= me() then return false end
  session.held, session.holdTag = nil, nil
  hold(session.at)
  return true
end

-- The director's controls ------------------------------------------------------------------------

local function directing()
  return session and session.isDirector and session.state ~= "ended"
end

-- Cast the role at index: a full name, or nil for nobody (the director reads it). Someone cast who
-- never asked to join (an account that cannot send) is sent the play all the same.
function Stage.cast(index, name)
  if not directing() or not session.roles[index] then return false end
  session.cast[index] = name
  if name and name ~= me() and not session.sentTo[name] and not session.ready[name] and not session.rehearsal then
    sendPlayTo(name)
  end
  broadcastState()
  emit("cast")
  cue()
  return true
end

function Stage.reoffer()
  if not directing() or session.rehearsal then return false end
  lastReoffer = GetTime()
  return sendOffer(true)
end

-- A countdown everyone sees, then the play starts.
function Stage.places(seconds)
  if not directing() then return false end
  seconds = tonumber(seconds) or PLACES
  if seconds <= 0 then return Stage.start() end
  session.state = "places"
  session.placesUntil = GetTime() + seconds
  bump()
  dropHeld()
  local current, deadline = session, session.placesUntil
  broadcastState()
  say(L("STAGE_PLACES_CHAT", session.name, placesLeft()))
  emit("places")
  ns.Client.after(seconds, function()
    if session == current and session.placesUntil == deadline and session.state == "places" then Stage.start() end
  end)
  return true
end

-- Start, or go on after a pause. An ended play starts again from the top.
function Stage.start()
  if not (session and session.isDirector) then return false end
  if session.state == "ended" or session.at > #rows() then
    session.at = 1
    session.reachedEnd = false
    session.move = session.move + 1
  end
  session.state = "playing"
  session.placesUntil = nil
  session.stay = nil
  bump()
  broadcastState()
  emit("playing")
  cue()
  return true
end

function Stage.pause()
  if not directing() or session.state ~= "playing" then return false end
  session.state = "paused"
  bump()
  dropHeld()
  broadcastState()
  emit("paused")
  return true
end

-- Go to row i: a step back, a skip, or a scene.
function Stage.jump(i)
  if not directing() then return false end
  setAt(i, "move")
  return true
end

function Stage.choose(index)
  if not directing() or session.state ~= "playing" then return false end
  local route = session.routes and session.routes[session.at]
  if not route or #route < 2 or not route[index] then return false end
  return Stage.jump(route[index])
end

-- A step back onto a stage direction or heading stays on it until the next skip.
function Stage.back()
  if not (directing() and session.at > 1) then return false end
  local row = rows()[session.at - 1]
  if row and row.k ~= "l" then session.stay = session.at - 1 end
  return Stage.jump(session.at - 1)
end
function Stage.skip() return session and Stage.jump(session.at + 1) or false end

function Stage.finish()
  if not directing() then return false end
  finished()
  return true
end

-- For Core/StageMessages.lua and Core/StageWatch.lua only.
Core.session = function() return session end
Core.offers = offers
Core.declined = declined
Core.lastReoffer = function() return lastReoffer end
Core.me, Core.emit, Core.say = me, emit, say
Core.ownerOf, Core.setAt, Core.cue, Core.dropHeld, Core.bump = ownerOf, setAt, cue, dropHeld, bump
Core.send, Core.broadcastState, Core.sendPlayTo = send, broadcastState, sendPlayTo
Core.placesLeft = placesLeft
-- To new members only: an automatic offer does not show again to players who said Not now.
Core.offerNew = function(roster)
  lastReoffer = GetTime()
  return sendOffer(false, roster)
end

ns.StageCore = Core
ns.Stage = Stage
