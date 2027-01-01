-- Five core features: fragment-composing lines, social memory, scripted scenes,
-- line conditions, and mood. Core behavior; the UI paths are covered in scenepage tests.

local function setup()
  local ns = fresh()
  speakAtOnce(ns)
  ns.Store.load({}, {}, "Aria-TestRealm")
  ns.Bus.emit("addon.loaded")
  ns.random = function() return 1 end
  ns.Pacing.set("custom")
  local scene = ns.Store.addScene("Greeting")
  return ns, scene
end

local function addMoment(ns, scene, kind)
  local m = ns.Store.addMoment(kind, scene.id)
  ns.Store.updateMoment(m.id, { chance = 100, cooldown = 0 })
  return m
end

local function lastOutcome(ns) return ns.Log.entries()[1] and ns.Log.entries()[1].outcome end

----------------------------------------------------------------------------------------------------
-- Fragments

test("parseFragments reads @lead/@speech/@close groups, one alternative per row", function()
  local ns = setup()
  local frags = ns.Speaker.parseFragments("@lead\nwaves at {target.name}.\nnods slowly.\n@speech\n\"Well met.\"\n\"Good to see you.\"\n@close\nHe smiles.")
  truthy(frags)
  eq(#frags.lead, 2); eq(#frags.speech, 2); eq(#frags.close, 1)
  eq(frags.lead[1], "waves at {target.name}.")
  eq(ns.Speaker.parseFragments("A plain line."), nil)
  local leadOnly = ns.Speaker.parseFragments("@lead\nonly a lead")
  truthy(leadOnly and leadOnly.lead and #leadOnly.lead == 1, "one pool on its own still composes")
end)

test("a composed line assembles one fragment from each pool, variables and dialect applied after", function()
  local ns, scene = setup()
  local line = ns.Store.addLine(scene.id, "sample", {
    lead = { "waves at {target.name}.", "nods slowly." },
    speech = { "\"Well met.\"", "\"Good to see you.\"" },
    close = { "He smiles." },
  })
  ns.random = function(n) return n end   -- last alternative of each pool
  eq(ns.Speaker.assemble(line), "nods slowly. \"Good to see you.\" He smiles.")
  eq(ns.Speaker.assemble(line, true), "waves at {target.name}. \"Well met.\" He smiles.")
  ns.random = function() return 1 end
  local text = ns.Speaker.preview(scene, { targetName = "Vex" }, line)
  eq(text, "waves at Vex. \"Well met.\" He smiles.")
end)

test("a composed line speaks end to end through a moment", function()
  local ns, scene = setup()
  ns.Store.addLine(scene.id, "sample", {
    lead = { "waves at {target.name}." }, speech = { "\"Well met.\"" },
  })
  addMoment(ns, scene, "t.x")
  ns.Moments.define({ type = "t.x", group = "test", family = "spell", label = "T_X",
    available = function() return true end, start = function() end })
  ns.Moments.fire("t.x", { targetName = "Vex" })
  local out = sent()
  eq(#out, 1); eq(out[1].text, "waves at Vex. \"Well met.\"")
end)

----------------------------------------------------------------------------------------------------
-- Line conditions

test("parseDirectives reads the !rows and leaves the body", function()
  local ns = setup()
  local conditions, body = ns.Speaker.parseDirectives("!level 20\n!combat in\n!met true\nHello there.")
  eq(conditions.minLevel, 20); eq(conditions.combat, "in"); eq(conditions.metBefore, true)
  eq(body, "Hello there.")
  eq(ns.Speaker.parseDirectives("Plain words."), nil)
  local bad = ns.Speaker.parseDirectives("!frobnicate yes\nHello.")
  eq(bad, nil, "an unknown directive keeps the whole text plain")
end)

test("conditions gate which line of a scene may speak", function()
  local ns, scene = setup()
  ns.Store.addLine(scene.id, "Always this one.")
  ns.Store.addLine(scene.id, "Veteran words.", nil, { minLevel = 60 })
  addMoment(ns, scene, "t.x")
  ns.Moments.define({ type = "t.x", group = "test", family = "spell", label = "T_X",
    available = function() return true end, start = function() end })
  WORLD.player.level = 12
  ns.Moments.fire("t.x", {})
  eq(sent()[1].text, "Always this one.")
  WORLD.player.level = 70
  advance(3)
  ns.Moments.fire("t.x", {})
  local out = sent()
  truthy(out[1].text == "Always this one." or out[1].text == "Veteran words.", "rotation may pick either once unlocked")
  -- Deterministic check of eligibility itself:
  local veteran = ns.Store.scene(scene.id).lines[2]
  WORLD.player.level = 12
  eq(ns.Speaker.conditionsFit(veteran, {}), false)
  WORLD.player.level = 70
  eq(ns.Speaker.conditionsFit(veteran, {}), true)
end)

test("mood conditions follow the mood", function()
  local ns, scene = setup()
  local line = ns.Store.addLine(scene.id, "Cheerful words.", nil, { moodMin = 20 })
  eq(ns.Speaker.conditionsFit(line, {}), false, "calm is below the gate")
  ns.Mood.adjust(50)
  eq(ns.Speaker.conditionsFit(line, {}), true)
  ns.Mood.adjust(-100)
  eq(ns.Speaker.conditionsFit(line, {}), false)
end)

----------------------------------------------------------------------------------------------------
-- Scripted scenes

test("parseScript reads waits, says and emotes; scriptText writes them back", function()
  local ns = setup()
  local steps = ns.Speaker.parseScript("0 /wave\n2 Well met, {target.name}.\n3 \"Good to see you.\"")
  eq(#steps, 3)
  eq(steps[1].emote, "wave"); eq(steps[1].wait, 0)
  eq(steps[2].wait, 2); eq(steps[2].text, "Well met, {target.name}.")
  eq(steps[3].wait, 3)
  eq(ns.Speaker.parseScript(""), nil)
  eq(ns.Speaker.scriptText(steps):find("2 Well met", 7), 7)
  -- A number at the start of a row is its wait; "0 " in front says the number at once, and the
  -- row is written back that way, so the box shows it as it plays.
  local coppers = ns.Speaker.parseScript("2 coppers for your thoughts?\n0 2 coppers for your thoughts?")
  eq(coppers[1].wait, 2); eq(coppers[1].text, "coppers for your thoughts?")
  eq(coppers[2].wait, 0); eq(coppers[2].text, "2 coppers for your thoughts?")
  eq(ns.Speaker.scriptText({ coppers[2] }), "0 2 coppers for your thoughts?")
  truthy(ns.L.SCRIPT_HELP:find("0 2 coppers", 1, true), "the help says how")
end)

test("a scripted scene plays its steps in order with their waits, then reports said", function()
  local ns, scene = setup()
  ns.Store.updateScene(scene.id, { channel = "SAY", script = {
    { wait = 0, text = "First step." }, { wait = 2, emote = "WAVE" }, { wait = 1, text = "Last step." },
  } })
  local results = {}
  local outcome = ns.Speaker.play(scene, {}, { onResult = function(o) results[#results + 1] = o end })
  eq(outcome, "primed", "the caller starts its timers at once")
  local first = sent()
  eq(#first, 1); eq(first[1].text, "First step.")
  advance(2)
  local emoted = sent()
  eq(#emoted, 1, "the emote step went out as an emote, not chat text")
  eq(emoted[1].kind, "emote"); eq(emoted[1].token, "WAVE")
  advance(1)
  local out = sent()
  eq(#out, 1); eq(out[1].text, "Last step.")
  eq(results[1], "said")
end)

test("a step straight after an emote waits a moment, as the game drops emotes sent too close together", function()
  local ns, scene = setup()
  ns.Store.updateScene(scene.id, { channel = "SAY", script = ns.Speaker.parseScript("/wave\n/bow\nWell met.\nAnd again.") })
  local results = {}
  ns.Speaker.play(ns.Store.scene(scene.id), {}, { hardware = true, onResult = function(o) results[#results + 1] = o end })
  local first = sent()
  eq(#first, 1); eq(first[1].token, "wave")
  advance(0.2)
  eq(#sent(), 0, "not yet")
  advance(0.1)
  local second = sent()
  eq(#second, 1); eq(second[1].token, "bow")
  advance(0.3)
  local words = sent()
  eq(#words, 2, "a step after words goes at once")
  eq(words[1].text, "Well met."); eq(words[2].text, "And again.")
  advance(0)
  eq(results[1], "said")
end)

test("outdoors a scripted step primes and the script pauses until it is sent", function()
  local ns, scene = setup()
  outdoors(ns)
  ns.Store.updateScene(scene.id, { channel = "SAY", script = {
    { wait = 0, text = "First." }, { wait = 0, text = "Second." },
  } })
  local results = {}
  eq(ns.Speaker.play(scene, {}, { onResult = function(o) results[#results + 1] = o end }), "primed")
  eq(#sent(), 0, "the first step waits for a key press")
  ns.Prime.flush()
  local one = sent()
  eq(#one, 1); eq(one[1].text, "First.")
  eq(#results, 0, "the second step is now waiting its own press")
  ns.Prime.flush()
  local two = sent()
  eq(#two, 1); eq(two[1].text, "Second.")
  eq(results[1], "said")
end)

test("a scripted scene speaks through a moment and previews its first step", function()
  local ns, scene = setup()
  ns.Store.updateScene(scene.id, { channel = "SAY", script = { { wait = 0, text = "Scripted line." } } })
  eq(ns.Speaker.preview(scene, {}), "Scripted line.")
  ns.Moments.define({ type = "t.x", group = "test", family = "spell", label = "T_X",
    available = function() return true end, start = function() end })
  addMoment(ns, scene, "t.x")
  ns.Moments.fire("t.x", {})
  local out = sent()
  eq(#out, 1); eq(out[1].text, "Scripted line.")
end)

----------------------------------------------------------------------------------------------------
-- Social memory

local function playerTarget(name, realm)
  WORLD.target = { name = name, realm = realm, sex = 3, class = "WARRIOR", classLocal = "Warrior",
    race = "Orc", raceLocal = "Orc", level = 60, guid = "Player-1-0009" }
end

-- A meeting needs a roleplay signal: here the target waves at the player.
local function waveFromTarget()
  local name, realm = WORLD.target.name, WORLD.target.realm
  local sender = realm and (name .. "-" .. realm:gsub("[%s%.%-]", "")) or name
  fire("CHAT_MSG_TEXT_EMOTE", name .. " waves at you.", sender)
end

test("memory counts encounters, remembers the last meeting, and does not double-count one encounter", function()
  local ns = setup()
  playerTarget("Vex")
  fire("PLAYER_TARGET_CHANGED")
  eq(ns.Memory.countForName("Vex"), 0, "targeting alone is no meeting")
  waveFromTarget()
  eq(ns.Memory.countForName("Vex"), 1)
  advance(60)
  waveFromTarget()   -- a minute later: the same encounter
  eq(ns.Memory.countForName("Vex"), 1)
  advance(400)
  waveFromTarget()
  eq(ns.Memory.countForName("Vex"), 2)
  local entry = ns.Memory.entryForName("Vex")
  truthy(entry and type(entry.last) == "number")
  eq(ns.Variables.resolve("{memory.times}", { targetName = "Vex" }), "2")
  eq(ns.Variables.resolve("{memory.times}", { targetName = "Nobody" }), "")
end)

test("first meetings and meetings again fire their own moments", function()
  local ns, scene = setup()
  local calls, real = {}, ns.Moments.fire
  ns.Moments.fire = function(t, ctx, m)
    if t == "social.firstMeet" or t == "social.meetAgain" then calls[#calls + 1] = { type = t, ctx = ctx } end
    return real(t, ctx, m)
  end
  playerTarget("Vex")
  waveFromTarget()
  eq(calls[#calls].type, "social.firstMeet")
  advance(400)
  waveFromTarget()
  eq(calls[#calls].type, "social.meetAgain")
  eq(calls[#calls].ctx.memoryCount, 2)
end)

test("myself is no meeting: no moment fires and nobody is remembered", function()
  local ns, scene = setup()
  local calls, real = {}, ns.Moments.fire
  ns.Moments.fire = function(t, ctx, m)
    if t == "social.firstMeet" or t == "social.meetAgain" then calls[#calls + 1] = { type = t, ctx = ctx } end
    return real(t, ctx, m)
  end
  WORLD.target = WORLD.player
  fire("PLAYER_TARGET_CHANGED")
  fire("CHAT_MSG_TEXT_EMOTE", "You wave at Tester.", "Tester")
  fire("CHAT_MSG_SAY", "Hello, Tester.", "Tester-TestRealm")
  eq(#calls, 0, "my own portrait clicked, or my own words, are not someone met")
  eq(ns.Memory.countForName("Tester"), 0)
  eq(ns.Memory.meet("Tester"), false, "nor is my own name")
  playerTarget("Vex")
  waveFromTarget()
  eq(calls[#calls].type, "social.firstMeet", "someone else still is")
end)

test("a met-before condition distinguishes strangers from old friends", function()
  local ns, scene = setup()
  local fresh = ns.Store.addLine(scene.id, "We have not met.", nil, { metBefore = false })
  local again = ns.Store.addLine(scene.id, "Good to see you again.", nil, { metBefore = true })
  eq(ns.Speaker.conditionsFit(fresh, { targetName = "Vex" }), true)
  eq(ns.Speaker.conditionsFit(again, { targetName = "Vex" }), false)
  playerTarget("Vex")
  waveFromTarget()
  eq(ns.Speaker.conditionsFit(fresh, { targetName = "Vex" }), false)
  eq(ns.Speaker.conditionsFit(again, { targetName = "Vex" }), true)
end)

----------------------------------------------------------------------------------------------------
-- Mood

test("mood shifts, clamps, decays toward calm, and names itself", function()
  local ns = setup()
  eq(ns.Mood.value(), 0)
  eq(ns.Mood.word(), "calm")
  ns.Mood.adjust(60)
  eq(ns.Mood.word(), "elated")
  ns.Mood.adjust(100)
  truthy(ns.Mood.value() <= 100)
  advance(600)   -- ten minutes: the extremes settle
  truthy(math.abs(ns.Mood.value()) < 1, "decayed back to calm: " .. ns.Mood.value())
  ns.Mood.adjust(-80)
  eq(ns.Mood.word(), "gloomy")
  eq(ns.Variables.resolve("I feel {mood}.", {}), "I feel gloomy.")
end)

test("moments that speak move the mood", function()
  local ns, scene = setup()
  ns.Moments.define({ type = "combat.death", group = "test", family = "alarm", label = "T_D",
    available = function() return true end, start = function() end })
  ns.Store.addLine(scene.id, "Down I go.")
  local m = ns.Store.addMoment("combat.death", scene.id)
  ns.Store.updateMoment(m.id, { chance = 100, cooldown = 0 })
  ns.Moments.fire("combat.death", {})
  eq(#sent(), 1)
  truthy(ns.Mood.value() < -20, "a death line darkens the mood: " .. ns.Mood.value())
end)

test("a held moment line moves the mood only once it is said, not when it expires unsaid", function()
  local ns, scene = setup()
  outdoors(ns)
  ns.Moments.define({ type = "combat.death", group = "test", family = "alarm", label = "T_D",
    available = function() return true end, start = function() end })
  ns.Store.addLine(scene.id, "Ugh.")
  addMoment(ns, scene, "combat.death")
  ns.Moments.fire("combat.death", {})
  truthy(ns.Prime.pending(), "held for a key press")
  eq(ns.Mood.value(), 0, "not said yet")
  advance(ns.Store.settings().primeExpiry + 1)   -- no key press: it expires
  eq(#sent(), 0)
  eq(lastOutcome(ns), "expired")
  eq(ns.Mood.value(), 0, "a line nobody heard moved the mood")
  ns.Moments.fire("combat.death", {})
  truthy(ns.Prime.pending(), "held again")
  for _, f in ipairs(MOCK.frames) do
    if f.scripts.OnKeyUp then f.scripts.OnKeyUp(f, "A") break end
  end
  eq(#sent(), 1)
  truthy(ns.Mood.value() < -20, "said on the key press, it darkens the mood: " .. ns.Mood.value())
end)

----------------------------------------------------------------------------------------------------
-- Buffs received

test("someone else's buff on me fires with its name; my own cast does not", function()
  local ns, scene = setup()
  ns.Store.addLine(scene.id, "Thank you for {buff}.")
  local m = ns.Store.addMoment("social.buffed", scene.id, { name = "Wisdom" })
  ns.Store.updateMoment(m.id, { chance = 100, cooldown = 0 })
  WORLD.auras = {}
  fire("PLAYER_ENTERING_WORLD", true, false)
  advance(6)
  -- Cast by another player (an aura with no player caster is a zone's, a quest's or an item's).
  WORLD.auras = { { name = "Blessing of Wisdom", spellId = 19740, sourceUnit = "party1", isFromPlayerOrPlayerPet = true } }
  fire("UNIT_AURA", "player")
  local out = sent()
  eq(#out, 1); eq(out[1].text, "Thank you for Blessing of Wisdom.")
  -- My own cast of the same aura arriving later does not fire again...
  WORLD.auras = {}
  fire("UNIT_AURA", "player")
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 20594)
  WORLD.auras = { { name = "Inner Fire", spellId = 20594 } }
  fire("UNIT_AURA", "player")
  eq(#sent(), 0, "a buff I cast on myself is not thanked")
  -- ...and a different buff is filtered out by the moment's name.
  WORLD.auras = { { name = "Inner Fire", spellId = 20594 },
    { name = "Blessing of Might", spellId = 19838, sourceUnit = "party1", isFromPlayerOrPlayerPet = true } }
  fire("UNIT_AURA", "player")
  eq(#sent(), 0, "the Wisdom filter turns Might away")
end)

test("a whisper from someone else fires with the sender and the words", function()
  local ns, scene = setup()
  ns.Store.addLine(scene.id, "You whisper, {target.name}? Say it out loud, the spirits are listening.")
  addMoment(ns, scene, "social.whisper")
  fire("CHAT_MSG_WHISPER", "psst, over here", "Bob")
  local out = sent()
  truthy(out[1] and out[1].text:find("You whisper, Bob?"), "the whisper was answered: " .. tostring(out[1] and out[1].text))
  fire("CHAT_MSG_WHISPER", "talking to myself", "Tester")
  eq(#sent(), 0, "own whispers do not fire")
  eq(ns.Variables.resolve("You said: {whisper}.", { whisper = "over here" }), "You said: over here.")
end)

----------------------------------------------------------------------------------------------------
-- Saved-data shapes and packs

test("repair keeps valid fragments, conditions and scripts, and drops junk pieces", function()
  local ns = setup()
  local db = ns.Schema.repair({ voices = { v1 = { key = "v1", name = "A", scenes = { {
    id = 1, name = "S", channel = "EMOTE", cooldown = 0, enabled = true, tags = {},
    script = { { wait = 99, text = "hi" }, { wait = -1, emote = "bad token!" }, { text = "" } },
    lines = { { id = 2, text = "x", enabled = true,
      fragments = { lead = { "a", 42, "b" }, speech = "nope", close = {} },
      conditions = { minLevel = 99999, combat = "sideways", metBefore = "yes", moodMin = 10 } } },
  } }, moments = {}, wheel = { pages = { { false, false, false, false, false, false, false, false } } },
  rpProfiles = {} } }, chars = {}, settings = {}, diagnostics = {}, blocked = {} })
  local scene = db.voices.v1.scenes[1]
  eq(#scene.script, 1); eq(scene.script[1].wait, 30, "waits are clamped")
  eq(#scene.lines[1].fragments.lead, 2)
  eq(scene.lines[1].fragments.speech, nil)
  eq(scene.lines[1].conditions.minLevel, 1000)
  eq(scene.lines[1].conditions.combat, nil)
  eq(scene.lines[1].conditions.metBefore, nil)
  eq(scene.lines[1].conditions.moodMin, 10)
  local _, charDb = ns.Schema.repair(nil, nil)
  eq(type(charDb.memory), "table")
end)

test("fragments, conditions and scripts travel in a voice pack", function()
  local ns, scene = setup()
  ns.Store.addLine(scene.id, "sample text", { lead = { "waves." }, speech = { "\"Well met.\"" } },
    { minLevel = 10, metBefore = true })
  ns.Store.updateScene(scene.id, { script = { { wait = 1, text = "Step one." }, { wait = 0, emote = "WAVE" } } })
  local text = assert(ns.Pack.exportVoice(ns.Store.voice().key))
  local ns2 = fresh()
  ns2.Store.load({}, {}, "B-TestRealm")
  truthy(ns2.Pack.apply(ns2.Pack.plan(text), "newVoice"))
  local imported = nil
  for _, voice in ipairs(ns2.Store.voices()) do
    for _, s in ipairs(voice.scenes) do if s.name == "Greeting" then imported = s end end
  end
  truthy(imported, "the scene arrived")
  eq(#imported.script, 2); eq(imported.script[2].emote, "WAVE")
  local composed = imported.lines[2] or imported.lines[1]
  truthy(composed.fragments and composed.fragments.speech, "the composed line arrived with its fragments")
  eq(composed.conditions.minLevel, 10); eq(composed.conditions.metBefore, true)
end)

test("the moment editor's priority and the lines editor's fragments save through the Store", function()
  local ns, scene = setup()
  local m = addMoment(ns, scene, "spell.cast")
  ns.Store.updateMoment(m.id, { priority = "ambient" })
  eq(ns.Store.voice().moments[1].priority, "ambient")
  ns.Store.updateMoment(m.id, { priority = false })
  eq(ns.Store.voice().moments[1].priority, nil, "false clears back to Automatic")
  ns.Store.updateMoment(m.id, { priority = "sometimes" })
  eq(ns.Store.voice().moments[1].priority, nil, "an unknown priority is refused")
end)

----------------------------------------------------------------------------------------------------
-- Memory by game name and realm, and scripts that stop

-- The mocked UnitName gives no realm; these tests give the target one.
local function withRealms(fn)
  local real = UnitName
  UnitName = function(u)
    if u == "target" and WORLD.target then return WORLD.target.name, WORLD.target.realm end
    return real(u)
  end
  local ok, err = pcall(fn)
  UnitName = real
  if not ok then error(err, 0) end
end

test("memory variables read the game name, not the roleplay name", function()
  local ns = setup()
  ns.Persona.setProvider({ about = function() return { name = "Lady Vexiana of the Vale" } end })
  playerTarget("Vex")
  waveFromTarget()
  eq(ns.Variables.resolve("{target.name}", {}), "Lady Vexiana of the Vale")
  eq(ns.Variables.resolve("{memory.times}", {}), "1")
  truthy(ns.Variables.resolve("{memory.lastSeen}", {}) ~= "")
  eq(ns.Variables.resolve("{memory.times}", { targetName = "Vex-TestRealm", targetUnit = "target" }), "1")
end)

test("memory keeps same-named characters on different realms apart", function()
  local ns = setup()
  withRealms(function()
    playerTarget("Vex", "Other Realm")
    waveFromTarget()
    advance(10)
    playerTarget("Vex")   -- the player's own realm
    waveFromTarget()
    advance(400)
    waveFromTarget()
    eq(ns.Memory.countForName("Vex-OtherRealm"), 1)
    eq(ns.Memory.countForName("Vex-TestRealm"), 2)
    eq(ns.Memory.countForName("vex-testrealm"), 2, "case is ignored")
    eq(ns.Memory.countForName("Vex-ThirdRealm"), 0, "another realm's Vex has not been met")
    eq(ns.Memory.countForName(nil, "target"), 2, "the unit in view is its own character")
    -- A bare name is the most recently met Vex.
    ns.Store.char().memory["Vex-OtherRealm"].last = time() + 100
    eq(ns.Memory.countForName("Vex"), 1)
    eq(ns.Variables.resolve("{memory.times}", { targetName = "Vex-OtherRealm" }), "1")
  end)
end)

local function scripted(ns, scene, steps)
  ns.Store.updateScene(scene.id, { channel = "SAY", script = steps })
  return ns.Store.scene(scene.id)
end

test("a moment's script stops when Mummer is muted between steps, and counts as said once a step was heard", function()
  local ns, scene = setup()
  scene = scripted(ns, scene, { { wait = 0, text = "One." }, { wait = 2, text = "Two." } })
  local results = {}
  ns.Speaker.play(scene, {}, { fromMoment = true, onResult = function(o) results[#results + 1] = o end })
  eq(#sent(), 1)
  ns.Store.setMuted(true)
  advance(3)
  eq(#sent(), 0, "the second step is not said")
  eq(results[1], "said", "the first step was heard: not expired")
  ns.Store.setMuted(false)
end)

test("a script played from the wheel or /mum goes on while muted, as mute only silences moments", function()
  local ns, scene = setup()
  scene = scripted(ns, scene, { { wait = 0, text = "One." }, { wait = 2, text = "Two." } })
  ns.Store.setMuted(true)
  ns.Speaker.play(scene, {}, {})
  eq(#sent(), 1)
  advance(3)
  eq(#sent(), 1, "the second step is said")
  ns.Store.setMuted(false)
end)

test("a moment's script stops when paused or out of character, but a played one only for mute", function()
  local ns, scene = setup()
  scene = scripted(ns, scene, { { wait = 0, text = "One." }, { wait = 2, text = "Two." } })
  ns.Speaker.play(scene, {}, { icOnly = true })
  eq(#sent(), 1)
  ns.Moments.setPaused(true)
  advance(3)
  eq(#sent(), 0, "paused: an in-character moment's script stops")
  ns.Moments.setPaused(false)
  advance(5)
  ns.Speaker.play(scene, {}, { icOnly = true, ignoreCooldown = true })
  eq(#sent(), 1)
  ns.Persona.setManual(true)
  advance(3)
  eq(#sent(), 0, "out of character: it stops")
  ns.Speaker.play(scene, {}, { ignoreCooldown = true })   -- from the wheel or /mum: not kept to IC
  eq(#sent(), 1)
  advance(3)
  eq(#sent(), 1, "played by hand, it goes on out of character")
  ns.Persona.setManual(false)
end)

test("a script stopped before its first step is unsaid: no scene cooldown and the moment's timers go back", function()
  local ns, scene = setup()
  ns.Store.updateScene(scene.id, { cooldown = 60 })
  scene = scripted(ns, scene, { { wait = 2, text = "Late." } })
  ns.Moments.define({ type = "t.x", group = "test", family = "spell", label = "T_X",
    available = function() return true end, start = function() end })
  local m = addMoment(ns, scene, "t.x")
  ns.Store.updateMoment(m.id, { cooldown = 60 })
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "primed")
  ns.Store.setMuted(true)
  advance(3)
  eq(#sent(), 0)
  eq(lastOutcome(ns), "muted")
  eq(ns.Speaker.cooldownLeft(scene), 0)
  ns.Store.setMuted(false)
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "primed", "no moment cooldown was left behind")
end)

test("a played script's key press sends only a first step that goes at once, not one that waits", function()
  local ns, scene = setup()
  outdoors(ns)
  scene = scripted(ns, scene, { { wait = 2, text = "Later." }, { wait = 0, text = "Then." } })
  local results = {}
  eq(ns.Speaker.play(scene, {}, { hardware = true, onResult = function(o) results[#results + 1] = o end }), "primed")
  eq(#sent(), 0)
  advance(2)
  eq(#sent(), 0, "the press is long gone after the wait: the step waits for the next press")
  truthy(ns.Prime.pending())
  ns.Prime.flush()
  local one = sent()
  eq(#one, 1); eq(one[1].text, "Later.")
  ns.Prime.flush()
  eq(sent()[1].text, "Then.")
  eq(results[1], "said")
  -- A first step with no wait still goes out on the press itself.
  scene = scripted(ns, scene, { { wait = 0, text = "Now." } })
  eq(ns.Speaker.play(scene, {}, { hardware = true, ignoreCooldown = true }), "primed")
  eq(sent()[1].text, "Now.")
end)

test("a composed line with no @lead group still composes from its other groups", function()
  local ns, scene = setup()
  local frags = ns.Speaker.parseFragments("@speech\n\"Well met.\"\n@close\nnods.")
  truthy(frags, "speech and close without a lead are a composed line")
  eq(frags.lead, nil); eq(#frags.speech, 1); eq(#frags.close, 1)
  local closeOnly = ns.Speaker.parseFragments("@close\nnods.")
  truthy(closeOnly and #closeOnly.close == 1)
  -- A saved composed line without a lead, opened in the editor again, reads back as composed.
  local line = ns.Store.addLine(scene.id, "sample", { speech = { "\"Well met.\"" }, close = { "nods." } })
  local again = ns.Speaker.parseFragments("@speech\n" .. line.fragments.speech[1] .. "\n@close\n" .. line.fragments.close[1])
  truthy(again and again.speech and again.close)
  eq(ns.Speaker.preview(scene, {}, { fragments = frags, text = "" }), "\"Well met.\" nods.")
end)

test("a level condition on a level-up line reads the new level the moment carries", function()
  local ns, scene = setup()
  local line = ns.Store.addLine(scene.id, "Twenty at last!", nil, { minLevel = 20 })
  WORLD.player.level = 19   -- UnitLevel can still say the old level at PLAYER_LEVEL_UP
  eq(ns.Speaker.conditionsFit(line, { level = 20 }), true)
  eq(ns.Speaker.conditionsFit(line, { level = 19 }), false)
  eq(ns.Speaker.conditionsFit(line, {}), false)
  WORLD.player.level = 20
  eq(ns.Speaker.conditionsFit(line, {}), true)
end)

----------------------------------------------------------------------------------------------------
-- Command steps

-- An addon command (not secure), a game command (secure) and Mummer's own.
local function commands(ns)
  local ran = {}
  SlashCmdList.DICEBAG = function(args) ran[#ran + 1] = "dice:" .. args end
  SLASH_DICEBAG1, SLASH_DICEBAG2 = "/dicebag", "/db"
  SlashCmdList.SCRIPT = function(args) ran[#ran + 1] = "script:" .. args end
  SLASH_SCRIPT1 = "/run"
  SLASH_MUMMER1 = SLASH_MUMMER1 or "/mum"
  local secure = { SCRIPT = true }
  _G.issecurevariable = function(t, key) return t == SlashCmdList and secure[key] == true end
  return ran
end

test("a script step can run another addon's slash command, never the game's own or /mum", function()
  local ns, scene = setup()
  local ran = commands(ns)
  local steps = ns.Speaker.parseScript("0 /db 2d6\n1 /dicebag\n2 /wave\n3 /run print(1)")
  eq(steps[1].command, "/db 2d6")
  eq(steps[2].command, "/dicebag")
  eq(steps[3].emote, "wave")
  eq(steps[4].command, "/run print(1)")
  eq(ns.Speaker.scriptText(steps), "/db 2d6\n1 /dicebag\n2 /wave\n3 /run print(1)")
  ns.Store.updateScene(scene.id, { channel = "SAY", script = steps })
  local results = {}
  ns.Speaker.play(ns.Store.scene(scene.id), {}, { hardware = true, onResult = function(o) results[#results + 1] = o end })
  advance(1); advance(2); advance(3)
  eq(ran[1], "dice:2d6")
  eq(ran[2], "dice:")
  eq(#ran, 2, "the game's own /run is never run")
  local said = false
  for _, text in ipairs(printed()) do if text:find("/run", 1, true) then said = true end end
  truthy(said, "the skipped step is named")
  eq(ns.Speaker.findCommand("/mum hello"), nil)
  eq(ns.Speaker.findCommand("/MUMPLAY end"), nil)
  eq(ns.Speaker.findCommand("/mummerplay skip"), nil)
  _G.issecurevariable = nil
  eq(ns.Speaker.findCommand("/db"), nil, "a client that cannot tell secure from not runs nothing")
  SlashCmdList.DICEBAG, SlashCmdList.SCRIPT = nil, nil
end)

test("a script of skipped steps never spends a cooldown or counts as a play", function()
  local ns, scene = setup()
  local ran = commands(ns)
  ns.Store.updateScene(scene.id, { cooldown = 60, script = ns.Speaker.parseScript("/db-typo 20\n/mumplay end") })
  SlashCmdList.MUMMER(scene.name)
  advance(0)
  eq(#ran, 0, "a mistyped command never runs the matching prefix")
  eq(#sent(), 0, "a mistyped command is not spoken")
  eq(printed()[1], ns.L("SCRIPT_COMMAND_REFUSED", "/db-typo"))
  eq(lastOutcome(ns), "nolines")
  eq(ns.Speaker.cooldownLeft(scene), 0)
  eq(ns.Store.usage().scenes[scene.id], nil)
  ns.Store.updateScene(scene.id, { script = ns.Speaker.parseScript("/db 20") })
  SlashCmdList.MUMMER(scene.name)
  advance(0)
  eq(ran[1], "dice:20")
  eq(lastOutcome(ns), "said")
  eq(ns.Store.usage().scenes[scene.id], 1)
  _G.issecurevariable = nil
  SlashCmdList.DICEBAG, SlashCmdList.SCRIPT = nil, nil
end)

test("an empty script variable needs no key press and does not swallow a later emote", function()
  local ns, scene = setup()
  outdoors(ns)
  ns.Store.updateScene(scene.id, { cooldown = 60, script = ns.Speaker.parseScript("1 {spell}") })
  SlashCmdList.MUMMER(scene.name)
  advance(1)
  eq(ns.Prime.pending(), false)
  eq(lastOutcome(ns), "nolines")
  eq(ns.Speaker.cooldownLeft(scene), 0)
  ns.Store.updateScene(scene.id, { script = ns.Speaker.parseScript("1 {spell}\n/wave") })
  SlashCmdList.MUMMER(scene.name)
  advance(1)
  truthy(ns.Prime.pending())
  Mummer_Speak()
  eq(sent()[1].token, "wave")
  eq(lastOutcome(ns), "said")
end)

test("a script row in the game's own chat commands (/e, /s, /y and the rest) is named as one that won't play", function()
  local ns = setup()
  local steps, unplayable = ns.Speaker.parseScript("/e bows deeply.\n/wave\n2 /SAY Well met.\n/me grins.\nHello.")
  eq(#steps, 5, "every row is kept as written")
  eq(steps[1].command, "/e bows deeply.")
  eq(#unplayable, 3)
  eq(unplayable[1], "/e"); eq(unplayable[2], "/SAY"); eq(unplayable[3], "/me")
  local _, none = ns.Speaker.parseScript("/wave\n/db 2d6\nWell met.")
  eq(none, nil)
end)

test("a pack never brings command steps in", function()
  local ns, scene = setup()
  ns.Store.updateScene(scene.id, { channel = "SAY", script = {
    { wait = 0, text = "Let's roll." }, { wait = 1, command = "/db 2d6" },
  } })
  eq(#ns.Store.scene(scene.id).script, 2)
  local text = ns.Pack.exportScene(scene.id)
  local plan = ns.Pack.plan(text)
  truthy(ns.Pack.apply(plan, "newVoice"))
  local made
  for _, voice in ipairs(ns.Store.voices()) do
    if voice.key ~= ns.Store.voice().key then made = voice end
  end
  local script = made.scenes[1].script
  eq(#script, 1)
  eq(script[1].text, "Let's roll.")
end)
