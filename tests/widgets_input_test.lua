local function loaded()
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  return ns, ns.UI, ns.Theme
end

local function host(w, h)
  local f = CreateFrame("Frame", nil, UIParent)
  f:SetSize(w or 400, h or 300); f:SetPoint("CENTER")
  return f
end

local function place(widget, parent, x, y)
  widget.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", x or 10, y or -10)
  return widget
end

local function script(frame, name, ...)
  local fn = frame:GetScript(name)
  truthy(fn, "the frame has no " .. name .. " script")
  fn(frame, ...)
end

local function colorOf(t) return string.format("%g,%g,%g,%g", unpack(t.color or t.vertex)) end
local function token(Theme, key) return string.format("%g,%g,%g,%g", Theme.color(key)) end

local E_ACUTE = "\195\169"   -- two bytes

-- The rows of a list a player can see, top to bottom.
local function shownRows(list)
  local out = {}
  for _, row in ipairs(list.rows) do if visible(row) then out[#out + 1] = row end end
  table.sort(out, function(a, b) return a.index < b.index end)
  return out
end

----------------------------------------------------------------------------------------------------
-- Edit
----------------------------------------------------------------------------------------------------

test("an edit is a row high, never takes the focus by itself and works with no options", function()
  local _, UI = loaded()
  local parent = host()
  local edit = place(UI.Edit(parent), parent)
  eq(edit.edit:GetObjectType(), "EditBox"); eq(edit.edit:IsAutoFocus(), false)
  local _, _, w, h = rect(edit.frame)
  eq(w, 160); eq(h, 22)
  truthy(within(edit.edit, edit.frame))
  eq(edit:get(), ""); eq(focused(), nil)
  local wide = place(UI.Edit(parent, { width = 250, text = "Hello" }), parent, 10, -50)
  eq(select(3, rect(wide.frame)), 250); eq(wide:get(), "Hello"); eq(textOf(wide.frame), "Hello")
  eq(#printed(), 0)
end)

test("an edit cuts a pasted 300-byte string to at most 255 bytes on a character boundary", function()
  local _, UI = loaded()
  local parent = host()
  local seen = {}
  local edit = place(UI.Edit(parent, { maxBytes = 255, onChange = function(text, w) seen[#seen + 1] = text; eq(w.frame ~= nil, true) end }), parent)
  local pasted = string.rep(E_ACUTE, 150)
  eq(#pasted, 300)
  typeInto(edit.edit, pasted)
  local got = edit:get()
  truthy(#got <= 255, "at most 255 bytes")
  eq(got, string.rep(E_ACUTE, 127), "whole characters only"); eq(#got, 254)
  eq(edit.edit:GetText(), got, "the box shows what the widget reports")
  eq(#seen, 1, "one change reported"); eq(seen[1], got)
  typeInto(edit.edit, "x" .. string.rep(E_ACUTE, 150))
  eq(#edit:get(), 255); eq(edit:get(), "x" .. string.rep(E_ACUTE, 127))
  edit:set(string.rep("a", 400)); eq(#edit:get(), 255, "set is cut too")
end)

test("an edit reports typing through onChange and not a set from code", function()
  local _, UI = loaded()
  local parent = host()
  local seen = {}
  local edit = place(UI.Edit(parent, { text = "Start", onChange = function(text) seen[#seen + 1] = text end }), parent)
  eq(#seen, 0)
  edit:set("From code"); eq(edit:get(), "From code"); eq(#seen, 0)
  edit:set(nil); eq(edit:get(), ""); eq(#seen, 0)
  typeInto(edit.edit, "Typed"); eq(#seen, 1); eq(seen[1], "Typed"); eq(edit:get(), "Typed")
end)

test("Escape restores an edit's text from before the focus, calls onEscape and clears the focus", function()
  local _, UI = loaded()
  local parent = host()
  local seen, escapes = {}, 0
  local edit = place(UI.Edit(parent, { text = "Hello", onChange = function(text) seen[#seen + 1] = text end,
                                         onEscape = function(w) escapes = escapes + 1 end }), parent)
  edit:focus(); eq(focused(), edit.edit)
  typeInto(edit.edit, "Changed"); eq(edit:get(), "Changed")
  press("ESCAPE")
  eq(edit:get(), "Hello"); eq(edit.edit:GetText(), "Hello"); eq(escapes, 1); eq(focused(), nil)
  eq(seen[#seen], "Hello", "the caller hears of the text going back")
  typeInto(edit.edit, "Kept"); press("ENTER")
  edit:focus(); press("ESCAPE")
  eq(edit:get(), "Kept", "nothing typed, nothing to restore"); eq(escapes, 2)
end)

test("Enter calls onEnter with the text and clears the focus", function()
  local _, UI = loaded()
  local parent = host()
  local entered, got
  local edit = place(UI.Edit(parent, { onEnter = function(text, w) entered = (entered or 0) + 1; got = text end }), parent)
  typeInto(edit.edit, "A name"); eq(focused(), edit.edit)
  press("ENTER")
  eq(entered, 1); eq(got, "A name"); eq(focused(), nil); eq(edit:get(), "A name")
  local bad = place(UI.Edit(parent, { onEnter = function() error("boom") end }), parent, 10, -50)
  typeInto(bad.edit, "x"); eq(pcall(press, "ENTER"), true)
  eq(focused(), nil, "the focus is let go even when onEnter throws")
  eq(#printed(), 1)
end)

test("a numeric edit accepts digits only", function()
  local _, UI = loaded()
  local parent = host()
  local seen = {}
  local edit = place(UI.Edit(parent, { numeric = true, onChange = function(text) seen[#seen + 1] = text end }), parent)
  typeInto(edit.edit, "12ab3"); eq(edit:get(), "123"); eq(seen[#seen], "123")
  typeInto(edit.edit, "abc"); eq(edit:get(), "")
  edit:set("4x5"); eq(edit:get(), "45")
  -- A client whose SetNumeric lets a letter through is still held to digits by the widget.
  edit.edit:SetNumeric(false)
  typeInto(edit.edit, "7 or 8"); eq(edit:get(), "78"); eq(edit.edit:GetText(), "78")
end)

test("an edit's focus is cleared when its parent hides, or it does", function()
  local _, UI = loaded()
  local parent = host()
  local edit = place(UI.Edit(parent, { text = "Hello" }), parent)
  edit:focus(); eq(focused(), edit.edit)
  parent:Hide(); eq(focused(), nil); eq(edit.edit:HasFocus(), false)
  parent:Show(); eq(focused(), nil, "and does not come back by itself")
  edit:focus(); edit.frame:Hide(); eq(focused(), nil)
  truthy(edit.edit:GetScript("OnHide"), "the widget lets go itself, not trusting the client to")
end)

test("an edit shows its placeholder only while empty and unfocused", function()
  local _, UI, Theme = loaded()
  local parent = host()
  local edit = place(UI.Edit(parent, { placeholder = "Scene name" }), parent)
  eq(textOf(edit.frame), "Scene name"); truthy(within(edit.placeholder, edit.frame))
  eq(string.format("%g,%g,%g,%g", edit.placeholder:GetTextColor()), token(Theme, "muted"))
  edit:focus(); eq(textOf(edit.frame), "")
  typeInto(edit.edit, "Greeting"); press("ENTER"); eq(textOf(edit.frame), "Greeting")
  edit:set(""); eq(textOf(edit.frame), "Scene name")
  eq(edit:get(), "", "the placeholder is never the value")
end)

test("an edit shows its focus on its edge and follows the theme", function()
  local _, UI, Theme = loaded()
  local parent = host()
  local edit = place(UI.Edit(parent, { text = "Hello" }), parent)
  eq(colorOf(edit.border.top), token(Theme, "line")); eq(colorOf(edit.border.bg), token(Theme, "page"))
  edit:focus(); eq(colorOf(edit.border.top), token(Theme, "accent"))
  Theme.use("modern")
  eq(colorOf(edit.border.top), token(Theme, "accent")); eq((edit.edit:GetFont()), "Fonts\\ARIALN.TTF")
  eq(string.format("%g,%g,%g,%g", edit.edit:GetTextColor()), token(Theme, "ink"))
  edit.edit:ClearFocus(); eq(colorOf(edit.border.top), token(Theme, "line"))
  eq(edit:get(), "Hello")
end)

test("a click on an edit's padding gives it the focus, and a disabled edit takes none", function()
  local _, UI = loaded()
  local parent = host()
  local edit = place(UI.Edit(parent, { text = "Hello" }), parent)
  click(edit.frame); eq(focused(), edit.edit)
  edit:setEnabled(false); eq(focused(), nil); eq(edit.frame:GetAlpha(), 0.4)
  eq(pcall(typeInto, edit.edit, "x"), false)
  edit:setEnabled(true); eq(edit.frame:GetAlpha(), 1); typeInto(edit.edit, "y"); eq(edit:get(), "y")
end)

----------------------------------------------------------------------------------------------------
-- TextArea
----------------------------------------------------------------------------------------------------

test("a text area inserts at the cursor and reports it", function()
  local _, UI = loaded()
  local parent = host()
  local seen = {}
  local area = place(UI.TextArea(parent, { text = "Hello world", onChange = function(text) seen[#seen + 1] = text end }), parent)
  eq(area.edit:IsMultiLine(), true); eq(area.edit:IsAutoFocus(), false)
  eq(area:get(), "Hello world"); eq(#seen, 0)
  area.edit:SetCursorPosition(5)
  area:insert(",")
  eq(area:get(), "Hello, world"); eq(#seen, 1); eq(seen[1], "Hello, world")
  eq(area.edit:GetCursorPosition(), 6, "the cursor sits after what was inserted")
  area:insert("{name}"); eq(area:get(), "Hello,{name} world")
  area:set("Fresh"); eq(area:get(), "Fresh"); eq(#seen, 2, "set is silent")
  typeInto(area.edit, "Typed\nlines"); eq(area:get(), "Typed\nlines"); eq(seen[#seen], "Typed\nlines")
end)

test("a text area counts its bytes against the limit and cuts on a character boundary", function()
  local _, UI, Theme = loaded()
  local parent = host()
  local area = place(UI.TextArea(parent, { maxBytes = 255, text = string.rep("a", 123) }), parent)
  eq(area:counter(), "123 / 255")
  truthy(findText(area.frame, "123 / 255"), "the counter is on show")
  eq(string.format("%g,%g,%g,%g", area.counterText:GetTextColor()), token(Theme, "muted"))
  typeInto(area.edit, string.rep(E_ACUTE, 150))
  eq(area:get(), string.rep(E_ACUTE, 127)); eq(area:counter(), "254 / 255")
  area:insert(E_ACUTE); eq(#area:get(), 254, "no room for two more bytes")
  area:insert("x"); eq(area:counter(), "255 / 255")
  eq(string.format("%g,%g,%g,%g", area.counterText:GetTextColor()), token(Theme, "danger"), "full")
  area:set(""); eq(area:counter(), "0 / 255")
  local free = place(UI.TextArea(parent, { text = "abc" }), parent, 10, -150)
  eq(free:counter(), "3"); eq(findText(free.frame, "3"), nil, "no limit, no counter on show")
end)

test("a text area lays its text and counter out inside itself, as tall as its lines", function()
  local _, UI = loaded()
  local parent = host()
  local four = place(UI.TextArea(parent, { maxBytes = 255, text = "Hello" }), parent)
  local two = place(UI.TextArea(parent, { lines = 2 }), parent, 10, -150)
  truthy(within(four.scroll, four.frame)); truthy(within(four.edit, four.scroll)); truthy(within(four.counterText, four.frame))
  eq(overlap(four.counterText, four.scroll), false)
  local _, _, _, viewH = rect(four.scroll)
  truthy(viewH >= 4 * 12, "room for four lines"); truthy(select(4, rect(two.scroll)) >= 2 * 12)
  truthy(select(4, rect(two.frame)) < select(4, rect(four.frame)))
  eq(select(3, rect(four.edit)), select(3, rect(four.scroll)), "the text is as wide as its view")
  four.frame:SetWidth(200); eq(select(3, rect(four.edit)), select(3, rect(four.scroll)), "and follows a resize")
  click(four.scroll); eq(focused(), four.edit, "a click on the empty part focuses the text")
  four.frame:Hide(); eq(focused(), nil)
end)

test("a text area scrolls with the mouse wheel and never past its ends", function()
  local _, UI = loaded()
  local parent = host()
  local area = place(UI.TextArea(parent, { lines = 3 }), parent)
  eq(pcall(wheel, area.scroll, -1), true); eq(area.scroll:GetVerticalScroll(), 0, "nothing to scroll")
  local lines = {}
  for i = 1, 30 do lines[i] = "line " .. i end
  area:set(table.concat(lines, "\n"))
  local range = area.scroll:GetVerticalScrollRange()
  truthy(range > 0)
  wheel(area.scroll, -1); local once = area.scroll:GetVerticalScroll(); truthy(once > 0)
  for _ = 1, 100 do wheel(area.scroll, -1) end
  eq(area.scroll:GetVerticalScroll(), range)
  for _ = 1, 100 do wheel(area.scroll, 1) end
  eq(area.scroll:GetVerticalScroll(), 0)
  for _ = 1, 100 do wheel(area.scroll, -1) end
  area:set("short"); eq(area.scroll:GetVerticalScroll(), 0, "a shorter text comes back into view")
  -- The view follows the cursor (the game says where it is).
  area:set(table.concat(lines, "\n"))
  script(area.edit, "OnCursorChanged", 0, -200, 2, 14)
  local view = select(4, rect(area.scroll))
  eq(area.scroll:GetVerticalScroll(), 214 - view)
  script(area.edit, "OnCursorChanged", 0, -28, 2, 14); eq(area.scroll:GetVerticalScroll(), 28)
end)

test("Edit and TextArea forward hover on their inner EditBox and ScrollFrame to tooltips attached on frame", function()
  local _, UI = loaded()
  local parent = host()
  local edit = place(UI.Edit(parent, { text = "hi" }), parent)
  UI.Tooltip.attach(edit.frame, "Edit tip")
  script(edit.edit, "OnEnter")
  truthy(GameTooltip:IsShown() and GameTooltip:IsOwned(edit.frame))
  script(edit.edit, "OnLeave")
  eq(GameTooltip:IsShown(), false)

  local area = place(UI.TextArea(parent, { lines = 2 }), parent, 10, -80)
  UI.Tooltip.attach(area.frame, "Area tip")
  script(area.scroll, "OnEnter")
  truthy(GameTooltip:IsShown() and GameTooltip:IsOwned(area.frame))
  script(area.scroll, "OnLeave")
  eq(GameTooltip:IsShown(), false)
  script(area.edit, "OnEnter")
  truthy(GameTooltip:IsShown() and GameTooltip:IsOwned(area.frame))
  script(area.edit, "OnLeave")
  eq(GameTooltip:IsShown(), false)

  local optEdit = place(UI.Edit(parent, { tooltip = "Opt edit tip" }), parent, 10, -160)
  script(optEdit.edit, "OnEnter")
  truthy(GameTooltip:IsShown() and GameTooltip:IsOwned(optEdit.frame))
  script(optEdit.edit, "OnLeave")

  local optArea = place(UI.TextArea(parent, { lines = 2, tooltip = "Opt area tip" }), parent, 10, -200)
  script(optArea.edit, "OnEnter")
  truthy(GameTooltip:IsShown() and GameTooltip:IsOwned(optArea.frame))
  script(optArea.edit, "OnLeave")

  local optSlider = place(UI.Slider(parent, { min = 0, max = 10, tooltip = "Opt slider tip" }), parent, 10, -280)
  script(optSlider.frame, "OnEnter")
  truthy(GameTooltip:IsShown() and GameTooltip:IsOwned(optSlider.frame))
  script(optSlider.frame, "OnLeave")
  script(optSlider.valueBox, "OnEnter")
  truthy(GameTooltip:IsShown() and GameTooltip:IsOwned(optSlider.frame))
  script(optSlider.valueBox, "OnLeave")
end)

----------------------------------------------------------------------------------------------------
-- Slider
----------------------------------------------------------------------------------------------------

test("a slider dragged to the far right gives max, to the far left min, and snaps in between", function()
  local _, UI = loaded()
  local parent = host()
  local seen = {}
  local slider = place(UI.Slider(parent, { min = 0, max = 10, step = 2, value = 4, onChange = function(v, w) seen[#seen + 1] = v end }), parent)
  eq(slider:get(), 4); eq(#seen, 0)
  drag(slider.thumb, 5000, 0)
  eq(slider:get(), 10); eq(seen[#seen], 10)
  drag(slider.thumb, -5000, 0)
  eq(slider:get(), 0); eq(seen[#seen], 0)
  local l, _, w = rect(slider.track)
  local _, _, thumbW = rect(slider.thumb)
  drag(slider.thumb, l + thumbW / 2 + 0.52 * (w - thumbW), 0)
  eq(slider:get(), 6, "5.2 snaps to the nearest step")
  local before = #seen
  drag(slider.thumb, l + thumbW / 2 + 0.6 * (w - thumbW), 0)
  eq(#seen, before, "taken by the thumb and let go on the same step: no change, no call")
  slider:set(0)
  drag(slider.track, l + w, 0)
  eq(seen[#seen - 1], 6, "a press on the track brings the thumb there at once"); eq(slider:get(), 10)
  eq(slider.frame:GetScript("OnUpdate"), nil, "nothing runs each frame once the button is up")
end)

test("a slider lets go if the button came up somewhere it did not hear of", function()
  local _, UI = loaded()
  local parent = host()
  local slider = place(UI.Slider(parent, { min = 0, max = 10, step = 1, value = 5 }), parent)
  MOCK.mouseDown = true
  script(slider.frame, "OnMouseDown", "LeftButton")
  MOCK.mouseDown = false; MOCK.cursorX = 5000
  local held = slider:get()
  tick(0.1)
  eq(slider:get(), held, "the mouse moving with the button up drags nothing")
  eq(slider.frame:GetScript("OnUpdate"), nil)
  MOCK.mouseDown = true; script(slider.frame, "OnMouseDown", "LeftButton"); slider.frame:Hide()
  eq(slider.frame:GetScript("OnUpdate"), nil, "hiding ends a drag")
end)

test("the mouse wheel moves a slider by one step and values clamp", function()
  local _, UI = loaded()
  local parent = host()
  local seen = {}
  local slider = place(UI.Slider(parent, { min = 1, max = 5, step = 1, value = 4, onChange = function(v) seen[#seen + 1] = v end }), parent)
  wheel(slider.frame, 1); eq(slider:get(), 5); eq(seen[#seen], 5)
  wheel(slider.frame, 1); eq(slider:get(), 5, "not past max"); eq(#seen, 1)
  wheel(slider.frame, -1); eq(slider:get(), 4); wheel(slider.frame, -1); wheel(slider.frame, -1); wheel(slider.frame, -1)
  eq(slider:get(), 1); wheel(slider.frame, -1); eq(slider:get(), 1, "not below min")
  local calls = #seen
  slider:set(99); eq(slider:get(), 5); slider:set(-99); eq(slider:get(), 1)
  slider:set(3.4); eq(slider:get(), 3); slider:set(3.6); eq(slider:get(), 4)
  eq(#seen, calls, "set is silent")
  local fine = place(UI.Slider(parent, { min = 0.6, max = 1.5, step = 0.1, value = 1, format = "%.1f" }), parent, 10, -50)
  wheel(fine.frame, 1); eq(string.format("%.6f", fine:get()), "1.100000")
  for _ = 1, 3 do wheel(fine.frame, 1) end
  eq(fine:get(), 1.4, "steps do not gather rounding dust"); eq(textOf(fine.frame), "1.4")
  local odd = place(UI.Slider(parent, { min = 5, max = 1, value = 99 }), parent, 10, -90)
  eq(odd:get(), 5, "a range given backwards is put right")
end)

test("a slider shows its value in its format, with the thumb on the track where the value is", function()
  local _, UI, Theme = loaded()
  local parent = host()
  local slider = place(UI.Slider(parent, { min = 0, max = 100, step = 10, value = 50, format = "%d%%" }), parent)
  eq(textOf(slider.frame), "50%")
  local _, _, w, h = rect(slider.frame)
  eq(w, 180); eq(h, 22)
  truthy(within(slider.track, slider.frame)); truthy(within(slider.valueText, slider.frame))
  eq(overlap(slider.track, slider.valueText), false)
  local tl, _, tw = rect(slider.track)
  local function thumbMiddle() local l, _, w2 = rect(slider.thumb); return l + w2 / 2 end
  local _, _, thumbW = rect(slider.thumb)
  eq(thumbMiddle(), tl + thumbW / 2 + 0.5 * (tw - thumbW))
  slider:set(0); advance(0.3); eq(select(1, rect(slider.thumb)), tl, "at the track's left end"); eq(textOf(slider.frame), "0%")
  slider:set(100); advance(0.3); eq(select(1, rect(slider.thumb)) + thumbW, tl + tw, "at its right end")
  local wide = place(UI.Slider(parent, { min = 0, max = 10, value = 10, width = 300 }), parent, 10, -50)
  eq(select(3, rect(wide.frame)), 300)
  local wl, _, ww = rect(wide.track)
  eq(select(1, rect(wide.thumb)) + thumbW, wl + ww, "the thumb is placed for the width it has")
  Theme.use("modern")
  eq(string.format("%g,%g,%g,%g", slider.valueText:GetTextColor()), token(Theme, "ink"))
  eq(slider.thumbTexture:GetTexture(), "Interface\\AddOns\\Mummer\\Media\\disc")
  eq(colorOf(slider.thumbRing), token(Theme, "accent"))
  slider:setEnabled(false); eq(slider.frame:GetAlpha(), 0.4)
  script(slider.frame, "OnMouseWheel", 1); script(slider.frame, "OnMouseDown", "LeftButton")
  eq(slider:get(), 100); eq(slider.frame:GetScript("OnUpdate"), nil, "a disabled slider does not move")
end)

test("a slider set again to the value it is easing to keeps the run already in flight", function()
  local _, UI = loaded()
  local parent = host()
  local slider = place(UI.Slider(parent, { min = 0, max = 100, step = 1, value = 0 }), parent)
  slider:set(100)
  advance(0.1)   -- halfway through the 0.2s ease
  slider:set(100)
  advance(0.11)
  eq(slider.shownValue, 100, "settled 0.21s after the first set, not 0.2s after the second")
  eq(slider:get(), 100)
end)

test("the slider value box takes a typed number with its format's dressing, and nothing else", function()
  local _, UI = loaded()
  local parent = host()
  local seen = {}
  local slider = place(UI.Slider(parent, { min = 0, max = 3600, step = 1, value = 40, format = "%d s",
    onChange = function(value) seen[#seen + 1] = value end }), parent)
  typeInto(slider.valueBox, "12.34.56"); press("ENTER")
  eq(slider:get(), 40, "a second point is not a number the box takes")
  eq(#seen, 0); eq(slider.valueBox:GetText(), "40 s", "the value's own writing is back")
  typeInto(slider.valueBox, "90 s"); press("ENTER")
  eq(slider:get(), 90); eq(seen[1], 90)
  local scaled = place(UI.Slider(parent, { min = 0.6, max = 1.5, step = 0.05, value = 1, format = "%.2f" }), parent, 10, -50)
  typeInto(scaled.valueBox, ".8"); press("ENTER")
  eq(scaled:get(), 0.8, "a leading point reads as the fraction it is")
end)

----------------------------------------------------------------------------------------------------
-- Menu
----------------------------------------------------------------------------------------------------

local function anchorAt(point, x, y)
  local f = CreateFrame("Frame", nil, UIParent)
  f:SetSize(80, 22); f:SetPoint(point, UIParent, point, x or 0, y or 0)
  return f
end

local function menuItems(log)
  return {
    { text = "Rename", onClick = function() log[#log + 1] = "rename" end },
    { text = "Duplicate", onClick = function() log[#log + 1] = "duplicate" end },
    { divider = true },
    { text = "Section", header = true },
    { text = "Locked", disabled = true, onClick = function() log[#log + 1] = "locked" end },
    { text = "Delete", onClick = function() log[#log + 1] = "delete" end },
  }
end

test("clicking a menu item calls it once and closes the menu", function()
  local _, UI = loaded()
  local log = {}
  local anchor = anchorAt("CENTER")
  eq(UI.Menu.isOpen(), false)
  UI.Menu.open(anchor, menuItems(log))
  eq(UI.Menu.isOpen(), true)
  local popup = UI.Menu.popup()
  truthy(visible(popup.frame)); eq(popup.frame:GetFrameStrata(), "FULLSCREEN_DIALOG")
  eq(textOf(popup.frame), "Rename Duplicate Section Locked Delete")
  click(findText(popup.frame, "Duplicate"))
  eq(table.concat(log, " "), "duplicate"); eq(UI.Menu.isOpen(), false); eq(visible(popup.frame), false)
  eq(visible(UI.Menu.catcher), false)
  eq(#printed(), 0)
end)

test("a menu opens under its anchor, left edges in line", function()
  local _, UI = loaded()
  local anchor = anchorAt("CENTER")
  UI.Menu.open(anchor, menuItems({}))
  local popup = UI.Menu.popup()
  local al, ab = rect(anchor)
  local pl, pb, pw, ph = rect(popup.frame)
  eq(pl, al); eq(pb + ph, ab, "its top at the anchor's bottom")
  for _, row in ipairs(shownRows(popup.list)) do truthy(within(row, popup.frame)) end
  local rows = shownRows(popup.list)
  eq(#rows, 6)
  for i = 1, #rows - 1 do eq(overlap(rows[i], rows[i + 1]), false) end
  truthy(select(4, rect(rows[3])) < select(4, rect(rows[1])), "a divider is thinner than an item")
  local wider = anchorAt("CENTER", 0, -100)
  UI.Menu.open(wider, { { text = "A" } }, { width = 260 })
  eq(select(3, rect(UI.Menu.popup().frame)), 260, "a width asked for is the least it takes")
end)

test("a click outside a menu closes it without calling anything", function()
  local _, UI = loaded()
  local log = {}
  UI.Menu.open(anchorAt("CENTER"), menuItems(log))
  truthy(visible(UI.Menu.catcher)); eq(string.format("%g,%g,%g,%g", rect(UI.Menu.catcher)), "0,0,1024,768")
  eq(UI.Menu.catcher:GetFrameStrata(), "FULLSCREEN_DIALOG")
  truthy(UI.Menu.catcher:GetFrameLevel() < UI.Menu.popup().frame:GetFrameLevel(), "the catcher lies under the menu")
  click(UI.Menu.catcher)
  eq(UI.Menu.isOpen(), false); eq(#log, 0); eq(visible(UI.Menu.popup().frame), false)
end)

test("a disabled item, a header and a divider do nothing and leave the menu open", function()
  local _, UI, Theme = loaded()
  local log = {}
  UI.Menu.open(anchorAt("CENTER"), menuItems(log))
  local popup = UI.Menu.popup()
  local locked = findText(popup.frame, "Locked")
  click(locked); eq(#log, 0); eq(UI.Menu.isOpen(), true)
  eq(string.format("%g,%g,%g,%g", locked:GetTextColor()), token(Theme, "muted"))
  click(findText(popup.frame, "Section")); eq(#log, 0); eq(UI.Menu.isOpen(), true)
  click(shownRows(popup.list)[3]); eq(#log, 0); eq(UI.Menu.isOpen(), true)
  script(shownRows(popup.list)[5], "OnEnter"); eq(shownRows(popup.list)[5].hl:IsShown(), false, "no highlight on a disabled item")
  script(shownRows(popup.list)[1], "OnEnter"); eq(shownRows(popup.list)[1].hl:IsShown(), true)
  script(shownRows(popup.list)[1], "OnLeave"); eq(shownRows(popup.list)[1].hl:IsShown(), false)
  click(findText(popup.frame, "Delete")); eq(table.concat(log, " "), "delete")
end)

test("a menu anchored at any corner of the screen stays fully on screen", function()
  local _, UI = loaded()
  for _, point in ipairs({ "BOTTOMRIGHT", "BOTTOMLEFT", "TOPRIGHT", "TOPLEFT" }) do
    local anchor = anchorAt(point)
    UI.Menu.open(anchor, menuItems({}))
    local popup = UI.Menu.popup()
    truthy(within(popup.frame, UIParent), point)
    eq(overlap(popup.frame, anchor), false, point .. ": the menu does not cover its anchor")
    for _, row in ipairs(shownRows(popup.list)) do truthy(within(row, UIParent), point) end
  end
  local anchor = anchorAt("BOTTOMRIGHT")
  UI.Menu.open(anchor, menuItems({}))
  local pl, pb, pw = rect(UI.Menu.popup().frame)
  local al, ab, aw, ah = rect(anchor)
  eq(pb, ab + ah, "flipped above the anchor"); eq(pl + pw, al + aw, "and to its left, right edges in line")
  -- An anchor partly off the screen, or with no place at all, still gets a menu on screen.
  local off = CreateFrame("Frame", nil, UIParent); off:SetSize(80, 22); off:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", -10, 10)
  UI.Menu.open(off, menuItems({})); truthy(within(UI.Menu.popup().frame, UIParent))
  local nowhere = CreateFrame("Frame", nil, UIParent)
  UI.Menu.open(nowhere, menuItems({})); truthy(within(UI.Menu.popup().frame, UIParent))
  UI.Menu.open(nil, menuItems({})); truthy(within(UI.Menu.popup().frame, UIParent))
end)

test("a menu takes its anchor's scale and still stays on screen", function()
  local _, UI = loaded()
  local window = CreateFrame("Frame", nil, UIParent); window:SetSize(300, 200); window:SetScale(1.5)
  window:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", 0, 0)
  local anchor = CreateFrame("Frame", nil, window); anchor:SetSize(80, 22); anchor:SetPoint("BOTTOMRIGHT")
  UI.Menu.open(anchor, menuItems({}))
  local popup = UI.Menu.popup()
  eq(popup.frame:GetEffectiveScale(), 1.5)
  truthy(within(popup.frame, UIParent)); eq(overlap(popup.frame, anchor), false)
  local pl, pb, pw = rect(popup.frame)
  local al, ab, aw, ah = rect(anchor)
  eq(pb, ab + ah); eq(pl + pw, al + aw)
  UI.Menu.open(anchorAt("CENTER"), menuItems({})); eq(popup.frame:GetEffectiveScale(), 1)
end)

test("a submenu opens to the side on a click or a hover, and its item closes everything", function()
  local _, UI = loaded()
  local log = {}
  local items = {
    { text = "Plain", onClick = function() log[#log + 1] = "plain" end },
    { text = "Move to", submenu = {
      { text = "Voice one", onClick = function() log[#log + 1] = "one" end },
      { text = "Voice two", onClick = function() log[#log + 1] = "two" end },
    } },
  }
  UI.Menu.open(anchorAt("CENTER"), items)
  local popup = UI.Menu.popup(1)
  eq(UI.Menu.popup(2) and visible(UI.Menu.popup(2).frame) or false, false)
  click(findText(popup.frame, "Move to"))
  local sub = UI.Menu.popup(2)
  truthy(sub and visible(sub.frame), "the submenu is open"); eq(UI.Menu.isOpen(), true)
  eq(textOf(sub.frame), "Voice one Voice two")
  eq(overlap(sub.frame, popup.frame), false); truthy(within(sub.frame, UIParent))
  eq(select(1, rect(sub.frame)), select(1, rect(popup.frame)) + select(3, rect(popup.frame)), "to the right")
  truthy(sub.frame:GetFrameLevel() > popup.frame:GetFrameLevel())
  script(shownRows(popup.list)[1], "OnEnter"); eq(visible(sub.frame), false, "moving to another item closes it")
  script(shownRows(popup.list)[2], "OnEnter"); eq(visible(sub.frame), true, "and hovering opens it")
  click(findText(sub.frame, "Voice two"))
  eq(table.concat(log, " "), "two"); eq(UI.Menu.isOpen(), false)
  eq(visible(sub.frame), false); eq(visible(popup.frame), false)
  -- At the right edge of the screen the submenu opens to the left.
  UI.Menu.open(anchorAt("RIGHT"), items)
  click(findText(popup.frame, "Move to"))
  truthy(within(sub.frame, UIParent)); eq(overlap(sub.frame, popup.frame), false)
  eq(select(1, rect(sub.frame)) + select(3, rect(sub.frame)), select(1, rect(popup.frame)), "to the left")
  click(UI.Menu.catcher); eq(visible(sub.frame), false)
end)

test("opening a second menu closes the first", function()
  local _, UI = loaded()
  local log = {}
  UI.Menu.open(anchorAt("CENTER"), { { text = "First", submenu = { { text = "Inner" } } } })
  click(findText(UI.Menu.popup().frame, "First"))
  UI.Menu.open(anchorAt("TOPLEFT"), { { text = "Second", onClick = function() log[#log + 1] = "second" end } })
  eq(UI.Menu.isOpen(), true)
  eq(textOf(UI.Menu.popup(1).frame), "Second"); eq(findText(UIParent, "First"), nil); eq(findText(UIParent, "Inner"), nil)
  eq(visible(UI.Menu.popup(2).frame), false, "the first menu's submenu went with it")
  local shown = 0
  for _, f in ipairs(descendants(UIParent, function(o) return o.strata == "FULLSCREEN_DIALOG" and o ~= UI.Menu.catcher and visible(o) end)) do shown = shown + 1 end
  eq(shown, 1, "one shared popup")
  click(findText(UI.Menu.popup().frame, "Second")); eq(table.concat(log, " "), "second")
  eq(UI.Menu.open(anchorAt("CENTER"), {}), false, "nothing to show, nothing opens"); eq(UI.Menu.isOpen(), false)
end)

test("Escape closes a menu and goes no further, and a menu closes when its anchor hides", function()
  local _, UI = loaded()
  local log = {}
  local anchor = anchorAt("CENTER")
  UI.Menu.open(anchor, menuItems(log))
  truthy(key("W") ~= UI.Menu.catcher, "other keys pass to the game"); eq(UI.Menu.isOpen(), true)
  eq(key("ESCAPE"), UI.Menu.catcher, "the menu keeps the Escape")
  eq(UI.Menu.isOpen(), false); eq(#log, 0)
  truthy(key("ESCAPE") ~= UI.Menu.catcher, "a closed menu takes no keys")
  UI.Menu.open(anchor, menuItems(log)); eq(key("ESCAPE"), UI.Menu.catcher, "and again")
  UI.Menu.open(anchor, menuItems(log))
  tick(0.1); eq(UI.Menu.isOpen(), true)
  anchor:Hide(); tick(0.1)
  eq(UI.Menu.isOpen(), false)
  local window = host()
  local inner = CreateFrame("Frame", nil, window); inner:SetSize(20, 20); inner:SetPoint("CENTER")
  UI.Menu.open(inner, menuItems(log)); window:Hide(); tick(0.1)
  eq(UI.Menu.isOpen(), false, "a hidden parent hides the anchor too")
  eq(#printed(), 0)
end)

test("in combat a menu still closes on Escape and never touches key propagation", function()
  local _, UI = loaded()
  local anchor = anchorAt("CENTER")
  UI.Menu.open(anchor, menuItems({})); UI.Menu.close()
  MOCK.WORLD.combat = true
  MOCK.propagateInCombat = nil
  UI.Menu.open(anchor, menuItems({}))
  key("W"); key("ESCAPE")
  eq(UI.Menu.isOpen(), false); eq(MOCK.propagateInCombat, nil)
  UI.Menu.open(anchor, menuItems({})); key("ESCAPE"); eq(UI.Menu.isOpen(), false)
  eq(MOCK.propagateInCombat, nil); eq(#printed(), 0)
  -- A menu first opened in combat cannot say which keys to pass, so it takes none: the player keeps
  -- every key, and the menu still closes on a click.
  MOCK.WORLD.combat = true
  local _, UI2 = loaded()
  MOCK.WORLD.combat = true
  local anchor2 = anchorAt("CENTER")
  UI2.Menu.open(anchor2, menuItems({}))
  eq(key("W"), nil, "movement keys are not swallowed"); eq(MOCK.propagateInCombat, nil)
  click(UI2.Menu.catcher); eq(UI2.Menu.isOpen(), false)
end)

test("a menu works on a client with no keyboard calls on frames", function()
  MOCK.noKeyboardApi = true
  local _, UI = loaded()
  local log = {}
  UI.Menu.open(anchorAt("CENTER"), menuItems(log))
  click(findText(UI.Menu.popup().frame, "Rename")); eq(table.concat(log, " "), "rename")
  UI.Confirm("Sure?", "Yes", function() end)
  eq(#printed(), 0)
end)

test("a menu of more than 16 items shows 16 and scrolls", function()
  local _, UI = loaded()
  local log, items = {}, {}
  for i = 1, 40 do items[i] = { text = "Item " .. i, onClick = function() log[#log + 1] = i end } end
  UI.Menu.open(anchorAt("CENTER"), items)
  local popup = UI.Menu.popup()
  local rows = shownRows(popup.list)
  eq(#rows, 16); eq(rows[1].index, 1); eq(rows[16].index, 16)
  truthy(within(popup.frame, UIParent))
  truthy(select(4, rect(popup.frame)) <= 16 * 22 + 12)
  truthy(#popup.list.rows <= 18, "rows are reused, not made per item")
  wheel(rows[1], -1)
  rows = shownRows(popup.list)
  eq(rows[1].index, 4); eq(#rows, 16); truthy(findText(popup.frame, "Item 19")); eq(findText(popup.frame, "Item 1 "), nil)
  for _ = 1, 30 do wheel(rows[1], -1) end
  rows = shownRows(popup.list)
  eq(rows[#rows].index, 40)
  click(findText(popup.frame, "Item 40")); eq(log[1], 40)
  UI.Menu.open(anchorAt("CENTER"), items)
  eq(shownRows(popup.list)[1].index, 1, "a menu opens at its top again")
end)

test("a checked item shows a mark and the others leave room for it", function()
  local _, UI = loaded()
  UI.Menu.open(anchorAt("CENTER"), { { text = "Say", checked = true }, { text = "Yell", checked = false }, { text = "Emote" } })
  local rows = shownRows(UI.Menu.popup().list)
  eq(rows[1].mark:IsShown(), true); eq(rows[2].mark:IsShown(), false); eq(rows[3].mark:IsShown(), false)
  eq(select(1, rect(rows[1].text)), select(1, rect(rows[2].text)), "the texts line up")
  eq(overlap(rows[1].mark, rows[1].text), false)
  truthy(within(rows[1].text, rows[1]))
end)

test("reopening a menu builds nothing new", function()
  local _, UI, Theme = loaded()
  local anchor = anchorAt("CENTER")
  local items = { { text = "A" }, { text = "More", submenu = { { text = "B" } } } }
  local function cycle()
    UI.Menu.open(anchor, items)
    click(findText(UI.Menu.popup().frame, "More"))
    UI.Menu.close()
  end
  cycle()
  local restylers, frames = UI.restyleCount(), #MOCK.frames
  for _ = 1, 5 do cycle() end
  eq(UI.restyleCount(), restylers); eq(#MOCK.frames, frames)
  UI.Menu.open(anchor, items)
  Theme.use("modern")
  eq(colorOf(UI.Menu.popup().panel.border.bg), token(Theme, "bg"))
  eq(string.format("%g,%g,%g,%g", findText(UI.Menu.popup().frame, "A"):GetTextColor()), token(Theme, "ink"), "an open menu follows the theme")
  eq((findText(UI.Menu.popup().frame, "A"):GetFont()), "Fonts\\ARIALN.TTF")
end)

test("a menu item that throws prints one Guard line and the menu is closed", function()
  local _, UI = loaded()
  UI.Menu.open(anchorAt("CENTER"), { { text = "Bad", onClick = function() error("boom") end } })
  eq(pcall(click, findText(UI.Menu.popup().frame, "Bad")), true)
  local lines = printed()
  eq(#lines, 1); truthy(lines[1]:find("boom", 1, true)); eq(UI.Menu.isOpen(), false)
end)

----------------------------------------------------------------------------------------------------
-- Dropdown
----------------------------------------------------------------------------------------------------

test("a dropdown shows the selected option's text and updates after choosing", function()
  local _, UI = loaded()
  local parent = host()
  local seen, who = {}, nil
  local options = { { value = "SAY", text = "Say" }, { value = "YELL", text = "Yell" }, { value = "EMOTE", text = "Emote" } }
  local drop = place(UI.Dropdown(parent, { value = "YELL", options = options, onChange = function(v, w) seen[#seen + 1] = v; who = w end }), parent)
  eq(drop.frame:GetObjectType(), "Button"); eq(drop:get(), "YELL")
  truthy(findText(drop.frame, "Yell")); truthy(within(drop.label, drop.frame))
  local _, _, w, h = rect(drop.frame)
  eq(w, 160); eq(h, 22)
  click(drop.frame)
  eq(UI.Menu.isOpen(), true)
  local popup = UI.Menu.popup()
  eq(textOf(popup.frame), "Say Yell Emote")
  truthy(select(3, rect(popup.frame)) >= 160, "the menu is at least as wide as the dropdown")
  eq(shownRows(popup.list)[2].mark:IsShown(), true, "the current option is marked"); eq(shownRows(popup.list)[1].mark:IsShown(), false)
  click(findText(popup.frame, "Emote"))
  eq(UI.Menu.isOpen(), false); eq(drop:get(), "EMOTE"); truthy(findText(drop.frame, "Emote")); eq(findText(drop.frame, "Yell"), nil)
  eq(#seen, 1); eq(seen[1], "EMOTE"); eq(who, drop)
  click(drop.frame); click(findText(UI.Menu.popup().frame, "Emote"))
  eq(#seen, 1, "choosing what is chosen changes nothing")
  drop:set("SAY"); eq(drop:get(), "SAY"); truthy(findText(drop.frame, "Say")); eq(#seen, 1, "set is silent")
  drop:set("NOPE"); eq(drop:get(), "NOPE"); eq(findText(drop.frame, "Say"), nil, "an unknown value shows no option's text")
end)

test("a dropdown's options may be a function asked each time it opens, or plain pairs", function()
  local _, UI = loaded()
  local parent = host()
  local voices = { { value = 1, text = "Aria" } }
  local drop = place(UI.Dropdown(parent, { value = 1, options = function() return voices end, width = 200 }), parent)
  eq(select(3, rect(drop.frame)), 200); truthy(findText(drop.frame, "Aria"))
  voices = { { value = 1, text = "Aria" }, { value = 2, text = "Brann" } }
  click(drop.frame); eq(textOf(UI.Menu.popup().frame), "Aria Brann")
  click(findText(UI.Menu.popup().frame, "Brann")); eq(drop:get(), 2); truthy(findText(drop.frame, "Brann"))
  local pairsDrop = place(UI.Dropdown(parent, { value = "b", options = { { "a", "Alpha" }, { "b", "Beta" } } }), parent, 10, -50)
  truthy(findText(pairsDrop.frame, "Beta"))
  pairsDrop:setOptions({ { value = "b", text = "Bee" } }); truthy(findText(pairsDrop.frame, "Bee"))
  local long = place(UI.Dropdown(parent, { value = 1, options = { { value = 1, text = string.rep("A very long option ", 10) } } }), parent, 10, -90)
  truthy(within(long.label, long.frame)); eq(long.label:IsTruncated(), true); eq(overlap(long.label, long.arrow), false)
  long:setEnabled(false); eq(pcall(click, long.frame), false); eq(long.frame:GetAlpha(), 0.4)
  eq(#printed(), 0)
end)

----------------------------------------------------------------------------------------------------
-- Confirm
----------------------------------------------------------------------------------------------------

test("a confirm calls onYes only on the danger button", function()
  local _, UI, Theme = loaded()
  local calls = 0
  local function yes() calls = calls + 1 end
  local dialog = UI.Confirm("Delete the scene Greeting and its 12 lines?", "Delete", yes)
  truthy(visible(dialog.frame)); eq(dialog.frame:GetFrameStrata(), "FULLSCREEN_DIALOG")
  truthy(findText(dialog.frame, "Delete the scene Greeting and its 12 lines?"))
  eq(textOf(dialog.yes.frame), "Delete"); eq(textOf(dialog.cancel.frame), "Cancel")
  eq(colorOf(dialog.yes.border.bg), token(Theme, "danger"))
  click(dialog.cancel.frame)
  eq(calls, 0); eq(visible(dialog.frame), false)
  UI.Confirm("Again?", "Delete", yes)
  eq(key("ESCAPE"), dialog.shade, "Escape is the dialog's"); eq(calls, 0); eq(visible(dialog.frame), false)
  UI.Confirm("Again?", "Delete", yes)
  click(dialog.shade); eq(visible(dialog.frame), true, "a click beside it neither answers nor reaches what is behind")
  click(dialog.yes.frame)
  eq(calls, 1); eq(visible(dialog.frame), false)
  eq(pcall(click, dialog.yes.frame), false, "nothing left to click")
  eq(#printed(), 0)
end)

test("a confirm is laid out inside itself on screen, grows with its text and is one shared dialog", function()
  local _, UI = loaded()
  local dialog = UI.Confirm("Short?", "Yes", function() end)
  local function sound()
    truthy(within(dialog.frame, UIParent)); truthy(within(dialog.text.frame, dialog.frame))
    truthy(within(dialog.yes.frame, dialog.frame)); truthy(within(dialog.cancel.frame, dialog.frame))
    eq(overlap(dialog.yes.frame, dialog.cancel.frame), false)
    eq(overlap(dialog.text.frame, dialog.yes.frame), false); eq(overlap(dialog.text.frame, dialog.cancel.frame), false)
    eq(dialog.text.fontString:IsTruncated(), false)
  end
  sound()
  local short = select(4, rect(dialog.frame))
  local restylers, frames = UI.restyleCount(), #MOCK.frames
  local again = UI.Confirm(string.rep("A long question that needs several lines to ask. ", 6), "Remove them all", function() end)
  eq(again, dialog); sound()
  truthy(select(4, rect(dialog.frame)) > short)
  eq(findText(dialog.frame, "Short?"), nil)
  eq(UI.restyleCount(), restylers); eq(#MOCK.frames, frames)
  eq(string.format("%g,%g,%g,%g", rect(dialog.shade)), "0,0,1024,768")
end)

test("a confirm closes an open menu, replaces a waiting question and guards onYes", function()
  local _, UI = loaded()
  local log = {}
  UI.Menu.open(anchorAt("CENTER"), { { text = "Delete", onClick = function()
    UI.Confirm("Really?", "Delete", function() log[#log + 1] = "first" end)
  end } })
  click(findText(UI.Menu.popup().frame, "Delete"))
  eq(UI.Menu.isOpen(), false)
  local dialog = UI.Confirm("Really really?", "Delete", function() log[#log + 1] = "second" end)
  click(dialog.yes.frame); eq(table.concat(log, " "), "second")
  UI.Confirm("Bad?", "Go", function() error("boom") end)
  eq(pcall(click, dialog.yes.frame), true)
  eq(#printed(), 1); eq(visible(dialog.frame), false)
  UI.Confirm("No handler?", "Go"); click(dialog.yes.frame); eq(#printed(), 0)
end)

----------------------------------------------------------------------------------------------------
-- List
----------------------------------------------------------------------------------------------------

local function numbers(n)
  local t = {}
  for i = 1, n do t[i] = i end
  return t
end

-- A list of numbers in a 300 x 220 area: each row shows "Row <n>".
local function numberList(UI, parent, opts)
  opts = opts or {}
  local made = { created = 0 }
  local list = UI.List(parent, {
    rowHeight = opts.rowHeight,
    empty = opts.empty,
    onClick = opts.onClick,
    create = function(row)
      made.created = made.created + 1
      row.text = row:CreateFontString(nil, "OVERLAY")
      row.text:SetFont("Fonts\\FRIZQT__.TTF", 12, "")
      row.text:SetPoint("LEFT", row, "LEFT", 4, 0)
    end,
    render = function(row, item, index)
      eq(item, index, "render is given the item and its index")
      row.text:SetText("Row " .. item)
    end,
  })
  list.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, -10)
  list.frame:SetSize(300, 220)
  return list, made
end

test("a list of 1,000 items makes only the rows that fit and renders the first", function()
  local _, UI = loaded()
  local parent = host()
  local list, made = numberList(UI, parent)
  eq(#list.rows, 0, "nothing to show yet")
  list:setItems(numbers(1000))
  local rows = shownRows(list)
  eq(#rows, 10, "220 / 22")
  truthy(#list.rows <= 10 + 2, "at most the visible rows and two"); eq(made.created, #list.rows)
  for i, row in ipairs(rows) do
    eq(row.index, i); eq(row.item, i); eq(row.text:GetText(), "Row " .. i)
    truthy(within(row, list.frame)); eq(row:GetObjectType(), "Button"); eq(select(4, rect(row)), 22)
  end
  for i = 1, #rows - 1 do
    eq(overlap(rows[i], rows[i + 1]), false)
    eq(select(2, rect(rows[i])), select(2, rect(rows[i + 1])) + 22, "stacked top to bottom")
  end
  eq(findText(list.frame, "Row 11"), nil)
end)

test("a list scrolled to the end renders the last items in the same few rows", function()
  local _, UI = loaded()
  local parent = host()
  local list, made = numberList(UI, parent)
  list:setItems(numbers(1000))
  list:scrollTo(1000)
  local rows = shownRows(list)
  eq(#rows, 10); eq(rows[1].index, 991); eq(rows[10].index, 1000); eq(rows[10].text:GetText(), "Row 1000")
  for _, row in ipairs(rows) do truthy(within(row, list.frame)) end
  truthy(#list.rows <= 12); eq(made.created, #list.rows)
  list:scrollTo(500); rows = shownRows(list)
  eq(rows[1].index, 500, "scrolling back up puts the item at the top")
  list:scrollTo(505); eq(shownRows(list)[1].index, 500, "an item in view moves nothing")
  list:scrollTo(510); rows = shownRows(list); eq(rows[#rows].index, 510, "scrolling down brings it in at the bottom")
  list:scrollTo(0); eq(shownRows(list)[1].index, 1); list:scrollTo(99999); rows = shownRows(list); eq(rows[#rows].index, 1000)
  truthy(#list.rows <= 12)
end)

test("the mouse wheel scrolls a list three rows and stops at its ends", function()
  local _, UI = loaded()
  local parent = host()
  local list = numberList(UI, parent)
  list:setItems(numbers(100))
  wheel(list.frame, -1); eq(shownRows(list)[1].index, 4)
  wheel(shownRows(list)[1], -1); eq(shownRows(list)[1].index, 7, "the wheel over a row scrolls the list")
  wheel(list.frame, 1); eq(shownRows(list)[1].index, 4)
  wheel(list.frame, 1); wheel(list.frame, 1); eq(shownRows(list)[1].index, 1, "not above the first")
  for _ = 1, 50 do wheel(list.frame, -1) end
  local rows = shownRows(list)
  eq(rows[#rows].index, 100); eq(rows[1].index, 91, "not below the last")
end)

test("a list with no items shows its empty text, and none once it has items", function()
  local _, UI, Theme = loaded()
  local parent = host()
  local list = numberList(UI, parent, { empty = "No scenes yet. Make one with New scene." })
  truthy(findText(list.frame, "No scenes yet"), "empty from the start")
  truthy(within(list.emptyLabel.frame, list.frame))
  eq(string.format("%g,%g,%g,%g", list.emptyLabel.fontString:GetTextColor()), token(Theme, "muted"))
  list:setItems(numbers(3))
  eq(findText(list.frame, "No scenes yet"), nil); eq(#shownRows(list), 3)
  eq(visible(list.bar), false, "nothing to scroll, no scrollbar")
  list:setItems({})
  truthy(findText(list.frame, "No scenes yet")); eq(#shownRows(list), 0)
  list:setItems(nil); eq(#shownRows(list), 0)
  local quiet = numberList(UI, host())
  eq(textOf(quiet.frame), "", "no empty text given, none shown")
end)

test("with heights that vary by item no two visible rows overlap, wherever the list is scrolled", function()
  local _, UI = loaded()
  local parent = host()
  local asked = 0
  local list = numberList(UI, parent, { rowHeight = function(item, index, width)
    asked = asked + 1
    eq(item, index); truthy(width > 0 and width <= 300, "the width a row has, for wrapping in")
    return 18 + (item % 4) * 13
  end })
  list:setItems(numbers(1000))
  local function sound(what)
    local rows = shownRows(list)
    truthy(#rows >= 1, what)
    for i, row in ipairs(rows) do
      truthy(within(row, list.frame), what .. ": row " .. row.index .. " lies in the list")
      eq(select(4, rect(row)), 18 + (row.item % 4) * 13, what)
      if i > 1 then
        eq(rows[i - 1].index + 1, row.index, what .. ": no item skipped")
        eq(select(2, rect(rows[i - 1])), select(2, rect(row)) + select(4, rect(row)), what .. ": each row sits under the one before")
      end
      for j = i + 1, #rows do eq(overlap(row, rows[j]), false, what) end
    end
    return rows
  end
  sound("at the top")
  for step = 1, 12 do wheel(list.frame, -1); sound("after wheel " .. step) end
  list:scrollTo(777); sound("at 777")
  list:scrollTo(1000)
  local rows = sound("at the end")
  eq(rows[#rows].index, 1000)
  for _ = 1, 5 do wheel(list.frame, -1) end
  rows = sound("past the end"); eq(rows[#rows].index, 1000)
  truthy(#list.rows <= math.floor(220 / 18) + 2)
  truthy(asked < 2000, "heights are asked for what is near the view, not for every item each time")
end)

test("a list's scrollbar thumb shows where the view is and can be dragged", function()
  local _, UI, Theme = loaded()
  local parent = host()
  local list = numberList(UI, parent)
  list:setItems(numbers(100))
  truthy(visible(list.bar)); truthy(visible(list.thumb)); truthy(within(list.bar, list.frame)); truthy(within(list.thumb, list.bar))
  truthy(select(3, rect(list.bar)) <= 8, "a thin bar")
  for _, row in ipairs(shownRows(list)) do eq(overlap(row, list.bar), false) end
  local _, bb, _, bh = rect(list.bar)
  local _, tb, _, th = rect(list.thumb)
  eq(tb + th, bb + bh, "at the top"); eq(th, 22, "a tenth of the items in view, a tenth of the bar")
  list:scrollTo(100)
  _, tb = rect(list.thumb); eq(tb, bb, "at the bottom")
  list:scrollTo(1)
  drag(list.thumb, 0, 0)
  local rows = shownRows(list); eq(rows[#rows].index, 100, "dragged to the bottom")
  truthy(within(list.thumb, list.bar))
  drag(list.thumb, 0, 768); eq(shownRows(list)[1].index, 1, "and back to the top")
  local l, b, w, h = rect(list.bar)
  drag(list.thumb, 0, b + h / 2)
  local middle = shownRows(list)[1].index
  truthy(middle > 35 and middle < 56, "the middle of the bar is the middle of the list, got " .. middle)
  eq(list.bar:GetScript("OnUpdate"), nil, "nothing runs each frame once the button is up")
  eq(colorOf(list.thumbTexture), token(Theme, "line"))
  local big = numberList(UI, host())
  big:setItems(numbers(100000))
  truthy(select(4, rect(big.thumb)) >= 16, "the thumb never gets too small to grab")
  big:scrollTo(100000); truthy(within(big.thumb, big.bar))
end)

test("refreshing a list renders again in the rows it has and builds nothing", function()
  local _, UI, Theme = loaded()
  local parent = host()
  local renders, clicks = 0, {}
  local items = { "a", "b", "c" }
  local list = UI.List(parent, {
    create = function(row)
      row.text = row:CreateFontString(nil, "OVERLAY"); row.text:SetFont("Fonts\\FRIZQT__.TTF", 12, ""); row.text:SetPoint("LEFT")
    end,
    render = function(row, item) renders = renders + 1; row.text:SetText(item) end,
    onClick = function(item, index, row, button) clicks[#clicks + 1] = item .. index .. button; eq(row.item, item) end,
  })
  list.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, -10); list.frame:SetSize(200, 100)
  list:setItems(items)
  eq(textOf(list.frame), "a b c")
  eq(select(4, rect(shownRows(list)[1])), 22, "a row is the theme's row high unless told")
  items[2] = "B"; items[4] = "d"
  renders = 0
  list:refresh()
  eq(textOf(list.frame), "a B c d"); eq(renders, 4)
  local restylers, frames = UI.restyleCount(), #MOCK.frames
  for _ = 1, 10 do list:refresh(); list:setItems(items) end
  eq(UI.restyleCount(), restylers); eq(#MOCK.frames, frames)
  click(findText(list.frame, "c")); eq(clicks[1], "c3LeftButton")
  renders = 0; Theme.use("modern"); truthy(renders >= 4, "a theme change renders the rows again")
  list.frame:SetHeight(50)
  eq(#shownRows(list), 2, "a smaller list shows fewer rows"); truthy(visible(list.bar))
  list.frame:SetHeight(100); eq(#shownRows(list), 4)
  eq(#MOCK.frames, frames)
  list:setItems({ "only" }); eq(textOf(list.frame), "only")
  list:scrollTo(1); eq(#printed(), 0)
end)

test("a list keeps its place when its items change and comes back in range when they shrink", function()
  local _, UI = loaded()
  local parent = host()
  local list = numberList(UI, parent)
  list:setItems(numbers(100)); list:scrollTo(60)
  local first = shownRows(list)[1].index
  list:setItems(numbers(100)); eq(shownRows(list)[1].index, first)
  list:setItems(numbers(20))
  local rows = shownRows(list); eq(rows[#rows].index, 20); eq(#rows, 10)
  list:setItems(numbers(4)); eq(shownRows(list)[1].index, 1); eq(#shownRows(list), 4)
end)

----------------------------------------------------------------------------------------------------
-- Every client
----------------------------------------------------------------------------------------------------

test("the input, menu and list widgets build on all six clients", function()
  for _, flavor in ipairs({ "retail", "era", "tbc", "wrath", "mop", "forever" }) do
    MOCK.flavor = flavor
    local _, UI = loaded()
    local parent = host()
    local edit = place(UI.Edit(parent, { maxBytes = 64, placeholder = "p" }), parent)
    local area = place(UI.TextArea(parent, { maxBytes = 255 }), parent, 10, -40)
    local slider = place(UI.Slider(parent, { min = 0, max = 10, step = 1, value = 5 }), parent, 10, -140)
    local drop = place(UI.Dropdown(parent, { value = 1, options = { { value = 1, text = "One" }, { value = 2, text = "Two" } } }), parent, 10, -170)
    local list = UI.List(parent, { render = function() end, empty = "none" })
    list.frame:SetPoint("BOTTOMLEFT"); list.frame:SetSize(100, 60); list:setItems({ 1, 2, 3, 4, 5 })
    typeInto(edit.edit, "hello"); press("ENTER"); area:insert("x"); wheel(slider.frame, 1); drag(slider.frame, 0, 0)
    click(drop.frame); click(findText(UI.Menu.popup().frame, "Two")); eq(drop:get(), 2, flavor)
    wheel(list.frame, -1)
    local dialog = UI.Confirm("Sure?", "Yes", function() end); click(dialog.yes.frame)
    eq(#printed(), 0, flavor)
  end
end)

----------------------------------------------------------------------------------------------------
-- Edge cases: full boxes, right clicks, focus, and the mouse wheel over menus and sliders
----------------------------------------------------------------------------------------------------

test("a full text area refuses an insert and keeps its text whole", function()
  local _, UI = loaded()
  local parent = host()
  local seen = 0
  local area = place(UI.TextArea(parent, { maxBytes = 12, text = "Hello world!", onChange = function() seen = seen + 1 end }), parent)
  eq(#area:get(), 12)
  area.edit:SetCursorPosition(5)
  area:insert(",")
  eq(area:get(), "Hello world!", "the end is not cut to make room"); eq(seen, 0)
  area:set("Hello wor")
  area.edit:SetCursorPosition(0)
  area:insert("Oh, " .. E_ACUTE)
  eq(area:get(), "Oh,Hello wor", "the insert is cut to the room left")
end)

test("typing in the middle of a full edit changes nothing", function()
  local _, UI = loaded()
  local parent = host()
  local seen = 0
  local edit = place(UI.Edit(parent, { maxBytes = 5, text = "abcde", onChange = function() seen = seen + 1 end }), parent)
  edit.edit:SetFocus()
  edit.edit:SetCursorPosition(2)
  typeKeys(edit.edit, "X")
  eq(edit:get(), "abcde"); eq(seen, 0)
  edit:set("abc")
  edit.edit:SetCursorPosition(1)
  typeKeys(edit.edit, "XYZ")
  eq(edit:get(), "aXYbc", "what fits goes in, the rest is refused"); eq(seen, 2)
end)

test("a list row takes a right click as well as a left one", function()
  local _, UI = loaded()
  local parent = host()
  local got = {}
  local list = numberList(UI, parent, { onClick = function(item, _, _, button) got[#got + 1] = item .. button end })
  list:setItems(numbers(3))
  click(shownRows(list)[2], "RightButton")
  click(shownRows(list)[1])
  eq(table.concat(got, ","), "2RightButton,1LeftButton")
end)

test("the submenu and dropdown arrows come from the locale", function()
  local ns, UI = loaded()
  ns.L.GLYPH_SUBMENU, ns.L.GLYPH_DROPDOWN = "}", "~"
  local anchor = anchorAt("CENTER")
  UI.Menu.open(anchor, { { text = "More", submenu = { { text = "Inner" } } } })
  local row = shownRows(UI.Menu.popup(1).list)[1]
  eq(row.arrow:GetText(), "}")
  UI.Menu.close()
  local parent = host()
  local dd = place(UI.Dropdown(parent, { value = 1, options = { { 1, "One" } } }), parent)
  eq(dd.arrow:GetText(), "~")
end)

test("a menu or a question takes the focus from an edit so Escape reaches it", function()
  local _, UI = loaded()
  local parent = host()
  local edit = place(UI.Edit(parent, { text = "keep" }), parent)
  edit:focus(); eq(focused(), edit.edit)
  UI.Menu.open(anchorAt("CENTER"), { { text = "One" } })
  eq(focused(), nil, "the menu took the focus away")
  key("ESCAPE"); eq(UI.Menu.isOpen(), false, "Escape closed the menu")
  eq(edit:get(), "keep")
  edit:focus()
  local dialog = UI.Confirm("Sure?", "Yes", function() end)
  eq(focused(), nil)
  key("ESCAPE"); eq(visible(dialog.shade), false, "Escape closed the question")
  eq(#printed(), 0)
end)

test("the wheel over a menu's catcher or a question's shade goes nowhere", function()
  local _, UI = loaded()
  UI.Menu.open(anchorAt("CENTER"), { { text = "One" } })
  eq(wheel(UI.Menu.catcher, 1), UI.Menu.catcher)
  eq(UI.Menu.isOpen(), true)
  UI.Menu.close()
  local dialog = UI.Confirm("Sure?", "Yes", function() end)
  eq(wheel(dialog.shade, -1), dialog.shade)
  eq(visible(dialog.shade), true)
  eq(#printed(), 0)
end)

test("the wheel over a slider scrolls what it lies in, unless the slider is in use", function()
  local _, UI = loaded()
  local page = host()
  local turned = {}
  page:EnableMouseWheel(true)
  page:SetScript("OnMouseWheel", function(_, delta) turned[#turned + 1] = delta end)
  local mid = CreateFrame("Frame", nil, page)
  mid:SetAllPoints(page)
  local slider = place(UI.Slider(mid, { min = 0, max = 10, step = 1, value = 5 }), mid)
  wheel(slider.frame, -1)
  eq(slider:get(), 5, "untouched, the slider keeps its value"); eq(turned[1], -1, "and the page scrolls")
  mouseTo(slider.thumb)
  click(slider.frame)
  wheel(slider.frame, 1)
  eq(slider:get(), 6, "just clicked, the wheel moves it"); eq(#turned, 1)
  advance(3)
  wheel(slider.frame, 1)
  eq(slider:get(), 6, "a while later the page has the wheel again"); eq(turned[2], 1)
  -- Held down on it, it keeps the wheel however long.
  mouseTo(slider.thumb)
  MOCK.mouseDown = true
  script(slider.frame, "OnMouseDown", "LeftButton")
  advance(3)
  wheel(slider.frame, 1)
  eq(slider:get(), 7); eq(#turned, 2)
  MOCK.mouseDown = false
  script(slider.frame, "OnMouseUp", "LeftButton")
  -- With nothing above it that scrolls, the slider always has the wheel.
  local alone = place(UI.Slider(host(), { min = 0, max = 10, step = 1, value = 2 }), UIParent, 10, -10)
  wheel(alone.frame, 1)
  eq(alone:get(), 3)
end)

test("a slider tells when a drag ends, however it ends", function()
  local _, UI = loaded()
  local parent = host()
  local slider = place(UI.Slider(parent, { min = 0, max = 10, step = 1, value = 5 }), parent)
  local ended = {}
  slider.onDragEnd = function(v) ended[#ended + 1] = v end
  mouseTo(slider.thumb)
  MOCK.mouseDown = true
  script(slider.frame, "OnMouseDown", "LeftButton")
  MOCK.mouseDown = false
  script(slider.frame, "OnMouseUp", "LeftButton")
  eq(#ended, 1)
  MOCK.mouseDown = true
  script(slider.frame, "OnMouseDown", "LeftButton")
  MOCK.mouseDown = false
  tick(0.05)
  eq(#ended, 2, "the release found on the next frame")
  MOCK.mouseDown = true
  script(slider.frame, "OnMouseDown", "LeftButton")
  parent:Hide()
  eq(#ended, 3, "hidden mid-drag")
  MOCK.mouseDown = false
end)
