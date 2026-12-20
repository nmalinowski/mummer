-- The breadcrumbs, the record of actions the game blocked, leaving a forbidden feature off on that
-- build, debug messages and the report (Core/Debug.lua, /mum debug, Settings > Troubleshooting).

local BUILD = "12.0.7.65000"   -- the mocked client's GetBuildInfo, as Debug.build() keys it

local function loaded(db, opts)
  opts = opts or {}
  local ns = fresh()
  speakAtOnce(ns)
  ns.Store.load(db or {}, {}, "Aria-Realm")
  ns.Store.setSetting("setupDone", true)   -- the first-run setup and What's new have their own tests
  ns.Store.setSetting("newsSeen", ns.News.VERSION)
  if opts.addon then ns.Bus.emit("addon.loaded") end
  return ns
end

local function slash(text) SlashCmdList.MUMMER(text) end

local function has(list, text)
  for _, line in ipairs(list) do if line:find(text, 1, true) then return true end end
  return false
end

local function keyboardFrame()
  for _, f in ipairs(MOCK.frames) do if f.scripts.OnKeyUp then return f end end
end

----------------------------------------------------------------------------------------------------
-- Breadcrumbs
----------------------------------------------------------------------------------------------------

test("run names the call while it runs, returns what it returns and passes an error on", function()
  local ns = loaded()
  local D = ns.Debug
  local seen
  local a, b = D.run("SetBinding", function(x) seen = D.during(); return x, 2 end, 1)
  eq(a, 1); eq(b, 2); eq(seen, "SetBinding")
  eq(D.during(), "SetBinding", "a block reported a moment later still counts")
  advance(2)
  eq(D.during(), nil)
  local ok, err = pcall(D.run, "SaveBindings", function() error("boom", 0) end)
  eq(ok, false); eq(err, "boom")
  advance(2)
  eq(D.during(), nil, "cleared after an error too")
end)

----------------------------------------------------------------------------------------------------
-- Recording
----------------------------------------------------------------------------------------------------

