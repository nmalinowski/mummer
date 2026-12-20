local function setup(opts)
  opts = opts or {}
  local ns = fresh()
  speakAtOnce(ns)   -- lines are sent at once unless a test primes them
  ns.Store.load({}, {}, "Aria-TestRealm")
  ns.random = function() return opts.roll or 1 end
  ns.Pacing.set("custom")
  local scene = ns.Store.addScene("Greeting")
  ns.Store.addLine(scene.id, "Hello there")
  ns.Store.addLine(scene.id, "Second line")
  ns.Moments.define({ type = "t.x", group = "test", family = "spell", label = "T_X", filters = {
    { key = "zone", kind = "text", default = "" }, { key = "boss", kind = "toggle", default = false } },
    available = function() return true end, start = function() end })
  ns.Moments.define({ type = "t.y", group = "test", family = "spell", label = "T_Y",
    available = function() return true end, start = function() end })
  return ns, scene
end

local function add(ns, scene, kind, fields)
  local m = ns.Store.addMoment(kind or "t.x", scene.id, fields and fields.filters)
  local update = {}
  for k, v in pairs(fields or {}) do if k ~= "filters" then update[k] = v end end
  update.chance = update.chance or 100
  update.cooldown = update.cooldown or 0
  ns.Store.updateMoment(m.id, update)
  return m
end

local function lastOutcome(ns) return ns.Log.entries()[1] and ns.Log.entries()[1].outcome end

test("chance 0 never speaks and logs chance with the roll", function()
  local ns, scene = setup({ roll = 50 })
  local m = add(ns, scene, "t.x", { chance = 0 })
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0)
  local entry = ns.Log.entries()[1]
  eq(entry.outcome, "chance"); eq(entry.roll, 50); eq(entry.chance, 0); eq(entry.sceneId, scene.id)
  local result = ns.Moments.evaluate(m, {})
  eq(result.outcome, "chance"); eq(result.roll, 50); eq(result.chance, 0)
end)

test("chance 100 speaks and logs said", function()
  local ns, scene = setup({ roll = 100 })
  add(ns, scene, "t.x", { chance = 100 })
  ns.Moments.fire("t.x", {})
  local list = sent()
  eq(#list, 1); eq(list[1].channel, "SAY")
  eq(lastOutcome(ns), "said")
  eq(ns.Log.entries()[1].momentId ~= nil, true)
end)

test("a roll above the chance loses and at the chance wins", function()
  local ns, scene = setup({ roll = 31 })
  add(ns, scene, "t.x", { chance = 30 })
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "chance")
  ns.random = function() return 30 end
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "said")
end)

