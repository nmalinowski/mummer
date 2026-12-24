-- Drunk and hurt speech (Condition, Dialect.affect) and lines a pet says (the "My pet" channel).

local function setup(opts)
  opts = opts or {}
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  ns.random = function() return 1 end   -- every roll comes up, and the first choice is taken
  local scene = ns.Store.addScene("Greeting")
  ns.Store.updateScene(scene.id, { channel = opts.channel or "SAY" })
  for _, text in ipairs(opts.lines or { "Yes sir" }) do ns.Store.addLine(scene.id, text) end
  if opts.voice then ns.Store.updateVoice(ns.Store.voice().key, opts.voice) end
  return ns, ns.Store.scene(scene.id)
end

----------------------------------------------------------------------------------------------------
-- The effects themselves
----------------------------------------------------------------------------------------------------

test("drunk speech slurs every s, drags a vowel and hiccups, and leaves names and links alone", function()
  local ns = setup()
  local link = "|cff00ff00|Hitem:1|h[Glass]|h|r"
  eq(ns.Dialect.affect("Yes, Thrall said this is " .. link .. " so silly.", "drunk", nil),
    "Yeeesh, Thrall *hic* shaid thish ish " .. link .. " sho shilly.")
end)

test("smashed speech trails off, and a shouted word slurs in capitals", function()
  local ns = setup()
  eq(ns.Dialect.affect("Stop it.", "smashed", nil), "Shtooop *hic* it...")
  eq(ns.Dialect.affect("STOP", "smashed", nil), "SHTOOOP *hic*")
end)

test("tipsy speech slurs only some of the time", function()
  local ns = setup()
  ns.random = function() return 100 end   -- no roll comes up
  eq(ns.Dialect.affect("Yes sir", "tipsy", nil), "Yes sir")
end)

test("a badly hurt line pauses twice, stammers and trails off; a hurt one pauses once", function()
  local ns = setup()
  eq(ns.Dialect.affect("I need help now.", nil, "badly"), "I-I... need... help now...")
  eq(ns.Dialect.affect("I need help now.", nil, "hurt"), "I-I... need help now.")
end)

test("no effect, a command or an empty line comes back as it was", function()
  local ns = setup()
  eq(ns.Dialect.affect("Yes sir", nil, nil), "Yes sir")
  eq(ns.Dialect.affect(".gm on", "smashed", "badly"), ".gm on")
  eq(ns.Dialect.affect("", "drunk", nil), "")
end)

----------------------------------------------------------------------------------------------------
-- How drunk and how hurt
----------------------------------------------------------------------------------------------------

test("the drunk stage follows the game's messages, sobers up and wears off after twenty minutes", function()
  local ns = setup()
  eq(ns.Condition.drunk(), nil)
  fire("CHAT_MSG_SYSTEM", "You feel tipsy.")
  eq(ns.Condition.drunk(), "tipsy")
  fire("CHAT_MSG_SYSTEM", "You feel completely smashed.")
  eq(ns.Condition.drunk(), "smashed")
  fire("CHAT_MSG_SYSTEM", "You feel sober again.")
  eq(ns.Condition.drunk(), nil)
  fire("CHAT_MSG_SYSTEM", "You feel drunk.")
  fire("CHAT_MSG_SYSTEM", "Someone else's message.")
  eq(ns.Condition.drunk(), "drunk")
  advance(19 * 60)
  eq(ns.Condition.drunk(), "drunk")
  advance(2 * 60)
  eq(ns.Condition.drunk(), nil, "heard of no more in twenty minutes")
end)