test("a forbidden keyboard call is recorded, said once in chat, and left off on this build from then on", function()
  MOCK.forbidden = { SetPropagateKeyboardInput = true }
  local db = {}
  local ns = loaded(db)
  eq(#MOCK.forbids, 1)
  local records = ns.Store.diagnostics()
  eq(#records, 1)
  local record = records[1]
  eq(record.event, "ADDON_ACTION_FORBIDDEN"); eq(record.func, "SetPropagateKeyboardInput()"); eq(record.during, "SetPropagateKeyboardInput")
  eq(record.build, BUILD); eq(record.flavor, "retail"); eq(record.lasting, true); truthy(record.at); truthy(record.date)
  eq(ns.Store.blockedFor(BUILD).SetPropagateKeyboardInput, true)
  eq(ns.Debug.isBlocked("SetPropagateKeyboardInput"), true)
  advance(0)
  local out = printed()
  eq(#out, 1)
  eq(out[1], ns.L("DEBUG_BLOCKED_NOTICE", "SetPropagateKeyboardInput()", "SetPropagateKeyboardInput"))
  -- The next load on the same build: the call is not made, the click still sends a waiting line.
  MOCK.reset()
  MOCK.forbidden = { SetPropagateKeyboardInput = true }
  local ns2 = loaded(db)
  eq(#MOCK.forbids, 0, "not tried again")
  eq(MOCK.propagateCalls, nil); eq(keyboardFrame(), nil)
  eq(#printed(), 0)
  outdoors(ns2)
  local scene = ns2.Store.addScene("S"); ns2.Store.addLine(scene.id, "hi")
  eq(ns2.Speaker.play(ns2.Store.scene(scene.id), {}), "primed")
  WorldFrame.scripts.OnMouseUp(WorldFrame, "LeftButton")
  eq(#sent(), 1)
  -- On another build it is tried again.
  MOCK.reset()
  MOCK.buildInfo = { "12.0.8", "66000", "Jan 1 2027", 120008 }
  loaded(db)
  eq(MOCK.propagateCalls, 1)
end)

test("an event forbidden before the saved data is loaded is kept once it is, and that event is not registered again", function()
  MOCK.forbidden = { PLAYER_DEAD = true }
  local db = {}
  local ns = loaded(db)
  local record = ns.Store.diagnostics()[1]
  truthy(record, "recorded")
  eq(record.during, "RegisterEvent PLAYER_DEAD"); eq(record.lasting, true)
  eq(ns.Store.blockedFor(BUILD)["RegisterEvent PLAYER_DEAD"], true)
  advance(0)
  eq(#printed(), 1, "one notice for the lot")
  MOCK.reset()
  MOCK.forbidden = { PLAYER_DEAD = true }
  local ns2 = loaded(db)
  eq(ns2.Client.supports("PLAYER_DEAD"), false)
  eq(ns2.Client.refusal().why, "blocked")
  eq(ns2.Client.listen("PLAYER_DEAD", function() end), false)
  local missing
  for _, item in ipairs(ns2.Moments.unavailable()) do if item.def.type == "combat.death" then missing = item end end
  truthy(missing, "the death moment is unavailable")
  eq(missing.why.why, "blocked"); eq(missing.why.event, "PLAYER_DEAD")
  local before = #MOCK.forbids
  ns2.Moments.define(ns2.Moments.def("combat.death"))
  eq(#MOCK.forbids, before, "the probe never registers it")
end)

test("another addon's block is not ours; a block in combat or of a chat line is recorded but nothing is left off", function()
  local ns = loaded()
  fire("ADDON_ACTION_FORBIDDEN", "SomeOtherAddon", "CastSpellByName()")
  eq(#ns.Store.diagnostics(), 0); eq(#printed(), 0)
  WORLD.combat = true
  ns.Debug.run("SetBinding", function() fire("ADDON_ACTION_BLOCKED", "Mummer", "SetBinding()") end)
  WORLD.combat = false
  local record = ns.Store.diagnostics()[1]
  eq(record.event, "ADDON_ACTION_BLOCKED"); eq(record.combat, true); eq(record.lasting, nil)
  eq(ns.Debug.isBlocked("SetBinding"), false)
  MOCK.forbidden = { SendChatMessage = true }
  ns.Client.chat("hello", "SAY")
  record = ns.Store.diagnostics()[1]
  eq(record.during, "SendChatMessage SAY"); eq(record.lasting, nil)
  eq(ns.Store.blockedFor(BUILD), nil)
  -- A block with no breadcrumb is kept as it came.
  advance(5)
  fire("ADDON_ACTION_FORBIDDEN", "Mummer", "UNKNOWN()")
  eq(ns.Store.diagnostics()[1].during, nil)
end)

test("the chat notice is held to one per 30 seconds; the records are kept to the newest 20", function()
  local ns = loaded()
  for i = 1, 3 do fire("ADDON_ACTION_FORBIDDEN", "Mummer", "F" .. i .. "()") end
  advance(0)
  eq(#printed(), 1)
  advance(31)
  fire("ADDON_ACTION_FORBIDDEN", "Mummer", "G()")
  advance(0)
  eq(#printed(), 1)
  for i = 1, 30 do fire("ADDON_ACTION_BLOCKED", "Mummer", "H" .. i .. "()") end
  eq(#ns.Store.diagnostics(), 20)
  eq(ns.Store.diagnostics()[1].func, "H30()")
end)

test("the chat notice of a block is printed on the next frame, never inside the block's handler", function()
  for _, debugOn in ipairs({ false, true }) do
    local ns = loaded()
    ns.Store.setDebug(debugOn)
    printed()
    local during
    ns.Debug.run("SendChatMessage SAY", function()
      local base = #MOCK.printedList   -- with debug on, the breadcrumb's own trace line is there
      fire("ADDON_ACTION_BLOCKED", "Mummer", "SendChatMessage()")
      during = #MOCK.printedList - base
    end)
    eq(during, 0, "nothing printed while the blocked call is under way")
    eq(#printed(), debugOn and 1 or 0, "nor straight after the handler (only the breadcrumb's trace)")
    eq(ns.Store.diagnostics()[1].func, "SendChatMessage()", "the record is kept at once")
    advance(0)
    eq(printed()[1], ns.L("DEBUG_BLOCKED_NOTICE", "SendChatMessage()", "SendChatMessage SAY"))
  end
end)

test("Debug.blocks counts this addon's blocks and no one else's", function()
  local ns = loaded()
  local before = ns.Debug.blocks()
  fire("ADDON_ACTION_BLOCKED", "SomeOtherAddon", "CastSpellByName()")
  eq(ns.Debug.blocks(), before)
  fire("ADDON_ACTION_BLOCKED", "Mummer", "SendChatMessage()")
  fire("ADDON_ACTION_FORBIDDEN", "Mummer", "SetBinding()")
  eq(ns.Debug.blocks(), before + 2)
end)

test("a blocked override binding leaves the wheel's page keys off; the mouse wheel still turns pages", function()
  local ns = loaded(nil, { addon = true })
  ns.Store.setBlocked(BUILD, "SetOverrideBindingClick")
  ns.Store.addPage()
  local s = ns.Store.addScene("Page two"); ns.Store.addLine(s.id, "two")
  mouseTo(512, 384); Mummer_Wheel("down")
  eq(next(MOCK.overrides), nil)
  wheel(ns.Wheel.body, -1)
  eq(ns.Wheel.page, 2)
  Mummer_Wheel("up")
  eq(#printed(), 0)
end)

test("a blocked binding call leaves Set key saying to use the game's Key Bindings", function()
  MOCK.globals = { EMOTE1_TOKEN = "WAVE", EMOTE1_CMD1 = "/wave" }
  local ns = loaded(nil, { addon = true })
  ns.Store.setBlocked(BUILD, "SetBinding")
  truthy(ns.Window.open("wheel"))
  local V = ns.WheelView
  click(V.setKey.frame)
  eq(MOCK.propagateCalls ~= nil and MOCK.propagateCalls > 1, false, "the catcher never takes the keyboard")
  truthy(findText(V.frame, ns.L.WHEELVIEW_BIND_FAILED))
  eq(GetBindingKey("MUMMER_WHEEL"), nil)
end)

----------------------------------------------------------------------------------------------------
-- /mum debug and the report
----------------------------------------------------------------------------------------------------

test("/mum debug toggles debug messages, on and off set them, and anything else says how", function()
  local ns = loaded()
  eq(ns.Store.settings().debug, false)
  slash("debug")
  eq(ns.Store.settings().debug, true); eq(printed()[1], ns.L("SLASH_DEBUG_ON"))
  slash("debug")
  eq(ns.Store.settings().debug, false); eq(printed()[1], ns.L("SLASH_DEBUG_OFF"))
  slash("debug ON"); eq(ns.Store.settings().debug, true)
  slash("debug off"); eq(ns.Store.settings().debug, false)
  printed()
  slash("debug what")
  eq(printed()[1], ns.L("SLASH_DEBUG_USAGE"))
  local scene, err = ns.Store.addScene("Debug me")
  eq(scene, nil); eq(err, ns.L("SCENE_NAME_RESERVED"))
end)

test("the report names the client, the moments it cannot have and why, what was blocked and what is off", function()
  local ns = loaded()
  printed()
  local out = ns.Debug.report()
  eq(#printed(), #out)
  truthy(has(out, ns.L("DEBUG_REPORT_CLIENT", "retail", "12.0.7", "65000", "120007")))
  truthy(has(out, ns.L("DEBUG_REPORT_MOMENT", ns.L["MOMENT_combat.kill"], "combat.kill",
    ns.L("DEBUG_WHY_CLOSED", "COMBAT_LOG_EVENT_UNFILTERED"))), "the kill moment, closed")
  truthy(has(out, ns.L("DEBUG_REPORT_NO_RECORDS"))); truthy(has(out, ns.L("DEBUG_REPORT_NONE_OFF")))
  ns.Debug.run("SetBinding", function() fire("ADDON_ACTION_FORBIDDEN", "Mummer", "SetBinding()") end)
  printed()
  slash("debug report")
  out = printed()
  truthy(has(out, ns.L("DEBUG_REPORT_RECORDS", 1)))
  truthy(has(out, "SetBinding(), during SetBinding (build " .. BUILD .. ")"))
  truthy(has(out, ns.L("DEBUG_REPORT_OFF_HERE", "SetBinding")))
  slash("debug reset")
  eq(printed()[1], ns.L("SLASH_DEBUG_RESET"))
  eq(#ns.Store.diagnostics(), 0); eq(ns.Store.blockedFor(BUILD), nil); eq(ns.Debug.isBlocked("SetBinding"), false)
  -- On a client whose combat log is open, every moment except the Forever-only one is there.
  MOCK.reset()
  MOCK.flavor = "mop"
  local ns2 = loaded()
  local report = ns2.Debug.report()
  eq(has(report, ns2.L("DEBUG_REPORT_ALL_MOMENTS")), false)
  local weather
  for _, def in ipairs(ns2.Moments.unavailable()) do if def.def.type == "world.weather" then weather = def end end
  truthy(weather, "the weather moment is not offered on Mists")
end)

----------------------------------------------------------------------------------------------------
-- Debug messages
----------------------------------------------------------------------------------------------------

local function momentSetup()
  local ns = loaded()
  ns.random = function() return 1 end
  ns.Pacing.set("custom")
  local scene = ns.Store.addScene("Greeting")
  ns.Store.addLine(scene.id, "Hello there")
  local m = ns.Store.addMoment("combat.enter", scene.id)
  ns.Store.updateMoment(m.id, { chance = 100, cooldown = 60 })
  printed()
  return ns, scene, m
end

test("with debug on each moment says what became of it and each line how it was sent", function()
  local ns, scene = momentSetup()
  local prefix = "|cff88ccff" .. ns.L.DEBUG_PREFIX .. "|r "
  fire("PLAYER_REGEN_DISABLED")
  eq(#printed(), 0, "nothing while debug is off")
  advance(70)
  ns.Store.setDebug(true)
  fire("PLAYER_REGEN_DISABLED")
  local out = printed()
  truthy(has(out, prefix .. ns.L("DEBUG_MOMENT", "combat.enter", "Greeting", ns.L("LOG_SAID", "Greeting", "Hello there"))))
  truthy(has(out, prefix .. ns.L("DEBUG_SEND", "SAY", ns.L.DEBUG_NO_HARDWARE, ns.L.DEBUG_ALOUD)))
  truthy(has(out, prefix .. ns.L("DEBUG_MARK", "SendChatMessage SAY")))
  fire("PLAYER_REGEN_DISABLED")
  truthy(has(printed(), ns.L("LOG_COOLDOWN", "Greeting", 60)), "a skip says why")
  fire("PLAYER_REGEN_DISABLED")
  eq(#printed(), 0, "the same line within a second is not printed again")
  advance(2)
  fire("PLAYER_REGEN_DISABLED")
  eq(#printed(), 1)
  -- Outdoors with chat restricted: held, then sent on the key press.
  advance(70)
  outdoors(ns)
  fire("PLAYER_REGEN_DISABLED")
  truthy(has(printed(), ns.L("LOG_PRIMED", "Greeting")))
  ns.Prime.flush()
  truthy(has(printed(), ns.L("DEBUG_SEND", "SAY", ns.L.DEBUG_HARDWARE, ns.L.DEBUG_PRIMED)))
  ns.Store.setDebug(false)
  advance(70)
  fire("PLAYER_REGEN_DISABLED")
  eq(#printed(), 0)
end)

test("a moment whose line the game blocks logs blocked, says so in debug, and holds no timers", function()
  local ns, scene = momentSetup()
  ns.Store.setDebug(true)
  printed()
  MOCK.forbidden = { SendChatMessage = true }
  fire("PLAYER_REGEN_DISABLED")
  local entry = ns.Log.entries()[1]
  eq(entry.outcome, "blocked")
  local out = printed()
  local prefix = "|cff88ccff" .. ns.L.DEBUG_PREFIX .. "|r "
  truthy(has(out, prefix .. ns.L("DEBUG_MOMENT", "combat.enter", "Greeting", ns.L("LOG_BLOCKED", "Greeting"))))
  eq(has(out, ns.L("LOG_SAID", "Greeting", "Hello there")), false, "never 'Said a line'")
  eq(has(out, ns.L("DEBUG_SEND", "SAY", ns.L.DEBUG_NO_HARDWARE, ns.L.DEBUG_ALOUD)), false)
  MOCK.forbidden = nil
  advance(2)
  fire("PLAYER_REGEN_DISABLED")
  eq(ns.Log.entries()[1].outcome, "said", "neither the moment's cooldown nor the global window started")
end)

----------------------------------------------------------------------------------------------------
-- Settings
----------------------------------------------------------------------------------------------------

test("Settings, Troubleshooting: the debug check saves and Show report prints the report", function()
  local ns = loaded(nil, { addon = true })
  truthy(ns.Window.open("settings", "troubleshooting"))
  local S = ns.SettingsView
  local T = S.troubleshooting
  S.reveal(T.debug.frame)
  eq(T.debug:get(), false)
  click(T.debug.frame)
  eq(ns.Store.settings().debug, true)
  slash("debug off")
  printed()
  eq(T.debug:get(), false, "follows /mum debug")
  S.reveal(T.report.frame)
  click(T.report.frame)
  truthy(has(printed(), ns.L("DEBUG_REPORT_HEADING", ns.Client.addonVersion())))
end)

test("a block in the moment after a call ended is recorded with its name but leaves nothing off", function()
  local ns = loaded()
  ns.Debug.run("SetBinding", function() end)
  fire("ADDON_ACTION_FORBIDDEN", "Mummer", "SomethingElse()")
  local record = ns.Store.diagnostics()[1]
  eq(record.during, "SetBinding", "the record still names the call just made")
  eq(record.lasting, nil, "but it was not in progress, so it is not blamed for good")
  eq(ns.Debug.isBlocked("SetBinding"), false)
  -- The same block while the call is under way is left off on this build.
  ns.Debug.run("SetBinding", function() fire("ADDON_ACTION_FORBIDDEN", "Mummer", "SetBinding()") end)
  eq(ns.Store.diagnostics()[1].lasting, true)
  eq(ns.Debug.isBlocked("SetBinding"), true)
end)

test("/mum debug menu and /mum debug dialect run the checks; /mum menu and /mum dialect are no commands", function()
  local ns = loaded()
  printed()
  local forced = 0
  ns.GameMenu = { force = function() forced = forced + 1 end, report = function() return { "menu line" } end }
  slash("debug menu")
  eq(forced, 1)
  truthy(has(printed(), "menu line"))
  slash("debug dialect")
  local out = printed()
  eq(out[#out], ns.L("SLASH_DEBUG_DIALECT_RULES", "0", "0"), "the page is built and its rules counted")
  eq(out[1], ns.L("SLASH_DEBUG_DIALECT_VIEW", "nil"))
  ns.GameMenu = nil
  slash("debug menu")
  eq(printed()[1], ns.L("SLASH_DEBUG_MENU_MISSING"))
  -- A scene whose name starts with either word plays.
  local scene = ns.Store.addScene("Dialect practice")
  ns.Store.addLine(scene.id, "Practising.")
  local menu = ns.Store.addScene("Menu of the day")
  ns.Store.addLine(menu.id, "Today's stew.")
  WORLD.instance = true
  sent()
  slash("dialect practice")
  slash("menu of the day")
  local out2 = sent()
  eq(#out2, 2)
  eq(out2[1].text, "Practising."); eq(out2[2].text, "Today's stew.")
  WORLD.instance = false
end)