test("the most specific moment is tried first and the other is not tried after it rolls", function()
  local ns, scene = setup({ roll = 50 })
  local plain = add(ns, scene, "t.x", { chance = 100 })
  local special = add(ns, scene, "t.x", { chance = 0, filters = { zone = "Elwynn Forest" } })
  ns.Moments.fire("t.x", {}, function() return true end)
  eq(#sent(), 0, "the filtered moment lost its roll, the plain one was not tried")
  eq(#ns.Log.entries(), 1)
  eq(ns.Log.entries()[1].momentId, special.id)
  ns.Store.updateMoment(special.id, { chance = 100 })
  ns.Moments.fire("t.x", {}, function() return true end)
  eq(#sent(), 1)
  eq(ns.Log.entries()[1].momentId, special.id)
  eq(plain.id < special.id, true)
end)

test("a filter that does not match is skipped and the plain moment speaks", function()
  local ns, scene = setup()
  add(ns, scene, "t.x", { chance = 100 })
  add(ns, scene, "t.x", { chance = 100, filters = { zone = "Duskwood" } })
  ns.Moments.fire("t.x", {}, function(filters) return filters.zone == nil or filters.zone == "" end)
  eq(#sent(), 1)
  eq(ns.Log.entries()[1].momentId, ns.Store.voice().moments[1].id)
end)

test("a moment that stops before the roll lets the next one try", function()
  local ns, scene = setup()
  local empty = ns.Store.addScene("Empty")
  local special = add(ns, scene, "t.x", { chance = 100, filters = { zone = "a" } })
  ns.Store.updateMoment(special.id, { sceneId = false })
  add(ns, scene, "t.x", { chance = 100 })
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
  eq(ns.Log.entries()[1].outcome, "said")
  eq(ns.Log.entries()[2].outcome, "noscene")
end)

test("disabled moments are never tried", function()
  local ns, scene = setup()
  add(ns, scene, "t.x", { chance = 100, enabled = false })
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0); eq(#ns.Log.entries(), 0)
end)

test("moment cooldown 60 blocks at 30 s and allows at 61 s", function()
  local ns, scene = setup()
  add(ns, scene, "t.x", { cooldown = 60 })
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
  advance(30)
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0); eq(lastOutcome(ns), "cooldown")
  eq(ns.Log.entries()[1].wait, 30)
  advance(31)
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
end)

test("a cooldown of 0 means none", function()
  local ns, scene = setup()
  add(ns, scene, "t.x", { cooldown = 0 })
  ns.Moments.fire("t.x", {})
  advance(11)
  ns.Moments.fire("t.x", {})
  eq(#sent(), 2)
end)

test("a second moment firing within the 2 s floor logs global, urgent moments included", function()
  local ns, scene = setup()
  add(ns, scene, "t.x")
  local urgent = add(ns, scene, "t.y")
  ns.Store.updateMoment(urgent.id, { priority = "urgent" })
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
  advance(1)
  ns.Moments.fire("t.y", {})
  eq(#sent(), 0); eq(lastOutcome(ns), "global", "even urgent waits out the floor")
  eq(ns.Log.entries()[1].wait, 1)
  advance(1)
  ns.Moments.fire("t.y", {})
  eq(#sent(), 1)
end)

test("the cooldown and the global window start when a line is primed", function()
  local ns, scene = setup()
  outdoors(ns)
  add(ns, scene, "t.x", { cooldown = 60 })
  add(ns, scene, "t.y")
  ns.Moments.fire("t.x", {})   -- outdoors, nothing sent: the line is primed
  eq(#sent(), 0); eq(lastOutcome(ns), "primed")
  advance(1)
  ns.Moments.fire("t.y", {})
  eq(lastOutcome(ns), "global")
  advance(1)   -- still held (it expires after 8 s)
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "cooldown")
end)

test("a primed line logs said when sent and expired when it is not", function()
  local ns, scene = setup()
  ns.Store.setPrimeExpiry(8)   -- the times below count on an 8-second wait
  outdoors(ns)
  add(ns, scene, "t.x")
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "primed")
  ns.Prime.flush()
  eq(lastOutcome(ns), "said"); eq(#sent(), 1)
  advance(60)
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "primed")
  advance(9)
  eq(lastOutcome(ns), "expired")
end)

test("outdoors an emote line waits for a key press and goes out as /e as it is", function()
  local ns, scene = setup()
  outdoors(ns)
  ns.Store.updateScene(scene.id, { channel = "EMOTE" })
  add(ns, scene, "t.x")
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0); eq(lastOutcome(ns), "primed")
  ns.Prime.flush()
  local list = sent()
  local entry = ns.Log.entries()[1]
  eq(#list, 1); eq(list[1].channel, "EMOTE"); eq(list[1].text, entry.text)
  eq(lastOutcome(ns), "said")
end)

test("muted logs muted", function()
  local ns, scene = setup()
  add(ns, scene, "t.x")
  ns.Store.settings().muted = true
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0); eq(lastOutcome(ns), "muted")
end)

test("out of character with icOnly logs ooc; with icOnly false it speaks", function()
  local ns, scene = setup()
  add(ns, scene, "t.x", { icOnly = true })
  ns.Persona.setManual(true)
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0); eq(lastOutcome(ns), "ooc")
  ns.Store.deleteMoment(ns.Store.voice().moments[1].id)
  add(ns, scene, "t.x", { icOnly = false })
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
end)

test("paused blocks icOnly moments only", function()
  local ns, scene = setup()
  add(ns, scene, "t.x", { icOnly = true })
  ns.Moments.setPaused(true)
  eq(ns.Moments.paused(), true)
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0); eq(lastOutcome(ns), "paused")
  ns.Store.deleteMoment(ns.Store.voice().moments[1].id)
  add(ns, scene, "t.x", { icOnly = false })
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
  ns.Moments.setPaused(false)
  eq(ns.Moments.paused(), false)
end)

test("a missing scene logs noscene", function()
  local ns, scene = setup()
  add(ns, scene, "t.x")
  ns.Store.deleteScene(scene.id)
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "noscene")
  eq(ns.Log.entries()[1].type, "t.x", "the entry carries the moment's type, for the log to name it")
end)

test("a scene that cannot speak logs its own outcome", function()
  local ns, scene = setup()
  add(ns, scene, "t.x")
  ns.Store.updateScene(scene.id, { enabled = false })
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "disabled")
  ns.Store.updateScene(scene.id, { enabled = true, cooldown = 100 })
  ns.Moments.fire("t.x", {})
  advance(20)
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "cooldown")
  eq(ns.Log.entries()[1].wait, 80)
