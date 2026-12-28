-- The scene page's moments (When), the moment editor, the wheel summary and "just now".

local function loaded(db)
  local ns = fresh()
  ns.Store.load(db or {}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  return ns
end

-- A scene called Greeting with a line, shown on the page of an open window, with the page's
-- bar on the When segment (the sections are segments now, chosen with the bar, where they
-- were stacked before).
local function page(db)
  local ns = loaded(db)
  local scene = assert(ns.Store.addScene("Greeting"))
  ns.Store.addLine(scene.id, "Hello there")
  truthy(ns.Window.showScene(scene.id))
  ns.ScenePage.showSegment("when")
  return ns, scene, ns.When, ns.MomentEditor
end

local function moment(ns, scene, momentType, filters, fields)
  local m = ns.Store.addMoment(momentType, scene.id, filters)
  if fields then ns.Store.updateMoment(m.id, fields) end
  return ns.Store.voice().moments[#ns.Store.voice().moments]
end

-- The visible row of a menu (or list) whose item says text.
local function menuRow(list, text)
  for i, item in ipairs(list.items) do
    if item.text == text then list:scrollTo(i) break end
  end
  for _, row in ipairs(list.rows) do
    if visible(row) and row.item and row.item.text == text then return row end
  end
  return nil
end

local function choose(ns, depth, text)
  local row = menuRow(ns.UI.Menu.popup(depth).list, text)
  truthy(row, "the menu offers " .. text)
  click(row)
end

local function tipOf(frame)
  frame:GetScript("OnEnter")(frame)
  local text = GameTooltip.lines[1] and GameTooltip.lines[1].text or nil
  frame:GetScript("OnLeave")(frame)
  return text
end

----------------------------------------------------------------------------------------------------
-- Rows
----------------------------------------------------------------------------------------------------

guardedTest("When lets a gesture scene keep its own emote instead of echoing", function()
  local ns, scene, W = page()
  ns.Store.updateScene(scene.id, { emote = "BOW" })
  moment(ns, scene, "social.gesture", { kind = "wave" })
  truthy(visible(W.echo.frame))
  eq(W.echo:get(), true)
  click(W.echo.frame)
  eq(scene.echoGesture, false)
  local _, _, token = ns.Speaker.play(scene, { gesture = "wave" }, { hardware = true })
  eq(token, "BOW")
end)

guardedTest("reunions require both prior meetings and whole days since the previous meeting", function()
  local ns, scene, W, editor = page()
  speakAtOnce(ns)
  local m = moment(ns, scene, "social.meetAgain", { prior = 5, days = 30 }, { pinned = true, chance = 100, cooldown = 0 })
  truthy(editor.open(m.id))
  eq(editor.controls.prior.widget:get(), "5")
  eq(editor.controls.days.widget:get(), "30")
  editor.close()
  local function visit(name, count, age)
    ns.Store.char().memory[name .. "-TestRealm"] = { name = name, count = count, last = time() - age }
    ns.Memory.meet(name .. "-TestRealm")
    return #sent()
  end
  eq(visit("Ayla", 4, 30 * 86400), 0)
  eq(visit("Cam", 5, 30 * 86400 - 1), 0)
  eq(visit("Ren", 5, 30 * 86400), 1)
end)

test("the When section lists each moment of the scene as its sentence", function()
  local ns, scene, W = page()
  local other = ns.Store.addScene("Farewell")
  local a = moment(ns, scene, "combat.enter", {})
  local b = moment(ns, scene, "spell.cast", { spell = "Fireball", on = "any", kind = "any" })
  moment(ns, other, "combat.leave", {})
  truthy(findText(W.frame, ns.L.WHEN_HEADING)); truthy(findText(W.frame, ns.L.ADD_MOMENT))
  local defA, defB = ns.Moments.def("combat.enter"), ns.Moments.def("spell.cast")
  local rowA, rowB = W.rowFor(a.id), W.rowFor(b.id)
  truthy(rowA and rowB, "a row each")
  eq(rowA.sentence:GetText(), defA.sentence(a.filters))
  eq(rowB.sentence:GetText(), defB.sentence(b.filters))
  truthy(rowB.sentence:GetText():find("Fireball", 1, true))
  eq(W.rowFor(ns.Store.momentsFor(other.id)[1].id), nil, "another scene's moment is not here")
  eq(#printed(), 0)
end)

test("the timing in force: the preset's under Moderate with a tag, the moment's own once pinned", function()
  local ns, scene, W, E = page()
  local m = moment(ns, scene, "spell.cast", { spell = "", on = "any", kind = "any" }, { chance = 80, cooldown = 10 })
  local row = W.rowFor(m.id)
  eq(row.timing:GetText(), "25% · once per 90s")
  truthy(visible(row.tag.frame), "the preset tag"); truthy(findText(row.tag.frame, ns.L.PACING_NAME_moderate))
  truthy(tipOf(row.tag.frame):find(ns.L.MOMENT_PINNED, 1, true), "its tooltip explains pinning")
  click(row.sentence)
  truthy(E.isOpen()); eq(E.momentId(), m.id)
  eq(E.chance.enabled, false); eq(E.cooldown.enabled, false)
  eq(E.chance:get(), 25, "the preset's numbers"); eq(E.cooldown:get(), "90")
  click(E.pinned.frame)
  eq(E.chance.enabled, true); eq(E.cooldown.enabled, true)
  eq(E.chance:get(), 80, "the moment's own"); eq(E.cooldown:get(), "10")
  eq(ns.Store.voice().moments[1].pinned, false, "nothing saved before Done")
  click(E.done.frame)
  eq(E.isOpen(), false)
  eq(ns.Store.voice().moments[1].pinned, true)
  row = W.rowFor(m.id)
  eq(row.timing:GetText(), "80% · once per 10s")
  eq(visible(row.tag.frame), false, "no preset tag once pinned")
  eq(#printed(), 0)
end)

test("the editor says how a moment is paced: Automatic names its priority, the pinned check its row", function()
  local ns, scene, W, E = page()
  local spell = moment(ns, scene, "spell.cast", { spell = "", on = "any", kind = "any" })
  click(W.rowFor(spell.id).sentence)
  eq(E.priority:get(), "auto")
  eq(E.priority.label:GetText(), ns.L("PRIORITY_AUTO_IS", ns.L.PRIORITY_normal), "a spell is Normal")
  eq(tipOf(E.pinned.frame), ns.L("MOMENT_PINNED_TIP_FAMILY", ns.L.FAMILY_spell))
  truthy(tipOf(E.pinned.frame):find(ns.L.FAMILY_spell, 1, true), "names the Spells row")
  click(E.done.frame)
  local death = moment(ns, scene, "combat.death", {})
  click(W.rowFor(death.id).sentence)
  eq(E.priority.label:GetText(), ns.L("PRIORITY_AUTO_IS", ns.L.PRIORITY_urgent), "an alarm is Urgent")
  eq(tipOf(E.pinned.frame), ns.L("MOMENT_PINNED_TIP_FAMILY", ns.L.FAMILY_alarm))
  -- A chosen priority shows its own plain name.
  E.priority:set("ambient")
  eq(E.priority.label:GetText(), ns.L.PRIORITY_ambient)
  eq(#printed(), 0)
end)

test("the moment's cooldown box has its own tooltip and takes no more than four digits", function()
  local ns, scene, W, E = page()
  ns.Pacing.set("custom")
  local m = moment(ns, scene, "spell.cast", { spell = "", on = "any", kind = "any" }, { chance = 100, cooldown = 0 })
  ns.Window.showScene(scene.id)
  click(W.rowFor(m.id).sentence)
  eq(tipOf(E.cooldown.frame), ns.L.MOMENT_COOLDOWN_TIP)
  eq(E.cooldown.maxBytes, 4)
  typeInto(E.cooldown.edit, "12345")
  eq(E.cooldown:get(), "1234", "a fifth digit does not go in")
  eq(#printed(), 0)
end)

test("under Custom the timing controls are enabled; 100% with no cooldown reads always", function()
  local ns, scene, W, E = page()
  ns.Pacing.set("custom")
  local m = moment(ns, scene, "spell.cast", { spell = "", on = "any", kind = "any" }, { chance = 100, cooldown = 0 })
  ns.Window.showScene(scene.id)
  local row = W.rowFor(m.id)
  eq(row.timing:GetText(), ns.L.TIMING_ALWAYS)
  eq(visible(row.tag.frame), false)
  click(row.sentence)
  eq(E.chance.enabled, true); eq(E.cooldown.enabled, true)
  typeInto(E.cooldown.edit, "45")
  E.chance:take(40)   -- as the player sets it
  click(E.done.frame)
  eq(ns.Store.voice().moments[1].cooldown, 45); eq(ns.Store.voice().moments[1].chance, 40)
  eq(W.rowFor(m.id).timing:GetText(), "40% · once per 45s")
end)

test("off-default in-character setting shows on the row; the dot toggles and fills after speaking", function()
  local ns, scene, W = page()
  local m = moment(ns, scene, "combat.enter", {}, { icOnly = false })
  local row = W.rowFor(m.id)
  eq(row.timing:GetText(), ns.L("TIMING_ANY_STATE", "30% · once per 60s"), "also out of character")
  local m2 = moment(ns, scene, "combat.enter", {})
  eq(W.rowFor(m2.id).timing:GetText(), "30% · once per 60s", "the default says nothing more")
  eq(visible(row.dot.fill), false)
  ns.Log.add({ outcome = "said", sceneId = scene.id, momentId = m.id, type = m.type, text = "Hi" })
  truthy(visible(W.rowFor(m.id).dot.fill), "filled after speaking")
  tick(11)
  eq(visible(W.rowFor(m.id).dot.fill), false, "empty again after 10 seconds")
  click(W.rowFor(m.id).dot)
  eq(ns.Store.voice().moments[1].enabled, false, "the dot switches it off")
  truthy(tipOf(W.rowFor(m.id).dot))
  click(W.rowFor(m.id).dot)
  eq(ns.Store.voice().moments[1].enabled, true)
end)

----------------------------------------------------------------------------------------------------
-- Adding and editing
----------------------------------------------------------------------------------------------------

test("+ Add a moment offers the types by group and creates one on this scene, its editor open", function()
  local ns, scene, W, E = page()
  click(W.addButton.frame)
  choose(ns, 1, ns.L.MOMENT_GROUP_spell)
  choose(ns, 2, ns.L["MOMENT_spell.cast"])
  local list = ns.Store.momentsFor(scene.id)
  eq(#list, 1); eq(list[1].type, "spell.cast")
  eq(list[1].filters.spell, ""); eq(list[1].filters.on, "any"); eq(list[1].filters.kind, "any")
  truthy(E.isOpen()); eq(E.momentId(), list[1].id)
  truthy(W.rowFor(list[1].id))
  truthy(within(E.frame, UIParent))
end)

test("a text filter updates the sentence as you type and the Store on Done; Escape gives up", function()
  local ns, scene, W, E = page()
  local m = moment(ns, scene, "spell.cast", { spell = "", on = "any", kind = "any" })
  local def = ns.Moments.def("spell.cast")
  click(W.rowFor(m.id).sentence)
  local spell = E.controls.spell
  eq(spell.kind, "edit")
  typeInto(spell.widget.edit, "Fireball")
  eq(E.sentence.text, def.sentence({ spell = "Fireball", on = "any", kind = "any" }), "live")
  eq(ns.Store.voice().moments[1].filters.spell, "", "not saved yet")
  click(E.done.frame)
  eq(ns.Store.voice().moments[1].filters.spell, "Fireball")
  truthy(W.rowFor(m.id).sentence:GetText():find("Fireball", 1, true))
  click(W.rowFor(m.id).sentence)
  typeInto(E.controls.spell.widget.edit, "Frostbolt")
  press("ESCAPE")   -- the box lets go of the text
  key("ESCAPE")     -- and the editor closes
  eq(E.isOpen(), false)
  eq(ns.Store.voice().moments[1].filters.spell, "Fireball", "Escape saved nothing")
end)

test("each filter kind gets its control: text, number, choice, toggle, and a spell dropped in", function()
  local ns, scene, W, E = page()
  local function open(momentType)
    local def = ns.Moments.def(momentType)
    truthy(def, momentType)
    local filters = {}
    for _, f in ipairs(def.filters) do filters[f.key] = f.default end
    local m = moment(ns, scene, momentType, filters)
    click(W.rowFor(m.id).sentence)
    eq(E.momentId(), m.id)
    return m
  end
  open("combat.lowHealth")
  local threshold = E.controls.threshold
  eq(threshold.kind, "slider"); eq(threshold.widget.min, 5); eq(threshold.widget.max, 90); eq(threshold.widget:get(), 30)
  truthy(findText(E.frame, ns.L.FILTER_threshold))
  E.close()
  open("travel.steps")
  eq(E.controls.count.kind, "edit", "a wide range is typed"); eq(E.controls.count.widget.numeric, true)
  eq(E.controls.count.widget:get(), "1000")
  eq(E.controls["repeat"].kind, "check"); eq(E.controls["repeat"].widget:get(), true)
  truthy(findText(E.controls["repeat"].widget.frame, ns.L.FILTER_repeat))
  E.close()
  open("spell.cast")
  local on = E.controls.on
  eq(on.kind, "dropdown")
  click(on.widget.frame)
  choose(ns, 1, ns.L.CHOICE_self)
  eq(on.widget:get(), "self")
  local def = ns.Moments.def("spell.cast")
  eq(E.sentence.text, def.sentence({ spell = "", on = "self", kind = "any" }))
  -- A spell dragged from the spellbook onto the spell box.
  local spell = E.controls.spell
  eq(spell.kind, "edit"); eq(spell.drop, true)
  MOCK.WORLD.spells[133] = { name = "Fireball" }
  MOCK.WORLD.cursor = { "spell", 12, "spell", 133 }
  spell.widget.edit:GetScript("OnReceiveDrag")(spell.widget.edit)
  eq(spell.widget:get(), "Fireball"); eq(MOCK.WORLD.cursor, nil, "the cursor is emptied")
  eq(E.sentence.text, def.sentence({ spell = "Fireball", on = "self", kind = "any" }))
  MOCK.WORLD.cursor = { "item", 6948, "|cffffffff|Hitem:6948::::::::60:::::|h[Hearthstone]|h|r" }
  spell.widget.edit:GetScript("OnReceiveDrag")(spell.widget.edit)
  eq(spell.widget:get(), "Hearthstone")
  E.close()
  eq(#printed(), 0)
end)

test("the kill moment's filters get a box and a check where the combat log is open", function()
  MOCK.flavor = "mop"
  local ns, scene, W, E = page()
  local m = moment(ns, scene, "combat.kill", { name = "", rareOnly = false })
  click(W.rowFor(m.id).sentence)
  eq(E.momentId(), m.id)
  eq(E.controls.rareOnly.kind, "check"); eq(E.controls.name.kind, "edit")
  click(E.controls.rareOnly.widget.frame)
  eq(E.sentence.text, ns.Moments.def("combat.kill").sentence({ name = "", rareOnly = true }))
  eq(#printed(), 0)
end)

test("a kill moment saved on a client whose combat log is closed shows as unavailable", function()
  local ns, scene, W, E = page()
  local m = moment(ns, scene, "combat.kill", {})
  ns.Window.showScene(scene.id)
  local row = W.rowFor(m.id)
  truthy(row, "the row is still listed")
  eq(row.unavailable, true)
  click(row.sentence)
  eq(E.isOpen(), false, "its editor does not open")
  eq(#MOCK.forbids, 0); eq(#printed(), 0)
end)

test("Test shows what it would say, sends nothing and logs nothing", function()
  local ns, scene, W, E = page()
  local m = moment(ns, scene, "combat.enter", {})
  ns.Store.settings().muted = true   -- a dry run ignores mute, chance and cooldown
  click(W.rowFor(m.id).sentence)
  local before = #ns.Log.entries()
  click(E.test.frame)
  eq(E.result.text, ns.L("PREVIEW_SAYS", "Hello there"))
  truthy(visible(E.result.frame))
  eq(#sent(), 0, "nothing said"); eq(#ns.Log.entries(), before, "nothing logged"); eq(#printed(), 0)
  eq(E.lastTest().outcome, "said")
end)

test("Test shows a pipe in the line once, as the chat will", function()
  local ns, scene, W, E = page()
  ns.Store.updateLine(scene.id, ns.Store.scene(scene.id).lines[1].id, { text = "Ale | Mead" })
  local m = moment(ns, scene, "combat.enter", {})
  click(W.rowFor(m.id).sentence)
  click(E.test.frame)
  -- "||" is how a font string shows one "|": the line comes chat-safe, its pipe already doubled.
  eq(E.result.text, ns.L("PREVIEW_SAYS", "Ale || Mead"))
end)

test("Delete asks first, then the moment and its row go", function()
  local ns, scene, W, E = page()
  local m = moment(ns, scene, "combat.enter", {})
  click(W.rowFor(m.id).sentence)
  click(E.delete.frame)
  local dialog = ns.ScenePage.lastConfirm
  truthy(dialog and visible(dialog.shade), "a question")
  eq(#ns.Store.momentsFor(scene.id), 1, "not yet")
  click(dialog.cancel.frame)
  eq(#ns.Store.momentsFor(scene.id), 1)
  click(E.delete.frame)
  click(ns.ScenePage.lastConfirm.yes.frame)
  eq(#ns.Store.momentsFor(scene.id), 0)
  eq(E.isOpen(), false); eq(W.rowFor(m.id), nil)
end)

test("moving a moment to another scene takes its row off this page", function()
  local ns, scene, W, E = page()
  local other = ns.Store.addScene("Farewell")
  local m = moment(ns, scene, "combat.enter", {})
  click(W.rowFor(m.id).sentence)
  click(E.scene.frame)
  choose(ns, 1, "Farewell")
  click(E.done.frame)
  eq(W.rowFor(m.id), nil)
  eq(ns.Store.momentsFor(other.id)[1].id, m.id)
  eq(#ns.Store.momentsFor(scene.id), 0)
end)

test("a moment of a type this client does not know shows as unavailable and can only be deleted", function()
  local ns, scene, W, E = page()
  local m = moment(ns, scene, "made.up", { x = "y" })
  local row = W.rowFor(m.id)
  truthy(row)
  eq(row.sentence:GetText(), ns.L.MOMENT_UNAVAILABLE)
  click(row.sentence)
  eq(E.isOpen(), false, "no editor")
  truthy(visible(row.delete.frame))
  click(row.delete.frame)
  click(ns.ScenePage.lastConfirm.yes.frame)
  eq(#ns.Store.momentsFor(scene.id), 0)
  eq(#printed(), 0)
end)

test("when an import replaces the scene while its moment editor is open, the editor closes and writes nothing", function()
  local ns, scene, W, E = page()
  local m = moment(ns, scene, "spell.cast", { spell = "Old", on = "any", kind = "any" })
  local text = assert(ns.Pack.exportScene(scene.id))
  click(W.rowFor(m.id).sentence)
  typeInto(E.controls.spell.widget.edit, "Draft")
  local plan = assert(ns.Pack.plan(text))
  ns.Pack.apply(plan, "replace")
  eq(E.isOpen(), false, "the editor closed")
  for _, each in ipairs(ns.Store.voice().moments) do
    truthy(each.filters.spell ~= "Draft", "nothing written")
  end
  eq(ns.Store.scene(scene.id), nil, "the old scene is gone")
end)

----------------------------------------------------------------------------------------------------
-- On the wheel and just now
----------------------------------------------------------------------------------------------------

test("the wheel summary says where the scene is pinned and when it is suggested; Change opens Wheel", function()
  local ns, scene = page()
  local P = ns.ScenePage
  local opened
  ns.Window.view("wheel", { build = function(parent) return CreateFrame("Frame", nil, parent) end,
                            show = function() opened = true end })
  local summary = P.part("wheel")
  P.showSegment("wheel")
  truthy(findText(summary.frame, ns.L.WHEEL_HEADING)); truthy(findText(summary.frame, ns.L.WHEEL_NOT_ON))
  ns.Store.setSlot(1, 3, { kind = "scene", id = scene.id })
  truthy(findText(summary.frame, ns.L("WHEEL_PINNED", 1, 3)))
  eq(findText(summary.frame, ns.L.WHEEL_NOT_ON), nil)
  truthy(findText(summary.frame, ns.L.SUGGESTED_NEVER))
  ns.Store.updateScene(scene.id, { tags = { "rest" } })
  ns.Store.scene(scene.id).tags = { "rest" }
  moment(ns, scene, "combat.enter", {})
  truthy(findText(summary.frame, ns.L("SUGGESTED_WHEN", ns.L.TAG_combat .. ns.L.LIST_SEPARATOR .. ns.L.TAG_rest))
         or findText(summary.frame, ns.L("SUGGESTED_WHEN", ns.L.TAG_rest .. ns.L.LIST_SEPARATOR .. ns.L.TAG_combat)))
  click(summary.change.frame)
  eq(ns.Window.current(), "wheel"); eq(opened, true)
end)

test("the just-now strip follows the log for this scene only, with a relative time", function()
  local ns, scene = page()
  local other = ns.Store.addScene("Farewell")
  local strip = ns.ScenePage.part("justnow")
  truthy(findText(strip.frame, ns.L.JUST_NOW_NONE))
  local entry = ns.Log.add({ outcome = "said", sceneId = scene.id, text = "Hello there" })
  local described = ns.Log.describe(entry)
  eq(strip.label.text, ns.L("JUST_NOW", ns.L.AGO_NOW, described))
  ns.Log.add({ outcome = "said", sceneId = other.id, text = "Bye" })
  eq(strip.label.text, ns.L("JUST_NOW", ns.L.AGO_NOW, described), "another scene's entry changes nothing")
  tick(125)
  eq(strip.label.text, ns.L("JUST_NOW", ns.L("AGO_MINUTES", 2), described))
  ns.Window.showScene(other.id)
  truthy(strip.label.text:find("Bye", 1, true), "the other scene shows its own")
end)

----------------------------------------------------------------------------------------------------
-- Layout
----------------------------------------------------------------------------------------------------

test("smallest size, each theme: a moment row and the editor have no overlaps and the editor stays on screen", function()
  local ns, scene, W, E = page({ settings = { window = { w = 720, h = 460, scale = 1 } } })
  local long = moment(ns, scene, "target.npc", { name = string.rep("Longname ", 6), rank = "elite", minYards = 5, maxYards = 40 },
                      { icOnly = false })
  moment(ns, scene, "made.up", {})
  local target = moment(ns, scene, "spell.cast", { spell = "Fireball", on = "enemy", kind = "harmful" }, { chance = 55, cooldown = 3600 })
  for _, theme in ipairs(ns.Theme.list()) do
    truthy(ns.Theme.use(theme.name), theme.name)
    for _, m in ipairs(ns.Store.momentsFor(scene.id)) do
      local row = W.rowFor(m.id)
      ns.ScenePage.reveal(W.part, row.top or 0, row:GetHeight())
      local parts = {}
      for _, p in ipairs({ row.dot, row.sentence, row.timing, row.tag.frame, row.delete.frame }) do
        if visible(p) then parts[#parts + 1] = p end
      end
      for i = 1, #parts do
        truthy(within(parts[i], row), theme.name .. ": inside the row")
        for j = i + 1, #parts do eq(overlap(parts[i], parts[j]), false, theme.name .. ": row parts " .. i .. ", " .. j) end
      end
    end
    -- The editor of the last row (lowest on the page) and of the long one.
    for _, m in ipairs({ target, long }) do
      local row = W.rowFor(m.id)
      ns.ScenePage.reveal(W.part, row.top or 0, row:GetHeight())
      click(row.sentence)
      truthy(within(E.frame, UIParent), theme.name .. ": the editor is on the screen")
      local shown = {}
      for _, part in ipairs(E.parts()) do if visible(part) then shown[#shown + 1] = part end end
      truthy(#shown > 10, "the editor's parts")
      for i = 1, #shown do
        truthy(within(shown[i], E.frame), theme.name .. ": editor part " .. i .. " inside")
        for j = i + 1, #shown do eq(overlap(shown[i], shown[j]), false, theme.name .. ": editor parts " .. i .. ", " .. j) end
      end
      E.close()
    end
  end
  eq(#printed(), 0)
end)

----------------------------------------------------------------------------------------------------
-- The moment editor and the rows keep in step with the page
----------------------------------------------------------------------------------------------------

test("a pacing change while the page is open redraws the rows' timing and tag", function()
  local ns, scene, W = page()
  local m = moment(ns, scene, "spell.cast", { spell = "", on = "any", kind = "any" })
  eq(W.rowFor(m.id).timing:GetText(), "25% · once per 90s")
  ns.Pacing.set("chatty")
  local row = W.rowFor(m.id)
  eq(row.timing:GetText(), "40% · once per 45s")
  truthy(visible(row.tag.frame)); truthy(findText(row.tag.frame, ns.L.PACING_NAME_chatty))
  ns.Log.add({ outcome = "said", sceneId = scene.id, text = "Hi" })
  truthy(findText(ns.ScenePage.part("justnow").frame, "Hi"))
  ns.Log.clear()
  truthy(findText(ns.ScenePage.part("justnow").frame, ns.L.JUST_NOW_NONE), "a cleared log clears the strip")
end)

test("the moment editor closes, keeping its draft, when its row scrolls out of the page's view", function()
  local ns, scene, W, E = page({ settings = { window = { w = 720, h = 460, scale = 1 } } })
  local first = moment(ns, scene, "spell.cast", { spell = "Old", on = "any", kind = "any" })
  for _ = 1, 40 do moment(ns, scene, "combat.enter", {}) end
  ns.ScenePage.scrollTo(0)
  local row = W.rowFor(first.id)
  ns.ScenePage.reveal(W.part, row.top or 0, row:GetHeight())
  click(row.sentence)
  truthy(E.isOpen())
  typeInto(E.controls.spell.widget.edit, "Draft")
  ns.ScenePage.scrollTo(ns.ScenePage.scroll:GetVerticalScroll() + 2)
  truthy(E.isOpen(), "a little scroll keeps it, the row still in view")
  ns.ScenePage.scrollTo(100000)
  eq(E.isOpen(), false, "closed once the row left the view")
  eq(ns.Store.voice().moments[1].filters.spell, "Draft", "what was typed is kept")
end)

test("the window closing keeps the moment draft open in it, as scrolling its row away does", function()
  local ns, scene, W, E = page()
  local m = moment(ns, scene, "spell.cast", { spell = "Old", on = "any", kind = "any" })
  click(W.rowFor(m.id).sentence)
  typeInto(E.controls.spell.widget.edit, "Draft")
  ns.Window.close()
  eq(E.isOpen(), false)
  eq(ns.Store.voice().moments[1].filters.spell, "Draft", "what was typed is kept")
  -- Another view chosen in the sidebar hides the page the same way.
  truthy(ns.Window.showScene(scene.id))
  click(W.rowFor(m.id).sentence)
  typeInto(E.controls.spell.widget.edit, "Again")
  ns.Window.open("wheel")
  eq(ns.Store.voice().moments[1].filters.spell, "Again")
end)

test("opening another moment while one is being edited saves the changed draft first", function()
  local ns, scene, W, E = page()
  local a = moment(ns, scene, "spell.cast", { spell = "Old", on = "any", kind = "any" })
  local b = moment(ns, scene, "spell.cast", { spell = "Other", on = "any", kind = "any" })
  click(W.rowFor(a.id).sentence)
  typeInto(E.controls.spell.widget.edit, "Draft")
  click(W.rowFor(b.id).sentence)
  truthy(E.isOpen()); eq(E.momentId(), b.id, "the other moment is open")
  eq(ns.Store.voice().moments[1].filters.spell, "Draft", "the first moment's draft was saved")
  eq(ns.Store.voice().moments[2].filters.spell, "Other")
  -- An unchanged draft writes nothing; Escape still gives up.
  local writes = 0
  local update = ns.Store.updateMoment
  ns.Store.updateMoment = function(...) writes = writes + 1 return update(...) end
  click(W.rowFor(a.id).sentence)
  eq(writes, 0, "nothing changed, nothing written")
  ns.Store.updateMoment = update
  typeInto(E.controls.spell.widget.edit, "Gone")
  press("ESCAPE")
  eq(ns.Store.voice().moments[1].filters.spell, "Draft", "Escape saved nothing")
end)

-- Another scene shown gives up an open moment draft, as it does a line draft, wherever the page
-- was scrolled: going back to the top must not count as scrolling the row away (which keeps it).
test("showing another scene gives up the moment draft, even with the page scrolled down", function()
  local ns, scene, W, E = page({ settings = { window = { w = 720, h = 460, scale = 1 } } })
  for _ = 1, 14 do moment(ns, scene, "combat.enter", {}) end
  local last = moment(ns, scene, "spell.cast", { spell = "Old", on = "any", kind = "any" })
  local other = ns.Store.addScene("Farewell")
  local row = W.rowFor(last.id)
  ns.ScenePage.reveal(W.part, row.top or 0, row:GetHeight())
  click(row.sentence)
  truthy(ns.ScenePage.scroll:GetVerticalScroll() > 0, "the page is scrolled down to the row")
  typeInto(E.controls.spell.widget.edit, "Draft")
  ns.Window.showScene(other.id)
  eq(E.isOpen(), false)
  eq(ns.Store.voice().moments[15].filters.spell, "Old", "the draft was given up, not saved")
end)

test("a moment added low on a long page is scrolled into view, so its editor stays open", function()
  local ns, scene, W, E = page({ settings = { window = { w = 720, h = 460, scale = 1 } } })
  for _ = 1, 14 do moment(ns, scene, "combat.enter", {}) end
  ns.ScenePage.scrollTo(0)
  local m = W.addMoment("spell.cast")
  truthy(m)
  truthy(E.isOpen()); eq(E.momentId(), m.id)
end)

test("the dots are checked without copying the whole log", function()
  local ns, scene, W = page()
  local m = moment(ns, scene, "combat.enter", {})
  for i = 1, 150 do ns.Log.add({ outcome = "said", sceneId = scene.id, momentId = 999, text = "x" .. i }) end
  ns.Log.add({ outcome = "said", sceneId = scene.id, momentId = m.id, text = "Hi" })
  local copies = 0
  local entries = ns.Log.entries
  ns.Log.entries = function() copies = copies + 1 return entries() end
  tick(1)
  W.updateDots()
  truthy(visible(W.rowFor(m.id).dot.fill))
  eq(copies, 0, "no copy of the log")
  ns.Log.entries = entries
  -- newest first, stopping when asked
  local seen = {}
  ns.Log.newest(function(entry) seen[#seen + 1] = entry; return #seen == 3 end)
  eq(#seen, 3); eq(seen[1].momentId, m.id); eq(seen[2].text, "x150")
end)

test("selecting Automatic clears a previously saved priority", function()
  local ns, scene, W, E = page()
  local m = moment(ns, scene, "combat.death", {}, { priority = "ambient" })
  click(W.rowFor(m.id).sentence)
  click(E.priority.frame)
  choose(ns, 1, ns.L("PRIORITY_AUTO_IS", ns.L.PRIORITY_urgent))
  click(E.done.frame)
  eq(m.priority, nil)
  click(W.rowFor(m.id).sentence)
  eq(E.priority:get(), "auto")
end)

test("changing the location filter lays out the editor again when the sentence wraps", function()
  local ns, scene, W, E = page()
  local m = moment(ns, scene, "target.npc", { name = "Commander Stormbringer", rank = "elite" })
  click(W.rowFor(m.id).sentence)
  click(E.where.frame)
  choose(ns, 1, ns.L.MOMENT_WHERE_PVP)
  eq(overlap(E.sentence.frame, E.divider.frame), false)
end)

guardedTest("When adds and removes a timed reply using the selected scene", function()
  local ns, scene, W = page()
  local answer = ns.Store.addScene("Farewell")
  typeInto(W.phrase.edit, "safe travels")
  click(W.answer.frame)
  choose(ns, 1, "Farewell")
  click(W.addReply.frame)
  eq(scene.replies[1].match, "safe travels")
  eq(scene.replies[1].sceneId, answer.id)
  eq(scene.replies[1].afterScene, true)
  typeInto(W.phrase.edit, "until next time")
  press("ENTER")
  eq(scene.replies[2].match, "until next time")
  click(W.replyRows[2].remove.frame)
  click(W.replyRows[1].remove.frame)
  eq(scene.replies, nil)
end)

guardedTest("a gesture test uses the draft gesture for both the line and the echo", function()
  local ns, scene, W, E = page()
  ns.Store.updateLine(scene.id, scene.lines[1].id, { text = "I see your {gesture}." })
  ns.Store.updateScene(scene.id, { emote = "BOW" })
  local m = moment(ns, scene, "social.gesture", { kind = "wave" })
  truthy(E.open(m.id))
  E.runTest()
  eq(E.lastTest().text, "I see your wave.")
  eq(E.lastTest().emote, "WAVE")
  E.close()
  click(W.echo.frame)
  truthy(E.open(m.id))
  E.runTest()
  eq(E.lastTest().emote, "BOW")
  eq(#sent(), 0)
end)
