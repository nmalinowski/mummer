-- Asides, keep-words, manners, the native splitter, share codes and tongues.
local function loaded()
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-TestRealm")
  ns.Bus.emit("addon.loaded")
  ns.random = function() return 1 end
  return ns
end

local function corrupt(code)
  local last = code:sub(-1)
  return code:sub(1, -2) .. (last == "0" and "1" or "0")
end

test("parentheses and asterisks stay as typed, and a keep-word is not accented", function()
  local ns = loaded()
  eq(ns.Dialect.apply("You are my friend (really).", "troll"), "Ya be me bruddah (really).")
  eq(ns.Dialect.apply("You are *friend*.", "troll"), "Ya be *friend*.")
  eq(ns.Dialect.apply("Hello (my friend", "troll"), "Howzit (my friend")
  eq(ns.Dialect.apply("You are my friend.", "troll", nil, nil, nil, nil, nil, { "friend" }), "Ya be me friend.")
end)

test("a manner changes letters and leaves a capitalized name alone", function()
  local ns = loaded()
  eq(ns.Dialect.manner("need help", "stutter", 3), "n-n-need h-h-help")
  eq(ns.Dialect.manner("Thrall needs help", "stutter", 3), "Thrall n-n-needs h-h-help")
  eq(ns.Dialect.manner("need help", "stutter", 3, { "need" }), "need h-h-help")
  eq(ns.Dialect.manner("says so", "lisp", 3), "thayth tho")
  eq(ns.Dialect.manner("hiss", "hiss", 3), "hissss")
  truthy(ns.Dialect.manner("really", "growl", 3):find("rrr", 1, true))
  eq(ns.Dialect.manner("need help", "stutter", 0), "need help")
  eq(ns.Dialect.manner(".gm on", "stutter", 3), ".gm on")
end)

