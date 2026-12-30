-- Wheel suggestions: context tags, scene tags and the ranking of a page's slots.

local function setup()
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-TestRealm")
  return ns
end

local function scene(ns, name, tags)
  local s = ns.Store.addScene(name)
  ns.Store.addLine(s.id, "Hello")
  if tags then ns.Store.updateScene(s.id, { tags = tags }) end
  return s
end

local function place(ns, page, index, s)
  ns.Store.setSlot(page or 1, index, { kind = "scene", id = s.id })
end

local function friendly(name) WORLD.target = { name = name, guid = "Creature-0-2", classification = "normal", hostile = false } end

test("context reads the combat, target, rest, group, mount and death state", function()
  local ns = setup()
  eq(next(ns.Suggest.context()), nil)
  WORLD.combat, WORLD.resting, WORLD.group, WORLD.mounted = true, true, true, true
  friendly("Innkeeper Allison")
  local c = ns.Suggest.context()
  for _, tag in ipairs({ "combat", "rest", "grouped", "mounted", "friendlyTarget", "npcTarget" }) do truthy(c[tag], tag) end
  eq(c.hostileTarget, nil); eq(c.playerTarget, nil); eq(c.dead, nil)
  WORLD.target = { name = "Bob", guid = "Player-1-0002", hostile = true }
  c = ns.Suggest.context()
  truthy(c.playerTarget, "playerTarget"); truthy(c.hostileTarget, "hostileTarget"); eq(c.npcTarget, nil)
  WORLD.target = { name = "Thug", guid = "Creature-0-1", hostile = true }
  truthy(ns.Suggest.context().hostileTarget)
  WORLD.player.dead = true
  truthy(ns.Suggest.context().dead, "dead")
end)

test("sceneTags joins the scene's tags with those of its enabled moments", function()
  local ns = setup()
  local s = scene(ns, "Tavern", { "rest" })
  local m = ns.Store.addMoment("combat.enter", s.id)
  ns.Store.addMoment("target.npc", s.id)
  local tags = ns.Suggest.sceneTags(s)
  truthy(tags.rest and tags.combat and tags.npcTarget, "rest, combat and npcTarget")
  ns.Store.updateMoment(m.id, { enabled = false })
  eq(ns.Suggest.sceneTags(s).combat, nil)
end)

test("a friendly NPC named in a target.npc moment puts that scene first", function()
  local ns = setup()
  local greeting = scene(ns, "Greeting")
  ns.Store.addMoment("target.npc", greeting.id, { name = "innkeeper" })
  local other = scene(ns, "Other", { "friendlyTarget" })
  place(ns, 1, 2, other); place(ns, 1, 5, greeting)
  friendly("Innkeeper Allison")
  local best, second = ns.Suggest.rank(1)
  eq(best, 5); eq(second, 2)
  eq(ns.Suggest.centre(1).id, greeting.id)
  friendly("Blacksmith Bob")
  best = ns.Suggest.rank(1)
  eq(best, 2, "the name no longer holds")
end)

test("in combat a combat scene beats a scene with only friendlyTarget", function()
  local ns = setup()
  local calm = scene(ns, "Calm", { "friendlyTarget" })
  local fight = scene(ns, "Fight", { "combat" })
  place(ns, 1, 1, calm); place(ns, 1, 2, fight)
  friendly("Guard")
  eq(ns.Suggest.rank(1), 1, "out of combat the calm scene is first")
  WORLD.combat = true
  local best, second = ns.Suggest.rank(1)
  eq(best, 2); eq(second, 1)
end)

test("no matching context gives nil, nil and no center", function()
  local ns = setup()
  place(ns, 1, 1, scene(ns, "Calm", { "friendlyTarget" }))
  local best, second = ns.Suggest.rank(1)
  eq(best, nil); eq(second, nil); eq(ns.Suggest.centre(1), nil)
end)

test("resting with a matching target puts Greeting before Tavern", function()
  local ns = setup()
  local tavern = scene(ns, "Tavern", { "rest" })
  local greeting = scene(ns, "Greeting")
  ns.Store.addMoment("target.npc", greeting.id, { name = "innkeeper" })
  place(ns, 1, 1, tavern); place(ns, 1, 2, greeting)
  WORLD.resting = true
  friendly("Innkeeper Allison")
  local best, second = ns.Suggest.rank(1)
  eq(best, 2); eq(second, 1)
end)

