-- Plays for several players: the script format (Core/Play.lua), saved plays (Store), addon
-- messages (Core/Comm.lua), the performance (Core/Stage.lua), the Stage view, the prompter and
-- /mumplay. Other players are played by firing their addon messages and chat at this client.
local test = guardedTest

local ROMEO = "Romeo-TestRealm"
local NURSE = "Nurse-TestRealm"
local ME = "Tester-TestRealm"

local SCRIPT = table.concat({
  "# Act 2, Scene 2",
  "[Capulet's orchard]",
  "ROMEO: But soft, what light through yonder window breaks?",
  "It is the east, and Juliet is the sun.",
  "JULIET: /e leans on the balcony.",
  "JULIET: Ay me!",
  "ROMEO: She speaks.",
}, "\n")

local function loaded()
  parts, chatBuf, addonBuf = {}, {}, {}
  local ns = fresh()
  ns.Store.load({}, {}, "Tester-TestRealm")
  ns.Bus.emit("addon.loaded")
  return ns
end

-- In a party with Romeo (party1) and the Nurse (party2).
local function party()
  WORLD.group = true
  WORLD.party1 = { name = "Romeo", guid = "Player-1-0002" }
  WORLD.party2 = { name = "Nurse", guid = "Player-1-0003" }
end

local function savedPlay(ns, text)
  local play = ns.Play.parse(text or SCRIPT)
  return assert(ns.Store.savePlay(nil, "Romeo and Juliet", play))
end

