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
  local _, parts = ns.Tongue.package("hello there", scrambled, secret)
  truthy(parts and #parts >= 1)
  ns.Tongue.remember("Bob-OtherRealm", parts[1].name, parts[1].hash, parts[1].original)
  local hide, shown = ns.Tongue.filter(nil, "CHAT_MSG_SAY", parts[1].tagged, "Bob-OtherRealm")
  eq(hide, false)
  eq(shown, parts[1].body, "fluency 0 reads the scrambled words")
  eq(ns.Tongue.filter(nil, "CHAT_MSG_SAY", "MUM1|Secret|00000000|hello"), false, "ordinary chat stays visible")
  printed()
  ns.random = function() return 1 end
  ns.Tongue.consider("Secret", ns.Comm.me())
  eq(ns.Tongue.fluency("Secret"), 0, "one's own echo teaches nothing")
  ns.Tongue.consider("Secret", "Bob-OtherRealm")
  eq(#printed(), 0, "learning prints nothing")
  truthy(ns.Tongue.fluency("Secret") > 0)
  local play = ns.Store.savePlay(nil, "Speech", ns.Play.parse("ARIA: Hello."))
  truthy(ns.Stage.direct(play))
  truthy(ns.Stage.start())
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

test("a tongue piece's hidden channel payload fits 255 even when scrambling shrinks the words", function()
  local ns = loaded()
  -- A 32-byte name and long words: the scrambled body is short, the original long, and the
  -- MUM1:name:hash:original payload must still fit one channel message.
  local voice = { tongueName = string.rep("n", 32), tongueWords = { "alpha", "beta", "gamma" }, keepWords = {} }
  local original = string.rep("supercalifragilistic ", 30)
  local scrambled = ns.Tongue.scrambleText(original, voice)
  local _, parts = ns.Tongue.package(original, scrambled, voice)
  truthy(parts and #parts >= 1)
  for _, part in ipairs(parts) do
    truthy(#part.tagged <= 255, "tagged fits: " .. #part.tagged)
    truthy(#part.body <= 255, "body fits: " .. #part.body)
    truthy(#part.original <= 255, "original fits: " .. #part.original)
    local payload = "MUM1:" .. part.name .. ":" .. part.hash .. ":" .. part.original
    truthy(#payload <= 255, "channel payload fits: " .. #payload)
  end
  -- and the pieces still carry the whole scrambled line
  local shown = {}
  for _, part in ipairs(parts) do shown[#shown + 1] = part.tagged:gsub("^%[[^%]]+%] ", "") end
  eq(table.concat(shown, " "), scrambled:gsub("^%s+", ""):gsub("%s+$", ""))
end)

test("an over-long share code is refused without decoding it", function()
  local ns = loaded()
  eq(ns.ShareCode.readTongue("!MUMT1:" .. string.rep("A", 100000) .. ":0000"), nil)
  eq(ns.ShareCode.readDialect("!MUMD1:" .. string.rep("A", 100000) .. ":0000"), nil)
  -- the largest body a code can carry (MAX_BODY) still fits under the input cap
  local words = {}
  for i = 1, 230 do words[i] = string.rep("w", 32) end
  local code = ns.ShareCode.tongueCode(string.rep("n", 32), words)
  truthy(code ~= nil, "a near-limit tongue still seals")
  truthy(#code < 11000, "the largest code fits under the cap: " .. #code)
  local read = ns.ShareCode.readTongue(code)
  truthy(read ~= nil and #read.words == 230 and read.name == string.rep("n", 32))
end)

test("a listener joins before speaking and the game filter preserves chat arguments", function()
  local joined, filters = nil, {}
  MOCK.globals = {
    JoinChannelByName = function(name) joined = name end,
    GetChannelName = function(name)
      if type(name) == "number" then return name == 1 and 1 or 0, name == 1 and "General" or nil end
      return name == joined and 4 or 0
    end,
    ChatFrameUtil = { AddMessageEventFilter = function(event, fn) filters[event] = fn end },
  }
  local ns = loaded()
  fire("PLAYER_ENTERING_WORLD")
  eq(joined, ns.Tongue.channelName())
  ns.Tongue.claim("Old")
  local _, parts = ns.Tongue.package("hello", "alpha", { tongueName = "Old" })
  local payload = "MUM1|Old|" .. parts[1].hash .. "|hello"
  local function channel(id)
    fire("CHAT_MSG_CHANNEL", payload, "Bob", "", "", "", "", 0, id, joined)
    return filters.CHAT_MSG_CHANNEL({}, "CHAT_MSG_CHANNEL", payload, "Bob", "", "", "", "", 0, id, joined)
  end
  eq(channel(2), false, "other channels are not filtered")
  eq(ns.Tongue.recall("Bob", "Old", "alpha"), nil)
  eq(channel(4), true)
  local hide, text, sender, lang = filters.CHAT_MSG_SAY({}, "CHAT_MSG_SAY", "[Old] alpha", "Bob", "Common")
  eq(hide, false); eq(text, "hello"); eq(sender, "Bob"); eq(lang, "Common")
  eq(filters.CHAT_MSG_SAY({}, "CHAT_MSG_SAY", payload, "Bob"), false)
end)

test("the tongue channel waits for the default channels, then joins on the channel update", function()
  local joined, defaults = nil, false
  MOCK.globals = {
    JoinChannelByName = function(name) joined = name end,
    GetChannelName = function(arg)
      if type(arg) == "number" then
        if arg == 1 and defaults then return 1, "General" end
        return 0
      end
      return arg == joined and 4 or 0
    end,
  }
  local ns = loaded()
  eq(ns.Tongue.join(), nil)
  eq(joined, nil, "no join while slot 1 is still empty")
  advance(2)
  eq(joined, nil, "the timed retry still waits for the defaults")
  defaults = true
  fire("CHANNEL_UI_UPDATE")
  eq(joined, ns.Tongue.channelName())
  eq(ns.Tongue.join(), 4)
end)

test("a tongue channel found in slot 1 is left and rejoined only once General holds it", function()
  local state = { mummerAt = 1, general = false, joined = nil, left = nil }
  MOCK.globals = {
    JoinChannelByName = function(name) state.joined = name; state.mummerAt = 4 end,
    LeaveChannelByName = function(name)
      state.left = name
      if state.mummerAt == 1 then state.mummerAt = nil end
    end,
    GetChannelName = function(arg)
      if type(arg) == "number" then
        if arg ~= 1 then return 0 end
        if state.mummerAt == 1 then return 1, "MummerChannel" end
        if state.general then return 1, "General" end
        return 0
      end
      return arg == state.name and (state.mummerAt or 0) or 0
    end,
  }
  local ns = loaded()
  state.name = ns.Tongue.channelName()
  eq(ns.Tongue.join(), nil, "leaving slot 1 does not rejoin before the defaults settle")
  eq(state.left, ns.Tongue.channelName())
  eq(state.joined, nil)
  state.general = true
  fire("CHANNEL_UI_UPDATE")
  eq(state.joined, ns.Tongue.channelName())
  eq(ns.Tongue.join(), 4)
end)

test("the tongue channel name carries a realm hash and stays within the limit", function()
  local ns = loaded()
  local name = ns.Tongue.channelName()
  truthy(name:find("^MummerNTestRealm%x%x%x%x%x$"), name)
  WORLD.realm = "Test Realm"
  local spaced = ns.Tongue.channelName()
  eq(spaced:sub(1, 16), name:sub(1, 16), "the readable prefix is the same")
  truthy(spaced ~= name, "realms that strip alike still get different channels")
  WORLD.realm = string.rep("Long", 20)
  local long = ns.Tongue.channelName()
  truthy(#long <= 31, long)
  truthy(long:find("^MummerNLong"), long)
  truthy(long:find("%x%x%x%x%x$"), long)
  WORLD.realm = "TestRealm"
end)

test("a tongue channel named the old way is left, and slot 1 is never handed back while it goes", function()
  -- Before the realm hash, TestRealm's channel was plain "MummerNTestRealm" with no suffix; an
  -- update mid-session (or a saved channel on a client with no temporary channels) can still
  -- be a member of it, in slot 1, when the new Mummer loads.
  local legacy = "MummerNTestRealm"
  local state = { legacyAt = 1, joined = nil, left = {} }
  MOCK.globals = {
    JoinChannelByName = function(name) state.joined = name end,
    LeaveChannelByName = function(name) state.left[#state.left + 1] = name end,   -- the roster lags behind
    GetChannelName = function(arg)
      if type(arg) == "number" then
        if arg == 1 and state.legacyAt == 1 then return 1, legacy end
        if arg == 1 then return 1, "General" end
        return 0
      end
      if arg == legacy then return state.legacyAt or 0 end
      return arg == state.joined and 4 or 0
    end,
  }
  local ns = loaded()
  eq(ns.Tongue.join(), nil, "nothing to send on while the old channel still holds slot 1")
  eq(state.left[1], legacy, "the channel named the old way is given up")
  eq(state.joined, nil, "and the new channel does not race the leave into slot 1")
  state.legacyAt = nil
  fire("CHANNEL_UI_UPDATE")
  eq(state.joined, ns.Tongue.channelName())
  eq(ns.Tongue.join(), 4)
end)

test("a tongue channel in slot 1 whose leave is still in flight is not handed back to a sender", function()
  -- LeaveChannelByName does not change the roster at once in the game, so asking again right
  -- away still finds the channel in slot 1; returning that 1 would send tongue payloads to /1.
  local state = { at = 1, left = nil }
  MOCK.globals = {
    JoinChannelByName = function() end,
    LeaveChannelByName = function(name) state.left = name end,
    GetChannelName = function(arg)
      if type(arg) == "number" then return arg == 1 and 1 or 0, arg == 1 and "MummerChannel" or nil end
      return arg == state.name and (state.at or 0) or 0
    end,
  }
  local ns = loaded()
  state.name = ns.Tongue.channelName()
  eq(ns.Tongue.join(), nil)
  eq(state.left, ns.Tongue.channelName())
end)

test("leaving the tongue channel by hand sticks instead of the next channel update rejoining it", function()
  local joined
  MOCK.globals = {
    JoinChannelByName = function(name) joined = name end,
    GetChannelName = function(arg)
      if type(arg) == "number" then return arg == 1 and 1 or 0, arg == 1 and "General" or nil end
      return arg == joined and 4 or 0
    end,
  }
  local ns = loaded()
  eq(ns.Tongue.join(), 4)
  joined = nil   -- the player left it themselves
  fire("CHANNEL_UI_UPDATE")
  eq(joined, nil, "joining once does not keep wanting it forever")
end)

test("a held tongue line owns its original even when a preview scrambles identically", function()
  local ns = loaded()
  ns.Store.updateVoice(ns.Store.voice().key, { tongueOn = true, tongueName = "Old", tongueWords = "alpha" })
  local scene = ns.Store.addScene("Greeting")
  ns.Store.updateScene(scene.id, { channel = "SAY" })
  ns.Store.addLine(scene.id, "second")
  eq(ns.Speaker.preview(scene, {}, { text = "first" }), "[Old] alpha")
  eq(ns.Speaker.play(scene, {}), "primed")
  eq(ns.Speaker.preview(scene, {}, { text = "third" }), "[Old] alpha")
  ns.Prime.flush()
  eq(ns.Tongue.recall(ns.Comm.me(), "Old", "alpha"), "second")
end)

test("instance chat sends each original before its line and never to the home party", function()
  local ns = loaded()
  WORLD.group, WORLD.instanceGroup = true, true
  ns.Store.updateVoice(ns.Store.voice().key, { tongueOn = true, tongueName = "Old", tongueWords = "alpha" })
  local scene = ns.Store.addScene("Greeting")
  ns.Store.updateScene(scene.id, { channel = "INSTANCE" })
  ns.Store.addLine(scene.id, "hello")
  sent()
  eq(ns.Speaker.play(scene, {}), "said")
  local out = sent()
  eq(out[1].channel, "INSTANCE_CHAT"); eq(out[1].kind, "addon")
  eq(out[2].kind, "chat"); eq(out[2].text, "[Old] alpha")
  ns.Comm.receive(out[1].prefix, out[1].text, out[1].channel, "Bob")
  local _, wrong = ns.Tongue.filter(nil, "CHAT_MSG_PARTY", out[2].text, "Bob")
  eq(wrong, nil, "other channels cannot reuse an original")
  local _, shown = ns.Tongue.filter(nil, "CHAT_MSG_INSTANCE_CHAT", out[2].text, "Bob")
  eq(shown, "hello")
end)

test("live typing protects a keep phrase and asides across separate keystrokes", function()
  local ns = loaded()
  ns.Store.updateVoice(ns.Store.voice().key, { dialect = "troll", dialectLive = true, keepWords = "my friend" })
  local box = { text = "", chatType = "SAY" }
  function box:GetText() return self.text end
  function box:SetText(text) self.text = text end
  for c in ("Hello my friend (my friend) *my friend* you"):gmatch(".") do
    box.text = box.text .. c
    ns.DialectChat.translateLive(box)
  end
  ns.DialectChat.translateBox(box)
  eq(box.text, "Howzit my friend (my friend) *my friend* ya")
end)

test("a tongue keeps multiword asides and typed links intact across a split", function()
  local ns = loaded()
  local voice = { tongueName = "Old", tongueOn = true, tongueWords = { "alpha" } }
  for _, span in ipairs({ "(walks away slowly)", "*walks away slowly*", "|Hitem:1|h[Sword of the Long Name]|h" }) do
    local line = string.rep("word ", 39) .. span .. " hello"
    local display = ns.Speaker.finish(line, "SAY", voice, true)
    truthy(display:find(span, 1, true), display)
  end
end)

test("an unbroken UTF-8 word is not truncated and an oversized aside is not dropped", function()
  local ns = loaded()
  for _, text in ipairs({ string.rep("é", 160), "(" .. string.rep("a", 260) .. ")" }) do
    local chunks = ns.Split.chunks(text)
    eq(table.concat(chunks), text)
    for _, chunk in ipairs(chunks) do truthy(#chunk <= 255); truthy(not chunk:find("^[\128-\191]")) end
  end
end)

test("a variable-expanded scene is split before the tail is lost", function()
  local ns = loaded()
  WORLD.group = true
  local scene = ns.Store.addScene("Long")
  ns.Store.updateScene(scene.id, { channel = "PARTY" })
  local line = string.rep("{zone} ", 30) .. "end"
  ns.Store.addLine(scene.id, line)
  eq(ns.Speaker.play(scene, {}), "said")
  local texts = {}
  for _, item in ipairs(sent()) do if item.kind == "chat" then texts[#texts + 1] = item.text end end
  eq(table.concat(texts, " "), string.rep(WORLD.zone .. " ", 30) .. "end")
end)

test("a full channel warns once and does not stop the visible line", function()
  MOCK.globals = { GetChannelName = function() return 0 end }
  local ns = loaded()
  ns.Store.updateVoice(ns.Store.voice().key, { tongueOn = true, tongueName = "Old", tongueWords = "alpha" })
  local text, parts = ns.Speaker.playText("hello", "SAY", false, true)
  printed(); sent()
  for _ = 1, 2 do eq(ns.Speaker.sayPrepared(text, "SAY", parts), "said") end
  local messages, warnings = sent(), printed()
  eq(#messages, 2); eq(messages[2].text, "[Old] alpha")
  eq(#warnings, 1); eq(warnings[1], ns.L.TONGUE_CHANNEL_FULL)
end)

test("each chat line learns once across frames and repeated bodies use successive originals", function()
  local ns = loaded()
  local function hear(id)
    local _, shown = ns.Tongue.filter({}, "CHAT_MSG_PARTY", "[Old] alpha", "Bob", "", "", "", "", 0, 0, "", 0, id)
    return shown
  end
  for _, word in ipairs({ "first", "second" }) do
    local _, parts = ns.Tongue.package(word, "alpha", { tongueName = "Old" })
    ns.Tongue.remember("Bob", "Old", parts[1].hash, word, "PARTY")
  end
  eq(hear(11), "alpha"); eq(hear(11), "alpha")
  eq(ns.Tongue.fluency("Old"), 1)
  ns.Tongue.claim("Old")
  eq(hear(12), "second"); eq(hear(11), "alpha")
  eq(hear(13), nil)
end)

test("a long unchanged aside uses the tighter original budget without duplicating text", function()
  local ns = loaded()
  local aside = "(" .. string.rep("a", 241) .. ")"
  local _, parts = ns.Tongue.package(aside, aside, { tongueName = "Old" })
  local bodies = {}
  for _, part in ipairs(parts) do
    truthy(#part.original + 18 <= 255)
    eq(part.body, part.original)
    bodies[#bodies + 1] = part.body
  end
  eq(table.concat(bodies), aside)
end)

test("channel payloads round trip through the game API and ignore untrusted formatting", function()
  MOCK.globals = { GetChannelName = function() return 4 end }
  local ns = loaded()
  ns.Store.updateVoice(ns.Store.voice().key, { tongueOn = true, tongueName = "Old", tongueWords = "alpha" })
  local text, parts = ns.Speaker.playText("hello", "SAY", false, true)
  sent()
  ns.Speaker.sayPrepared(text, "SAY", parts)
  local out = sent()
  eq(#out, 2); eq(out[1].channel, "CHANNEL"); eq(out[1].target, "4")
  eq(out[1].text:find("|", 1, true), nil)
  eq(out[2].channel, "SAY")
  fire("CHAT_MSG_CHANNEL", out[1].text, "Bob", "", "", "", "", 0, 4)
  local _, shown = ns.Tongue.filter({}, "CHAT_MSG_SAY", out[2].text, "Bob")
  eq(shown, "hello")
  ns.Bus.emit("comm.message", "tongue", { n = "Old", h = parts[1].hash, o = "|Tbad|thello" }, "Ann", "PARTY")
  local _, plain = ns.Tongue.filter({}, "CHAT_MSG_PARTY", out[2].text, "Ann")
  eq(plain, "hello")
end)

test("multi-chunk typed chat passes numeric languageID and resets live state for the next line", function()
  local seenLang
  local ns = loaded()
  local realSend = C_ChatInfo.SendChatMessage
  C_ChatInfo.SendChatMessage = function(text, channel, lang, target)
    seenLang = lang
    return realSend(text, channel, lang, target)
  end
  ns.Store.updateVoice(ns.Store.voice().key, { dialect = "troll", dialectLive = true })
  local box = { text = "", chatType = "PARTY", language = "Common", languageID = 7 }
  function box:GetText() return self.text end
  function box:SetText(text) self.text = text end
  box.text = string.rep("hello ", 46)
  ns.DialectChat.translateBox(box)
  eq(seenLang, 7, "numeric languageID passed, not string language name")
  eq(box.text, "")
  -- Next line typed live after a multi-chunk send still dialects its first word.
  for c in ("hello friend"):gmatch(".") do
    box.text = box.text .. c
    ns.DialectChat.translateLive(box)
  end
  ns.DialectChat.translateBox(box)
  eq(box.text, "howzit bruddah")
end)

test("live backspace with an aside does not bisect it on Enter", function()
  local ns = loaded()
  ns.Store.updateVoice(ns.Store.voice().key, { dialect = "troll", dialectLive = true })
  local box = { text = "", chatType = "SAY" }
  function box:GetText() return self.text end
  function box:SetText(text) self.text = text end
  for c in ("hello (my friend"):gmatch(".") do
    box.text = box.text .. c
    ns.DialectChat.translateLive(box)
  end
  box.text = "(my friend"
  ns.DialectChat.translateLive(box)
  box.text = "(my friend) hello"
  ns.DialectChat.translateLive(box)
  ns.DialectChat.translateBox(box)
  eq(box.text, "(my friend) howzit")
end)

test("outgoing tongue whispers decode on CHAT_MSG_WHISPER_INFORM, BN_WHISPER skips tongues, and quote-less emotes stay plain", function()
  local ns = loaded()
  ns.Store.updateVoice(ns.Store.voice().key, { tongueOn = true, tongueName = "Old", tongueWords = "alpha",
    dialectChannels = { say = true, emote = true, group = true, guild = true, whisper = true } })
  local _, parts = ns.Tongue.package("secret", "alpha", { tongueName = "Old" })
  ns.Tongue.publish(parts[1], "WHISPER", "Bob")
  local hide, shown = ns.Tongue.filter({}, "CHAT_MSG_WHISPER_INFORM", "[Old] alpha", "Bob")
  eq(hide, false); eq(shown, "secret")
  local bnet = { text = "hello there", chatType = "BN_WHISPER" }
  function bnet:GetText() return self.text end
  function bnet:SetText(t) self.text = t end
  ns.DialectChat.translateBox(bnet)
  eq(bnet.text, "hello there", "BN_WHISPER never scrambles into undecodable tongue")
  local voice = ns.Store.voice()
  local emoteOut, emoteParts = ns.Speaker.finish("bows deeply.", "EMOTE", voice, true)
  eq(emoteOut, "bows deeply."); eq(emoteParts, nil)
  local wrappedOut, wrappedParts = ns.Speaker.finish("hello", "SAY", voice, true, function(s) return "*" .. s .. "*" end)
  eq(wrappedOut, "[Old] *alpha*"); truthy(wrappedParts and wrappedParts[1].original == "*hello*")
end)

test("an automatic public tongue line primes even inside an instance", function()
  local ns = loaded()
  WORLD.instance = true
  ns.Store.updateVoice(ns.Store.voice().key, { tongueOn = true, tongueName = "Old", tongueWords = "alpha" })
  local scene = ns.Store.addScene("Chant")
  ns.Store.updateScene(scene.id, { channel = "SAY" })
  ns.Store.addLine(scene.id, "hello")
  eq(ns.Speaker.play(ns.Store.scene(scene.id), {}, { fromMoment = true }), "primed")
end)
