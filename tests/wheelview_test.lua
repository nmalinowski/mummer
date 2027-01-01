-- The wheel editor (the Wheel view in the window).
local test = guardedTest   -- every test here also fails on an error the guard caught and printed

local SMALL = { settings = { window = { w = 720, h = 460, scale = 1 } } }

local EMOTES = { EMOTE1_TOKEN = "WAVE", EMOTE1_CMD1 = "/wave", EMOTE3_TOKEN = "BOW", EMOTE3_CMD1 = "/bow" }

local function loaded(db)
  MOCK.globals = EMOTES
  local ns = fresh()
  ns.Store.load(db or {}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  return ns
end

local function wheelView(ns)
  truthy(ns.Window.open("wheel"))
  eq(ns.Window.current(), "wheel")
  local V = ns.WheelView
  truthy(V.frame and visible(V.frame), "the view is up")
  return V
end

-- The visible row of the open menu whose item says text, clicked.
local function chooseInMenu(ns, text)
  local list = ns.UI.Menu.popup(1).list
  for i, item in ipairs(list.items) do
    if item.text == text then list:scrollTo(i) break end
  end
  for _, row in ipairs(list.rows) do
    if visible(row) and row.item and row.item.text == text then click(row) return end
  end
  error("the menu offers no " .. tostring(text), 2)
end

local function pages(ns) return ns.Store.voice().wheel.pages end

local function middle(frame)
  local l, b, w, h = rect(frame)
  return l + w / 2, b + h / 2
end

----------------------------------------------------------------------------------------------------
-- Slots
----------------------------------------------------------------------------------------------------

test("the slot tooltip shows the full name and keeps the editing hint after a change", function()
  local ns = loaded()
  local scene = ns.Store.addScene("Toast | for old friends at the tavern")
  ns.Store.setSlot(1, 1, { kind = "scene", id = scene.id })
  local V = wheelView(ns)
  local slot = V.slots[1].frame
  slot:GetScript("OnEnter")(slot)
  truthy(GameTooltip.lines[1].text:find(ns.ScenePage.inert(scene.name), 1, true), "full scene name")
  truthy(GameTooltip.lines[1].text:find(ns.L.WHEELVIEW_SLOT_TIP, 1, true))
  ns.Store.setSlot(1, 1, false)
  eq(GameTooltip.lines[1].text, ns.L.WHEELVIEW_SLOT_TIP)
  slot:GetScript("OnLeave")(slot)
  eq(GameTooltip:IsShown(), false)
end)

test("slots take a scene or an emote through Store.setSlot, Clear empties, a drag swaps, a deleted scene leaves it empty", function()
  local ns = loaded()
  local toast = assert(ns.Store.addScene("Toast"))
  local calls = {}
  local setSlot = ns.Store.setSlot
  ns.Store.setSlot = function(...) calls[#calls + 1] = { ... }; return setSlot(...) end
  local V = wheelView(ns)
  eq(#V.slots, 8, "eight slots")
  for i = 1, 8 do
    truthy(within(V.slots[i].frame, V.ring), "slot " .. i .. " on the ring")
    eq(V.slots[i].label:GetText(), ns.L.WHEELVIEW_EMPTY, "slot " .. i .. " empty")
  end
  -- Laid out like the wheel: slot 1 at the top, slot 3 to the right, slot 5 at the bottom.
  local x1, y1 = middle(V.slots[1].frame)
  local x3, y3 = middle(V.slots[3].frame)
  local x5, y5 = middle(V.slots[5].frame)
  local cx, cy = middle(V.hub)
  truthy(math.abs(x1 - cx) < 1 and y1 > cy, "slot 1 straight up")
  truthy(x3 > cx and math.abs(y3 - cy) < 1, "slot 3 to the right")
  truthy(math.abs(x5 - cx) < 1 and y5 < cy, "slot 5 straight down")

  click(V.slots[1].frame)
  chooseInMenu(ns, ns.L.WHEELVIEW_PUT_SCENE)
  chooseInMenu(ns, "Toast")
  eq(#calls, 1); eq(calls[1][1], 1); eq(calls[1][2], 1); eq(calls[1][3].kind, "scene"); eq(calls[1][3].id, toast.id)
  eq(pages(ns)[1][1].id, toast.id)
  eq(V.slots[1].label:GetText(), "Toast", "the ring shows its name")

  click(V.slots[5].frame)
  chooseInMenu(ns, ns.L.WHEELVIEW_PUT_EMOTE)
  local picker = ns.Pickers.popup()
  truthy(visible(picker.frame))
  typeInto(picker.filter.edit, "bow")
  press("ENTER")
  eq(#calls, 2); eq(calls[2][2], 5); eq(calls[2][3].kind, "emote"); eq(calls[2][3].token, "BOW")
  eq(V.slots[5].label:GetText(), ns.L("WHEEL_EMOTE_NAME", "bow"))
  truthy(findText(V.ring, "Toast")); truthy(findText(V.ring, "/bow"))

  -- Dragging slot 1 onto slot 5 swaps them, and is no click.
  drag(V.slots[1].frame, middle(V.slots[5].frame))
  eq(ns.UI.Menu.isOpen(), false, "a drag opens no menu")
  eq(pages(ns)[1][1].kind, "emote"); eq(pages(ns)[1][1].token, "BOW")
  eq(pages(ns)[1][5].kind, "scene"); eq(pages(ns)[1][5].id, toast.id)
  eq(V.slots[1].label:GetText(), "/bow"); eq(V.slots[5].label:GetText(), "Toast")
  -- Dropped onto an empty slot it moves; dropped on itself or off the ring nothing happens.
  drag(V.slots[5].frame, middle(V.slots[7].frame))
  eq(pages(ns)[1][5], false); eq(pages(ns)[1][7].id, toast.id)
  local n = #calls
  drag(V.slots[7].frame, middle(V.hub))
  drag(V.slots[7].frame, middle(V.slots[7].frame))
  eq(#calls, n, "nothing written")
  eq(pages(ns)[1][7].id, toast.id)

  -- Clear empties.
  click(V.slots[1].frame)
  chooseInMenu(ns, ns.L.WHEELVIEW_CLEAR)
  eq(pages(ns)[1][1], false)
  eq(V.slots[1].label:GetText(), ns.L.WHEELVIEW_EMPTY)

  -- A slot whose scene was deleted shows empty.
  truthy(ns.Store.deleteScene(toast.id))
  eq(V.slots[7].label:GetText(), ns.L.WHEELVIEW_EMPTY)
  eq(findText(V.ring, "Toast"), nil)
  -- Saved data pointing at a scene that is not there (the slot read as it is) shows empty too.
  pages(ns)[1][2] = { kind = "scene", id = 987654 }
  ns.WheelView.refresh()
  eq(V.slots[2].label:GetText(), ns.L.WHEELVIEW_EMPTY)
  ns.Store.setSlot = setSlot
end)

----------------------------------------------------------------------------------------------------
-- Pages and the key
----------------------------------------------------------------------------------------------------

test("pages: + Page stops at 10, a page with slots asks before it goes, the only page stays; the key is set, refused in combat, canceled by Escape, cleared", function()
  local ns = loaded()
  local V = wheelView(ns)
  local L = ns.L
  eq(#pages(ns), 1)
  eq(V.removePage.frame:IsEnabled(), false, "the only page cannot be removed")
  eq(ns.Store.removePage(1), false)
  truthy(findText(V.frame, L("WHEELVIEW_PAGE", 1, 1)))
  for _ = 1, 12 do
    if V.addPage.frame:IsEnabled() then click(V.addPage.frame) end
  end
  eq(#pages(ns), 10, "stops at 10")
  eq(V.addPage.frame:IsEnabled(), false)
  eq(V.page, 10, "the new page is shown")
  truthy(findText(V.frame, L("WHEELVIEW_PAGE", 10, 10)))
  local dots = 0
  for _, dot in ipairs(V.dots) do if visible(dot) then dots = dots + 1 end end
  eq(dots, 10, "a dot for each page")
  click(V.prev.frame)
  eq(V.page, 9)
  click(V.next.frame)
  eq(V.page, 10)
  eq(V.next.frame:IsEnabled(), false, "no page after the last")
  click(V.dots[2])
  eq(V.page, 2, "a dot goes to its page")
  click(V.next.frame); click(V.next.frame)
  eq(V.page, 4)

  truthy(ns.Store.setSlot(4, 3, { kind = "emote", token = "BOW" }))
  click(V.removePage.frame)
  local confirm = V.lastConfirm
  truthy(confirm and visible(confirm.shade), "a page with slots asks first")
  eq(#pages(ns), 10, "nothing yet")
  click(confirm.yes.frame)
  eq(#pages(ns), 9)
  eq(pages(ns)[4][3], false, "page 4 is the one that was page 5")
  truthy(V.page <= 9)
  click(V.removePage.frame)
  eq(visible(confirm.shade), false, "an empty page goes without a question")
  eq(#pages(ns), 8)
  truthy(V.addPage.frame:IsEnabled())

  -- The key.
  eq(GetBindingKey("MUMMER_WHEEL"), nil)
  truthy(findText(V.frame, L.WHEELVIEW_UNBOUND), "unbound: the prominent hint")
  eq(V.clearKey.frame:IsEnabled(), false)
  click(V.setKey.frame)
  truthy(V.capturing(), "waiting for a key")
  truthy(findText(V.frame, L.WHEELVIEW_CAPTURE))
  key("ESCAPE")
  eq(V.capturing(), false, "Escape cancels")
  eq(GetBindingKey("MUMMER_WHEEL"), nil, "Escape is not bound")
  truthy(ns.Window.isOpen(), "and does not close the window")

  WORLD.combat = true
  click(V.setKey.frame)
  eq(V.capturing(), false, "not in combat")
  truthy(findText(V.frame, L.WHEELVIEW_COMBAT), "says to try after combat")
  eq(MOCK.propagateInCombat, nil, "no keyboard call in combat")
  WORLD.combat = false

  MOCK.savedBindings = nil
  click(V.setKey.frame)
  key("LSHIFT")
  truthy(V.capturing(), "a modifier alone is not a key")
  WORLD.shift = true
  key("G")
  WORLD.shift = false
  eq(V.capturing(), false)
  eq(GetBindingKey("MUMMER_WHEEL"), "SHIFT-G", "bound with its modifier")
  eq(MOCK.savedBindings, GetCurrentBindingSet(), "saved to the binding set in use")
  truthy(findText(V.frame, L("WHEELVIEW_KEY", "SHIFT-G")), "and shown")
  eq(findText(V.frame, L.WHEELVIEW_UNBOUND), nil)
  truthy(findText(V.frame, L("WHEELVIEW_TRY", "SHIFT-G")))

  -- A key arriving once combat has begun is refused.
  click(V.setKey.frame)
  WORLD.combat = true
  key("H")
  eq(V.capturing(), false)
  eq(GetBindingKey("MUMMER_WHEEL"), "SHIFT-G", "nothing bound in combat")
  eq(MOCK.bindingInCombat, nil, "SetBinding never called in combat")
  truthy(findText(V.frame, L.WHEELVIEW_COMBAT))
  WORLD.combat = false

  -- A new key replaces the old one.
  click(V.setKey.frame)
  key("F7")
  eq(GetBindingKey("MUMMER_WHEEL"), "F7")
  eq(GetBindingAction("SHIFT-G"), "", "the old key let go")
  click(V.clearKey.frame)
  eq(GetBindingKey("MUMMER_WHEEL"), nil, "cleared")
  truthy(findText(V.frame, L.WHEELVIEW_UNBOUND))

  -- A key bound in the game's own Key Bindings shows at once, and in the minimap button's tooltip.
  SetBinding("F9", "MUMMER_WHEEL")
  truthy(findText(V.frame, L("WHEELVIEW_KEY", "F9")))
  local b = ns.Launcher.button
  b:GetScript("OnEnter")(b)
  local tip = {}
  for _, line in ipairs(GameTooltip.lines) do tip[#tip + 1] = line.text end
  eq(table.concat(tip, "\n"), L("LAUNCHER_TOOLTIP", L.LAUNCHER_MUTE, L("LAUNCHER_WHEEL", "F9")), "the tooltip names the wheel key")
  b:GetScript("OnLeave")(b)
end)

----------------------------------------------------------------------------------------------------
-- Pending actions keep to their voice; the key is bound before the old one goes
----------------------------------------------------------------------------------------------------

test("a question, menu, picker or drag left over from another voice does nothing, and popups close on a voice switch or the window hiding", function()
  local ns = loaded()
  local V = wheelView(ns)
  local a = ns.Store.voice().key
  ns.Store.addPage(); ns.Store.addPage()
  for p = 1, 3 do truthy(ns.Store.setSlot(p, 1, { kind = "emote", token = "BOW" })) end
  local b = ns.Store.newVoice("Other")
  ns.Store.useVoice(b.key)
  ns.Store.addPage(); ns.Store.addPage()
  for p = 1, 3 do truthy(ns.Store.setSlot(p, 1, { kind = "emote", token = "WAVE" })) end
  ns.Store.useVoice(a)
  V.page = 3
  ns.WheelView.refresh()

  -- The question: up on voice A page 3, the voice switched to B, Yes clicked.
  local confirm, onYes = ns.UI.Confirm, nil
  ns.UI.Confirm = function(text, yes, fn) onYes = fn; return confirm(text, yes, fn) end
  click(V.removePage.frame)
  ns.UI.Confirm = confirm
  local confirm = V.lastConfirm
  truthy(confirm and visible(confirm.shade) and onYes)
  ns.Store.useVoice(b.key)
  eq(visible(confirm.shade), false, "the question closes when the voice changes")
  onYes()   -- even were its Yes still reached
  eq(#pages(ns), 3, "voice B keeps its pages")
  eq(pages(ns)[3][1].token, "WAVE")
  ns.Store.useVoice(a)
  eq(#pages(ns), 3, "voice A keeps its pages")

  -- The slot menu and what it opens.
  V.page = 1
  ns.WheelView.refresh()
  click(V.slots[1].frame)
  truthy(ns.UI.Menu.isOpen())
  local items = ns.UI.Menu.popup(1).list.items
  local clear
  for _, item in ipairs(items) do if item.text == ns.L.WHEELVIEW_CLEAR then clear = item end end
  ns.Store.useVoice(b.key)
  eq(ns.UI.Menu.isOpen(), false, "the menu closes when the voice changes")
  clear.onClick(clear)
  eq(pages(ns)[1][1].token, "WAVE", "Clear from voice A's menu leaves voice B alone")
  ns.Store.useVoice(a)
  eq(pages(ns)[1][1].token, "BOW")

  click(V.slots[2].frame)
  chooseInMenu(ns, ns.L.WHEELVIEW_PUT_EMOTE)
  local picker = ns.Pickers.popup()
  truthy(visible(picker.frame))
  ns.Store.useVoice(b.key)
  if visible(picker.frame) then
    typeInto(picker.filter.edit, "bow")
    press("ENTER")
  end
  eq(pages(ns)[1][2], false, "the emote picker opened for voice A writes nothing to voice B")
  ns.Pickers.close()
  ns.Store.useVoice(a)
  eq(pages(ns)[1][2], false)

  -- A drag begun on voice A and dropped after the switch.
  local dragStart, dragStop = V.slots[1].frame:GetScript("OnDragStart"), V.slots[1].frame:GetScript("OnDragStop")
  dragStart(V.slots[1].frame)
  ns.Store.useVoice(b.key)
  dragStop(V.slots[1].frame)
  eq(pages(ns)[1][1].token, "WAVE")
  eq(pages(ns)[1][2], false)
  ns.Store.useVoice(a)

  -- The window hiding closes a menu and a question.
  click(V.slots[1].frame)
  truthy(ns.UI.Menu.isOpen())
  ns.Window.close()
  eq(ns.UI.Menu.isOpen(), false, "the menu closes with the window")
  wheelView(ns)
  click(V.removePage.frame)
  truthy(visible(V.lastConfirm.shade))
  ns.Window.close()
  eq(visible(V.lastConfirm.shade), false, "the question closes with the window")
  eq(#pages(ns), 3)
end)

test("a blocked keyboard call leaves Set key closed and the existing binding alone", function()
  local ns = loaded()
  local V = wheelView(ns)
  SetBinding("F7", "MUMMER_WHEEL")
  MOCK.forbidden = { SetPropagateKeyboardInput = true }
  click(V.setKey.frame)
  eq(V.capturing(), false)
  eq(visible(V.catcher), false)
  truthy(findText(V.frame, ns.L.WHEELVIEW_BIND_FAILED))
  key("F8")
  eq(GetBindingKey("MUMMER_WHEEL"), "F7")
end)

test("Clear key reports a refused unbind without saving", function()
  local ns = loaded()
  local V = wheelView(ns)
  SetBinding("F7", "MUMMER_WHEEL")
  MOCK.forbidden = { SetBinding = true }
  click(V.clearKey.frame)
  eq(GetBindingKey("MUMMER_WHEEL"), "F7")
  eq(MOCK.savedBindings, nil)
  truthy(findText(V.frame, ns.L.WHEELVIEW_BIND_FAILED))
end)

test("Clear key reports a blocked save", function()
  local ns = loaded()
  local V = wheelView(ns)
  SetBinding("F7", "MUMMER_WHEEL")
  MOCK.forbidden = { SaveBindings = true }
  click(V.clearKey.frame)
  truthy(findText(V.frame, ns.L.WHEELVIEW_SAVE_FAILED))
end)

test("Set key reports a blocked save even if the binding changed for this session", function()
  local ns = loaded()
  local V = wheelView(ns)
  MOCK.forbidden = { SaveBindings = true }
  click(V.setKey.frame)
  key("F7")
  eq(GetBindingKey("MUMMER_WHEEL"), "F7")
  truthy(findText(V.frame, ns.L.WHEELVIEW_SAVE_FAILED))
end)

test("Set key binds the new key first: a refusal (nil or false) keeps the old key and saves nothing", function()
  local ns = loaded()
  local V = wheelView(ns)
  local L = ns.L
  click(V.setKey.frame)
  key("F7")
  eq(GetBindingKey("MUMMER_WHEEL"), "F7")
  local real = SetBinding
  for _, refusal in ipairs({ "nil", "false" }) do
    local calls = {}
    SetBinding = function(k, command)
      calls[#calls + 1] = { k, command }
      if command ~= nil then
        if refusal == "nil" then return nil end
        return false
      end
      return real(k, command)
    end
    MOCK.savedBindings = nil
    click(V.setKey.frame)
    key("F8")
    eq(calls[1][1], "F8", refusal .. ": the new key is tried first")
    eq(calls[1][2], "MUMMER_WHEEL")
    eq(#calls, 1, refusal .. ": nothing let go")
    eq(GetBindingKey("MUMMER_WHEEL"), "F7", refusal .. ": the old key still opens the wheel")
    eq(MOCK.savedBindings, nil, refusal .. ": nothing saved")
    truthy(findText(V.frame, L.WHEELVIEW_BIND_FAILED), refusal .. ": says so")
  end
  SetBinding = real
end)

test("a replaced key is named as the game writes it, and the Meta key is part of a captured key", function()
  local ns = loaded()
  local V = wheelView(ns)
  local L = ns.L
  GetBindingText = function(k) return "Pretty " .. k end
  BINDING_NAME_TOGGLEWORLDMAP = "Open the map"
  SetBinding("M", "TOGGLEWORLDMAP")
  click(V.setKey.frame)
  key("M")
  eq(GetBindingKey("MUMMER_WHEEL"), "M")
  truthy(findText(V.frame, L("WHEELVIEW_REPLACED", "Pretty M", "Open the map")), "the key in the game's words")

  WORLD.alt, WORLD.ctrl, WORLD.shift, WORLD.meta = true, true, true, true
  click(V.setKey.frame)
  key("K")
  eq(GetBindingKey("MUMMER_WHEEL"), "ALT-CTRL-SHIFT-META-K", "the game's order of modifiers")
  WORLD.alt, WORLD.ctrl, WORLD.shift = false, false, false
  click(V.setKey.frame)
  key("J")
  eq(GetBindingKey("MUMMER_WHEEL"), "META-J")
  IsMetaKeyDown = nil
  click(V.setKey.frame)
  key("L")
  eq(GetBindingKey("MUMMER_WHEEL"), "L", "no Meta where the client has no IsMetaKeyDown")
  WORLD.meta = false
end)

test("Set key takes a middle or side mouse button, with its modifiers; a left or right click cancels", function()
  local ns = loaded()
  local V = wheelView(ns)
  click(V.setKey.frame)
  truthy(visible(V.catcher), "the catcher covers the screen while waiting")
  click(V.catcher, "Button4")
  eq(V.capturing(), false)
  eq(GetBindingKey("MUMMER_WHEEL"), "BUTTON4")
  eq(visible(V.catcher), false)
  WORLD.shift = true
  click(V.setKey.frame)
  click(V.catcher, "MiddleButton")
  WORLD.shift = false
  eq(GetBindingKey("MUMMER_WHEEL"), "SHIFT-BUTTON3", "the middle button with its modifier")
  for _, button in ipairs({ "LeftButton", "RightButton" }) do
    click(V.setKey.frame)
    click(V.catcher, button)
    eq(V.capturing(), false, button .. " ends the wait")
    eq(GetBindingKey("MUMMER_WHEEL"), "SHIFT-BUTTON3", button .. " is never bound")
  end
end)

----------------------------------------------------------------------------------------------------
-- Layout
----------------------------------------------------------------------------------------------------

test("smallest window, each theme: the ring, page controls and key panel stay inside the view and apart", function()
  local ns = loaded(SMALL)
  for _ = 1, 9 do ns.Store.addPage() end
  local s = assert(ns.Store.addScene("A scene with quite a long name for a slot"))
  for i = 1, 8 do ns.Store.setSlot(1, i, { kind = "scene", id = s.id }) end
  ns.L.WHEELVIEW_HEADING = string.rep("A very long heading for the wheel ", 8)   -- truncated, not over the key panel
  local V = wheelView(ns)
  WORLD.combat = true
  click(V.setKey.frame)   -- the combat message showing, the longest the panel gets
  WORLD.combat = false
  for _, theme in ipairs(ns.Theme.list()) do
    truthy(ns.Theme.use(theme.name))
    local label = theme.name
    local groups = { { V.heading.frame, V.ring }, V.pageParts(), V.keyParts() }
    local all = {}
    for g, group in ipairs(groups) do
      for _, part in ipairs(group) do
        if visible(part) then
          truthy(within(part, V.frame), label .. ": inside the view")
          all[#all + 1] = { part = part, group = g }
        end
      end
    end
    truthy(#all >= 10, label .. ": the parts are there")
    for i = 1, #all do
      for j = i + 1, #all do
        eq(overlap(all[i].part, all[j].part), false, label .. ": parts " .. i .. " and " .. j .. " apart")
      end
    end
    for i = 1, 8 do
      truthy(within(V.slots[i].frame, V.ring), label .. ": slot inside the ring")
      for j = i + 1, 8 do eq(overlap(V.slots[i].frame, V.slots[j].frame), false, label .. ": slots apart") end
      eq(overlap(V.slots[i].frame, V.hub), false, label .. ": slot off the hub")
    end
  end
end)

test("wheel editor and settings link both ways and show the active page", function()
  local ns = loaded(SMALL)
  ns.Store.addPage()
  ns.Store.setPageName(2, "Tavern")
  ns.Store.setSlot(2, 1, { kind = "emote", token = "BOW" })
  local V = wheelView(ns)
  click(V.next.frame)
  truthy(findText(V.hub, "Tavern"))
  truthy(findText(V.hub, ns.L.WHEELVIEW_SLOT_ONE))
  click(V.preferences.frame)
  local S = ns.SettingsView
  eq(ns.Window.current(), "settings")
  eq(S.tab, "look", "the wheel's group is on the Look tab")
  S.reveal(S.wheel.edit.frame)
  truthy(visible(S.wheel.edit.frame))
  truthy(S.wheel.preview.nodes[1].filled)
  eq(S.wheel.preview.nodes[2].filled, false)
  local before = S.wheel.preview.rim:GetWidth()
  ns.Store.setWheelScale(1.5)
  truthy(S.wheel.preview.rim:GetWidth() > before)
  click(S.wheel.pageRing.frame)
  eq(ns.Store.settings().wheelPageRing, false)
  click(S.wheel.edit.frame)
  eq(ns.Window.current(), "wheel"); eq(V.page, 2)
end)

test("settings navigation reaches the wheel and the motion switch persists", function()
  local ns = loaded(SMALL)
  ns.Window.open("settings", "wheel")
  local S = ns.SettingsView
  eq(S.tab, "look")
  S.reveal(S.groups.wheel.heading.frame)
  truthy(visible(S.groups.wheel.heading.frame))
  S.reveal(S.wheel.reduceMotion.frame)
  click(S.wheel.reduceMotion.frame)
  eq(ns.Store.settings().reduceMotion, true)
  eq(S.body:GetAlpha(), 1); eq(S.body:GetScript("OnUpdate"), nil)
  click(S.wheel.edit.frame)
  eq(ns.WheelView.art.frame:GetScript("OnUpdate"), nil)
  ns.Window.open("settings", "about")
  eq(S.tabs:get(), "about")
  eq(findText(S.groups.about.frame, "SpeakEasy"), nil)
end)

test("switching pages clears page-name focus so typing never overwrites the next page", function()
  local ns = loaded(SMALL)
  ns.Store.addPage()
  ns.Store.setPageName(1, "Town")
  ns.Store.setPageName(2, "Raid")
  local V = wheelView(ns)
  V.pageName:focus()
  click(V.next.frame)
  eq(V.pageName.edit:HasFocus(), false)
  eq(V.pageName:get(), "Raid")
  eq(ns.Store.pageName(1), "Town")
  eq(ns.Store.pageName(2), "Raid")
end)