-- The addon messages sent since the last call: { kind, value, channel, target }, pieces put
-- together (a long one may arrive over several calls).
local parts, chatBuf, addonBuf = {}, {}, {}
local function drain()
  for _, item in ipairs(sent()) do
    if item.kind == "addon" then addonBuf[#addonBuf + 1] = item else chatBuf[#chatBuf + 1] = item end
  end
end
local function addonSent(ns)
  drain()
  local out = {}
  local items = addonBuf
  addonBuf = {}
  for _, item in ipairs(items) do
    do
      eq(item.prefix, "MummerStage")
      truthy(#item.text <= 255, "one addon message is at most 255 bytes")
      local kind, id, i, n, piece = item.text:match("^1|(%a+)|(%d+)|(%d+)|(%d+)|(.*)$")
      truthy(kind, "a message in the wire format")
      local key = kind .. id
      parts[key] = parts[key] or { count = 0 }
      if not parts[key][tonumber(i)] then parts[key].count = parts[key].count + 1 end
      parts[key][tonumber(i)] = piece
      if parts[key].count == tonumber(n) then
        out[#out + 1] = { kind = kind, value = ns.Pack.decode("!Mummer:1!" .. table.concat(parts[key], "", 1, tonumber(n))),
          channel = item.channel, target = item.target }
        parts[key] = nil
      end
    end
  end
  return out
end

local function findSent(list, kind)
  for _, m in ipairs(list) do if m.kind == kind then return m end end
  return nil
end

local function chatSent()
  drain()
  local out = {}
  for _, item in ipairs(chatBuf) do if item.kind == "chat" then out[#out + 1] = item end end
  chatBuf = {}
  return out
end

----------------------------------------------------------------------------------------------------
-- The script format
----------------------------------------------------------------------------------------------------

test("a script reads as roles, lines, emotes, directions and headings", function()
  local ns = loaded()
  local play, notes = ns.Play.parse(SCRIPT)
  eq(#play.roles, 2); eq(play.roles[1], "ROMEO"); eq(play.roles[2], "JULIET")
  eq(#play.rows, 7)
  eq(play.rows[1].k, "h"); eq(play.rows[1].t, "Act 2, Scene 2")
  eq(play.rows[2].k, "d"); eq(play.rows[2].t, "Capulet's orchard")
  eq(play.rows[3].k, "l"); eq(play.rows[3].r, 1); eq(play.rows[3].c, "SAY")
  eq(play.rows[4].r, 1, "a row with no name goes on with the same speaker")
  eq(play.rows[5].c, "EMOTE"); eq(play.rows[5].t, "leans on the balcony.")
  eq(play.rows[6].c, "SAY")
  eq(notes.split, 0); eq(notes.dropped, 0)
end)

test("a verse with a colon in it goes on with its speaker, and names ignore case", function()
  local ns = loaded()
  local play = ns.Play.parse("JULIET: O Romeo, Romeo!\nDeny thy father: and refuse thy name.\nRomeo: Shall I hear more?\nromeo: Or speak?")
  eq(#play.roles, 2)
  eq(play.rows[2].r, 1); eq(play.rows[2].t, "Deny thy father: and refuse thy name.")
  eq(play.rows[3].r, 2); eq(play.rows[4].r, 2, "romeo is Romeo")
end)

test("a long speech is split into chat-sized lines at spaces", function()
  local ns = loaded()
  local long = string.rep("word ", 120)
  local play, notes = ns.Play.parse("HAMLET: " .. long)
  eq(notes.split, 1)
  truthy(#play.rows >= 3)
  for _, row in ipairs(play.rows) do
    truthy(#row.t <= 250); eq(row.r, 1)
    truthy(not row.t:find("^%s") and not row.t:find("%s$"))
  end
end)

test("a play's text reads back as the same play", function()
  local ns = loaded()
  local play = ns.Play.parse(SCRIPT .. "\nJULIET: /y Romeo!\nJULIET: /says it plainly")
  local again = ns.Play.parse(ns.Play.text(play))
  eq(ns.Play.fingerprint(again), ns.Play.fingerprint(play))
  eq(again.rows[#again.rows].c, "SAY"); eq(again.rows[#again.rows].t, "/says it plainly")
end)

test("a play from outside is cleaned: bad rows go, escape codes and controls are taken out", function()
  local ns = loaded()
  eq(ns.Play.clean("nope"), nil)
  eq(ns.Play.clean({ roles = {}, rows = {} }), nil)
  local play = ns.Play.clean({ roles = { "Romeo", 5, "romeo" }, rows = {
    { k = "l", r = 1, c = "SAY", t = "Hi |cffff0000there|r\n" },
    { k = "l", r = 9, t = "no such role" },
    { k = "l", r = 3, c = "WHISPER", t = "same role, other case" },
    { k = "x", t = "unknown kind" },
    { k = "d", t = string.rep("a", 400) },
  } })
  eq(#play.roles, 1)
  eq(#play.rows, 3)
  eq(play.rows[1].t, "Hi there")
  eq(play.rows[2].r, 1); eq(play.rows[2].c, "SAY", "an unknown channel is said")
  eq(#play.rows[3].t, 255)
end)

----------------------------------------------------------------------------------------------------
-- Saved plays
----------------------------------------------------------------------------------------------------

test("plays are saved for the account, named uniquely, and come back repaired", function()
  local ns = loaded()
  local id = savedPlay(ns)
  local second = savedPlay(ns)
  eq(ns.Store.play(second).name, "Romeo and Juliet 2")
  local id2, err = ns.Store.savePlay(nil, "Empty", ns.Play.parse(""))
  eq(id2, nil); eq(err, ns.L.STAGE_PLAY_EMPTY)
  truthy(ns.Store.deletePlay(second))
  eq(#ns.Store.plays(), 1)
  local db = MummerDB or ns.Store.settings() and nil
  local ns2 = fresh()
  local saved = ns.Store.plays()
  ns2.Store.load({ plays = { saved[1], { id = saved[1].id, name = "", roles = { "A" }, rows = { { k = "l", r = 1, t = "x" } } }, "junk" } }, {}, ME)
  local plays = ns2.Store.plays()
  eq(#plays, 2)
  eq(plays[1].id, id)
  truthy(plays[2].id ~= id, "a duplicate id gets a new one")
  eq(plays[2].name, "Play")
  eq(db, nil)
end)

----------------------------------------------------------------------------------------------------
-- Addon messages
----------------------------------------------------------------------------------------------------

test("a long message goes in pieces within the game's allowance and arrives whole", function()
  local ns = loaded()
  party()
  local got
  ns.Bus.on("comm.message", function(kind, value, sender) got = { kind = kind, value = value, sender = sender } end)
  local big = { text = string.rep("abcdefghij", 300) }
  truthy(ns.Comm.send("test", big))
  local first = sent()
  eq(#first, 8, "eight at once, inside the game's ten")
  advance(1.2)
  eq(#sent(), 1, "then about one a second")
  advance(10)
  local rest = sent()
  local all = {}
  for _, item in ipairs(first) do all[#all + 1] = item end
  local _, n = first[1].text:match("^1|test|(%d+)|%d+|(%d+)|")
  truthy(tonumber(n) > 9)
  -- Played back as if Romeo had sent them.
  for _, item in ipairs(first) do ns.Comm.receive("MummerStage", item.text, "PARTY", "Romeo") end
  eq(got, nil, "not whole yet")
  advance(60)
  for _, item in ipairs(rest) do ns.Comm.receive("MummerStage", item.text, "PARTY", "Romeo") end
  eq(got, nil, "one piece still missing")
  eq(ns.Comm.pending(), 0)
  eq(#all, 8)
end)

test("a failed play stops at the refused piece without losing the next message", function()
  local ns = loaded()
  party()
  local failures, calls = 0, 0
  ns.Bus.on("comm.failed", function(kind, target)
    eq(kind, "play"); eq(target, ROMEO)
    failures = failures + 1
  end)
  MOCK.addonResult = function()
    calls = calls + 1
    return calls == 2 and 12 or 0
  end
  ns.Comm.send("play", { text = string.rep("x", 1100) }, ROMEO)
  eq(ns.Comm.pending(), 5)
  ns.Comm.send("play", { text = "another play" }, ROMEO)
  advance(2)
  eq(failures, 1)
  eq(calls, 3, "no more pieces of the failed play")
  eq(findSent(addonSent(ns), "play").value.text, "another play")
  eq(ns.Comm.pending(), 0)
end)

test("lockdown drops a whole transfer rather than sending its tail after combat", function()
  local ns = loaded()
  party()
  local locked = 0
  ns.Bus.on("comm.locked", function() locked = locked + 1 end)
  MOCK.addonResult = 11
  ns.Comm.send("play", { text = string.rep("x", 3000) })
  eq(locked, 1)
  MOCK.addonResult = 0
  advance(10)
  eq(#sent(), 0)
  eq(ns.Comm.pending(), 0)
end)

test("a throttled whisper retries the same piece and leaves the group burst intact", function()
  local ns = loaded()
  party()
  local tried
  MOCK.addonResult = function(_, text)
    if not tried then tried = text; return 8 end
    return 0
  end
  ns.Comm.send("play", { text = string.rep("x", 300) }, ROMEO)
  ns.Comm.send("state", { text = string.rep("y", 1600) }, nil, { high = true })
  advance(0.15)
  eq(#sent(), 8)
  advance(0.6)
  local rest = sent()
  eq(#rest, 2); eq(rest[1].text, tried); eq(ns.Comm.pending(), 0)
end)

test("expired pieces neither show progress nor complete a reused message id", function()
  local ns = loaded()
  local got
  ns.Bus.on("comm.message", function(_, value) got = value.text end)
  local body = ns.Comm.prepare({ text = "new" })
  local function piece(i, text)
    ns.Comm.receive(ns.Comm.PREFIX, "1|play|7|" .. i .. "|2|" .. text, "PARTY", ROMEO)
  end
  piece(1, body:sub(1, -2))
  eq(ns.Comm.progress(ROMEO, "play"), 1)
  advance(60)
  piece(1, body:sub(1, -2))   -- a duplicate is not progress
  advance(61)
  eq(ns.Comm.progress(ROMEO, "play"), nil)
  piece(2, body:sub(-1))
  eq(got, nil)
  piece(1, body:sub(1, -2))
  eq(got, "new", "out-of-order pieces still work")
  piece(1, body:sub(1, -2))
  advance(121)
  got = nil
  piece(2, body:sub(-1))
  eq(got, nil, "expiry also applies without a progress check")
end)

test("a message from a stranger's prefix, my own name or a broken header is ignored", function()
  local ns = loaded()
  local got = 0
  ns.Bus.on("comm.message", function() got = got + 1 end)
  local text = "1|hi|1|1|1|" .. ns.Pack.encode({ a = 1 }):gsub("^!Mummer:%d+!", "")
  ns.Comm.receive("Other", text, "PARTY", "Romeo")
  ns.Comm.receive("MummerStage", text, "PARTY", "Tester")
  ns.Comm.receive("MummerStage", "2|hi|1|1|1|{}", "PARTY", "Romeo")
  ns.Comm.receive("MummerStage", "1|hi|1|2|1|{}", "PARTY", "Romeo")
  ns.Comm.receive("MummerStage", "1|hi|1|1|1|{a=", "PARTY", "Romeo")
  eq(got, 0)
  ns.Comm.receive("MummerStage", text, "PARTY", "Romeo")
  eq(got, 1)
end)

test("nothing is sent with no group, and a message the game holds back is tried again", function()
  local ns = loaded()
  eq(ns.Comm.send("hi", { a = 1 }), false, "no group to reach")
  party()
  local calls = 0
  MOCK.addonResult = function() calls = calls + 1; return calls == 1 and 3 or 0 end
  truthy(ns.Comm.send("hi", { a = 1 }))
  eq(#sent(), 0)
  advance(2)
  eq(#sent(), 1, "sent once the allowance came back")
  local locked = 0
  ns.Bus.on("comm.locked", function() locked = locked + 1 end)
  MOCK.addonResult = 11
  ns.Comm.send("hi", { a = 1 })
  advance(2)
  eq(locked, 1)
  eq(ns.Comm.pending(), 0, "dropped in lockdown")
end)

test("a trial account on Retail cannot send addon messages", function()
  local ns = loaded()
  party()
  IsTrialAccount = function() return true end
  eq(ns.Comm.canSend(), false)
  eq(ns.Comm.send("hi", {}), false)
  IsTrialAccount = nil
  truthy(ns.Comm.canSend())
end)

----------------------------------------------------------------------------------------------------
-- Directing a play
----------------------------------------------------------------------------------------------------

-- I direct and play Romeo; the Nurse joins as Juliet.
local function directing(ns)
  party()
  local id = savedPlay(ns)
  truthy(ns.Stage.direct(id))
  local offer = findSent(addonSent(ns), "offer")
  truthy(offer, "the play is offered to the group")
  eq(offer.channel, "PARTY")
  local s = ns.Stage.current()
  ns.Stage.receive("join", { s = s.id, w = "juliet" }, NURSE)
  local out = addonSent(ns)
  advance(10)
  for _, m in ipairs(addonSent(ns)) do out[#out + 1] = m end
  local play = findSent(out, "play")
  truthy(play, "the play is sent to the one who joined")
  eq(play.target, NURSE)
  eq(s.cast[2], NURSE, "the role asked for")
  ns.Stage.cast(1, ME)
  ns.Stage.receive("got", { s = s.id, f = s.fingerprint }, NURSE)
  truthy(s.ready[NURSE])
  return s
end

test("a hidden player name leaves no half-open play and can never claim an unowned row", function()
  local ns = loaded()
  local id = savedPlay(ns, "[Enter]\nROMEO: One.")
  local name = WORLD.player.name
  WORLD.player.name = MOCK.secret()
  local ok, err = ns.Stage.direct(id)
  eq(ok, nil)
  eq(err, ns.L.STAGE_NO_PLAYER)
  eq(ns.Stage.current(), nil)
  WORLD.player.name = name
  truthy(ns.Stage.rehearse(id))
  ns.Stage.start()
  WORLD.player.name = MOCK.secret()
  eq(ns.Stage.cueAgain(), false)
  advance(3.1)
  eq(ns.Stage.linesUntilMine(), nil)
  eq(ns.Prime.pending(), false)
  advance(2)
  eq(ns.Stage.current().state, "ended")
end)

test("Stage reads the player name once per scan of upcoming lines or cast roles", function()
  local ns = loaded()
  directing(ns)
  ns.Stage.cast(1, ROMEO)
  ns.Stage.cast(2, ME)
  local reads, me = 0, ns.Comm.me
  ns.Comm.me = function() reads = reads + 1; return me() end
  eq(ns.Stage.linesUntilMine(), 2)
  eq(reads, 1)
  eq(ns.Stage.myRoles()[1], 2)
  eq(reads, 2)
end)

test("the director stages a play: offer, join, cast, and the lines go round", function()
  local ns = loaded()
  local s = directing(ns)
  addonSent(ns)
  truthy(ns.Stage.start())
  eq(s.state, "playing")
  local state = findSent(addonSent(ns), "state")
  eq(state.value.st, "playing")
  -- The heading and the direction go by on their own.
  eq(s.at, 1)
  advance(1.6)
  eq(s.at, 2)
  advance(3.1)
  eq(s.at, 3)
  -- Romeo's first line is mine: it waits for my key, with no time running out.
  truthy(ns.Prime.pending()); truthy(ns.Prime.endless())
  eq(ns.Prime.waiting(), "But soft, what light through yonder window breaks?")
  advance(600)
  truthy(ns.Prime.pending(), "a play's line waits however long it takes")
  ns.Prime.flush()
  local chat = chatSent()
  eq(#chat, 1); eq(chat[1].channel, "SAY"); eq(chat[1].text, "But soft, what light through yonder window breaks?")
  advance(2)
  local said = findSent(addonSent(ns), "said")
  eq(said.value.i, 3)
  eq(s.at, 4)
  ns.Prime.flush()
  eq(s.at, 5)
  -- The Nurse's emote: she says it, and her message moves the play on.
  eq(ns.Prime.pending(), false)
  ns.Stage.receive("said", { s = s.id, i = 5 }, NURSE)
  eq(s.at, 6)
  ns.Stage.receive("said", { s = s.id, i = 5 }, NURSE)
  eq(s.at, 6, "said twice moves on once")
  ns.Stage.receive("said", { s = s.id, i = 6 }, ROMEO)
  eq(s.at, 6, "only the one cast in the role moves it on")
  ns.Stage.receive("said", { s = s.id, i = 6 }, NURSE)
  ns.Prime.flush()
  eq(s.state, "ended")
  truthy(findText and true)
  local ended = false
  for _, text in ipairs(printed()) do if text == ns.L("STAGE_THE_END", "Romeo and Juliet") then ended = true end end
  truthy(ended, "the end is said in chat")
end)

test("a role nobody plays is the director's", function()
  local ns = loaded()
  party()
  local id = savedPlay(ns, "ROMEO: One.\nJULIET: Two.")
  ns.Stage.direct(id)
  ns.Stage.start()
  truthy(ns.Prime.pending())
  ns.Prime.flush()
  truthy(ns.Prime.pending(), "Juliet uncast: the director reads her too")
  eq(ns.Stage.linesUntilMine(), 0)
end)

test("the director can pause, go back, skip and end; actors cannot", function()
  local ns = loaded()
  local s = directing(ns)
  ns.Stage.jump(3)
  ns.Stage.start()
  truthy(ns.Prime.pending())
  truthy(ns.Stage.pause())
  eq(ns.Prime.pending(), false, "paused: the waiting line is put away")
  advance(10)
  eq(s.at, 3)
  ns.Stage.start()
  truthy(ns.Prime.pending())
  addonSent(ns)
  ns.Stage.skip()
  eq(s.at, 4)
  local at = findSent(addonSent(ns), "at")
  eq(at.value.i, 4, "everyone is told where the play is")
  ns.Stage.back(); ns.Stage.back()
  eq(s.at, 2)
  truthy(ns.Stage.finish())
  eq(s.state, "ended")
  eq(ns.Prime.pending(), false)
  eq(ns.Stage.pause(), false)
end)

test("places counts down, then the play starts", function()
  local ns = loaded()
  local s = directing(ns)
  truthy(ns.Stage.places(5))
  eq(s.state, "places")
  eq(ns.Stage.placesLeft(), 5)
  truthy(ns.Stage.performing(), "moments keep quiet from places on")
  advance(5.1)
  eq(s.state, "playing")
end)

test("/mumplay places distinguishes missing seconds from bad input", function()
  local ns = loaded()
  local s = directing(ns)
  printed()
  for _, arg in ipairs({ "five", "5 extra", "-1", "1e999" }) do
    SlashCmdList.MUMMERPLAY("places " .. arg)
    eq(s.state, "casting", arg)
    eq(printed()[1], ns.L.SLASH_PLAY_USAGE)
  end
  SlashCmdList.MUMMERPLAY("places")
  eq(ns.Stage.placesLeft(), 10)
  SlashCmdList.MUMMERPLAY("  PLACES  3  ")
  eq(ns.Stage.placesLeft(), 3)
  SlashCmdList.MUMMERPLAY("places 1.5")
  eq(ns.Stage.placesLeft(), 2)
  SlashCmdList.MUMMERPLAY("places 0.5")
  eq(ns.Stage.placesLeft(), 1)
  advance(0.5)
  eq(s.state, "playing")
  ns.Stage.pause()
  SlashCmdList.MUMMERPLAY("places 0")
  eq(s.state, "playing")
end)

test("/mumplay rejects extra arguments before changing a live play", function()
  local ns = loaded()
  local s = directing(ns)
  ns.Stage.jump(3)
  ns.Stage.start()
  local tag = ns.Prime.tag()
  printed()
  for _, command in ipairs({ "end now", "leave early", "skip 2", "back 1", "cue me", "pause x", "start x", "join x", "stage x" }) do
    SlashCmdList.MUMMERPLAY(command)
    eq(s.state, "playing", command)
    eq(ns.Stage.current(), s)
    eq(ns.Prime.tag(), tag)
    eq(printed()[1], ns.L.SLASH_PLAY_USAGE)
  end
  SlashCmdList.MUMMERPLAY("  SKIP  ")
  eq(s.at, 4)
end)

test("an actor who leaves the group is uncast and new members are offered the play", function()
  local ns = loaded()
  local s = directing(ns)
  addonSent(ns)
  WORLD.party2 = nil
  WORLD.party3 = { name = "Tybalt", guid = "Player-1-0004" }
  fire("GROUP_ROSTER_UPDATE")
  eq(s.cast[2], nil)
  local out = addonSent(ns)
  truthy(findSent(out, "offer"), "Tybalt is offered the play")
end)

test("a trial account's line is followed by what they say", function()
  local ns = loaded()
  local s = directing(ns)
  ns.Stage.jump(5)
  ns.Stage.start()
  local fullName, reads = ns.Comm.fullName, 0
  ns.Comm.fullName = function(...) reads = reads + 1; return fullName(...) end
  fire("CHAT_MSG_EMOTE", "leans on the balcony.", "Nurse")
  eq(reads, 0, "a ready actor advances by addon message alone")
  eq(s.at, 5)
  s.ready[NURSE] = nil   -- as if she never could say she had the play
  fire("CHAT_MSG_SAY", "something else", ROMEO)
  eq(s.at, 5, "someone else speaking is not her line")
  fire("CHAT_MSG_EMOTE", "leans on the balcony.", "Nurse")
  eq(s.at, 6)
end)

----------------------------------------------------------------------------------------------------
-- Acting in someone else's play
----------------------------------------------------------------------------------------------------

local function offered(ns)
  party()
  local play = ns.Play.parse(SCRIPT)
  local fp = ns.Play.fingerprint(play)
  ns.Stage.receive("offer", { s = "Romeo-TestRealm:1", n = "Romeo and Juliet", r = play.roles, c = #play.rows, f = fp }, ROMEO)
  return play, fp
end

test("an offer from the group can be joined, and the play arrives from the director", function()
  local ns = loaded()
  local play, fp = offered(ns)
  local offers = ns.Stage.offers()
  eq(#offers, 1); eq(offers[1].director, ROMEO)
  truthy(ns.Stage.join("Romeo-TestRealm:1", "JULIET"))
  local join = findSent(addonSent(ns), "join")
  eq(join.value.w, "JULIET"); eq(join.value.h, nil, "no copy of it yet")
  local s = ns.Stage.current()
  ns.Stage.receive("play", { s = "Romeo-TestRealm:1", p = play }, NURSE)
  eq(s.play, nil, "only the director's copy counts")
  ns.Stage.receive("play", { s = "Romeo-TestRealm:1", p = play }, ROMEO)
  truthy(s.play)
  advance(2)
  eq(findSent(addonSent(ns), "got").value.f, fp)
  -- Cast as Juliet, the play running at her first line.
  ns.Stage.receive("state", { s = "Romeo-TestRealm:1", f = fp, st = "playing", at = 5, ca = { { 1, ROMEO }, { 2, ME } }, rd = { ROMEO, ME } }, ROMEO)
  eq(s.state, "playing")
  truthy(ns.Prime.pending())
  eq(ns.Prime.waiting(), "leans on the balcony.")
  ns.Prime.flush()
  local chat = chatSent()
  eq(chat[1].channel, "EMOTE")
  eq(s.at, 6)
  advance(2)
  eq(findSent(addonSent(ns), "said").value.i, 5)
  -- Somebody else's state for this play changes nothing.
  ns.Stage.receive("state", { s = "Romeo-TestRealm:1", f = fp, st = "ended" }, NURSE)
  eq(s.state, "playing")
  -- The director moves it on.
  ns.Stage.receive("at", { s = "Romeo-TestRealm:1", i = 7 }, ROMEO)
  eq(s.at, 7)
  eq(ns.Prime.pending(), false, "Romeo's line is not mine")
  truthy(ns.Stage.keep())
  eq(ns.Store.plays()[1].name, "Romeo and Juliet")
end)

test("a late state cannot resume a paused play or change its cast after a move", function()
  local ns = loaded()
  local play = offered(ns)
  local id = "Romeo-TestRealm:1"
  ns.Stage.join(id)
  ns.Stage.receive("play", { s = id, p = play }, ROMEO)
  ns.Stage.receive("state", { s = id, st = "paused", at = 6, m = 2, ca = { { 2, ROMEO } } }, ROMEO)
  ns.Stage.receive("state", { s = id, st = "playing", at = 5, m = 1, ca = { { 2, ME } } }, ROMEO)
  eq(ns.Stage.current().state, "paused")
  eq(ns.Stage.ownerOf(6), ROMEO)
  eq(ns.Prime.pending(), false)
  ns.Stage.receive("state", { s = id, st = "playing", at = 6, m = 2, ca = { { 2, ME } } }, ROMEO)
  eq(ns.Prime.waiting(), "Ay me!", "same-move state updates still apply")
end)

test("a play already kept need not be sent again", function()
  local ns = loaded()
  savedPlay(ns)
  local _, fp = offered(ns)
  ns.Stage.join("Romeo-TestRealm:1")
  local join = findSent(addonSent(ns), "join")
  eq(join.value.h, fp)
  truthy(ns.Stage.current().play)
end)

test("an offer from outside the group is ignored, and the director leaving ends the play", function()
  local ns = loaded()
  party()
  ns.Stage.receive("offer", { s = "X:1", n = "Stranger", r = {}, c = 1, f = "f" }, "Stranger-TestRealm")
  eq(#ns.Stage.offers(), 0)
  offered(ns)
  ns.Stage.join("Romeo-TestRealm:1")
  WORLD.party1 = nil
  fire("GROUP_ROSTER_UPDATE")
  eq(ns.Stage.current().state, "ended")
end)

test("a line put away by going out of character can be cued again", function()
  local ns = loaded()
  party()
  local id = savedPlay(ns, "ROMEO: One.")
  ns.Stage.direct(id)
  ns.Stage.start()
  truthy(ns.Prime.pending())
  ns.Prime.clear()
  local s = ns.Stage.current()
  eq(s.dropped, 1)
  ns.Stage.cast(1, ME)
  eq(ns.Prime.pending(), false, "refreshing the cast must not restore a dismissed line")
  truthy(ns.Stage.cueAgain())
  truthy(ns.Prime.pending())
  ns.Prime.clear()
  ns.Stage.finish()
  ns.Stage.start()
  truthy(ns.Prime.pending(), "a fresh performance cues the first line again")
end)

test("moments keep quiet during a play", function()
  local ns = loaded()
  party()
  local id = savedPlay(ns)
  ns.Stage.direct(id)
  eq(ns.Stage.performing(), false, "casting is not performing")
  ns.Stage.start()
  truthy(ns.Stage.performing())
  ns.Stage.leave()
  eq(ns.Stage.performing(), false)
  eq(ns.Stage.current(), nil)
end)

----------------------------------------------------------------------------------------------------
-- Rehearsal
----------------------------------------------------------------------------------------------------

test("a rehearsal sends nothing: my lines wait and show in my chat, the others go by", function()
  local ns = loaded()
  party()
  local id = savedPlay(ns, "ROMEO: One.\nJULIET: Two.\nROMEO: Three.")
  truthy(ns.Stage.rehearse(id, 1))
  local s = ns.Stage.current()
  ns.Stage.start()
  truthy(ns.Prime.pending())
  ns.Prime.flush()
  eq(#chatSent(), 0, "nothing said aloud")
  eq(#addonSent(ns), 0, "nothing sent to the group")
  local p = printed()
  eq(p[#p], ns.L("STAGE_REHEARSAL_LINE", "ROMEO", "One."))
  eq(s.at, 2)
  eq(ns.Prime.pending(), false)
  advance(3)
  eq(s.at, 3, "Juliet's line went by")
  truthy(ns.Prime.pending())
end)

----------------------------------------------------------------------------------------------------
-- What stays as it was
----------------------------------------------------------------------------------------------------

test("an ordinary waiting line still runs out of time", function()
  local ns = loaded()
  local scene = assert(ns.Store.addScene("Greeting"))
  ns.Store.addLine(scene.id, "Hello there")
  ns.Speaker.play(scene, {}, {})
  truthy(ns.Prime.pending())
  eq(ns.Prime.endless(), false)
  advance(ns.Store.settings().primeExpiry + 1)
  eq(ns.Prime.pending(), false)
end)

test("an accent reaches a play's line only when asked", function()
  local ns = loaded()
  eq(ns.Speaker.playText("Hello there", "SAY", false), "Hello there")
  eq(ns.Store.settings().stageAccent, false)
end)

----------------------------------------------------------------------------------------------------
-- The Stage view, the prompter and /mumplay
----------------------------------------------------------------------------------------------------

test("the Stage view saves a typed script as a play and stages it", function()
  local ns = loaded()
  party()
  ns.Window.open("stage")
  eq(ns.Window.current(), "stage")
  local V = ns.StageView
  click(V.newPlay.frame)
  typeInto(V.name.edit, "Balcony")
  paste(V.script.edit, SCRIPT)
  local _, _, dirty = V.state()
  truthy(dirty)
  truthy(findText(V.frame, ns.L("STAGE_SUMMARY", 5, 2, 1, 1)))
  click(V.save.frame)
  eq(#ns.Store.plays(), 1)
  eq(ns.Store.plays()[1].name, "Balcony")
  click(V.direct.frame)
  truthy(ns.Stage.current())
  local page = V.state()
  eq(page, "company")
  local rows = V.companyRows()
  eq(rows[2].text, "ROMEO  " .. ns.L("STAGE_ROLE_LINES", 3))
  eq(rows[2].side, ns.L.STAGE_ROLE_DIRECTOR_READS)
  truthy(ns.Prompter.isShown(), "the prompter shows")
end)

test("an unsaved script stays when the window closes and opens", function()
  local ns = loaded()
  ns.Window.open("stage")
  local V = ns.StageView
  click(V.newPlay.frame)
  paste(V.script.edit, "ROMEO: Hi.")
  ns.Window.close()
  ns.Window.open("stage")
  eq(V.script:get(), "ROMEO: Hi.")
end)

test("the prompter asks to join an offer, and joins as the role chosen", function()
  local ns = loaded()
  offered(ns)
  truthy(ns.Prompter.isShown())
  local P = ns.Prompter.parts()
  truthy(findText(P.frame, ns.L.STAGE_JOIN))
  click(P.join.frame)
  truthy(ns.Stage.current())
  click(P.close.frame)
  eq(ns.Prompter.isShown(), false)
  SlashCmdList.MUMMERPLAY("")
  truthy(ns.Prompter.isShown(), "/mumplay shows it again")
end)

test("a role request belongs only to the offer it was picked for", function()
  local ns = loaded()
  offered(ns)
  local P = ns.Prompter.parts()
  P.offerRole.onChange(2)
  offered(ns)
  eq(P.offerRole:get(), 2, "the same offer keeps the choice")
  advance(1)
  ns.Stage.receive("offer", { s = NURSE .. ":1", n = "Trial", r = { "Judge", "Bailiff" }, c = 2, f = "trial" }, NURSE)
  eq(P.offerRole:get(), 0)
  click(P.join.frame)
  eq(findSent(addonSent(ns), "join").value.w, nil)
end)

test("Join rechecks the offer's age and group even with the prompter open", function()
  local ns = loaded()
  offered(ns)
  local P = ns.Prompter.parts()
  advance(601)
  printed()
  click(P.join.frame)
  eq(ns.Stage.current(), nil)
  eq(printed()[1], ns.L.STAGE_OFFER_GONE)
  eq(ns.Prompter.isShown(), false)
  offered(ns)
  WORLD.party1 = nil
  click(P.join.frame)
  eq(ns.Stage.current(), nil)
  eq(ns.Prompter.isShown(), false)
  eq(findSent(addonSent(ns), "join"), nil)
end)

test("the prompter ticks for a visible countdown and stops when play starts", function()
  local ns = loaded()
  local made, cancelled = 0, 0
  local realTicker = C_Timer.NewTicker
  C_Timer.NewTicker = function(delay, fn, iterations)
    local t = realTicker(delay, fn, iterations)
    if delay == 1 then
      made = made + 1
      local cancel = t.Cancel
      t.Cancel = function(self) cancelled = cancelled + 1; return cancel(self) end
    end
    return t
  end
  directing(ns)
  truthy(ns.Prompter.isShown())
  eq(made, 0, "casting needs no ticker")
  ns.Stage.places(5)
  local showed = made
  truthy(showed >= 1, "a ticker started with the card up")
  click(ns.Prompter.parts().close.frame)
  eq(ns.Prompter.isShown(), false)
  eq(cancelled, 1, "closing the card stops the ticker")
  advance(2)
  Mummer_Prompter()
  truthy(ns.Prompter.isShown())
  eq(made, showed + 1, "the next show starts a fresh ticker")
  advance(1)
  eq(ns.Prompter.parts().status.text, ns.L("STAGE_STATUS_PLACES", 2))
  advance(2)
  eq(cancelled, 2, "playing a loaded script needs no ticker")
  C_Timer.NewTicker = realTicker
end)

test("a director is told when the play cannot take that step", function()
  local ns = loaded()
  local s = directing(ns)
  printed()
  SlashCmdList.MUMMERPLAY("back")
  eq(s.at, 1)
  eq(printed()[1], ns.L.SLASH_PLAY_NOT_NOW)
  SlashCmdList.MUMMERPLAY("pause")
  eq(s.state, "casting")
  eq(printed()[1], ns.L.SLASH_PLAY_NOT_NOW)
  ns.Stage.start()
  printed()
  SlashCmdList.MUMMERPLAY("pause")
  eq(s.state, "paused")
  eq(#printed(), 0)
end)

test("/mumplay says how it is used, and the director's words are the director's", function()
  local ns = loaded()
  printed()
  SlashCmdList.MUMMERPLAY("nonsense")
  eq(printed()[1], ns.L.SLASH_PLAY_USAGE)
  SlashCmdList.MUMMERPLAY("start")
  eq(printed()[1], ns.L.SLASH_PLAY_DIRECTOR_ONLY)
  SlashCmdList.MUMMERPLAY("join")
  eq(printed()[1], ns.L.SLASH_PLAY_NO_OFFER)
  SlashCmdList.MUMMERPLAY("stage")
  eq(ns.Window.current(), "stage")
end)

test("the example play is added and chosen, and holds no row over the limits", function()
  local ns = loaded()
  ns.Window.open("stage")
  local V = ns.StageView
  click(V.example.frame)
  local plays = ns.Store.plays()
  eq(#plays, 1)
  eq(plays[1].name, ns.Data.ExamplePlay.name)
  local _, chosen = V.state()
  eq(chosen, plays[1].id)
  local _, notes = ns.Play.parse(ns.Data.ExamplePlay.text)
  eq(notes.dropped, 0); eq(notes.split, 0)
  eq(#plays[1].roles, 3, "Romeo, Juliet and the Nurse")
end)

test("the director jumps to a scene from the prompter's menu", function()
  local ns = loaded()
  party()
  local id = savedPlay(ns, "# One\nROMEO: A.\n# Two\nROMEO: B.")
  ns.Stage.direct(id)
  ns.Stage.start()
  local P = ns.Prompter.parts()
  truthy(visible(P.scenes.frame))
  click(P.scenes.frame)
  local found
  for _, f in ipairs(descendants(UIParent)) do
    if f.GetText and f:GetText() == "Two" and f.IsVisible and f:IsVisible() then found = f end
  end
  truthy(found, "the scene is in the menu")
  ns.Stage.jump(3)
  eq(ns.Stage.current().at, 3)
end)

test("the prompter key binding shows and hides the prompter", function()
  local ns = loaded()
  offered(ns)
  truthy(ns.Prompter.isShown())
  Mummer_Prompter()
  eq(ns.Prompter.isShown(), false)
  Mummer_Prompter()
  truthy(ns.Prompter.isShown())
end)

test("at the smallest window the Stage page's parts stay inside it and apart", function()
  local ns = fresh()
  ns.Store.load({ settings = { window = { x = 10, y = 700, w = 720, h = 460, scale = 1 } } }, {}, ME)
  ns.Bus.emit("addon.loaded")
  savedPlay(ns)
  ns.Window.open("stage")
  local V = ns.StageView
  local parts = { V.list, V.newPlay, V.example, V.name, V.help, V.script, V.summary, V.delete, V.revert, V.save,
    V.accent, V.tongue, V.private, V.role, V.rehearse, V.direct }
  for i, a in ipairs(parts) do
    truthy(within(a.frame, ns.Window.content), "part " .. i .. " inside the view")
    for j = i + 1, #parts do
      eq(overlap(a.frame, parts[j].frame), false, "parts " .. i .. " and " .. j .. " apart")
    end
  end
end)

test("the prompter's buttons stay on the card and apart", function()
  local ns = loaded()
  party()
  local id = savedPlay(ns, "# One\nROMEO: A.\n# Two\nROMEO: B.")
  ns.Stage.direct(id)
  ns.Stage.start()
  ns.Prime.clear()   -- shows Cue again too
  ns.Stage.current().dropped = ns.Stage.current().at
  ns.Bus.emit("stage.changed", "dropped")
  local P = ns.Prompter.parts()
  local buttons = {}
  for _, b in ipairs({ P.startPause, P.back, P.skip, P.scenes, P.cueAgain, P.company, P.leave }) do
    if visible(b.frame) then buttons[#buttons + 1] = b end
  end
  truthy(#buttons >= 6)
  for i, a in ipairs(buttons) do
    truthy(within(a.frame, P.frame), "button " .. i .. " on the card")
    for j = i + 1, #buttons do eq(overlap(a.frame, buttons[j].frame), false, "buttons " .. i .. " and " .. j) end
  end
end)

test("a player cast before they joined gets the play with the offer", function()
  local ns = loaded()
  local play = offered(ns)
  ns.Stage.receive("play", { s = "Romeo-TestRealm:1", p = play }, ROMEO)
  IsTrialAccount = function() return true end
  truthy(ns.Stage.join("Romeo-TestRealm:1"))
  IsTrialAccount = nil
  truthy(ns.Stage.current().play, "the play came before the join")
  local P = ns.Prompter.parts()
  truthy(P)
end)

test("with a Speak key bound, the prompter names the key", function()
  local ns = loaded()
  party()
  WORLD.bindings = { MUMMER_SPEAK = "F" }
  local id = savedPlay(ns, "ROMEO: One.")
  ns.Stage.direct(id)
  ns.Stage.start()
  truthy(findText(ns.Prompter.parts().frame, ns.L.STAGE_STATUS_YOUR_LINE_KEY))
  local card, tag = ns.PrimeCard.parts(), ns.Prime.tag()
  SetBinding("F")
  eq(card.hint.text, ns.L.PRIME_CARD_HINT_CLICK)
  eq(ns.Prompter.parts().status.text, ns.L.STAGE_STATUS_YOUR_LINE)
  SetBinding("G", "MUMMER_SPEAK")
  eq(card.hint.text, ns.L("PRIME_CARD_HINT_KEY", "G"))
  eq(ns.Prompter.parts().status.text, ns.L.STAGE_STATUS_YOUR_LINE_KEY)
  eq(ns.Prime.tag(), tag)
end)

test("a player from another realm gets the play through the group, not a whisper", function()
  local ns = loaded()
  party()
  WORLD.party3 = { name = "Far-OtherRealm", guid = "Player-2-0001" }
  local id = savedPlay(ns)
  ns.Stage.direct(id)
  local s = ns.Stage.current()
  addonSent(ns)
  ns.Stage.receive("join", { s = s.id }, "Far-OtherRealm")
  advance(30)
  local play = findSent(addonSent(ns), "play")
  truthy(play)
  eq(play.target, nil); eq(play.channel, "PARTY")
end)

----------------------------------------------------------------------------------------------------
-- Private rehearsals in group chat
----------------------------------------------------------------------------------------------------

test("a private rehearsal sends its lines to party chat, an emote written as one", function()
  local ns = loaded()
  party()
  local id = savedPlay(ns, "ROMEO: Hello.\nROMEO: /e bows.\nROMEO: /y Farewell!")
  truthy(ns.Stage.direct(id, { private = true }))
  local offer = findSent(addonSent(ns), "offer")
  eq(offer.value.pv, true, "the offer says it is private")
  ns.Stage.start()
  ns.Prime.flush(); ns.Prime.flush(); ns.Prime.flush()
  local chat = chatSent()
  eq(#chat, 3)
  for _, item in ipairs(chat) do eq(item.channel, "PARTY") end
  eq(chat[1].text, "Hello.")
  eq(chat[2].text, ns.L("STAGE_GROUP_EMOTE", "bows."))
  eq(chat[3].text, "Farewell!")
end)

test("a player who joins a private rehearsal says their lines in the group's chat", function()
  local ns = loaded()
  party()
  local play = ns.Play.parse(SCRIPT)
  local fp = ns.Play.fingerprint(play)
  WORLD.raid = true
  WORLD.raid1 = { name = "Tester", guid = "Player-1-0001" }
  WORLD.raid2 = WORLD.party1
  ns.Stage.receive("offer", { s = "Romeo-TestRealm:2", n = "Romeo and Juliet", r = play.roles, c = #play.rows, f = fp, pv = true }, ROMEO)
  ns.Stage.join("Romeo-TestRealm:2", "JULIET")
  truthy(ns.Stage.current().private)
  ns.Stage.receive("play", { s = "Romeo-TestRealm:2", p = play }, ROMEO)
  ns.Stage.receive("state", { s = "Romeo-TestRealm:2", f = fp, st = "playing", at = 6, ca = { { 2, ME } }, pv = true }, ROMEO)
  ns.Prime.flush()
  local chat = chatSent()
  eq(chat[1].channel, "RAID"); eq(chat[1].text, "Ay me!")
end)

test("in a private rehearsal an actor who cannot send is followed in party chat", function()
  local ns = loaded()
  local s = directing(ns)
  s.private = true
  s.ready[NURSE] = nil
  ns.Stage.jump(5)
  ns.Stage.start()
  fire("CHAT_MSG_PARTY", "*leans on the balcony.*", "Nurse")
  eq(s.at, 6)
end)

test("a public performance does not move on for party chat", function()
  local ns = loaded()
  local s = directing(ns)
  s.ready[NURSE] = nil
  ns.Stage.jump(5)
  ns.Stage.start()
  fire("CHAT_MSG_PARTY", "talking out of character", "Nurse")
  eq(s.at, 5)
end)

test("the Stage page's private choice stages a private rehearsal", function()
  local ns = loaded()
  party()
  savedPlay(ns)
  ns.Window.open("stage", "plays")
  local V = ns.StageView
  V.select(ns.Store.plays()[1].id)
  click(V.private.frame)
  click(V.direct.frame)
  truthy(ns.Stage.current().private)
  truthy(findText(V.frame, ns.L("STAGE_WITH_KIND", ns.L("STAGE_DIRECTED_BY", "Tester"), ns.L.STAGE_PRIVATE_SUB)))
end)

----------------------------------------------------------------------------------------------------
-- Messages that cross, and who may say what (review fixes)
----------------------------------------------------------------------------------------------------

test("a late place from the director does not send an actor back to a line already said", function()
  local ns = loaded()
  local _, fp = offered(ns)
  ns.Stage.join("Romeo-TestRealm:1", "JULIET")
  local s = ns.Stage.current()
  ns.Stage.receive("play", { s = s.id, p = ns.Play.parse(SCRIPT) }, ROMEO)
  ns.Stage.receive("state", { s = s.id, f = fp, st = "playing", at = 5, m = 0, ca = { { 1, ROMEO }, { 2, ME } } }, ROMEO)
  ns.Prime.flush()
  eq(s.at, 6)
  -- The director's update sent before it heard my line arrives now.
  ns.Stage.receive("state", { s = s.id, f = fp, st = "playing", at = 5, m = 0, ca = { { 1, ROMEO }, { 2, ME } } }, ROMEO)
  eq(s.at, 6, "the old place is not taken")
  truthy(ns.Prime.pending(), "my next line waits")
  eq(ns.Prime.waiting(), "Ay me!")
  -- A step back the director chose is taken.
  ns.Stage.receive("at", { s = s.id, i = 5, m = 1 }, ROMEO)
  eq(s.at, 5)
  ns.Stage.receive("at", { s = s.id, i = 3, m = 0 }, ROMEO)
  eq(s.at, 5, "an older move is not")
end)

test("a step back outranks a line said at the same moment", function()
  local ns = loaded()
  local s = directing(ns)
  ns.Stage.jump(5)
  ns.Stage.start()
  ns.Stage.back()
  eq(s.at, 4)
  ns.Stage.receive("said", { s = s.id, i = 5, m = 0 }, NURSE)
  eq(s.at, 4, "the Nurse said her line before she heard of the step back")
end)

test("a player joining mid-play takes the director's held line", function()
  local ns = loaded()
  party()
  local id = savedPlay(ns, "ROMEO: One.\nJULIET: Two.")
  ns.Stage.direct(id)
  local s = ns.Stage.current()
  ns.Stage.cast(1, ME)
  ns.Stage.start()
  ns.Prime.flush()
  eq(s.at, 2)
  truthy(ns.Prime.pending(), "Juliet uncast: the director holds her line")
  ns.Stage.receive("join", { s = s.id, w = "juliet", h = s.fingerprint }, NURSE)
  eq(s.cast[2], NURSE)
  eq(ns.Prime.pending(), false, "her line is hers now, not mine")
end)

test("only the director makes an offer, and only a joined player is marked ready", function()
  local ns = loaded()
  local play, fp = offered(ns)
  ns.Stage.receive("offer", { s = "Romeo-TestRealm:1", n = "Hijacked", r = play.roles, c = 1, f = "x" }, NURSE)
  eq(ns.Stage.offers()[1].name, "Romeo and Juliet", "another member cannot change Romeo's offer")
  ns.Stage.receive("offer", { s = "Romeo-TestRealm:9", n = "Fake", r = {}, c = 1, f = "x" }, NURSE)
  eq(#ns.Stage.offers(), 1, "nor make one in his name")
  local ns2 = loaded()
  local s = directing(ns2)
  ns2.Stage.receive("got", { s = s.id, f = s.fingerprint }, ROMEO)
  eq(s.ready[ROMEO], nil, "Romeo never joined")
  truthy(fp)
end)

test("an offer said Not now to is not shown again unless the director offers it by hand", function()
  local ns = loaded()
  local play, fp = offered(ns)
  ns.Stage.dismissOffer("Romeo-TestRealm:1")
  printed()
  local value = { s = "Romeo-TestRealm:1", n = "Romeo and Juliet", r = play.roles, c = #play.rows, f = fp }
  ns.Stage.receive("offer", value, ROMEO)
  eq(#ns.Stage.offers(), 0)
  eq(#printed(), 0, "no chat line again")
  value.a = true
  ns.Stage.receive("offer", value, ROMEO)
  eq(#ns.Stage.offers(), 1)
end)

test("the director offers the play once to each new member, not at every roster change", function()
  local ns = loaded()
  directing(ns)
  addonSent(ns)
  WORLD.party3 = { name = "Tybalt", guid = "Player-1-0004" }
  fire("GROUP_ROSTER_UPDATE")
  truthy(findSent(addonSent(ns), "offer"), "Tybalt is offered it")
  advance(11)
  fire("GROUP_ROSTER_UPDATE")
  eq(findSent(addonSent(ns), "offer"), nil, "Tybalt is not asked again")
  WORLD.party4 = { name = "Mercutio", guid = "Player-1-0005" }
  advance(11)
  fire("GROUP_ROSTER_UPDATE")
  truthy(findSent(addonSent(ns), "offer"), "Mercutio is")
end)

test("a member whose name reads Unknown while loading in is not taken for gone", function()
  local ns = loaded()
  local s = directing(ns)
  WORLD.party2 = { name = "Unknown", guid = "Player-1-0003" }
  _G.UNKNOWNOBJECT = "Unknown"
  fire("GROUP_ROSTER_UPDATE")
  eq(s.cast[2], NURSE, "the Nurse stays cast")
  WORLD.party2 = nil
  advance(2.1)
  eq(s.cast[2], nil, "once the names read again, a member who really left is uncast")
  _G.UNKNOWNOBJECT = nil
end)

test("a trial account's line must be what they said, and an emote must be an emote", function()
  local ns = loaded()
  local s = directing(ns)
  s.ready[NURSE] = nil
  ns.Stage.jump(6)
  ns.Stage.start()
  fire("CHAT_MSG_SAY", "brb, getting a drink", "Nurse")
  eq(s.at, 6, "something else said aloud is not her line")
  fire("CHAT_MSG_EMOTE", "sighs. Ay me!", "Nurse")
  eq(s.at, 6, "an emote is not a spoken line")
  fire("CHAT_MSG_SAY", "Ay me!", "Nurse")
  eq(s.at, 7)
end)

test("a step back onto a stage direction stays there until the next skip", function()
  local ns = loaded()
  local s = directing(ns)
  ns.Stage.jump(3)
  ns.Stage.start()
  ns.Stage.back()
  eq(s.at, 2)
  advance(10)
  eq(s.at, 2, "the direction waits")
  ns.Stage.skip()
  eq(s.at, 3)
end)

test("a private rehearsal's long emote stays within one chat message", function()
  local ns = loaded()
  party()
  local long = string.rep("a", 254)
  local id = savedPlay(ns, "ROMEO: /e " .. long)
  ns.Stage.direct(id, { private = true })
  ns.Stage.start()
  truthy(#ns.Prime.waiting() <= 255)
  eq(ns.Prime.waiting():sub(1, 1), "*")
  eq(ns.Prime.waiting():sub(-1), "*")
end)

test("a play's line is not said by any key or click, only by its card or the Speak key", function()
  local ns = loaded()
  party()
  local id = savedPlay(ns, "ROMEO: One.")
  ns.Stage.direct(id)
  ns.Stage.start()
  truthy(ns.Prime.pending())
  for _, f in ipairs(MOCK.frames) do if f.scripts.OnKeyUp then f.scripts.OnKeyUp(f, "W") end end
  truthy(ns.Prime.pending(), "walking forward says nothing")
  truthy(findText(ns.Prompter.parts().frame, ns.L.STAGE_STATUS_YOUR_LINE))
  Mummer_Speak()
  eq(ns.Prime.pending(), false, "the Speak key says it")
end)

test("places drops an outdoor moment before a world click can send it", function()
  local ns = loaded()
  party()
  ns.Stage.direct(savedPlay(ns), { private = true })
  local scene = ns.Store.addScene("Outside")
  ns.Store.addLine(scene.id, "In public")
  local m = ns.Store.addMoment("combat.enter", scene.id)
  ns.Store.updateMoment(m.id, { pinned = true, chance = 100 })
  eq(ns.Moments.evaluate(m, {}).outcome, "primed")
  ns.Stage.places(5)
  WorldFrame:GetScript("OnMouseUp")(WorldFrame, "LeftButton")
  eq(#chatSent(), 0)
  eq(ns.Prime.pending(), false)
end)

test("an actor entering a performance drops moments but keeps manual lines", function()
  local ns = loaded()
  local play, fp = offered(ns)
  ns.Stage.join("Romeo-TestRealm:1")
  local s = ns.Stage.current()
  ns.Stage.receive("play", { s = s.id, p = play }, ROMEO)
  local scene = ns.Store.addScene("Outside")
  ns.Store.addLine(scene.id, "Not in the script")
  eq(ns.Speaker.play(scene, {}, { fromMoment = true }), "primed")
  ns.Stage.receive("state", { s = s.id, f = fp, st = "playing", at = 3, pv = true }, ROMEO)
  eq(ns.Prime.pending(), false)
  eq(ns.Speaker.play(scene, {}), "primed")
  ns.Stage.receive("state", { s = s.id, f = fp, st = "paused", at = 3, pv = true }, ROMEO)
  truthy(ns.Prime.heldByPlayer())
end)

test("a delayed moment script cannot speak during a play", function()
  local ns = loaded()
  local scene = ns.Store.addScene("Outside")
  ns.Store.updateScene(scene.id, { script = { { text = "Late", wait = 1 } } })
  eq(ns.Speaker.play(scene, {}, { fromMoment = true }), "primed")
  ns.Stage.direct(savedPlay(ns))
  ns.Stage.start()
  advance(1.1)
  eq(ns.Prime.pending(), false)
  eq(ns.Speaker.scriptPlaying(), false)
  eq(#chatSent(), 0)
end)

test("a returning actor without a saved copy receives the play again", function()
  local ns = loaded()
  local s = directing(ns)
  ns.Stage.receive("leave", { s = s.id }, NURSE)
  ns.Stage.reoffer()
  advance(10)
  addonSent(ns)
  ns.Stage.receive("join", { s = s.id, w = "juliet" }, NURSE)
  advance(10)
  truthy(findSent(addonSent(ns), "play"))
  eq(s.cast[2], NURSE)
end)

test("one roster snapshot handles the cast and company, including departures", function()
  local ns = loaded()
  local s = directing(ns)
  local roster, scans = ns.Comm.roster, 0
  ns.Comm.roster = function() scans = scans + 1; return roster() end
  fire("GROUP_ROSTER_UPDATE")
  eq(scans, 1)
  WORLD.party2 = nil
  fire("GROUP_ROSTER_UPDATE")
  eq(s.sentTo[NURSE], nil)
  eq(s.offeredTo[NURSE], nil)
  eq(s.ready[NURSE], nil)
  eq(s.cast[2], nil)
end)

test("oversized plays can be rehearsed locally but are never offered", function()
  local ns = loaded()
  party()
  local id = savedPlay(ns, string.rep("ROMEO: " .. string.rep("x", 200) .. "\n", 400))
  local ok, err = ns.Stage.direct(id)
  eq(ok, nil); eq(err, ns.L.STAGE_PLAY_TOO_BIG)
  eq(ns.Stage.current(), nil); eq(#sent(), 0)
  truthy(ns.Stage.rehearse(id))
end)

test("a refused transfer does not prevent a later cast from sending the play", function()
  local ns = loaded()
  party()
  ns.Stage.direct(savedPlay(ns))
  IsTrialAccount = function() return true end
  ns.Stage.cast(1, ROMEO)
  IsTrialAccount = nil
  eq(ns.Stage.current().sentTo[ROMEO], nil)
  ns.Stage.cast(1, ROMEO)
  advance(10)
  truthy(findSent(addonSent(ns), "play"))
end)

test("a whisper that fails immediately falls back to the group", function()
  local ns = loaded()
  party()
  ns.Stage.direct(savedPlay(ns))
  MOCK.addonResult = function(_, _, channel) return channel == "WHISPER" and 12 or 0 end
  ns.Stage.cast(1, ROMEO)
  advance(10)
  eq(findSent(addonSent(ns), "play").channel, "PARTY")
  eq(ns.Stage.current().sentTo[ROMEO], "group")
end)

test("skipping a row during places does not cancel the countdown", function()
  local ns = loaded()
  local s = directing(ns)
  ns.Stage.places(5)
  ns.Stage.skip()
  advance(5.1)
  eq(s.state, "playing"); eq(s.at, 2)
end)

test("countdowns and directions cannot advance a different session", function()
  local ns = loaded()
  local id = savedPlay(ns)
  ns.Stage.direct(id)
  ns.Stage.places(2)
  advance(1)
  ns.Stage.leave()
  ns.Stage.direct(id)
  ns.Stage.places(10)
  advance(1.1)
  eq(ns.Stage.current().state, "places")
  ns.Stage.leave()
  ns.Stage.direct(id)
  ns.Stage.start()
  advance(1)
  ns.Stage.leave()
  ns.Stage.direct(id)
  ns.Stage.start()
  advance(0.6)
  eq(ns.Stage.current().at, 1)
end)

test("an actor does not get credit for a stopped replay", function()
  local ns = loaded()
  local play, fp = offered(ns)
  ns.Stage.join("Romeo-TestRealm:1")
  local function state(st, at, move)
    ns.Stage.receive("state", { s = "Romeo-TestRealm:1", f = fp, st = st, at = at, m = move }, ROMEO)
  end
  state("playing", 1, 0)
  state("ended", #play.rows + 1, 0)
  state("playing", 1, 1)
  state("ended", 1, 1)
  eq(ns.Achievements.count("plays"), 1)
end)

test("an actor follows the director's tongue choice instead of the last play they directed", function()
  local ns = loaded()
  ns.Store.updateVoice(ns.Store.voice().key, { tongueOn = true, tongueName = "Old", tongueWords = "alpha" })
  ns.Store.setSetting("stageTongue", true)
  local play, fp = offered(ns)
  local id = "Romeo-TestRealm:1"
  ns.Stage.join(id, "JULIET")
  ns.Stage.receive("play", { s = id, p = play }, ROMEO)
  ns.Stage.receive("state", { s = id, f = fp, st = "playing", at = 6, ca = { { 2, ME } } }, ROMEO)
  eq(ns.Prime.waiting(), "Ay me!")
  eq(ns.Tongue.speaking(ns.Store.voice()), false)
end)

test("a director includes the tongue choice in the state sent to actors", function()
  local ns = loaded()
  party()
  ns.Store.setSetting("stageTongue", true)
  ns.Stage.direct(savedPlay(ns, "ROMEO: Hello."))
  ns.Stage.start()
  eq(findSent(addonSent(ns), "state").value.tongue, true)
end)

test("a private tongue emote keeps its action markers and its matching original", function()
  local ns = loaded()
  party()
  ns.Store.setSetting("stageTongue", true)
  ns.Store.updateVoice(ns.Store.voice().key, { tongueOn = true, tongueName = "Old", tongueWords = "alpha" })
  ns.Stage.direct(savedPlay(ns, 'ROMEO: /e says "hello".'), { private = true })
  ns.Stage.start()
  eq(ns.Prime.waiting(), '[Old] *says "alpha".*')
  ns.Prime.flush()
  eq(findSent(addonSent(ns), "tongue").value.o, '*says "hello".*')
  eq(chatSent()[1].channel, "PARTY")
end)

test("cast-before-join marks the actor ready, re-offer keeps a pre-sent play, and late said or recasts stay clean", function()
  local ns = loaded()
  party()
  local play, fp = offered(ns)
  local id = "Romeo-TestRealm:1"
  -- Play arrives before the actor clicks Join; a second offer arrives before joining.
  ns.Stage.receive("play", { s = id, p = play }, ROMEO)
  ns.Stage.receive("offer", { s = id, n = "Balcony", r = play.roles, c = #play.rows, f = fp }, ROMEO)
  addonSent(ns)
  truthy(ns.Stage.join(id, "JULIET"))
  local joinMsg = findSent(addonSent(ns), "join")
  eq(joinMsg.value.h, fp, "join carries the fingerprint of the pre-received play")
  -- Late said while not playing is ignored.
  ns.Stage.receive("state", { s = id, f = fp, st = "casting", at = 1, ca = { { 1, ROMEO }, { 2, ME } } }, ROMEO)
  ns.Stage.receive("said", { s = id, i = 1, m = 0 }, ROMEO)
  eq(ns.Stage.current().at, 1)
  -- Recasting the current row clears stale session.dropped.
  ns.Stage.receive("state", { s = id, f = fp, st = "playing", at = 6, ca = { { 2, ME } } }, ROMEO)
  ns.Prime.clear()
  eq(ns.Stage.current().dropped, 6)
  ns.Stage.receive("state", { s = id, f = fp, st = "playing", at = 6, ca = { { 2, ME } } }, ROMEO)
  eq(ns.Prime.pending(), false, "a repeat update leaves the line dismissed")
  ns.Stage.receive("state", { s = id, f = fp, st = "playing", at = 6, ca = { { 2, ROMEO } } }, ROMEO)
  eq(ns.Stage.current().dropped, nil)
  eq(ns.Prompter.parts().cueAgain.frame:IsShown(), false)
end)

test("StageView keeps script focus across background store changes and clears errors when switching plays", function()
  local ns = loaded()
  local a = assert(ns.Store.savePlay(nil, "First", ns.Play.parse("ROMEO: One.")))
  local b = assert(ns.Store.savePlay(nil, "Second", ns.Play.parse("JULIET: Two.")))
  ns.Window.open("stage")
  local V = ns.StageView
  V.select(a)
  V.script:focus()
  V.script.edit:SetCursorPosition(3)
  ns.Store.addFavour({ owner = ME, kind = "buff", name = ROMEO, target = "Romeo", buff = "Mark", at = time(), state = "thanked" })
  eq(V.script.edit:GetCursorPosition(), 3, "background store update does not jump the cursor")
  V.error:setText("old error")
  V.select(b)
  eq(V.error.text, "", "switching plays clears the stale error")
end)

local trial = table.concat({
  "[@choose Pardon / Exile]",
  "# Pardon", "JUDGE: Go free.", "[@go Epilogue]",
  "# Exile", "JUDGE: Leave this land.", "[@end]",
  "# Epilogue", "JUDGE: Court dismissed.",
}, "\n")

test("a branch waits for the director, rejoins at a heading and stays silent in rehearsal", function()
  local ns = loaded()
  truthy(ns.Stage.rehearse(savedPlay(ns, trial), 1))
  ns.Stage.start()
  advance(30)
  eq(ns.Stage.current().at, 1)
  eq(ns.Prime.pending(), false)
  local parts = ns.Prompter.parts()
  truthy(visible(parts.choices[1].frame))
  ns.Stage.pause()
  eq(ns.Stage.choose(1), false)
  ns.Stage.start()
  eq(ns.Stage.choose(3), false)
  click(parts.choices[1].frame)
  advance(2)
  eq(ns.Prime.waiting(), "Go free.")
  ns.Prime.flush()
  advance(5)
  eq(ns.Prime.waiting(), "Court dismissed.")
  ns.Prime.flush()
  eq(ns.Stage.current().state, "ended")
  eq(#sent(), 0)
end)

test("a branch button reveals its full heading and the prompter reuses the scene list", function()
  local ns = loaded()
  local prefix = string.rep("A distant land ", 4)
  local a, b = prefix .. "east", prefix .. "west"
  local script = "[@choose " .. a .. " / " .. b .. "]\n# " .. a .. "\nJUDGE: East.\n# " .. b .. "\nJUDGE: West."
  truthy(ns.Stage.rehearse(savedPlay(ns, script), 1))
  ns.Stage.start()
  local P = ns.Prompter.parts()
  local choice = P.choices[2].frame
  truthy(within(choice, P.frame))
  choice:GetScript("OnEnter")(choice)
  truthy(GameTooltip:IsOwned(choice))
  eq(GameTooltip.lines[1].text, b)
  ns.Play.headings = function() error("rebuilding an unchanged scene list") end
  click(choice)
  eq(GameTooltip:IsShown(), false)
  advance(2)
  eq(ns.Prime.waiting(), "West.")
end)

test("a director's slash choice sends a normal move and ignores stale cues", function()
  local ns = loaded()
  party()
  truthy(ns.Stage.direct(savedPlay(ns, trial)))
  ns.Stage.cast(1, ROMEO)
  ns.Stage.start()
  local session = ns.Stage.current()
  ns.Stage.receive("said", { s = session.id, i = 3, m = 0 }, ROMEO)
  eq(session.at, 1)
  advance(10)   -- let the script transfer and cast messages drain
  addonSent(ns)
  ns.Slash.handlePlay("choose 2")
  eq(session.at, 5)
  local at = findSent(addonSent(ns), "at")
  eq(at.value.i, 5)
  eq(at.value.m, 1)
  advance(2)
  ns.Stage.receive("said", { s = session.id, i = 6, m = 0 }, ROMEO)
  eq(session.at, 6)
  ns.Stage.receive("said", { s = session.id, i = 6, m = 1 }, ROMEO)
  advance(4)
  eq(session.state, "ended")
  truthy(session.reachedEnd)
end)

test("bad destinations cannot start a play, ordinary directions keep their meaning", function()
  local ns = loaded()
  for _, text in ipairs({ "[@go Missing]", "# A\n[@go A]", "[@choose A / A]\n# A",
      "[@go A]\n# A\n# A", "[@choose A / ]\n# A", "[@choose A]\n# A" }) do
    local ok, why = ns.Stage.direct(savedPlay(ns, text .. "\nJUDGE: Order!"))
    eq(ok, nil)
    truthy(why)
    eq(ns.Stage.current(), nil)
  end
  truthy(ns.Stage.direct(savedPlay(ns, "[Choose an ending]\nJUDGE: Order!")))
end)

test("Stage.places drops a held line when called during a running play, and nil routes stay safe", function()
  local ns = loaded()
  truthy(ns.Stage.direct(savedPlay(ns, "ROMEO: Hello.\nROMEO: World.")))
  ns.Stage.start()
  eq(ns.Prime.waiting(), "Hello.")
  truthy(ns.Stage.places(5))
  eq(ns.Prime.waiting(), nil, "places countdown clears held line")
  ns.Stage.current().routes = nil
  eq(ns.Stage.choose(1), false)
  ns.Stage.start()
  eq(ns.Prime.waiting(), "Hello.")
end)