test("holds: travel.zone, travel.rest and combat.enter", function()
  local ns = setup()
  local inn, zone, fight = scene(ns, "Inn"), scene(ns, "Zone"), scene(ns, "Fight")
  ns.Store.addMoment("travel.rest", inn.id)
  ns.Store.addMoment("travel.zone", zone.id, { zone = "elwynn" })
  ns.Store.addMoment("combat.enter", fight.id)
  place(ns, 1, 1, inn); place(ns, 1, 2, zone); place(ns, 1, 3, fight)
  WORLD.zone = "Stormwind City"
  eq(ns.Suggest.rank(1), nil)
  WORLD.zone = "Elwynn Forest"
  eq(ns.Suggest.rank(1), 2)
  WORLD.resting = true
  eq(ns.Suggest.rank(1), 1, "resting is first on the tags of its moment too")
  WORLD.resting, WORLD.combat = false, true
  eq(ns.Suggest.rank(1), 3)
  WORLD.zone = "Duskwood"
  WORLD.combat = false
  eq(ns.Suggest.rank(1), nil)
end)

test("disabled scenes and disabled moments contribute nothing, and emotes are never returned", function()
  local ns = setup()
  local s = scene(ns, "Fight")
  local m = ns.Store.addMoment("combat.enter", s.id)
  place(ns, 1, 1, s)
  ns.Store.setSlot(1, 2, { kind = "emote", token = "WAVE" })
  WORLD.combat = true
  eq(ns.Suggest.rank(1), 1)
  ns.Store.updateMoment(m.id, { enabled = false })
  eq(ns.Suggest.rank(1), nil, "a disabled moment adds nothing, so only tags are left and there are none")
  ns.Store.updateMoment(m.id, { enabled = true })
  ns.Store.updateScene(s.id, { enabled = false })
  eq(ns.Suggest.rank(1), nil, "a disabled scene is skipped")
end)

test("pages without enabled scenes skip all context reads", function()
  local ns = setup()
  ns.Suggest.context = function() error("unexpected context read") end
  eq(ns.Suggest.rank(1), nil)
  ns.Store.setSlot(1, 1, { kind = "emote", token = "WAVE" })
  local s = scene(ns, "Rest")
  ns.Store.updateScene(s.id, { enabled = false })
  place(ns, 1, 2, s)
  eq(ns.Suggest.rank(1), nil)
end)

test("rank leaves the slots as they were and ignores out-of-character state", function()
  local ns = setup()
  local a, b = scene(ns, "A", { "combat" }), scene(ns, "B", { "combat" })
  place(ns, 1, 3, a); place(ns, 1, 6, b)
  ns.Store.setSlot(1, 4, { kind = "emote", token = "WAVE" })
  WORLD.combat = true
  local before = {}
  for i = 1, 8 do local s = ns.Store.voice().wheel.pages[1][i]; before[i] = s and (s.id or s.token) or false end
  local best, second = ns.Suggest.rank(1)
  eq(best, 3, "ties go to the lower slot"); eq(second, 6)
  ns.Persona.setManual(true)
  eq(ns.Suggest.rank(1), 3, "out of character changes nothing")
  for i = 1, 8 do local s = ns.Store.voice().wheel.pages[1][i]; eq(s and (s.id or s.token) or false, before[i], "slot " .. i) end
end)

test("rank takes a page table as well as an index and nothing for a missing page", function()
  local ns = setup()
  place(ns, 1, 1, scene(ns, "A", { "combat" }))
  WORLD.combat = true
  eq(ns.Suggest.rank(ns.Store.voice().wheel.pages[1]), 1)
  eq(ns.Suggest.rank(9), nil)
end)

test("target.npc has static tags", function()
  eq(setup().Moments.def("target.npc").tags[1], "npcTarget")
end)

test("context reads a hidden state as no state and raises no error", function()
  local ns = setup()
  local saved = { UnitCanAttack = UnitCanAttack, UnitIsPlayer = UnitIsPlayer, IsResting = IsResting }
  local function hidden() return MOCK.secret() end
  UnitCanAttack, UnitIsPlayer, IsResting = hidden, hidden, hidden
  WORLD.combat = MOCK.secret()
  friendly("Innkeeper Allison")
  MOCK.secretChecks = 0
  local ok, c = pcall(ns.Suggest.context)
  UnitCanAttack, UnitIsPlayer, IsResting = saved.UnitCanAttack, saved.UnitIsPlayer, saved.IsResting
  truthy(ok, tostring(c))
  truthy(MOCK.secretChecks >= 4, "every hidden answer was checked")
  eq(c.combat, nil); eq(c.rest, nil); eq(c.hostileTarget, nil); eq(c.playerTarget, nil)
end)
