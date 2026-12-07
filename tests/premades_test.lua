local function load(class)
  local ns = fresh(true)
  if class then MOCK.WORLD.player.class = class end
  ns.Store.load({}, {}, "Aria-Realm")
  return ns, ns.Store
end

local function sceneNamed(Store, name)
  for _, s in ipairs(Store.voice().scenes) do if s.name == name then return s end end
end

local function knownSpells(ns, token)
  for _, set in ipairs(ns.Data.Classes.enUS[token]) do
    MOCK.WORLD.spells[set.spell] = { name = "Spell" .. set.spell }
  end
end

local function snapshot(voice)
  local out = { #voice.scenes, #voice.moments }
  for _, s in ipairs(voice.scenes) do out[#out + 1] = s.id .. s.name .. #s.lines end
  return table.concat(out, "|")
end

local TOKENS = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK",
  "DRUID", "DEATHKNIGHT", "MONK", "DEMONHUNTER", "EVOKER" }

test("a new character's voice has the four starter scenes", function()
  local ns, Store = load()
  local want = { Greeting = "friendlyTarget", Farewell = false, Combat = "combat", Tavern = "rest" }
  eq(#Store.voice().scenes, 4)
  for name, tag in pairs(want) do
    local scene = sceneNamed(Store, name)
    truthy(scene, name)
    eq(scene.premade, "starter", name)
    if tag then eq(scene.tags[1], tag, name) end
    local enabled = 0
    for _, line in ipairs(scene.lines) do
      if line.enabled then enabled = enabled + 1 end
      truthy(#line.text <= 255, "length")
      for _, token in ipairs(ns.Variables.tokens(line.text)) do
        if token.var then truthy(token.known, "unknown variable " .. token.var) end
      end
    end
    truthy(enabled >= 5, name .. " has " .. enabled)
  end
  eq(sceneNamed(Store, "Combat").channel, "YELL")
  eq(#Store.voice().moments, 0)
end)

test("starter scene names are not reserved", function()
  local ns, Store = load()
  for _, scene in ipairs(Store.voice().scenes) do eq(Store.isReservedName(scene.name), false, scene.name) end
end)

test("every premade line is short and uses no pronoun or honorific variable", function()
  local ns = load()
  local function check(text)
    truthy(#text <= 120, "too long: " .. text)
    for _, token in ipairs(ns.Variables.tokens(text)) do
      if token.var then
        truthy(token.known, "unknown " .. token.var)
        truthy(not token.var:find("they") and not token.var:find("them") and not token.var:find("their")
          and not token.var:find("honorific"), "pronoun " .. token.var)
      end
    end
  end
  for _, scene in ipairs(ns.Data.Starter.enUS) do for _, text in ipairs(scene.lines) do check(text) end end
  for _, sets in pairs(ns.Data.Classes.enUS) do
    for _, set in ipairs(sets) do for _, text in ipairs(set.lines) do check(text) end end
  end
end)

test("every class on any flavour has about three class scenes of five lines", function()
  local ns = load()
  for _, token in ipairs(TOKENS) do
    local sets = ns.Data.Classes.enUS[token]
    truthy(sets, token)
    eq(#sets, 3, token)
    local names = {}
    for _, set in ipairs(sets) do
      eq(type(set.spell), "number", token)
      eq(#set.lines, 5, token .. " " .. set.name)
      truthy(not names[set.name:lower()], "duplicate " .. set.name)
      names[set.name:lower()] = true
      eq(ns.Store.isReservedName(set.name), false, set.name)
    end
  end
end)

test("the class set is off by default and off for a class without scenes", function()
  local ns, Store = load("GOBLIN")
  eq(ns.Premades.hasClassSet(), false)
  ns.Premades.setClassSet(true)
  eq(ns.Premades.hasClassSet(), true)
  eq(#Store.voice().scenes, 4)
end)

test("turning the class set on adds scenes and spell moments, off restores the voice", function()
  local ns, Store = load("MAGE")
  knownSpells(ns, "MAGE")
  local before = snapshot(Store.voice())
  ns.Premades.setClassSet(true)
  eq(ns.Premades.hasClassSet(), true)
  eq(Store.char().classPremades, true)
  local voice = Store.voice()
  eq(#voice.scenes, 7); eq(#voice.moments, 3)
  local set = ns.Data.Classes.enUS.MAGE[1]
  local scene = sceneNamed(Store, set.name)
  eq(scene.premade, "class"); eq(#scene.lines, 5)
  local moment = Store.momentsFor(scene.id)[1]
  eq(moment.type, "spell.cast"); eq(moment.filters.spell, "Spell" .. set.spell)
  eq(moment.chance, 30); eq(moment.cooldown, 60); eq(moment.pinned, false)
  ns.Premades.setClassSet(false)
  eq(ns.Premades.hasClassSet(), false)
  eq(snapshot(voice), before)
end)

test("a spell the client cannot name drops only its scene", function()
  local ns, Store = load("MAGE")
  knownSpells(ns, "MAGE")
  MOCK.WORLD.spells[ns.Data.Classes.enUS.MAGE[2].spell] = nil
  ns.Premades.setClassSet(true)
  eq(#Store.voice().scenes, 6); eq(#Store.voice().moments, 2)
  eq(sceneNamed(Store, ns.Data.Classes.enUS.MAGE[2].name), nil)
end)

test("an edited class scene survives turning the set off", function()
  local ns, Store = load("MAGE")
  knownSpells(ns, "MAGE")
  ns.Premades.setClassSet(true)
  local edited = sceneNamed(Store, ns.Data.Classes.enUS.MAGE[1].name)
  Store.updateLine(edited.id, edited.lines[1].id, { text = "Mine now." })
  eq(edited.premade, nil)
  ns.Premades.setClassSet(false)
  eq(#Store.voice().scenes, 5)
  truthy(sceneNamed(Store, edited.name), "edited scene kept")
  eq(#Store.momentsFor(edited.id), 1)
end)

test("a class scene with an extra moment survives turning the set off", function()
  local ns, Store = load("MAGE")
  knownSpells(ns, "MAGE")
  ns.Premades.setClassSet(true)
  local scene = sceneNamed(Store, ns.Data.Classes.enUS.MAGE[3].name)
  Store.addMoment("combat.enter", scene.id)
  ns.Premades.setClassSet(false)
  truthy(sceneNamed(Store, scene.name), "kept")
  eq(#Store.momentsFor(scene.id), 2)
  eq(#Store.voice().scenes, 5)
end)

test("a name clash skips that scene and installs the rest", function()
  local ns, Store = load("MAGE")
  knownSpells(ns, "MAGE")
  local clash = ns.Data.Classes.enUS.MAGE[1].name
  local own = Store.addScene(clash:upper())
  ns.Premades.setClassSet(true)
  eq(#Store.voice().scenes, 4 + 1 + 2); eq(#Store.voice().moments, 2)
  eq(own.premade, nil)
  ns.Premades.setClassSet(false)
  eq(#Store.voice().scenes, 5)
  truthy(Store.scene(own.id), "own scene kept")
end)

test("turning the set on twice does not duplicate it", function()
  local ns, Store = load("MAGE")
  knownSpells(ns, "MAGE")
  ns.Premades.setClassSet(true); ns.Premades.setClassSet(true)
  eq(#Store.voice().scenes, 7)
end)

test("editing a premade scene or its lines clears its premade field", function()
  local ns, Store = load()
  local function fresh1() local s = sceneNamed(Store, "Greeting"); s.premade = "starter"; return s end
  local s = fresh1(); Store.updateScene(s.id, { cooldown = 5 }); eq(s.premade, nil, "updateScene")
  s = fresh1(); Store.addLine(s.id, "New"); eq(s.premade, nil, "addLine")
  s = fresh1(); Store.addLines(s.id, "a\nb"); eq(s.premade, nil, "addLines")
  s = fresh1(); Store.updateLine(s.id, s.lines[1].id, { enabled = false }); eq(s.premade, nil, "updateLine")
  s = fresh1(); Store.deleteLine(s.id, s.lines[1].id); eq(s.premade, nil, "deleteLine")
  s = fresh1(); Store.moveLine(s.id, s.lines[2].id, 1); eq(s.premade, nil, "moveLine")
  s = fresh1(); Store.updateScene(s.id, { name = "Hello" }); eq(s.premade, nil, "rename")
end)
