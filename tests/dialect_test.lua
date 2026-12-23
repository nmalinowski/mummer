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
  -- A lone "I" is a lowercase word for casing: it only capitalizes its replacement at a sentence start.
  eq(ns.Dialect.apply("Yesterday I walked there.", "troll"), "Yestaday me walkin' dere.")
  eq(ns.Dialect.apply("I walked there.", "troll"), "Me walkin' dere.")
  eq(ns.Dialect.apply("The THE the.", "troll"), "Da DA da.", "a shouted word stays shouted")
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
     "|cffa335ee|Hitem:19019|h[Thunderfury]|h|r is suspicious", "color and item link kept, text around them dialected")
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
  -- The login hook would catch the send; here translateBox is called directly.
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

test("out of character, typed chat keeps no accent until back in character", function()
  local ns = setup()
  ns.Store.updateVoice(ns.Store.voice().key, { dialect = "troll" })
  ns.DialectChat.enable(true)
  local box = { text = "Hello, my friend!", chatType = "SAY", focused = false }
  function box:GetText() return self.text end
  function box:SetText(t) self.text = t end
  function box:GetCursorPosition() return #self.text end
  function box:HasFocus() return self.focused end
  SlashCmdList.MUMMER("ooc")
  ns.DialectChat.translateBox(box)
  eq(box.text, "Hello, my friend!", "no accent out of character")
  SlashCmdList.MUMMER("ic")
  ns.DialectChat.translateBox(box)
  eq(box.text, "Howzit, me bruddah!", "the accent is back in character")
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

test("the chat type is read from the box's attribute, and unknown types are left alone", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll" })
  ns.DialectChat.enable(true)
  local function box(text, field, attribute)
    local b = { text = text, chatType = field, focused = false }
    function b:GetText() return self.text end
    function b:SetText(t) self.text = t end
    function b:GetCursorPosition() return #self.text end
    function b:HasFocus() return self.focused end
    function b:GetAttribute(k) if k == "chatType" then return attribute end end
    return b
  end
  local b = box("Hello, my friend!", nil, nil)
  ns.DialectChat.translateBox(b)
  eq(b.text, "Hello, my friend!", "no chat type at all is not guessed to be say")
  b = box("Hello, my friend!", nil, "SAY")
  ns.DialectChat.translateBox(b)
  eq(b.text, "Howzit, me bruddah!", "the say box, by its attribute")
  ns.DialectChat.translateBox(b)
  eq(b.text, "Howzit, me bruddah!", "a second hook for the same send changes nothing")
  b = box("Hello, my friend!", "SAY", "WHISPER")
  ns.DialectChat.translateBox(b)
  eq(b.text, "Hello, my friend!", "the attribute wins over the field: a whisper, off by default")
  b = box("Hello, my friend!", nil, "BN_WHISPER")
  ns.DialectChat.translateBox(b)
  eq(b.text, "Hello, my friend!", "a Battle.net whisper is a whisper")
  b = box("Hello, my friend!", nil, "CHANNEL")
  ns.DialectChat.translateBox(b)
  eq(b.text, "Hello, my friend!", "General, Trade and community channels are never dialected")
  b = box("Hello, my friend!", nil, "SOMETHING_NEW")
  ns.DialectChat.translateBox(b)
  eq(b.text, "Hello, my friend!", "an unknown chat type is skipped")
  b = box("Hello, my friend!", nil, "GUILD")
  ns.DialectChat.translateBox(b)
  eq(b.text, "Howzit, me bruddah!", "guild is on by default")
  ns.Store.updateVoice(voice.key, { dialectChannels = { say = true, emote = true, group = true, guild = false } })
  b = box("Hello, my friend!", nil, "OFFICER")
  ns.DialectChat.translateBox(b)
  eq(b.text, "Hello, my friend!", "the guild switch covers officer chat")
  b = box("Hello, my friend!", nil, "PARTY")
  ns.DialectChat.translateBox(b)
  eq(b.text, "Howzit, me bruddah!", "the group switch covers party")
  ns.Store.updateVoice(voice.key, { dialectChannels = { say = true, emote = true, group = true, guild = true, whisper = true } })
  b = box("Hello, my friend!", nil, "BN_WHISPER")
  ns.DialectChat.translateBox(b)
  eq(b.text, "Howzit, me bruddah!", "chosen, a Battle.net whisper is dialected")
  b = box(".gm on", nil, "SAY")
  ns.DialectChat.translateBox(b)
  eq(b.text, ".gm on", "a client command is left alone")
  b = box("!roll good", nil, "SAY")
  ns.DialectChat.translateBox(b)
  eq(b.text, "!roll good", "a bot command is left alone")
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

----------------------------------------------------------------------------------------------------
-- The chat hook: a secure post-hook on the game's parse, nothing replaced
----------------------------------------------------------------------------------------------------

-- EventRegistry as the clients build it (CallbackRegistryMixin): a callback registered with no
-- extra arguments is called as func(owner, ...).
local function eventRegistry()
  local callbacks = {}
  return {
    RegisterCallback = function(self, event, func, owner)
      owner = owner or {}
      callbacks[event] = callbacks[event] or {}
      callbacks[event][owner] = func
      return owner
    end,
    TriggerEvent = function(self, event, ...)
      for owner, func in pairs(callbacks[event] or {}) do func(owner, ...) end
    end,
  }
end

-- A chat edit box as every client builds it (Blizzard_ChatFrameBase/Shared/ChatFrameEditBox.lua on
-- live, forever, classic, classic_era and classic_anniversary): the box carries the mixin's methods.
-- Enter runs box:SendText, which calls box:ParseText(1), then box:OnPreSendText (the EventRegistry
-- event "ChatFrame.OnEditBoxPreSendText"), then reads the text and the chatType attribute, sends and
-- clears. OnTextChanged runs box:ParseText(0); focus fires "ChatFrame.OnEditBoxFocusGained". The
-- globals ChatEdit_ParseText and ChatEdit_SendText are only deprecated aliases of the methods
-- (Blizzard_DeprecatedChatInfo): the send never calls them. opts.name names the box (a whisper
-- window opened during play is ChatFrame11EditBox and up); opts.late makes it after login. Returns
-- the box, the list of what was sent, and the game's own Enter script and send function.
local function chatBox(opts)
  opts = opts or {}
  local sends = {}
  if not opts.noRegistry and not rawget(_G, "EventRegistry") then _G.EventRegistry = eventRegistry() end
  local function parseText(self, send) end   -- plain speech: the game's parse leaves it as it is
  local function sendText(self, addHistory)
    self:ParseText(1)
    self:OnPreSendText()
    sends[#sends + 1] = { text = self:GetText(), chatType = self:GetAttribute("chatType") }
    self:SetText("")
  end
  _G.ChatEdit_ParseText, _G.ChatEdit_SendText = parseText, sendText
  local box = CreateFrame("EditBox", opts.name or "ChatFrame1EditBox", UIParent)
  box:SetSize(300, 20)
  box:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
  box:EnableMouse(true)
  box:SetAttribute("chatType", opts.chatType or "SAY")
  box.ParseText, box.SendText = parseText, sendText
  local function trigger(event, self)
    local registry = rawget(_G, "EventRegistry")
    if registry then registry:TriggerEvent(event, self) end
  end
  box.OnPreSendText = function(self) trigger("ChatFrame.OnEditBoxPreSendText", self) end
  box:SetScript("OnTextChanged", function(self) self:ParseText(0) end)
  box:SetScript("OnEditFocusGained", function(self) trigger("ChatFrame.OnEditBoxFocusGained", self) end)
  local enter = function(self) self:SendText(1) end
  box:SetScript("OnEnterPressed", enter)
  if not opts.late then fire("PLAYER_LOGIN") end
  return box, sends, enter, sendText
end

local function unhookChat()
  _G.ChatEdit_ParseText, _G.ChatEdit_SendText, _G.EventRegistry = nil, nil, nil
end

test("the chat hook replaces no game function or box script, and dialects what Enter sends", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll" })
  local box, sends, enter, sendText = chatBox()
  eq(ChatEdit_SendText, sendText, "ChatEdit_SendText is still the game's own")
  eq(rawget(_G, "ChatEdit_OnEnterPressed"), nil, "no Enter function is put in the game's place")
  eq(box:GetScript("OnEnterPressed"), enter, "the box's Enter script is the game's own")
  eq(box:GetScript("OnKeyDown"), nil, "no key script is added")
  typeKeys(box, "Hello, my friend!")
  press("ENTER")
  eq(#sends, 1)
  eq(sends[1].text, "Howzit, me bruddah!", "the line is dialected before it is sent")
  typeKeys(box, "/dance")
  press("ENTER")
  eq(sends[2].text, "/dance", "a slash command goes through as typed")
  -- Hooked once: more logins, world entries and voice changes add no second hook.
  fire("PLAYER_LOGIN"); fire("PLAYER_ENTERING_WORLD")
  ns.Store.updateVoice(voice.key, { dialectStrength = 100 })
  local calls, real = 0, ns.Dialect.applyWhole
  ns.Dialect.applyWhole = function(...) calls = calls + 1 return real(...) end
  typeKeys(box, "Hello, my friend!")
  press("ENTER")
  eq(calls, 1, "one send, one translation")
  eq(sends[3].text, "Howzit, me bruddah!")
  ns.Dialect.applyWhole = real
  unhookChat()
end)

test("an error in the dialect never stops the player's message", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll", dialectLive = true })
  local box, sends = chatBox()
  local real = ns.Dialect.applyWhole
  ns.Dialect.applyWhole = function() error("boom") end
  typeKeys(box, "Hello, my friend!")
  press("ENTER")
  eq(#sends, 1, "the message is still sent")
  eq(sends[1].text, "Hello, my friend!", "as typed")
  truthy(#printed() > 0, "the error is reported, not thrown")
  ns.Dialect.applyWhole = real
  typeKeys(box, "Hello, my friend!")
  press("ENTER")
  eq(sends[2].text, "Howzit, me bruddah!", "nothing is left stuck: the next line is dialected")
  unhookChat()
end)

test("live rewriting then Enter dialects each word once", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll", dialectLive = true })
  local box, sends = chatBox()
  typeKeys(box, "good friend good")
  eq(box:GetText(), "good, good bruddah good", "completed words are dialected as they are typed")
  press("ENTER")
  eq(sends[1].text, "good, good bruddah good, good", "Enter dialects only the last word, not the whole line again")
  unhookChat()
end)

test("a line recalled from the chat history is not dialected again", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll" })
  local box, sends = chatBox()
  typeKeys(box, "good")
  press("ENTER")
  eq(sends[1].text, "good, good")
  box:SetFocus()
  box:SetText("good, good")   -- the history recalls the line as it was sent
  press("ENTER")
  eq(sends[2].text, "good, good", "sent again as it was")
  -- With live rewriting, typing on after a recalled line never dialects the recalled part.
  ns.Store.updateVoice(voice.key, { dialectLive = true })
  box:SetText("good, good")
  typeKeys(box, " friend ")
  eq(box:GetText(), "good, good bruddah ", "only the new word is dialected")
  press("ENTER")
  eq(sends[3].text, "good, good bruddah ")
  unhookChat()
end)

test("accent strength is rolled once per send, however many hooks catch it", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll", dialectStrength = 50 })
  local rolls = 0
  ns.random = function() rolls = rolls + 1 return 100 end   -- every roll loses: nothing changes
  ns.Dialect.apply("Hello, my friend!", "troll", nil, 50)
  local once = rolls
  truthy(once > 0)
  rolls = 0
  local box, sends = chatBox()
  typeKeys(box, "Hello, my friend!")
  press("ENTER")
  eq(sends[1].text, "Hello, my friend!", "every roll lost")
  eq(rolls, once, "the line was rolled once, not once per hook")
  unhookChat()
end)

test("with no dialect chosen, builder rules and shorthand do nothing", function()
  local ns = setup()
  local voice = ns.Store.voice()
  local words = { { from = "friend", to = "mate" } }
  eq(ns.Dialect.apply("u r my friend", "none", "", 100, words), "u r my friend",
     "\"Use this dialect\" off: the builder's words and the shorthand are not applied")
  eq(ns.Dialect.apply("u r my friend", "custom", "", 100, words), "you are my mate", "on: both apply")
  eq(ns.Dialect.apply("my friend", "troll", "", 100, words), "me bruddah",
     "a built-in chosen in Settings speaks as itself, without the builder's words")
  ns.Store.updateVoice(voice.key, { dialect = "none", dialectWords = words })
  local scene = ns.Store.addScene("Greeting")
  ns.Store.addLine(scene.id, "Hello, my friend!")
  eq(ns.Speaker.preview(scene, {}), "Hello, my friend!", "a spoken line is left plain")
  local box = { text = "Hello, my friend!", chatType = "SAY" }
  function box:GetText() return self.text end
  function box:SetText(t) self.text = t end
  ns.DialectChat.translateBox(box)
  eq(box.text, "Hello, my friend!", "typed chat is left plain")
  ns.Store.updateVoice(voice.key, { dialect = "custom" })
  eq(ns.Speaker.preview(scene, {}), "Hello, my mate!", "chosen again, the builder's words apply")
end)

test("shorthand leaves y alone and finds the dialect's phrase whatever its case", function()
  local ns = setup()
  eq(ns.Dialect.apply("y not", "custom"), "y not", "y is as often yes as why")
  eq(ns.Dialect.apply("idk", "human"), "I do not know, friend", "a phrase the dialect has is found")
  eq(ns.Dialect.apply("idk", "troll"), "me no know, mon")
end)

test("the player's own word replaces the dialect's, every time", function()
  local ns = setup()
  for _ = 1, 5 do
    eq(ns.Dialect.apply("my friend", "troll", "Friend = pal"), "me pal")
  end
end)

test("casing: shouted stays shouted, names keep their sounds, accented letters are letters", function()
  local ns = setup()
  eq(ns.Dialect.apply("HELLO there", "troll"), "HOWZIT dere", "a shouted word is replaced shouted")
  eq(ns.Dialect.apply("I met Thrall there.", "troll"), "Me met Thrall dere.",
     "a capitalized word in mid-sentence is a name: no letter sound touches it")
  eq(ns.Dialect.apply("Thanks. Thrall there.", "troll"), "T'anks. Drall dere.",
     "at the start of a sentence a capital is just a capital")
  eq(ns.Dialect.apply("noël", "troll"), "noël", "no is not a word inside noël")
end)

test("raid markers, web addresses, named colors and commands are never dialected", function()
  local ns = setup()
  eq(ns.Dialect.apply("the {moon} is up", "troll"), "da {moon} be up high", "a raid marker is kept")
  eq(ns.Dialect.apply("see https://example.com/the-thing now", "troll"),
     "see https://example.com/the-thing now, mon", "a web address is kept whole")
  eq(ns.Dialect.apply("go to www.the.com", "troll"), "go on to www.the.com", "so is a www address")
  eq(ns.Dialect.apply("|cnRED_FONT_COLOR:the|r", "troll"), "|cnRED_FONT_COLOR:da|r", "a named color is kept")
  eq(ns.Dialect.apply("|cffff0000bad|r", "troll"), "|cffff0000bad news|r",
     "a color code is eight digits: the word after it is still a word")
  eq(ns.Dialect.apply(".gm on", "troll"), ".gm on", "a client command is left alone")
  eq(ns.Dialect.apply("!roll the dice", "troll"), "!roll the dice", "a bot command is left alone")
  eq(ns.Dialect.apply("...the end", "troll"), "...da end", "a line that starts with dots is still speech")
end)

test("a rule with a digit never breaks a shielded link", function()
  local ns = setup()
  eq(ns.Dialect.apply("hello there", "custom", "", 100, { { from = "hello", to = "|cffff0000hi" } }), "hello there",
     "a rule that would put an escape code in the line is not applied")
  eq(ns.Dialect.apply("look |Hitem:19019|h[Sword]|h 1", "custom", "", 100, {}, { { from = "1", to = "one" } }),
     "look |Hitem:19019|h[Sword]|h one")
  eq(ns.Dialect.apply("|Hitem:1|h[A]|h |Hitem:2|h[B]|h 2", "custom", "", 100, { { from = "2", to = "two" } }),
     "|Hitem:1|h[A]|h |Hitem:2|h[B]|h two")
end)

test("a long line is cut between words and never inside a link or color", function()
  local ns = setup()
  local x = string.rep("x", 230)
  eq(ns.Dialect.fit(x .. " |cffa335ee|Hitem:1|h[Sword]|h|r more"), x,
     "a link that does not fit goes whole, with its color")
  local y = string.rep("y", 200)
  eq(ns.Dialect.fit(y .. " |cffa335ee|Hitem:1|h[Sword]|h " .. string.rep("z", 60)),
     y .. " |cffa335ee|Hitem:1|h[Sword]|h|r", "a color left open by the cut is closed")
  eq(ns.Dialect.fit("short"), "short")
  local out = ns.Dialect.apply(string.rep("good ", 40) .. "|cffa335ee|Hitem:1|h[Sword]|h|r", "troll")
  truthy(#out <= 255, "cut to a chat line")
  truthy(not out:find("|", 1, true), "the link that no longer fits is dropped whole")
  truthy(out:sub(-4) == "good" or out:sub(-5) == "good,", "the cut falls between words: " .. out:sub(-12))
end)

test("every dialect holds only its words, patterns, sounds, word starts and sayings", function()
  local src = READ_FILE("Core/Dialect.lua")
  local a = src:find("local DIALECTS = {", 1, true)
  local b = src:find("\n-- A rule list the player builds", 1, true)
  truthy(a and b, "the dialect table is found")
  local body = src:sub(a + #"local DIALECTS = ", b):gsub("%s*$", "")
  local defs = assert(loadstring("return " .. body))()
  local allowed = { key = true, words = true, patterns = true, sounds = true, starts = true, interject = true }
  local count = 0
  for name, def in pairs(defs) do
    count = count + 1
    for k in pairs(def) do
      truthy(allowed[k], name .. " has a stray entry outside its words: " .. tostring(k))
    end
    truthy(type(def.words) == "table", name .. " has words")
    for k in pairs(def.words) do eq(k, k:lower(), name .. ": word keys are lowercase") end
  end
  truthy(count >= 29)
  local dupes = select(2, src:gsub("\n    sounds = [^\n]*\n    sounds = ", ""))
  eq(dupes, 0, "no dialect sets its sounds twice")
end)

test("a chat window opened during play is dialected on send and as you type", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll" })
  local first = chatBox()
  first:ClearFocus()
  fire("PLAYER_ENTERING_WORLD")
  -- A whisper or conversation window the game opens later: its box is ChatFrame11EditBox and up.
  local box, sends = chatBox({ name = "ChatFrame11EditBox", late = true })
  typeKeys(box, "Hello, my friend!")
  press("ENTER")
  eq(sends[1].text, "Howzit, me bruddah!", "the late window's line is dialected before it is sent")
  ns.Store.updateVoice(voice.key, { dialectLive = true })
  typeKeys(box, "Hello my ")
  eq(box:GetText(), "Howzit me ", "and live rewriting reaches it too")
  press("ENTER")
  eq(sends[2].text, "Howzit me ")
  unhookChat()
end)

test("a word finished after a backspace is not dialected from its middle", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll", dialectLive = true })
  local box, sends = chatBox()
  typeKeys(box, "wx")
  typeInto(box, "w")          -- the typo taken back
  typeKeys(box, "here ")
  eq(box:GetText(), "where ", "the rest of the word is not a word of its own")
  typeKeys(box, "is my friend")
  press("ENTER")
  eq(sends[1].text, "where be me bruddah", "the words after it are dialected as usual")
  typeKeys(box, "Hello wx")
  typeInto(box, "Howzit w")
  typeKeys(box, "here")
  press("ENTER")
  eq(sends[2].text, "Howzit where", "nor at the send")
  unhookChat()
end)

test("shorthand typed in capitals is an abbreviation, not shouting", function()
  local ns = setup()
  eq(ns.Dialect.apply("BRB getting food", "troll"), "Be right back gettin' chow")
  eq(ns.Dialect.apply("LOL nice", "troll"), "Ha nice")
  eq(ns.Dialect.apply("GG all", "custom"), "Well played all")
  eq(ns.Dialect.apply("lol nice", "troll"), "ha nice", "lowercase stays lowercase")
  eq(ns.Dialect.apply("HELLO there", "troll"), "HOWZIT dere", "a shouted word is still shouted")
end)

test("a line the dialect does not change is never cut", function()
  local ns = setup()
  local link = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury, Blessed Blade of the Windseeker]|h|r"
  local text = "qqq " .. link .. " zzz " .. link .. " xxx " .. link .. " vvv"
  truthy(#text > 255, "longer than one chat line in bytes")
  eq(ns.Dialect.apply(text, "troll"), text, "nothing to dialect: the line comes back whole")
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll" })
  local box, sends = chatBox()
  box:SetMaxBytes(1281)
  box:SetFocus()
  box:SetText(text)
  sent()
  press("ENTER")
  eq(sends[1].text, "", "the box is cleared after the pieces go out")
  local texts = {}
  for _, item in ipairs(sent()) do
    if item.kind == "chat" then
      texts[#texts + 1] = item.text
      truthy(#item.text <= 255, "each piece fits one message")
      if item.text:find("|Hitem:19019", 1, true) then
        truthy(item.text:find(link, 1, true), "a link stays in one piece")
      end
    end
  end
  truthy(#texts > 1, "a long line is sent as more than one message")
  eq(table.concat(texts, " "), text, "nothing was cut or dialected")
  _G.RPLingo = { Translate = function(t) return t end }
  eq(ns.Dialect.external(text), text, "nor is a line an addon translator gave back unchanged")
  _G.RPLingo = nil
  unhookChat()
end)

test("the send is caught through the box's own parse where a client has no send event", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll" })
  local box, sends, _, sendText = chatBox({ noRegistry = true })
  typeKeys(box, "Hello, my friend!")
  press("ENTER")
  eq(sends[1].text, "Howzit, me bruddah!", "the box's ParseText post-hook dialects the line")
  eq(box.SendText, sendText, "the send itself is still the game's own")
  unhookChat()
end)

test("with the send event, the parse functions are left unhooked", function()
  local ns = setup()
  local box, _, _, sendText = chatBox()
  local parse = rawget(_G, "ChatEdit_ParseText")
  fire("PLAYER_ENTERING_WORLD")
  eq(rawget(_G, "ChatEdit_ParseText"), parse, "the global parse is the game's own")
  eq(box.ParseText, parse, "and so is the box's")
  unhookChat()
end)

test("typographic punctuation next to a word is not a letter", function()
  local ns = setup()
  eq(ns.Dialect.apply("Hello… my friend—the end", "troll"), "Howzit… me bruddah—da end",
     "an ellipsis or a dash ends a word")
  eq(ns.Dialect.apply("“Hello,” said my friend", "troll"), "“Howzit,” said me bruddah", "so does a curly quote")
  eq(ns.Dialect.apply("«Hello» friend", "troll"), "«Howzit» bruddah", "and a guillemet")
  eq(ns.Dialect.apply("noël the", "troll"), "noël da", "an accented letter is still a letter")
  eq(ns.Dialect.apply("I’m here", "troll"), "I’m here, mon", "a curly apostrophe inside a word joins it")
end)

test("no dialect says the same farewell twice when goodbye and see you later meet", function()
  local ns = setup()
  -- The longest run of words that comes back twice in a line, in lower case.
  local function repeated(out, minWords)
    local words = {}
    for w in out:lower():gmatch("[%a']+") do words[#words + 1] = w end
    for n = minWords, 4 do
      for i = 1, #words - n do
        for j = i + n, #words - n + 1 do
          local same = true
          for k = 0, n - 1 do if words[i + k] ~= words[j + k] then same = false; break end end
          if same then return table.concat(words, " ", i, i + n - 1) end
        end
      end
    end
  end
  local farewells = { "Goodbye, see you later.", "See you later, goodbye.", "Goodbye friend, see you later." }
  for _, d in ipairs(ns.Dialect.list()) do
    if d.name ~= "none" then
      for _, line in ipairs(farewells) do
        local out = ns.Dialect.apply(line, d.name)
        eq(repeated(out, 2), nil, d.name .. ": " .. out)
      end
      -- Two blessings may name the same god ("the Light"), but not say the same three words.
      local out = ns.Dialect.apply("Goodbye and good luck.", d.name)
      eq(repeated(out, 3), nil, d.name .. ": " .. out)
    end
  end
end)

test("live rewriting keeps names and a mid-sentence I as Enter does", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll", dialectLive = true })
  local box, sends = chatBox()
  typeKeys(box, "Yesterday I met Thrall there. I met Thrall")
  eq(box:GetText(), "Yestaday me met Thrall dere. Me met Thrall", "each word is dialected as it would be on Enter")
  press("ENTER")
  eq(sends[1].text, "Yestaday me met Thrall dere. Me met Thrall", "and so is the last word, on Enter")
  unhookChat()
end)

test("a dialect never says an article twice where it adds one", function()
  local ns = setup()
  eq(ns.Dialect.apply("Walking to the village.", "troll"), "Walkin' to da village.")
  eq(ns.Dialect.apply("THE VILLAGE!", "troll"), "DA VILLAGE!")
  eq(ns.Dialect.apply("Hail the king.", "human"), "Hail the king.")
  eq(ns.Dialect.apply("The village.", "troll"), "Da village.")
  eq(ns.Dialect.apply("Village time.", "troll"), "Da village da time.", "an article at the start is kept")
  for _, d in ipairs(ns.Dialect.list()) do
    local out = ns.Dialect.apply("the time, the world and the price here in the jungle", d.name):lower()
    for w in out:gmatch("(%S+) %1 ") do error(d.name .. " repeats " .. w .. ": " .. out) end
  end
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "troll", dialectLive = true })
  local box, sends = chatBox()
  typeKeys(box, "to the village ")
  eq(box:GetText(), "to da village ", "nor as you type")
  unhookChat()
end)

-- Tauren (Moo): cow puns and herd talk, drawn-out "mo" and "oo" sounds, and a "Moo." now and then.
-- setup() makes every roll win (ns.random returns 1), so the saying is added wherever it can go.

test("the moo dialect is listed and holds a full dictionary of its own", function()
  local ns = setup()
  local found
  for _, d in ipairs(ns.Dialect.list()) do if d.name == "moo" then found = d end end
  truthy(found, "Tauren (Moo) is in the Speech dialect list")
  eq(found.label, "Tauren (Moo)")
  local words, sounds = ns.Dialect.rules("moo")
  truthy(#words >= 250, "a long word list: " .. #words)
  for _, rule in ipairs(words) do
    truthy(not rule.from:find("[|\1-\31]") and not rule.to:find("[|\1-\31]"), "no escape codes: " .. rule.from)
  end
  eq(#sounds, 1, "copying it brings its sound (oo), not the word-start rule, which has no builder row")
  eq(sounds[1].from, "oo")
end)

test("the moo dialect swaps words for puns and herd talk, keeping case", function()
  local ns = setup()
  eq(ns.Dialect.apply("Hello there, my friend.", "moo"), "Moo-llo there, my herdmate. Moo.")
  eq(ns.Dialect.apply("That was amazing", "moo"), "That was a-moo-zing, moo")
  eq(ns.Dialect.apply("lol brb", "moo"), "moo-ha-ha back after a quick graze, moo", "chat shorthand moos too")
  eq(ns.Dialect.apply("I need money for Mulgore", "moo"), "I need moolah for Moolgore, moo")
  eq(ns.Dialect.apply("HELLO EVERYONE", "moo"), "MOO-LLO EVERY-MOO-NE, MOO", "a shouted line moos in capitals")
end)

test("the moo dialect draws out words that start with mo, and any oo", function()
  local ns = setup()
  ns.random = function(n) return n end   -- the saying's roll loses (100 > 40): only the words change
  eq(ns.Dialect.apply("Most of the mountain", "moo"), "Mooost of the mooountain")
  eq(ns.Dialect.apply("Look, good food", "moo"), "Loook, goood good grazing", "a dictionary word keeps its own wording")
  eq(ns.Dialect.apply("A mob is almost here", "moo"), "A mob is almost here",
     "short words and a mo inside a word are left alone")
  eq(ns.Dialect.apply("I met Moira and Mograine", "moo"), "I met Moira and Mograine", "names keep their sounds")
end)

test("a moo goes after a sentence, echoing its mark, or closes a line that ends on a word", function()
  local ns = setup()
  eq(ns.Dialect.apply("Shall we?", "moo"), "Shall we? Moo?")
  eq(ns.Dialect.apply("Charge!", "moo"), "Stampede! Moo!")
  eq(ns.Dialect.apply("Hold the line", "moo"), "Hold the line, moo")
  local picks = { 1, 2, 3 }
  ns.random = function(n) return table.remove(picks, 1) or 1 end
  eq(ns.Dialect.apply("Well met. Shall we? Onward", "moo"), "Well met. Shall we? Moooo? Onward",
     "the second roll picks the second of three places, the third picks the third saying")
  ns.random = function() return 1 end
  eq(ns.Dialect.apply("Yes, sir", "moo"), "Moo, yes, sir", "a line that already moos gets no second moo")
  eq(ns.Dialect.apply("Hold the line ", "moo"), "Hold the line ",
     "a piece ending in a space is still being typed: nothing to close")
  eq(ns.Dialect.apply("...", "moo"), "...", "a mark with no word before it is no sentence")
end)

test("the moo is rolled at the accent strength and never added to another dialect", function()
  local ns = setup()
  ns.random = function(n) return n == 100 and 21 or 1 end
  eq(ns.Dialect.apply("Hold the line", "moo", nil, 100), "Hold the line, moo", "21 wins the 40% roll")
  eq(ns.Dialect.apply("Hold the line", "moo", nil, 50), "Hold the line", "at 50% strength the chance is 20%")
  ns.random = function(n) return n == 100 and 20 or 1 end
  eq(ns.Dialect.apply("Hold the line", "moo", nil, 50), "Hold the line, moo")
  eq(ns.Dialect.apply("Hold the line", "moo", nil, 0), "Hold the line", "strength 0 says nothing extra")
  ns.random = function() return 1 end
  eq(ns.Dialect.apply("Hold the line", "tauren"), "Hold the line", "Tauren plains speech has no moo")
  for _, d in ipairs(ns.Dialect.list()) do
    if d.name ~= "moo" then
      local out = ns.Dialect.apply("Hold the line. Well met", d.name)
      truthy(not out:lower():find("moo"), d.name .. " does not moo: " .. out)
    end
  end
end)

test("the moo never lands inside a link, a marker or a command", function()
  local ns = setup()
  local link = "|cffa335ee|Hitem:19019|h[Moonglow. Good?]|h|r"
  eq(ns.Dialect.apply("Look " .. link, "moo"), "Loook " .. link .. ", moo", "the link stays whole, the moo after it")
  eq(ns.Dialect.apply("Mark {moon} now", "moo"), "Mark {moon} now, moo", "a raid marker is left as typed")
  eq(ns.Dialect.apply("!roll more", "moo"), "!roll more", "a bot command is left alone")
end)

test("typed chat in the moo dialect moos once per line, as you type or on Enter", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "moo" })
  local box, sends = chatBox()
  typeKeys(box, "Hello. Ready to go?")
  press("ENTER")
  eq(sends[1].text, "Moo-llo. Moo. Ready to go?", "one moo, after the first sentence")
  typeKeys(box, "/moo")
  press("ENTER")
  eq(sends[2].text, "/moo", "a slash command (the game's own moo emote) is left alone")
  ns.Store.updateVoice(voice.key, { dialectLive = true })
  typeKeys(box, "Hello. Ready to go? Onward")
  eq(box:GetText(), "Moo-llo. Moo. Ready to go? Onward", "as you type, the first finished sentence moos")
  press("ENTER")
  eq(sends[3].text, "Moo-llo. Moo. Ready to go? Onward", "and Enter adds no second moo")
  unhookChat()
end)

test("a moo emote keeps its action plain and moos only in the quoted speech", function()
  local ns = setup()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "moo" })
  local scene = ns.Store.addScene("Greeting")
  ns.Store.addLine(scene.id, "Hello, my friend!")
  eq(ns.Speaker.preview(scene, {}), "Moo-llo, my herdmate! Moo!", "Mummer's own lines moo too")
  local box = { text = 'Aria swishes her tail. "Hello, my friend"', chatType = "EMOTE", focused = false }
  function box:GetText() return self.text end
  function box:SetText(t) self.text = t end
  function box:GetCursorPosition() return #self.text end
  function box:HasFocus() return self.focused end
  ns.DialectChat.translateBox(box)
  eq(box.text, 'Aria swishes her tail. "Moo-llo, my herdmate, moo"')
end)

test("the dialect's word lists are built once and used again while the rules read the same", function()
  local ns = setup()
  local builds, real = 0, ns.Dialect.parseRules
  ns.Dialect.parseRules = function(...) builds = builds + 1 return real(...) end
  local words = { { from = "hello", to = "howdy" } }
  local sounds = { { from = "th", to = "d" } }
  eq(ns.Dialect.apply("hello there", "custom", "", 100, words, sounds), "howdy dere")
  local first = builds
  truthy(first >= 1, "built for the first line")
  for _ = 1, 5 do ns.Dialect.apply("hello there", "custom", "", 100, words, sounds) end
  eq(builds, first, "the same rules: nothing is built again")
  words[1].to = "hiya"
  eq(ns.Dialect.apply("hello there", "custom", "", 100, words, sounds), "hiya dere", "an edited rule is used at once")
  eq(ns.Dialect.apply("hello there", "custom", "", 100, { { from = "hello", to = "howdy" } }, sounds), "howdy dere",
    "rules are compared by what they say")
  eq(ns.Dialect.apply("hello there", "custom", "", 100, words, {}), "hiya there", "a sound rule taken away")
  eq(ns.Dialect.apply("hello there", "custom", "", 100, words), "hiya there", "no sound rules at all")
  eq(ns.Dialect.apply("You are my friend.", "troll"), "Ya be me bruddah.", "another dialect is built for itself")
  ns.Dialect.parseRules = real
end)

local function plainBox(text, chatType)
  local box = { text = text, chatType = chatType or "SAY", focused = false }
  function box:GetText() return self.text end
  function box:SetText(t) self.text = t end
  function box:GetCursorPosition() return #self.text end
  function box:HasFocus() return self.focused end
  return box
end

test("typed chat is left as typed while the game has chat locked to addons", function()
  local ns = setup()
  ns.Store.updateVoice(ns.Store.voice().key, { dialect = "troll", dialectLive = true })
  ns.DialectChat.enable(true)
  WORLD.chatLockdown = true
  local box = plainBox("Hello, my friend!")
  ns.DialectChat.translateBox(box)
  eq(box.text, "Hello, my friend!", "Enter changes nothing during the lockdown")
  local live = plainBox("Hello my fri")
  ns.DialectChat.translateLive(live)
  eq(live.text, "Hello my fri", "nor does live rewriting")
  WORLD.chatLockdown = false
  ns.DialectChat.translateBox(box)
  eq(box.text, "Howzit, me bruddah!", "the accent is back once chat opens again")
end)

test("a typed line the dialect would make too long is sent in pieces, never cut off", function()
  local ns = setup()
  ns.Store.updateVoice(ns.Store.voice().key, { dialect = "troll" })
  ns.DialectChat.enable(true)
  local text = string.rep("help ", 40) .. "END OF MY SENTENCE"
  local whole = ns.Dialect.applyWhole(text, "troll")
  truthy(#text <= 255, "the typed line fits one message")
  truthy(#whole > 255, "its dialected form does not")
  sent()
  local box = plainBox(text)
  ns.DialectChat.translateBox(box)
  eq(box.text, "", "the box is cleared so the game does not send the first piece again")
  local function chatsOf(list)
    local texts = {}
    for _, item in ipairs(list) do
      if item.kind == "chat" then
        texts[#texts + 1] = item.text
        truthy(#item.text <= 255, "each piece fits one message")
      end
    end
    return texts
  end
  local texts = chatsOf(sent())
  truthy(#texts > 1, "the line goes out as more than one message")
  eq(table.concat(texts, " "), whole, "the pieces are the whole dialected line")
  local emote = plainBox('nods. "' .. string.rep("help ", 38) .. 'END"', "EMOTE")
  local typed = emote.text
  local spoken = ns.Dialect.quoted(typed, function(piece) return ns.Dialect.applyWhole(piece, "troll") end, true)
  truthy(#spoken > 255, "the emote's speech does not fit either")
  ns.DialectChat.translateBox(emote)
  eq(emote.text, "", "an emote's speech is split the same way")
  eq(table.concat(chatsOf(sent()), " "), spoken)
  local short = plainBox("help me")
  ns.DialectChat.translateBox(short)
  truthy(short.text ~= "help me", "a line that still fits is dialected")
  eq(#sent(), 0, "one piece stays in the box for the game to send")
  eq(ns.Dialect.apply(text, "troll"), ns.Dialect.fit(ns.Dialect.applyWhole(text, "troll")),
    "Mummer's own lines are still cut to a chat line")
end)

test("live rewriting never pushes the box past one chat message", function()
  local ns = setup()
  ns.Store.updateVoice(ns.Store.voice().key, { dialect = "troll", dialectLive = true })
  ns.DialectChat.enable(true)
  local box = plainBox("")
  local rewrites = 0
  while #box.text + 5 <= 255 do   -- the game's box takes no more than one message
    local typed = box.text .. "help "
    box.text = typed
    ns.DialectChat.translateLive(box)
    if box.text ~= typed then rewrites = rewrites + 1 end
    truthy(#box.text <= 255, "the box holds at most 255 bytes, not " .. #box.text)
  end
  truthy(rewrites > 0, "words are still rewritten while they fit")
end)

-- Every ["key"] = written twice inside one table of the dialect source, as "key (line n)". In a table
-- constructor the later entry silently replaces the earlier one.
local function repeatedKeys(src, firstLine)
  local found, stack, line, i = {}, {}, firstLine or 1, 1
  while i <= #src do
    local c = src:sub(i, i)
    if c == "\n" then
      line = line + 1
    elseif src:sub(i, i + 1) == "--" then
      i = (src:find("\n", i, true) or #src + 1) - 1
    elseif c == '"' or c == "'" then
      local j = i + 1
      while src:sub(j, j) ~= c do j = j + (src:sub(j, j) == "\\" and 2 or 1) end
      local key = src:sub(i + 1, j - 1)
      local keyed = src:sub(i - 1, i - 1) == "[" and src:find("^%]%s*=", j + 1) ~= nil
      local seen = stack[#stack]
      if keyed and seen then
        if seen[key] then found[#found + 1] = key .. " (line " .. line .. ")" end
        seen[key] = true
      end
      i = j
    elseif c == "{" then
      stack[#stack + 1] = {}
    elseif c == "}" then
      stack[#stack] = nil
    end
    i = i + 1
  end
  return found
end

test("no dialect word table lists a word twice", function()
  local src = READ_FILE("Core/Dialect.lua")
  local a = src:find("local DIALECTS = {", 1, true)
  local b = src:find("\n-- A rule list the player builds", 1, true)
  truthy(a and b, "the dialect table is found")
  eq(#repeatedKeys('{ ["a"] = 1, ["b"] = { ["a"] = 2 }, ["a"] = 3 }'), 1, "the scan finds a repeat")
  local firstLine = select(2, src:sub(1, a):gsub("\n", "")) + 1
  eq(table.concat(repeatedKeys(src:sub(a, b), firstLine), ", "), "", "words listed twice")
end)

test("words once listed twice now read as the sentence means", function()
  local ns = setup()
  eq(ns.Dialect.apply("I will be right back.", "troll"), "Me goin' to be right on back again.")
  eq(ns.Dialect.apply("You are right.", "troll"), "Ya be right on.")
  eq(ns.Dialect.apply("You are slow.", "troll"), "Ya be easy-easy.")
  eq(ns.Dialect.apply("I will change.", "troll"), "Me goin' to be changin'.")
  eq(ns.Dialect.apply("I need a drink.", "stranglethorn"), "I be needin' a rum.")
  eq(ns.Dialect.apply("I look at you.", "stranglethorn"), "I be lookin' at ya.")
  eq(ns.Dialect.apply("Things change.", "dwarf"), "Thin's changin'.")
  eq(ns.Dialect.apply("Back to work.", "dwarf"), "Back to craft.")
end)
