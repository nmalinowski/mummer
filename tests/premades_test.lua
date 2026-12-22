local function load(class)
  local ns = fresh(true)
  if class then MOCK.WORLD.player.class = class end
  MOCK.WORLD.player.race = "NonexistentRace"   -- no race scenes unless a test asks for them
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

test("a new character's voice has the eight starter scenes", function()
  local ns, Store = load()
  local want = { Greeting = "friendlyTarget", Farewell = false, Combat = "combat", Tavern = "rest", ["Local lore"] = "rest", Quirks = false, Critter = false, Corpse = false }
  eq(#Store.voice().scenes, 8)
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
    truthy(enabled >= (name == "Local lore" and 1 or 5), name .. " has " .. enabled)
  end
  eq(sceneNamed(Store, "Combat").channel, "YELL")
  -- The critter and corpse scenes come with their target moments; the others with none.
  eq(#Store.voice().moments, 2)
  for _, pair in ipairs({ { "Critter", "critter" }, { "Corpse", "dead" } }) do
    local scene = sceneNamed(Store, pair[1])
    eq(scene.channel, "EMOTE")
    local moments = Store.momentsFor(scene.id)
    eq(#moments, 1); eq(moments[1].type, "target.npc"); eq(moments[1].filters.kind, pair[2])
  end
end)

test("a voice made before a starter scene shipped can add the missing ones, once", function()
  local ns, Store = load()
  local critter = sceneNamed(Store, "Critter")
  for _, m in ipairs(Store.momentsFor(critter.id)) do Store.deleteMoment(m.id) end
  Store.deleteScene(critter.id)
  local greeting = sceneNamed(Store, "Greeting")
  Store.updateScene(greeting.id, { channel = "SAY" })
  eq(ns.Premades.addMissingStarters(), 1)
  truthy(sceneNamed(Store, "Critter"))
  eq(#Store.momentsFor(sceneNamed(Store, "Critter").id), 1)
  eq(ns.Premades.addMissingStarters(), 0, "nothing more to add")
end)

test("the default human's home scene installs with the starters, its racial only with its spell known", function()
  local ns2 = fresh(true)
  MOCK.WORLD.player.race = "Human"
  ns2.Store.load({}, {}, "Aria-Realm")
  truthy(sceneNamed(ns2.Store, "Human Lands"))
  eq(sceneNamed(ns2.Store, "Perception"), nil, "the racial spell is unknown to this client mock")
end)

test("a new voice gains its race's home and racial scenes, five lines each with moments", function()
  local ns = fresh(true)
  MOCK.WORLD.player.race = "Troll"
  MOCK.WORLD.spells[20554] = { name = "Berserking" }
  ns.Store.load({}, {}, "Aria-Realm")
  local home = sceneNamed(ns.Store, "Darkspear Ways")
  truthy(home, "the home scene")
  eq(home.premade, "race"); eq(#home.lines, 5)
  local racial = sceneNamed(ns.Store, "Berserking")
  truthy(racial, "the racial scene"); eq(#racial.lines, 5)
  local byType = {}
  for _, m in ipairs(ns.Store.voice().moments) do byType[m.type] = m end
  eq(byType["travel.zone"].filters.zone, "Durotar")
  eq(byType["spell.cast"].filters.spell, "Berserking")
end)

test("a new voice gains a fused race-and-class scene and its class set pre-installed", function()
  local ns = fresh(true)
  MOCK.WORLD.player.race = "Troll"
  MOCK.WORLD.player.class = "PRIEST"
  MOCK.WORLD.player.classLocal = "Priest"
  for _, set in ipairs(ns.Data.Classes.enUS.PRIEST) do MOCK.WORLD.spells[set.spell] = { name = "Spell" .. set.spell } end
  MOCK.WORLD.spells[20554] = { name = "Berserking" }
  ns.Store.load({}, {}, "Aria-Realm")
  local combo = sceneNamed(ns.Store, "Darkspear Priest")
  truthy(combo, "the fused scene")
  eq(#combo.lines, 5)
  for _, line in ipairs(combo.lines) do
    truthy(not line.text:find("{class}", 1, true), "the class placeholder was replaced: " .. line.text)
    truthy(line.text:find("Priest", 1, true), "the class is named: " .. line.text)
  end
  eq(ns.Premades.hasClassSet(), true, "the class set comes with the voice now")
  local login
  for _, m in ipairs(ns.Store.voice().moments) do if m.type == "self.login" then login = m end end
  truthy(login and login.sceneId == combo.id, "the combo scene plays on login")
end)

test("an unknown race installs no race scenes", function()
  local ns = fresh(true)
  MOCK.WORLD.player.race = "Gnoll"
  ns.Store.load({}, {}, "Aria-Realm")
  eq(#ns.Store.voice().scenes, 8)
  eq(#ns.Store.voice().moments, 2)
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
  for _, sets in pairs(ns.Data.Races.enUS) do
    for _, set in ipairs(sets) do for _, text in ipairs(set.lines) do check(text) end end
  end
end)

test("every class on any flavour has about three class scenes of five lines", function()
  local ns = load()
  for _, token in ipairs(TOKENS) do
    local sets = ns.Data.Classes.enUS[token]
    truthy(sets, token)
    -- Three, and a fourth that thanks whoever you buff back where the class has a buff for others.
    truthy(#sets == 3 or (#sets == 4 and sets[4].moment and sets[4].moment.type == "social.buffedBack"), token)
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

test("a class without scenes installs nothing and the class set stays off", function()
  local ns, Store = load("GOBLIN")
  eq(ns.Premades.hasClassSet(), false)
  eq(ns.Premades.classAvailable(), false)
  eq(ns.Premades.setClassSet(true), false)
  eq(ns.Premades.hasClassSet(), false)
  eq(#Store.voice().scenes, 8)
end)

test("turning the class set on adds scenes and spell moments, off restores the voice", function()
  local ns, Store = load("MAGE")
  knownSpells(ns, "MAGE")
  local before = snapshot(Store.voice())
  ns.Premades.setClassSet(true)
  eq(ns.Premades.hasClassSet(), true)
  local voice = Store.voice()
  eq(#voice.scenes, 12); eq(#voice.moments, 6)   -- three scenes on spells, and one for buffing back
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
  eq(#Store.voice().scenes, 11); eq(#Store.voice().moments, 5)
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
  eq(#Store.voice().scenes, 9)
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
  eq(#Store.voice().scenes, 9)
end)

test("a name clash skips that scene and installs the rest", function()
  local ns, Store = load("MAGE")
  knownSpells(ns, "MAGE")
  local clash = ns.Data.Classes.enUS.MAGE[1].name
  local own = Store.addScene(clash:upper())
  ns.Premades.setClassSet(true)
  eq(#Store.voice().scenes, 12); eq(#Store.voice().moments, 5)
  eq(own.premade, nil)
  ns.Premades.setClassSet(false)
  eq(#Store.voice().scenes, 9)
  truthy(Store.scene(own.id), "own scene kept")
end)

test("turning the set on twice does not duplicate it", function()
  local ns, Store = load("MAGE")
  knownSpells(ns, "MAGE")
  ns.Premades.setClassSet(true); ns.Premades.setClassSet(true)
  eq(#Store.voice().scenes, 12)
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

test("the class set belongs to the voice it was added to", function()
  local ns, Store = load("MAGE")
  knownSpells(ns, "MAGE")
  ns.Premades.setClassSet(true)
  local first = Store.voice().key
  local other = Store.newVoice("Other")
  Store.useVoice(other.key)
  eq(ns.Premades.hasClassSet(), false)
  ns.Premades.setClassSet(false)   -- nothing to remove here, and nothing removed from the first voice
  Store.useVoice(first)
  eq(ns.Premades.hasClassSet(), true); eq(#Store.voice().scenes, 12)
  Store.useVoice(other.key)
  ns.Premades.setClassSet(true)
  eq(ns.Premades.hasClassSet(), true); eq(#Store.voice().scenes, 4)
  Store.useVoice(first)
  ns.Premades.setClassSet(false)
  eq(ns.Premades.hasClassSet(), false); eq(#Store.voice().scenes, 8)
  Store.useVoice(other.key)
  eq(ns.Premades.hasClassSet(), true)
end)

test("an edited class moment keeps its scene when the set is turned off", function()
  local ns, Store = load("MAGE")
  knownSpells(ns, "MAGE")
  ns.Premades.setClassSet(true)
  local scene = sceneNamed(Store, ns.Data.Classes.enUS.MAGE[1].name)
  local moment = Store.momentsFor(scene.id)[1]
  Store.updateMoment(moment.id, { chance = 90 })
  eq(scene.premade, nil)
  ns.Premades.setClassSet(false)
  truthy(sceneNamed(Store, scene.name), "kept")
  eq(Store.momentsFor(scene.id)[1].chance, 90)
  eq(#Store.voice().scenes, 9)
end)

test("a class scene kept for an added moment becomes the player's own", function()
  local ns, Store = load("MAGE")
  knownSpells(ns, "MAGE")
  ns.Premades.setClassSet(true)
  local scene = sceneNamed(Store, ns.Data.Classes.enUS.MAGE[3].name)
  Store.addMoment("combat.enter", scene.id)
  ns.Premades.setClassSet(false)
  eq(scene.premade, nil); eq(ns.Premades.hasClassSet(), false)
end)

test("loading the same character again does not add the starter scenes again", function()
  local ns = fresh(true)
  local db, charDb = {}, {}
  ns.Store.load(db, charDb, "Aria-Realm")
  ns.Store.load(db, charDb, "Aria-Realm")
  eq(#ns.Store.voice().scenes, 10, "eight starters, the human home scene and the fused combo, installed once")
end)

test("class lines for self-cast spells do not name a target", function()
  local ns = load()
  local selfCast = { PRIEST = true, DRUID = true, MONK = true, ROGUE = true, DEMONHUNTER = true, DEATHKNIGHT = true }
  for token, sets in pairs(ns.Data.Classes.enUS) do
    for _, set in ipairs(sets) do
      -- A buff back scene names whoever you returned the favour to.
      if selfCast[token] and set.spell ~= 49576 and not set.moment then
        for _, text in ipairs(set.lines) do truthy(not text:find("{target"), set.name .. ": " .. text) end
      end
    end
  end
end)

-- Races: home ground names, known racials, tokens and gender-neutral lines ---------------------------

local function raceVoice(race, setup)
  local ns = fresh(true)
  MOCK.WORLD.player.race = race
  if setup then setup(ns) end
  ns.Store.load({}, {}, "Aria-Realm")
  return ns
end

local function momentFor(ns, scene)
  return scene and ns.Store.momentsFor(scene.id)[1]
end

test("a home ground takes the client's own name for its map, by the numbering the client uses", function()
  for flavor, id in pairs({ retail = 1, mop = 1, era = 1411, wrath = 1411 }) do
    MOCK.flavor = flavor
    local asked
    MOCK.globals = { C_Map = { GetMapInfo = function(mapId) asked = mapId; return { name = "Durotar (local)" } end } }
    local ns = raceVoice("Orc")
    local home = sceneNamed(ns.Store, "Orcish Ground")
    truthy(home, flavor)
    eq(momentFor(ns, home).filters.zone, "Durotar (local)", flavor)
    eq(asked, id, flavor)
  end
end)

test("a home ground keeps its English name where the client cannot name the map", function()
  MOCK.flavor = "forever"
  MOCK.globals = { C_Map = { GetMapInfo = function() return { name = "Wrong" } end } }
  local ns = raceVoice("Orc")
  eq(momentFor(ns, sceneNamed(ns.Store, "Orcish Ground")).filters.zone, "Durotar")
  MOCK.flavor = "retail"
  MOCK.globals = nil
  ns = raceVoice("Orc")
  eq(momentFor(ns, sceneNamed(ns.Store, "Orcish Ground")).filters.zone, "Durotar", "no C_Map")
end)

test("every home ground gives a zone and, where it gives map ids, numbers", function()
  local ns = load()
  for token, sets in pairs(ns.Data.Races.enUS) do
    for _, set in ipairs(sets) do
      if set.moment and set.moment.type == "travel.zone" then
        eq(type(set.moment.filters.zone), "string", token)
        for numbering, id in pairs(set.moment.map or {}) do
          truthy(numbering == "modern" or numbering == "classic", token .. " " .. numbering)
          eq(type(id), "number", token)
        end
      end
    end
  end
end)

test("a racial scene installs only where the player knows one of its spells", function()
  local ns = raceVoice("Troll", function()
    MOCK.WORLD.spells[26297] = { name = "Berserking" }
    MOCK.WORLD.spells[20554] = { name = "Berserking" }
    IsPlayerSpell = function() return false end
  end)
  eq(sceneNamed(ns.Store, "Berserking"), nil, "known to the client but not to the player")
  ns = raceVoice("Troll", function()
    MOCK.WORLD.spells[26297] = { name = "Berserking" }
    MOCK.WORLD.spells[20554] = { name = "Berserking (mana)" }
    IsPlayerSpell = function(id) return id == 20554 end
  end)
  local racial = sceneNamed(ns.Store, "Berserking")
  truthy(racial, "the player knows one of its ids")
  eq(momentFor(ns, racial).filters.spell, "Berserking (mana)")
  IsPlayerSpell = nil
end)

test("before PLAYER_LOGIN the racial waits for the spellbook; the home ground does not", function()
  local loggedIn = false
  local ns = raceVoice("Troll", function()
    MOCK.WORLD.spells[26297] = { name = "Berserking" }
    IsLoggedIn = function() return loggedIn end
    IsPlayerSpell = function(id) return loggedIn and id == 26297 end
  end)
  truthy(sceneNamed(ns.Store, "Darkspear Ways"), "the home ground is there at once")
  eq(sceneNamed(ns.Store, "Berserking"), nil, "the spellbook is not asked before login")
  loggedIn = true
  fire("PLAYER_LOGIN")
  local racial = sceneNamed(ns.Store, "Berserking")
  truthy(racial, "installed once the player is in the world")
  eq(racial.premade, "race")
  eq(momentFor(ns, racial).filters.spell, "Berserking")
  fire("PLAYER_LOGIN")
  local count = 0
  for _, s in ipairs(ns.Store.voice().scenes) do if s.name == "Berserking" then count = count + 1 end end
  eq(count, 1, "installed once")
  IsLoggedIn, IsPlayerSpell = nil, nil
end)

test("racial spell ids are the ones the races actually have", function()
  local ns = load()
  local function ids(token, name)
    for _, set in ipairs(ns.Data.Races.enUS[token]) do
      if set.name == name then return type(set.spell) == "table" and set.spell or { set.spell } end
    end
  end
  eq(ids("Nightborne", "Arcane Pulse")[1], 260364)
  eq(ids("LightforgedDraenei", "Light's Judgment")[1], 255647)
  eq(ids("Pandaren", "Quaking Palm")[1], 107079)
  eq(ids("HighmountainTauren", "Bull Rush")[1], 255654)
  eq(ids("Troll", "Berserking")[1], 26297)
  eq(ids("NightElf", "Shadowmeld")[1], 58984)
  eq(ids("DarkIronDwarf", "Fireblood")[1], 265221)
  eq(ids("Vulpera", "Bag of Tricks")[1], 312411)
  eq(ids("Haranir", "Thorn Bloom")[1], 1237885)
end)

test("Earthen read as EarthenDwarf, and the older Earthen token still works", function()
  for _, token in ipairs({ "EarthenDwarf", "Earthen" }) do
    local ns = raceVoice(token)
    truthy(sceneNamed(ns.Store, "Isle of Dorn"), token)
    truthy(sceneNamed(ns.Store, "Earthen Warrior"), token .. " combo")
  end
end)

test("Dark Iron dwarves, vulpera and haranir get a home ground, a racial and a combo", function()
  local want = {
    DarkIronDwarf = { home = "Shadowforge Kin", racial = "Fireblood", spell = 265221, combo = "Dark Iron Warrior" },
    Vulpera = { home = "Vol'dun Caravans", racial = "Bag of Tricks", spell = 312411, combo = "Vulpera Warrior" },
    Haranir = { home = "Harandar Roots", racial = "Thorn Bloom", spell = 1237885, combo = "Haranir Warrior" },
  }
  for token, w in pairs(want) do
    local ns = raceVoice(token, function() MOCK.WORLD.spells[w.spell] = { name = w.racial } end)
    local home = sceneNamed(ns.Store, w.home)
    truthy(home, token .. " home"); eq(#home.lines, 5, token)
    eq(momentFor(ns, home).type, "travel.zone", token)
    local racial = sceneNamed(ns.Store, w.racial)
    truthy(racial, token .. " racial"); eq(#racial.lines, 5, token)
    eq(momentFor(ns, racial).filters.spell, w.racial, token)
    local combo = sceneNamed(ns.Store, w.combo)
    truthy(combo, token .. " combo"); eq(#combo.lines, 5, token)
  end
end)

test("every race with scenes also has a combo, and every combo a race", function()
  local ns = load()
  for token in pairs(ns.Data.Races.enUS) do truthy(ns.Data.Combos.enUS.races[token], "combo for " .. token) end
  for token in pairs(ns.Data.Combos.enUS.races) do truthy(ns.Data.Races.enUS[token], "race for " .. token) end
end)

test("race and combo lines name no gender for the speaker", function()
  local ns = load()
  local words = { "he", "his", "him", "himself", "she", "her", "hers", "herself" }
  local function check(where, text)
    local lowered = " " .. text:lower():gsub("[^%a']", " ") .. " "
    for _, word in ipairs(words) do truthy(not lowered:find(" " .. word .. " ", 1, true), where .. ": " .. text) end
  end
  for token, sets in pairs(ns.Data.Races.enUS) do
    for _, set in ipairs(sets) do
      for _, text in ipairs(set.lines) do
        -- quoted speech is the character's own words, which may speak of someone else
        check(token, (text:gsub('".-"', "")))
      end
    end
  end
  for token, combo in pairs(ns.Data.Combos.enUS.races) do
    for _, text in ipairs(combo.lines) do check(token, text) end
  end
end)

test("Haranir also installs under the Harronir token the client files name the race by", function()
  local ns = raceVoice("Harronir", function() MOCK.WORLD.spells[1237885] = { name = "Thorn Bloom" } end)
  truthy(sceneNamed(ns.Store, "Harandar Roots"), "home ground")
  truthy(sceneNamed(ns.Store, "Thorn Bloom"), "racial")
  truthy(sceneNamed(ns.Store, "Haranir Warrior"), "combo")
end)

test("every home ground of a playable race names its map by id, so it matches in any game language", function()
  local ns = load()
  local unmapped = {}
  for token, sets in pairs(ns.Data.Races.enUS) do
    for _, set in ipairs(sets) do
      if set.moment and set.moment.type == "travel.zone" and not (set.moment.map and set.moment.map.modern)
        and token ~= "Skyborne" then
        unmapped[#unmapped + 1] = token
      end
    end
  end
  table.sort(unmapped)
  eq(table.concat(unmapped, ","), "")
  local function home(token)
    for _, set in ipairs(ns.Data.Races.enUS[token]) do
      if set.moment and set.moment.type == "travel.zone" then return set.moment.map end
    end
  end
  eq(home("Pandaren").modern, 378)
  eq(home("VoidElf").modern, 971)
end)
