local function setup()
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-TestRealm")
  local scene = ns.Store.addScene("Greeting")
  ns.Store.addLine(scene.id, "Hello there")
  return ns, scene
end

local function slash(text) SlashCmdList.MUMMER(text) end

test("both slash words are registered", function()
  setup()
  eq(SLASH_MUMMER1, "/mummer"); eq(SLASH_MUMMER2, "/mum")
  truthy(SlashCmdList.MUMMER)
end)

test("no argument emits ui.toggle, which opens and closes the window", function()
  local ns = setup()
  local toggled = 0
  ns.Bus.on("ui.toggle", function() toggled = toggled + 1 end)
  slash("")
  eq(toggled, 1)
  eq(ns.Window.isOpen(), true)
  slash("")
  eq(ns.Window.isOpen(), false)
  eq(#printed(), 0)
end)

test("a scene name sends its line at once outdoors, ignoring case", function()
  setup()
  slash("Greeting")
  local list = sent()
  eq(#list, 1); eq(list[1].text, "Hello there"); eq(list[1].channel, "SAY")
  slash("gReEtInG")
  eq(#sent(), 1)
end)

test("an unknown scene reports once per 10 seconds", function()
  local ns = setup()
  slash("Nope"); slash("Nope again")
  local out = printed()
  eq(#out, 1); eq(out[1], ns.L("NO_SCENE", "Nope"))
  advance(11)
  slash("Nope")
  eq(#printed(), 1)
end)

test("a scene that cannot speak says why", function()
  local ns, scene = setup()
  ns.Store.updateScene(scene.id, { enabled = false })
  slash("Greeting")
  eq(#sent(), 0)
  eq(printed()[1], ns.Log.describe({ outcome = "disabled", sceneId = scene.id }))
end)

test("reserved words cannot be scene names and run their command instead", function()
  local ns = setup()
  for _, word in ipairs({ "mute", "ooc", "ic", "voice", "log", "test", "export", "import", "pace", "link", "classes", "starters", "MUTE", " Test " }) do
    local scene, err = ns.Store.addScene(word)
    eq(scene, nil, word); eq(err, ns.L("SCENE_NAME_RESERVED"), word)
  end
  local fine = ns.Store.addScene("Other")
  local ok, err = ns.Store.updateScene(fine.id, { name = "Mute" })
  eq(ok, false); eq(err, ns.L("SCENE_NAME_RESERVED"))
  eq(ns.Store.scene(fine.id).name, "Other")
  slash("mute")
  eq(ns.Store.settings().muted, true)
  eq(#sent(), 0)
end)

test("ask, favors and favours stay commands and cannot name a scene", function()
  local ns = setup()
  for _, name in ipairs({ "ask", "favors", "favours", "ASK", "Ask the innkeeper", "Favors the brave", "Favours owed" }) do
    local scene, err = ns.Store.addScene(name)
    eq(scene, nil, name); eq(err, ns.L("SCENE_NAME_RESERVED"), name)
  end
  slash("ask")
  eq(#sent(), 0, "ask does not play a scene")
  eq(printed()[1], ns.L.FAVOUR_ASK_NOBODY)
  slash("favors")
  eq(ns.Window.current(), "favours")
  slash("favours")
  eq(ns.Window.current(), "favours")
end)

test("a scene name whose first word is a command is refused on add and rename", function()
  local ns = setup()
  for _, name in ipairs({ "Test Drive", "mute the bells", "  Pace yourself", "Voice of Reason" }) do
    local scene, err = ns.Store.addScene(name)
    eq(scene, nil, name); eq(err, ns.L("SCENE_NAME_RESERVED"), name)
  end
  local fine = ns.Store.addScene("Other")
  local ok, err = ns.Store.updateScene(fine.id, { name = "Test Drive" })
  eq(ok, false); eq(err, ns.L("SCENE_NAME_RESERVED"))
  eq(ns.Store.scene(fine.id).name, "Other")
  truthy(ns.Store.addScene("Testing the waters"), "a longer first word is fine")
end)

test("a scene on cooldown says so once per 10 seconds", function()
  local ns, scene = setup()
  ns.Store.updateScene(scene.id, { cooldown = 30 })
  slash("Greeting")
  eq(#sent(), 1); eq(#printed(), 0)
  advance(5)
  slash("Greeting")
  eq(#sent(), 0)
  local out = printed()
  eq(#out, 1)
  eq(out[1], ns.Log.describe({ outcome = "cooldown", sceneId = scene.id, wait = 25 }))
  truthy(out[1]:find("25", 1, true), "the seconds left are shown")
  advance(2)
  slash("Greeting")
  eq(#printed(), 0, "throttled")
  advance(10)
  slash("Greeting")
  eq(#printed(), 1)
end)

test("mute toggles the setting", function()
  local ns = setup()
  slash("mute"); eq(ns.Store.settings().muted, true); eq(printed()[1], ns.L("SLASH_MUTED"))
  slash("MUTE"); eq(ns.Store.settings().muted, false); eq(printed()[1], ns.L("SLASH_UNMUTED"))
end)

test("ooc and ic set the manual state", function()
  local ns = setup()
  slash("ooc"); eq(ns.Persona.isIC(), false); eq(ns.Persona.manual(), true)
  slash("ic"); eq(ns.Persona.isIC(), true); eq(ns.Persona.manual(), false)
end)

test("voice switches by name ignoring case and reports an unknown name", function()
  local ns = setup()
  local other = ns.Store.newVoice("Brigand")
  slash("voice brigand")
  eq(ns.Store.voice().key, other.key)
  eq(printed()[1], ns.L("SLASH_VOICE_NOW", "Brigand"))
  slash("voice Nobody")
  eq(ns.Store.voice().key, other.key)
  eq(printed()[1], ns.L("SLASH_VOICE_UNKNOWN", "Nobody"))
  slash("voice")
  truthy(printed()[1]:find("Brigand", 1, true), "usage lists the voices")
end)

test("log prints the last 10 entries newest first", function()
  local ns = setup()
  slash("log"); eq(printed()[1], ns.L("SLASH_LOG_EMPTY"))
  for i = 1, 12 do ns.Log.add({ outcome = "said", sceneId = ns.Store.scene("Greeting").id, text = "t" .. i }) end
  slash("log")
  local out = printed()
  eq(#out, 10)
  truthy(out[1]:find("t12", 1, true)); truthy(out[10]:find("t3", 1, true))
end)

test("test prints one line to the player only and records no chat", function()
  local ns = setup()
  slash("test greeting")
  eq(#sent(), 0)
  local out = printed()
  eq(#out, 1); truthy(out[1]:find("Hello there", 1, true))
  eq(#ns.Log.entries(), 0)
  ns.Store.addScene("Empty")
  slash("test Empty"); eq(printed()[1], ns.L("SLASH_TEST_NOLINES", "Empty"))
  slash("test Missing"); eq(printed()[1], ns.L("NO_SCENE", "Missing"))
end)

test("a command that errors is reported, not thrown", function()
  local ns = setup()
  ns.Speaker.play = function() error("boom") end
  slash("Greeting")
  truthy(printed()[1]:find("boom", 1, true))
end)

test("ADDON_LOADED for Mummer loads the saved data and writes the repaired tables back", function()
  fresh()
  MummerDB, MummerCharDB = "garbage", 5
  fire("ADDON_LOADED", "SomethingElse")
  eq(MummerDB, "garbage")
  fire("ADDON_LOADED", "Mummer")
  eq(type(MummerDB), "table"); eq(type(MummerCharDB), "table")
  eq(type(MummerDB.voices), "table")
  eq(MummerDB.chars["Tester-TestRealm"], "v1")
  local out = printed()
  truthy(#out >= 1, "the repair is reported")
end)

test("the character key falls back to the realm name without spaces", function()
  local ns = fresh()
  GetNormalizedRealmName = nil
  WORLD.realm = "Test Realm"
  fire("ADDON_LOADED", "Mummer")
  eq(MummerDB.chars["Tester-TestRealm"], "v1")
  GetNormalizedRealmName = function() return nil end
  MummerDB = nil
  fire("ADDON_LOADED", "Mummer")
  eq(MummerDB.chars["Tester-TestRealm"], "v1")
end)

test("login (no normalized realm yet) and /reload give one key on hyphenated and spaced realms", function()
  for _, case in ipairs({ { "Azjol-Nerub", "Tester-AzjolNerub" }, { "Area 52", "Tester-Area52" } }) do
    fresh()
    WORLD.realm = case[1]
    local normalised = GetNormalizedRealmName
    GetNormalizedRealmName = function() return nil end   -- not ready at ADDON_LOADED on login
    fire("ADDON_LOADED", "Mummer")
    eq(MummerDB.chars[case[2]], "v1", case[1] .. " at login")
    local saved, savedChar = MummerDB, MummerCharDB
    fresh()
    WORLD.realm = case[1]
    MummerDB, MummerCharDB = saved, savedChar
    fire("ADDON_LOADED", "Mummer")   -- after /reload the normalized name answers
    eq(normalised(), case[2]:sub(8))
    eq(MummerDB.chars[case[2]], "v1", case[1] .. " after reload")
    local count = 0
    for _ in pairs(MummerDB.chars) do count = count + 1 end
    eq(count, 1, "no second character key")
  end
end)

test("the live saved tables are the ones the store mutates", function()
  local ns = fresh()
  fire("ADDON_LOADED", "Mummer")
  ns.Store.addScene("Fresh")
  local found = false
  for _, scene in ipairs(MummerDB.voices.v1.scenes) do if scene.name == "Fresh" then found = true end end
  truthy(found)
end)

test("link links the selected MyRolePlay profile to the active voice and dismiss only unpauses", function()
  local ns = setup()
  SlashCmdList.MUMMER("link")
  eq(printed()[1], ns.L("SLASH_LINK_NO_PROFILE"))
  ns.Persona.setProvider({ myProfile = function() return "Knight" end })
  ns.Moments.setPaused(true)
  SlashCmdList.MUMMER("link")
  eq(ns.Store.voiceForProfile("Knight"), ns.Store.voice().key)
  eq(ns.Moments.paused(), false)
  eq(printed()[1], ns.L("SLASH_LINK_DONE", "Knight", ns.Store.voice().name))
  ns.Moments.setPaused(true)
  ns.Persona.setProvider({ myProfile = function() return "Rogue" end })
  SlashCmdList.MUMMER("link dismiss")
  eq(ns.Moments.paused(), false)
  eq(ns.Store.voiceForProfile("Rogue"), nil)
  printed()
  SlashCmdList.MUMMER("link nonsense")
  eq(printed()[1], ns.L("SLASH_LINK_USAGE"))
end)

test("/mum classes reports, turns the class set on and off, and says when there is none", function()
  local ns = fresh(true)
  MOCK.WORLD.player.class = "MAGE"
  ns.Store.load({}, {}, "Aria-TestRealm")
  for _, set in ipairs(ns.Data.Classes.enUS.MAGE) do MOCK.WORLD.spells[set.spell] = { name = "S" .. set.spell } end
  printed()
  slash("classes"); eq(printed()[1], ns.L("SLASH_CLASSES_IS_OFF"))
  slash("classes on"); eq(printed()[1], ns.L("SLASH_CLASSES_ON"))
  eq(ns.Premades.hasClassSet(), true)
  slash("classes"); eq(printed()[1], ns.L("SLASH_CLASSES_IS_ON"))
  slash("classes off"); eq(printed()[1], ns.L("SLASH_CLASSES_OFF"))
  eq(ns.Premades.hasClassSet(), false)
  MOCK.WORLD.player.class = "GOBLIN"
  slash("classes on"); eq(printed()[1], ns.L("SLASH_CLASSES_NONE"))
  eq(ns.Premades.hasClassSet(), false)
end)

test("/mum classes on says so when no scene could be added", function()
  local ns = fresh(true)
  MOCK.WORLD.player.class = "MAGE"
  ns.Store.load({}, {}, "Aria-TestRealm")
  printed()
  slash("classes on"); eq(printed()[1], ns.L("SLASH_CLASSES_NOTHING"))
end)

test("/mum wait is no longer a command: a scene may be called wait and /mum wait says it", function()
  local ns = setup()
  local scene = ns.Store.addScene("wait")
  truthy(scene, "not a reserved name")
  ns.Store.addLine(scene.id, "One moment")
  slash("wait")
  local list = sent()
  eq(#list, 1); eq(list[1].text, "One moment"); eq(list[1].channel, "SAY")
end)

test("an error in the starter set on first install is reported and the saved data is still kept", function()
  local ns = fresh()
  ns.Premades = { installStarter = function() error("starter boom") end }
  local loaded = 0
  ns.Bus.on("store.loaded", function() loaded = loaded + 1 end)
  MummerDB, MummerCharDB = nil, nil
  fire("ADDON_LOADED", "Mummer")
  eq(type(MummerDB), "table", "the saved table is set")
  eq(type(MummerCharDB), "table")
  eq(MummerDB.chars["Tester-TestRealm"], "v1")
  eq(loaded, 1, "what waited for the saved data still goes on")
  local reported = false
  for _, line in ipairs(printed()) do if line:find("starter boom", 1, true) then reported = true end end
  truthy(reported, "the error is reported")
end)

test("/mum starters adds the starter scenes the voice lacks, and says when there are none", function()
  local ns = fresh(true)
  ns.Store.load({}, {}, "Aria-TestRealm")
  local critter = ns.Store.scene("Critter")
  for _, m in ipairs(ns.Store.momentsFor(critter.id)) do ns.Store.deleteMoment(m.id) end
  ns.Store.deleteScene(critter.id)
  slash("starters"); eq(printed()[1], ns.L("SLASH_STARTERS_ADDED", 1))
  truthy(ns.Store.scene("Critter"))
  slash("starters"); eq(printed()[1], ns.L("SLASH_STARTERS_NONE"))
end)

test("/mum <scene> is logged in the Activity view as the wheel's lines are", function()
  local ns, scene = setup()
  slash("Greeting")
  local entries = ns.Log.entries()
  eq(#entries, 1); eq(entries[1].outcome, "said"); eq(entries[1].sceneId, scene.id)
  ns.Store.updateScene(scene.id, { cooldown = 60 })
  advance(1)
  slash("Greeting")
  entries = ns.Log.entries()
  eq(#entries, 2); eq(entries[1].outcome, "cooldown", "newest first")
end)

test("Slash.testScene works even when ScenePage is not loaded", function()
  local ns, scene = setup()
  local saved = ns.ScenePage
  ns.ScenePage = nil
  printed()
  ns.Slash.testScene(scene)
  ns.ScenePage = saved
  truthy(#printed() == 1)
end)
