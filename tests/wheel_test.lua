-- The context wheel (hold the key, point, let go).
local test = guardedTest   -- every test here also fails on an error the guard caught and printed

local CX, CY = 512, 384   -- where the pointer is when the key goes down

local function loaded(db)
  local ns = fresh()
  ns.Store.load(db or {}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  return ns
end

local function scene(ns, name, opts)
  opts = opts or {}
  local s = ns.Store.addScene(name)
  ns.Store.addLine(s.id, opts.line or (name .. " line"))
  local fields = {}
  if opts.tags then fields.tags = opts.tags end
  if opts.cooldown then fields.cooldown = opts.cooldown end
  if opts.enabled ~= nil then fields.enabled = opts.enabled end
  if next(fields) then ns.Store.updateScene(s.id, fields) end
  return s
end

local function pin(ns, page, slot, s)
  truthy(ns.Store.setSlot(page, slot, { kind = "scene", id = s.id }))
end

-- The pointer at an angle (degrees clockwise from straight up) and distance from where it went down.
local function point(deg, dist)
  local a = math.rad(deg)
  mouseTo(CX + math.sin(a) * (dist or 100), CY + math.cos(a) * (dist or 100))
end

local function down() mouseTo(CX, CY); Mummer_Wheel("down") end
local function up() Mummer_Wheel("up") end

local function chats(list)
  local out = {}
  for _, s in ipairs(list) do if s.kind == "chat" then out[#out + 1] = s end end
  return out
end

local function hasText(frame, text) return findText(frame, text) ~= nil end

----------------------------------------------------------------------------------------------------
-- Choosing
----------------------------------------------------------------------------------------------------

test("straight up plays slot 1 once, 90 degrees clockwise slot 3, 2,000 px out still by angle", function()
  local ns = loaded()
  local a, b, c = scene(ns, "Greeting"), scene(ns, "Tavern"), scene(ns, "Farewell")
  pin(ns, 1, 1, a); pin(ns, 1, 3, b); pin(ns, 1, 7, c)
  ns.Store.setMuted(true); ns.Persona.setManual(true)   -- a deliberate press: neither mute nor OOC stops it
  down()
  local W = ns.Wheel
  truthy(W.isOpen()); truthy(visible(W.body))
  point(0)
  up()
  local said = sent()
  eq(#said, 1); eq(said[1].kind, "chat"); eq(said[1].text, "Greeting line"); eq(said[1].channel, "SAY")
  eq(W.isOpen(), false); eq(visible(W.body), false)
  up()
  eq(#sent(), 0, "a second up plays nothing")
  down(); point(90); up()
  eq(sent()[1].text, "Tavern line")
  down(); point(270, 2000); up()
  eq(sent()[1].text, "Farewell line", "far out to the left is still slot 7")
  down(); point(272, 2000); tick(0.01); eq(W.selected(), 7); up(); sent()
end)

test("let go in the hub: the suggested scene, or nothing", function()
  local ns = loaded()
  local greeting = scene(ns, "Greeting", { tags = { "friendlyTarget" } })
  local other = scene(ns, "Other")
  pin(ns, 1, 4, greeting); pin(ns, 1, 2, other)
  down(); up()
  eq(#sent(), 0, "no suggestion: nothing")
  down()
  truthy(hasText(ns.Wheel.hub, ns.L.WHEEL_CANCEL), textOf(ns.Wheel.hub))
  up()
  WORLD.target = { name = "Innkeeper", guid = "Creature-0-2", hostile = false }
  down()
  truthy(hasText(ns.Wheel.hub, "Greeting"), "the hub names the suggestion")
  up()   -- the pointer never left the press point
  local said = sent()
  eq(#said, 1); eq(said[1].text, "Greeting line", "a tap plays the suggestion")
  advance(10)
  down()
  point(30, 20)   -- moved, but still inside the hub
  up()
  said = sent()
  eq(#said, 1); eq(said[1].text, "Greeting line")
end)

test("pointing at a slot where it is drawn chooses it, even where the ring was moved to stay on screen", function()
  local ns = loaded()
  local scenes = {}
  for i = 1, 8 do scenes[i] = scene(ns, "S" .. i); pin(ns, 1, i, scenes[i]) end
  local W = ns.Wheel
  for _, at in ipairs({ { 512, 10 }, { 5, 5 } }) do
    local where = at[1] .. "," .. at[2]
    mouseTo(at[1], at[2]); Mummer_Wheel("down"); tick(0.01)
    eq(W.selected(), 0, "a tap at " .. where .. " is in the hub")
    up()
    eq(#sent(), 0, "a tap at " .. where .. " with no suggestion plays nothing")
    for i = 1, 8 do
      mouseTo(at[1], at[2]); Mummer_Wheel("down")
      local f = W.slots[i].frame
      local x, y = f:GetCenter()
      local s = f:GetEffectiveScale()
      mouseTo(x * s, y * s); tick(0.01)
      eq(W.selected(), i, "slot " .. i .. " where it is drawn, opened at " .. where)
      up()
      eq(sent()[1].text, "S" .. i .. " line", "slot " .. i .. " plays, opened at " .. where)
    end
  end
  truthy(ns.Store.updateScene(scenes[5].id, { tags = { "friendlyTarget" } }))
  WORLD.target = { name = "Innkeeper", guid = "Creature-0-2", hostile = false }
  for _, at in ipairs({ { 512, 10 }, { 5, 5 } }) do
    mouseTo(at[1], at[2]); Mummer_Wheel("down"); up()
    eq(sent()[1].text, "S5 line", "a tap at " .. at[1] .. "," .. at[2] .. " plays the suggestion")
  end
end)

test("at a UI scale of 0.75 the wheel opens at the pointer, stays on screen and picks by angle", function()
  local ns = loaded()
  UIParent:SetScale(0.75)
  pin(ns, 1, 1, scene(ns, "Up")); pin(ns, 1, 3, scene(ns, "Right"))
  local W = ns.Wheel
  down()
  local cx, cy = W.body:GetCenter()
  local s = W.body:GetEffectiveScale()
  truthy(math.abs(cx * s - CX) < 0.01 and math.abs(cy * s - CY) < 0.01, "centered on the pointer")
  point(30, 30); tick(0.01)
  eq(W.selected(), 0, "30 screen units out is inside the hub (45 at this scale)")
  point(0, 100); tick(0.01)
  eq(W.selected(), 1)
  point(90, 100)
  up()
  eq(sent()[1].text, "Right line")
  for _, at in ipairs({ { 2, 2 }, { 1022, 766 } }) do
    mouseTo(at[1], at[2]); Mummer_Wheel("down")
    truthy(within(W.body, UIParent), "on screen at " .. at[1] .. "," .. at[2])
    for i, slot in ipairs(W.slots) do truthy(within(slot.glow, UIParent), "glow " .. i) end
    up()
  end
end)

test("an emote slot does the emote and says nothing; a switched-off or missing scene plays nothing", function()
  local ns = loaded()
  local off = scene(ns, "Sleepy", { enabled = false })
  local gone = scene(ns, "Gone")
  truthy(ns.Store.setSlot(1, 2, { kind = "emote", token = "WAVE" }))
  pin(ns, 1, 5, off); pin(ns, 1, 6, gone)
  down(); point(45); up()
  local said = sent()
  eq(#said, 1); eq(said[1].kind, "emote"); eq(said[1].token, "WAVE"); eq(#chats(said), 0)
  down()
  local W = ns.Wheel
  truthy(W.slots[5].frame:GetAlpha() < 1, "a switched-off scene is dimmed")
  eq(W.slots[1].frame:GetAlpha() < 1, true, "an empty slot is dimmed")
  truthy(hasText(W.slots[5].frame, "Sleepy"))
  point(180); up()
  eq(#sent(), 0)
  ns.Store.voice().wheel.pages[1][6] = { kind = "scene", id = 9999 }   -- what an old save could hold
  down(); point(225); tick(0.01)
  truthy(W.slots[6].frame:GetAlpha() < 1, "a missing scene is dimmed")
  up()
  eq(#sent(), 0)
end)

test("wheel emotes respect chat lockdown and only count a usable selection", function()
  local ns = loaded()
  ns.Store.setSlot(1, 1, { kind = "emote", token = "WAVE" })
  down(); point(0)
  WORLD.chatLockdown = true
  up()
  eq(#sent(), 0)
  eq(ns.Store.usage().emotes.WAVE, nil)
  eq(printed()[1], ns.L("KEYS_EMOTE_LOCKED"))
  WORLD.chatLockdown = false
  ns.Wheel.playSlot({ kind = "emote", token = "WAVE" })
  eq(sent()[1].token, "WAVE")
  eq(ns.Store.usage().emotes.WAVE, 1)
end)

test("two downs then one up plays once; up with no down plays nothing; not before the saved data", function()
  local ns = loaded()
  local a = scene(ns, "Greeting")
  pin(ns, 1, 1, a)
  up()
  eq(#sent(), 0)
  down(); point(0); Mummer_Wheel("down"); up()
  eq(#sent(), 1)
  local early = fresh()
  Mummer_Wheel("down"); Mummer_Wheel("up")
  eq(early.Wheel.isOpen(), false); eq(#sent(), 0)
end)

test("the wheel closes on entering or leaving the world and after 15 s, and a later up plays nothing", function()
  local ns = loaded()
  local a = scene(ns, "Greeting")
  pin(ns, 1, 1, a)
  local W = ns.Wheel
  for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD" }) do
    down(); point(0)
    fire(event)
    eq(W.isOpen(), false, event); eq(visible(W.body), false)
    up()
    eq(#sent(), 0, event)
  end
  down(); point(0)
  tick(14)
  truthy(W.isOpen(), "still open at 14 s")
  tick(1)
  eq(W.isOpen(), false, "closed at 15 s"); eq(visible(W.body), false)
  up()
  eq(#sent(), 0)
  -- With no frame drawn meanwhile (the interface hidden), the up itself sees the time is past.
  down(); point(0)
  UIParent:Hide()
  advance(20)
  UIParent:Show()
  up()
  eq(#sent(), 0)
end)

test("an empty page says how to fill it and plays nothing", function()
  local ns = loaded()
  down()
  truthy(hasText(ns.Wheel.hub, ns.L.WHEEL_EMPTY), textOf(ns.Wheel.hub))
  point(0); tick(0.01)
  truthy(hasText(ns.Wheel.hub, ns.L.WHEEL_EMPTY))
  up()
  eq(#sent(), 0)
end)

----------------------------------------------------------------------------------------------------
-- Look and place
----------------------------------------------------------------------------------------------------

test("opened in a screen corner the whole wheel stays on screen", function()
  local ns = loaded()
  for _, at in ipairs({ { 2, 2 }, { 1022, 766 }, { 0, 768 }, { 1024, 0 } }) do
    mouseTo(at[1], at[2])
    Mummer_Wheel("down")
    for i, slot in ipairs(ns.Wheel.slots) do
      truthy(within(slot.frame, UIParent), "slot " .. i .. " at " .. at[1] .. "," .. at[2])
      truthy(within(slot.glow, UIParent), "slot " .. i .. "'s glow at " .. at[1] .. "," .. at[2])
    end
    truthy(within(ns.Wheel.body, UIParent))
    up()
  end
end)

test("the open wheel stays on screen and drops stale tabs when its layout changes", function()
  local ns = loaded()
  local W = ns.Wheel
  mouseTo(2, 2); Mummer_Wheel("down")
  ns.Store.addPage()
  truthy(within(W.body, UIParent), "the page ring grew beyond the screen")
  mouseTo(W.tabs[2]); tick(0.01)
  eq(W.selected(), -2)
  ns.Store.setSetting("wheelPageRing", false)
  truthy(W.selected() >= 0, "the hidden tab is still selected")
  tick(0.35)
  eq(W.page, 1)
  W.close()
end)

test("no slot labels overlap at scale 0.6 and 1.5 in each theme", function()
  local ns = loaded()
  local names = { "Greeting", "A very long scene name that will not fit", "Tavern", "Farewell to the realm",
                  "Mending", "Combat", "Gathering herbs at dawn", "Dance" }
  for i, name in ipairs(names) do pin(ns, 1, i, scene(ns, name)) end
  for _, theme in ipairs(ns.Theme.list()) do
    truthy(ns.Theme.use(theme.name))
    for _, scale in ipairs({ 0.6, 1.5 }) do
      ns.Store.setWheelScale(scale)
      down()
      local slots = ns.Wheel.slots
      eq(ns.Wheel.body:GetScale(), scale)
      for i = 1, 8 do
        truthy(within(slots[i].label, slots[i].frame), theme.name .. " " .. scale .. ": label " .. i .. " in its slot")
        truthy(2 * slots[i].label:GetLineHeight() <= slots[i].label:GetHeight() + 0.01,
          theme.name .. ": two lines of label " .. i .. " fit its slot")
        truthy(within(slots[i].frame, UIParent))
        for j = i + 1, 8 do
          eq(overlap(slots[i].label, slots[j].label), false, theme.name .. " " .. scale .. ": labels " .. i .. " and " .. j)
          eq(overlap(slots[i].frame, slots[j].frame), false, theme.name .. " " .. scale .. ": slots " .. i .. " and " .. j)
        end
        eq(overlap(slots[i].frame, ns.Wheel.hub), false, "slot " .. i .. " clear of the hub")
      end
      up()
    end
  end
end)

test("the frame takes no clicks, sits above the game's windows and polls only while open", function()
  local ns = loaded()
  down()
  local W = ns.Wheel
  eq(W.frame:GetFrameStrata(), "FULLSCREEN_DIALOG")
  for _, f in ipairs(descendants(W.frame, function(o) return o.IsMouseEnabled ~= nil end)) do
    eq(f:IsMouseEnabled(), false, "nothing in the wheel takes a click")
  end
  eq(W.frame:IsMouseEnabled(), false)
  truthy(W.frame:IsMouseWheelEnabled())
  up()
  eq(W.frame:IsShown(), false, "hidden, so its OnUpdate does not run")
end)

----------------------------------------------------------------------------------------------------
-- Suggestions and the hub
----------------------------------------------------------------------------------------------------

test("the wheel picks from one cursor reading per frame", function()
  local ns = loaded()
  down()
  point(90)
  local cursor, reads = GetCursorPosition, 0
  GetCursorPosition = function() reads = reads + 1; return cursor() end
  tick(0.01)
  GetCursorPosition = cursor
  eq(ns.Wheel.selected(), 3)
  eq(reads, 1)
  up()
end)

test("the lit slot follows a new target within 0.2 s and no slot moves", function()
  local ns = loaded()
  local friendly = scene(ns, "Greeting", { tags = { "friendlyTarget" } })
  local hostile = scene(ns, "Threat", { tags = { "hostileTarget" } })
  local plain = scene(ns, "Plain")
  pin(ns, 1, 1, friendly); pin(ns, 1, 5, hostile); pin(ns, 1, 3, plain)
  WORLD.target = { name = "Innkeeper", guid = "Creature-0-2", hostile = false }
  down()
  local W = ns.Wheel
  eq(W.best, 1)
  truthy(visible(W.slots[1].glow), "the best slot glows")
  eq(visible(W.slots[5].glow), false)
  local before = {}
  for i, slot in ipairs(W.slots) do before[i] = { rect(slot.frame) } end
  WORLD.target = { name = "Thug", guid = "Creature-0-3", hostile = true }
  tick(0.2)
  eq(W.best, 5, "re-ranked within 0.2 s")
  truthy(visible(W.slots[5].glow)); eq(visible(W.slots[1].glow), false)
  for i, slot in ipairs(W.slots) do
    local l, b = rect(slot.frame)
    eq(l, before[i][1], "slot " .. i .. " left"); eq(b, before[i][2], "slot " .. i .. " bottom")
  end
  up()
end)

test("let go in the hub between refreshes: the scene the hub showed, not a fresh ranking", function()
  local ns = loaded()
  local friendly = scene(ns, "Greeting", { tags = { "friendlyTarget" } })
  local hostile = scene(ns, "Threat", { tags = { "hostileTarget" } })
  pin(ns, 1, 1, friendly); pin(ns, 1, 5, hostile)
  WORLD.target = { name = "Innkeeper", guid = "Creature-0-2", hostile = false }
  down()
  eq(ns.Wheel.best, 1)
  truthy(hasText(ns.Wheel.hub, "Greeting"), "the hub shows the friendly scene")
  -- The target changes, but no refresh has run yet: the hub still shows Greeting.
  WORLD.target = { name = "Thug", guid = "Creature-0-3", hostile = true }
  up()
  local said = sent()
  eq(#said, 1); eq(said[1].text, "Greeting line", "what the hub showed is what is said")
end)

test("let go in the hub with no suggestion shown: nothing, though one has come up since the draw", function()
  local ns = loaded()
  local friendly = scene(ns, "Greeting", { tags = { "friendlyTarget" } })
  pin(ns, 1, 1, friendly)
  WORLD.target = nil
  down()
  eq(ns.Wheel.best, nil, "nothing suggested at the draw")
  -- A friendly target comes up, but no refresh has run: the hub still shows no suggestion.
  WORLD.target = { name = "Innkeeper", guid = "Creature-0-2", hostile = false }
  up()
  eq(#sent(), 0, "the hub showed nothing, so nothing is said")
end)

test("the hub previews the next line of the scene pointed at, as Speaker.preview has it", function()
  local ns = loaded()
  local a = ns.Store.addScene("Greeting")
  ns.Store.addLine(a.id, "Well met, {target}.")
  ns.Store.addLine(a.id, "Light be with you.")
  pin(ns, 1, 1, a)
  truthy(ns.Store.setSlot(1, 3, { kind = "emote", token = "CHEER" }))
  down(); point(0); tick(0.01)
  local text = ns.Speaker.preview(a, {})
  truthy(text and text ~= "")
  truthy(hasText(ns.Wheel.hub, "Greeting"), textOf(ns.Wheel.hub))
  truthy(hasText(ns.Wheel.hub, ns.L("WHEEL_NEXT", text)), textOf(ns.Wheel.hub))
  point(90); tick(0.01)
  eq(ns.Wheel.selected(), 3)
  eq(hasText(ns.Wheel.hub, "Greeting"), false)
  point(0)
  up()
  eq(sent()[1].text, text, "what was previewed is what is said")
end)

test("played outdoors from the wheel the line goes at once and the scene's cooldown holds", function()
  local ns = loaded()
  local a = scene(ns, "Greeting", { cooldown = 30 })
  pin(ns, 1, 1, a)
  truthy(ns.Client.chatNeedsHardware(), "outdoors")
  down(); point(0); up()
  eq(#sent(), 1); eq(ns.Prime.pending(), false, "nothing waits for a key: the key-up is one")
  down(); point(0); up()
  eq(#sent(), 0, "on cooldown")
  eq(ns.Log.entries()[1].outcome, "cooldown")
  eq(ns.Store.usage().scenes[a.id], 1, "a cooldown does not count as a second play")
  advance(31)
  down(); point(0); up()
  eq(#sent(), 1)
  eq(ns.Log.entries()[1].outcome, "said")
end)

----------------------------------------------------------------------------------------------------
-- Pages
----------------------------------------------------------------------------------------------------

test("the mouse wheel flips pages and wraps, and the page is remembered", function()
  local ns = loaded()
  ns.Store.setSetting("wheelPageRing", false)   -- the page dots, not the ring of tabs
  ns.Store.addPage(); ns.Store.addPage()
  for p = 1, 3 do pin(ns, p, 1, scene(ns, "Page " .. p)) end
  down()
  local W = ns.Wheel
  eq(W.page, 1)
  eq(#W.dots, 3); truthy(visible(W.dots[1]))
  wheel(W.body, -1); eq(W.page, 2)
  truthy(hasText(W.slots[1].frame, "Page 2"))
  wheel(W.slots[3].frame, -1); eq(W.page, 3)
  wheel(W.body, -1); eq(W.page, 1, "wraps to the first")
  wheel(W.body, 1); eq(W.page, 3, "and back to the last")
  point(0); up()
  eq(sent()[1].text, "Page 3 line")
  down()
  eq(W.page, 3, "the last page used")
  up()
end)

test("keys 1 to 9 jump to a page while open, never set or cleared in combat", function()
  local ns = loaded()
  ns.Store.addPage(); ns.Store.addPage()
  for p = 1, 3 do pin(ns, p, 1, scene(ns, "Page " .. p)) end
  local W = ns.Wheel
  eq(next(MOCK.overrides), nil)
  down()
  for n = 1, 9 do
    local o = MOCK.overrides[tostring(n)]
    truthy(o and o.owner == W.frame, "key " .. n)
  end
  truthy(pressKey("2", true)); eq(W.page, 2)
  truthy(pressKey("3", false)); eq(W.page, 2, "a key's up does not click")
  truthy(pressKey("3", true)); eq(W.page, 3)
  pressKey("7", true)
  eq(W.page, 3, "no page 7: stays")
  point(0); up()
  eq(sent()[1].text, "Page 3 line")
  tick(0)
  eq(next(MOCK.overrides), nil, "cleared on the next frame after close")
  -- In combat: paging by the mouse wheel only.
  WORLD.combat = true
  down()
  eq(next(MOCK.overrides), nil)
  wheel(W.body, -1); eq(W.page, 1)
  up()
  WORLD.combat = false
  -- Combat starting while it is open: cleared as combat begins, nothing touched in it.
  down()
  truthy(MOCK.overrides["1"])
  fire("PLAYER_REGEN_DISABLED")
  WORLD.combat = true
  eq(next(MOCK.overrides), nil)
  up()
  WORLD.combat = false
  eq(MOCK.overrideInCombat, nil, "never touched while InCombatLockdown()")
end)

test("lockdown before the combat event defers key cleanup until combat and the key press end", function()
  local ns = loaded()
  ns.Store.addPage()
  down()
  WORLD.combat = true
  fire("PLAYER_REGEN_DISABLED")
  up(); tick(0)
  eq(MOCK.overrideInCombat, nil, "tried to clear protected bindings")
  truthy(not ns.Wheel.keyWatch or not visible(ns.Wheel.keyWatch), "polling during lockdown")
  WORLD.combat, WORLD.keys = false, { ["2"] = true }
  fire("PLAYER_REGEN_ENABLED"); tick(0)
  truthy(MOCK.overrides["2"])
  WORLD.keys = {}
  tick(0)
  eq(next(MOCK.overrides), nil)
end)

test("a wheel bound to a bare number key keeps that key, so it hears its own release", function()
  local ns = loaded()
  ns.Store.addPage()
  WORLD.bindings = { MUMMER_WHEEL = "1" }
  pin(ns, 1, 1, scene(ns, "Greeting"))
  down()
  eq(MOCK.overrides["1"], nil, "the wheel's own key is left to the wheel")
  truthy(MOCK.overrides["2"], "the other number keys still turn pages")
  point(0); up()
  eq(sent()[1].text, "Greeting line")
  tick(0)
  eq(next(MOCK.overrides), nil)
end)

test("a page key held as the wheel closes keeps its override until it is let go", function()
  local ns = loaded()
  ns.Store.addPage()
  local W = ns.Wheel
  down()
  WORLD.keys = { ["2"] = true }
  pressKey("2", true)
  eq(W.page, 2)
  up()
  tick(0); tick(0.01)
  truthy(MOCK.overrides["2"], "kept while 2 is held, so its key-up cannot reach an action button")
  eq(pressKey("2", false), true, "the key-up goes to the wheel's button")
  WORLD.keys = {}
  tick(0.01)
  eq(next(MOCK.overrides), nil, "cleared once no number key is held")
  -- Opened again before the clear: the keys stay bound for the new wheel.
  down(); WORLD.keys = { ["1"] = true }; up()
  down()
  WORLD.keys = {}
  tick(0.01); tick(0.01)
  truthy(MOCK.overrides["1"], "still bound while open")
  up(); tick(0)
  eq(next(MOCK.overrides), nil)
end)

----------------------------------------------------------------------------------------------------
-- Settings
----------------------------------------------------------------------------------------------------

test("the wheel scale is saved within 0.6 to 1.5 and set from the Wheel group", function()
  local ns = loaded({ settings = { wheelScale = 5 } })
  eq(ns.Store.settings().wheelScale, 1.5)
  ns = loaded({ settings = { wheelScale = "big" } })
  eq(ns.Store.settings().wheelScale, 1)
  ns = loaded()
  eq(ns.Store.settings().wheelScale, 1)
  ns.Store.setWheelScale(0.1); eq(ns.Store.settings().wheelScale, 0.6)
  ns.Store.setWheelScale(1)
  truthy(ns.Window.open("settings"))
  local S = ns.SettingsView
  local slider = S.wheel.wheelScale
  truthy(slider)
  eq(slider.min, 0.6); eq(slider.max, 1.5); eq(slider:get(), 1)
  S.reveal(slider.frame)
  mouseTo(slider.thumb); click(slider.frame)
  wheel(slider.frame, 1)
  eq(ns.Store.settings().wheelScale, 1.05)
  ns.Window.close()
  down()
  eq(ns.Wheel.body:GetScale(), 1.05)
  up()
end)

test("opening the wheel puts away an open menu, emote picker or question, and sits above them", function()
  local ns = loaded()
  ns.Store.setSetting("setupDone", true)
  ns.Store.setSetting("newsSeen", ns.News.VERSION)
  local s = scene(ns, "Greeting")
  truthy(ns.Window.showScene(s.id))
  for _, case in ipairs({ "menu", "picker", "confirm" }) do
    if case == "menu" then ns.UI.Menu.open(ns.Window.frame, { { text = "x", onClick = function() error("not this") end } })
    elseif case == "picker" then ns.Pickers.emote(ns.Window.frame, nil, function() error("not this") end)
    else ns.UI.Confirm("Sure?", "Yes", function() error("not this") end) end
    truthy(ns.UI.popupOpen(), case)
    down()
    eq(ns.UI.popupOpen(), false, case .. " put away")
    eq(ns.UI.Menu.isOpen(), false, case); eq(ns.Pickers.isOpen(), false, case)
    truthy(ns.Wheel.frame:GetFrameLevel() > 210, "above the question (200) and its panel")
    up()
  end
end)

test("a scripted scene played from the wheel is logged as said, not as waiting for a key press", function()
  local ns = loaded()
  speakAtOnce(ns)   -- inside an instance: nothing waits for a key
  local story = ns.Store.addScene("Story")
  ns.Store.updateScene(story.id, { script = { { wait = 0, text = "One" }, { wait = 2, text = "Two" } } })
  pin(ns, 1, 1, story)
  down(); point(0); up()
  eq(#sent(), 1)
  local newest = ns.Log.entries()[1]
  truthy(not newest or newest.outcome ~= "primed", "the Activity view says a key press is awaited when none is")
  advance(2)
  eq(sent()[1].text, "Two")
  advance(0)
  newest = ns.Log.entries()[1]
  eq(newest and newest.outcome, "said")
  eq(newest.sceneId, story.id)
  eq(ns.Store.usage().scenes[story.id], 1, "one play for the whole script")
end)

test("Most used skips a locked favorite", function()
  local ns = loaded()
  local story = scene(ns, "Story")
  ns.Store.setSceneKey(1, story.id)
  WORLD.chatLockdown = true
  Mummer_SceneKey(1)
  eq(ns.Log.entries()[1].outcome, "locked")
  eq(ns.Store.usage().scenes[story.id], nil)
end)

test("Most used skips scripts canceled before their first line", function()
  local ns = loaded()
  local story = scene(ns, "Story")
  ns.Store.updateScene(story.id, { script = { { wait = 1, text = "Once upon a time" } } })
  SlashCmdList.MUMMER("Story")
  advance(1)
  truthy(ns.Prime.pending())
  ns.Prime.clear()
  eq(ns.Log.entries()[1].outcome, "expired")
  eq(ns.Store.usage().scenes[story.id], nil)
end)

----------------------------------------------------------------------------------------------------
-- Icons, the ring of pages, a tap that keeps the wheel open
----------------------------------------------------------------------------------------------------

test("a slot shows its own icon, else its scene's, and no icon leaves the label the whole slot", function()
  local ns = loaded()
  local a, b = scene(ns, "Greeting"), scene(ns, "Tavern")
  pin(ns, 1, 1, a); pin(ns, 1, 2, b)
  truthy(ns.Store.updateScene(a.id, { icon = "Interface\\Icons\\Spell_Holy_Heal" }))
  truthy(ns.Store.setSlot(1, 3, { kind = "emote", token = "WAVE", icon = 132485 }))
  down()
  local W = ns.Wheel
  truthy(visible(W.slots[1].icon)); eq(W.slots[1].icon:GetTexture(), "Interface\\Icons\\Spell_Holy_Heal")
  eq(visible(W.slots[2].icon), false, "no icon: none drawn")
  truthy(visible(W.slots[3].icon)); eq(W.slots[3].icon:GetTexture(), 132485)
  up()
  truthy(ns.Store.setSlotIcon(1, 1, "Interface\\Icons\\INV_Misc_Bag_08"))
  down()
  eq(W.slots[1].icon:GetTexture(), "Interface\\Icons\\INV_Misc_Bag_08", "the slot's own icon wins")
  up()
  truthy(ns.Store.setSlotIcon(1, 1, false))
  down(); eq(W.slots[1].icon:GetTexture(), "Interface\\Icons\\Spell_Holy_Heal", "back to the scene's"); up()
  eq(ns.Store.setSlotIcon(1, 5, "Interface\\Icons\\X"), false, "an empty slot takes no icon")
end)

test("with several pages a ring of named tabs turns the page when pointed at for a moment", function()
  local ns = loaded()
  ns.Store.addPage(); ns.Store.addPage()
  for p = 1, 3 do pin(ns, p, 1, scene(ns, "Page " .. p)) end
  truthy(ns.Store.setPageName(3, "Battle"))
  down()
  local W = ns.Wheel
  eq(#W.dots, 0, "the tabs show the pages: no dots")
  truthy(visible(W.tabs[1])); truthy(visible(W.tabs[3])); eq(visible(W.tabs[4]), false)
  truthy(hasText(W.tabs[3], "Battle")); truthy(hasText(W.tabs[2], "2"))
  local x, y = W.tabs[3]:GetCenter()
  local s = W.tabs[3]:GetEffectiveScale()
  mouseTo(x * s, y * s); tick(0.01)
  eq(W.selected(), -3)
  truthy(hasText(W.hub, "Battle"))
  eq(W.page, 1, "not yet")
  tick(0.15)
  ns.Store.setPageName(3, "Battles")
  tick(0.15)
  eq(W.page, 3, "turned after a moment")
  up()
  eq(#sent(), 0, "letting go on a tab plays nothing")
  eq(W.isOpen(), false)
  -- Off: the dots again, and the slots at their old radius.
  ns.Store.setSetting("wheelPageRing", false)
  down()
  eq(visible(W.tabs[1]), false); eq(#W.dots, 3)
  up()
end)

test("a tap leaves the wheel open when chosen: a click plays, right-click or Escape closes", function()
  local ns = loaded()
  local a, b = scene(ns, "Greeting"), scene(ns, "Tavern")
  pin(ns, 1, 1, a); pin(ns, 1, 3, b)
  local W = ns.Wheel
  down(); up()
  eq(W.isOpen(), false, "by default a tap plays the suggestion and closes")
  ns.Store.setSetting("wheelTap", "stay")
  down(); up()
  truthy(W.isOpen()); truthy(W.staying())
  truthy(hasText(W.hub, ns.L.WHEEL_CLICK))
  point(90); tick(0.01)
  click(W.slots[3].frame)
  eq(sent()[1].text, "Tavern line", "the click plays the slot")
  eq(W.isOpen(), false)
  down(); up()
  click(W.body, "RightButton")
  eq(W.isOpen(), false); eq(#sent(), 0)
  down(); up()
  W.frame:Hide()   -- Escape, through UISpecialFrames
  eq(W.isOpen(), false)
  -- The key again chooses what the pointer is on; its release does nothing more.
  down(); up(); point(0); tick(0.01)
  Mummer_Wheel("down"); eq(sent()[1].text, "Greeting line"); up()
  eq(#sent(), 0); eq(W.isOpen(), false)
  -- A held key is no tap: it chooses as before.
  down(); tick(0.5); point(90); up()
  eq(sent()[1].text, "Tavern line"); eq(W.isOpen(), false)
  -- Pointed off the hub and back: no tap either.
  down(); point(90); tick(0.01); mouseTo(CX, CY); tick(0.01); up()
  eq(W.isOpen(), false)
end)

test("a scene name with a pipe is escaped once in the hub", function()
  local ns = loaded()
  local s = scene(ns, "Ale|Mead", { tags = { "friendlyTarget" }, line = "Cheers" })
  pin(ns, 1, 4, s)
  WORLD.target = { name = "Innkeeper", guid = "Creature-0-2", hostile = false }
  down()
  -- What the player reads: escaped once, the pipe shows as one pipe; escaped twice it shows as two.
  truthy(hasText(ns.Wheel.hub, "Ale|Mead"), textOf(ns.Wheel.hub))
  truthy(not hasText(ns.Wheel.hub, "Ale||Mead"), "not escaped twice")
  up()
  WORLD.target = nil
end)

test("the hub's next line shows a pipe in the line as one pipe", function()
  local ns = loaded()
  local s = scene(ns, "Toast", { tags = { "friendlyTarget" }, line = "Ale | mead" })
  pin(ns, 1, 4, s)
  WORLD.target = { name = "Innkeeper", guid = "Creature-0-2", hostile = false }
  down()
  truthy(hasText(ns.Wheel.hub, "Ale | mead"), textOf(ns.Wheel.hub))
  up()
  WORLD.target = nil
end)

test("the wheel animates without moving targets or delaying a release", function()
  local ns = loaded()
  pin(ns, 1, 3, scene(ns, "Toast"))
  down()
  local W = ns.Wheel
  local x, y = W.slots[3].frame:GetCenter()
  truthy(W.art.frame:GetScript("OnUpdate"))
  truthy(visible(W.slots[1].empty)); eq(visible(W.slots[3].empty), false)
  point(90); tick(0.03)
  eq(W.art.active, 3)
  local xx, yy = W.slots[3].frame:GetCenter()
  eq(xx, x); eq(yy, y)
  up()
  eq(sent()[1].text, "Toast line")
  eq(W.art.frame:GetScript("OnUpdate"), nil)
  down(); tick(0.5)
  eq(W.art.frame:GetScript("OnUpdate"), nil)
  up()
  ns.Store.setSetting("reduceMotion", true)
  down(); point(90); tick(0.02)
  eq(W.art.frame:GetScript("OnUpdate"), nil)
  eq(W.art.active, 3)
  up()
end)
