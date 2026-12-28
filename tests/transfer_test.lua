-- The import and export dialogs, the first-run welcome and /mum export and import.

local function loaded(db)
  local ns = fresh()
  local saved = ns.Store.load(db or {}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  return ns, saved
end

local function slash(text) SlashCmdList.MUMMER(text) end

-- A voice with a Greeting (one line) and a Farewell, and a moment on the Greeting.
local function voice(ns)
  local greet = assert(ns.Store.addScene("Greeting"))
  ns.Store.addLine(greet.id, "New line")
  local bye = assert(ns.Store.addScene("Farewell"))
  ns.Store.addLine(bye.id, "Goodbye")
  ns.Store.addMoment("combat.enter", greet.id, {})
  return greet, bye
end

local function shown(widget) return widget and visible(widget.frame) end

----------------------------------------------------------------------------------------------------
-- Export
----------------------------------------------------------------------------------------------------

test("/mum export Greeting opens the window and the export dialog, its text the scene, selected", function()
  local ns = loaded()
  voice(ns)
  slash("export Greeting")
  truthy(ns.Window.isOpen(), "the window opened")
  local dialog = ns.Transfer.export
  truthy(dialog and visible(dialog.frame), "the export dialog")
  local text = dialog.area:get()
  local data = assert(ns.Pack.decode(text))
  eq(data.kind, "scene"); eq(#data.scenes, 1); eq(data.scenes[1].name, "Greeting")
  eq(data.scenes[1].lines[1].text, "New line")
  eq(focused(), dialog.area.edit, "the text has the focus")
  eq(dialog.area.edit.highlight[1], 0); eq(dialog.area.edit.highlight[2], #text, "all of it selected")
  truthy(findText(dialog.frame, ns.L.EXPORT_COPY_HINT), "Press Ctrl+C to copy")
  typeInto(dialog.area.edit, "changed")
  eq(dialog.area:get(), text, "read-only: typing puts the pack back")
  click(dialog.close.frame)
  eq(visible(dialog.frame), false)
  slash("export")
  truthy(visible(dialog.frame))
  eq(ns.Pack.decode(dialog.area:get()).kind, "voice", "no name: the whole voice")
  ns.Window.close(); ns.Window.open()
  eq(visible(dialog.frame), false, "closing the window closed the dialog")
  slash("export")
  key("ESCAPE")   -- the box lets go of the keyboard
  key("ESCAPE")   -- and the dialog closes
  eq(visible(dialog.frame), false, "Escape closes it")
  truthy(ns.Window.isOpen(), "the window stays")
  slash("export Nope")
  eq(printed()[1], ns.L("NO_SCENE", "Nope"))
  eq(#printed(), 0)
end)

----------------------------------------------------------------------------------------------------
-- Import
----------------------------------------------------------------------------------------------------

test("a valid voice pack shows the summary and Add as a new voice creates it and shows its first scene", function()
  local ns = loaded()
  voice(ns)
  local text = assert(ns.Pack.exportVoice(ns.Store.voice().key))
  local before = #ns.Store.voices()
  local home = ns.Store.voice().key
  slash("import")
  local dialog = ns.Transfer.import
  truthy(ns.Window.isOpen()); truthy(visible(dialog.frame))
  eq(focused(), dialog.area.edit, "ready to paste into")
  eq(shown(dialog.newVoice) or shown(dialog.merge) or shown(dialog.replace), false, "no buttons before a pack")
  paste(dialog.area.edit, text)
  tick(0.3)
  eq(dialog.status.text, "Voice pack: 2 scenes, 1 moment. 2 scene names are already in use.")
  truthy(shown(dialog.newVoice)); truthy(shown(dialog.merge)); truthy(shown(dialog.replace))
  printed()
  click(dialog.newVoice.frame)
  eq(visible(dialog.frame), false, "closed")
  eq(#ns.Store.voices(), before + 1, "a new voice")
  local made = ns.Store.voice()
  truthy(made.key ~= home, "switched to it")
  eq(#made.scenes, 2); eq(#made.moments, 1)
  eq(ns.ScenePage.sceneId(), made.scenes[1].id, "its first scene is shown")
  eq(ns.Store.scene(ns.ScenePage.sceneId()).name, "Greeting")
  local lines = printed()
  eq(#lines, 1, "one line")
  truthy(lines[1]:find(made.name, 1, true))
end)

test("a damaged paste shows the error and no buttons; Add to this voice adds the scene under a free name", function()
  local ns = loaded()
  voice(ns)
  local text = assert(ns.Pack.exportScene(ns.Store.scene("Greeting").id))
  slash("import")
  local dialog = ns.Transfer.import
  paste(dialog.area.edit, text:sub(1, #text - 6))
  tick(0.3)
  eq(dialog.status.text, ns.L("PACK_DAMAGED"))
  truthy(visible(dialog.status.frame))
  eq(shown(dialog.newVoice) or shown(dialog.merge) or shown(dialog.replace), false, "no buttons")
  dialog.area:set("")
  paste(dialog.area.edit, "hello")
  tick(0.3)
  eq(dialog.status.text, ns.L("PACK_NOT_OURS"))
  eq(shown(dialog.merge), false)
  dialog.area:set("")
  paste(dialog.area.edit, text)
  tick(0.3)
  eq(dialog.status.text, "Scene pack: 1 scene, 1 moment. 1 scene name is already in use.")
  eq(shown(dialog.newVoice), false, "a scene pack is not a voice")
  truthy(shown(dialog.merge)); truthy(shown(dialog.replace))
  printed()
  click(dialog.merge.frame)
  eq(visible(dialog.frame), false)
  local added = ns.Store.scene("Greeting 2")
  truthy(added, "added under a free name")
  eq(ns.ScenePage.sceneId(), added.id, "and shown")
  eq(#printed(), 1)
end)

test("replacing a scene while its page is open asks first, then draws the new lines", function()
  local ns = loaded()
  local greet = voice(ns)
  local text = assert(ns.Pack.exportScene(greet.id))
  local line = ns.Store.scene(greet.id).lines[1]
  ns.Store.updateLine(greet.id, line.id, { text = "Old line" })
  ns.Window.showScene(greet.id)
  local page = ns.ScenePage.frame
  truthy(findText(page, "Old line"))
  slash("import")
  local dialog = ns.Transfer.import
  paste(dialog.area.edit, text)
  tick(0.3)
  truthy(shown(dialog.replace))
  click(dialog.replace.frame)
  local confirm = ns.Transfer.lastConfirm
  truthy(confirm and visible(confirm.shade), "a question first")
  eq(ns.Store.scene(greet.id).lines[1].text, "Old line", "nothing yet")
  printed()
  click(confirm.yes.frame)
  eq(visible(dialog.frame), false)
  local now = ns.Store.scene("Greeting")
  eq(now.lines[1].text, "New line")
  eq(ns.ScenePage.sceneId(), now.id, "the page shows the replacement")
  truthy(findText(page, "New line"), "drawn again with the new lines")
  eq(findText(page, "Old line"), nil)
  eq(#ns.Store.voice().scenes, 2, "replaced, not added")
  eq(#printed(), 1)
end)

test("pasting 190,000 bytes runs Pack.plan once per pause, not once per piece", function()
  local ns = loaded()
  voice(ns)
  local text = assert(ns.Pack.exportVoice(ns.Store.voice().key))
  text = text .. string.rep(" ", 190000 - #text)
  eq(#text, 190000)
  local plans = 0
  local plan = ns.Pack.plan
  ns.Pack.plan = function(...) plans = plans + 1 return plan(...) end
  slash("import")
  local dialog = ns.Transfer.import
  paste(dialog.area.edit, text:sub(1, 120000), 20)
  tick(0.2)
  eq(plans, 0, "still arriving")
  paste(dialog.area.edit, text:sub(120001), 10)
  tick(0.2)
  eq(plans, 0, "the pause starts again with each piece")
  tick(0.15)
  eq(plans, 1, "once, after the pause")
  tick(1); tick(1)
  eq(plans, 1, "and not again while nothing changes")
  truthy(dialog.status.text:find("Voice pack", 1, true))
  ns.Pack.plan = plan
end)

test("the mode buttons go as soon as the text changes, and apply refuses a mode the fresh plan does not allow", function()
  local ns = loaded()
  local greet = voice(ns)
  local voiceText = assert(ns.Pack.exportVoice(ns.Store.voice().key))
  local sceneText = assert(ns.Pack.exportScene(greet.id))
  local before = #ns.Store.voices()
  slash("import")
  local dialog = ns.Transfer.import
  paste(dialog.area.edit, voiceText)
  tick(0.3)
  truthy(shown(dialog.newVoice), "a voice pack offers a new voice")
  -- Quickly swapped for a scene pack: nothing is offered until it has been checked.
  typeInto(dialog.area.edit, sceneText)
  eq(shown(dialog.newVoice) or shown(dialog.merge) or shown(dialog.replace), false, "the buttons go at once")
  eq(ns.Transfer.apply("newVoice"), false, "the old plan's mode is refused")
  eq(#ns.Store.voices(), before, "no voice made")
  tick(0.3)
  eq(shown(dialog.newVoice), false); truthy(shown(dialog.merge)); truthy(shown(dialog.replace))
  eq(ns.Transfer.apply("newVoice"), false, "a scene pack cannot be a new voice")
  eq(#ns.Store.voices(), before)
  truthy(visible(dialog.frame), "still open")
  -- The clashing scene is renamed while the dialog is open: checked again, nothing to replace.
  truthy(ns.Store.updateScene(greet.id, { name = "Hello" }))
  eq(shown(dialog.replace), false, "re-planned on store.changed")
  truthy(shown(dialog.merge))
  eq(ns.Transfer.apply("replace"), false, "replace refused when nothing clashes")
  eq(ns.Store.scene(greet.id).name, "Hello", "nothing replaced")
  eq(#ns.Store.voice().scenes, 2)
  eq(#printed(), 0)
end)

----------------------------------------------------------------------------------------------------
-- Welcome
----------------------------------------------------------------------------------------------------

test("the first-run welcome stays until dismissed, across reloads, and stays dismissed after", function()
  local ns, saved = loaded()
  voice(ns)
  eq(ns.Store.settings().seenWelcome, false)
  truthy(ns.Window.open("scene"))
  local P = ns.ScenePage
  local w = P.welcome
  truthy(w and visible(w.frame), "the welcome")
  eq(ns.Store.settings().seenWelcome, false, "opening is not seeing it")
  truthy(findText(w.frame, ns.L.WELCOME_LINES)); truthy(findText(w.frame, ns.L.WELCOME_MOMENT))
  truthy(findText(w.frame, ns.L.WELCOME_WHEEL))
  truthy(within(w.frame, P.frame))
  for _, part in ipairs({ w.title.frame, w.lines[1].frame, w.lines[2].frame, w.lines[3].frame }) do
    truthy(within(part, w.frame)); eq(overlap(part, w.dismiss.frame), false)
  end
  eq(overlap(w.frame, P.header.frame), false, "above the header, not over it")
  ns.Window.close(); ns.Window.open("scene")
  truthy(visible(w.frame), "still there after closing and opening")
  local ns2, saved2 = loaded(saved)
  ns2.Window.open("scene")
  local w2 = ns2.ScenePage.welcome
  truthy(w2 and visible(w2.frame), "and after a reload, not yet dismissed")
  click(w2.dismiss.frame)
  eq(visible(w2.frame), false)
  eq(ns2.Store.settings().seenWelcome, true, "saved when dismissed")
  ns2.Window.close(); ns2.Window.open("scene")
  eq(visible(w2.frame), false, "stays dismissed")
  local ns3 = loaded(saved2)
  ns3.Window.open("scene")
  eq(ns3.ScenePage.welcome ~= nil and visible(ns3.ScenePage.welcome.frame), false, "not after a reload")
end)

test("the welcome's wheel line opens the Wheel view", function()
  local ns = loaded()
  voice(ns)
  truthy(ns.Window.open("scene"))
  local w = ns.ScenePage.welcome
  truthy(findText(w.frame, ns.L.WELCOME_WHEEL))
  truthy(within(w.wheelLink, w.frame))
  click(w.wheelLink)
  eq(ns.Window.current(), "wheel")
  eq(#printed(), 0)
end)

test("the welcome's wheel line lights up and explains itself under the mouse", function()
  local ns = loaded()
  voice(ns)
  truthy(ns.Window.open("scene"))
  local w = ns.ScenePage.welcome
  local link, line = w.wheelLink, w.lines[3]
  local function color() return table.concat({ line.fontString:GetTextColor() }, ",") end
  local ink, accent = table.concat({ ns.Theme.color("ink") }, ","), table.concat({ ns.Theme.color("accent") }, ",")
  eq(color(), ink); eq(visible(w.wheelUnderline), false)
  link:GetScript("OnEnter")(link)
  eq(color(), accent, "the line takes the accent color")
  truthy(visible(w.wheelUnderline), "and is underlined")
  truthy(within(w.wheelUnderline, w.frame))
  eq(GameTooltip:IsShown(), true); eq(GameTooltip.lines[1].text, ns.L.WELCOME_WHEEL_TIP)
  link:GetScript("OnLeave")(link)
  eq(color(), ink); eq(visible(w.wheelUnderline), false); eq(GameTooltip:IsShown(), false)
  eq(#printed(), 0)
end)

test("making or editing something with the window open counts as having seen the welcome", function()
  local ns, saved = loaded()
  local greet = voice(ns)
  eq(ns.Store.settings().seenWelcome, false, "edits before the window opened do not count")
  truthy(ns.Window.open("scene"))
  truthy(visible(ns.ScenePage.welcome.frame))
  ns.Store.useVoice(ns.Store.voice().key)
  eq(ns.Store.settings().seenWelcome, false, "choosing a voice is not an edit")
  ns.Store.addLine(greet.id, "Another")
  eq(ns.Store.settings().seenWelcome, true, "saved")
  truthy(visible(ns.ScenePage.welcome.frame), "not snatched away mid-edit")
  ns.Window.close(); ns.Window.open("scene")
  eq(visible(ns.ScenePage.welcome.frame), false, "gone the next time the window opens")
  local ns2 = loaded(saved)
  ns2.Window.open("scene")
  eq(ns2.ScenePage.welcome ~= nil and visible(ns2.ScenePage.welcome.frame), false, "and after a reload")
end)

----------------------------------------------------------------------------------------------------
-- Layout
----------------------------------------------------------------------------------------------------

test("smallest window, each theme: the dialogs stay on the screen and inside the window, parts apart", function()
  local ns = loaded({ settings = { window = { w = 720, h = 460, scale = 1.5 } } })
  voice(ns)
  local text = assert(ns.Pack.exportVoice(ns.Store.voice().key))
  local function check(dialog, label)
    truthy(within(dialog.frame, UIParent), label .. ": on the screen")
    truthy(within(dialog.frame, ns.Window.frame), label .. ": inside the window")
    local parts = {}
    for _, p in ipairs(dialog.parts()) do if visible(p) then parts[#parts + 1] = p end end
    truthy(#parts >= 4, label .. ": its parts")
    for i = 1, #parts do
      truthy(within(parts[i], dialog.frame), label .. ": part " .. i .. " inside")
      for j = i + 1, #parts do eq(overlap(parts[i], parts[j]), false, label .. ": parts " .. i .. ", " .. j) end
    end
  end
  for _, theme in ipairs(ns.Theme.list()) do
    truthy(ns.Theme.use(theme.name))
    slash("import")
    local dialog = ns.Transfer.import
    if dialog.area:get() == "" then paste(dialog.area.edit, text); tick(0.3) end
    truthy(shown(dialog.newVoice) and shown(dialog.merge) and shown(dialog.replace), theme.name .. ": three buttons")
    check(dialog, theme.name .. " import")
    slash("export")
    eq(visible(dialog.frame), false, "one dialog at a time")
    check(ns.Transfer.export, theme.name .. " export")
  end
  eq(#printed(), 0)
end)

guardedTest("voice import offers automatic replies only with consent and remaps both scenes on merge", function()
  local ns = loaded()
  local greet, bye = voice(ns)
  ns.Store.addReply(greet.id, "farewell", bye.id, true)
  local text = assert(ns.Pack.exportVoice(ns.Store.voice().key))
  local function import(accept)
    ns.Transfer.showImport()
    local dialog = ns.Transfer.import
    dialog.area:set(text)
    ns.Transfer.check()
    truthy(shown(dialog.replies))
    eq(dialog.replies:get(), false)
    if accept then click(dialog.replies.frame) end
    click(dialog.merge.frame)
    local scenes = ns.Store.voice().scenes
    return scenes[#scenes - 1], scenes[#scenes]
  end
  local a, b = import(true)
  eq(a.replies[1].sceneId, b.id)
  eq(a.replies[1].afterScene, true)
  eq(import(false).replies, nil)
end)

guardedTest("import button bar indents with dialog padding and keeps replies opt-in across replans", function()
  local ns = loaded()
  local greet, bye = voice(ns)
  ns.Store.addReply(greet.id, "farewell", bye.id, true)
  local text = assert(ns.Pack.exportVoice(ns.Store.voice().key))
  ns.Transfer.showImport()
  local dialog = ns.Transfer.import
  dialog.area:set(text)
  ns.Transfer.check()
  local pad = ns.Theme.metric("pad")
  eq(dialog.buttonBar:GetLeft() - dialog.panel.frame:GetLeft(), pad, "button bar indented by pad")
  click(dialog.replies.frame)
  eq(dialog.replies:get(), true)
  ns.Bus.emit("persona.changed")
  eq(dialog.replies:get(), true, "replan preserves user opt-in")
end)
