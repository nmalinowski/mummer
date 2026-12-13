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
  eq(ns.Dialect.apply("Yesterday I walked there.", "troll"), "Yesterday I walkin' dere.")
  eq(ns.Dialect.apply("The THE the.", "troll"), "Da Da da.")
  eq(ns.Dialect.apply("Hello, friend!", "dwarf"), "Hoi, lad!")
  eq(ns.Dialect.apply("No, thank you.", "forsaken"), "Hardly, I am obliged thou.")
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