test("the splitter keeps a link, a parenthesis and an asterisk inside one piece", function()
  local ns = loaded()
  local link = "|Hitem:1|h[Sword of the Long Name]|h"
  local text = string.rep("word ", 45) .. link .. " " .. string.rep("word ", 45)
  local chunks = ns.Split.chunks(text, 255)
  truthy(#chunks > 1)
  local found = false
  for _, chunk in ipairs(chunks) do
    truthy(#chunk <= 255, #chunk)
    if chunk:find(link, 1, true) then found = true end
  end
  truthy(found, "the link stays whole")
  local aside = "(" .. string.rep("aside ", 6) .. "end)"
  local line = string.rep("word ", 40) .. aside .. " " .. string.rep("word ", 40)
  found = false
  for _, chunk in ipairs(ns.Split.chunks(line, 255)) do
    truthy(#chunk <= 255)
    if chunk:find(aside, 1, true) then found = true end
  end
  truthy(found, "the parenthesis stays whole")
  local star = "*walks away slowly*"
  line = string.rep("word ", 40) .. star .. " " .. string.rep("word ", 40)
  found = false
  for _, chunk in ipairs(ns.Split.chunks(line, 255)) do
    if chunk:find(star, 1, true) then found = true end
  end
  truthy(found, "the asterisk span stays whole")
  eq(#ns.Split.chunks(string.rep("a", 255), 255), 1)
  eq(ns.Split.chunks(string.rep("a", 255), 255)[1], string.rep("a", 255))
end)

test("a share code round-trips and a bad checksum is refused", function()
  local ns = loaded()
  local code = ns.ShareCode.dialectCode({
    dialectCustomName = "Mine",
    dialectWords = { { from = "friend", to = "mate" } },
    dialectSounds = { { from = "th", to = "d" } },
  })
  truthy(ns.ShareCode.isDialect(code))
  local read = ns.ShareCode.readDialect(code)
  eq(read.name, "Mine")
  eq(read.words[1].from, "friend"); eq(read.words[1].to, "mate")
  eq(read.sounds[1].from, "th"); eq(read.sounds[1].to, "d")
  eq(ns.ShareCode.readDialect(corrupt(code)), nil)
  local tongue = ns.ShareCode.tongueCode("Old", { "alpha", "beta" })
  truthy(ns.ShareCode.isTongue(tongue))
  read = ns.ShareCode.readTongue(tongue)
  eq(read.name, "Old")
  eq(read.words[1], "alpha"); eq(read.words[2], "beta")
  eq(ns.ShareCode.readTongue(corrupt(tongue)), nil)
end)

test("a tongue scrambles stably, keeps an aside, and learns without printing", function()
  local ns = loaded()
  ns.Store.updateVoice(ns.Store.voice().key, {
    tongueOn = true, tongueName = "Old", tongueWords = "alpha, beta", keepWords = "friend",
  })
  local voice = ns.Store.voice()
  eq(ns.Tongue.ready(voice), true)
  eq(ns.Tongue.fluency("Old"), 100, "one's own tongue is fluent")
  local once = ns.Tongue.scramble("hello there", voice.tongueWords)
  eq(ns.Tongue.scramble("hello there", voice.tongueWords), once, "the same words scramble the same way")
  truthy(ns.Tongue.scrambleText("hello (friend) there", voice):find("(friend)", 1, true))
  truthy(ns.Tongue.scrambleText("hello friend", voice):find("friend", 1, true), "a keep-word stays")
  eq(ns.Tongue.blend("hello there", once, 100), "hello there")
  eq(ns.Tongue.blend("hello there", once, 0), once)
  eq(ns.Tongue.blend("a b", "c", 40), "c")
  eq(ns.Tongue.blend("a b", "c", 60), "a b")
  ns.random = function() return 2 end
  local secret = { tongueName = "Secret", tongueWords = { "alpha" }, keepWords = {} }
  local scrambled = ns.Tongue.scrambleText("hello there", secret)
  local display = ns.Tongue.package("hello there", scrambled, secret)
  local parts = ns.Tongue.partsFor(display)
  truthy(parts and #parts >= 1)
  ns.Tongue.remember("Bob-OtherRealm", parts[1].name, parts[1].hash, parts[1].original)
  local hide, shown = ns.Tongue.filter(nil, parts[1].tagged, "Bob-OtherRealm")
  eq(hide, false)
  eq(shown, parts[1].body, "fluency 0 reads the scrambled words")
  eq(ns.Tongue.filter(nil, "MUM1|Secret|00000000|hello"), true, "the hidden payload is not shown")
  printed()
  ns.random = function() return 1 end
  ns.Tongue.consider("Secret", ns.Comm.me())
  eq(ns.Tongue.fluency("Secret"), 0, "one's own echo teaches nothing")
  ns.Tongue.consider("Secret", "Bob-OtherRealm")
  eq(#printed(), 0, "learning prints nothing")
  truthy(ns.Tongue.fluency("Secret") > 0)
  ns.Stage.performing = function() return true end
  eq(ns.Tongue.speaking(voice), false, "a play leaves the tongue off")
  ns.Store.setSetting("stageTongue", true)
  eq(ns.Tongue.speaking(voice), true)
end)

test("a play line is scrambled only when the tongue is asked for", function()
  local ns = loaded()
  ns.Store.updateVoice(ns.Store.voice().key, { tongueOn = true, tongueName = "Old", tongueWords = "alpha beta" })
  eq(ns.Speaker.playText("hello there", "SAY", true, false), "hello there")
  local tongued = ns.Speaker.playText("hello there", "SAY", false, true)
  truthy(tongued:find("[Old]", 1, true))
  truthy(tongued ~= "hello there")
end)

test("a party line longer than one message is sent in pieces", function()
  local ns = loaded()
  WORLD.instance = true
  WORLD.group = true
  local scene = ns.Store.addScene("Greeting")
  ns.Store.updateScene(scene.id, { channel = "PARTY" })
  ns.Store.addLine(scene.id, "Hello there")
  local long = ns.Schema.trim(string.rep("word ", 80))
  ns.Dialect.applyWhole = function() return long end
  eq(ns.Speaker.play(ns.Store.scene(scene.id), {}), "said")
  local texts = {}
  for _, item in ipairs(sent()) do
    if item.kind == "chat" then
      texts[#texts + 1] = item.text
      truthy(#item.text <= 255, #item.text)
      eq(item.channel, "PARTY")
    end
  end
  truthy(#texts > 1)
  eq(table.concat(texts, " "), long)
end)
