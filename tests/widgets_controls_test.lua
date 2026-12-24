-- The menu-redesign widgets of UI/Widgets/Controls.lua: Toggle, Segmented and Card.
local function loaded()
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  return ns, ns.UI, ns.Theme
end

local function host()
  local f = CreateFrame("Frame", nil, UIParent)
  f:SetSize(500, 400); f:SetPoint("CENTER")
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

test("each redesign constructor returns a table with a frame under its parent, with no options too", function()
  local _, UI = loaded()
  local parent = host()
  local toggle = UI.Toggle(parent)
  local segmented = UI.Segmented(parent)
  local card = UI.Card(parent)
  for name, widget in pairs({ Toggle = toggle, Segmented = segmented, Card = card }) do
    truthy(type(widget.frame) == "table", name)
    eq(widget.frame:GetParent(), parent, name .. " parent")
  end
  eq(toggle.frame:GetObjectType(), "Button"); eq(card.frame:GetObjectType(), "Button")
  eq(segmented:get(), nil, "a segmented control with no options holds no choice")
  eq(#printed(), 0)
end)

test("a toggle click flips it and calls onChange; a set from code does not", function()
  local _, UI = loaded()
  local parent = host()
  local calls = {}
  local toggle
  toggle = place(UI.Toggle(parent, { label = "On", onChange = function(value, w)
    calls[#calls + 1] = value; eq(w, toggle)
  end }), parent)
  eq(toggle:get(), false)
  click(toggle.frame)
  eq(toggle:get(), true); eq(#calls, 1); eq(calls[1], true)
  toggle:set(false); eq(toggle:get(), false); eq(#calls, 1, "set reports nothing")
  toggle:setLabel("Enabled"); eq(textOf(toggle.frame), "Enabled")
  toggle:setEnabled(false)
  eq(toggle.frame:IsEnabled(), false); eq(toggle.frame:GetAlpha(), 0.4)
  script(toggle.frame, "OnClick", "LeftButton", false)
  eq(toggle:get(), false, "even if the script is run")
  toggle:setEnabled(true)
  click(toggle.frame); eq(toggle:get(), true)
  local lines = printed(); eq(#lines, 0, lines[1])
end)

test("a toggle set to the value it is already sliding to starts no new run", function()
  local _, UI = loaded()
  local parent = host()
  local toggle = place(UI.Toggle(parent, { label = "On" }), parent)
  toggle:set(true)
  advance(0.1)
  local stop = toggle.stopAnim
  toggle:set(true)
  eq(toggle.stopAnim, stop, "the run in flight is the run that finishes")
  advance(0.2)
  eq(toggle.shown, 1)
end)

test("a segmented pick calls onChange once, a set from code does not, and disabled segments stay put", function()
  local _, UI = loaded()
  local parent = host()
  local calls = {}
  local seg = place(UI.Segmented(parent, { options = {
    { value = "say", text = "Say" }, { value = "yell", text = "Yell" },
    { value = "emote", text = "Emote", disabled = true },
  }, onChange = function(value) calls[#calls + 1] = value end }), parent)
  eq(seg:get(), "say", "the first option stands until one is picked")
  click(seg.segments[2].frame)
  eq(seg:get(), "yell"); eq(#calls, 1); eq(calls[1], "yell")
  click(seg.segments[2].frame)
  eq(#calls, 1, "picking the choice it already holds is no new pick")
  click(seg.segments[3].frame)
  eq(seg:get(), "yell", "a disabled segment cannot be picked"); eq(#calls, 1)
  seg:set("say"); eq(seg:get(), "say"); eq(#calls, 1, "set reports nothing")
  seg:setEnabled(false)
  eq(seg.frame:GetAlpha(), 0.4)
  click(seg.segments[2].frame)
  eq(seg:get(), "say", "a disabled control takes no pick")
  eq(#printed(), 0)
end)

test("setOptions reuses its segment buttons instead of making new ones each time", function()
  local _, UI = loaded()
  local parent = host()
  local seg = place(UI.Segmented(parent, { options = {
    { value = "a", text = "A" }, { value = "b", text = "B" },
  } }), parent)
  local frames, restylers = #MOCK.frames, UI.restyleCount()
  seg:setOptions({ { value = "a", text = "A" }, { value = "b", text = "B" }, { value = "c", text = "C" } })
  seg:setOptions({ { value = "a", text = "A" } })
  seg:setOptions({ { value = "b", text = "Bee" }, { value = "c", text = "Cee" } })
  eq(#MOCK.frames, frames + 1, "only the one button the widest option set needed was made")
  eq(UI.restyleCount(), restylers)
  eq(seg:get(), "b", "a choice no longer offered gives way to the first")
  eq(textOf(seg.frame), "Bee Cee")
  click(seg.segments[2].frame); eq(seg:get(), "c", "a reused button picks its new value")
end)

test("a card click calls onClick with the card, and marking it chosen does not", function()
  local _, UI = loaded()
  local parent = host()
  local calls = {}
  local card = place(UI.Card(parent, { title = "Storybook", caption = "Warm paper",
    onClick = function(w) calls[#calls + 1] = w end }), parent)
  eq(card:get(), false)
  click(card.frame)
  eq(#calls, 1); eq(calls[1], card)
  eq(card:get(), false, "the caller marks the pick, not the click")
  card:setSelected(true); eq(card:get(), true); eq(#calls, 1)
  card:setTitle("Modern"); card:setCaption("Dark")
  eq(textOf(card.frame), "Modern Dark")
  card:setEnabled(false)
  script(card.frame, "OnClick", "LeftButton", false)
  eq(#calls, 1, "a disabled card takes no click")
  eq(#printed(), 0)
end)

test("a card chosen under reduced motion shows its bar at full strength at once", function()
  local ns, UI = loaded()
  ns.Store.setSetting("reduceMotion", true)
  local parent = host()
  local card = place(UI.Card(parent, { title = "Storybook", caption = "Warm paper" }), parent)
  card:setSelected(true)
  eq(card.bar:GetAlpha(), 1, "the chosen card's bar is there")
  card:setSelected(false)
  eq(card.bar:GetAlpha(), 0, "and a card no longer chosen loses it at once")
end)

test("a card chosen while hidden shows its bar when it comes back", function()
  local _, UI = loaded()
  local parent = host()
  local card = place(UI.Card(parent, { title = "Storybook", caption = "Warm paper" }), parent)
  card.frame:Hide()
  card:setSelected(true)
  eq(card.bar:GetAlpha(), 1, "the bar settled where the choice stands")
  card.frame:Show()
  advance(0.3)
  eq(card.bar:GetAlpha(), 1)
end)

test("the redesign widgets repaint in a new theme and keep their values", function()
  local _, UI, Theme = loaded()
  local parent = host()
  local toggle = place(UI.Toggle(parent, { label = "On", value = true }), parent)
  local seg = place(UI.Segmented(parent, { options = {
    { value = "a", text = "A" }, { value = "b", text = "B" },
  }, value = "b" }), parent, 10, -50)
  local card = place(UI.Card(parent, { title = "Storybook", caption = "Warm paper", selected = true }), parent, 10, -100)
  Theme.use("modern")
  eq(toggle:get(), true); eq(seg:get(), "b"); eq(card:get(), true)
  eq(textOf(toggle.frame), "On"); eq(textOf(seg.frame), "A B"); eq(textOf(card.frame), "Storybook Warm paper")
  eq(#printed(), 0)
end)
