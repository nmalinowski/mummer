-- Outdoors with chat restricted, as in the game: a triggered Say, Yell or Emote line waits for a key press.
local function setup(opts)
  opts = opts or {}
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  local scene = ns.Store.addScene("Greeting")
  ns.Store.updateScene(scene.id, { channel = opts.channel or "SAY", emote = opts.emote, cooldown = opts.cooldown or 0 })
  for _, text in ipairs(opts.lines or { "Hello there" }) do ns.Store.addLine(scene.id, text) end
  return ns, ns.Store.scene(scene.id)
end

local function keyboardFrame()
  for _, f in ipairs(MOCK.frames) do if f.scripts.OnKeyUp then return f end end
end

test("while the game has chat closed to addons nothing is sent, no line is used and the log says why", function()
  local ns, scene = setup({ lines = { "one", "two" }, emote = "WAVE" })
  local next = ns.Rotation.peek(scene).text
  WORLD.chatLockdown = true
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "locked")
  eq(#sent(), 0)
  eq(ns.Speaker.cooldownLeft(scene), 0)
  eq(ns.Log.describe({ outcome = "locked", sceneId = scene.id }), ns.L("LOG_LOCKED", "Greeting"))
  WORLD.chatLockdown = false
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "said")
  eq(sent()[1].text, next, "the next line was not used up")
  -- A line held for a key press when chat closes is not sent, and says so.
  local results = {}
  eq(ns.Speaker.play(scene, {}, { onResult = function(r) results[#results + 1] = r end }), "primed")
  WORLD.chatLockdown = true
  ns.Prime.flush()
  eq(#sent(), 0); eq(results[1], "locked")
  -- A client without the call is never locked.
  MOCK.missingApis = { C_ChatInfo = true }
  local ns2, scene2 = setup()
  eq(ns2.Client.chatLocked(), false)
  eq(ns2.Speaker.play(scene2, {}, { hardware = true }), "said")
end)

test("a moment while chat is closed logs it in Activity, once per run", function()
  local ns, scene = setup()
  ns.random = function() return 1 end
  ns.Pacing.set("custom")
  local m = ns.Store.addMoment("combat.enter", scene.id)
  ns.Store.updateMoment(m.id, { chance = 100, cooldown = 0 })
  WORLD.chatLockdown = true
  fire("PLAYER_REGEN_DISABLED"); fire("PLAYER_REGEN_DISABLED")
  eq(#sent(), 0)
  local entry = ns.Log.entries()[1]
  eq(entry.outcome, "locked"); eq(entry.count, 2)
  eq(#ns.Log.entries(), 1)
end)

test("only oversized lines need the chat splitter", function()
  local ns, scene = setup({ emote = "WAVE" })
  local split, calls = ns.Split.chunks, 0
  ns.Split.chunks = function(...) calls = calls + 1; return split(...) end
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "said")
  eq(#sent(), 2)
  eq(ns.Speaker.sayPrepared(string.rep("x", 255), "SAY"), "said")
  eq(calls, 0)
  eq(ns.Speaker.sayPrepared(string.rep("x", 256), "SAY"), "said")
  eq(calls, 1)
  eq(#sent(), 3)
end)

test("AUTO picks instance, raid, party, then say", function()
  local ns, scene = setup({ channel = "AUTO" })
  eq(ns.Speaker.channelFor(scene), "SAY")
  WORLD.group = true
  eq(ns.Speaker.channelFor(scene), "PARTY")
  WORLD.raid = true
  eq(ns.Speaker.channelFor(scene), "RAID")
  WORLD.instanceGroup = true
  eq(ns.Speaker.channelFor(scene), "INSTANCE_CHAT")
  local _, inst = setup({ channel = "INSTANCE" })
  eq(ns.Speaker.channelFor(inst), "INSTANCE_CHAT")
  local _, yell = setup({ channel = "YELL" })
  eq(ns.Speaker.channelFor(yell), "YELL")
end)

test("a Party or Raid scene in a finder group with no party of my own goes to the instance channel", function()
  local ns, party = setup({ channel = "PARTY" })
  local _, raid = setup({ channel = "RAID" })
  WORLD.group, WORLD.instanceGroup = true, false
  eq(ns.Speaker.channelFor(party), "PARTY", "a party of my own")
  WORLD.group, WORLD.instanceGroup = false, true   -- the dungeon finder's group only
  eq(ns.Speaker.channelFor(party), "INSTANCE_CHAT")
  WORLD.raid = true
  eq(ns.Speaker.channelFor(raid), "INSTANCE_CHAT", "the raid finder")
  WORLD.group = true                             -- a party of my own too: its channel still
  eq(ns.Speaker.channelFor(party), "PARTY")
  WORLD.group, WORLD.instanceGroup, WORLD.raid = false, false, false
end)

test("outdoors a triggered say line waits for a key press, then goes out as /say with its emote token", function()
  local ns, scene = setup({ emote = "WAVE" })
  local outcome, text, emote, channel = ns.Speaker.play(scene, {})
  eq(outcome, "primed"); eq(text, "Hello there"); eq(emote, "WAVE"); eq(channel, "SAY")
  eq(#sent(), 0); truthy(ns.Prime.pending())
  ns.Prime.flush()
  local list = sent()
  eq(#list, 2)
  eq(list[1].kind, "chat"); eq(list[1].text, "Hello there"); eq(list[1].channel, "SAY")
  eq(list[2].kind, "emote"); eq(list[2].token, "WAVE")
end)

test("outdoors a triggered yell line waits and goes out as /yell", function()
  local ns, scene = setup({ channel = "YELL" })
  eq(ns.Speaker.play(scene, {}), "primed")
  eq(#sent(), 0)
  ns.Prime.flush()
  local list = sent()
  eq(#list, 1); eq(list[1].text, "Hello there"); eq(list[1].channel, "YELL")
end)

test("outdoors an AUTO scene that falls back to say waits and goes out as /say", function()
  local ns, scene = setup({ channel = "AUTO" })
  eq(ns.Speaker.play(scene, {}), "primed")
  ns.Prime.flush()
  local list = sent()
  eq(#list, 1); eq(list[1].text, "Hello there"); eq(list[1].channel, "SAY")
end)

test("outdoors an emote-channel line and its emote token wait, then go out as /e as they are", function()
  local ns, scene = setup({ channel = "EMOTE", emote = "BOW" })
  local outcome, _, _, channel = ns.Speaker.play(scene, {})
  eq(outcome, "primed"); eq(channel, "EMOTE")
  eq(#sent(), 0)
  ns.Prime.flush()
  local list = sent()
  eq(#list, 2); eq(list[1].text, "Hello there"); eq(list[1].channel, "EMOTE"); eq(list[2].token, "BOW")
end)

test("an emote line translates only the words in quotes, and sends the action plain", function()
  local ns, scene = setup({ channel = "EMOTE",
    lines = { 'Vuzaji touches two fingers to his brow. "You are my friend."' } })
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll" })
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "said")
  local list = sent()
  eq(list[1].text, 'Vuzaji touches two fingers to his brow. "Ya be me bruddah."')
  eq(list[1].channel, "EMOTE")
end)

test("outdoors a line that is only an emote token waits too, then does the emote alone", function()
  local ns, scene = setup({ lines = { "{spell}" }, emote = "WAVE" })
  eq(ns.Speaker.play(scene, {}), "primed")
  eq(#sent(), 0); truthy(ns.Prime.pending())
  ns.Prime.flush()
  local list = sent()
  eq(#list, 1); eq(list[1].kind, "emote"); eq(list[1].token, "WAVE")
end)

test("a long line is held and sent whole, with no words added around it", function()
  local ns, scene = setup({ lines = { string.rep("a", 255) } })
  eq(ns.Speaker.play(scene, {}), "primed")
  ns.Prime.flush()
  eq(sent()[1].text, string.rep("a", 255))
end)

test("there is no outdoor wait setting to turn off", function()
  local ns = setup()
  eq(ns.Store.setOutdoorWait, nil)
  eq(ns.Store.settings().outdoorWait, nil)
end)

test("a held say line sends one chat and one emote on the hardware event, and only once", function()
  local ns, scene = setup({ emote = "WAVE" })
  local outcome, text = ns.Speaker.play(scene, {})
  eq(outcome, "primed"); eq(text, "Hello there")
  eq(#sent(), 0); truthy(ns.Prime.pending())
  ns.Prime.flush()
  local list = sent()
  eq(#list, 2)
  eq(list[1].kind, "chat"); eq(list[1].text, "Hello there"); eq(list[1].channel, "SAY")
  eq(list[2].kind, "emote"); eq(list[2].token, "WAVE")
  eq(ns.Prime.pending(), false)
  ns.Prime.flush(); eq(#sent(), 0, "flush twice sends nothing")
end)

test("a line's own emote beats the scene's", function()
  local ns, scene = setup({ emote = "WAVE", channel = "PARTY" })
  WORLD.instance = true; WORLD.group = true
  ns.Store.updateLine(scene.id, scene.lines[1].id, { emote = "BOW" })
  ns.Speaker.play(scene, {})
  local list = sent()
  eq(#list, 2); eq(list[2].token, "BOW")
end)

test("the emote channel sends its text through the emote channel", function()
  local ns, scene = setup({ channel = "EMOTE" })
  WORLD.instance = true
  eq(ns.Speaker.play(scene, {}), "said")
  local list = sent()
  eq(#list, 1); eq(list[1].channel, "EMOTE")
end)

test("in an instance a say line is sent at once", function()
  local ns, scene = setup()
  WORLD.instance = true
  eq(ns.Speaker.play(scene, {}), "said")
  eq(#sent(), 1); eq(ns.Prime.pending(), false)
end)

test("a party line outdoors is sent at once", function()
  local ns, scene = setup({ channel = "PARTY" })
  WORLD.group = true
  eq(ns.Speaker.play(scene, {}), "said")
  local list = sent()
  eq(#list, 1); eq(list[1].channel, "PARTY")
end)

test("a hardware call says and yells aloud outdoors", function()
  local ns, scene = setup()
  local outcome, _, _, channel = ns.Speaker.play(scene, {}, { hardware = true })
  eq(outcome, "said"); eq(channel, "SAY")
  local list = sent()
  eq(#list, 1); eq(list[1].text, "Hello there"); eq(list[1].channel, "SAY")
  local ns2, scene2 = setup({ channel = "YELL" })
  ns2.Speaker.play(scene2, {}, { hardware = true })
  list = sent()
  eq(#list, 1); eq(list[1].text, "Hello there"); eq(list[1].channel, "YELL")
end)

test("a held line is dropped after the expiry and reported", function()
  local ns, scene = setup()
  ns.Store.setPrimeExpiry(8)   -- the times below count on an 8-second wait
  local results = {}
  eq(ns.Speaker.play(scene, {}, { onResult = function(o) results[#results + 1] = o end }), "primed")
  advance(9)
  eq(results[1], "expired"); eq(#results, 1)
  eq(ns.Prime.pending(), false)
  ns.Prime.flush(); eq(#sent(), 0)
end)

test("a flushed line reports said", function()
  local ns, scene = setup()
  local results = {}
  ns.Speaker.play(scene, {}, { onResult = function(o, t) results[#results + 1] = o .. ":" .. t end })
  ns.Prime.flush()
  eq(results[1], "said:Hello there")
  advance(9); eq(#results, 1, "no late expiry after sending")
end)

test("a second hold expires the first and only the second sends", function()
  local ns, scene = setup()
  local other = ns.Store.addScene("Other")
  ns.Store.updateScene(other.id, { channel = "SAY" })
  ns.Store.addLine(other.id, "Second")
  local results = {}
  ns.Speaker.play(scene, {}, { onResult = function(o) results[#results + 1] = "first " .. o end })
  ns.Speaker.play(ns.Store.scene(other.id), {}, { onResult = function(o) results[#results + 1] = "second " .. o end })
  eq(results[1], "first expired")
  ns.Prime.flush()
  local list = sent()
  eq(#list, 1); eq(list[1].text, "Second")
  eq(results[2], "second said")
end)

test("the first hold's timer does not expire a later hold early", function()
  local ns, scene = setup()
  ns.Store.setPrimeExpiry(8)   -- the times below count on an 8-second wait
  local results = {}
  ns.Speaker.play(scene, {})
  advance(5)
  ns.Speaker.play(scene, {}, { onResult = function(o) results[#results + 1] = o end })
  advance(5)
  eq(#results, 0, "still held 5 s into the second hold")
  advance(4)
  eq(results[1], "expired")
end)

test("death expires a held line", function()
  local ns, scene = setup()
  local results = {}
  ns.Speaker.play(scene, {}, { onResult = function(o) results[#results + 1] = o end })
  fire("PLAYER_DEAD")
  eq(results[1], "expired")
  ns.Prime.flush(); eq(#sent(), 0)
end)

test("scene cooldown blocks a second play at 3 s and allows it at 6 s", function()
  local ns, scene = setup({ cooldown = 5, lines = { "a", "b" } })
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "said")
  advance(3)
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "cooldown")
  advance(3)
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "said")
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "cooldown")
  eq(ns.Speaker.play(scene, {}, { hardware = true, ignoreCooldown = true }), "said")
end)

test("a disabled scene, a missing scene and an empty line give their outcomes", function()
  local ns, scene = setup({ lines = { "{spell}" } })
  eq(ns.Speaker.play(nil, {}), "noscene")
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "nolines")
  eq(#sent(), 0)
  eq(ns.Speaker.play(scene, { spellName = "Fireball" }, { hardware = true }), "said")
  ns.Store.updateScene(scene.id, { enabled = false })
  eq(ns.Speaker.play(ns.Store.scene(scene.id), {}, { hardware = true }), "disabled")
end)

test("an empty line with an emote still plays the emote", function()
  local ns, scene = setup({ lines = { "{spell}" }, emote = "WAVE" })
  WORLD.instance = true
  eq(ns.Speaker.play(scene, {}), "said")
  local list = sent()
  eq(#list, 1); eq(list[1].kind, "emote")
end)

test("preview twice gives the same text and does not advance the rotation", function()
  local ns, scene = setup({ lines = { "one", "two", "three" }, emote = "WAVE" })
  local t1, e1, c1 = ns.Speaker.preview(scene, {})
  local t2 = ns.Speaker.preview(scene, {})
  eq(t1, t2); eq(e1, "WAVE"); eq(c1, "SAY")
  eq(ns.Rotation.peek(scene).text, t1)
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "said")
  eq(sent()[1].text, t1, "play uses the previewed line")
  local forced = ns.Speaker.preview(scene, {}, { text = "forced", emote = "BOW" })
  eq(forced, "forced")
end)

test("the hardware hooks flush a held line", function()
  local ns, scene = setup()
  local frame = keyboardFrame()
  truthy(frame, "a keyboard frame exists")
  eq(frame.keyboard, true); eq(frame.propagate, true)
  ns.Speaker.play(scene, {})
  frame.scripts.OnKeyUp(frame, "A")
  eq(#sent(), 1)
  ns.Speaker.play(scene, {})
  WorldFrame.scripts.OnMouseUp(WorldFrame, "LeftButton")
  eq(#sent(), 1)
end)

test("with the speak key on only the binding flushes", function()
  local ns, scene = setup()
  ns.Store.settings().speakKey = true
  ns.Speaker.play(scene, {})
  keyboardFrame().scripts.OnKeyUp(keyboardFrame(), "A")
  WorldFrame.scripts.OnMouseUp(WorldFrame, "LeftButton")
  eq(#sent(), 0); truthy(ns.Prime.pending())
  Mummer_Speak()
  eq(#sent(), 1)
end)

test("the speak binding is declared and labeled", function()
  local xml = READ_FILE("Bindings.xml")
  truthy(xml and xml:find('name="MUMMER_SPEAK"', 1, true))
  truthy(xml:find('header="MUMMER"', 1, true))
  fresh()
  eq(type(Mummer_Speak), "function")
  eq(BINDING_HEADER_MUMMER, "Mummer")
  truthy(BINDING_NAME_MUMMER_SPEAK ~= nil)
end)

test("an error in the speak binding is reported, not thrown", function()
  local ns, scene = setup()
  ns.Speaker.play(scene, {})
  ns.Client.chat = function() error("boom") end
  Mummer_Speak()
  eq(#printed(), 1)
end)

test("the keyboard frame is never touched in combat", function()
  MOCK.startInCombat = true
  local ns = fresh()
  truthy(WORLD.combat)
  eq(MOCK.propagateCalls, nil, "not set while in combat")
  WORLD.combat = false
  fire("PLAYER_REGEN_ENABLED")
  eq(MOCK.propagateCalls, 1)
  fire("PLAYER_REGEN_ENABLED")
  eq(MOCK.propagateCalls, 1, "set once")
  eq(MOCK.propagateInCombat, nil)
end)

test("a client without keyboard methods skips that hook and keeps the mouse hook", function()
  MOCK.noKeyboardApi = true
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  eq(keyboardFrame(), nil)
  eq(#printed(), 0)
  local scene = ns.Store.addScene("S"); ns.Store.addLine(scene.id, "hi")
  ns.Speaker.play(ns.Store.scene(scene.id), {})
  WorldFrame.scripts.OnMouseUp(WorldFrame, "LeftButton")
  eq(#sent(), 1)
end)

test("the log keeps 200 of 250 entries, newest first", function()
  local ns = setup()
  local added = 0
  ns.Bus.on("log.added", function() added = added + 1 end)
  for i = 1, 250 do ns.Log.add({ momentId = i, outcome = "said", sceneId = i % 2, text = "t" .. i }) end
  local entries = ns.Log.entries()
  eq(#entries, 200); eq(added, 250)
  eq(entries[1].text, "t250"); eq(entries[200].text, "t51")
  eq(ns.Log.latestFor(0).text, "t250"); eq(ns.Log.latestFor(1).text, "t249")
  eq(ns.Log.latestFor(99), nil)
  truthy(entries[1].at and entries[1].wall, "timestamps are filled in")
end)

test("describe builds a sentence for every outcome", function()
  local ns, scene = setup()
  local function d(e) e.sceneId = scene.id; return ns.Log.describe(e) end
  eq(d({ outcome = "said", text = "Hi" }), "Said a line from Greeting: Hi")
  eq(d({ outcome = "chance", roll = 80, chance = 25 }), "Greeting did not fire (rolled 80, needed 25 or less).")
  eq(d({ outcome = "cooldown", wait = 12.2 }), "Greeting is cooling down (13 s left).")
  eq(d({ outcome = "global", wait = 4 }), "Held back: another line was just said (4 s left).")
  eq(d({ outcome = "chatter", wait = 12.2 }), "Held back: the chatter budget refills in 13 s.")
  for _, o in ipairs({ "primed", "expired", "blocked", "muted", "ooc", "paused", "disabled", "nolines", "noscene", "settling", "chatter" }) do
    local text = d({ outcome = o })
    truthy(not text:find("^LOG_"), o .. " has a sentence")
  end
end)

test("a moment with no scene is named in the log, and a run of them is one entry", function()
  local ns = setup()
  local label = ns.L["MOMENT_combat.enter"]
  eq(ns.Log.describe({ outcome = "noscene", type = "combat.enter", momentId = 5 }), ns.L("LOG_NOSCENE", label))
  truthy(ns.Log.describe({ outcome = "noscene", type = "combat.enter" }):find(label, 1, true), "says which moment")
  eq(ns.Log.describe({ outcome = "noscene" }), ns.L.LOG_NOSCENE_ANY, "no type: a moment, unnamed")
  eq(ns.Log.describe({ outcome = "noscene", type = "no.such" }), ns.L.LOG_NOSCENE_ANY, "a type with no name")
  for _ = 1, 3 do ns.Log.add({ outcome = "noscene", type = "combat.enter", momentId = 5 }) end
  ns.Log.add({ outcome = "noscene", type = "combat.leave", momentId = 6 })
  local entries = ns.Log.entries()
  eq(#entries, 2, "the same moment's run collapses; another moment's is its own")
  eq(entries[2].count, 3)
  eq(ns.Log.describe(entries[2]), ns.L("LOG_NOSCENE", label) .. ns.L("LOG_COUNT", 3))
end)

test("a chatter hold with no wait says the budget does not refill", function()
  local ns, scene = setup()
  eq(ns.Log.describe({ outcome = "chatter", sceneId = scene.id }), ns.L.LOG_CHATTER_NEVER)
  eq(ns.Log.describe({ outcome = "chatter", sceneId = scene.id, wait = 3 }), ns.L("LOG_CHATTER", 3))
end)

test("a primed line that expires leaves no cooldown behind", function()
  local ns, scene = setup({ cooldown = 30 })
  ns.Store.setPrimeExpiry(8)   -- the times below count on an 8-second wait
  local results = {}
  eq(ns.Speaker.play(scene, {}, { onResult = function(o) results[#results + 1] = o end }), "primed")
  advance(9)
  eq(results[1], "expired")
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "said", "not on cooldown")
end)

test("the cooldown starts when a primed line is sent", function()
  local ns, scene = setup({ cooldown = 30 })
  eq(ns.Speaker.play(scene, {}), "primed")
  advance(5)
  ns.Prime.flush()
  eq(#sent(), 1)
  advance(10)
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "cooldown")
  advance(20)
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "said")
end)

test("describe copes with no scene, an unknown scene, an unknown outcome and fractional numbers", function()
  local ns = setup()
  eq(ns.Store.scene(nil), nil)
  local text = ns.Log.describe({ outcome = "said", text = "Hi" })
  truthy(text:find("Hi", 1, true))
  truthy(ns.Log.describe({ outcome = "primed", sceneId = 9999 }):find("^A line from a scene"))
  eq(ns.Log.describe({ outcome = "bogus" }), ns.L("LOG_UNKNOWN", "bogus"))
  eq(ns.Log.describe({}), ns.L("LOG_UNKNOWN", ""))
  eq(ns.Log.describe({ outcome = "chance", roll = 80.7, chance = 25.2 }),
    "a scene did not fire (rolled 80, needed 25 or less).")
  eq(ns.Log.describe({ outcome = "chance" }), "a scene did not fire (rolled 0, needed 0 or less).")
end)

-- A held line from a play whose onResult records the outcome; returns the list it fills.
local function holdOne(ns, scene, fromMoment)
  local results = {}
  eq(ns.Speaker.play(scene, {}, { fromMoment = fromMoment, onResult = function(r) results[#results + 1] = r end }), "primed")
  truthy(ns.Prime.pending())
  return results
end

test("Prime.clear drops the held line without sending and reports it expired", function()
  local ns, scene = setup()
  local results = holdOne(ns, scene)
  ns.Prime.clear()
  eq(ns.Prime.pending(), false); eq(results[1], "expired")
  ns.Prime.flush(); eq(#sent(), 0)
  ns.Prime.clear(); eq(#results, 1, "clearing nothing does nothing")
end)

test("muting drops a held line; unmuting does not", function()
  local ns, scene = setup()
  local results = holdOne(ns, scene, true)   -- a moment's: mute silences moments only
  SlashCmdList.MUMMER("mute")
  eq(ns.Prime.pending(), false); eq(results[1], "expired")
  SlashCmdList.MUMMER("mute")
  holdOne(ns, scene)
  ns.Prime.flush(); eq(#sent(), 1)
end)

test("going out of character drops a held line; going in character does not", function()
  local ns, scene = setup()
  local results = holdOne(ns, scene)
  ns.Persona.setManual(false)
  truthy(ns.Prime.pending(), "still in character")
  ns.Persona.setManual(true)
  eq(ns.Prime.pending(), false); eq(results[1], "expired")
  ns.Prime.flush(); eq(#sent(), 0)
end)

test("pausing moments drops a held line a moment chose", function()
  local ns, scene = setup()
  local results = holdOne(ns, scene, true)
  ns.Moments.setPaused(false)
  truthy(ns.Prime.pending())
  ns.Moments.setPaused(true)
  eq(ns.Prime.pending(), false); eq(results[1], "expired")
end)

test("switching voice drops a held line; other store changes do not", function()
  local ns, scene = setup()
  local results = holdOne(ns, scene)
  ns.Store.addScene("Another")
  truthy(ns.Prime.pending(), "a scene edit keeps it")
  local other = ns.Store.newVoice("Other")
  truthy(ns.Prime.pending(), "a new voice keeps it")
  ns.Store.useVoice(other.key)
  eq(ns.Prime.pending(), false); eq(results[1], "expired")
  ns.Prime.flush(); eq(#sent(), 0)
end)

test("a send that throws is reported as blocked, starts no scene cooldown and does not escape", function()
  local ns, scene = setup({ channel = "PARTY", cooldown = 60 })
  WORLD.instance = true; WORLD.group = true
  ns.Client.chat = function() error("Invalid escape code in chat message") end
  printed()
  local ok, outcome = pcall(ns.Speaker.play, scene, {})
  eq(ok, true, "the error does not escape")
  eq(outcome, "blocked")
  eq(ns.Speaker.cooldownLeft(scene), 0, "the scene may speak again")
  eq(#printed(), 1, "the error is reported")
end)

test("a held line whose send throws reports blocked to its caller", function()
  local ns, scene = setup({ cooldown = 60 })
  local results = {}
  eq(ns.Speaker.play(scene, {}, { onResult = function(r) results[#results + 1] = r end }), "primed")
  ns.Client.chat = function() error("boom") end
  ns.Prime.flush()
  eq(results[1], "blocked")
  eq(ns.Speaker.cooldownLeft(scene), 0)
end)

test("a moment whose send throws logs blocked and keeps no timers or spend", function()
  local ns, scene = setup({ channel = "PARTY" })
  WORLD.instance = true; WORLD.group = true
  ns.random = function() return 1 end
  ns.Moments.define({ type = "t.x", group = "test", family = "spell", label = "T_X",
    available = function() return true end, start = function() end })
  local m = ns.Store.addMoment("t.x", scene.id)
  ns.Store.updateMoment(m.id, { chance = 100, cooldown = 60 })
  local realChat = ns.Client.chat
  ns.Client.chat = function() error("boom") end
  ns.Moments.fire("t.x", {})
  eq(ns.Log.entries()[1].outcome, "blocked")
  ns.Client.chat = realChat
  ns.Moments.fire("t.x", {})
  eq(ns.Log.entries()[1].outcome, "said", "no moment cooldown or global window was left behind")
end)

-- Every send path cleans the line after the dialect: escapes go, a lone pipe is doubled and
-- control characters become spaces, so a rule that puts a "|" back cannot break the send.
test("a dialect rule that writes a pipe or escape code cannot break a send", function()
  local ns, scene = setup({ channel = "PARTY", lines = { "hello friend" } })
  WORLD.instance = true; WORLD.group = true
  -- Whatever the dialect's own rules do, its output is what is cleaned.
  ns.Dialect.applyWhole = function() return "he|lo |cffff0000pal|r\n" end
  eq(ns.Speaker.play(scene, {}), "said")
  local out = sent()
  eq(#out, 1)
  eq(out[1].text, "he||lo pal")
  eq(ns.Speaker.chatSafe(string.rep("a", 254) .. "|"), string.rep("a", 254), "the cut never leaves half a ||")
  eq(ns.Speaker.chatSafe("a\1b\tc"), "a b c")
end)

-- The game stops the call without an error and fires ADDON_ACTION_BLOCKED during it, as it does
-- for an addon's outdoor chat line without a key press.
local function blockChat()
  C_ChatInfo.SendChatMessage = function() fire("ADDON_ACTION_BLOCKED", "Mummer", "SendChatMessage()") end
end

test("a line the game blocks reports blocked, starts no cooldown and is not traced as sent", function()
  local ns, scene = setup({ channel = "PARTY", cooldown = 60, lines = { "one", "two" } })
  WORLD.instance = true; WORLD.group = true
  ns.Store.setDebug(true)
  printed()
  blockChat()
  eq(ns.Speaker.play(scene, {}), "blocked")
  eq(#sent(), 0)
  eq(ns.Speaker.cooldownLeft(scene), 0, "no cooldown")
  local out = printed()
  local traced, sentTrace = false, false
  for _, line in ipairs(out) do
    if line:find(ns.L("DEBUG_SEND_BLOCKED", "PARTY"), 1, true) then traced = true end
    if line:find(ns.L("DEBUG_SEND", "PARTY", ns.L.DEBUG_NO_HARDWARE, ns.L.DEBUG_ALOUD), 1, true) then sentTrace = true end
  end
  truthy(traced, "the trace says it was blocked"); eq(sentTrace, false, "and not that it was sent")
  eq(ns.Log.describe({ outcome = "blocked", sceneId = scene.id }), ns.L("LOG_BLOCKED", "Greeting"))
  -- A forbidden send (ADDON_ACTION_FORBIDDEN) counts the same.
  MOCK.install()
  local ns2, scene2 = setup({ channel = "PARTY", cooldown = 60 })
  WORLD.instance = true; WORLD.group = true
  MOCK.forbidden = { SendChatMessage = true }
  eq(ns2.Speaker.play(scene2, {}), "blocked")
  eq(ns2.Speaker.cooldownLeft(scene2), 0)
  MOCK.forbidden = nil
  eq(ns2.Speaker.play(scene2, {}), "said", "a later send that goes through is said")
  truthy(ns2.Speaker.cooldownLeft(scene2) > 0)
end)

test("a held line the game blocks when sent reports blocked and starts no cooldown", function()
  local ns, scene = setup({ cooldown = 60 })
  local results = {}
  eq(ns.Speaker.play(scene, {}, { onResult = function(r) results[#results + 1] = r end }), "primed")
  blockChat()
  ns.Prime.flush()
  eq(results[1], "blocked"); eq(#sent(), 0)
  eq(ns.Speaker.cooldownLeft(scene), 0)
end)

test("a key release or click with nothing held does no work", function()
  local ns = setup()
  local asked = 0
  local real = ns.Store.settings
  ns.Store.settings = function() asked = asked + 1 return real() end
  keyboardFrame().scripts.OnKeyUp(keyboardFrame(), "A")
  WorldFrame.scripts.OnMouseUp(WorldFrame, "LeftButton")
  eq(asked, 0, "the settings are not even read")
  ns.Store.settings = real
end)

test("a party, raid or instance scene played outside that group says nothing and reports nogroup", function()
  for _, case in ipairs({ { "PARTY", "group" }, { "RAID", "raid" }, { "INSTANCE", "instanceGroup" } }) do
    local ns, scene = setup({ channel = case[1] })
    eq(ns.Speaker.play(scene, {}), "nogroup", case[1])
    eq(#sent(), 0); eq(ns.Prime.pending(), false)
    eq(ns.Speaker.cooldownLeft(scene), 0)
    WORLD[case[2]] = true
    if case[1] == "RAID" then WORLD.group = true end
    WORLD.instance = true
    eq(ns.Speaker.play(scene, {}), "said", case[1] .. " in the group")
  end
  local ns, scene = setup({ channel = "PARTY" })
  SlashCmdList.MUMMER("Greeting")
  eq(#sent(), 0)
  eq(printed()[1], ns.L("LOG_NOGROUP", "Greeting"))
  local auto = setup({ channel = "AUTO" })
  eq(auto.Speaker.play(auto.Store.scene("Greeting"), {}, { hardware = true }), "said", "AUTO falls back to say")
end)

test("a delayed script never sends to a lost group or falls back to public chat", function()
  for _, case in ipairs({ { "PARTY", "group" }, { "RAID", "raid" }, { "INSTANCE", "instanceGroup" }, { "AUTO", "group" } }) do
    local ns, scene = setup({ channel = case[1], cooldown = 30 })
    ns.Store.updateScene(scene.id, { script = { { wait = 2, text = "Ready?", emote = "WAVE" } } })
    WORLD[case[2]] = true
    local result
    eq(ns.Speaker.play(scene, {}, { onResult = function(r) result = r end }), "primed")
    WORLD[case[2]] = false
    advance(2)
    eq(#sent(), 0, case[1])
    eq(result, "nogroup")
    eq(ns.Prime.pending(), false)
    eq(ns.Speaker.scriptPlaying(), false)
    eq(ns.Speaker.cooldownLeft(scene), 0)
  end
end)

test("a finder chat script stops after leaving the instance group even with a home party", function()
  local ns, scene = setup({ channel = "AUTO", cooldown = 30 })
  ns.Store.updateScene(scene.id, { script = { { text = "First" }, { wait = 2, text = "Second" } } })
  WORLD.instanceGroup, WORLD.group = true, true
  local result
  ns.Speaker.play(scene, {}, { onResult = function(r) result = r end })
  eq(sent()[1].channel, "INSTANCE_CHAT")
  WORLD.instanceGroup = false
  advance(2)
  eq(#sent(), 0)
  eq(result, "said", "the first step was heard")
  truthy(ns.Speaker.cooldownLeft(scene) > 0)
end)

test("a different pet does not speak a waiting line in the old pet's name", function()
  local ns, scene = setup({ channel = "PET" })
  WORLD.pet = { name = "Fang", guid = "Pet-0-1" }
  eq(ns.Speaker.play(scene, {}), "primed")
  WORLD.pet = { name = "Claw", guid = "Pet-0-2" }
  ns.Prime.flush()
  eq(#sent(), 0)
end)

test("a waiting pet line or script stops when the pet goes away", function()
  for _, scripted in ipairs({ false, true }) do
    local ns, scene = setup({ channel = "PET", cooldown = 30 })
    if scripted then ns.Store.updateScene(scene.id, { script = { { text = "growls." } } }) end
    WORLD.pet = { name = "Fang", guid = "Pet-0-1" }
    local result
    eq(ns.Speaker.play(scene, {}, { onResult = function(r) result = r end }), "primed")
    WORLD.pet = nil
    ns.Prime.flush()
    eq(#sent(), 0)
    eq(result, "nopet")
    eq(ns.Speaker.cooldownLeft(scene), 0)
  end
end)

test("muting leaves a scripted scene played from the wheel or /mum to go on, waiting for its key press", function()
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  local story = ns.Store.addScene("Story")
  ns.Store.updateScene(story.id, { script = { { wait = 0, text = "One" }, { wait = 2, text = "Two" } } })
  story = ns.Store.scene(story.id)
  local result
  eq(ns.Speaker.play(story, {}, { hardware = true, onResult = function(r) result = r end }), "primed")
  eq(#sent(), 1)
  advance(2)
  truthy(ns.Prime.pending(), "step two waits for a key")
  ns.Store.setMuted(true)
  truthy(ns.Prime.pending(), "mute did not drop the played script's step")
  keyboardFrame().scripts.OnKeyUp(keyboardFrame(), "A")
  local after = sent()
  eq(#after, 1, "the wheel's script step was dropped by mute")
  eq(after[1].text, "Two")
  advance(0)
  eq(result, "said")
  ns.Store.setMuted(false)
end)

test("muting still drops a held line a moment chose, and its script step", function()
  local ns, scene = setup()
  local results = {}
  eq(ns.Speaker.play(scene, {}, { fromMoment = true, onResult = function(r) results[#results + 1] = r end }), "primed")
  ns.Store.setMuted(true)
  eq(ns.Prime.pending(), false, "a moment's held line is dropped")
  eq(results[1], "expired")
  ns.Store.setMuted(false)
  local story = ns.Store.addScene("Story")
  ns.Store.updateScene(story.id, { script = { { wait = 0, text = "One" }, { wait = 2, text = "Two" } } })
  eq(ns.Speaker.play(ns.Store.scene(story.id), {}, { fromMoment = true }), "primed")
  advance(0)
  truthy(ns.Prime.pending(), "the first step waits for a key")
  ns.Store.setMuted(true)
  eq(ns.Prime.pending(), false, "a moment's script step is dropped")
  keyboardFrame().scripts.OnKeyUp(keyboardFrame(), "A")
  eq(#sent(), 0)
  ns.Store.setMuted(false)
end)

test("a first-call SetPropagateKeyboardInput block does not leave keyboard capture on", function()
  MOCK.forbidden = { SetPropagateKeyboardInput = true }
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  eq(keyboardFrame(), nil, "no keyboard-capturing frame left enabled")
end)

test("endless Prime holds start no countdown ticker, parseScript accepts underscores, and Log keeps distinct scenes separate", function()
  local ns, scene = setup()
  local tickers, realTicker = 0, C_Timer.NewTicker
  C_Timer.NewTicker = function(d, fn, it) tickers = tickers + 1; return realTicker(d, fn, it) end
  ns.Prime.hold(function() end, nil, { text = "Cue", endless = true })
  eq(tickers, 0)
  ns.Prime.clear()
  C_Timer.NewTicker = realTicker

  local steps = ns.Speaker.parseScript("/battle_shout")
  eq(steps and steps[1].emote, "battle_shout")

  local other = ns.Store.addScene("Farewell")
  ns.Log.add({ outcome = "cooldown", sceneId = scene.id, wait = 10 })
  ns.Log.add({ outcome = "cooldown", sceneId = other.id, wait = 20 })
  eq(#ns.Log.entries(), 2)
  eq(ns.Log.latestFor(other.id).wait, 20)
end)

guardedTest("preview skips unmet conditions and empty variables without consuming the bag", function()
  local ns, scene = setup({ lines = {} })
  ns.random = function(n) return n end
  ns.Store.addLine(scene.id, "Charge!", nil, { combat = "in" })
  ns.Store.addLine(scene.id, "{spell}")
  ns.Slash.handle("test Greeting")
  truthy(printed()[1]:find("!combat in", 1, true))
  ns.Store.addLine(scene.id, "Rest here.")
  eq(ns.Speaker.preview(scene, {}), "Rest here.")
  eq(ns.Rotation.peek(scene).text, "Charge!")
  eq(ns.Speaker.preview(scene, { spellName = "Spark" }), "Spark")
  eq(#sent(), 0)
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "said")
  eq(sent()[1].text, "Rest here.")
end)

guardedTest("scene Test and slash rehearsal show the complete timeline without side effects", function()
  local ns, scene = setup({ cooldown = 60 })
  ns.Store.updateScene(scene.id, { script = {
    { text = "Opening." }, { wait = 2, emote = "BOW" }, { text = "For {target.name}." },
    { wait = 3, command = "/dice 20" }, { text = "Curtain." },
  } })
  local ran = false
  ns.Speaker.runCommand = function() ran = true end
  ns.Prime.hold(function() ran = true end, nil, { text = "Already waiting" })
  ns.Window.showScene(scene.id)
  printed()
  local function check()
    local out = printed()
    eq(#out, 5)
    truthy(out[1]:find("Opening.", 1, true))
    truthy(out[2]:lower():find("bow", 1, true))
    truthy(out[3]:find("2.3", 1, true))
    truthy(out[4]:find("/dice 20", 1, true))
    truthy(out[5]:find("Curtain.", 1, true))
    eq(ran, false)
    eq(ns.Speaker.scriptPlaying(), false)
    eq(ns.Prime.waiting(), "Already waiting")
    eq(ns.Speaker.cooldownLeft(scene), 0)
    eq(#sent(), 0)
    eq(#ns.Log.entries(), 0)
  end
  ns.Slash.handle("test Greeting")
  check()
  click(ns.ScenePage.header.test.frame)
  check()
end)
