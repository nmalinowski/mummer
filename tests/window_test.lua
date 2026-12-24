-- The window shell, the sidebar and the launcher.

local function loaded(db, charDb)
  local ns = fresh()
  local d, c = ns.Store.load(db or {}, charDb or {}, "Aria-Realm")
  ns.Store.setSetting("setupDone", true)   -- the first-run setup and What's new have their own tests
  ns.Store.setSetting("newsSeen", ns.News.VERSION)
  ns.Bus.emit("addon.loaded")
  return ns, d, c
end

-- Scenes by name on the active voice, each with one enabled line unless lines is given.
local function scenes(ns, names, lines)
  local out = {}
  for i, name in ipairs(names) do
    local scene = assert(ns.Store.addScene(name))
    for _ = 1, (lines and lines[i] or 1) do ns.Store.addLine(scene.id, "Hello") end
    out[i] = scene
  end
  return out
end

-- The visible row showing the scene with this id, scrolling to it first.
local function rowFor(list, id)
  for i, item in ipairs(list.items) do
    if item.id == id then list:scrollTo(i) break end
  end
  for _, row in ipairs(list.rows) do
    if visible(row) and row.item and row.item.id == id then return row end
  end
  return nil
end

local function names(list)
  local out = {}
  for i, item in ipairs(list.items) do out[i] = item.name end
  return table.concat(out, ",")
end

local function shownRows(list)
  local n = 0
  for _, row in ipairs(list.rows) do if visible(row) then n = n + 1 end end
  return n
end