test("hurt below a third of health, badly below a sixth, the game's warning when health is hidden", function()
  local ns = setup()
  WORLD.player.health, WORLD.player.healthMax = 50, 100
  eq(ns.Condition.wound(), nil)
  WORLD.player.health = 30
  eq(ns.Condition.wound(), "hurt")
  WORLD.player.health = 10
  eq(ns.Condition.wound(), "badly")
  WORLD.player.health = 0
  eq(ns.Condition.wound(), nil, "the dead say nothing of wounds")
  WORLD.player.health, WORLD.player.ghost = 1, true
  eq(ns.Condition.wound(), nil, "nor does a ghost, at 1 health")
  WORLD.player.ghost = nil
  -- Retail hides health in combat: the red screen edge is all there is to go on.
  WORLD.player.health = 50
  WORLD.combat = true
  eq(ns.Condition.wound(), nil)
  WORLD.lowHealth = true
  eq(ns.Condition.wound(), "hurt")
end)

----------------------------------------------------------------------------------------------------
-- In a voice's lines
----------------------------------------------------------------------------------------------------

test("a voice slurs its lines only while drunk, and only when it asks to", function()
  local ns, scene = setup({ lines = { "Yes sir" } })
  fire("CHAT_MSG_SYSTEM", "You feel drunk.")
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "said")
  eq(sent()[1].text, "Yes sir", "off by default")
  ns.Store.updateVoice(ns.Store.voice().key, { speechDrunk = true })
  ns.Speaker.play(scene, {}, { hardware = true })
  eq(sent()[1].text, "Yeeesh *hic* shir")
  fire("CHAT_MSG_SYSTEM", "You feel sober again.")
  ns.Speaker.play(scene, {}, { hardware = true })
  eq(sent()[1].text, "Yes sir")
end)

test("a drunk emote slurs only its quoted speech, and an unhurt voice does not falter", function()
  local ns, scene = setup({ channel = "EMOTE", lines = { 'raises a glass. "Cheers, friends."' },
    voice = { speechDrunk = true, speechHurt = true } })
  WORLD.player.health, WORLD.player.healthMax = 90, 100
  fire("CHAT_MSG_SYSTEM", "You feel drunk.")
  ns.Speaker.play(scene, {}, { hardware = true })
  local list = sent()
  eq(list[1].channel, "EMOTE")
  eq(list[1].text, 'raises a glass. "Cheeeersh, friendsh."')
end)

test("the two switches are kept with the voice, copied with it and carried in an export", function()
  local ns = setup({ voice = { speechDrunk = true, speechHurt = true } })
  local voice = ns.Store.voice()
  eq(voice.speechDrunk, true); eq(voice.speechHurt, true)
  ns.Store.updateVoice(voice.key, { speechHurt = "yes" })
  eq(ns.Store.voice().speechHurt, true, "only a true or false changes it")
  local copy = ns.Store.duplicateVoice(voice.key, "Copy")
  eq(copy.speechDrunk, true); eq(copy.speechHurt, true)
  local text = assert(ns.Pack.exportVoice(voice.key))
  local ns2 = fresh()
  ns2.Store.load({}, {}, "B-TestRealm")
  eq(ns2.Store.voice().speechDrunk, false, "a new voice starts with both off")
  truthy(ns2.Pack.apply(ns2.Pack.plan(text), "newVoice"))
  local imported
  for _, v in ipairs(ns2.Store.voices()) do if v.speechDrunk then imported = v end end
  truthy(imported, "the voice arrived with its switch")
  eq(imported.speechHurt, true)
end)

----------------------------------------------------------------------------------------------------
-- Lines a pet says
----------------------------------------------------------------------------------------------------

test("a pet scene's line goes out as an emote after the pet's name, with no accent, slur or wound", function()
  local ns, scene = setup({ channel = "PET", lines = { 'growls. "Back off, stranger."' },
    voice = { dialect = "troll", speechDrunk = true, speechHurt = true } })
  WORLD.pet = { name = "Fang", guid = "Pet-1-0001" }
  fire("CHAT_MSG_SYSTEM", "You feel completely smashed.")
  WORLD.player.health = 5
  eq(ns.Speaker.channelFor(scene), "EMOTE")
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "said")
  local list = sent()
  eq(#list, 1)
  eq(list[1].channel, "EMOTE")
  eq(list[1].text, "'s Fang growls. \"Back off, stranger.\"")
end)

