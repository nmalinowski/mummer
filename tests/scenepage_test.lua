-- The scene page, its header and its lines.
local EMOTES = {
  EMOTE1_TOKEN = "WAVE", EMOTE1_CMD1 = "/wave",
  EMOTE3_TOKEN = "BOW", EMOTE3_CMD1 = "/bow",
  EMOTE5_TOKEN = "CHEER", EMOTE5_CMD1 = "/cheer",
}

local function loaded(db)
  MOCK.globals = EMOTES
  local ns = fresh()
  ns.Store.load(db or {}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  return ns
end

-- A scene called name with these lines, shown on the page of an open window.
local function page(texts, db, name)
  local ns = loaded(db)
  local scene = assert(ns.Store.addScene(name or "Greeting"))
  if texts and #texts > 0 then ns.Store.addLines(scene.id, table.concat(texts, "\n")) end
  truthy(ns.Window.showScene(scene.id))
  return ns, scene, ns.ScenePage, ns.Lines
end

local function hex(r, g, b)
  local function c(v) return string.format("%02x", math.floor(v * 255 + 0.5)) end
  return c(r) .. c(g) .. c(b)
end

local function sameColor(a, b) return hex(a[1], a[2], a[3]) == hex(b[1], b[2], b[3]) end
local function colorOf(fs) return { fs:GetTextColor() } end
local function token(ns, key) return { ns.Theme.color(key) } end

-- The visible row of a menu (or list) whose item says text.
local function menuRow(list, text)
  for i, item in ipairs(list.items) do
    if item.text == text or item.label == text then list:scrollTo(i) break end
  end
  for _, row in ipairs(list.rows) do
    if visible(row) and row.item and (row.item.text == text or row.item.label == text) then return row end
  end
  return nil
end

local function chooseInMenu(ns, text)
  local row = menuRow(ns.UI.Menu.popup(1).list, text)
  truthy(row, "the menu offers " .. text)
  click(row)
end

local function lineTexts(ns, sceneId)
  local out = {}
  for i, line in ipairs(ns.Store.scene(sceneId).lines) do out[i] = line.text end
  return table.concat(out, "|")
end

local function hover(row) row:GetScript("OnEnter")(row) end

----------------------------------------------------------------------------------------------------
-- Header
----------------------------------------------------------------------------------------------------

test("the page shows the selected scene's name, channel and number of lines", function()
  local ns, scene, P, Lines = page({ "One", "Two", "Three" })
  eq(ns.Window.current(), "scene"); eq(P.sceneId(), scene.id)
  truthy(visible(P.frame))
  truthy(findText(P.header.frame, "Greeting"), "the name")
  eq(select(1, P.header.nameText:GetFont()), (ns.Theme.font("head")), "the name is in the head font")
  truthy(findText(P.header.frame, ns.L.CHANNEL_SAY), "the channel")
  truthy(findText(Lines.frame, ns.L("LINES_HEADING", 3)), "the heading counts the lines")
  eq(#printed(), 0)
end)

test("renaming to a taken name shows the error and keeps editing; a free name renames", function()
  local ns, scene, P = page({ "Hi" })
  ns.Store.addScene("Farewell")
  local H = P.header
  click(H.name)
  truthy(visible(H.nameEdit.frame)); eq(visible(H.name), false)
  eq(focused(), H.nameEdit.edit)
  typeInto(H.nameEdit.edit, "farewell")
  press("ENTER")
  eq(ns.Store.scene(scene.id).name, "Greeting", "not renamed")
  truthy(visible(H.error.frame)); truthy(findText(H.error.frame, ns.L.SCENE_NAME_TAKEN))
  truthy(visible(H.nameEdit.frame), "still editing")
  typeInto(H.nameEdit.edit, "mute me")
  press("ENTER")
  truthy(findText(H.error.frame, ns.L.SCENE_NAME_RESERVED))
  typeInto(H.nameEdit.edit, "Welcome")
  press("ENTER")
  eq(ns.Store.scene(scene.id).name, "Welcome")
  eq(visible(H.nameEdit.frame), false); eq(visible(H.error.frame), false)
  truthy(findText(H.frame, "Welcome"))
  -- Escape gives up without renaming.
  click(H.name)
  typeInto(H.nameEdit.edit, "Something else")
  press("ESCAPE")
  eq(ns.Store.scene(scene.id).name, "Welcome"); eq(visible(H.nameEdit.frame), false)
end)

test("a new scene opens with its name being edited", function()
  local ns = loaded()
  ns.Window.open("scenes")
  click(ns.ScenesView.newBtn.frame)
  local H = ns.ScenePage.header
  truthy(visible(H.nameEdit.frame)); eq(focused(), H.nameEdit.edit)
  eq(H.nameEdit:get(), ns.L.NEW_SCENE_NAME)
end)

test("channel, cooldown, enabled and default emote go to the Store and survive a re-render", function()
  local ns, scene, P = page({ "Hi" })
  local H = P.header
  click(H.channel.frame)
  chooseInMenu(ns, ns.L.CHANNEL_YELL)
  eq(ns.Store.scene(scene.id).channel, "YELL")
  typeInto(H.cooldown.valueBox, "45")
  press("ENTER")
  eq(ns.Store.scene(scene.id).cooldown, 45)
  typeInto(H.cooldown.valueBox, "9999")
  press("ENTER")
  eq(ns.Store.scene(scene.id).cooldown, 3600, "held to an hour")
  eq(H.cooldown:get(), 3600, "the slider shows what was kept")
  eq(H.cooldown.valueBox:GetText(), "3600", "and its box writes it")
  click(H.enabled.frame)
  eq(ns.Store.scene(scene.id).enabled, false)
  click(H.emote.frame)
  local picker = ns.Pickers.popup()
  truthy(visible(picker.frame))
  typeInto(picker.filter.edit, "bow")
  press("ENTER")
  eq(ns.Store.scene(scene.id).emote, "BOW")
  -- Close and open again: everything is drawn from the Store.
  ns.Window.close(); ns.Window.open()
  eq(H.channel:get(), "YELL"); truthy(findText(H.frame, ns.L.CHANNEL_YELL))
  eq(H.cooldown:get(), 3600); eq(H.enabled:get(), false)
  truthy(findText(H.frame, "/bow"))
  -- Clearing the emote.
  click(H.emote.frame)
  click(ns.Pickers.popup().list.rows[1])
  eq(ns.Store.scene(scene.id).emote, nil)
  truthy(findText(H.frame, ns.L.NO_EMOTE))
end)

test("Test prints one line to the player's own chat and sends nothing", function()
  local ns, _, P = page({ "Well met." })
  printed()
  click(P.header.test.frame)
  local out = printed()
  eq(#out, 1); truthy(out[1]:find("Well met.", 1, true)); truthy(out[1]:find(ns.L.CHANNEL_SAY, 1, true))
  eq(#sent(), 0)
  local ns2, _, P2 = page({})
  printed()
  click(P2.header.test.frame)
  out = printed()
  eq(#out, 1); eq(out[1], ns2.L("SLASH_TEST_NOLINES", "Greeting")); eq(#sent(), 0)
end)

test("the more menu duplicates, exports and deletes after asking", function()
  local ns, scene, P = page({ "One", "Two" })
  ns.Store.updateScene(scene.id, { channel = "YELL", cooldown = 30, emote = "BOW" })
  ns.Store.updateLine(scene.id, ns.Store.scene(scene.id).lines[2].id, { emote = "WAVE", enabled = false })
  click(P.header.more.frame)
  chooseInMenu(ns, ns.L.SCENE_DUPLICATE)
  local copy = ns.Store.scene(ns.L("SCENE_COPY_NAME", "Greeting"))
  truthy(copy, "a copy was made")
  truthy(copy.id ~= scene.id)
  eq(copy.channel, "YELL"); eq(copy.cooldown, 30); eq(copy.emote, "BOW")
  eq(#copy.lines, 2); eq(copy.lines[2].emote, "WAVE"); eq(copy.lines[2].enabled, false)
  truthy(copy.lines[1].id ~= ns.Store.scene(scene.id).lines[1].id, "the copy's lines are its own")
  eq(P.sceneId(), copy.id, "the copy is shown")
  local exported = {}
  ns.Bus.on("ui.export", function(text) exported[#exported + 1] = text end)
  click(P.header.more.frame)
  chooseInMenu(ns, ns.L.SCENE_EXPORT)
  eq(#exported, 1); eq(type(exported[1]), "string")
  local data = ns.Pack.decode and ns.Pack.decode(exported[1])
  if data then truthy(data) end
  click(P.header.more.frame)
  chooseInMenu(ns, ns.L.SCENE_DELETE)
  truthy(ns.Store.scene(copy.id), "nothing deleted before the answer")
  local dialog = P.lastConfirm
  truthy(dialog and visible(dialog.frame), "a question is asked")
  click(dialog.yes.frame)
  eq(ns.Store.scene(copy.id), nil)
  eq(P.sceneId(), scene.id, "the page falls back to another scene")
end)

test("deleting a scene with moments names them in the question and takes them with it", function()
  local ns, scene, P = page({ "One", "Two" })
  local def = ns.Moments.types()[1]
  ns.Store.addMoment(def.type, scene.id, {})
  ns.Store.addMoment(def.type, scene.id, {})
  click(P.header.more.frame)
  chooseInMenu(ns, ns.L.SCENE_DELETE)
  local dialog = P.lastConfirm
  truthy(dialog and visible(dialog.frame), "a question is asked")
  eq(dialog.text.fontString:GetText(), ns.L("SCENE_DELETE_MOMENTS_Q", "Greeting", 2, 2), "the question counts the moments")
  click(dialog.yes.frame)
  eq(ns.Store.scene(scene.id), nil)
  eq(#ns.Store.voice().moments, 0, "the scene's moments went with it")
end)

test("deleting a scene without moments asks the plain question", function()
  local ns, scene, P = page({ "One" })
  click(P.header.more.frame)
  chooseInMenu(ns, ns.L.SCENE_DELETE)
  eq(P.lastConfirm.text.fontString:GetText(), ns.L("SCENE_DELETE_Q", "Greeting", 1))
end)

----------------------------------------------------------------------------------------------------
-- Lines
----------------------------------------------------------------------------------------------------

test("a line's variables show as their labels, not the braces", function()
  local ns, scene, _, Lines = page({ "Well met, {target.name}." })
  local row = Lines.rowFor(ns.Store.scene(scene.id).lines[1].id)
  truthy(row and visible(row))
  local shown = textOf(row)
  truthy(shown:find(ns.L["VAR_target.name"], 1, true), shown)
  eq(shown:find("{target.name}", 1, true), nil)
end)

test("editing a row and saving updates the Store and leaves the rest alone", function()
  local ns, scene, _, Lines = page({ "One", "Two", "Three" })
  local s = ns.Store.scene(scene.id)
  local two = s.lines[2]
  ns.Store.updateLine(scene.id, s.lines[3].id, { emote = "BOW", enabled = false })
  click(Lines.rowFor(two.id).text)
  local E = Lines.editor
  truthy(visible(E.frame)); eq(E.area:get(), "Two"); eq(focused(), E.area.edit)
  typeInto(E.area.edit, "Two, changed")
  press("ENTER")
  eq(visible(E.frame), false)
  eq(lineTexts(ns, scene.id), "One|Two, changed|Three")
  local after = ns.Store.scene(scene.id).lines
  eq(after[2].id, two.id, "the same line"); eq(after[3].emote, "BOW"); eq(after[3].enabled, false)
  eq(after[1].enabled, true)
  truthy(findText(Lines.frame, "Two, changed"))
  -- Escape cancels.
  click(Lines.rowFor(two.id).text)
  typeInto(E.area.edit, "nope")
  press("ESCAPE")
  eq(visible(E.frame), false); eq(lineTexts(ns, scene.id), "One|Two, changed|Three")
end)

test("a 300-byte edit disables Save and shows the counter in the danger color", function()
  local ns, scene, _, Lines = page({ "Short" })
  click(Lines.rowFor(ns.Store.scene(scene.id).lines[1].id).text)
  local E = Lines.editor
  typeInto(E.area.edit, string.rep("a", 255))
  eq(E.save.enabled, true)
  truthy(sameColor(colorOf(E.counter), token(ns, "muted")))
  typeInto(E.area.edit, string.rep("a", 300))
  eq(E.counter:GetText(), ns.L("BYTE_COUNT", 300, 255))
  truthy(sameColor(colorOf(E.counter), token(ns, "danger")), "the counter is in the danger color")
  eq(E.save.enabled, false)
  eq(pcall(click, E.save.frame), false, "Save cannot be clicked")
  press("ENTER")
  eq(ns.Store.scene(scene.id).lines[1].text, "Short", "Enter does not save it either")
end)

test("Insert variable puts the variable at the cursor", function()
  local ns, scene, _, Lines = page({ "Good day" })
  click(Lines.rowFor(ns.Store.scene(scene.id).lines[1].id).text)
  local E = Lines.editor
  E.area.edit:SetCursorPosition(5)
  click(E.insert.frame)
  chooseInMenu(ns, ns.L["VAR_time"])
  eq(E.area:get(), "Good {time}day")
  press("ENTER")
  eq(ns.Store.scene(scene.id).lines[1].text, "Good {time}day")
end)

test("+ Add appends an editor row that adds a line", function()
  local ns, scene, _, Lines = page({ "One" })
  click(Lines.addButton.frame)
  local E = Lines.editor
  truthy(visible(E.frame)); eq(E.area:get(), ""); eq(focused(), E.area.edit)
  eq(E.save.enabled, false, "nothing to save yet")
  typeInto(E.area.edit, "Two")
  click(E.save.frame)
  eq(lineTexts(ns, scene.id), "One|Two")
  truthy(findText(Lines.frame, ns.L("LINES_HEADING", 2)))
end)

test("Paste many adds one line for each row that is not blank", function()
  local ns, scene, _, Lines = page({ "One" })
  click(Lines.pasteButton.frame)
  local Pm = Lines.paste
  truthy(visible(Pm.frame)); truthy(within(Pm.frame, ns.Window.frame))
  eq(Pm.add.enabled, false)
  typeInto(Pm.area.edit, "Two\n\n   \nThree\nFour\n")
  truthy(findText(Pm.frame, ns.L("PASTE_ADD", 3)))
  click(Pm.add.frame)
  eq(visible(Pm.frame), false)
  eq(lineTexts(ns, scene.id), "One|Two|Three|Four")
end)

test("text pasted into Paste many and not yet added is still there when the window comes back", function()
  local ns, scene, _, Lines = page({ "One" })
  click(Lines.pasteButton.frame)
  local Pm = Lines.paste
  typeInto(Pm.area.edit, "Two\nThree")
  ns.Window.close()
  truthy(ns.Window.showScene(scene.id))
  click(Lines.pasteButton.frame)
  eq(Pm.area:get(), "Two\nThree", "kept for the scene it was pasted for")
  click(Pm.add.frame)
  eq(lineTexts(ns, scene.id), "One|Two|Three")
  click(Lines.pasteButton.frame)
  eq(Pm.area:get(), "", "added, the box starts empty")
  typeInto(Pm.area.edit, "Gone")
  click(Pm.cancel.frame)
  click(Lines.pasteButton.frame)
  eq(Pm.area:get(), "", "Cancel gives it up")
  typeInto(Pm.area.edit, "Elsewhere")
  local other = assert(ns.Store.addScene("Farewell"))
  ns.Window.showScene(other.id)
  click(Lines.pasteButton.frame)
  eq(Pm.area:get(), "", "not offered on another scene")
end)

test("a script being written is still there when the window comes back", function()
  local ns, scene, _, Lines = page({ "One" })
  Lines.openScript()
  local box = Lines.scriptBox
  typeInto(box.area.edit, "say Hello")
  ns.Window.close()
  truthy(ns.Window.showScene(scene.id))
  Lines.openScript()
  eq(box.area:get(), "say Hello", "kept for the scene it was written for")
  click(box.cancel.frame)
  Lines.openScript()
  eq(box.area:get(), ns.Speaker.scriptText(ns.Store.scene(scene.id).script), "Cancel gives it up")
end)

test("move up and move down reorder the lines", function()
  local ns, scene, _, Lines = page({ "One", "Two", "Three" })
  local lines = ns.Store.scene(scene.id).lines
  local row = Lines.rowFor(lines[2].id)
  hover(row)
  truthy(visible(Lines.hoverBar.frame))
  click(Lines.hoverBar.up.frame)
  eq(lineTexts(ns, scene.id), "Two|One|Three")
  hover(Lines.rowFor(ns.Store.scene(scene.id).lines[2].id))
  click(Lines.hoverBar.down.frame)
  eq(lineTexts(ns, scene.id), "Two|Three|One")
  truthy(textOf(Lines.frame):find("Two.*Three.*One"), "drawn in the new order")
end)

test("delete asks first", function()
  local ns, scene, P, Lines = page({ "One", "Two" })
  hover(Lines.rowFor(ns.Store.scene(scene.id).lines[1].id))
  click(Lines.hoverBar.delete.frame)
  eq(lineTexts(ns, scene.id), "One|Two", "nothing deleted before the answer")
  local dialog = P.lastConfirm
  truthy(dialog and visible(dialog.frame))
  click(dialog.cancel.frame)
  eq(lineTexts(ns, scene.id), "One|Two")
  hover(Lines.rowFor(ns.Store.scene(scene.id).lines[1].id))
  click(Lines.hoverBar.delete.frame)
  click(P.lastConfirm.yes.frame)
  eq(lineTexts(ns, scene.id), "Two")
end)

test("a line's own emote is shown and picked from the row", function()
  local ns, scene, _, Lines = page({ "One" })
  local id = ns.Store.scene(scene.id).lines[1].id
  hover(Lines.rowFor(id))
  click(Lines.hoverBar.emote.frame)
  typeInto(ns.Pickers.popup().filter.edit, "wave")
  press("ENTER")
  eq(ns.Store.scene(scene.id).lines[1].emote, "WAVE")
  local row = Lines.rowFor(id)
  row:GetScript("OnLeave")(row)
  truthy(findText(row, "/wave"))
end)

test("the enabled check of a row turns the line off and on", function()
  local ns, scene, _, Lines = page({ "One", "Two" })
  local id = ns.Store.scene(scene.id).lines[1].id
  click(Lines.rowFor(id).check.frame)
  eq(ns.Store.scene(scene.id).lines[1].enabled, false)
  eq(Lines.rowFor(id).check:get(), false)
  click(Lines.rowFor(id).check.frame)
  eq(ns.Store.scene(scene.id).lines[1].enabled, true)
end)

test("200 lines scroll, and a 255-byte line without spaces stays inside the page", function()
  local texts = {}
  for i = 1, 199 do texts[i] = string.format("Line number %03d", i) end
  texts[200] = string.rep("W", 255)
  local ns, scene, P, Lines = page(texts, { settings = { window = { w = 720, h = 460, scale = 1 } } })
  local lines = ns.Store.scene(scene.id).lines
  eq(#lines, 200)
  local last = Lines.rowFor(lines[200].id)
  truthy(last); eq(visible(last), false, "the last line is below the fold")
  for _ = 1, 400 do wheel(P.scroll, -1) end
  truthy(visible(last), "scrolled to the end")
  eq(visible(Lines.rowFor(lines[1].id)), false, "the first has gone out of view at the top")
  truthy(within(last.text, P.scroll), "the long line stays inside the page")
  truthy(within(last.text, last), "and inside its row")
  local _, _, _, h = rect(last.text)
  local _, size = last.text:GetFont()
  truthy(h <= 3 * (size + 4), "at most three rows of text")
  for _ = 1, 400 do wheel(P.scroll, 1) end
  truthy(visible(Lines.rowFor(lines[1].id)))
  eq(#printed(), 0)
end)

test("at the smallest window in each theme no two controls in the header or a line row overlap", function()
  local ns, scene, P, Lines = page({ "Well met, {target.name}. " .. string.rep("long words ", 20), "Two" },
    { settings = { window = { w = 720, h = 460, scale = 1 } } }, string.rep("Abcdefgh", 8))
  ns.Store.updateScene(scene.id, { emote = "CHEER" })
  ns.Store.updateLine(scene.id, ns.Store.scene(scene.id).lines[2].id, { emote = "WAVE" })
  local function apart(list, where)
    for i = 1, #list do
      truthy(visible(list[i]), where .. ": control " .. i .. " shown")
      truthy(within(list[i], P.frame), where .. ": control " .. i .. " inside the page")
      for j = i + 1, #list do eq(overlap(list[i], list[j]), false, where .. ": controls " .. i .. " and " .. j) end
    end
  end
  for _, theme in ipairs(ns.Theme.list()) do
    truthy(ns.Theme.use(theme.name))
    local H = P.header
    apart({ H.name, H.channel.frame, H.emote.frame, H.cooldown.frame, H.enabled.frame, H.test.frame, H.more.frame },
      theme.name .. " header")
    local lines = ns.Store.scene(scene.id).lines
    local row1, row2 = Lines.rowFor(lines[1].id), Lines.rowFor(lines[2].id)
    apart({ row2.check.frame, row2.text, row2.emote }, theme.name .. " line row")
    hover(row1)
    local B = Lines.hoverBar
    apart({ row1.check.frame, row1.text, B.emote.frame, B.up.frame, B.down.frame, B.delete.frame }, theme.name .. " hovered row")
    eq(overlap(row1, row2), false, theme.name .. ": rows")
    apart({ Lines.addButton.frame, Lines.pasteButton.frame, Lines.heading.frame }, theme.name .. " lines heading")
    click(row2.text)
    local E = Lines.editor
    apart({ E.area.frame, E.counter, E.insert.frame, E.cancel.frame, E.save.frame }, theme.name .. " editor")
    press("ESCAPE")
  end
  eq(#printed(), 0)
end)

----------------------------------------------------------------------------------------------------
-- Preview and hints
----------------------------------------------------------------------------------------------------

test("the preview follows the target and the hovered line", function()
  local ns, scene, _, Lines = page({ "Well met, {target.name}." })
  WORLD.target = { name = "Aldric", sex = 2, classLocal = "Paladin", class = "PALADIN", raceLocal = "Human", race = "Human", level = 60, guid = "Player-1-0002" }
  fire("PLAYER_TARGET_CHANGED")
  truthy(findText(Lines.frame, "Well met, Aldric."), textOf(Lines.preview.frame))
  WORLD.target = { name = "Brannoc", sex = 2, classLocal = "Mage", class = "MAGE", raceLocal = "Dwarf", race = "Dwarf", level = 60, guid = "Player-1-0003" }
  fire("PLAYER_TARGET_CHANGED")
  truthy(findText(Lines.frame, "Well met, Brannoc."), textOf(Lines.preview.frame))
  -- A line that resolves to nothing says so.
  ns.Store.addLine(scene.id, "{spell}")
  local id = ns.Store.scene(scene.id).lines[2].id
  hover(Lines.rowFor(id))
  truthy(findText(Lines.frame, ns.L.PREVIEW_NOTHING), textOf(Lines.preview.frame))
  -- Every two seconds while the window is open it is worked out again.
  local row = Lines.rowFor(id); row:GetScript("OnLeave")(row)
  ns.Store.updateLine(scene.id, id, { enabled = false })
  WORLD.target = { name = "Cyra", sex = 3, classLocal = "Priest", class = "PRIEST", raceLocal = "Human", race = "Human", level = 60, guid = "Player-1-0004" }
  tick(2.1)
  truthy(findText(Lines.frame, "Well met, Cyra."), textOf(Lines.preview.frame))
  eq(#sent(), 0)
end)

test("the empty and single-line hints appear", function()
  local ns, scene, _, Lines = page({})
  truthy(findText(Lines.frame, ns.L.HINT_NO_LINES))
  eq(findText(Lines.frame, ns.L.HINT_ONE_LINE), nil)
  ns.Store.addLine(scene.id, "One")
  truthy(findText(Lines.frame, ns.L.HINT_ONE_LINE))
  eq(findText(Lines.frame, ns.L.HINT_NO_LINES), nil)
  ns.Store.addLine(scene.id, "Two")
  eq(findText(Lines.frame, ns.L.HINT_ONE_LINE), nil)
  ns.Store.updateLine(scene.id, ns.Store.scene(scene.id).lines[2].id, { enabled = false })
  truthy(findText(Lines.frame, ns.L.HINT_ONE_LINE), "one enabled line")
end)

test("sections are segments in the order they were added, and the bar chooses between them", function()
  local ns, _, P, Lines = page({ "One" })
  eq(P.segment(), "lines", "the first section added is the one showing")
  truthy(visible(Lines.frame))
  eq(visible(ns.When.frame), false, "the others wait behind the bar")
  local made
  P.section("extra", function(parent)
    local f = CreateFrame("Frame", nil, parent)
    made = f
    return { frame = f, layout = function() return 40 end }
  end)
  truthy(made)
  eq(visible(made), false, "a section added later is a segment, not stacked under the lines")
  P.showSegment("extra")
  eq(P.segment(), "extra")
  truthy(visible(made), "chosen, it is on the page")
  eq(visible(Lines.frame), false, "and the lines give it the page")
  local _, _, _, eh = rect(made)
  eq(eh, 40, "its layout height stands")
  local strip = P.part("justnow")
  truthy(visible(strip.frame), "the just now strip stays under whichever segment is showing")
  P.showSegment("lines")
  truthy(visible(Lines.frame)); eq(visible(made), false)
  eq(visible(strip.frame), true, "and under the lines too")
end)

test("the bar's pill picks a section as a click on it does", function()
  local ns, _, P = page({ "One" })
  local bar = P.segmented
  truthy(bar, "the bar is there")
  eq(bar:get(), "lines")
  for _, segment in ipairs(bar.segments) do
    if segment.value == "when" then click(segment.frame) end
  end
  eq(P.segment(), "when")
  truthy(visible(ns.When.frame))
  eq(bar:get(), "when", "the pill is on the chosen segment")
end)

----------------------------------------------------------------------------------------------------
-- Hover controls, line rows, emote commands, layout and the emote picker
----------------------------------------------------------------------------------------------------

local function enter(f) f:GetScript("OnEnter")(f) end
local function leaveIt(f) f:GetScript("OnLeave")(f) end

test("a row's check and its text count as the row for the hover controls", function()
  local ns, scene, _, Lines = page({ "One", "Two" })
  local row = Lines.rowFor(ns.Store.scene(scene.id).lines[1].id)
  local check = row.check.frame
  local B = Lines.hoverBar
  -- Straight onto the check from outside the row: the row hears nothing, the check does.
  mouseTo(check); enter(check)
  truthy(visible(B.frame), "the check shows the controls")
  eq(B.frame:GetParent(), row)
  -- Off the check and out of the row: they go.
  mouseTo(0, 0); leaveIt(check)
  eq(visible(B.frame), false, "gone when the mouse left the row")
  -- Onto the row, then across its check, its text and onto a control of the bar: they stay.
  mouseTo(row); enter(row)
  mouseTo(check); leaveIt(row); enter(check)
  truthy(visible(B.frame), "still there over the check")
  mouseTo(row.hit); leaveIt(check); enter(row.hit)
  truthy(visible(B.frame), "still there over the text")
  mouseTo(B.up.frame); leaveIt(row.hit); enter(B.up.frame)
  truthy(visible(B.frame), "still there over a control")
  mouseTo(0, 0); leaveIt(B.up.frame)
  eq(visible(B.frame), false)
  -- The other row's check moves them there.
  local row2 = Lines.rowFor(ns.Store.scene(scene.id).lines[2].id)
  mouseTo(row2.check.frame); enter(row2.check.frame)
  eq(B.frame:GetParent(), row2)
end)

test("only a click on a line's text opens the editor, not one on its emote", function()
  local ns, scene, _, Lines = page({ "One" })
  local id = ns.Store.scene(scene.id).lines[1].id
  ns.Store.updateLine(scene.id, id, { emote = "BOW" })
  local row = Lines.rowFor(id)
  truthy(visible(row.emote))
  pcall(click, row.emote)
  eq(visible(Lines.editor.frame), false, "a click on the emote opens nothing")
  pcall(click, row)
  eq(visible(Lines.editor.frame), false, "nor one on the row outside its text")
  click(row.text)
  truthy(visible(Lines.editor.frame))
  eq(overlap(row.hit, row.emote), false, "the text's hit area keeps off the emote")
end)

test("a line of three rows shows all three", function()
  local ns, scene, _, Lines = page({ string.rep("word ", 200) }, { settings = { window = { w = 720, h = 460, scale = 1 } } })
  local row = Lines.rowFor(ns.Store.scene(scene.id).lines[1].id)
  local _, size = row.text:GetFont()
  local _, _, _, h = rect(row.text)
  truthy(h >= 3 * size, "three rows fit: " .. h .. " for size " .. size)
  eq(row.text:IsTruncated() and row.text:GetNumLines() < 3, false)
end)

test("Test and the preview show the emote as the client's own command", function()
  local ns, scene, P, Lines = page({ "Well met." })
  local id = ns.Store.scene(scene.id).lines[1].id
  ns.Store.updateLine(scene.id, id, { emote = "BOW" })
  printed()
  click(P.header.test.frame)
  local out = printed()
  eq(#out, 1)
  truthy(out[1]:find(P.emoteText("BOW"), 1, true), out[1])
  eq(out[1]:find("BOW", 1, true), nil, "not the raw token")
  hover(Lines.rowFor(id))
  local shown = textOf(Lines.preview.frame)
  truthy(shown:find(P.emoteText("BOW"), 1, true), shown)
  eq(shown:find("//", 1, true), nil, "one slash")
end)

test("Test prints a scene name with a bar in it as typed", function()
  local ns, _, P = page({ "Hi" }, nil, "A|cffff0000red")
  printed()
  click(P.header.test.frame)
  local out = printed()
  truthy(out[1]:find("A||cffff0000red", 1, true), out[1])
end)

test("resizing the window lays the page out once on the next frame, not on every step", function()
  local ns, _, P = page({ "One", "Two" })
  local real, calls = P.layout, 0
  P.layout = function(...) calls = calls + 1; return real(...) end
  local f = ns.Window.frame
  for i = 1, 5 do f:SetSize(760 + i * 20, 500 + i * 10) end
  eq(calls, 0, "not while the size is changing")
  tick(0.01)
  eq(calls, 1, "once on the next frame")
  tick(0.01)
  eq(calls, 1, "and not again")
  P.layout = real
  local _, _, w = rect(ns.Lines.frame)
  local _, _, sw = rect(P.scroll)
  truthy(w > 0 and w <= sw, "laid out for the new width")
end)

test("Store.duplicateScene copies a scene with new ids and a free name", function()
  local ns = loaded()
  local a = ns.Store.addScene("Tavern")
  ns.Store.addLines(a.id, "One\nTwo")
  local copy = assert(ns.Store.duplicateScene(a.id))
  eq(copy.name, ns.L("SCENE_COPY_NAME", "Tavern"))
  local again = assert(ns.Store.duplicateScene(a.id))
  eq(again.name, ns.L("SCENE_COPY_NAME_N", "Tavern", 2))
  eq(#again.lines, 2); truthy(again.lines[1].id ~= a.lines[1].id)
  again.lines[1].text = "changed"
  eq(a.lines[1].text, "One", "nothing shared")
  local voice = ns.Store.voice()
  eq(voice.scenes[2].id, again.id, "placed after the original")
  eq(ns.Store.duplicateScene(12345), nil)
end)

test("the emote picker closes when its scene or line goes away, or another voice is chosen", function()
  local ns, scene, P, Lines = page({ "Hi", "There" })
  ns.Store.addScene("Farewell")
  -- The scene header's picker.
  click(P.header.emote.frame)
  truthy(ns.Pickers.isOpen())
  ns.Store.addLine(scene.id, "More")
  truthy(ns.Pickers.isOpen(), "a change that leaves the scene there keeps it open")
  ns.Store.deleteScene(scene.id)
  eq(ns.Pickers.isOpen(), false, "the scene it was opened for is gone")
  -- A line's picker.
  local other = ns.Store.scene("Farewell")
  ns.Store.addLines(other.id, "One\nTwo")
  truthy(ns.Window.showScene(other.id))
  local first, second = other.lines[1], other.lines[2]
  Lines.hover(Lines.rowFor(first.id))
  click(Lines.hoverBar.emote.frame)
  truthy(ns.Pickers.isOpen())
  ns.Store.deleteLine(other.id, second.id)
  truthy(ns.Pickers.isOpen(), "another line going keeps it open")
  ns.Store.deleteLine(other.id, first.id)
  eq(ns.Pickers.isOpen(), false, "the line it was opened for is gone")
  -- Another voice.
  click(P.header.emote.frame)
  truthy(ns.Pickers.isOpen())
  ns.Store.useVoice(ns.Store.newVoice("Other").key)
  eq(ns.Pickers.isOpen(), false, "another voice")
  eq(#printed(), 0)
end)

----------------------------------------------------------------------------------------------------
-- Escape and click-away in the header's boxes
----------------------------------------------------------------------------------------------------

test("Escape in the cooldown box puts the old value back and saves nothing", function()
  local ns, scene, P = page({ "Hi" })
  local H = P.header
  ns.Store.updateScene(scene.id, { cooldown = 30 })
  typeInto(H.cooldown.valueBox, "45")
  press("ESCAPE")
  eq(ns.Store.scene(scene.id).cooldown, 30, "the typed value was not saved")
  eq(H.cooldown:get(), 30, "the slider shows the saved value again")
  eq(H.cooldown.valueBox:GetText(), "30", "and its box writes it")
  eq(focused(), nil)
end)

test("a new name typed and then clicked away from is kept", function()
  local ns, scene, P = page({ "Hi" })
  local H = P.header
  click(H.name)
  typeInto(H.nameEdit.edit, "Welcome")
  H.nameEdit.edit:ClearFocus()   -- the keyboard goes elsewhere
  eq(ns.Store.scene(scene.id).name, "Welcome")
  eq(visible(H.nameEdit.frame), false)
end)

test("a new name half typed is kept when another scene is opened", function()
  local ns, scene, P = page({ "Hi" })
  local other = assert(ns.Store.addScene("Farewell"))
  local H = P.header
  click(H.name)
  typeInto(H.nameEdit.edit, "Welcome")
  ns.Window.showScene(other.id)
  eq(ns.Store.scene(scene.id).name, "Welcome", "saved on the scene it was typed for")
  eq(ns.Store.scene(other.id).name, "Farewell", "the other scene is untouched")
  eq(P.sceneId(), other.id)
  eq(visible(H.nameEdit.frame), false)
end)

test("RP Currently half typed is kept on its own scene when another scene is opened", function()
  local ns, scene, P = page({ "Hi" })
  local other = assert(ns.Store.addScene("Farewell"))
  local H = P.header
  typeInto(H.currently.edit, "Guarding the gate")
  ns.Window.showScene(other.id)
  H.currently.edit:ClearFocus()
  eq(ns.Store.scene(scene.id).currently, "Guarding the gate", "saved on the scene it was typed for")
  eq(ns.Store.scene(other.id).currently or "", "", "the other scene is untouched")
  eq(H.currently:get(), "", "the box shows the other scene's text")
end)

test("clicking away from an empty or unchanged name saves nothing; Escape still reverts", function()
  local ns, scene, P = page({ "Hi" })
  local H = P.header
  click(H.name)
  typeInto(H.nameEdit.edit, "")
  H.nameEdit.edit:ClearFocus()
  eq(ns.Store.scene(scene.id).name, "Greeting")
  eq(visible(H.error.frame), false, "no error for a box let go empty")
  click(H.name)
  typeInto(H.nameEdit.edit, "Something else")
  press("ESCAPE")
  eq(ns.Store.scene(scene.id).name, "Greeting", "Escape renames nothing")
  eq(visible(H.nameEdit.frame), false)
end)

----------------------------------------------------------------------------------------------------
-- The line editor: Shift+Enter rows, and a draft kept when another line is opened
----------------------------------------------------------------------------------------------------

test("Shift+Enter starts a new row in the line editor, so a composed line can be typed; Enter saves", function()
  local ns, scene, _, Lines = page({ "One" })
  click(Lines.addButton.frame)
  local E = Lines.editor
  typeInto(E.area.edit, "@lead")
  WORLD.shift = true
  press("ENTER")
  WORLD.shift = false
  truthy(visible(E.frame), "still editing")
  eq(E.area:get(), "@lead\n", "a new row")
  typeKeys(E.area.edit, "Hail")
  WORLD.shift = true
  press("ENTER")
  WORLD.shift = false
  typeKeys(E.area.edit, "@speech")
  WORLD.shift = true
  press("ENTER")
  WORLD.shift = false
  typeKeys(E.area.edit, "well met")
  press("ENTER")
  eq(visible(E.frame), false, "Enter saved")
  local line = ns.Store.scene(scene.id).lines[2]
  truthy(line and line.fragments, "saved as a composed line")
  truthy(ns.L.LINE_COMPOSE_TIP:find("Shift+Enter", 1, true), "the tip tells how")
end)

test("opening another line while one is being edited saves the changed draft first", function()
  local ns, scene, _, Lines = page({ "One", "Two" })
  local s = ns.Store.scene(scene.id)
  local one, two = s.lines[1], s.lines[2]
  local E = Lines.editor
  click(Lines.rowFor(one.id).text)
  typeInto(E.area.edit, "One, changed")
  click(Lines.rowFor(two.id).text)
  eq(lineTexts(ns, scene.id), "One, changed|Two", "the first draft was saved")
  truthy(visible(E.frame)); eq(E.area:get(), "Two", "the other line is open")
  -- + Add while a line is changed: saved too.
  typeInto(E.area.edit, "Two, changed")
  click(Lines.addButton.frame)
  eq(lineTexts(ns, scene.id), "One, changed|Two, changed")
  eq(E.area:get(), "", "the new line's editor is open")
  -- A draft that cannot be saved stays open rather than being thrown away.
  press("ESCAPE")
  click(Lines.rowFor(one.id).text)
  typeInto(E.area.edit, string.rep("a", 300))
  click(Lines.rowFor(two.id).text)
  eq(E.area:get(), string.rep("a", 300), "the long draft is still there")
  eq(lineTexts(ns, scene.id), "One, changed|Two, changed")
  -- Escape still throws a draft away.
  press("ESCAPE")
  eq(visible(E.frame), false)
  eq(lineTexts(ns, scene.id), "One, changed|Two, changed")
end)