-- A view that records what the window asks of it.
local function fakeView(ns, name)
  local v = { built = 0, shown = {}, refreshed = 0 }
  ns.Window.view(name, {
    build = function(parent)
      v.built = v.built + 1
      v.frame = CreateFrame("Frame", nil, parent)
      return v.frame
    end,
    show = function(arg, opts) v.shown[#v.shown + 1] = { arg = arg, opts = opts } end,
    refresh = function() v.refreshed = v.refreshed + 1 end,
  })
  return v
end

----------------------------------------------------------------------------------------------------
-- Opening and closing
----------------------------------------------------------------------------------------------------

test("toggle opens and closes the window, built on first open only", function()
  local ns = loaded()
  local W = ns.Window
  eq(W.frame, nil, "nothing built before the first open"); eq(_G.MummerWindow, nil)
  eq(W.isOpen(), false)
  W.toggle()
  eq(W.isOpen(), true); truthy(visible(W.frame))
  eq(W.frame:GetFrameStrata(), "HIGH")
  eq(W.frame, _G.MummerWindow)
  local special = false
  for _, name in ipairs(UISpecialFrames) do if name == "MummerWindow" then special = true end end
  truthy(special, "Escape closes it through UISpecialFrames")
  truthy(findText(W.title, ns.L.WINDOW_TITLE), "the title bar says Mummer")
  local frame = W.frame
  W.toggle()
  eq(W.isOpen(), false); eq(visible(frame), false)
  W.toggle()
  eq(W.frame, frame, "built once")
  click(W.closeButton.frame)
  eq(W.isOpen(), false)
  eq(#printed(), 0)
end)

test("/mum with no argument, the binding and ui.toggle all toggle the window", function()
  local ns = loaded()
  SlashCmdList.MUMMER("")
  eq(ns.Window.isOpen(), true)
  eq(#printed(), 0, "no 'no window yet' line any more")
  Mummer_Toggle()
  eq(ns.Window.isOpen(), false)
  ns.Bus.emit("ui.toggle")
  eq(ns.Window.isOpen(), true)
  local xml = READ_FILE("Bindings.xml")
  truthy(xml:find('name="MUMMER_TOGGLE"', 1, true))
  truthy(xml:find("Mummer_Toggle()", 1, true))
  eq(BINDING_NAME_MUMMER_TOGGLE, "Open Mummer")
  eq(#printed(), 0)
end)

test("toggling before the saved data has loaded prints NOT_READY and builds nothing", function()
  local ns = fresh()
  ns.Window.toggle()
  eq(printed()[1], ns.L.NOT_READY)
  eq(ns.Window.frame, nil); eq(_G.MummerWindow, nil); eq(ns.Window.isOpen(), false)
  ns.Bus.emit("ui.toggle")
  eq(printed()[1], ns.L.NOT_READY)
  ns.Window.open("scene")
  eq(ns.Window.frame, nil)
end)

test("the window opens and closes in combat without an error", function()
  local ns = loaded()
  scenes(ns, { "Greeting" })
  WORLD.combat = true
  ns.Window.toggle()
  eq(ns.Window.isOpen(), true)
  click(ns.Sidebar.nav.activity)
  ns.Window.toggle()
  eq(ns.Window.isOpen(), false)
  eq(#printed(), 0)
end)

test("Escape closes the window, but an edit with the focus or an open menu takes it first", function()
  local ns = loaded()
  local W, S = ns.Window, ns.Sidebar
  W.open()
  key("ESCAPE")
  eq(W.isOpen(), false, "Escape closed it")
  W.open()
  S.filter:focus()
  key("ESCAPE")
  eq(W.isOpen(), true, "the edit took the first Escape"); eq(focused(), nil)
  click(S.voiceButton)
  eq(ns.UI.Menu.isOpen(), true)
  key("ESCAPE")
  eq(ns.UI.Menu.isOpen(), false); eq(W.isOpen(), true, "the menu took it")
  tick(0.01)   -- a frame of the game passes between two key presses
  key("ESCAPE")
  eq(W.isOpen(), false)
  eq(#printed(), 0)
end)

test("the sidebar offers the dialect and tongue builders beside the other views", function()
  local ns = loaded()
  local W, S = ns.Window, ns.Sidebar
  W.open()
  truthy(S.nav.dialect, "the dialect button"); truthy(S.nav.tongue, "the tongue button")
  truthy(findText(S.frame, ns.L.NAV_TONGUE), "the tongue button is labelled")
  click(S.nav.tongue)
  eq(W.current(), "tongue")
  click(S.nav.dialect)
  eq(W.current(), "dialect")
  eq(#printed(), 0)
end)

test("views are built once, on first use, and shown with their argument", function()
  local ns = loaded()
  local W, S = ns.Window, ns.Sidebar
  local activity = fakeView(ns, "activity")
  local settings = fakeView(ns, "settings")
  eq(activity.built, 0)
  W.open()
  click(S.nav.activity)
  eq(activity.built, 1); eq(#activity.shown, 1); eq(W.current(), "activity")
  truthy(visible(activity.frame)); truthy(within(activity.frame, W.content))
  click(S.nav.settings)
  eq(settings.built, 1); eq(visible(activity.frame), false); truthy(visible(settings.frame))
  W.open("activity", 42)
  eq(activity.built, 1, "not built again"); eq(activity.shown[2].arg, 42)
  local before = activity.refreshed
  ns.Store.addScene("Fresh")
  truthy(activity.refreshed > before, "the view in front is refreshed on store.changed")
  eq(#printed(), 0)
end)

----------------------------------------------------------------------------------------------------
-- Position, size and scale
----------------------------------------------------------------------------------------------------

test("position, size and scale persist through a reload with the same saved tables", function()
  local ns, db, charDb = loaded()
  local W = ns.Window
  W.open()
  local f = W.frame
  eq(f:GetWidth(), 820); eq(f:GetHeight(), 520)
  local l, t = f:GetLeft(), f:GetTop()
  local tl, tb, tw, th = rect(W.title)
  drag(W.title, tl + tw / 2 - 40, tb + th / 2 - 30)
  eq(f:GetLeft(), l - 40); eq(f:GetTop(), t - 30)
  eq(db.settings.window.x, l - 40); eq(db.settings.window.y, t - 30)
  local gl, gb, gw, gh = rect(W.grip)
  drag(W.grip, gl + gw / 2 + 60, gb + gh / 2 - 20)
  eq(f:GetWidth(), 880); eq(f:GetHeight(), 540)
  eq(f:GetLeft(), l - 40, "the top left stays put while sizing"); eq(f:GetTop(), t - 30)
  eq(db.settings.window.w, 880); eq(db.settings.window.h, 540)
  gl, gb, gw, gh = rect(W.grip)
  drag(W.grip, gl + gw / 2 + 2000, gb + gh / 2 - 2000)
  eq(db.settings.window.w, 1400, "held to the widest allowed"); eq(db.settings.window.h, 1000)
  gl, gb, gw, gh = rect(W.grip)
  drag(W.grip, gl - 3000, gb + 3000)
  eq(f:GetWidth(), 720, "and the narrowest"); eq(f:GetHeight(), 460)
  W.setScale(1.2)
  eq(f:GetScale(), 1.2); eq(db.settings.window.scale, 1.2)
  local x, y = db.settings.window.x, db.settings.window.y
  truthy(within(f, UIParent), "still on screen after scaling")

  local ns2 = loaded(db, charDb)
  ns2.Window.open()
  local g = ns2.Window.frame
  eq(g:GetScale(), 1.2); eq(g:GetWidth(), 720); eq(g:GetHeight(), 460)
  truthy(math.abs(g:GetLeft() - x) < 0.001 and math.abs(g:GetTop() - y) < 0.001, "same place")
  eq(#printed(), 0)
end)

test("a saved position off the screen is brought back on screen", function()
  local db = { settings = { window = { x = 5000, y = -3000, w = 820, h = 520, scale = 1 } } }
  local ns = loaded(db)
  ns.Window.open()
  truthy(within(ns.Window.frame, UIParent), "on screen")
  local db2 = { settings = { window = { x = -900, y = 4000, w = 720, h = 460, scale = 1.3 } } }
  local ns2 = loaded(db2)
  ns2.Window.open()
  truthy(within(ns2.Window.frame, UIParent), "on screen at scale 1.3")
end)

----------------------------------------------------------------------------------------------------
-- Layout
----------------------------------------------------------------------------------------------------

test("at the smallest and largest size, in every theme, the parts do not overlap and all is inside", function()
  for _, size in ipairs({ { 720, 460 }, { 1400, 1000 } }) do
    local db = { settings = { window = { w = size[1], h = size[2], scale = 1 } } }
    local ns = loaded(db)
    local made = {}
    for i = 1, 30 do made[i] = "Scene " .. i end
    made[31] = string.rep("Abcdefgh", 8)
    scenes(ns, made, nil)
    ns.Store.linkProfile(ns.Store.voice().key, "Aria")
    local W, S = ns.Window, ns.Sidebar
    W.open()
    for _, theme in ipairs(ns.Theme.list()) do
      truthy(ns.Theme.use(theme.name), theme.name)
      local where = theme.name .. " at " .. size[1] .. "x" .. size[2]
      local _, _, w, h = rect(W.frame)
      eq(w, size[1], where); eq(h, size[2], where)
      eq(overlap(W.title, W.sidebar), false, where .. ": title and sidebar")
      eq(overlap(W.title, W.content), false, where .. ": title and content")
      eq(overlap(W.sidebar, W.content), false, where .. ": sidebar and content")
      eq(select(3, rect(W.sidebar)), 190, where .. ": sidebar width")
      for _, d in ipairs(descendants(W.frame, function(o) return visible(o) and rect(o) ~= nil end)) do
        -- What is drawn: a page part half scrolled out of view is clipped by its ScrollFrame.
        truthy(drawnWithin(d, W.frame), where .. ": something sticks out of the window")
      end
      for _, d in ipairs(descendants(W.sidebar, function(o) return visible(o) and rect(o) ~= nil end)) do
        truthy(within(d, W.sidebar), where .. ": something sticks out of the sidebar")
      end
      -- The sidebar's own parts are stacked, none on another.
      local parts = { S.voiceButton, S.status, S.mrp.frame, S.filter.frame, S.list.frame, S.newButton.frame,
                      S.nav.wheel, S.nav.activity, S.nav.settings }
      for i = 1, #parts do
        truthy(visible(parts[i]), where .. ": part " .. i .. " shown")
        for j = i + 1, #parts do
          eq(overlap(parts[i], parts[j]), false, where .. ": parts " .. i .. " and " .. j)
        end
      end
      truthy(shownRows(S.list) >= 5, where .. ": the list shows rows")
    end
    eq(#printed(), 0)
  end
end)

----------------------------------------------------------------------------------------------------
-- The scene list
----------------------------------------------------------------------------------------------------

test("200 scenes make at most a screenful of row frames and the list scrolls", function()
  local ns = loaded()
  local made = {}
  for i = 1, 200 do made[i] = string.format("Scene %03d", i) end
  scenes(ns, made, nil)
  ns.Window.open()
  local list = ns.Sidebar.list
  eq(#list.items, 200)
  local _, _, _, h = rect(list.frame)
  truthy(#list.rows <= math.ceil(h / 22) + 2, "rows made: " .. #list.rows)
  local first = list:visibleRange()
  eq(first, 1)
  wheel(list.frame, -1)
  first = list:visibleRange()
  eq(first, 4, "three rows per notch")
  local row = rowFor(list, list.items[200].id)
  truthy(row, "the last scene can be scrolled to")
  truthy(findText(ns.Sidebar.frame, "Scene 200"))
end)

test("a row shows the name, the enabled line count, a warning without lines, dimmed when off", function()
  local ns = loaded()
  local made = scenes(ns, { "Greeting", "Silent", "Resting" }, { 3, 0, 1 })
  local line = ns.Store.scene("Greeting").lines[1]
  ns.Store.updateLine(made[1].id, line.id, { enabled = false })
  ns.Store.updateScene(made[3].id, { enabled = false })
  ns.Window.open()
  local list = ns.Sidebar.list
  local greet = rowFor(list, made[1].id)
  eq(greet.name:GetText(), "Greeting"); eq(greet.count:GetText(), "2")
  eq(visible(greet.warn), false)
  local silent = rowFor(list, made[2].id)
  eq(silent.count:GetText(), "0"); truthy(visible(silent.warn), "no enabled lines: a warning")
  eq(overlap(silent.warn, silent.count), false); eq(overlap(silent.name, silent.warn), false)
  local resting = rowFor(list, made[3].id)
  local Theme = ns.Theme
  eq(string.format("%g,%g,%g", resting.name:GetTextColor()), string.format("%g,%g,%g", Theme.color("muted")), "dimmed")
  eq(string.format("%g,%g,%g", silent.name:GetTextColor()), string.format("%g,%g,%g", Theme.color("ink")), "on: not dimmed")
end)

test("a 64-character scene name is cut to fit its row", function()
  local ns = loaded()
  local long = string.rep("Abcdefgh", 8)
  eq(#long, 64)
  local made = scenes(ns, { long }, { 12 })
  ns.Window.open()
  local row = rowFor(ns.Sidebar.list, made[1].id)
  truthy(row)
  truthy(within(row.name, row), "the name stays in its row")
  truthy(row.name:IsTruncated(), "and is cut")
  eq(overlap(row.name, row.count), false, "it does not run over the count")
  truthy(within(row, ns.Sidebar.frame))
end)

test("clicking a row selects it in the selection color and shows the scene", function()
  local ns = loaded()
  local page = fakeView(ns, "scene")
  local made = scenes(ns, { "Greeting", "Farewell" })
  ns.Window.open()
  local S = ns.Sidebar
  eq(S.selected(), made[1].id, "the first scene is selected on opening")
  eq(page.shown[#page.shown].arg, made[1].id)
  click(rowFor(S.list, made[2].id))
  eq(S.selected(), made[2].id)
  eq(page.shown[#page.shown].arg, made[2].id); eq(ns.Window.current(), "scene")
  local row = rowFor(S.list, made[2].id)
  truthy(visible(row.sel), "the selected row is filled")
  eq(string.format("%g,%g,%g", row.name:GetTextColor()), string.format("%g,%g,%g", ns.Theme.color("selInk")))
  eq(visible(rowFor(S.list, made[1].id).sel), false)
  ns.Window.showScene(made[1].id)
  eq(S.selected(), made[1].id); eq(page.shown[#page.shown].arg, made[1].id)
end)

test("the filter narrows the list ignoring case and keeps the selection", function()
  local ns = loaded()
  local made = scenes(ns, { "Greeting", "Farewell", "Green Tea", "Combat" })
  ns.Window.open()
  local S = ns.Sidebar
  ns.Window.showScene(made[3].id)
  typeInto(S.filter.edit, "GRE")
  eq(names(S.list), "Greeting,Green Tea")
  eq(S.selected(), made[3].id)
  truthy(visible(rowFor(S.list, made[3].id).sel))
  typeInto(S.filter.edit, "zzz")
  eq(#S.list.items, 0); eq(S.selected(), made[3].id, "a filtered-out scene stays selected")
  typeInto(S.filter.edit, "")
  eq(names(S.list), "Greeting,Farewell,Green Tea,Combat")
  eq(S.selected(), made[3].id)
end)

test("a scene filter that matches nothing says so; an empty filter on a voice with no scenes says nothing", function()
  local ns = loaded()
  scenes(ns, { "Greeting", "Farewell" })
  ns.Window.open()
  local S = ns.Sidebar
  eq(visible(S.list.emptyLabel.frame), false)
  typeInto(S.filter.edit, "zzz")
  eq(#S.list.items, 0)
  truthy(visible(S.list.emptyLabel.frame))
  truthy(findText(S.list.frame, ns.L.FILTER_SCENES_NONE))
  typeInto(S.filter.edit, "far")
  eq(names(S.list), "Farewell")
  eq(visible(S.list.emptyLabel.frame), false)
  typeInto(S.filter.edit, "")
  eq(names(S.list), "Greeting,Farewell")
  local ids = {}
  for i, scene in ipairs(ns.Store.voice().scenes) do ids[i] = scene.id end
  for _, id in ipairs(ids) do ns.Store.deleteScene(id) end
  ns.Sidebar.refresh()
  eq(#S.list.items, 0)
  eq(findText(S.list.frame, ns.L.FILTER_SCENES_NONE), nil, "no filter: nothing to say it matched")
  eq(#printed(), 0)
end)

test("+ New scene twice gives New scene and New scene 2, each selected and ready to rename", function()
  local ns = loaded()
  local page = fakeView(ns, "scene")
  ns.Window.open()
  local S = ns.Sidebar
  typeInto(S.filter.edit, "nothing like it")
  click(S.newButton.frame)
  local one = ns.Store.scene("New scene")
  truthy(one)
  eq(S.selected(), one.id)
  eq(S.filter:get(), "", "the filter is cleared so the new scene shows")
  eq(page.shown[#page.shown].arg, one.id); eq(page.shown[#page.shown].opts.rename, true)
  click(S.newButton.frame)
  local two = ns.Store.scene("New scene 2")
  truthy(two); eq(S.selected(), two.id)
  truthy(rowFor(S.list, two.id))
  eq(#printed(), 0)
end)

test("deleting the selected scene selects another, and with none left shows the empty state", function()
  local ns = loaded()
  local made = scenes(ns, { "Greeting", "Farewell" })
  local W = ns.Window
  W.open()
  W.showScene(made[2].id)
  eq(findText(W.content, ns.L.NO_SCENES), nil)
  ns.Store.deleteScene(made[2].id)
  eq(ns.Sidebar.selected(), made[1].id)
  eq(names(ns.Sidebar.list), "Greeting")
  ns.Store.deleteScene(made[1].id)
  eq(ns.Sidebar.selected(), nil)
  truthy(findText(W.content, ns.L.NO_SCENES), "the empty state")
  eq(#ns.Sidebar.list.items, 0)
  click(ns.Sidebar.newButton.frame)
  eq(findText(W.content, ns.L.NO_SCENES), nil)
  eq(#printed(), 0)
end)

----------------------------------------------------------------------------------------------------
-- The voice header
----------------------------------------------------------------------------------------------------

test("the voice menu switches voice and the list follows; Manage voices opens Settings", function()
  local ns = loaded()
  local settings = fakeView(ns, "settings")
  local Store = ns.Store
  scenes(ns, { "Greeting" })
  local home = Store.voice()
  local bard = Store.newVoice("Bard")
  Store.useVoice(bard.key)
  local song = Store.addScene("Song")
  Store.useVoice(home.key)
  ns.Window.open()
  local S = ns.Sidebar
  eq(names(S.list), "Greeting")
  truthy(findText(S.voiceButton, home.name))
  click(S.voiceButton)
  local popup = ns.UI.Menu.popup(1)
  truthy(findText(popup.frame, "Bard")); truthy(findText(popup.frame, ns.L.MANAGE_VOICES))
  click(findText(popup.frame, "Bard"))
  eq(Store.voice().key, bard.key)
  eq(names(S.list), "Song"); eq(S.selected(), song.id)
  truthy(findText(S.voiceButton, "Bard"))
  click(S.voiceButton)
  click(findText(ns.UI.Menu.popup(1).frame, ns.L.MANAGE_VOICES))
  eq(ns.Window.current(), "settings"); eq(settings.built, 1)
  eq(#printed(), 0)
end)

test("the status dot toggles in and out of character and shows Paused", function()
  local ns = loaded()
  local S, P = ns.Sidebar, ns.Persona
  ns.Window.open()
  eq(P.isIC(), true)
  truthy(findText(S.status, ns.L.STATUS_IC))
  click(S.status)
  eq(P.isIC(), false); eq(P.manual(), true)
  truthy(findText(S.status, ns.L.STATUS_OOC))
  click(S.status)
  eq(P.isIC(), true)
  truthy(findText(S.status, ns.L.STATUS_IC))
  ns.Moments.setPaused(true)
  ns.Window.close(); ns.Window.open()
  truthy(findText(S.status, ns.L.STATUS_PAUSED))
  ns.Moments.setPaused(false)
  ns.Window.close(); ns.Window.open()
  eq(findText(S.frame, ns.L.FOLLOWS_MRP), nil)
  ns.Store.linkProfile(ns.Store.voice().key, "Aria")
  truthy(findText(S.frame, ns.L.FOLLOWS_MRP), "follows MyRolePlay once a profile is linked")
  eq(#printed(), 0)
end)

test("a click on Paused does what its line says: unmute when muted, the In character settings when link-paused", function()
  local ns, db = loaded()
  local settings = fakeView(ns, "settings")
  local S, P = ns.Sidebar, ns.Persona
  ns.Window.open()
  local function tipText()
    S.status:GetScript("OnEnter")(S.status)
    local text = GameTooltip.lines[1] and GameTooltip.lines[1].text or ""
    S.status:GetScript("OnLeave")(S.status)
    return text
  end
  ns.Store.setMuted(true)
  truthy(findText(S.status, ns.L.STATUS_MUTED))
  eq(findText(S.status, ns.L.STATUS_PAUSED), nil, "muted says Muted, not Paused")
  eq(tipText(), ns.L.STATUS_TIP_MUTED)
  click(S.status)
  eq(db.settings.muted, false, "unmuted"); eq(P.isIC(), true, "still in character"); eq(P.manual() and true or false, false)
  truthy(findText(S.status, ns.L.STATUS_IC))
  ns.Moments.setPaused(true)
  ns.Store.setMuted(false)   -- any settings change redraws
  truthy(findText(S.status, ns.L.STATUS_PAUSED))
  eq(tipText(), ns.L.STATUS_TIP_PAUSED)
  click(S.status)
  eq(ns.Window.current(), "settings"); eq(settings.shown[#settings.shown].arg, "incharacter")
  eq(P.isIC(), true); eq(P.manual() and true or false, false, "the click did not flip in or out of character")
  eq(ns.Moments.paused(), true, "nor did it unpause")
  truthy(ns.L.STATUS_TIP_MUTED:find("Click", 1, true) and ns.L.STATUS_TIP_PAUSED:find("Click", 1, true), "the tips say what a click does")
  eq(#printed(), 0)
end)

----------------------------------------------------------------------------------------------------
-- Escape in combat, scale
----------------------------------------------------------------------------------------------------

local function special()
  for _, name in ipairs(UISpecialFrames) do if name == "MummerWindow" then return true end end
  return false
end

test("in combat, Escape closes an open menu, picker or question and not the window", function()
  local ns = loaded()
  local W, S = ns.Window, ns.Sidebar
  W.open()
  -- A menu opened out of combat, then the fight starts.
  click(S.voiceButton)
  eq(ns.UI.Menu.isOpen(), true); eq(special(), false, "not closed by Escape while a popup is open")
  WORLD.combat = true
  key("ESCAPE")
  eq(ns.UI.Menu.isOpen(), false, "the menu closed"); eq(W.isOpen(), true, "the window did not")
  tick(0.1)
  eq(special(), true, "back once the popup is gone")
  -- A menu opened in the fight: it cannot take the keyboard, the game's Escape closes it.
  click(S.voiceButton)
  eq(ns.UI.Menu.isOpen(), true)
  key("ESCAPE")
  eq(ns.UI.Menu.isOpen(), false); eq(W.isOpen(), true)
  tick(0.1)
  -- The emote picker and a question, opened in the fight.
  ns.Pickers.emote(S.voiceButton, nil, function() end)
  eq(ns.Pickers.isOpen(), true)
  key("ESCAPE")
  eq(ns.Pickers.isOpen(), false); eq(W.isOpen(), true)
  tick(0.1)
  local asked = ns.UI.Confirm("Sure?", "Yes", function() error("not this") end)
  truthy(visible(asked.shade))
  key("ESCAPE")
  eq(visible(asked.shade), false); eq(W.isOpen(), true)
  tick(0.1)
  key("ESCAPE")
  eq(W.isOpen(), false, "with nothing open, Escape closes the window in combat too")
  eq(#printed(), 0)
end)

test("setScale keeps the window's top left corner where it is on the screen", function()
  local ns, db = loaded({ settings = { window = { x = 10, y = 700, w = 720, h = 460, scale = 1 } } })
  local W = ns.Window
  W.open()
  local l, b, _, h = rect(W.frame)
  local top = b + h
  W.setScale(1.2)
  local l2, b2, _, h2 = rect(W.frame)
  truthy(math.abs(l2 - l) < 0.01, "left: " .. l .. " -> " .. l2)
  truthy(math.abs(b2 + h2 - top) < 0.01, "top: " .. top .. " -> " .. (b2 + h2))
  W.setScale(0.8)
  local l3, b3, _, h3 = rect(W.frame)
  truthy(math.abs(l3 - l) < 0.01 and math.abs(b3 + h3 - top) < 0.01, "and on the way down")
  eq(db.settings.window.scale, 0.8)
  truthy(math.abs(db.settings.window.x - W.frame:GetLeft()) < 0.001, "the saved place is in the window's own units")
end)

----------------------------------------------------------------------------------------------------
-- Launcher
----------------------------------------------------------------------------------------------------

test("the minimap button: left click toggles the window, shift and right click toggles mute", function()
  local ns, db = loaded()
  local b = ns.Launcher.button
  truthy(b); eq(b:GetParent(), Minimap); truthy(visible(b))
  click(b)
  eq(ns.Window.isOpen(), true)
  click(b)
  eq(ns.Window.isOpen(), false)
  local changed = 0
  ns.Bus.on("settings.changed", function() changed = changed + 1 end)
  MOCK.WORLD.shift = true
  click(b, "RightButton")
  eq(db.settings.muted, true); eq(changed, 1, "settings.changed")
  eq(#printed(), 0, "nothing in chat")
  eq(ns.Window.isOpen(), false, "a right click does not open the window")
  b:GetScript("OnEnter")(b)
  local function tipText()
    local text = {}
    for _, line in ipairs(GameTooltip.lines) do text[#text + 1] = line.text end
    return table.concat(text, "\n")
  end
  eq(tipText(), ns.L("LAUNCHER_TOOLTIP", ns.L.LAUNCHER_UNMUTE, ns.L.LAUNCHER_NO_WHEEL), "one format string, the state in it")
  click(b, "RightButton")
  eq(db.settings.muted, false); eq(#printed(), 0)
  eq(tipText(), ns.L("LAUNCHER_TOOLTIP", ns.L.LAUNCHER_MUTE, ns.L.LAUNCHER_NO_WHEEL), "the open tooltip follows the new state")
  b:GetScript("OnLeave")(b)
  click(b, "RightButton")
  MOCK.WORLD.shift = false
  ns.Window.open()
  truthy(findText(ns.Sidebar.status, ns.L.STATUS_MUTED), "the sidebar shows it")
  eq(#printed(), 0)
end)

test("Store.setMuted saves, clears a held line and announces it; /mum mute uses it and says so", function()
  local ns, db = loaded()
  local topics = {}
  ns.Bus.on("settings.changed", function(what) topics[#topics + 1] = what end)
  local cleared = 0
  local clear = ns.Prime.clear
  ns.Prime.clear = function(...) cleared = cleared + 1 return clear(...) end
  ns.Store.setMuted(true)
  eq(db.settings.muted, true); eq(topics[1], "muted"); eq(cleared, 1)
  ns.Store.setMuted(false)
  eq(db.settings.muted, false); eq(topics[2], "muted")
  eq(#printed(), 0, "the Store says nothing in chat")
  SlashCmdList.MUMMER("mute")
  eq(db.settings.muted, true); eq(printed()[1], ns.L.SLASH_MUTED); eq(topics[3], "muted")
end)

test("the minimap button drags around the edge, saves its angle and can be hidden", function()
  local ns, db, charDb = loaded()
  local b = ns.Launcher.button
  local mx, my = Minimap:GetCenter()
  drag(b, mx, my + 500)   -- straight up
  eq(math.floor(db.settings.minimapAngle + 0.5), 90)
  local bx, by = b:GetCenter()
  truthy(math.abs(bx - mx) < 0.5 and by > my + 70, "the button sits on the edge above the middle")
  eq(ns.Window.isOpen(), false, "a drag is not a click")
  eq(b:GetScript("OnUpdate"), nil, "nothing runs each frame once the drag is over")
  bx, by = b:GetCenter()
  drag(b, bx, by + 3)   -- a short drag, straight up let go over the button itself
  eq(ns.Window.isOpen(), false, "a drag never toggles the window")
  click(b)
  eq(ns.Window.isOpen(), true, "the next click is one")
  ns.Launcher.setHidden(true)
  eq(db.settings.minimapHidden, true); eq(visible(b), false)
  local ns2 = loaded(db, charDb)
  eq(visible(ns2.Launcher.button), false, "stays hidden")
  ns2.Launcher.setHidden(false)
  local b2 = ns2.Launcher.button
  truthy(visible(b2))
  local x2, y2 = b2:GetCenter()
  truthy(math.abs(x2 - mx) < 0.5 and y2 > my, "and at its saved angle")
end)

test("the addon compartment entry toggles the window and mute where the client has one", function()
  local ns, db = loaded()
  local entry = AddonCompartmentFrame.registered[1]
  truthy(entry); eq(entry.text, ns.L.WINDOW_TITLE)
  entry.func(nil, { buttonName = "LeftButton" })
  eq(ns.Window.isOpen(), true)
  MOCK.WORLD.shift = true
  entry.func(nil, { buttonName = "RightButton" })
  MOCK.WORLD.shift = false
  eq(db.settings.muted, true); eq(#printed(), 0, "nothing in chat")
  entry.func("Mummer", "LeftButton")   -- the older form
  eq(ns.Window.isOpen(), false)
  MOCK.flavor = "era"
  local ns2 = loaded()
  eq(AddonCompartmentFrame, nil)
  truthy(ns2.Launcher.button)
  eq(#printed(), 0)
end)

test("a right click on the compartment entry opens a quick menu that outlives the compartment's own menu", function()
  local ns = loaded()
  local entry = AddonCompartmentFrame.registered[1]
  local row = CreateFrame("Button", nil, UIParent)   -- the compartment menu's row for our entry
  row:SetSize(150, 20); row:SetPoint("CENTER", UIParent, "CENTER", 0, 0); row:Show()
  entry.func(row, { buttonName = "RightButton" })
  truthy(ns.UI.Menu.isOpen())
  row:Hide()                                         -- the game closes its menu after the click
  advance(0.05)
  local catcher = ns.UI.Menu.catcher
  catcher:GetScript("OnUpdate")(catcher, 0.016)
  truthy(ns.UI.Menu.isOpen(), "the quick menu is still up")
  ns.UI.Menu.close()
end)

test("Schema keeps the minimap angle a number from 0 to 360 and hidden a boolean", function()
  local ns = fresh()
  local db = ns.Store.load({ settings = { minimapAngle = "x", minimapHidden = "yes" } }, {}, "Aria-Realm")
  eq(db.settings.minimapAngle, 225); eq(db.settings.minimapHidden, false)
  printed()
  db = ns.Store.load({ settings = { minimapAngle = 450 } }, {}, "Aria-Realm")
  eq(db.settings.minimapAngle, 90)
  db = ns.Store.load({ settings = { minimapAngle = -90 } }, {}, "Aria-Realm")
  eq(db.settings.minimapAngle, 270)
  for _, bad in ipairs({ math.huge, -math.huge }) do
    db = ns.Store.load({ settings = { minimapAngle = bad, primeExpiry = bad, window = { w = bad, h = bad, scale = bad, x = bad, y = 10 } },
                         voices = {} }, {}, "Aria-Realm")
    eq(db.settings.minimapAngle, 225, "a number that is not finite is not an angle")
    eq(db.settings.primeExpiry, 20); eq(db.settings.window.w, 820); eq(db.settings.window.h, 520)
    eq(db.settings.window.scale, 1); eq(db.settings.window.x, nil)
  end
  printed()
  ns.Store.setMinimap({ angle = math.huge })
  eq(ns.Store.settings().minimapAngle, 225, "nor is it saved")
end)

test("the window and the launcher work on all six clients", function()
  for _, flavor in ipairs({ "retail", "era", "tbc", "wrath", "mop", "forever" }) do
    MOCK.flavor = flavor
    local ns = loaded()
    scenes(ns, { "Greeting" })
    ns.Window.toggle()
    truthy(ns.Window.isOpen(), flavor)
    click(ns.Launcher.button)
    eq(ns.Window.isOpen(), false, flavor)
    eq(#printed(), 0, flavor)
  end
end)

test("in combat, Escape on a menu, picker or question opened before the fight leaves it to the game's Escape", function()
  local ns = loaded()
  local W, S = ns.Window, ns.Sidebar
  W.open()
  for _, case in ipairs({ "menu", "confirm", "picker" }) do
    if case == "menu" then click(S.voiceButton)
    elseif case == "confirm" then ns.UI.Confirm("Sure?", "Yes", function() error("not this") end)
    else
      ns.Pickers.emote(S.voiceButton, nil, function() error("not this") end)
      ns.Pickers.popup().filter.edit:ClearFocus()
    end
    truthy(ns.UI.popupOpen(), case)
    WORLD.combat = true
    MOCK.gameMenu = nil
    key("ESCAPE")
    eq(ns.UI.popupOpen(), false, case .. " closed")
    eq(ns.UI.Menu.isOpen(), false, case .. ": the menu's own close ran"); eq(ns.Pickers.isOpen(), false, case)
    eq(W.isOpen(), true, case .. ": the window stays open")
    eq(MOCK.gameMenu, nil, case .. ": the game found the popup to close, so its menu does not open")
    WORLD.combat = false
    tick(0.1)
  end
  eq(#printed(), 0)
end)

test("scene and voice names with a \"|\" show as typed in the sidebar, the voice menu and the scene picker", function()
  local ns = loaded()
  local Store = ns.Store
  local made = scenes(ns, { "Red|cffff0000Alert" })
  Store.renameVoice(Store.voice().key, "Bard|r")
  local other = Store.newVoice("Plain")
  ns.Window.open()
  local S = ns.Sidebar
  local row = rowFor(S.list, made[1].id)
  truthy(row, "the scene's row")
  eq(row.name:GetText(), "Red||cffff0000Alert", "the row shows the pipe, not a color")
  truthy(findText(S.voiceButton, "Bard|r"), "the voice name is drawn as typed")
  click(S.voiceButton)
  truthy(findText(ns.UI.Menu.popup(1).frame, "Bard|r"), "so is the voice menu")
  ns.UI.Menu.close()
  ns.Pickers.scene(S.voiceButton, function() end)
  truthy(findText(ns.UI.Menu.popup(1).frame, "Red|cffff0000Alert"), "and the scene picker")
  ns.UI.Menu.close()
  truthy(other)
end)