end)

test("two seconds after entering the world nothing happens and nothing is logged; six seconds speaks", function()
  local ns, scene = setup()
  add(ns, scene, "t.x")
  fire("PLAYER_ENTERING_WORLD", true, false)
  advance(2)
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0); eq(#ns.Log.entries(), 0)
  advance(4)
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
  fire("PLAYER_ENTERING_WORLD", false, false)   -- a loading screen starts the window again
  advance(1)
  advance(11)
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(1)
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0); eq(#ns.Log.entries() > 0, true)
end)

test("self.login is exempt from the settling window", function()
  local ns, scene = setup()
  ns.Moments.define({ type = "self.login", group = "self", family = "milestone", label = "X",
    available = function() return true end, start = function() end })
  add(ns, scene, "self.login")
  fire("PLAYER_ENTERING_WORLD", true, false)
  ns.Moments.fire("self.login", {})
  eq(#sent() + (lastOutcome(ns) == "primed" and 1 or 0), 1)
end)

test("the muted check comes before settling", function()
  local ns, scene = setup()
  add(ns, scene, "t.x")
  ns.Store.settings().muted = true
  fire("PLAYER_ENTERING_WORLD", true, false)
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "muted")
end)

test("dry run while muted, OOC, on cooldown and with chance 0 returns the text and changes nothing", function()
  local ns, scene = setup({ roll = 100 })
  local m = add(ns, scene, "t.x", { chance = 0, cooldown = 600 })
  ns.Store.settings().muted = true
  ns.Persona.setManual(true)
  ns.Moments.setPaused(true)
  fire("PLAYER_ENTERING_WORLD", true, false)
  local peeked = ns.Rotation.peek(scene).text
  local result = ns.Moments.evaluate(m, {}, { dryRun = true })
  eq(result.outcome, "said"); eq(result.text, peeked); eq(result.channel, "SAY")
  eq(#sent(), 0); eq(#ns.Log.entries(), 0)
  eq(ns.Rotation.peek(scene).text, peeked, "no line consumed")
  -- a following real fire is unaffected: same next line, no cooldown
  ns.Store.settings().muted = false
  ns.Persona.setManual(false)
  ns.Moments.setPaused(false)
  advance(10)
  ns.Store.updateMoment(m.id, { chance = 100 })
  ns.Moments.fire("t.x", {})
  local list = sent()
  eq(#list, 1); eq(list[1].text, peeked)
end)

test("a dry run reports noscene, nolines and disabled", function()
  local ns, scene = setup()
  local m = add(ns, scene, "t.x")
  ns.Store.updateScene(scene.id, { enabled = false })
  eq(ns.Moments.evaluate(m, {}, { dryRun = true }).outcome, "disabled")
  ns.Store.updateScene(scene.id, { enabled = true })
  local empty = ns.Store.addScene("Empty")
  ns.Store.updateMoment(m.id, { sceneId = empty.id })
  eq(ns.Moments.evaluate(m, {}, { dryRun = true }).outcome, "nolines")
  ns.Store.deleteScene(empty.id)
  eq(ns.Moments.evaluate(m, {}, { dryRun = true }).outcome, "noscene")
  eq(#ns.Log.entries(), 0)
end)

test("a def whose available is false is absent and its start is never called", function()
  local ns = setup()
  local started = 0
  ns.Moments.define({ type = "t.gone", family = "spell", label = "G",
    available = function() return false end, start = function() started = started + 1 end })
  eq(started, 0)
  for _, def in ipairs(ns.Moments.types()) do eq(def.type ~= "t.gone", true) end
  eq(ns.Moments.fire("t.gone", {}), nil)
end)

test("an available def is listed, started once, and fires through the fire function", function()
  local ns, scene = setup()
  local starts, fireFn = 0, nil
  ns.Moments.define({ type = "t.live", family = "spell", label = "L",
    available = function() return true end, start = function(f) starts = starts + 1; fireFn = f end })
  eq(starts, 1)
  eq(ns.Moments.def("t.live").type, "t.live")
  local found = false
  for _, def in ipairs(ns.Moments.types()) do if def.type == "t.live" then found = true end end
  eq(found, true)
  add(ns, scene, "t.live")
  fireFn({})
  eq(#sent(), 1)
end)

test("a def whose start throws does not stop the others", function()
  local ns = setup()
  local started = false
  ns.Moments.define({ type = "t.bad", family = "spell", label = "B",
    available = function() return true end, start = function() error("boom") end })
  ns.Moments.define({ type = "t.good", family = "spell", label = "G",
    available = function() return true end, start = function() started = true end })
  eq(started, true)
  truthy(printed()[1]:find("boom", 1, true))
end)

test("a detector that fires into an error is never thrown at", function()
  local ns, scene = setup()
  add(ns, scene, "t.x")
  ns.Speaker.play = function() error("kaput") end
  ns.Moments.fire("t.x", {})
  truthy(printed()[1]:find("kaput", 1, true))
  ns.Moments.fire("t.x", {}, function() error("bad match") end)
end)

test("presets override the moment's own chance and cooldown, and are what gets logged", function()
  local ns, scene = setup({ roll = 20 })
  ns.Pacing.set("quiet")   -- spell: 15% / 180 s
  add(ns, scene, "t.x", { chance = 100, cooldown = 0 })
  ns.Moments.fire("t.x", {})
  local entry = ns.Log.entries()[1]
  eq(entry.outcome, "chance"); eq(entry.chance, 15); eq(entry.roll, 20)
  ns.random = function() return 10 end
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
  advance(100)
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "cooldown")
  eq(ns.Log.entries()[1].wait, 80)
end)

test("changing preset mid-cooldown applies the new cooldown to the time already elapsed", function()
  local ns, scene = setup({ roll = 1 })
  ns.Pacing.set("moderate")   -- spell: 90 s
  add(ns, scene, "t.x")
  ns.Moments.fire("t.x", {})
  advance(50)
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "cooldown")
  ns.Pacing.set("chatty")   -- 45 s
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "said")
end)

local function queuedRolls(list)
  local i = 0
  return function() i = i + 1; return list[i] or 1 end
end

test("the chatter budget holds back ordinary lines once spent, and urgent still fires", function()
  local ns, scene = setup()
  ns.Pacing.setChatterRate(0)   -- custom (from setup): the budget never refills
  local ordinary = add(ns, scene, "t.x", { chance = 100, cooldown = 0 })
  local urgent = add(ns, scene, "t.y", { chance = 100, cooldown = 0 })
  ns.Store.updateMoment(urgent.id, { priority = "urgent" })
  for _ = 1, 6 do   -- a burst of 3 tokens at half a token a Normal line
    ns.Moments.fire("t.x", {})
    eq(#sent(), 1)
    advance(2)
  end
  local result = ns.Moments.evaluate(ordinary, {})
  eq(#sent(), 0)
  eq(result.outcome, "chatter"); eq(result.priority, "normal"); eq(result.wait, nil, "at a refill of nothing there is no wait to quote")
  eq(ns.Log.entries()[1].outcome, "chatter")
  ns.Moments.fire("t.y", {})
  eq(#sent(), 1, "urgent lines are free even with an empty budget")
  eq(lastOutcome(ns), "said")
end)

test("a held-back ambient moment does not end the event: the urgent one still gets its turn", function()
  local ns, scene = setup()
  ns.Pacing.setChatterRate(0)
  local plain = add(ns, scene, "t.x", { chance = 100, cooldown = 0 })
  ns.Store.updateMoment(plain.id, { priority = "ambient" })
  for _ = 1, 3 do ns.Moments.fire("t.x", {}) eq(#sent(), 1) advance(2) end   -- drain at a token a line
  local specific = add(ns, scene, "t.x", { chance = 100, cooldown = 0, filters = { zone = "Elwynn Forest" } })
  ns.Store.updateMoment(specific.id, { priority = "ambient" })
  local urgent = add(ns, scene, "t.x", { chance = 100, cooldown = 0 })
  ns.Store.updateMoment(urgent.id, { priority = "urgent" })
  ns.Moments.fire("t.x", {}, function() return true end)
  eq(#sent(), 1, "the specific ambient moment was held back, the urgent one spoke")
  local heldBack = false
  for _, e in ipairs(ns.Log.entries()) do
    if e.outcome == "chatter" and e.momentId == specific.id then heldBack = true end
  end
  truthy(heldBack, "the specific moment logged chatter before the urgent one was tried")
end)

test("the budget refills over time, so a burst lands again after quiet", function()
  local ns, scene = setup()
  ns.Pacing.setChatterRate(0)
  add(ns, scene, "t.x", { chance = 100, cooldown = 0 })
  for _ = 1, 6 do ns.Moments.fire("t.x", {}) advance(2) end
  eq(#sent(), 6)
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0)
  ns.Pacing.setChatterRate(100)   -- the fastest refill: 0.06 tokens a second
  advance(9)                      -- 0.54 tokens: one Normal line fits again
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
end)

test("quiet pacing speaks through per-moment rolls, and Custom at 0 still allows urgent lines", function()
  local ns, scene = setup()
  ns.Pacing.set("quiet")   -- spell: 15% / 180 s, and a slow refill instead of an overall roll
  local m = add(ns, scene, "t.x", { chance = 100, cooldown = 0 })
  ns.random = function() return 10 end
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1, "inside its own roll, with budget to spend")
  ns.Pacing.set("custom"); ns.Pacing.setChatterRate(0)
  advance(200)
  ns.Store.updateMoment(m.id, { priority = "ambient" })
  for _ = 1, 3 do ns.Moments.fire("t.x", {}) advance(2) end
  ns.Moments.fire("t.x", {})   -- the 3-token burst is spent and nothing refills
  eq(lastOutcome(ns), "chatter")
  ns.Store.updateMoment(m.id, { priority = "urgent" })
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "said", "urgent is never held back, even at a refill of nothing")
end)

test("cooldowns are dropped when the active voice changes", function()
  local ns, scene = setup()
  local home = ns.Store.voice()
  add(ns, scene, "t.x", { cooldown = 600 })
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
  advance(11)
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "cooldown")
  local other = ns.Store.newVoice("Brigand")
  ns.Store.useVoice(other.key)
  ns.Store.useVoice(home.key)
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1, "the cooldown was dropped")
end)

test("the global window is cleared by switching voice", function()
  local ns, scene = setup()
  local home = ns.Store.voice()
  add(ns, scene, "t.x"); add(ns, scene, "t.y")
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
  local other = ns.Store.newVoice("Other")
  ns.Store.useVoice(other.key); ns.Store.useVoice(home.key)
  ns.Moments.fire("t.y", {})
  eq(#sent(), 1)
end)

test("renaming the active voice, adding a voice or importing into it keeps the cooldowns and the window", function()
  local ns, scene = setup()
  add(ns, scene, "t.x", { cooldown = 600 }); add(ns, scene, "t.y")
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
  ns.Store.renameVoice(ns.Store.voice().key, "Renamed")
  ns.Store.newVoice("Spare")
  local plan = assert(ns.Pack.plan(ns.Pack.encode({ kind = "scene", scenes = { { name = "Imported", lines = { { text = "x" } } } }, moments = {} })))
  assert(ns.Pack.apply(plan, "merge"))
  ns.Moments.fire("t.y", {})
  eq(lastOutcome(ns), "global", "the window holds")
  advance(11)
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "cooldown", "the cooldown holds")
  local spare
  for _, v in ipairs(ns.Store.voices()) do if v.name == "Spare" then spare = v end end
  ns.Store.deleteVoice(spare.key)
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "cooldown", "deleting another voice changes nothing")
end)

test("a primed line that expires gives back the moment cooldown and the global window", function()
  local ns, scene = setup()
  ns.Store.setPrimeExpiry(8)   -- the times below count on an 8-second wait
  outdoors(ns)
  local x = add(ns, scene, "t.x", { cooldown = 60 })
  add(ns, scene, "t.y")
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "primed")
  advance(1)
  ns.Moments.fire("t.y", {})
  eq(lastOutcome(ns), "global", "held back while the line waits")
  advance(9)
  eq(ns.Log.entries()[1].outcome, "expired")
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "primed", "the cooldown was given back")
  ns.Prime.flush()
  eq(lastOutcome(ns), "said"); eq(#sent(), 1)
  ns.Moments.fire("t.y", {})
  eq(lastOutcome(ns), "global", "a said line keeps its window")
  advance(30)
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "cooldown", "and its cooldown")
end)

