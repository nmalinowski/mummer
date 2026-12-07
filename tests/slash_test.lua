local function setup()
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-TestRealm")
  local scene = ns.Store.addScene("Greeting")
  ns.Store.addLine(scene.id, "Hello there")
  return ns, scene
end

local function slash(text) SlashCmdList.INCHARACTER(text) end

test("both slash words are registered", function()
  setup()
  eq(SLASH_INCHARACTER1, "/incharacter"); eq(SLASH_INCHARACTER2, "/inchar")
  truthy(SlashCmdList.INCHARACTER)
end)

test("no argument says there is no window yet and emits ui.toggle", function()
  local ns = setup()
  local toggled = 0
  ns.Bus.on("ui.toggle", function() toggled = toggled + 1 end)
  slash("")
  eq(toggled, 1)
  eq(printed()[1], ns.L("NO_WINDOW_YET"))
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
  for _, word in ipairs({ "mute", "ooc", "ic", "voice", "log", "test", "export", "import", "pace", "link", "MUTE", " Test " }) do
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

test("mute toggles the setting", function()
  local ns = setup()
  slash("mute"); eq(ns.Store.settings().muted, true); eq(printed()[1], ns.L("SLASH_MUTED"))
  slash("MUTE"); eq(ns.Store.settings().muted, false); eq(printed()[1], ns.L("SLASH_UNMUTED"))
end)

test("ooc and ic set the manual state", function()
  local ns = setup()
  slash("ooc"); eq(ns.Persona.isIC(), false); eq(ns.Store.settings().manualOOC, true)
  slash("ic"); eq(ns.Persona.isIC(), true); eq(ns.Store.settings().manualOOC, false)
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

test("ADDON_LOADED for InCharacter loads the saved data and writes the repaired tables back", function()
  fresh()
  InCharacterDB, InCharacterCharDB = "garbage", 5
  fire("ADDON_LOADED", "SomethingElse")
  eq(InCharacterDB, "garbage")
  fire("ADDON_LOADED", "InCharacter")
  eq(type(InCharacterDB), "table"); eq(type(InCharacterCharDB), "table")
  eq(type(InCharacterDB.voices), "table")
  eq(InCharacterDB.chars["Tester-TestRealm"], "v1")
  local out = printed()
  truthy(#out >= 1, "the repair is reported")
end)

test("the character key falls back to the realm name without spaces", function()
  local ns = fresh()
  GetNormalizedRealmName = nil
  WORLD.realm = "Test Realm"
  fire("ADDON_LOADED", "InCharacter")
  eq(InCharacterDB.chars["Tester-TestRealm"], "v1")
  GetNormalizedRealmName = function() return nil end
  InCharacterDB = nil
  fire("ADDON_LOADED", "InCharacter")
  eq(InCharacterDB.chars["Tester-TestRealm"], "v1")
end)

test("the live saved tables are the ones the store mutates", function()
  local ns = fresh()
  fire("ADDON_LOADED", "InCharacter")
  ns.Store.addScene("Fresh")
  local found = false
  for _, scene in ipairs(InCharacterDB.voices.v1.scenes) do if scene.name == "Fresh" then found = true end end
  truthy(found)
end)