test("a pet line that is speech alone says it, and the pet's name is a variable", function()
  local ns, scene = setup({ channel = "PET", lines = { '"Treats?"' } })
  WORLD.pet = { name = "Fang", guid = "Pet-1-0001" }
  ns.Speaker.play(scene, {}, { hardware = true })
  eq(sent()[1].text, "'s Fang says, \"Treats?\"")
  eq(ns.Variables.resolve("Good boy, {pet.name}."), "Good boy, Fang.")
end)

test("with no pet out a pet scene says nothing, uses no line, and the log says why", function()
  local ns, scene = setup({ channel = "PET", lines = { "wags its tail.", "sits." } })
  WORLD.pet = nil
  local next = ns.Rotation.peek(scene).text
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "nopet")
  eq(#sent(), 0)
  eq(ns.Log.describe({ outcome = "nopet", sceneId = scene.id }), ns.L("LOG_NOPET", "Greeting"))
  eq(ns.Variables.resolve("{pet.name}"), "")
  -- The editor's preview still shows how a line reads.
  eq((ns.Speaker.preview(scene, {})), "'s " .. ns.L.PET_STANDIN .. " " .. next)
  WORLD.pet = { name = "Fang", guid = "Pet-1-0001" }
  ns.Speaker.play(scene, {}, { hardware = true })
  eq(sent()[1].text, "'s Fang " .. next, "the line held back is the one said")
end)

test("a companion speaks by the name the player gave it, else by its kind", function()
  local ns, scene = setup({ channel = "PET", lines = { "chitters." } })
  WORLD.pet = nil
  local custom
  C_PetJournal = {
    GetSummonedPetGUID = function() return "BattlePet-0-0001" end,
    GetPetInfoByPetID = function() return 39, custom, 1, 0, 100, 0, false, "Mechanical Squirrel" end,
  }
  eq(ns.Client.petName(), "Mechanical Squirrel")
  custom = "Nutty"
  ns.Speaker.play(scene, {}, { hardware = true })
  eq(sent()[1].text, "'s Nutty chitters.")
  C_PetJournal.GetSummonedPetGUID = function() return nil end
  eq(ns.Client.petName(), nil)
  C_PetJournal = nil
end)

test("a pet scene is saved and its channel shown in the scene editor", function()
  local ns, scene = setup({ channel = "PET" })
  eq(scene.channel, "PET")
  eq(ns.Schema.cleanScene({ id = 1, name = "Pet", channel = "PET", lines = {} }).channel, "PET")
end)

test("DRUNK_MESSAGE_SELF1..4 follow WoW's sober-to-smashed order and fullscreen panels do not mark the player hurt", function()
  local ns = setup()
  fire("CHAT_MSG_SYSTEM", DRUNK_MESSAGE_SELF2)
  eq(ns.Condition.drunk(), "tipsy")
  fire("CHAT_MSG_SYSTEM", DRUNK_MESSAGE_SELF3)
  eq(ns.Condition.drunk(), "drunk")
  fire("CHAT_MSG_SYSTEM", DRUNK_MESSAGE_SELF4)
  eq(ns.Condition.drunk(), "smashed")
  fire("CHAT_MSG_SYSTEM", DRUNK_MESSAGE_SELF1)
  eq(ns.Condition.drunk(), nil)

  WORLD.player.health, WORLD.player.healthMax = 100, 100
  WORLD.combat, WORLD.lowHealth = true, true
  _G.GetUIPanel = function(kind) return kind == "fullscreen" and {} or nil end
  eq(ns.Condition.wound(), nil, "fullscreen world map does not trigger hurt speech")
  _G.GetUIPanel = nil
  eq(ns.Condition.wound(), "hurt")
end)
