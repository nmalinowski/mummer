-- Keys for a whim (Core/Keys.lua) and the emote book behind the random emote key (Core/EmoteBook.lua).
local EMOTES = { EMOTE1_TOKEN = "WAVE", EMOTE1_CMD1 = "/wave", EMOTE2_TOKEN = "CRY", EMOTE2_CMD1 = "/cry",
  EMOTE3_TOKEN = "CHEER", EMOTE3_CMD1 = "/cheer", EMOTE4_TOKEN = "GLARE", EMOTE4_CMD1 = "/glare" }

local function load(premades)
  MOCK.globals = EMOTES
  local ns = fresh(premades)
  ns.Store.load({}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  speakAtOnce(ns)
  sent(); printed()
  return ns
end

local function emotesSent()
  local out = {}
  for _, s in ipairs(sent()) do if s.kind == "emote" then out[#out + 1] = s.token end end
  return out
end

test("the three key bindings name globals that exist", function()
  local ns = load()
  local xml = READ_FILE("Bindings.xml")
  for _, fn in ipairs({ "Mummer_RandomLine", "Mummer_Quirk", "Mummer_RandomEmote" }) do
    truthy(xml:find(fn .. "()", 1, true), fn)
    eq(type(_G[fn]), "function", fn)
  end
end)

test("the random line key says a line from a switched-on scene with lines", function()
  local ns = load()
  local on = ns.Store.addScene("Mutter"); ns.Store.addLine(on.id, "Hmm.")
  local off = ns.Store.addScene("Shout"); ns.Store.addLine(off.id, "Hey!")
  ns.Store.updateScene(off.id, { enabled = false })
  ns.Store.addScene("Empty")
  eq(#ns.Keys.candidates(), 1)
  Mummer_RandomLine()
  local out = sent()
  eq(#out, 1); eq(out[1].text, "Hmm.")
end)

test("the random line key says so when there is nothing to say", function()
  local ns = load()
  eq(ns.Keys.randomLine(), nil)
  eq(#sent(), 0)
  truthy(table.concat(printed(), "\n"):find(ns.L("KEYS_NO_SCENE"), 1, true))
end)

test("the quirk key plays the Quirks starter scene, and says so when it is gone", function()
  local ns = load(true)
  local quirks = ns.Store.scene("Quirks")
  truthy(quirks); eq(quirks.channel, "EMOTE")
  Mummer_Quirk()
  local out = sent()
  eq(#out, 1); eq(out[1].channel, "EMOTE")
  ns.Store.deleteScene(quirks.id)
  eq(ns.Keys.quirk(), nil)
  truthy(table.concat(printed(), "\n"):find("Quirks", 1, true))
end)

test("the random emote key picks a playful emote, or one of the favorites", function()
  local ns = load()
  ns.random = function(n) return n end
  Mummer_RandomEmote()
  local out = emotesSent()
  eq(#out, 1)
  truthy(out[1] == "WAVE" or out[1] == "CHEER", out[1])
  ns.EmoteBook.toggleFavourite("GLARE")
  for _ = 1, 3 do Mummer_RandomEmote() end
  out = emotesSent()
  eq(table.concat(out, ","), "GLARE,GLARE,GLARE")
end)

test("while the game has chat closed to addons the emote keys do nothing and say why", function()
  local ns = load()
  WORLD.chatLockdown = true
  Mummer_RandomEmote()
  eq(#emotesSent(), 0)
  eq(table.concat(printed(), "\n"), ns.L("KEYS_EMOTE_LOCKED"))
  SlashCmdList.MUMMER("random emote")
  eq(#emotesSent(), 0)
  eq(table.concat(printed(), "\n"), ns.L("KEYS_EMOTE_LOCKED"), "said once, not as no emote to pick")
  ns.Pickers = { emote = function(_, _, chosen) chosen("WAVE") return true end }
  ns.Keys.emoteSearch()
  eq(#emotesSent(), 0)
  eq(table.concat(printed(), "\n"), ns.L("KEYS_EMOTE_LOCKED"))
  WORLD.chatLockdown = false
  ns.Keys.emoteSearch()
  eq(table.concat(emotesSent(), ","), "WAVE")
end)

test("favorites toggle, and the recent list keeps the newest eight once each", function()
  local ns = load()
  eq(ns.EmoteBook.toggleFavourite("WAVE"), true)
  eq(ns.EmoteBook.isFavourite("WAVE"), true)
  eq(ns.EmoteBook.toggleFavourite("WAVE"), false)
  eq(#ns.EmoteBook.favourites(), 0)
  for i = 1, 10 do ns.EmoteBook.used("E" .. i) end
  ns.EmoteBook.used("E5")
  local recent = ns.EmoteBook.recent()
  eq(#recent, 8); eq(recent[1], "E5"); eq(recent[2], "E10")
  eq(ns.EmoteBook.mood("CRY"), "sad"); eq(ns.EmoteBook.mood("NOPE"), nil)
end)

test("a typo after /mum random prints usage without speaking", function()
  local ns = load()
  local scene = ns.Store.addScene("Mutter")
  ns.Store.addLine(scene.id, "Hmm.")
  SlashCmdList.MUMMER("random emtoe")
  eq(#sent(), 0)
  eq(printed()[1], ns.L("SLASH_RANDOM_USAGE"))
  SlashCmdList.MUMMER("  RANDOM   Emote  ")
  eq(#emotesSent(), 1)
end)

test("/mum random, /mum random emote and /mum quirk", function()
  local ns = load(true)
  SlashCmdList.MUMMER("random emote")
  eq(#emotesSent(), 1)
  SlashCmdList.MUMMER("quirk")
  eq(#sent(), 1)
  SlashCmdList.MUMMER("random")
  eq(#sent(), 1)
end)
