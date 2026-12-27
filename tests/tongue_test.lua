-- The tongue builder: word rules that win over the scramble list, the schema and store fields,
-- the share code, and the builder view.
local test = guardedTest   -- every test here also fails on an error the guard caught and printed

local function loaded(db)
  local ns = fresh()
  ns.Store.load(db or {}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  return ns
end

local function settings(ns, arg)
  truthy(ns.Window.open("settings", arg))
  eq(ns.Window.current(), "settings")
  return ns.SettingsView
end

-- Bring a part of the settings page into view, as a player would by scrolling to it.
local function reveal(S, frame)
  S.reveal(frame)
  truthy(visible(frame), "scrolled into view")
end

-- The visible builder row showing saved rule index.
local function tongueRow(V, index)
  for _, row in ipairs(V.list.rows) do
    if row:IsShown() and row.item and row.item.index == index then return row end
  end
end

----------------------------------------------------------------------------------------------------
-- The engine: rules first, the scramble list behind them
----------------------------------------------------------------------------------------------------

test("a rule replaces its whole word and matches the word's case", function()
  local ns = fresh()
  local rules = { { from = "hello", to = "howzit" } }
  eq(ns.Tongue.scramble("hello there", nil, rules), "howzit there")
  eq(ns.Tongue.scramble("Hello there", nil, rules), "Howzit there")
  eq(ns.Tongue.scramble("HELLO there", nil, rules), "HOWZIT there")
  eq(ns.Tongue.scramble("say hello!", nil, rules), "say howzit!")
end)

test("a rule matches whole words only, case-blind", function()
  local ns = fresh()
  local rules = { { from = "He", to = "x" } }
  eq(ns.Tongue.scramble("he hello HE", nil, rules), "x hello X", "HE keeps its capitals, as matchCase always has")
end)

test("a word no rule names takes the scramble list, as before", function()
  local ns = fresh()
  local words = { "alpha", "beta" }
  local once = ns.Tongue.scramble("hello there", words)
  eq(ns.Tongue.scramble("hello there", words), once, "the same words scramble the same way")
  truthy(once ~= "hello there", "the list still scrambles")
  for word in once:gmatch("[%w]+") do
    local lower = word:lower()
    truthy(lower == "alpha" or lower == "beta", "every word comes from the list: " .. word)
  end
  -- Rules win over the list, and the words behind them still scramble.
  local mixed = ns.Tongue.scramble("hello there", words, { { from = "hello", to = "howzit" } })
  eq(mixed:match("^howzit "), "howzit ", "the rule wins")
  truthy(mixed ~= "howzit there", "the word behind the rule still scrambles")
end)

test("a phrase rule replaces whole words with nothing but whitespace between", function()
  local ns = fresh()
  local rules = { { from = "never mind", to = "xy zz" } }
  eq(ns.Tongue.scramble("you never mind me", nil, rules), "you xy zz me")
  eq(ns.Tongue.scramble("you never  mind me", nil, rules), "you xy zz me", "any whitespace gap")
  eq(ns.Tongue.scramble("you never, mind me", nil, rules), "you never, mind me", "a comma breaks the phrase")
  eq(ns.Tongue.scramble("never mind", nil, rules), "xy zz")
end)

test("the longest from wins, and the first rule for a word wins", function()
  local ns = fresh()
  local rules = { { from = "never", to = "a" }, { from = "never mind", to = "b c" } }
  eq(ns.Tongue.scramble("never mind", nil, rules), "b c")
  eq(ns.Tongue.scramble("never again", nil, rules), "a again")
  local dup = { { from = "hi", to = "a" }, { from = "hi", to = "b" }, { from = "never mind", to = "x" }, { from = "never  mind", to = "y" } }
  eq(ns.Tongue.scramble("hi", nil, dup), "a", "the first rule for a word wins")
  eq(ns.Tongue.scramble("never mind", nil, dup), "x", "the same words spelled with other spacing are one rule")
end)

test("half-typed and unusable rules do nothing, and neither list nor rules changes nothing", function()
  local ns = fresh()
  eq(ns.Tongue.scramble("hi there", nil, { { from = "hi", to = "" }, { from = "hi!", to = "x" }, { from = "", to = "x" } }), "hi there")
  eq(ns.Tongue.scramble("hi there", nil, nil), "hi there")
  eq(ns.Tongue.scramble("hi there", {}, {}), "hi there")
  eq(ns.Tongue.scramble("hi there", "not a table", nil), "hi there")
  eq(ns.Tongue.scramble(5, { "a" }, nil), 5)
end)

test("scrambleText applies a voice's rules and words and shields its keep-words", function()
  local ns = loaded()
  local voice = { tongueWords = { "alpha" }, tongueRules = { { from = "hello", to = "howzit" } }, keepWords = { "friend" } }
  eq(ns.Tongue.scrambleText("hello friend there", voice), "howzit friend alpha")
  eq(ns.Tongue.scrambleText("hello (friend) there", voice):find("(friend)", 1, true) ~= nil, true, "an aside stays")
end)

----------------------------------------------------------------------------------------------------
-- Tongue.ready with rules
----------------------------------------------------------------------------------------------------

test("a tongue is ready with rules alone, and not with unusable rules alone", function()
  local ns = fresh()
  local function voice(fields)
    local v = { tongueOn = true, tongueName = "Old", tongueWords = {}, tongueRules = {} }
    for k, value in pairs(fields or {}) do v[k] = value end
    return v
  end
  eq(ns.Tongue.ready(voice({ tongueWords = { "alpha" } })), true, "the word list alone, as before")
  eq(ns.Tongue.ready(voice({ tongueRules = { { from = "hi", to = "a" } } })), true, "rules alone")
  eq(ns.Tongue.ready(voice({ tongueRules = { { from = "hi", to = "" } } })), false, "a half-typed rule is not a tongue")
  eq(ns.Tongue.ready(voice({ tongueRules = { { from = "hi!", to = "a" } } })), false, "an unmatchable from is not a tongue")
  eq(ns.Tongue.ready(voice({ tongueName = "" })), false, "no name")
  eq(ns.Tongue.ready(voice({ tongueOn = false })), false, "switched off")
  eq(ns.Tongue.ready(voice()), false, "neither list nor rules")
end)

----------------------------------------------------------------------------------------------------
-- Schema and store
----------------------------------------------------------------------------------------------------

test("an old saved voice gains empty rules, and dirty rules are cleaned", function()
  local ns = fresh()
  local db = ns.Store.load({}, {}, "Aria-Realm")
  local key = db.chars["Aria-Realm"]
  local voice = db.voices[key]
  -- An old save has no rules field at all: repair adds an empty list.
  voice.tongueRules = nil
  local repaired = ns.Schema.repair(db, {})
  eq(#repaired.voices[key].tongueRules, 0, "an old voice gains empty rules")
  -- Dirty rules are cleaned: a non-table row dropped, sides trimmed, table rows kept even half-typed.
  voice.tongueRules = { { from = "  hi  ", to = " a " }, "junk", { from = "yo" }, { from = 5, to = "x" } }
  local cleaned = ns.Schema.repair(db, {})
  local rules = cleaned.voices[key].tongueRules
  eq(#rules, 3, "the junk row is dropped and the table rows are kept")
  eq(rules[1].from, "hi"); eq(rules[1].to, "a")
  eq(rules[2].from, "yo"); eq(rules[2].to, "")
  eq(rules[3].from, ""); eq(rules[3].to, "x", "a side that is not a string is kept empty")
end)

test("updateVoice saves rules cleaned, and a duplicated voice copies them deep", function()
  local ns = loaded()
  local key = ns.Store.voice().key
  ns.Store.updateVoice(key, { tongueRules = { { from = " hi ", to = " a " }, "junk" } })
  eq(#ns.Store.voice().tongueRules, 1)
  eq(ns.Store.voice().tongueRules[1].from, "hi")
  local copy = ns.Store.duplicateVoice(key, "Copy")
  eq(#copy.tongueRules, 1, "the copy carries the rules")
  copy.tongueRules[1].to = "changed"
  eq(ns.Store.voice().tongueRules[1].to, "a", "the copy's rules are its own tables")
end)

----------------------------------------------------------------------------------------------------
-- The share code
----------------------------------------------------------------------------------------------------

test("a tongue code carries its rules, and an old code reads with none", function()
  local ns = fresh()
  local code = ns.ShareCode.tongueCode("Old", { "alpha" }, { { from = "hi", to = "a" }, { from = "never mind", to = "b c" } })
  truthy(ns.ShareCode.isTongue(code))
  local read = ns.ShareCode.readTongue(code)
  eq(read.name, "Old")
  eq(read.words[1], "alpha")
  eq(#read.rules, 2)
  eq(read.rules[1].from, "hi"); eq(read.rules[1].to, "a")
  eq(read.rules[2].from, "never mind"); eq(read.rules[2].to, "b c")
  -- A code written before rules existed reads with an empty rule list.
  local old = ns.ShareCode.tongueCode("Old", { "alpha" })
  local readOld = ns.ShareCode.readTongue(old)
  eq(readOld.name, "Old"); eq(#readOld.rules, 0)
  -- A rules-only code round-trips, and a damaged code is refused.
  local onlyRules = ns.ShareCode.tongueCode("New", {}, { { from = "hi", to = "a" } })
  local readOnly = ns.ShareCode.readTongue(onlyRules)
  eq(readOnly.name, "New"); eq(#readOnly.words, 0); eq(readOnly.rules[1].to, "a")
  eq(ns.ShareCode.readTongue(onlyRules:gsub("a", "b", 1)), nil, "a damaged code is refused")
end)

----------------------------------------------------------------------------------------------------
-- The builder view
----------------------------------------------------------------------------------------------------

test("the tongue builder adds rules, names the tongue and previews them", function()
  local ns = loaded()
  local S = settings(ns, "voices")
  reveal(S, S.voices.openTongue.frame)
  click(S.voices.openTongue.frame)
  eq(ns.Window.current(), "tongue")
  local V = ns.TongueView
  click(V.addButton.frame)
  eq(#ns.Store.voice().tongueRules, 1, "a rule row was added")
  local row = tongueRow(V, 1)
  truthy(row and row:IsShown())
  typeInto(row.from.edit, "hello")
  typeInto(row.to.edit, "howzit")
  local voice = ns.Store.voice()
  eq(voice.tongueRules[1].to, "howzit", "the rule is saved as it is typed")
  eq(voice.tongueName, ns.L.TONGUE_DEFAULT_NAME, "the first rule names the tongue")
  eq(voice.tongueOn, false, "typing a rule does not switch the tongue on")
  typeInto(V.previewIn.edit, "Hello there.")
  eq(textOf(V.previewOut.frame), "Howzit there.")
  -- The search narrows the list.
  typeInto(V.filter.edit, "zzz")
  eq(#V.list.items, 0)
  typeInto(V.filter.edit, "hel")
  eq(#V.list.items, 1)
end)

test("the use toggle switches the tongue on and names it when it has no name", function()
  local ns = loaded()
  truthy(ns.Window.open("tongue"))
  local V = ns.TongueView
  click(V.use.frame)
  eq(ns.Store.voice().tongueOn, true)
  eq(ns.Store.voice().tongueName, ns.L.TONGUE_DEFAULT_NAME)
  click(V.use.frame)
  eq(ns.Store.voice().tongueOn, false)
  eq(ns.Store.voice().tongueName, ns.L.TONGUE_DEFAULT_NAME, "the name is kept")
end)

test("the builder shares a code with the rules and pastes a code or a list back", function()
  local ns = loaded()
  truthy(ns.Window.open("tongue"))
  local V = ns.TongueView
  local key = ns.Store.voice().key
  ns.Store.updateVoice(key, { tongueName = "Old", tongueWords = { "alpha" },
    tongueRules = { { from = "hello", to = "howzit" } } })
  click(V.shareButton.frame)
  local read = ns.ShareCode.readTongue(V.paste.area:get())
  eq(read.name, "Old"); eq(read.words[1], "alpha"); eq(read.rules[1].to, "howzit")
  -- Paste a different code back: it replaces the name, words and rules.
  click(V.paste.cancel.frame)
  click(V.pasteButton.frame)
  typeInto(V.paste.area.edit, ns.ShareCode.tongueCode("New", { "beta" }, { { from = "yo", to = "oy" } }))
  click(V.paste.add.frame)
  local voice = ns.Store.voice()
  eq(voice.tongueName, "New"); eq(voice.tongueWords[1], "beta")
  eq(#voice.tongueRules, 1); eq(voice.tongueRules[1].from, "yo")
  -- Paste a plain list: one rule per line, no second rule for a word already there.
  click(V.pasteButton.frame)
  typeInto(V.paste.area.edit, "yo = again\nnever mind = xy zz\nnever mind = other")
  click(V.paste.add.frame)
  local rules = ns.Store.voice().tongueRules
  eq(#rules, 2, "the word already ruled is not added twice")
  eq(rules[2].from, "never mind"); eq(rules[2].to, "xy zz")
end)

test("the builder says when a from can never match, and clears it when fixed", function()
  local ns = loaded()
  truthy(ns.Window.open("tongue"))
  local V = ns.TongueView
  click(V.addButton.frame)
  local row = tongueRow(V, 1)
  typeInto(row.from.edit, "hello!")
  eq(V.notice, ns.L.TONGUE_RULE_BAD)
  eq(textOf(V.hint.frame), ns.L.TONGUE_RULE_BAD, "the hint says it")
  typeInto(row.from.edit, "hello")
  eq(V.notice, nil)
  eq(textOf(V.hint.frame), ns.L.TONGUE_RULES_TIP, "the hint goes back to the tip")
end)

test("Tongue: removing another rule while typing never sends the typing into a different rule", function()
  local ns = loaded()
  truthy(ns.Window.open("tongue"))
  local V = ns.TongueView
  ns.Store.updateVoice(ns.Store.voice().key, { tongueRules = {
    { from = "one", to = "1" }, { from = "two", to = "2" }, { from = "three", to = "3" }, { from = "four", to = "4" },
  } })
  V.rebuild()
  local row = tongueRow(V, 3)
  typeInto(row.from.edit, "thre")
  click(tongueRow(V, 1).del.frame)   -- a click on a button keeps an edit box's focus in the game
  truthy(focused() ~= row.from.edit, "the box lets the focus go")
  if focused() == row.from.edit then typeKeys(row.from.edit, "e") end
  local w = ns.Store.voice().tongueRules
  eq(#w, 3); eq(w[2].from, "thre"); eq(w[3].from, "four", "the rule that moved up is untouched")
  eq(row.from:get(), w[row.item.index].from, "the row shows the rule it holds")
end)

test("the builder only offers a code a player can import", function()
  local ns = loaded()
  ns.Window.open("tongue")
  local V = ns.TongueView
  click(V.shareButton.frame)
  eq(V.paste.frame:IsShown(), false)
  eq(textOf(V.hint.frame), ns.L.TONGUE_SHARE_INCOMPLETE)
  ns.Store.updateVoice(ns.Store.voice().key, { tongueName = "Old", tongueRules = { { from = "hi", to = "" } } })
  click(V.shareButton.frame)
  eq(V.paste.frame:IsShown(), false)
  ns.Store.updateVoice(ns.Store.voice().key, { tongueWords = { "alpha" } })
  click(V.shareButton.frame)
  truthy(ns.ShareCode.readTongue(V.paste.area:get()))
  eq(textOf(V.hint.frame), ns.L.TONGUE_RULES_TIP)
end)

test("Tongue.join uses DEFAULT_CHAT_FRAME:RemoveChannel when global ChatFrame_RemoveChannel is absent", function()
  local ns = loaded()
  local removed, joined
  JoinTemporaryChannel = function() joined = true end
  GetChannelName = function(arg)
    if arg == 1 then return 1, "General" end
    return joined and 5 or 0
  end
  DEFAULT_CHAT_FRAME = { RemoveChannel = function(_, name) removed = name end }
  ChatFrame_RemoveChannel = nil
  ns.Tongue.join()
  eq(removed, ns.Tongue.channelName(), "frame:RemoveChannel hides the tongue channel")
end)

test("Dialect.affect leaves control token markers untouched", function()
  local ns = loaded()
  local raw = "Hi \1\17\2 there"
  eq(ns.Dialect.affect(raw, "smashed", "badly"), raw)
end)
