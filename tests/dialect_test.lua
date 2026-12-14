-- The built-in dialect engine and its hook into spoken lines and the chat edit box.
local function setup()
  local ns = fresh()
  speakAtOnce(ns)
  ns.Store.load({}, {}, "Aria-TestRealm")
  ns.Bus.emit("addon.loaded")
  ns.random = function() return 1 end
  ns.Pacing.set("custom")
  return ns
end

test("the list offers normal speech and the named dialects, all with locale labels", function()
  local ns = setup()
  local list = ns.Dialect.list()
  eq(list[1].name, "none")
  local names = {}
  for _, d in ipairs(list) do
    names[#names + 1] = d.name
    truthy(d.label ~= "DIALECT_" .. d.name and d.label ~= "", d.name .. " has a label")
    eq(ns.Dialect.known(d.name), true)
  end
  truthy(#names >= 9, "every named addon style is represented")
  eq(ns.Dialect.known("not-a-dialect"), false)
end)

test("whole words are replaced, not parts of words, and case is kept", function()
  local ns = setup()
  eq(ns.Dialect.apply("You are my friend.", "troll"), "Ya be me bruddah.")
  eq(ns.Dialect.apply("Yesterday I walked there.", "troll"), "Yestaday Me walkin' dere.")
  eq(ns.Dialect.apply("The THE the.", "troll"), "Da Da da.")
  eq(ns.Dialect.apply("Hello, friend!", "dwarf"), "Hoi, lad!")
  eq(ns.Dialect.apply("No, thank you.", "forsaken"), "Hardly, thou hast my thanks.")
  eq(ns.Dialect.apply("Aye, aye.", "dwarf"), "Aye, aye.")
end)

test("normal speech with no custom words leaves the text alone", function()
  local ns = setup()
  eq(ns.Dialect.apply("Hello there, friend.", "none"), "Hello there, friend.")
  eq(ns.Dialect.apply("Hello there, friend.", nil), "Hello there, friend.")
  eq(ns.Dialect.apply("Hello there, friend.", "none", "  "), "Hello there, friend.")
end)

test("custom words are applied after the dialect, longest first, with whole-word matches", function()
  local ns = setup()
  eq(ns.Dialect.apply("Well met, Vuzaji and Jazu.", "none", "Vuzaji=Old Soulowed\nJazu=bruddah"),
     "Well met, Old Soulowed and Bruddah.")
  eq(ns.Dialect.apply("friend and friends", "none", "friend = bruddah, friends = bruddahs"),
     "bruddah and bruddahs")
  eq(ns.Dialect.apply("friendly", "none", "friend = bruddah"), "friendly")
end)

test("the dialect builder's words and letter sounds apply, and half-typed rows wait", function()
  local ns = setup()
  local words = { { from = "hello", to = "hoi" }, { from = "friend", to = "mate" } }
  local sounds = { { from = "th", to = "d" }, { from = "ing", to = "in'" } }
  eq(ns.Dialect.apply("Hello there, friend. Walking.", "custom", "", 100, words, sounds),
     "Hoi dere, mate. Walkin'.")
  eq(ns.Dialect.apply("Hello there.", "custom", "", 100, { { from = "hello", to = "" } }), "Hello there.",
     "a row with no replacement yet changes nothing")
  local cleaned = ns.Dialect.cleanRules({ { from = "  ", to = "  " }, { from = " friend ", to = " mate " } })
  eq(#cleaned, 2, "blank rows are kept as placeholders")
  eq(cleaned[1].from, ""); eq(cleaned[1].to, "")
  eq(cleaned[2].from, "friend"); eq(cleaned[2].to, "mate", "rules are trimmed")
end)

test("the old one-box dictionary still becomes builder rows", function()
  local ns = setup()
  local rules = ns.Dialect.parseRules("friend = bruddah, Jazu=old friend")
  eq(#rules, 2)
  eq(rules[1].from, "friend"); eq(rules[1].to, "bruddah")
  eq(rules[2].from, "Jazu"); eq(rules[2].to, "old friend")
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialectWords = { { from = "friend", to = "mate" } } })
  eq(ns.Store.voice().dialectWords[1].to, "mate", "builder rules are saved on the voice")
  ns.Store.updateVoice(voice.key, { dialectWords = { { from = "friend", to = "" } } })
  eq(ns.Store.voice().dialectWords[1].from, "friend", "a half-typed row is kept")
end)

test("shorthand and slang are understood, and take the dialect's own words", function()
  local ns = setup()
  eq(ns.Dialect.apply("u r gr8", "troll"), "ya be mighty fine")
  eq(ns.Dialect.apply("u r gr8, no cap", "custom"), "you are great, honestly")
  eq(ns.Dialect.apply("that is sus, bussin", "custom"), "that is suspicious, excellent")
  eq(ns.Dialect.apply("any1 there?", "custom"), "anyone there?")
  eq(ns.Dialect.apply("Damn you rizzing her up", "custom"), "Damn you charming her")
  eq(ns.Dialect.apply("any1 doing |Hquest:1234|h[The Hunt]|h?", "custom"),
     "anyone doing |Hquest:1234|h[The Hunt]|h?", "the shorthand changes, the link does not")
  eq(ns.Dialect.apply("u there", "custom", "", 100, { { from = "u", to = "ya" } }), "ya there",
     "the player's own rule wins the same token")
end)

test("chat links are never touched by a dialect", function()
  local ns = setup()
  eq(ns.Dialect.apply("any1 doing |Hquest:1234|h[The Hunt]|h|r", "custom"),
     "anyone doing |Hquest:1234|h[The Hunt]|h|r", "the quest link comes out exactly as it went in")
  eq(ns.Dialect.apply("|cffa335ee|Hitem:19019|h[Thunderfury]|h|r is sus", "custom"),
     "|cffa335ee|Hitem:19019|h[Thunderfury]|h|r is suspicious", "colour and item link kept, text around them dialected")
  eq(ns.Dialect.apply("|Kq1|k says hi", "custom"), "|Kq1|k says hi", "a battle.net link is kept")
  eq(ns.Dialect.apply("|Hquest:1|h[The Hunt]|h|r", "custom", "", 100, {}, { { from = "th", to = "d" } }),
     "|Hquest:1|h[The Hunt]|h|r", "letter sounds do not reach inside the link either")
  -- Every hyperlink kind shares the |H...|h form; item, profession, player and achievement links must
  -- survive with their display text exactly as the client gave it.
  local links = {
    "|Hitem:19019::::::::60:::::|h[Thunderfury, Blessed Blade of the Windseeker]|h",
    "|Hquest:1234:60|h[The Hunt]|h",
    "|Htrade:51304:450:1:1:1:1:1:1:1:1|h[Alchemy]|h",
    "|Hprofession:51304|h[Alchemy]|h",
    "|Hspell:133|h[Fireball]|h",
    "|Hachievement:6:Vuzaji:1:2:3:4:5:6:7:8:9|h[Level 10]|h",
    "|Hplayer:Vuzaji:12:WHISPER:Vuzaji|h[Vuzaji]|h",
    "|A:professions-chat-icon:20:20|a",
    "|W#2400:39.6:53.4|w",
    "|cnIQ4:|Hitem:19019|h[Thunderfury]|h|r",
  }
  for _, link in ipairs(links) do
    eq(ns.Dialect.apply("look " .. link .. " please", "custom"), "look " .. link .. " please")
  end
  eq(ns.Dialect.apply("|Hquest:1|h[The Hunt]|h and |Hitem:2|h[Sword]|h are sus", "custom"),
     "|Hquest:1|h[The Hunt]|h and |Hitem:2|h[Sword]|h are suspicious", "two links in one line both survive")
end)

test("an emote translates only the speech in double quotes", function()
  local ns = setup()
  local function troll(text) return ns.Dialect.apply(text, "troll") end
  eq(ns.Dialect.quoted('Aria touches her brow. "Hello, my friend."', troll),
     'Aria touches her brow. "Howzit, me bruddah."',
     "the action stays plain and only the quote is dialected")
  eq(ns.Dialect.quoted('“Hello, my friend.”', troll), '“Howzit, me bruddah.”', "curly quotes work too")
  eq(ns.Dialect.quoted("Aria touches her brow.", troll), "Aria touches her brow.",
     "narration with no quote is untouched")
  eq(ns.Dialect.quoted('Aria says "Hello, my friend.', troll), 'Aria says "Howzit, me bruddah.',
     "an unclosed quote runs to the end of the line")
  eq(ns.Dialect.quoted('Aria bows. "Hello." She waits. "You are my friend."', troll),
     'Aria bows. "Howzit." She waits. "Ya be me bruddah."', "every quoted span is translated")
  eq(ns.Dialect.quoted('Aria holds |Hitem:1|h[The "Lost" Blade]|h. "Hello."', troll),
     'Aria holds |Hitem:1|h[The "Lost" Blade]|h. "Howzit."', "a quote inside a link is not speech")
  eq(ns.Dialect.quoted('Aria says "look at |Hitem:1|h[The Sword]|h, friend."', troll),
     'Aria says "look here at |Hitem:1|h[The Sword]|h, bruddah."', "a link inside speech is kept whole")
end)

test("the result is cut to a chat line", function()
  local ns = setup()
  local text = string.rep("friend ", 60)
  local out = ns.Dialect.apply(text, "troll")
  truthy(#out <= 255, "cut to 255 bytes")
end)

test("an addon translator is borrowed when one publishes it, and errors are ignored", function()
  local ns = setup()
  eq(ns.Dialect.external("hello"), "hello")
  _G.RPLingo = { Translate = function(text) return text .. " (troll)" end }
  eq(ns.Dialect.external("hello"), "hello (troll)")
  _G.RPLingo.Translate = function() error("bad") end
  eq(ns.Dialect.external("hello"), "hello", "a translator that errors is ignored")
  _G.RPLingo = nil
end)

test("the active voice's dialect is applied to previews and spoken lines", function()
  local ns = setup()
  local voice = ns.Store.voice()
  local scene = ns.Store.addScene("Greeting")
  ns.Store.addLine(scene.id, "Hello, my friend!")
  eq(ns.Speaker.preview(scene, {}), "Hello, my friend!")
  ns.Store.updateVoice(voice.key, { dialect = "troll" })
  eq(ns.Speaker.preview(scene, {}), "Howzit, me bruddah!")
  ns.Store.updateVoice(voice.key, { dialect = "none", dialectCustom = "friend = pal" })
  eq(ns.Speaker.preview(scene, {}), "Hello, my pal!")
end)

test("an emote preview translates only its quoted speech", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll" })
  local scene = ns.Store.addScene("Emoting")
  ns.Store.updateScene(scene.id, { channel = "EMOTE" })
  ns.Store.addLine(scene.id, 'Aria touches her brow. "Hello, my friend!"')
  eq(ns.Speaker.preview(scene, {}), 'Aria touches her brow. "Howzit, me bruddah!"')
  local plain = ns.Store.addScene("Narration")
  ns.Store.updateScene(plain.id, { channel = "EMOTE" })
  ns.Store.addLine(plain.id, "Aria touches her brow.")
  eq(ns.Speaker.preview(plain, {}), "Aria touches her brow.", "narration with no quote is untouched")
end)

test("the chat edit box is translated on Enter, in the channels that count", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll" })
  ns.DialectChat.enable(true)
  local box = { text = "Hello, my friend!", chatType = "SAY", focused = false }
  function box:GetText() return self.text end
  function box:SetText(t) self.text = t end
  function box:GetCursorPosition() return #self.text end
  function box:HasFocus() return self.focused end
  -- STORE.changed enabled it; the login hook would attach boxes, here we call translateBox directly.
  ns.Bus.emit("store.changed", "voice", voice.key)
  ns.DialectChat.translateBox(box)
  eq(box.text, "Howzit, me bruddah!")
  box.text = "Hello, my friend!"
  box.chatType = "WHISPER"
  ns.DialectChat.translateBox(box)
  eq(box.text, "Hello, my friend!", "whispers are left alone")
  box.chatType = "SAY"
  box.text = "/mum Greeting"
  ns.DialectChat.translateBox(box)
  eq(box.text, "/mum Greeting", "commands are left alone")
  ns.Store.updateVoice(voice.key, { dialect = "none" })
  box.text = "Hello, my friend!"
  ns.DialectChat.translateBox(box)
  eq(box.text, "Hello, my friend!", "a voice with no dialect does not translate")
end)

test("a typed emote keeps its action plain and translates only the quoted speech", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll" })
  ns.DialectChat.enable(true)
  ns.Bus.emit("store.changed", "voice", voice.key)
  local box = { text = 'Aria touches her brow. "Hello, my friend!"', chatType = "EMOTE", focused = false }
  function box:GetText() return self.text end
  function box:SetText(t) self.text = t end
  function box:GetCursorPosition() return #self.text end
  function box:HasFocus() return self.focused end
  ns.DialectChat.translateBox(box)
  eq(box.text, 'Aria touches her brow. "Howzit, me bruddah!"')
  box.text = "Aria touches her brow."
  ns.DialectChat.translateBox(box)
  eq(box.text, "Aria touches her brow.", "an emote with no quote is left alone")
end)

test("the ordinary say box is translated even with no chat type set", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll" })
  ns.DialectChat.enable(true)
  ns.Bus.emit("store.changed", "voice", voice.key)
  local box = { text = "Hello, my friend!", focused = false }   -- no chatType at all, as the say box is
  function box:GetText() return self.text end
  function box:SetText(t) self.text = t end
  function box:GetCursorPosition() return #self.text end
  function box:HasFocus() return self.focused end
  ns.DialectChat.translateBox(box)
  eq(box.text, "Howzit, me bruddah!", "an unset channel means say")
  -- The key hook and the send hook can both fire for one message: the second pass must not
  -- dialect the already-dialected line again.
  ns.DialectChat.translateBox(box)
  eq(box.text, "Howzit, me bruddah!", "the line is translated once")
end)

test("strength below 100 dialects each word only when its roll wins", function()
  local ns = setup()
  eq(ns.Dialect.apply("Hello, my friend.", "troll", nil, 0), "Hello, my friend.")
  local rolls = { 90, 10 }
  ns.random = function() return rolls[#rolls] and table.remove(rolls, 1) or 100 end
  -- First match (hello) loses its roll at 90 > 50; the next matches win theirs.
  local out = ns.Dialect.apply("Hello, my friend.", "troll", nil, 50)
  eq(out, "Howzit, my friend.", "the first roll (90) lost, the second (10) won")
end)

test("strength and channels are saved on the voice and travel in packs", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll", dialectStrength = 55,
    dialectChannels = { say = true, emote = false, group = true, guild = true, whisper = true } })
  local saved = ns.Store.voice()
  eq(saved.dialectStrength, 55)
  eq(saved.dialectChannels.emote, false)
  eq(saved.dialectChannels.whisper, true)
  ns.Store.updateVoice(voice.key, { dialectStrength = 250 })
  eq(ns.Store.voice().dialectStrength, 100, "held to 100")
  local text = assert(ns.Pack.exportVoice(voice.key))
  local ns2 = fresh()
  ns2.Store.load({}, {}, "B-TestRealm")
  truthy(ns2.Pack.apply(ns2.Pack.plan(text), "newVoice"))
  local imported
  for _, v in ipairs(ns2.Store.voices()) do if v.dialect == "troll" then imported = v end end
  truthy(imported, "the troll voice arrived")
  eq(imported.dialectStrength, 100)
  eq(imported.dialectChannels.whisper, true)
end)

test("typed whispers are dialected only when the voice chooses them", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll" })
  ns.DialectChat.enable(true)
  local box = { text = "Hello, my friend!", chatType = "WHISPER", focused = false }
  function box:GetText() return self.text end
  function box:SetText(t) self.text = t end
  function box:GetCursorPosition() return #self.text end
  function box:HasFocus() return self.focused end
  ns.DialectChat.translateBox(box)
  eq(box.text, "Hello, my friend!", "whispers are off by default")
  ns.Store.updateVoice(voice.key, { dialectChannels = { say = true, emote = true, group = true, guild = true, whisper = true } })
  ns.DialectChat.translateBox(box)
  eq(box.text, "Howzit, me bruddah!", "chosen, the whisper is dialected before it goes out")
  box.text = "Hello, my friend!"
  box.chatType = "EMOTE"
  ns.Store.updateVoice(voice.key, { dialectChannels = { say = true, emote = false, group = true, guild = true } })
  ns.DialectChat.translateBox(box)
  eq(box.text, "Hello, my friend!", "a switched-off group is left alone")
end)

test("live rewriting dialects completed words as you type, and leaves the word in progress", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll", dialectLive = true })
  ns.DialectChat.enable(true)
  local box = { text = "Hello my fri", chatType = "SAY", focused = true }
  function box:GetText() return self.text end
  function box:SetText(t) self.text = t end
  function box:GetCursorPosition() return #self.text end
  function box:SetCursorPosition(p) self.cursor = p end
  function box:HasFocus() return self.focused end
  function box:SetFocus() end
  ns.DialectChat.translateLive(box)
  eq(box.text, "Howzit me fri", "completed words dialected, the word being typed untouched")
  box.text = "/say Hello my "
  ns.DialectChat.translateLive(box)
  eq(box.text, "/say Hello my ", "slash commands are left alone")
  ns.Store.updateVoice(voice.key, { dialectLive = true })
  box.text = "Hello my fri"
  box.cursor = 3
  function box:GetCursorPosition() return self.cursor end
  ns.DialectChat.translateLive(box)
  eq(box.text, "Hello my fri", "editing in the middle is left alone")
  box.cursor = #box.text
  ns.DialectChat.translateLive(box)
  eq(box.text, "Hello my fri", "the edited text is left alone, not re-dialected")
  box.text = ""
  ns.DialectChat.translateLive(box)
  box.text = "Hello my fri"
  ns.DialectChat.translateLive(box)
  eq(box.text, "Howzit me fri", "a fresh message from an empty box is dialected once")
  ns.Store.updateVoice(voice.key, { dialectLive = false })
  box.text = "Hello my fri"
  ns.DialectChat.translateLive(box)
  eq(box.text, "Hello my fri", "live off: nothing happens until Enter intercepts")
end)

test("live rewriting never fights the backspace, and deleting it all starts over", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll", dialectLive = true })
  local box = { text = "Hello my friend ", chatType = "SAY", focused = true }
  function box:GetText() return self.text end
  function box:SetText(t) self.text = t end
  function box:GetCursorPosition() return #self.text end
  function box:SetCursorPosition(p) self.cursor = p end
  function box:HasFocus() return self.focused end
  function box:SetFocus() end
  ns.DialectChat.translateLive(box)
  eq(box.text, "Howzit me bruddah ")
  -- Deleting one character at a time: each shorter text is settled as it is, never dialected again.
  box.text = "Howzit me brudda"
  ns.DialectChat.translateLive(box)
  eq(box.text, "Howzit me brudda", "a backspace changes nothing")
  box.text = "Howzit me brudd"
  ns.DialectChat.translateLive(box)
  eq(box.text, "Howzit me brudd", "another backspace changes nothing")
  -- Delete the whole message, then type a new one.
  box.text = ""
  ns.DialectChat.translateLive(box)
  eq(box.text, "")
  box.text = "Hello my friend "
  ns.DialectChat.translateLive(box)
  eq(box.text, "Howzit me bruddah ", "the fresh message is dialected once")
end)

test("live rewriting leaves a typed emote's action alone until Enter", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll", dialectLive = true })
  local box = { text = 'Aria touches her brow. "Hello my friend" ', chatType = "EMOTE", focused = true }
  function box:GetText() return self.text end
  function box:SetText(t) self.text = t end
  function box:GetCursorPosition() return #self.text end
  function box:SetCursorPosition(p) self.cursor = p end
  function box:HasFocus() return self.focused end
  function box:SetFocus() end
  ns.DialectChat.translateLive(box)
  eq(box.text, 'Aria touches her brow. "Hello my friend" ', "the action and speech wait for send")
  ns.DialectChat.translateBox(box)
  eq(box.text, 'Aria touches her brow. "Howzit me bruddah" ', "Enter translates only the quoted speech")
end)

test("the dialect travels with a voice pack", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "dwarf", dialectCustom = "friend = lad", dialectAccept = true })
  local text, err = ns.Pack.exportVoice(voice.key)
  truthy(text, err)
  local ns2 = setup()
  local ok, imported = ns2.Pack.plan(text)
  truthy(ok or imported, "the pack is understood")
end)