test("an expired line restores an earlier cooldown rather than clearing it", function()
  local ns, scene = setup()
  local x = add(ns, scene, "t.x", { cooldown = 60, icOnly = false })
  ns.Moments.fire("t.x", {})          -- said at once (chat unrestricted)
  eq(#sent(), 1)
  advance(61)
  outdoors(ns)
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "primed")
  ns.Prime.clear()
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "primed", "the earlier, finished cooldown is back: free to speak")
end)

test("the activity log keeps a run of the same blocked outcome as one entry with a count", function()
  local ns, scene = setup()
  local x = add(ns, scene, "t.x", { cooldown = 600 })
  local y = add(ns, scene, "t.y", { cooldown = 600 })
  ns.Moments.fire("t.x", {})
  advance(11)
  for _ = 1, 5 do ns.Moments.fire("t.x", {}); advance(1) end
  local entries = ns.Log.entries()
  eq(#entries, 2)
  eq(entries[1].outcome, "cooldown"); eq(entries[1].count, 5); eq(entries[1].at, MOCK.now() - 1)
  truthy(ns.Log.describe(entries[1]):find("(5 times)", 1, true), ns.Log.describe(entries[1]))
  ns.Moments.fire("t.y", {})   -- another moment: a new entry
  ns.Moments.fire("t.x", {})   -- and x again: a new entry, the run was broken
  eq(#ns.Log.entries(), 4)
  ns.Store.settings().muted = true
  ns.Moments.fire("t.x", {}); ns.Moments.fire("t.x", {})
  eq(#ns.Log.entries(), 5); eq(ns.Log.entries()[1].count, 2)
end)

test("the activity log keeps the newest 200 entries, newest first", function()
  local ns = setup()
  for i = 1, 450 do ns.Log.add({ outcome = "said", text = tostring(i) }) end
  local entries = ns.Log.entries()
  eq(#entries, 200); eq(entries[1].text, "450"); eq(entries[200].text, "251")
  ns.Log.add({ outcome = "said", text = "x", sceneId = 99 })
  eq(ns.Log.latestFor(99).text, "x")
end)

test("every moment's cooldown is kept separately", function()
  local ns, scene = setup()
  local a = add(ns, scene, "t.x", { cooldown = 100 })
  ns.Store.updateMoment(a.id, { filters = { zone = "a" } })
  local b = add(ns, scene, "t.y", { cooldown = 100 })
  ns.Moments.fire("t.x", {})
  advance(11)
  ns.Moments.fire("t.y", {})
  eq(#sent(), 2)
end)

test("a moment that wins its roll ends the event even when its scene is on cooldown", function()
  local ns, scene = setup()
  local other = ns.Store.addScene("Other")
  ns.Store.addLine(other.id, "From the other scene")
  ns.Store.updateScene(scene.id, { cooldown = 100 })
  add(ns, scene, "t.x", { filters = { zone = "a" } })
  local plain = add(ns, other, "t.x")
  ns.Speaker.play(scene, {}, { hardware = true })
  sent()
  advance(20)
  local result = ns.Moments.fire("t.x", {}, function() return true end)
  eq(result.outcome, "cooldown"); eq(result.wait, 80)
  eq(#sent(), 0)
  for _, e in ipairs(ns.Log.entries()) do eq(e.momentId ~= plain.id, true, "the plain moment was not evaluated") end
end)

test("defining a type twice replaces the earlier definition", function()
  local ns = setup()
  local first, second = 0, 0
  ns.Moments.define({ type = "t.dup", family = "spell", label = "A",
    available = function() return true end, start = function() first = first + 1 end })
  ns.Moments.define({ type = "t.dup", family = "combat", label = "B",
    available = function() return true end, start = function() second = second + 1 end })
  local n = 0
  for _, def in ipairs(ns.Moments.types()) do if def.type == "t.dup" then n = n + 1 end end
  eq(n, 1); eq(ns.Moments.def("t.dup").label, "B"); eq(second, 1)
  ns.Moments.define({ type = "t.dup", family = "combat", label = "C",
    available = function() return false end, start = function() end })
  n = 0
  for _, def in ipairs(ns.Moments.types()) do if def.type == "t.dup" then n = n + 1 end end
  eq(n, 0)
end)

test("an unsaid primed line gives back only its own cost, not what was spent in between", function()
  local ns, scene = setup()
  ns.Store.setPrimeExpiry(8)   -- the times below count on an 8-second wait
  outdoors(ns)
  ns.Pacing.setChatterRate(0)   -- the budget never refills: 3 tokens, half a token a line
  WORLD.group = true
  local party = ns.Store.addScene("Party talk")
  ns.Store.addLine(party.id, "Group line")
  ns.Store.updateScene(party.id, { channel = "PARTY" })
  add(ns, scene, "t.x")           -- a say line: held for a key press outdoors
  add(ns, party, "t.y")           -- a party line: sent at once
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "primed")   -- 2.5 left
  advance(3)
  ns.Moments.fire("t.y", {})
  eq(#sent(), 1)                  -- 2 left
  advance(6)                      -- the held line expires: its half token comes back, 2.5
  eq(lastOutcome(ns), "expired")
  local said = 0
  for _ = 1, 8 do
    ns.Moments.fire("t.y", {})
    said = said + #sent()
    advance(3)
  end
  eq(said, 5, "the party line's spend was kept")
  WORLD.group = nil
end)

test("a refund after a voice switch goes nowhere: the new voice keeps its own budget", function()
  local ns, scene = setup()
  outdoors(ns)
  ns.Pacing.setChatterRate(0)
  add(ns, scene, "t.x")
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "primed")
  local other = ns.Store.newVoice("Other")
  ns.Store.useVoice(other.key)    -- drops the held line and starts a full budget
  local otherScene = ns.Store.addScene("Other scene")
  ns.Store.addLine(otherScene.id, "Hi")
  ns.Store.updateScene(otherScene.id, { channel = "PARTY" })
  WORLD.group = true
  add(ns, otherScene, "t.y")
  local said = 0
  for _ = 1, 8 do
    ns.Moments.fire("t.y", {})
    said = said + #sent()
    advance(3)
  end
  eq(said, 6, "a full budget of 3, never more")
  WORLD.group = nil
end)

-- One action, several moments: the more specific type speaks for it, whichever registered first.
local function rivals(ns)
  for _, kind in ipairs({ "social.gesture", "social.emoteAtMe", "self.stealth", "self.shapeshift", "spell.cast" }) do
    ns.Moments.define({ type = kind, group = "test", family = "spell", label = "T_X",
      available = function() return true end, start = function() end })
  end
end

test("a less specific moment fired in the same frame as a more specific one gives way to it", function()
  local ns, scene = setup()
  rivals(ns)
  local wave = ns.Store.addScene("Wave back")
  ns.Store.addLine(wave.id, "Waving back")
  add(ns, scene, "social.emoteAtMe")
  add(ns, wave, "social.gesture")
  -- The generic emote moment's listener runs first, as it is registered first.
  ns.Moments.fire("social.emoteAtMe", {})
  ns.Moments.fire("social.gesture", {})
  local out = sent()
  eq(#out, 1); eq(out[1].text, "Waving back")
  advance(0)
  eq(#sent(), 0, "the emote moment gives way to the gesture")
  -- Later, an emote that is no gesture speaks.
  advance(5)
  ns.Moments.fire("social.emoteAtMe", {})
  advance(0)
  eq(#sent(), 1)
end)

test("held rivals go most specific first: stealth, then form, then the spell", function()
  local ns, scene = setup()
  rivals(ns)
  local s2 = ns.Store.addScene("Form")
  ns.Store.addLine(s2.id, "Form line")
  local s3 = ns.Store.addScene("Spell")
  ns.Store.addLine(s3.id, "Spell line")
  add(ns, s3, "spell.cast")
  add(ns, s2, "self.shapeshift")
  ns.Moments.fire("spell.cast", {})
  eq(#sent(), 0, "the spell waits for the end of the frame: a form moment is on")
  ns.Moments.fire("self.shapeshift", {})
  local out = sent()
  eq(#out, 1); eq(out[1].text, "Form line")
  advance(0)
  eq(#sent(), 0, "the spell gives way to the form")
  -- With a stealth moment on, the form and the spell both wait; held, the form goes first.
  advance(5)
  add(ns, scene, "self.stealth")
  ns.Moments.fire("spell.cast", {})
  ns.Moments.fire("self.shapeshift", {})
  eq(#sent(), 0, "both wait for the end of the frame")
  advance(0)
  out = sent()
  eq(#out, 1); eq(out[1].text, "Form line")
  -- And the stealth moment, when it fires too, takes the action from both.
  advance(5)
  ns.Moments.fire("spell.cast", {})
  ns.Moments.fire("self.shapeshift", {})
  ns.Moments.fire("self.stealth", {})
  out = sent()
  eq(#out, 1); eq(ns.Log.entries()[1].type, "self.stealth")
  advance(0)
  eq(#sent(), 0)
  eq(ns.Log.entries()[1].type, "self.stealth", "the moments that gave way log nothing")
end)

test("a moment with no more specific rival switched on fires at once", function()
  local ns, scene = setup()
  rivals(ns)
  add(ns, scene, "social.emoteAtMe")
  local result = ns.Moments.fire("social.emoteAtMe", {})
  eq(result.outcome, "said")
  eq(#sent(), 1)
end)

----------------------------------------------------------------------------------------------------
-- What a held or scripted line checks again before it is said

local function keyUp()
  for _, f in ipairs(MOCK.frames) do
    if f.scripts.OnKeyUp then f.scripts.OnKeyUp(f, "A") return end
  end
end

test("a held moment line is not said once its scene is deleted before the key press", function()
  local ns, scene = setup()
  outdoors(ns)
  add(ns, scene)
  ns.Moments.fire("t.x", {})
  truthy(ns.Prime.pending(), "held for a key press")
  ns.Store.deleteScene(scene.id)
  keyUp()
  eq(#sent(), 0, "the line of a deleted scene was sent")
  eq(lastOutcome(ns), "expired")
end)

test("a held moment line is not said once its scene is switched off, and the moment's timers go back", function()
  local ns, scene = setup()
  outdoors(ns)
  add(ns, scene)
  ns.Moments.fire("t.x", {})
  truthy(ns.Prime.pending(), "held for a key press")
  ns.Store.updateScene(scene.id, { enabled = false })
  keyUp()
  eq(#sent(), 0, "the line of a switched-off scene was sent")
  eq(lastOutcome(ns), "expired")
  ns.Store.updateScene(scene.id, { enabled = true })
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "primed", "an unsaid line leaves no global window behind")
end)

test("a held moment line is not said once its moment is switched off before the key press", function()
  local ns, scene = setup()
  outdoors(ns)
  local m = add(ns, scene)
  ns.Moments.fire("t.x", {})
  truthy(ns.Prime.pending(), "held for a key press")
  ns.Store.updateMoment(m.id, { enabled = false })
  keyUp()
  eq(#sent(), 0, "the line of a switched-off moment was sent")
  eq(lastOutcome(ns), "expired")
end)

test("a moment's scripted scene stops when its moment is switched off between steps", function()
  local ns, scene = setup()
  ns.Store.updateScene(scene.id, { script = { { wait = 0, text = "One." }, { wait = 2, text = "Two." } } })
  local m = add(ns, scene)
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
  ns.Store.updateMoment(m.id, { enabled = false })
  advance(3)
  eq(#sent(), 0, "the second step of a switched-off moment was said")
end)

test("while a moment's scripted scene plays no moment talks over it, but the wheel and /mum still speak", function()
  local ns, scene = setup()
  local story = ns.Store.addScene("Story")
  ns.Store.updateScene(story.id, { script = { { wait = 0, text = "Once upon a time" },
    { wait = 5, text = "there was a bear" }, { wait = 5, text = "The end" } } })
  add(ns, story, "t.x")
  add(ns, scene, "t.y")
  ns.Moments.fire("t.x", {})
  eq(sent()[1].text, "Once upon a time")
  advance(3)
  ns.Moments.fire("t.y", {})
  eq(lastOutcome(ns), "global", "another moment waits for the script")
  ns.Moments.fire("t.x", {})
  eq(lastOutcome(ns), "global", "the same moment waits for it too")
  eq(#sent(), 0, "nothing was said over the script")
  eq(ns.Speaker.play(ns.Store.scene(scene.id), {}, { hardware = true }), "said", "the wheel is not held back")
  eq(#sent(), 1)
  advance(20)
  local texts = {}
  for _, s in ipairs(sent()) do texts[#texts + 1] = s.text end
  eq(table.concat(texts, " / "), "there was a bear / The end")
  ns.Moments.fire("t.y", {})
  eq(lastOutcome(ns), "said", "once the script is over, moments speak again")
end)

test("the global window counts from a moment's last line said, not from when its script began", function()
  local ns, scene = setup()
  local story = ns.Store.addScene("Story")
  ns.Store.updateScene(story.id, { script = { { wait = 0, text = "Hm." }, { wait = 5, text = "Right." } } })
  add(ns, story, "t.x")
  add(ns, scene, "t.y")
  ns.Moments.fire("t.x", {})
  advance(5)
  eq(#sent(), 2, "both steps said")
  advance(1)
  ns.Moments.fire("t.y", {})
  eq(lastOutcome(ns), "global", "one second after the script's last line is too soon")
  advance(1.5)
  ns.Moments.fire("t.y", {})
  eq(lastOutcome(ns), "said")
end)

test("the where filter: a moment set to dungeons speaks only in one, and wins there over a plain one", function()
  local ns, scene = setup()
  local other = ns.Store.addScene("Delve")
  ns.Store.addLine(other.id, "Into the dark")
  add(ns, scene, "t.y")
  add(ns, other, "t.y", { filters = { where = "dungeon" } })
  MOCK.WORLD.instance = false
  ns.Moments.fire("t.y", {})
  local list = sent()
  eq(#list, 1); truthy(list[1].text ~= "Into the dark", "outside, the plain moment")
  advance(60)
  MOCK.WORLD.instance, MOCK.WORLD.instanceType = true, "party"
  ns.Moments.fire("t.y", {})
  list = sent()
  eq(#list, 1); eq(list[1].text, "Into the dark", "in a dungeon, the dungeon moment first")
  advance(60)
  MOCK.WORLD.instanceType = "raid"
  eq(ns.Moments.whereNow(), "raid")
  MOCK.WORLD.instanceType = "arena"
  eq(ns.Moments.whereNow(), "pvp")
  MOCK.WORLD.instance = false
  eq(ns.Moments.def("t.y").sentence({ where = "raid" }), ns.L.T_Y .. ns.L.MOMENT_WHERE_SUFFIX_RAID)
  eq(ns.Moments.def("t.y").sentence({}), ns.L.T_Y)
end)
