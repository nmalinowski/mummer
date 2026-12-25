-- The Activity and Settings views.
local test = guardedTest   -- every test here also fails on an error the guard caught and printed

local SMALL = { settings = { window = { w = 720, h = 460, scale = 1 } } }

local function loaded(db, opts)
  opts = opts or {}
  local ns = fresh(opts.premades)
  ns.Store.load(db or {}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  return ns
end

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

local function menuTexts(ns)
  local out = {}
  for i, item in ipairs(ns.UI.Menu.popup(1).list.items) do out[i] = item.text end
  return out
end

local function chooseInMenu(ns, text)
  local row = menuRow(ns.UI.Menu.popup(1).list, text)
  truthy(row, "the menu offers " .. text)
  click(row)
end

local function choose(ns, dropdown, text)
  click(dropdown.frame)
  chooseInMenu(ns, text)
end

local function has(list, value)
  for _, v in ipairs(list) do if v == value then return true end end
  return false
end

local function shownRows(list)
  local out = {}
  for _, row in ipairs(list.rows) do if visible(row) and row.item then out[#out + 1] = row end end
  table.sort(out, function(a, b) return a.index < b.index end)
  return out
end

local function activity(ns)
  truthy(ns.Window.open("activity"))
  eq(ns.Window.current(), "activity")
  return ns.ActivityView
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

----------------------------------------------------------------------------------------------------
-- Log.clear and the Activity view
----------------------------------------------------------------------------------------------------

test("Log.clear empties the log and announces it", function()
  local ns = loaded()
  local scene = ns.Store.addScene("Greeting")
  ns.Log.add({ outcome = "said", sceneId = scene.id, text = "Hi" })
  local cleared = 0
  ns.Bus.on("log.cleared", function() cleared = cleared + 1 end)
  ns.Log.clear()
  eq(#ns.Log.entries(), 0); eq(ns.Log.latestFor(scene.id), nil); eq(cleared, 1)
  ns.Log.add({ outcome = "said", sceneId = scene.id, text = "Again" })
  eq(#ns.Log.entries(), 1); eq(ns.Log.entries()[1].text, "Again")
end)

test("the activity shows entries newest first with the time, the scene and what happened", function()
  local ns = loaded()
  local a, b = ns.Store.addScene("Greeting"), ns.Store.addScene("Tavern")
  ns.Log.add({ outcome = "said", sceneId = a.id, text = "Well met." })
  advance(65)
  ns.Log.add({ outcome = "chance", sceneId = b.id, roll = 80, chance = 40 })
  local A = activity(ns)
  local rows = shownRows(A.list)
  eq(#rows, 2)
  eq(rows[1].item.outcome, "chance"); eq(rows[2].item.outcome, "said")
  truthy(findText(rows[1], date("%H:%M:%S", rows[1].item.wall)), textOf(rows[1]))
  truthy(findText(rows[1].scene, "Tavern")); truthy(findText(rows[2].scene, "Greeting"))
  truthy(findText(rows[1], ns.Log.describe(rows[1].item)), textOf(rows[1]))
  truthy(findText(rows[2], "Well met."))
  truthy(within(rows[1].desc, A.frame), "the text stays inside the view")
end)

test("the filter shows all, only what was said, or only what was not", function()
  local ns = loaded()
  local a = ns.Store.addScene("Greeting")
  ns.Log.add({ outcome = "said", sceneId = a.id, text = "One" })
  ns.Log.add({ outcome = "cooldown", sceneId = a.id, wait = 20, momentId = 1 })
  ns.Log.add({ outcome = "said", sceneId = a.id, text = "Two" })
  local A = activity(ns)
  eq(#A.list.items, 3)
  choose(ns, A.filter, ns.L.ACTIVITY_FILTER_SAID)
  eq(#A.list.items, 2); eq(A.list.items[1].text, "Two"); eq(A.list.items[2].text, "One")
  choose(ns, A.filter, ns.L.ACTIVITY_FILTER_NOT_SAID)
  eq(#A.list.items, 1); eq(A.list.items[1].outcome, "cooldown")
  choose(ns, A.filter, ns.L.ACTIVITY_FILTER_ALL)
  eq(#A.list.items, 3)
end)

test("a filter that hides every entry says so, and All says nothing has happened yet", function()
  local ns = loaded()
  local a = ns.Store.addScene("Greeting")
  ns.Log.add({ outcome = "cooldown", sceneId = a.id, wait = 20, momentId = 1 })
  local A = activity(ns)
  choose(ns, A.filter, ns.L.ACTIVITY_FILTER_SAID)
  eq(#A.list.items, 0)
  truthy(visible(A.list.emptyLabel.frame))
  truthy(findText(A.frame, ns.L.ACTIVITY_EMPTY_FILTER))
  eq(findText(A.frame, ns.L.ACTIVITY_EMPTY), nil, "not that nothing has happened")
  choose(ns, A.filter, ns.L.ACTIVITY_FILTER_ALL)
  eq(#A.list.items, 1); eq(visible(A.list.emptyLabel.frame), false)
  click(A.clear.frame)
  truthy(findText(A.frame, ns.L.ACTIVITY_EMPTY), "with All, an empty log has not happened yet")
  eq(findText(A.frame, ns.L.ACTIVITY_EMPTY_FILTER), nil)
end)

test("a scene name or line with a \"|\" is drawn as typed in the activity's description", function()
  local ns = loaded()
  local a = ns.Store.addScene("Red|cffff0000Alert")
  ns.Log.add({ outcome = "said", sceneId = a.id, text = "Pay 5|r gold" })
  local A = activity(ns)
  local rows = shownRows(A.list)
  truthy(findText(rows[1].desc, "Red|cffff0000Alert"), textOf(rows[1]))
  truthy(findText(rows[1].desc, "Pay 5|r gold"), textOf(rows[1]))
end)

test("a collapsed entry shows how many times it happened", function()
  local ns = loaded()
  ns.Log.add({ outcome = "muted", momentId = 7 })
  ns.Log.add({ outcome = "muted", momentId = 7 })
  ns.Log.add({ outcome = "muted", momentId = 7 })
  local A = activity(ns)
  eq(#A.list.items, 1)
  local row = shownRows(A.list)[1]
  truthy(findText(row, ns.L("ACTIVITY_COUNT", 3)), textOf(row))
  eq(findText(row, ns.L("LOG_COUNT", 3)), nil, "the count is said once")
  -- One more while the view is open: the row follows.
  ns.Log.add({ outcome = "muted", momentId = 7 })
  truthy(findText(shownRows(A.list)[1], ns.L("ACTIVITY_COUNT", 4)))
end)

test("a row used again for a longer scene name grows to show it", function()
  local ns = loaded()
  local id = assert(ns.Store.addScene("Hi")).id
  ns.Log.add({ outcome = "said", sceneId = id, text = "hello" })
  truthy(ns.Window.open("activity"))
  local row = ns.ActivityView.list.rows[1]
  local short = row.scene:GetWidth()
  ns.Store.updateScene(id, { name = "Tavern talk" })
  ns.ActivityView.refresh()
  truthy(row.scene:GetWidth() > short, "the scene's button is wider")
  truthy(not row.sceneText:IsTruncated(), "and the name is not cut")
end)

test("Most used names a scene that went away in words from the locale", function()
  local ns = loaded()
  local id = assert(ns.Store.addScene("Toast")).id
  ns.Store.countUse("scene", id)
  local scene = ns.Store.scene
  ns.Store.scene = function() return nil end   -- gone between the count and the menu's drawing
  local items = ns.ActivityView.mostUsedItems()
  ns.Store.scene = scene
  eq(items[2].text, ns.L("ACTIVITY_USED_ROW", ns.L.ACTIVITY_USED_GONE, 1))
end)

test("clicking a scene's name opens that scene", function()
  local ns = loaded()
  local a, b = ns.Store.addScene("Greeting"), ns.Store.addScene("Tavern")
  ns.Store.addLine(b.id, "Ale!")
  ns.Log.add({ outcome = "said", sceneId = b.id, text = "Ale!" })
  ns.Log.add({ outcome = "muted", momentId = 3 })
  local A = activity(ns)
  local rows = shownRows(A.list)
  eq(visible(rows[1].scene), false, "an entry with no scene has no name to click")
  click(rows[2].scene)
  eq(ns.Window.current(), "scene"); eq(ns.ScenePage.sceneId(), b.id)
  eq(ns.Sidebar.selected(), b.id)
  truthy(a)
end)

test("Clear empties the log and the view", function()
  local ns = loaded()
  local a = ns.Store.addScene("Greeting")
  ns.Log.add({ outcome = "said", sceneId = a.id, text = "One" })
  local A = activity(ns)
  click(A.clear.frame)
  eq(#ns.Log.entries(), 0); eq(#A.list.items, 0)
  truthy(visible(A.list.emptyLabel.frame)); truthy(findText(A.frame, ns.L.ACTIVITY_EMPTY))
end)

test("new entries come in at the top without moving a view scrolled down", function()
  local ns = loaded(SMALL)
  local a = ns.Store.addScene("Greeting")
  for i = 1, 60 do ns.Log.add({ outcome = "said", sceneId = a.id, text = "Line " .. i }) end
  local A = activity(ns)
  eq(shownRows(A.list)[1].item.text, "Line 60")
  -- At the top the newest shows at once.
  ns.Log.add({ outcome = "said", sceneId = a.id, text = "Line 61" })
  eq(shownRows(A.list)[1].item.text, "Line 61")
  -- Scrolled down, what is in view stays in view.
  for _ = 1, 3 do wheel(A.list.frame, -1) end
  local first = shownRows(A.list)[1].item
  truthy(first.text ~= "Line 61")
  ns.Log.add({ outcome = "said", sceneId = a.id, text = "Line 62" })
  ns.Log.add({ outcome = "chance", sceneId = a.id, roll = 90, chance = 10 })
  eq(shownRows(A.list)[1].item, first, "the view did not move")
  eq(A.list.items[1].outcome, "chance")
end)

----------------------------------------------------------------------------------------------------
-- Settings: how often I speak
----------------------------------------------------------------------------------------------------

test("choosing Chatty sets the pacing and the table shows Chatty's numbers", function()
  local ns = loaded()
  local S = settings(ns, "pacing")
  local asked = {}
  local real = ns.Pacing.set
  ns.Pacing.set = function(name) asked[#asked + 1] = name; return real(name) end
  click(S.pacing.options.chatty.frame)
  ns.Pacing.set = real
  eq(asked[1], "chatty"); eq(ns.Pacing.current(), "chatty")
  eq(S.pacing.cells.spell.value:GetText(), "40% / 45 s")
  truthy(visible(S.pacing.cells.spell.value))
  truthy(findText(S.pacing.cells.spell.name, ns.L.FAMILY_spell))
  eq(S.pacing.options.chatty.selected, true); eq(S.pacing.options.moderate.selected, false)
  -- Quiet from anywhere else (a slash command) shows too.
  ns.Pacing.set("quiet")
  eq(S.pacing.cells.spell.value:GetText(), "15% / 180 s")
  -- Custom has no table: every moment keeps its own.
  click(S.pacing.options.custom.frame)
  eq(ns.Pacing.current(), "custom")
  eq(visible(S.pacing.cells.spell.value), false)
  truthy(findText(S.groups.pacing.frame, ns.L.PACING_TABLE_CUSTOM))
end)

test("the chatter rate shows under a preset and custom has a slider for its own", function()
  local ns = loaded()
  local S = settings(ns, "pacing")
  ns.Pacing.set("quiet")
  eq(S.pacing.cells.global.value:GetText(), "1.2 lines/min")
  truthy(findText(S.groups.pacing.frame, ns.L.FAMILY_global))
  eq(S.pacing.globalSlider.frame:IsShown(), false, "no slider under a preset: the rate is the preset's")
  click(S.pacing.options.custom.frame)
  eq(S.pacing.globalSlider.frame:IsShown(), true)
  eq(S.pacing.globalSlider.min, 0); eq(S.pacing.globalSlider.max, 100)
  eq(S.pacing.globalSlider:get(), 100, "custom starts with the fastest refill")
  reveal(S, S.pacing.globalSlider.frame)
  mouseTo(S.pacing.globalSlider.thumb); click(S.pacing.globalSlider.frame)
  for _ = 1, 4 do wheel(S.pacing.globalSlider.frame, -1) end
  eq(S.pacing.globalSlider:get(), 96, "one step a turn")
  S.pacing.globalSlider:set(63)
  for _ = 1, 3 do wheel(S.pacing.globalSlider.frame, -1) end
  eq(S.pacing.globalSlider:get(), 60)
  eq(ns.Store.settings().globalChance, 60)
  truthy(math.abs(ns.Pacing.earnRate() - 0.036) < 1e-9, "60% of the fastest refill")
  ns.Pacing.setChatterRate(30)
  eq(S.pacing.globalSlider:get(), 30, "a value set from elsewhere shows")
  ns.Pacing.set("chatty")
  eq(S.pacing.globalSlider.frame:IsShown(), false)
  eq(S.pacing.cells.global.value:GetText(), "6.0 lines/min")
end)

test("the chatter budget is explained under every preset; the slider's sentence only under Custom", function()
  local ns = loaded()
  local S = settings(ns, "pacing")
  local P = S.pacing
  for _, name in ipairs({ "quiet", "moderate", "chatty" }) do
    ns.Pacing.set(name)
    truthy(visible(P.globalWhy.frame), name .. " explains the budget")
    truthy(findText(S.groups.pacing.frame, ns.L.PACING_GLOBAL_WHY), name)
    eq(visible(P.globalCustom.frame), false, name .. " has no slider to explain")
    truthy(P.globalWhy.frame:GetTop() <= P.cells.global.value:GetBottom(), name .. ": the explanation is under the table")
    for _, family in ipairs({ "spell", "milestone", "global" }) do
      eq(overlap(P.globalWhy.frame, P.cells[family].name), false, name .. ": clear of " .. family)
    end
    eq(overlap(P.globalWhy.frame, P.mute.frame), false, name .. ": clear of Mute all")
  end
  ns.Pacing.set("quiet");    eq(P.cells.global.value:GetText(), ns.L("PACING_RATE", 1.2))
  ns.Pacing.set("moderate"); eq(P.cells.global.value:GetText(), ns.L("PACING_RATE", 3.0))
  ns.Pacing.set("chatty");   eq(P.cells.global.value:GetText(), ns.L("PACING_RATE", 6.0))
  click(P.options.custom.frame)
  truthy(visible(P.globalWhy.frame)); truthy(visible(P.globalCustom.frame))
  truthy(findText(S.groups.pacing.frame, ns.L.PACING_GLOBAL_CUSTOM))
  eq(overlap(P.globalWhy.frame, P.globalCustom.frame), false)
  eq(overlap(P.globalWhy.frame, P.globalSlider.frame), false)
  eq(overlap(P.globalCustom.frame, P.mute.frame), false)
end)

test("Mute all switches the saved muted setting", function()
  local ns = loaded()
  local S = settings(ns, "pacing")
  reveal(S, S.pacing.mute.frame)
  click(S.pacing.mute.frame)
  eq(ns.Store.settings().muted, true)
  click(S.pacing.mute.frame)
  eq(ns.Store.settings().muted, false)
  ns.Store.setMuted(true)
  eq(S.pacing.mute:get(), true, "follows a mute from elsewhere")
end)

----------------------------------------------------------------------------------------------------
-- Settings: in character
----------------------------------------------------------------------------------------------------

test("the in character switch goes out and back in", function()
  local ns = loaded()
  local S = settings(ns)
  S.show("incharacter")
  eq(S.ic.check:get(), true)
  click(S.ic.check.frame)
  eq(ns.Persona.isIC(), false)
  click(S.ic.check.frame)
  eq(ns.Persona.isIC(), true)
  truthy(findText(S.groups.incharacter.frame, ns.L.SETTINGS_MRP_OPTIONAL), "without MyRolePlay it says what it adds")
end)

test("with MyRolePlay each profile is linked to a voice from a dropdown", function()
  MOCK.globals = { mrpSaved = { SelectedProfile = "Default", Profiles = { Default = {}, Knight = {} } },
                   msp = { my = { FC = "2" }, char = {} } }
  local ns = loaded()
  fire("PLAYER_LOGIN")
  local other = ns.Store.newVoice("Bard")
  local S = settings(ns)
  S.show("incharacter")
  eq(findText(S.groups.incharacter.frame, ns.L.SETTINGS_MRP_OPTIONAL), nil)
  local rows = S.ic.profiles
  eq(#rows, 2)
  eq(rows[1].profile, "Default"); eq(rows[2].profile, "Knight")
  reveal(S, rows[2].frame)   -- the page scrolls; bring the row into view as a player would
  truthy(findText(rows[2].frame, "Knight"))
  eq(rows[2].dropdown.label:GetText(), ns.L.SETTINGS_NOT_LINKED)
  choose(ns, rows[2].dropdown, "Bard")
  eq(ns.Store.voiceForProfile("Knight"), other.key)
  eq(ns.Store.voice().key ~= other.key, true, "linking another profile does not switch voices")
  choose(ns, S.ic.profiles[2].dropdown, ns.L.SETTINGS_NOT_LINKED)
  eq(ns.Store.voiceForProfile("Knight"), nil)
end)

test("with Total RP 3 (even beside MyRolePlay) its profiles are the ones linked to voices", function()
  local function trp3Profile(name)
    return { profileName = name, player = { characteristics = { FN = "Aria", MI = {} }, character = { RP = 1 } } }
  end
  local current = trp3Profile("Default")
  MOCK.globals = {
    TRP3_API = { profile = {
      getPlayerCurrentProfile = function() return current end,
      getProfiles = function() return { a = current, b = trp3Profile("Knight") } end,
    } },
    mrpSaved = { SelectedProfile = "Default", Profiles = { Default = {}, Rogue = {} } },
    msp = { my = { FC = "2" }, char = {} },
  }
  local ns = loaded()
  fire("PLAYER_LOGIN")
  local other = ns.Store.newVoice("Bard")
  local S = settings(ns)
  S.show("incharacter")
  truthy(findText(S.groups.incharacter.frame, ns.L.SETTINGS_TRP3_PROFILES), "the Total RP 3 intro shows")
  eq(findText(S.groups.incharacter.frame, ns.L.SETTINGS_MRP_OPTIONAL), nil)
  local rows = S.ic.profiles
  eq(#rows, 2)
  eq(rows[1].profile, "Default"); eq(rows[2].profile, "Knight")
  eq(findText(S.groups.incharacter.frame, "Rogue"), nil, "MyRolePlay's profiles are not shown")
  reveal(S, rows[2].frame)   -- the page scrolls; bring the row into view as a player would
  choose(ns, rows[2].dropdown, "Bard")
  eq(ns.Store.voiceForProfile("Knight"), other.key)
end)

test("opened from a paused sidebar the page shows In character, and Carry on lets moments speak", function()
  local ns = loaded(SMALL)
  for i = 1, 6 do ns.Store.newVoice("Voice " .. i) end
  ns.Moments.setPaused(true)
  ns.Window.open()
  click(ns.Sidebar.status)
  eq(ns.Window.current(), "settings")
  local S = ns.SettingsView
  eq(S.tab, "voice", "the Voice group is brought to the front")
  eq(S.scroll:GetVerticalScroll(), 0, "no scrolling: the tab brought it to the top")
  truthy(visible(S.groups.incharacter.heading.frame), "the In character heading is in view")
  truthy(visible(S.ic.carryOn.frame))
  click(S.ic.carryOn.frame)
  eq(ns.Moments.paused(), false)
  eq(visible(S.ic.carryOn.frame), false)
end)

----------------------------------------------------------------------------------------------------
-- Settings: voices
----------------------------------------------------------------------------------------------------

local function voiceRow(S, name)
  for _, row in ipairs(S.voices.rows) do
    if row.frame:IsShown() and row.voiceName == name then return row end
  end
  return nil
end

test("a voice is used, renamed, duplicated and deleted from its row", function()
  local ns = loaded()
  local first = ns.Store.voice()
  local bard = ns.Store.newVoice("Bard")
  local S = settings(ns)
  local row = voiceRow(S, "Bard")
  truthy(row)
  reveal(S, row.frame)
  click(row.use.frame)
  eq(ns.Store.voice().key, bard.key)
  row = voiceRow(S, "Bard")
  eq(row.use.enabled, false, "the voice in use cannot be used again")
  -- Rename.
  click(row.rename.frame)
  truthy(visible(row.edit.frame)); eq(focused(), row.edit.edit)
  typeInto(row.edit.edit, first.name)
  press("ENTER")
  truthy(findText(S.voices.error.frame, ns.L.VOICE_NAME_TAKEN), "a taken name is refused")
  typeInto(row.edit.edit, "Minstrel")
  press("ENTER")
  eq(ns.Store.voices()[1].name == "Minstrel" or ns.Store.voices()[2].name == "Minstrel", true)
  eq(bard.name, "Minstrel")
  row = voiceRow(S, "Minstrel")
  truthy(row); eq(visible(row.edit.frame), false)
  -- Duplicate.
  local before = #ns.Store.voices()
  click(row.duplicate.frame)
  eq(#ns.Store.voices(), before + 1)
  -- Delete another voice: asked first.
  local firstRow = voiceRow(S, first.name)
  reveal(S, firstRow.frame)
  click(firstRow.delete.frame)
  truthy(ns.Store.voices()[before + 1], "nothing deleted before the answer")
  local dialog = S.lastConfirm
  truthy(dialog and visible(dialog.frame))
  click(dialog.yes.frame)
  eq(#ns.Store.voices(), before)
  for _, v in ipairs(ns.Store.voices()) do truthy(v.key ~= first.key) end
end)

test("the voice in use cannot be deleted: its Delete is off and says why", function()
  local ns = loaded()
  local bard = ns.Store.newVoice("Bard")
  local active = ns.Store.voice()
  local S = settings(ns)
  local row = voiceRow(S, active.name)
  reveal(S, row.frame)
  eq(row.delete.enabled, false, "Delete is off for the voice in use")
  local asked = 0
  local real = ns.Store.deleteVoice
  ns.Store.deleteVoice = function(key) asked = asked + 1; return real(key) end
  eq(pcall(click, row.delete.frame), false, "it cannot be clicked")
  ns.Store.deleteVoice = real
  eq(asked, 0); eq(S.lastConfirm, nil)
  row.delete.frame:GetScript("OnEnter")(row.delete.frame)
  eq(GameTooltip.lines[1] and GameTooltip.lines[1].text, ns.L.VOICE_IN_USE, "its tooltip says why")
  row.delete.frame:GetScript("OnLeave")(row.delete.frame)
  local other = voiceRow(S, "Bard")
  eq(other.delete.enabled, true, "another voice's Delete is on")
  -- Using the other voice turns the first one's Delete on and the new one's off.
  reveal(S, other.frame)
  click(other.use.frame)
  eq(ns.Store.voice().key, bard.key)
  eq(voiceRow(S, active.name).delete.enabled, true)
  eq(voiceRow(S, "Bard").delete.enabled, false)
end)

test("the chatter rate is shown through the locale", function()
  local ns = loaded()
  local S = settings(ns)
  ns.Pacing.set("quiet")
  eq(S.pacing.cells.global.value:GetText(), ns.L("PACING_RATE", ns.Pacing.earnRate() * 60 / ns.Pacing.cost("normal")))
end)

test("the mute wording says moments are silenced and the wheel and /mum still speak", function()
  local ns = loaded()
  for _, key in ipairs({ "SETTINGS_MUTE_TIP", "SLASH_MUTED", "STATUS_TIP_MUTED" }) do
    local text = ns.L[key]
    truthy(text:find("[Mm]oments"), key .. " names moments")
    truthy(text:find("wheel", 1, true) and text:find("/mum", 1, true), key .. " says the wheel and /mum still speak")
    eq(text:find("[Nn]othing will be said") or text:find("[Ss]ay nothing at all") or text:find("nothing is said"), nil,
      key .. " no longer says nothing at all is said")
  end
end)

test("+ New voice adds one and starts renaming it", function()
  local ns = loaded()
  local S = settings(ns)
  local before = #ns.Store.voices()
  reveal(S, S.voices.add.frame)
  click(S.voices.add.frame)
  eq(#ns.Store.voices(), before + 1)
  local row = voiceRow(S, ns.L.VOICE_NEW_NAME)
  truthy(row and visible(row.edit.frame)); eq(focused(), row.edit.edit)
end)

test("the voice's own words are saved from their boxes", function()
  local ns = loaded()
  local S = settings(ns)
  reveal(S, S.voices.fallback.frame)
  typeInto(S.voices.fallback.edit, "stranger")
  press("ENTER")
  eq(ns.Store.voice().fallbackTarget, "stranger")
  reveal(S, S.voices.honorific.frame)
  typeInto(S.voices.honorific.edit, "traveller")
  press("ENTER")
  eq(ns.Store.voice().neutralHonorific, "traveller")
  typeInto(S.voices.honorific.edit, "   ")
  press("ENTER")
  eq(ns.Store.voice().neutralHonorific, "traveller", "an empty word is refused")
  eq(S.voices.honorific:get(), "traveller", "and the box shows what is kept")
end)

test("the class scenes check installs and removes the set", function()
  local ns = fresh(true)
  ns.Store.load({}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  for _, set in ipairs(ns.Data.Classes.enUS.WARRIOR) do MOCK.WORLD.spells[set.spell] = { name = "Spell" .. set.spell } end
  truthy(ns.Premades.classAvailable())
  local S = settings(ns)
  local check = S.voices.classes
  truthy(check.frame:IsShown())
  eq(check:get(), false)
  reveal(S, check.frame)
  click(check.frame)
  eq(ns.Premades.hasClassSet(), true); eq(check:get(), true)
  click(check.frame)
  eq(ns.Premades.hasClassSet(), false); eq(check:get(), false)
end)

test("the Dialect tab builds a dictionary with words, sounds and copy, and previews it", function()
  local ns = loaded()
  truthy(ns.Window.open("dialect"))
  eq(ns.Window.current(), "dialect")
  local V = ns.DialectView
  click(V.addButton.frame)
  eq(#ns.Store.voice().dialectWords, 1, "a word row was added")
  local row = V.list.rows[1]
  truthy(row and row:IsShown())
  typeInto(row.from.edit, "hello")
  typeInto(row.to.edit, "howzit")
  local voice = ns.Store.voice()
  eq(voice.dialectWords[1].to, "howzit", "the rule is saved as it is typed")
  eq(voice.dialect, "custom", "the first word chooses the player's own dialect")
  eq(voice.dialectCustomName, ns.L.SETTINGS_DIALECT_DEFAULT_NAME, "and gives it a name")
  typeInto(V.previewIn.edit, "Hello there.")
  eq(textOf(V.previewOut.frame), "Howzit there.")

  click(V.soundsTab.frame)
  click(V.addButton.frame)
  local sound = V.list.rows[1]
  truthy(sound and sound:IsShown())
  typeInto(sound.from.edit, "th")
  typeInto(sound.to.edit, "d")
  eq(ns.Store.voice().dialectSounds[1].from, "th")
  eq(textOf(V.previewOut.frame), "Howzit dere.", "letter sounds apply to the words that are left")

  local before = #ns.Store.voice().dialectSounds
  V.copyFrom("troll")
  truthy(#ns.Store.voice().dialectSounds > before, "a built-in's sounds are copied in as a starting point")

  click(V.wordsTab.frame)
  typeInto(V.filter.edit, "hello")
  -- The player's own "hello" only: Troll's is left out of the copy, as the player has one.
  eq(#V.list.items, 1, "the search narrows the list")
  eq(V.list.items[1].to, "howzit")
end)

test("copying a built-in dialect copies its words and its letter sounds, and speaks as it does", function()
  local ns = loaded()
  truthy(ns.Window.open("dialect"))
  local V = ns.DialectView
  eq(V.tab, "words")
  V.copyFrom("troll")
  local voice = ns.Store.voice()
  truthy(#voice.dialectWords > 200, "the words are copied")
  truthy(#voice.dialectSounds > 0, "and the letter sounds with them, from the words tab too")
  ns.random = function() return 1 end
  for _, line in ipairs({ "Hand me every candle and the sand, brother.", "Somewhere over the river, never." }) do
    eq(ns.Dialect.apply(line, "custom", "", 100, voice.dialectWords, voice.dialectSounds),
      ns.Dialect.apply(line, "troll"), "the copy speaks as the built-in: " .. line)
  end
end)

-- The visible Dialect row showing saved rule index.
local function dialectRow(V, index)
  for _, row in ipairs(V.list.rows) do
    if row:IsShown() and row.item and row.item.index == index then return row end
  end
end

-- The player's next key: it reaches the box only while the box still has the keyboard focus.
local function nextKey(edit, char)
  if focused() == edit then typeKeys(edit, char) end
end

local function dialectWords(ns, rules)
  ns.Store.updateVoice(ns.Store.voice().key, { dialectWords = rules })
  ns.DialectView.rebuild()
end

test("Dialect: removing another rule while typing never sends the typing into a different rule", function()
  local ns = loaded()
  truthy(ns.Window.open("dialect"))
  local V = ns.DialectView
  dialectWords(ns, { { from = "one", to = "1" }, { from = "two", to = "2" }, { from = "three", to = "3" }, { from = "four", to = "4" } })
  local row = dialectRow(V, 3)
  typeInto(row.from.edit, "thre")
  click(dialectRow(V, 1).del.frame)   -- a click on a button keeps an edit box's focus in the game
  truthy(focused() ~= row.from.edit, "the box lets the focus go")
  nextKey(row.from.edit, "e")
  local w = ns.Store.voice().dialectWords
  eq(#w, 3); eq(w[2].from, "thre"); eq(w[3].from, "four", "the rule that moved up is untouched")
  eq(row.from:get(), w[row.item.index].from, "the row shows the rule it holds")
end)

test("Dialect: editing a rule out of the search lets the focus go rather than type into the next rule", function()
  local ns = loaded()
  truthy(ns.Window.open("dialect"))
  local V = ns.DialectView
  dialectWords(ns, { { from = "hello", to = "howzit" }, { from = "hey", to = "oi" } })
  typeInto(V.filter.edit, "he")
  local row = dialectRow(V, 1)
  typeInto(row.from.edit, "xello")
  nextKey(row.from.edit, "w")
  local w = ns.Store.voice().dialectWords
  eq(w[1].from, "xello"); eq(w[2].from, "hey", "rule two is untouched")
  eq(row.from:get(), "hey", "the reused row shows its new rule")
end)

test("Dialect: scrolling while typing lets the focus go and every row shows its own rule", function()
  local ns = loaded()
  truthy(ns.Window.open("dialect"))
  local V = ns.DialectView
  local rules = {}
  for i = 1, 40 do rules[i] = { from = "word" .. i, to = "x" .. i } end
  dialectWords(ns, rules)
  local row = dialectRow(V, 1)
  typeInto(row.from.edit, "word1a")
  wheel(V.list.frame, -1)
  truthy(row.item.index ~= 1, "the row was reused for another rule")
  nextKey(row.from.edit, "b")
  local w = ns.Store.voice().dialectWords
  eq(w[1].from, "word1a")
  eq(row.from:get(), w[row.item.index].from, "the reused row shows its new rule")
  eq(w[row.item.index].from, "word" .. row.item.index, "and that rule is untouched")
end)

test("Dialect: switching lists or voices while typing lets the focus go", function()
  local ns = loaded()
  truthy(ns.Window.open("dialect"))
  local V = ns.DialectView
  ns.Store.updateVoice(ns.Store.voice().key, { dialectSounds = { { from = "th", to = "d" } } })
  dialectWords(ns, { { from = "hello", to = "howzit" } })
  local row = dialectRow(V, 1)
  typeInto(row.to.edit, "hiya")
  click(V.soundsTab.frame)
  truthy(focused() ~= row.to.edit, "a tab switch lets the focus go")
  nextKey(row.to.edit, "!")
  eq(ns.Store.voice().dialectSounds[1].to, "d", "nothing is typed into the sounds list")
  eq(row.to:get(), "d", "the row shows the sound rule")
  click(V.wordsTab.frame)
  typeInto(row.to.edit, "hiya")
  local second = ns.Store.newVoice("Second")
  ns.Store.updateVoice(second.key, { dialectWords = { { from = "bye", to = "laters" } } })
  ns.Store.useVoice(second.key)
  nextKey(row.to.edit, "!")
  eq(row.to:get(), "laters", "the row shows the other voice's rule")
  eq(ns.Store.voice().dialectWords[1].to, "laters", "the other voice's rule is untouched")
  truthy(focused() ~= row.to.edit, "choosing another voice lets the focus go")
end)

test("Dialect: copying a built-in twice, or pasting a word already there, adds no second rule for it", function()
  local ns = loaded()
  truthy(ns.Window.open("dialect"))
  local V = ns.DialectView
  V.copyFrom("troll")
  local words, sounds = #ns.Store.voice().dialectWords, #ns.Store.voice().dialectSounds
  V.copyFrom("troll")
  eq(#ns.Store.voice().dialectWords, words, "no word twice")
  eq(#ns.Store.voice().dialectSounds, sounds, "no sound twice")
  click(V.pasteButton.frame)
  typeInto(V.paste.area.edit, "Hello = hey you\nzorp = blorp\nzorp = again\nZORP = shout")
  click(V.paste.add.frame)
  local w = ns.Store.voice().dialectWords
  eq(#w, words + 1, "only the new word is added, once")
  eq(w[#w].from, "zorp"); eq(w[#w].to, "blorp")
end)

test("Dialect: a full list says so when a rule is added, copied or pasted", function()
  local ns = loaded()
  truthy(ns.Window.open("dialect"))
  local V = ns.DialectView
  local max = ns.Schema.MAX_RULES
  local full = ns.L("DIALECT_FULL", max)
  local rules = {}
  for i = 1, max - 1 do rules[i] = { from = "w" .. i, to = "x" } end
  dialectWords(ns, rules)
  click(V.addButton.frame)
  eq(#ns.Store.voice().dialectWords, max, "the last place is taken")
  truthy(textOf(V.hint.frame) ~= full, "nothing to say yet")
  click(V.addButton.frame)
  eq(#ns.Store.voice().dialectWords, max)
  eq(textOf(V.hint.frame), full, "a full list says so")

  dialectWords(ns, { { from = "a", to = "b" } })
  V.copyFrom("troll")
  truthy(textOf(V.hint.frame) ~= full, "the notice goes once there is room again")
  rules = {}
  for i = 1, max - 2 do rules[i] = { from = "w" .. i, to = "x" } end
  dialectWords(ns, rules)
  V.copyFrom("troll")
  eq(#ns.Store.voice().dialectWords, max, "a copy fills the list to the top")
  eq(textOf(V.hint.frame), full)

  dialectWords(ns, rules)
  click(V.pasteButton.frame)
  typeInto(V.paste.area.edit, "one = 1\ntwo = 2\nthree = 3")
  click(V.paste.add.frame)
  local w = ns.Store.voice().dialectWords
  eq(#w, max); eq(w[max].from, "two")
  eq(textOf(V.hint.frame), full)
  click(V.soundsTab.frame); click(V.wordsTab.frame)
  truthy(textOf(V.hint.frame) ~= full, "the notice goes with another list")
  click(V.pasteButton.frame)
  typeInto(V.paste.area.edit, "four = 4")
  click(V.paste.add.frame)
  eq(#ns.Store.voice().dialectWords, max)
  eq(textOf(V.hint.frame), full, "a paste into a full list says so")
  click(dialectRow(V, 1).del.frame)
  truthy(textOf(V.hint.frame) ~= full, "a removal makes room")
end)

test("the Speech dialect list still names the player's own dialect when its name is cleared", function()
  local ns = loaded()
  truthy(ns.Window.open("dialect"))
  local V = ns.DialectView
  V.copyFrom("dwarf")
  eq(ns.Store.voice().dialect, "custom")
  typeInto(V.name.edit, "")
  eq(ns.Store.voice().dialectCustomName, "")
  eq(ns.Store.voice().dialect, "custom", "the dialect is still spoken")
  local S = settings(ns)
  eq(S.voices.dialect.label:GetText(), ns.L.DIALECT_custom, "the list shows it, not a blank")
end)

----------------------------------------------------------------------------------------------------
-- Settings: outdoors, look, share, about
----------------------------------------------------------------------------------------------------

test("Speaking outdoors explains the wait and always shows its options, with no wait check", function()
  local ns = loaded()
  local S = settings(ns)
  local O = S.outdoors
  eq(O.outdoorWait, nil)
  eq(O.wait.frame:IsShown(), true); eq(O.speakKey.frame:IsShown(), true); eq(O.binding.frame:IsShown(), true)
  reveal(S, O.why.frame)
  truthy(findText(S.groups.outdoors.frame, ns.L.SETTINGS_OUTDOORS_WHY))
end)

test("the wait slider is held to 1 to 120 seconds and saves", function()
  local ns = loaded()
  local S = settings(ns)
  local slider = S.outdoors.wait
  eq(slider.min, 1); eq(slider.max, 120); eq(slider:get(), 20)
  reveal(S, slider.frame)
  mouseTo(slider.thumb); click(slider.frame)   -- in use: the wheel is the slider's, not the page's
  for _ = 1, 3 do wheel(slider.frame, 1) end
  eq(slider:get(), 23, "one second a turn")
  slider:set(117)   -- near the top, then past it: each turn costs a full layout in the mocks
  for _ = 1, 6 do wheel(slider.frame, 1) end
  eq(slider:get(), 120); eq(ns.Store.settings().primeExpiry, 120)
  slider:set(4)
  for _ = 1, 6 do wheel(slider.frame, -1) end
  eq(slider:get(), 1); eq(ns.Store.settings().primeExpiry, 1)
  eq(ns.Store.setPrimeExpiry(99), true); eq(ns.Store.settings().primeExpiry, 99)
  eq(ns.Store.setPrimeExpiry(600), true); eq(ns.Store.settings().primeExpiry, 120)
  eq(ns.Store.setPrimeExpiry(0), true); eq(ns.Store.settings().primeExpiry, 1)
  eq(ns.Store.setPrimeExpiry("x"), false)
end)

test("the Speak key check saves and the binding is shown", function()
  local ns = loaded()
  MOCK.WORLD.bindings = { MUMMER_SPEAK = "SHIFT-F" }
  local S = settings(ns)
  reveal(S, S.outdoors.binding.frame)
  truthy(findText(S.groups.outdoors.frame, ns.L("SETTINGS_SPEAK_BOUND", "SHIFT-F")))
  reveal(S, S.outdoors.speakKey.frame)
  click(S.outdoors.speakKey.frame)
  eq(ns.Store.settings().speakKey, true)
  MOCK.WORLD.bindings = {}
  ns.Window.open("activity"); ns.Window.open("settings")
  reveal(S, S.outdoors.binding.frame)
  truthy(findText(S.groups.outdoors.frame, ns.L.SETTINGS_SPEAK_UNBOUND))
end)

local function themeCard(S, value)
  for _, entry in ipairs(S.look.themeCards) do if entry.value == value then return entry.card end end
end

test("the theme cards switch the theme at once and offer EllesmereUI only when it is there", function()
  local ns = loaded()
  local S = settings(ns)
  eq(S.look.themeCards[1].value, "auto", "Automatic is the first card")
  truthy(themeCard(S, "modern")); eq(themeCard(S, "ellesmere"), nil)
  eq(themeCard(S, "auto"):get(), true, "the saved choice is the selected card")
  reveal(S, themeCard(S, "modern").frame)
  click(themeCard(S, "modern").frame)
  eq(ns.Theme.current(), "modern"); eq(ns.Store.settings().theme, "modern")
  eq(themeCard(S, "modern"):get(), true); eq(themeCard(S, "auto"):get(), false)
  local r, g, b = S.groups.pacing.heading.fontString:GetTextColor()
  local mr, mg, mb = ns.Theme.color("accent")
  eq(string.format("%.3f,%.3f,%.3f", r, g, b), string.format("%.3f,%.3f,%.3f", mr, mg, mb), "the page repainted")
  -- With EllesmereUI's skin there.
  MOCK.ellesmere = { enabled = true }
  local ns2 = loaded()
  fire("PLAYER_LOGIN")
  local S2 = settings(ns2)
  truthy(themeCard(S2, "ellesmere"), "the EllesmereUI card is offered")
  reveal(S2, themeCard(S2, "ellesmere").frame)
  click(themeCard(S2, "ellesmere").frame)
  eq(ns2.Store.settings().theme, "ellesmere")
end)

test("the scale slider changes the window's scale and saves it", function()
  local ns = loaded()
  local S = settings(ns)
  local slider = S.look.scale
  eq(slider.min, 0.6); eq(slider.max, 1.5); eq(slider:get(), 1)
  reveal(S, slider.frame)
  mouseTo(slider.thumb); click(slider.frame)
  wheel(slider.frame, 1)
  eq(ns.Window.frame:GetScale(), 1.05); eq(ns.Store.settings().window.scale, 1.05)
end)

test("the minimap check hides and shows the button; Export and Import go to the window's dialogs", function()
  local ns = loaded()
  local S = settings(ns)
  reveal(S, S.look.minimap.frame)
  eq(S.look.minimap:get(), true)
  click(S.look.minimap.frame)
  eq(ns.Store.settings().minimapHidden, true)
  eq(MummerMinimapButton:IsShown(), false)
  click(S.look.minimap.frame)
  eq(ns.Store.settings().minimapHidden, false)
  local got = {}
  ns.Bus.on("ui.export", function(text) got[#got + 1] = { "export", text } end)
  ns.Bus.on("ui.import", function() got[#got + 1] = { "import" } end)
  reveal(S, S.share.export.frame)
  click(S.share.export.frame)
  truthy(visible(ns.Transfer.export.frame), "the export dialog")
  eq(ns.Window.current(), "settings", "over Settings, still where it was")
  ns.Transfer.export:dismiss()
  click(S.share.import.frame)
  truthy(visible(ns.Transfer.import.frame), "the import dialog")
  eq(got[1][1], "export"); eq(type(got[1][2]), "string"); eq(got[2][1], "import")
end)

test("every switch in Settings is a toggle, the dialect channels and class scenes included", function()
  local ns = loaded()
  local S = settings(ns)
  local function isToggle(widget) return widget and widget.track ~= nil and widget.knob ~= nil end
  truthy(isToggle(S.ic.check), "in character")
  truthy(isToggle(S.voices.personalityProfile), "personality from the profile")
  for key, widget in pairs(S.voices.dialectChecks) do truthy(isToggle(widget), "dialect channel " .. key) end
  truthy(isToggle(S.voices.classes), "class scenes")
  truthy(isToggle(S.pacing.mute), "mute")
end)

test("picking a Settings tab glides its pill there instead of the layout settling it at once", function()
  local ns = loaded(SMALL)
  local S = settings(ns)
  local about
  for _, segment in ipairs(S.tabs.segments) do if segment.value == "about" then about = segment end end
  truthy(about)
  local before = rect(S.tabs.pill)
  click(about.frame)
  eq(S.tabs:get(), "about")
  eq(rect(S.tabs.pill), before, "the pill is still leaving the first tab; only its run of motion moves it")
  advance(0.3)
  truthy(rect(S.tabs.pill) > before, "and the glide arrives on the tab picked")
end)

test("the favourite keys sit two to a row at a wide window, and the wheel tap is a segmented pick", function()
  local ns = loaded()   -- the default window is wide enough for two columns
  local S = settings(ns)
  local rows = S.favourites.rows
  eq(#rows, 10)
  local _, top1 = rect(rows[1].pick.frame)
  local _, top2 = rect(rows[2].pick.frame)
  local _, top3 = rect(rows[3].pick.frame)
  eq(top2, top1, "the second slot shares the first row")
  truthy(top3 < top1, "the third slot starts the next row")
  local tap = S.wheel.wheelTap
  eq(tap:get(), "play")
  reveal(S, tap.frame)
  click(tap.segments[2].frame)
  eq(ns.Store.settings().wheelTap, "stay"); eq(tap:get(), "stay")
end)

test("About shows the version from the TOC, on a client without C_AddOns too", function()
  local ns = loaded()
  local S = settings(ns)
  reveal(S, S.about.roadmap.frame)
  truthy(findText(S.groups.about.frame, ns.L("ABOUT_VERSION", "dev")), "unpackaged: dev")
  eq(findText(S.groups.about.frame, "SpeakEasy"), nil)
  truthy(findText(S.groups.about.frame, ns.L.ABOUT_ROADMAP))
  MOCK.flavor = "era"; MOCK.missingApis = { C_AddOns = true }
  local ns2 = loaded()
  eq(ns2.Client.addonMetadata("Mummer", "Version"), "@project-version@")
  eq(ns2.Client.addonVersion(), "dev")
  MOCK.flavor = "retail"; MOCK.missingApis = nil
end)

----------------------------------------------------------------------------------------------------
-- Layout
----------------------------------------------------------------------------------------------------

test("at the smallest window in each theme every tab's groups fit the page, nothing overlaps, and the page scrolls", function()
  local ns = loaded(SMALL)
  ns.Store.newVoice("A voice with a rather long name indeed")
  ns.Log.add({ outcome = "said", text = "Hi" })
  local S = settings(ns)
  local Aview
  for _, theme in ipairs(ns.Theme.list()) do
    truthy(ns.Theme.use(theme.name))
    for _, tab in ipairs(S.TABS) do
      S.selectTab(tab.name)
      local _, _, pageW = rect(S.scroll)
      local last
      for _, name in ipairs(tab.groups) do
        local g = S.groups[name]
        local l, _, w = rect(g.frame)
        local pl = rect(S.scroll)
        truthy(l >= pl - 0.01 and l + w <= pl + pageW + 0.01, theme.name .. ": " .. name .. " fits the page width")
        for i, a in ipairs(g.items) do
          truthy(within(a, g.frame), theme.name .. ": " .. name .. " item " .. i .. " inside its group")
          for j = i + 1, #g.items do
            eq(overlap(a, g.items[j]), false, theme.name .. ": " .. name .. " items " .. i .. " and " .. j)
          end
        end
        if last then eq(overlap(last.frame, g.frame), false, theme.name .. ": " .. name .. " below the one before") end
        last = g
      end
    end
    S.selectTab("places")
    eq(visible(S.groups.about.heading.frame), false, theme.name .. ": About waits on its own tab")
    S.selectTab("keys")
    for _ = 1, 100 do wheel(S.scroll, -1) end
    truthy(S.scroll:GetVerticalScroll() > 0)
    truthy(visible(S.groups.troubleshooting.heading.frame), theme.name .. ": scrolled to the end")
    S.selectTab("about")
    truthy(visible(S.groups.about.heading.frame), theme.name .. ": About shows on its tab")
    Aview = Aview or activity(ns)
    local rows = shownRows(Aview.list)
    for _, row in ipairs(rows) do
      truthy(within(row.desc, Aview.frame), theme.name .. ": activity text inside")
      eq(overlap(row.time, row.desc), false); eq(overlap(row.desc, row.count), false)
    end
    settings(ns)
  end
  eq(#printed(), 0)
end)

----------------------------------------------------------------------------------------------------
-- Settings sliders, the binding text, and refreshes that redo nothing
----------------------------------------------------------------------------------------------------

test("the wheel over a settings slider scrolls the page unless the slider is in use", function()
  local ns = loaded(SMALL)
  local S = settings(ns)
  local slider = S.outdoors.wait
  reveal(S, slider.frame)
  local before = S.scroll:GetVerticalScroll()
  wheel(slider.frame, -1)
  eq(slider:get(), 20, "the value stays"); truthy(S.scroll:GetVerticalScroll() > before, "the page scrolled")
  reveal(S, slider.frame)
  mouseTo(slider.thumb); click(slider.frame)
  wheel(slider.frame, 1)
  eq(slider:get(), 21); eq(ns.Store.settings().primeExpiry, 21)
  advance(3)
  local at = S.scroll:GetVerticalScroll()
  wheel(slider.frame, 1)
  eq(slider:get(), 21); truthy(S.scroll:GetVerticalScroll() < at, "the page scrolled up")
end)

test("a scale drag that ends by the view going away, or by a release heard late, is saved", function()
  local ns = loaded()
  local S = settings(ns)
  local slider = S.look.scale
  reveal(S, slider.frame)
  local l, _, w = rect(slider.track)
  -- Held and dragged to the far right, then the view is left with the button still down.
  mouseTo(slider.thumb)
  MOCK.mouseDown = true
  slider.frame:GetScript("OnMouseDown")(slider.frame, "LeftButton")
  local _, y = GetCursorPosition()
  mouseTo(l + w + 500, y)
  tick(0.01)
  eq(ns.Window.frame:GetScale(), 1, "the size waits for the drag to end")
  ns.Window.open("activity")
  MOCK.mouseDown = false
  eq(ns.Store.settings().window.scale, 1.5); eq(ns.Window.frame:GetScale(), 1.5)
  S = settings(ns)
  eq(slider:get(), 1.5, "the slider matches on reopening")
  -- The release missed: the next frame finds the button up.
  reveal(S, slider.frame)
  mouseTo(slider.thumb)
  MOCK.mouseDown = true
  slider.frame:GetScript("OnMouseDown")(slider.frame, "LeftButton")
  mouseTo(l - 500, y)
  tick(0.01)
  MOCK.mouseDown = false
  tick(0.01)
  eq(ns.Store.settings().window.scale, 0.6); eq(slider:get(), 0.6)
end)

test("the binding text follows a key bound while Settings is open", function()
  local ns = loaded()
  local S = settings(ns)
  reveal(S, S.outdoors.binding.frame)
  truthy(findText(S.groups.outdoors.frame, ns.L.SETTINGS_SPEAK_UNBOUND))
  MOCK.WORLD.bindings = { MUMMER_SPEAK = "F5" }
  fire("UPDATE_BINDINGS")
  truthy(findText(S.groups.outdoors.frame, ns.L("SETTINGS_SPEAK_BOUND", "F5")), textOf(S.groups.outdoors.frame))
end)

test("refreshing Settings wraps nothing anew, and the activity asks Log.describe for no count", function()
  local ns = loaded()
  local S = settings(ns)
  local wraps = 0
  local real = ns.Guard.wrap
  ns.Guard.wrap = function(...) wraps = wraps + 1; return real(...) end
  S.refresh()
  ns.Guard.wrap = real
  eq(wraps, 0)
  ns.Log.add({ outcome = "muted", momentId = 7 })
  ns.Log.add({ outcome = "muted", momentId = 7 })
  local entry = ns.Log.entries()[1]
  eq(entry.count, 2)
  truthy(ns.Log.describe(entry):find(ns.L("LOG_COUNT", 2), 1, true))
  eq(ns.Log.describe(entry, 1):find(ns.L("LOG_COUNT", 2), 1, true), nil, "a count given is used")
  local asked = {}
  local describe = ns.Log.describe
  ns.Log.describe = function(e, count) asked[#asked + 1] = count; return describe(e, count) end
  activity(ns)
  ns.Log.describe = describe
  truthy(#asked > 0)
  for _, count in ipairs(asked) do eq(count, 1) end
end)

-- Every part of every group inside its group and clear of the others.
local function noOverlaps(S, label)
  for _, name in ipairs(S.order) do
    local g = S.groups[name]
    if g.frame:IsShown() then
    for i, a in ipairs(g.items) do
      truthy(within(a, g.frame), label .. ": " .. name .. " item " .. i .. " inside its group")
      for j = i + 1, #g.items do
        eq(overlap(a, g.items[j]), false, label .. ": " .. name .. " items " .. i .. " and " .. j)
      end
    end
    end
  end
end

test("Settings lays out with every optional part showing, a narrow voice row, and at scale 0.6 and 1.5", function()
  MOCK.globals = { mrpSaved = { SelectedProfile = "Default", Profiles = { Default = {}, Knight = {} } },
                   msp = { my = { FC = "2" }, char = {} } }
  local ns = loaded(SMALL)
  fire("PLAYER_LOGIN")
  ns.Store.newVoice("Bard")
  ns.Moments.setPaused(true)
  local S = settings(ns)
  S.show("incharacter")
  eq(#S.ic.profiles, 2); truthy(S.ic.paused.frame:IsShown(), "the paused banner")
  local bard = voiceRow(S, "Bard")
  reveal(S, bard.frame)
  click(bard.rename.frame)
  truthy(bard.edit.frame:IsShown(), "a row being renamed")
  typeInto(bard.edit.edit, ns.Store.voice().name)   -- a taken name: the voice error shows
  press("ENTER")
  truthy(bard.edit.frame:IsShown(), "still being renamed")
  truthy(S.voices.error.frame:IsShown(), "the voice error")
  noOverlaps(S, "all parts")
  -- A row too narrow for its buttons beside the name puts them under it.
  local g = S.groups.voices
  local narrow = 240
  g.frame:SetWidth(narrow)
  g.frame:SetHeight(g.layout(narrow))
  local under = false
  for _, row in ipairs(S.voices.rows) do
    if row.frame:IsShown() and row.frame:GetHeight() > ns.Theme.metric("row") then under = true end
  end
  truthy(under, "the buttons went under the name")
  for i, a in ipairs(g.items) do
    truthy(within(a, g.frame), "narrow: item " .. i .. " inside")
    for j = i + 1, #g.items do eq(overlap(a, g.items[j]), false, "narrow: items " .. i .. " and " .. j) end
  end
  for _, row in ipairs(S.voices.rows) do
    if row.frame:IsShown() then
      for _, b in ipairs(row.buttons) do truthy(within(b.frame, row.frame), "narrow: a button inside its row") end
    end
  end
  S.layout()
  for _, scale in ipairs({ 0.6, 1.5 }) do
    ns.Window.setScale(scale)
    S.layout()
    noOverlaps(S, "scale " .. scale)
  end
end)

test("a word typed for one voice is not saved to another that MyRolePlay switched to meanwhile", function()
  local mrp = { SelectedProfile = "Default", Profiles = { Default = {}, Knight = {} } }
  MOCK.globals = { mrpSaved = mrp, msp = { my = { NA = "Aria" }, char = {} } }
  local ns = fresh()
  speakAtOnce(ns)
  fire("ADDON_LOADED", "Mummer")
  fire("PLAYER_LOGIN")
  local a = ns.Store.voice()
  local b = ns.Store.newVoice("Knightly")
  ns.Store.linkProfile(a.key, "Default")
  ns.Store.linkProfile(b.key, "Knight")
  advance(1.1)
  truthy(ns.Window.open("settings", "voices"))
  local S = ns.SettingsView
  local cases = {
    { box = S.voices.honorific, field = "neutralHonorific", leave = function() press("ENTER") end },
    { box = S.voices.tongueName, field = "tongueName", leave = function() press("ENTER") end },
    { box = S.voices.fallback, field = "fallbackTarget", leave = function() S.voices.fallback.edit:ClearFocus() end },
  }
  for _, case in ipairs(cases) do
    mrp.SelectedProfile = "Default"
    advance(1.1)
    eq(ns.Store.voice().key, a.key)
    local wordA, wordB = a[case.field], b[case.field]
    S.reveal(case.box.frame)
    typeInto(case.box.edit, "comrade")
    mrp.SelectedProfile = "Knight"
    advance(1.1)
    eq(ns.Store.voice().key, b.key, "MyRolePlay switched the voice")
    case.leave()
    eq(a[case.field], wordA, case.field .. ": not saved to the voice it was typed for, which is no longer in use")
    eq(b[case.field], wordB, case.field .. ": nor to the voice now in use")
    eq(case.box:get(), wordB, case.field .. ": the box shows the word of the voice in use")
  end
  -- Typed again with the new voice in use, it is that voice's word.
  typeInto(S.voices.honorific.edit, "comrade")
  press("ENTER")
  eq(b.neutralHonorific, "comrade")
end)

test("a damaged tongue code shows an error immediately and importing does not enable speech", function()
  local ns = loaded()
  local S = settings(ns, "voices")
  local widgets = S.voices
  reveal(S, widgets.tongueCode.frame)
  typeInto(widgets.tongueCode.edit, "!MUMT1:broken:0000")
  press("ENTER")
  truthy(widgets.tongueNotice.frame:IsShown())
  typeInto(widgets.tongueCode.edit, ns.ShareCode.tongueCode("Old", { "alpha" }))
  press("ENTER")
  eq(ns.Store.voice().tongueName, "Old")
  eq(ns.Store.voice().tongueOn, false)
  eq(widgets.tongueNotice.frame:IsShown(), false)
end)

test("the whisper check reflects opt-in even on a voice with no saved channel choices", function()
  local ns = loaded()
  local S = settings(ns, "voices")
  local checks = S.voices.dialectChecks
  eq(checks.whisper:get(), false)
  ns.Store.updateVoice(ns.Store.voice().key, { dialectChannels = {} })
  eq(checks.whisper:get(), false); eq(checks.guild:get(), true)
  reveal(S, checks.whisper.frame)
  click(checks.whisper.frame)
  eq(ns.Store.voice().dialectChannels.whisper, true)
  click(checks.whisper.frame)
  eq(ns.Store.voice().dialectChannels.whisper, false)
  eq(checks.whisper:get(), false)
end)

test("a tongue code waiting for Enter cannot replace another voice's tongue", function()
  local ns = loaded()
  local second = ns.Store.newVoice("Second")
  ns.Store.updateVoice(second.key, { tongueName = "Keep", tongueWords = { "abc" } })
  local S = settings(ns, "voices")
  local code = S.voices.tongueCode
  reveal(S, code.frame)
  typeInto(code.edit, ns.ShareCode.tongueCode("Old", { "alpha" }))
  ns.Store.useVoice(second.key)
  if focused() == code.edit then press("ENTER") end
  eq(second.tongueName, "Keep"); eq(second.tongueWords[1], "abc")
  eq(code:get(), "")
  eq(S.voices.tongueNotice.frame:IsShown(), false)
end)

for _, page in ipairs({ "dialect", "tongue" }) do
  test(page .. ": switching voice closes an unfinished paste and resets the search", function()
    local ns = loaded()
    local second = ns.Store.newVoice("Second")
    local rules = { { from = "hello", to = "oy" } }
    ns.Store.updateVoice(second.key, { tongueRules = rules, dialectWords = rules })
    ns.Window.open(page)
    local view = page == "dialect" and ns.DialectView or ns.TongueView
    typeInto(view.filter.edit, "abc")
    click(view.pasteButton.frame)
    typeInto(view.paste.area.edit, "abc = xyz")
    ns.Store.useVoice(second.key)
    eq(view.paste.frame:IsShown(), false)
    eq(view.paste.area:get(), "")
    truthy(focused() ~= view.paste.area.edit)
    eq(view.filter:get(), ""); eq(#view.list.items, 1)
  end)

  test(page .. ": search distinguishes no matches from an empty dictionary", function()
    local ns = loaded()
    local rules = { { from = "hello", to = "oy" } }
    ns.Store.updateVoice(ns.Store.voice().key, { tongueRules = rules, dialectWords = rules })
    ns.Window.open(page)
    local view = page == "dialect" and ns.DialectView or ns.TongueView
    typeInto(view.filter.edit, "[missing]")
    eq(textOf(view.list.emptyLabel.frame), ns.L.RULE_NO_MATCH)
    typeInto(view.filter.edit, "OY")
    eq(#view.list.items, 1); eq(view.list.items[1].from, "hello")
  end)

  test(page .. ": Share explains when a dictionary cannot fit in a code", function()
    local ns = loaded()
    local rules = {}
    for i = 1, 100 do rules[i] = { from = "word" .. i, to = string.rep("a", 80) } end
    ns.Store.updateVoice(ns.Store.voice().key, { tongueName = "Old", tongueRules = rules, dialectWords = rules })
    ns.Window.open(page)
    local view = page == "dialect" and ns.DialectView or ns.TongueView
    click(view.shareButton.frame)
    eq(view.paste.frame:IsShown(), false)
    eq(textOf(view.hint.frame), ns.L.SHARE_TOO_BIG)
  end)
end
