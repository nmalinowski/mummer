-- opts.wait sets the outdoor wait (default off, as in the game: lines go out as emotes).
local function setup(opts)
  opts = opts or {}
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  if opts.wait then ns.Store.setOutdoorWait(true) end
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
  ns.Store.setOutdoorWait(true)
  WORLD.chatRestricted = true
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

test("outdoors a triggered say line goes out at once as an emote, with its emote token", function()
  local ns, scene = setup({ emote = "WAVE" })
  local outcome, text, emote, channel = ns.Speaker.play(scene, {})
  eq(outcome, "said"); eq(text, "Hello there"); eq(emote, "WAVE"); eq(channel, "EMOTE")
  local list = sent()
  eq(#list, 2)
  eq(list[1].kind, "chat"); eq(list[1].text, 'says, "Hello there"'); eq(list[1].channel, "EMOTE")
  eq(list[2].kind, "emote"); eq(list[2].token, "WAVE")
end)

test("outdoors a triggered yell line goes out as a yelling emote", function()
  local ns, scene = setup({ channel = "YELL" })
  local outcome, _, _, channel = ns.Speaker.play(scene, {})
  eq(outcome, "said"); eq(channel, "EMOTE")
  local list = sent()
  eq(#list, 1); eq(list[1].text, 'yells, "Hello there"'); eq(list[1].channel, "EMOTE")
end)

test("outdoors an AUTO scene that falls back to say goes out as an emote", function()
  local ns, scene = setup({ channel = "AUTO" })
  ns.Speaker.play(scene, {})
  local list = sent()
  eq(#list, 1); eq(list[1].text, 'says, "Hello there"'); eq(list[1].channel, "EMOTE")
end)

test("outdoors an emote-channel line and an emote token go out at once, unwrapped", function()
  local ns, scene = setup({ channel = "EMOTE", emote = "BOW" })
  local outcome, _, _, channel = ns.Speaker.play(scene, {})
  eq(outcome, "said"); eq(channel, "EMOTE")
  local list = sent()
  eq(#list, 2); eq(list[1].text, "Hello there"); eq(list[1].channel, "EMOTE"); eq(list[2].token, "BOW")
end)

test("outdoors an empty say line with an emote token only does the emote", function()
  local ns, scene = setup({ lines = { "{spell}" }, emote = "WAVE" })
  eq(ns.Speaker.play(scene, {}), "said")
  local list = sent()
  eq(#list, 1); eq(list[1].kind, "emote"); eq(list[1].token, "WAVE")
end)

test("a long say line sent as an emote is cut to fit the chat limit with its words around it", function()
  local ns, scene = setup({ lines = { string.rep("a", 255) } })
  local _, text = ns.Speaker.play(scene, {})
  eq(#text, 255, "the line itself is reported whole")
  local message = sent()[1].text
  eq(#message, 255)
  truthy(message:find('^says, "a+"$'), message)
end)

test("a cut emote line never ends inside a character or a pipe pair", function()
  -- 'says, ""' leaves 247 bytes for the line: these cuts fall inside the "||" and inside the é.
  for _, tail in ipairs({ "||bbbbbbbb", "\195\169bbbbbbbb" }) do
    local ns, scene = setup({ lines = { string.rep("a", 246) .. tail } })
    ns.Speaker.play(scene, {})
    local message = sent()[1].text
    eq(message, 'says, "' .. string.rep("a", 246) .. '"', tail)
  end
end)

test("with the outdoor wait on a say line waits for a hardware event, then sends one chat and one emote", function()
  local ns, scene = setup({ emote = "WAVE", wait = true })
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

test("with chat unrestricted outdoors a say line is said aloud", function()
  local ns, scene = setup()
  WORLD.chatRestricted = false
  ns.Speaker.play(scene, {})
  eq(sent()[1].channel, "SAY")
end)

test("with the outdoor wait on an emote-channel line and a lone emote token go out at once", function()
  local ns, scene = setup({ channel = "EMOTE", emote = "BOW", wait = true })
  eq(ns.Speaker.play(scene, {}), "said")
  eq(#sent(), 2); eq(ns.Prime.pending(), false)
end)

test("with the outdoor wait on a say line with only an emote token does the emote at once", function()
  local ns, scene = setup({ lines = { "{spell}" }, emote = "WAVE", wait = true })
  eq(ns.Speaker.play(scene, {}), "said")
  local list = sent()
  eq(#list, 1); eq(list[1].kind, "emote"); eq(ns.Prime.pending(), false)
end)

test("Store.setOutdoorWait saves, announces it and drops a waiting line when turned off", function()
  local ns, scene = setup({ wait = true })
  local topics = {}
  ns.Bus.on("settings.changed", function(what) topics[#topics + 1] = what end)
  local results = {}
  eq(ns.Speaker.play(scene, {}, { onResult = function(r) results[#results + 1] = r end }), "primed")
  ns.Store.setOutdoorWait(true)
  truthy(ns.Prime.pending(), "turning it on again keeps the line")
  ns.Store.setOutdoorWait(false)
  eq(ns.Store.settings().outdoorWait, false); eq(topics[2], "outdoorWait")
  eq(ns.Prime.pending(), false); eq(results[1], "expired")
  ns.Prime.flush(); eq(#sent(), 0)
  eq(ns.Speaker.play(scene, {}), "said", "now an emote")
  eq(sent()[1].channel, "EMOTE")
end)

test("a held line is dropped after the expiry and reported", function()
  local ns, scene = setup({ wait = true })
  local results = {}
  eq(ns.Speaker.play(scene, {}, { onResult = function(o) results[#results + 1] = o end }), "primed")
  advance(9)
  eq(results[1], "expired"); eq(#results, 1)
  eq(ns.Prime.pending(), false)
  ns.Prime.flush(); eq(#sent(), 0)
end)

test("a flushed line reports said", function()
  local ns, scene = setup({ wait = true })
  local results = {}
  ns.Speaker.play(scene, {}, { onResult = function(o, t) results[#results + 1] = o .. ":" .. t end })
  ns.Prime.flush()
  eq(results[1], "said:Hello there")
  advance(9); eq(#results, 1, "no late expiry after sending")
end)

test("a second hold expires the first and only the second sends", function()
  local ns, scene = setup({ wait = true })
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
  local ns, scene = setup({ wait = true })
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
  local ns, scene = setup({ wait = true })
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
  local ns, scene = setup({ wait = true })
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
  local ns, scene = setup({ wait = true })
  ns.Store.settings().speakKey = true
  ns.Speaker.play(scene, {})
  keyboardFrame().scripts.OnKeyUp(keyboardFrame(), "A")
  WorldFrame.scripts.OnMouseUp(WorldFrame, "LeftButton")
  eq(#sent(), 0); truthy(ns.Prime.pending())
  Mummer_Speak()
  eq(#sent(), 1)
end)

test("the speak binding is declared and labelled", function()
  local xml = READ_FILE("Bindings.xml")
  truthy(xml and xml:find('name="MUMMER_SPEAK"', 1, true))
  truthy(xml:find('header="MUMMER"', 1, true))
  fresh()
  eq(type(Mummer_Speak), "function")
  eq(BINDING_HEADER_MUMMER, "Mummer")
  truthy(BINDING_NAME_MUMMER_SPEAK ~= nil)
end)

test("an error in the speak binding is reported, not thrown", function()
  local ns, scene = setup({ wait = true })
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
  ns.Store.setOutdoorWait(true)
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
  eq(d({ outcome = "global", wait = 4 }), "Held back to avoid chatter (4 s left).")
  eq(d({ outcome = "said", text = "Hi", asEmote = true }), "Said a line from Greeting: Hi" .. ns.L.LOG_AS_EMOTE)
  for _, o in ipairs({ "primed", "expired", "muted", "ooc", "paused", "disabled", "nolines", "noscene", "settling" }) do
    local text = d({ outcome = o })
    truthy(not text:find("^LOG_"), o .. " has a sentence")
  end
end)

test("a primed line that expires leaves no cooldown behind", function()
  local ns, scene = setup({ cooldown = 30, wait = true })
  local results = {}
  eq(ns.Speaker.play(scene, {}, { onResult = function(o) results[#results + 1] = o end }), "primed")
  advance(9)
  eq(results[1], "expired")
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "said", "not on cooldown")
end)

test("the cooldown starts when a primed line is sent", function()
  local ns, scene = setup({ cooldown = 30, wait = true })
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
local function holdOne(ns, scene)
  local results = {}
  eq(ns.Speaker.play(scene, {}, { onResult = function(r) results[#results + 1] = r end }), "primed")
  truthy(ns.Prime.pending())
  return results
end

test("Prime.clear drops the held line without sending and reports it expired", function()
  local ns, scene = setup({ wait = true })
  local results = holdOne(ns, scene)
  ns.Prime.clear()
  eq(ns.Prime.pending(), false); eq(results[1], "expired")
  ns.Prime.flush(); eq(#sent(), 0)
  ns.Prime.clear(); eq(#results, 1, "clearing nothing does nothing")
end)

test("muting drops a held line; unmuting does not", function()
  local ns, scene = setup({ wait = true })
  local results = holdOne(ns, scene)
  SlashCmdList.MUMMER("mute")
  eq(ns.Prime.pending(), false); eq(results[1], "expired")
  SlashCmdList.MUMMER("mute")
  holdOne(ns, scene)
  ns.Prime.flush(); eq(#sent(), 1)
end)

test("going out of character drops a held line; going in character does not", function()
  local ns, scene = setup({ wait = true })
  local results = holdOne(ns, scene)
  ns.Persona.setManual(false)
  truthy(ns.Prime.pending(), "still in character")
  ns.Persona.setManual(true)
  eq(ns.Prime.pending(), false); eq(results[1], "expired")
  ns.Prime.flush(); eq(#sent(), 0)
end)

test("pausing moments drops a held line", function()
  local ns, scene = setup({ wait = true })
  local results = holdOne(ns, scene)
  ns.Moments.setPaused(false)
  truthy(ns.Prime.pending())
  ns.Moments.setPaused(true)
  eq(ns.Prime.pending(), false); eq(results[1], "expired")
end)

test("switching voice drops a held line; other store changes do not", function()
  local ns, scene = setup({ wait = true })
  local results = holdOne(ns, scene)
  ns.Store.addScene("Another")
  truthy(ns.Prime.pending(), "a scene edit keeps it")
  local other = ns.Store.newVoice("Other")
  truthy(ns.Prime.pending(), "a new voice keeps it")
  ns.Store.useVoice(other.key)
  eq(ns.Prime.pending(), false); eq(results[1], "expired")
  ns.Prime.flush(); eq(#sent(), 0)
end)

test("a send that throws starts no scene cooldown", function()
  local ns, scene = setup({ channel = "PARTY", cooldown = 60 })
  WORLD.instance = true; WORLD.group = true
  ns.Client.chat = function() error("Invalid escape code in chat message") end
  local ok = pcall(ns.Speaker.play, scene, {})
  eq(ok, false)
  eq(ns.Speaker.cooldownLeft(scene), 0, "the scene may speak again")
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
  local ns, scene = setup({ cooldown = 60, wait = true })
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
