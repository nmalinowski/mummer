-- Icons, action bar buttons, the waiting line card, the minimap menu, favorite scene keys, the lore
-- journal, RP Currently, Most used, first-run setup and What's new.
local test = guardedTest   -- every test here also fails on an error the guard caught and printed

local EMOTES = { EMOTE1_TOKEN = "WAVE", EMOTE1_CMD1 = "/wave", EMOTE3_TOKEN = "BOW", EMOTE3_CMD1 = "/bow" }

local function loaded(db)
  MOCK.globals = EMOTES
  local ns = fresh()
  ns.Store.load(db or {}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  return ns
end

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

----------------------------------------------------------------------------------------------------
-- Icons
----------------------------------------------------------------------------------------------------

test("the icon picker: a slot's menu opens it, a click sets the icon, No icon clears it, a typed name is taken", function()
  local ns = loaded()
  local toast = assert(ns.Store.addScene("Toast")).id
  ns.Store.setSlot(1, 1, { kind = "scene", id = toast })
  truthy(ns.Window.open("wheel"))
  local V = ns.WheelView
  click(V.slots[1].frame)
  chooseInMenu(ns, ns.L.WHEELVIEW_ICON)
  truthy(ns.IconPicker.isOpen(), "the picker is up")
  local P = ns.IconPicker.popup()
  local first = P.cells[1]
  truthy(visible(first), "icons show")
  local icon = first.icon
  click(first)
  truthy(not ns.IconPicker.isOpen(), "a choice closes it")
  eq(ns.Store.voice().wheel.pages[1][1].icon, icon)
  truthy(visible(V.slots[1].icon), "the slot shows its icon")
  eq(V.slots[1].icon:GetTexture(), icon)

  -- A swap keeps each slot's icon with it.
  ns.Store.setSlot(1, 2, false)
  click(V.slots[1].frame)
  chooseInMenu(ns, ns.L.WHEELVIEW_ICON)
  typeInto(P.filter.edit, "Spell_Holy_Heal")
  press("ENTER")
  eq(ns.Store.voice().wheel.pages[1][1].icon, "Interface\\Icons\\Spell_Holy_Heal")

  click(V.slots[1].frame)
  chooseInMenu(ns, ns.L.WHEELVIEW_ICON)
  click(P.none.frame)
  eq(ns.Store.voice().wheel.pages[1][1].icon, nil)
  truthy(not visible(V.slots[1].icon))

  -- A scene's own icon shows on its slot when the slot has none.
  ns.Store.updateScene(toast, { icon = "Interface\\Icons\\INV_Drink_05" })
  eq(V.slots[1].icon:GetTexture(), "Interface\\Icons\\INV_Drink_05")
end)

test("the icon picker filters by name, turns pages and closes on Escape without a call", function()
  local ns = loaded()
  local called = 0
  ns.IconPicker.open(nil, nil, function() called = called + 1 end)
  local P = ns.IconPicker.popup()
  local all = #P.items
  truthy(all > 0)
  typeInto(P.filter.edit, "herb")
  truthy(#P.items >= 1 and #P.items < all, "the filter narrows the icons")
  for _, v in ipairs(P.items) do truthy(v:lower():find("herb", 1, true)) end
  typeInto(P.filter.edit, "nothing-is-called-this")
  truthy(visible(P.empty), "no match says so")
  press("ESCAPE")
  truthy(not ns.IconPicker.isOpen())
  eq(called, 0)
end)

test("the icon picker takes a typed name only when the game has that icon, and prefers an exact match", function()
  local ns = loaded()
  _G.GetMacroIcons = function(list)   -- the game's list, by path name
    for _, name in ipairs({ "INV_Misc_QuestionMark", "Spell_Holy_Heal02", "Spell_Holy_Heal", "Spell_Holy_HealAll" }) do
      list[#list + 1] = name
    end
  end
  MOCK.WORLD.files = { ["interface\\icons\\spell_holy_heal"] = 135913, ["interface\\icons\\inv_unlisted_01"] = 4000,
                       ["interface\\icons\\inv_hashed"] = -12 }
  local got
  local function enter(text)
    got = nil
    ns.IconPicker.open(nil, nil, function(icon) got = icon end)
    typeInto(ns.IconPicker.popup().filter.edit, text)
    press("ENTER")
  end
  enter("heal")   -- three listed icons hold it, and the game has no icon called just that
  eq(got, "Interface\\Icons\\Spell_Holy_Heal02", "the first match is taken, not a made-up path")
  enter("spell_holy_heal")
  eq(got, "Interface\\Icons\\Spell_Holy_Heal", "of three matches, the one with that very name")
  enter("INV_Unlisted_01")   -- not in the list, but the game has it
  eq(got, "Interface\\Icons\\INV_Unlisted_01")

  local P = ns.IconPicker.popup()
  for _, unknown in ipairs({ "Not_An_Icon_At_All", "INV_Hashed" }) do
    enter(unknown)
    eq(got, nil, unknown .. " is not taken")
    truthy(ns.IconPicker.isOpen(), "the picker stays up")
    truthy(visible(P.empty), "and says nothing matches")
    eq(focused(), P.filter.edit, "the filter keeps the typing")
    press("ESCAPE")
  end

  _G.GetFileIDFromPath = nil   -- a client that cannot check: a typed name is taken as before
  enter("Not_An_Icon_At_All")
  eq(got, "Interface\\Icons\\Not_An_Icon_At_All")
  _G.GetMacroIcons = nil
end)

test("the wheel outside the emote or icon picker goes nowhere, so the camera does not zoom", function()
  local ns = loaded()
  ns.Pickers.emote(nil, nil, function() end)
  local catcher = ns.Pickers.popup().catcher
  eq(wheel(catcher, 1), catcher)
  truthy(ns.Pickers.isOpen(), "and the picker stays up")
  ns.Pickers.close()
  ns.IconPicker.open(nil, nil, function() end)
  catcher = ns.IconPicker.popup().catcher
  eq(wheel(catcher, -1), catcher)
  truthy(ns.IconPicker.isOpen())
  ns.IconPicker.close()
  eq(#printed(), 0)
end)

test("a wheel page's name is typed in the editor and saved for the ring of pages", function()
  local ns = loaded()
  truthy(ns.Window.open("wheel"))
  local V = ns.WheelView
  typeInto(V.pageName.edit, "Tavern")
  eq(ns.Store.pageName(1), "Tavern")
  ns.Store.addPage()
  eq(ns.Store.pageName(2), nil)
end)

----------------------------------------------------------------------------------------------------
-- Action bar buttons
----------------------------------------------------------------------------------------------------

local function macroGame()
  local game = { macros = {}, picked = {} }
  _G.MAX_CHARACTER_MACROS = 2
  -- The character macros come after the account-wide ones, at MAX_ACCOUNT_MACROS + 1; none here.
  _G.MAX_ACCOUNT_MACROS = 0
  _G.GetNumMacros = function() return 0, #game.macros end
  _G.GetMacroIndexByName = function(name)
    for i, m in ipairs(game.macros) do if m.name == name then return i end end
    return 0
  end
  _G.GetMacroInfo = function(i) local m = game.macros[i] if m then return m.name, m.icon, m.body end end
  _G.CreateMacro = function(name, icon, body, perChar)
    game.macros[#game.macros + 1] = { name = name, icon = icon, body = body, perChar = perChar }
    return #game.macros
  end
  _G.EditMacro = function(i, name, icon, body)
    game.macros[i] = { name = name, icon = icon, body = body, perChar = game.macros[i].perChar }
    return i
  end
  _G.PickupMacro = function(i) game.picked[#game.picked + 1] = i end
  return game
end

test("a scene's action bar button: made once per character, kept up to date, put on the cursor", function()
  local ns = loaded()
  local game = macroGame()
  local scene = assert(ns.Store.addScene("Toast"))
  truthy(ns.Macro.pickUp(scene.id))
  eq(#game.macros, 1)
  eq(game.macros[1].name, "Toast"); eq(game.macros[1].body, "/mum Toast"); eq(game.macros[1].perChar, true)
  eq(game.picked[1], 1)
  ns.Store.updateScene(scene.id, { icon = "Interface\\Icons\\INV_Drink_05" })
  truthy(ns.Macro.pickUp(scene.id))
  eq(#game.macros, 1, "the same macro, updated")
  eq(game.macros[1].icon, "Interface\\Icons\\INV_Drink_05")

  -- A macro of the player's own with the same name is never changed.
  game.macros[1].body = "/cast Something"
  local ok, err = ns.Macro.pickUp(scene.id)
  eq(ok, nil); truthy(err:find("Toast", 1, true))
  eq(game.macros[1].body, "/cast Something")

  -- Full macros and combat say so.
  local other = assert(ns.Store.addScene("Bow low"))
  game.macros[2] = { name = "x", body = "" }
  ok, err = ns.Macro.pickUp(other.id)
  eq(ok, nil); eq(err, ns.L.MACRO_FULL)
  game.macros[2] = nil
  MOCK.WORLD.combat = true
  ok, err = ns.Macro.pickUp(other.id)
  eq(ok, nil); eq(err, ns.L.MACRO_COMBAT)
  MOCK.WORLD.combat = false
end)

test("renaming a scene renames its action bar button, so the button still plays it", function()
  local ns = loaded()
  local game = macroGame()
  local scene = assert(ns.Store.addScene("Toast"))
  truthy(ns.Macro.pickUp(scene.id))
  truthy(ns.Store.updateScene(scene.id, { name = "Raise a glass" }))
  eq(#game.macros, 1)
  eq(game.macros[1].name, "Raise a glass"); eq(game.macros[1].body, "/mum Raise a glass")
  truthy(ns.Macro.pickUp(scene.id))
  eq(#game.macros, 1, "picking it up again finds the same button")
  -- In combat the game refuses: the button is renamed once combat ends.
  MOCK.WORLD.combat = true
  truthy(ns.Store.updateScene(scene.id, { name = "Cheers" }))
  eq(game.macros[1].body, "/mum Raise a glass")
  truthy(ns.Store.updateScene(scene.id, { name = "Bottoms up" }))
  MOCK.WORLD.combat = false
  fire("PLAYER_REGEN_ENABLED")
  eq(game.macros[1].name, "Bottoms up"); eq(game.macros[1].body, "/mum Bottoms up")
  -- A macro of the player's own is never changed.
  game.macros[2] = { name = "Mine", icon = "x", body = "/mum Other" }
  local other = assert(ns.Store.addScene("Other"))
  truthy(ns.Store.updateScene(other.id, { name = "Another" }))
  eq(game.macros[2].body, "/mum Another", "a lone /mum line playing the scene is ours")
  game.macros[2].body = "/mum Another\n/wave"
  truthy(ns.Store.updateScene(other.id, { name = "Third" }))
  eq(game.macros[2].body, "/mum Another\n/wave")
end)

test("the scene page's icon chooses the scene's icon and a drag of it picks up the scene's button", function()
  local ns = loaded()
  local game = macroGame()
  local scene = assert(ns.Store.addScene("Toast"))
  ns.Window.showScene(scene.id)
  local H = ns.ScenePage.header
  truthy(visible(H.icon.frame))
  click(H.icon.frame)
  truthy(ns.IconPicker.isOpen())
  local P = ns.IconPicker.popup()
  local icon = P.cells[2].icon
  click(P.cells[2])
  eq(ns.Store.scene(scene.id).icon, icon)
  eq(H.icon.icon:GetTexture(), icon)
  local x, y = H.icon.frame:GetCenter()
  drag(H.icon.frame, x + 200, y)
  eq(#game.picked, 1)
  eq(game.macros[1].icon, icon)
end)

----------------------------------------------------------------------------------------------------
-- The waiting line card
----------------------------------------------------------------------------------------------------

test("the waiting line card shows the held line, a click on it says it, its close button drops it", function()
  local ns = loaded()
  local sends, expired = 0, 0
  ns.Prime.hold(function() sends = sends + 1 end, function() expired = expired + 1 end,
    { text = "Well met, friend.", scene = "Greet" })
  truthy(ns.PrimeCard.isShown(), "the card is up")
  local C = ns.PrimeCard.parts()
  truthy(C.text.text:find("Well met", 1, true))
  truthy(C.title.text:find("Greet", 1, true))
  click(C.frame)
  eq(sends, 1, "a click on the card says it")
  truthy(not ns.PrimeCard.isShown(), "and the card goes")

  ns.Prime.hold(function() sends = sends + 1 end, function() expired = expired + 1 end, { text = "Again" })
  truthy(ns.PrimeCard.isShown())
  click(C.close.frame)
  eq(sends, 1, "the close button says nothing"); eq(expired, 1)
  truthy(not ns.PrimeCard.isShown())

  -- Moved, the card keeps its place; switched off, it stays away.
  ns.Prime.hold(function() end, nil, { text = "Moved" })
  local x, y = C.frame:GetCenter()
  drag(C.frame, x + 100, y - 50)
  local at = ns.Store.settings().primeCardAt
  truthy(at and math.abs(at.x - (x + 100)) < 2 and math.abs(at.y - (y - 50)) < 2, "the place is kept")
  truthy(ns.Prime.pending(), "a move says nothing")
  ns.Store.setSetting("primeCard", false)
  truthy(not ns.PrimeCard.isShown())
  ns.Prime.clear()
  ns.Prime.hold(function() end, nil, { text = "Hidden" })
  truthy(not ns.PrimeCard.isShown(), "switched off, no card")
  ns.Prime.clear()
end)

test("the waiting line card shows a pipe once, and a long line is never cut inside one", function()
  local ns = loaded()
  -- The held line is chat-safe: its pipe is already doubled, which is how a font string shows one.
  ns.Prime.hold(function() end, nil, { text = "Ale || Mead", scene = "Bar | Inn" })
  local C = ns.PrimeCard.parts()
  eq(C.text.text, "Ale || Mead")
  truthy(C.title.text:find("Bar || Inn", 1, true), "the scene name is made safe to show")
  ns.Prime.clear()
  ns.Prime.hold(function() end, nil, { text = string.rep("a", 119) .. "||" .. string.rep("b", 10) })
  eq(C.text.text, string.rep("a", 119) .. "...", "the cut drops the pair it would split")
  C.frame:GetScript("OnEnter")(C.frame)
  truthy(GameTooltip.lines[1].text:find(ns.Prime.waiting(), 1, true), "hover shows the full line")
  ns.Prime.hold(function() end, nil, { text = "Next" })
  eq(GameTooltip.lines[1].text, ns.L.PRIME_CARD_TIP, "a replacement clears the previous preview")
  ns.Prime.clear()
  eq(GameTooltip:IsShown(), false)
end)

test("a waiting line waits 20 seconds by default, and the card counts them down", function()
  local ns = loaded()
  local expired = 0
  ns.Prime.hold(function() end, function() expired = expired + 1 end, { text = "Well met." })
  local C = ns.PrimeCard.parts()
  eq(C.left.text, ns.L("PRIME_CARD_LEFT", 20))
  advance(1)
  eq(C.left.text, ns.L("PRIME_CARD_LEFT", 19))
  eq(ns.Prime.left(), 19)
  advance(18)
  truthy(ns.Prime.pending(), "still waiting at 19 seconds"); eq(expired, 0)
  eq(C.left.text, ns.L("PRIME_CARD_LEFT", 1))
  advance(1)
  eq(expired, 1); truthy(not ns.Prime.pending()); truthy(not ns.PrimeCard.isShown())
  eq(ns.Prime.left(), nil)
end)

test("the waiting line's time stands still while the mouse is on the card", function()
  local ns = loaded()
  ns.Store.setPrimeExpiry(5)
  local sends, expired = 0, 0
  ns.Prime.hold(function() sends = sends + 1 end, function() expired = expired + 1 end, { text = "Hold on." })
  local C = ns.PrimeCard.parts()
  advance(2)
  mouseTo(C.frame)
  truthy(ns.PrimeCard.hovered())
  advance(60)
  truthy(ns.Prime.pending(), "kept while the mouse is on the card"); eq(expired, 0)
  eq(ns.Prime.left(), 3)
  eq(C.left.text, ns.L("PRIME_CARD_KEPT", 3))
  local _, leftBottom = C.left.frame:GetRect()
  local _, cardBottom = C.frame:GetRect()
  truthy(leftBottom >= cardBottom, "the longer paused wording stays inside the card")
  click(C.frame)
  eq(sends, 1, "and a click still says it")

  ns.Prime.hold(function() sends = sends + 1 end, function() expired = expired + 1 end, { text = "Again." })
  mouseTo(C.frame)
  advance(10)
  truthy(ns.Prime.pending())
  mouseTo(0, 0)   -- the mouse moves off: the time runs again
  truthy(not ns.PrimeCard.hovered())
  advance(4)
  truthy(ns.Prime.pending()); eq(C.left.text, ns.L("PRIME_CARD_LEFT", 1))
  advance(1)
  eq(expired, 1); eq(sends, 1)
end)

test("the waiting line's time stands still while a box has the keyboard, for two minutes at most", function()
  local ns = loaded()
  ns.Store.setPrimeExpiry(5)
  local expired = 0
  local box = CreateFrame("EditBox", nil, UIParent)
  ns.Prime.hold(function() end, function() expired = expired + 1 end, { text = "Typing." })
  box:SetFocus()
  advance(30)
  truthy(ns.Prime.pending(), "no key press can send it while typing"); eq(ns.Prime.left(), 5)
  box:ClearFocus()
  advance(5)
  eq(expired, 1, "the box let go: the five seconds run")

  ns.Prime.hold(function() end, function() expired = expired + 1 end, { text = "Left open." })
  box:SetFocus()
  advance(124)
  truthy(ns.Prime.pending(), "two minutes kept, then four of its five seconds")
  advance(1)
  eq(expired, 2, "a box left open can't keep it forever")
  box:ClearFocus()
end)

test("a waiting line sent, dropped or replaced leaves no countdown running", function()
  local ns = loaded()
  local ticks = 0
  ns.Bus.on("prime.tick", function() ticks = ticks + 1 end)
  ns.Prime.hold(function() end, nil, { text = "One" })
  ns.Prime.flush()
  ns.Prime.hold(function() end, nil, { text = "Two" })
  ns.Prime.clear()
  ns.Prime.hold(function() end, nil, { text = "Three" })
  ns.Prime.hold(function() end, nil, { text = "Four" })
  advance(3)
  eq(ticks, 3, "only the line still waiting counts down")
  ns.Prime.clear()
  advance(3)
  eq(ticks, 3)
end)

----------------------------------------------------------------------------------------------------
-- The minimap's quick menu
----------------------------------------------------------------------------------------------------

test("a right click on the minimap button opens a quick menu of favorite scenes (or the wheel's first page) and mute", function()
  local ns = loaded()
  local toast = assert(ns.Store.addScene("Toast"))
  local bow = assert(ns.Store.addScene("Bow low"))
  ns.Store.setSlot(1, 1, { kind = "scene", id = toast.id })
  ns.Store.setSlot(1, 2, { kind = "emote", token = "WAVE" })
  local b = ns.Launcher.button
  click(b, "RightButton")
  truthy(ns.UI.Menu.isOpen(), "the menu is up")
  local texts = {}
  for _, item in ipairs(ns.UI.Menu.popup(1).list.items) do texts[#texts + 1] = item.text or "-" end
  eq(texts[1], ns.L.LAUNCHER_WHEEL_PAGE)
  eq(texts[2], "Toast"); eq(texts[3], ns.ScenePage.emoteText("WAVE"))
  eq(ns.Store.settings().muted, false, "a right click mutes nothing")
  chooseInMenu(ns, ns.L.LAUNCHER_MENU_MUTE)
  eq(ns.Store.settings().muted, true)

  ns.Store.setMuted(false)
  ns.Store.setSceneKey(1, bow.id)
  click(b, "RightButton")
  local items = ns.UI.Menu.popup(1).list.items
  eq(items[1].text, ns.L.LAUNCHER_FAVOURITES)
  eq(items[2].text, "Bow low")
  eq(items[3].divider, true, "the favorites alone")
  local said = {}
  local play = ns.Speaker.play
  ns.Speaker.play = function(scene, ctx, opts) said[#said + 1] = { scene.name, opts.hardware } return "said" end
  chooseInMenu(ns, "Bow low")
  ns.Speaker.play = play
  eq(#said, 1); eq(said[1][1], "Bow low"); eq(said[1][2], true, "a click is a key press")
end)

----------------------------------------------------------------------------------------------------
-- Favorite scene keys and the emote search key
----------------------------------------------------------------------------------------------------

test("favorite scene keys play their scene from a key press; an empty one says how to set it", function()
  local ns = loaded()
  local toast = assert(ns.Store.addScene("Toast"))
  ns.Store.setSceneKey(3, toast.id)
  local said = {}
  local play = ns.Speaker.play
  ns.Speaker.play = function(scene, ctx, opts) said[#said + 1] = { scene.name, opts.hardware } return "said" end
  Mummer_SceneKey(3)
  eq(#said, 1); eq(said[1][1], "Toast"); eq(said[1][2], true)
  eq(ns.Store.usage().scenes[toast.id], 1, "counted for Most used")
  Mummer_SceneKey(4)
  eq(#said, 1)
  local out = printed()
  truthy(out[1] and out[1]:find("4", 1, true), "it says which key is empty")
  ns.Speaker.play = play
  -- A deleted scene leaves its place empty.
  ns.Store.deleteScene(toast.id)
  eq(ns.Store.sceneKeys()[3], false)
  eq(BINDING_NAME_MUMMER_SCENE_3, ns.L("BINDING_SCENE", 3))
end)

test("Settings: the Favorite scenes group sets each place from a list of the voice's scenes", function()
  local ns = loaded()
  local toast = assert(ns.Store.addScene("Toast"))
  truthy(ns.Window.open("settings"))
  local F = ns.SettingsView.favourites
  eq(#F.rows, 10)
  local pick = F.rows[2].pick
  truthy(pick.frame:IsShown())
  pick.onChange(toast.id)
  eq(ns.Store.sceneKeys()[2], toast.id)
  ns.SettingsView.refresh()
  eq(pick.value, toast.id)
  pick.onChange(0)
  eq(ns.Store.sceneKeys()[2], false)
end)

test("the emote search key opens the emote picker; the emote chosen is done and counted", function()
  local ns = loaded()
  truthy(Mummer_Emotes ~= nil)
  Mummer_Emotes()
  truthy(ns.Pickers.isOpen(), "the picker is up")
  typeInto(ns.Pickers.popup().filter.edit, "wave")
  press("ENTER")
  truthy(not ns.Pickers.isOpen())
  eq(ns.Store.usage().emotes.WAVE, 1)
end)

test("the emote search key gives the filter the keyboard a frame later, so the key is not typed in it", function()
  local ns = loaded()
  Mummer_Emotes()
  local filter = ns.Pickers.popup().filter.edit
  truthy(focused() ~= filter, "not in the key press that opened it")
  advance(0.01)
  eq(focused(), filter, "the next frame it has the keyboard")
  ns.Pickers.close()

  Mummer_Emotes()
  ns.Pickers.close()   -- closed before the frame passed
  advance(0.01)
  truthy(focused() ~= filter, "a closed picker takes no focus")

  ns.Pickers.emote(nil, nil, function() end)   -- opened by a click: at once, as before
  eq(focused(), filter)
  ns.Pickers.close()
end)

----------------------------------------------------------------------------------------------------
-- Lore journal
----------------------------------------------------------------------------------------------------

test("the lore journal: a told tale counts as heard, a zone opens to its tales, the rest read ???", function()
  local ns = loaded()
  MOCK.WORLD.zone = "Westfall"
  ns.random = function() return 2 end
  local tale = ns.Lore.tale()
  truthy(tale)
  eq(ns.Store.loreHeard()["Westfall"][1], 2)
  SlashCmdList.MUMMER("journal")
  eq(ns.Window.current(), "journal")
  local J = ns.JournalView
  local function row(text)
    for _, r in ipairs(J.rows()) do if r.text == text or r.zone == text and r.kind == "zone" then return r end end
  end
  eq(row("Eastern Kingdoms").kind, "region")
  eq(row("Westfall").count, "1 / 3")
  eq(row("Duskwood").count, "0 / 3")
  J.toggle("Westfall")
  local tales = {}
  for _, r in ipairs(J.rows()) do if r.kind == "tale" then tales[#tales + 1] = r.text end end
  eq(#tales, 3)
  eq(tales[1], "???")
  eq(tales[2], tale)
  eq(tales[3], "???")
  J.toggle("Duskwood")   -- nothing heard: nothing opens
  local n = 0
  for _, r in ipairs(J.rows()) do if r.kind == "tale" then n = n + 1 end end
  eq(n, 3)
  truthy(findText(ns.Window.frame, "1 of 237 tales heard"))
  MOCK.WORLD.zone = nil
end)

test("the lore journal counts only tales a zone has, and an empty zone's count is not lit", function()
  local ns = loaded({ settings = { loreHeard = { Westfall = { 1, 2, 3, 7, 9 } } } })
  table.insert(ns.Data.LoreRegions[1].zones, 1, "Nowhere")   -- a zone with no tales yet
  SlashCmdList.MUMMER("journal")
  local J = ns.JournalView
  local function row(zone)
    for _, r in ipairs(J.rows()) do if r.kind == "zone" and r.zone == zone then return r end end
  end
  eq(row("Westfall").count, "3 / 3", "a saved tale number past the zone's tales is not counted")
  eq(row("Nowhere").count, "0 / 0")
  eq(select(1, J.totals()), 3)
  local function shown(zone)
    for _, r in ipairs(J.list.rows) do if r:IsShown() and r.item and r.item.zone == zone and r.item.kind == "zone" then return r end end
  end
  local function colour(fs) return string.format("%g,%g,%g", fs:GetTextColor()) end
  local muted = string.format("%g,%g,%g", ns.Theme.color("muted"))
  local accent = string.format("%g,%g,%g", ns.Theme.color("accent"))
  eq(colour(shown("Nowhere").count), muted, "0 / 0 is not shown as done")
  eq(colour(shown("Westfall").count), accent, "every tale heard is")
end)

----------------------------------------------------------------------------------------------------
-- RP Currently
----------------------------------------------------------------------------------------------------

test("the scene page's RP Currently box saves the text on Enter and clears it when emptied", function()
  local ns = loaded()
  local scene = assert(ns.Store.addScene("Fishing"))
  ns.Window.showScene(scene.id)
  local box = ns.ScenePage.header.currently
  truthy(visible(box.frame))
  box:focus()
  typeInto(box.edit, "Fishing off the pier")
  press("ENTER")
  eq(ns.Store.scene(scene.id).currently, "Fishing off the pier")
  box:focus()
  typeInto(box.edit, "")
  press("ENTER")
  eq(ns.Store.scene(scene.id).currently, nil)
end)

----------------------------------------------------------------------------------------------------
-- Most used
----------------------------------------------------------------------------------------------------

test("Most used lists what this voice plays most and puts it on a new wheel page", function()
  local ns = loaded()
  local toast = assert(ns.Store.addScene("Toast"))
  ns.Store.addLine(toast.id, "To us!")
  local bow = assert(ns.Store.addScene("Bow out"))
  ns.Store.addLine(bow.id, "Farewell.")
  SlashCmdList.MUMMER("Toast")
  ns.Store.countUse("scene", toast.id)
  ns.Store.countUse("emote", "WAVE")
  ns.Store.countUse("scene", bow.id)
  ns.Store.countUse("emote", "WAVE")
  ns.Store.countUse("emote", "WAVE")
  local list = ns.Store.mostUsed()
  eq(list[1].kind, "emote"); eq(list[1].count, 3)
  eq(list[2].id, toast.id); eq(list[2].count, 2)
  eq(list[3].id, bow.id)
  ns.Window.open("activity")
  click(ns.ActivityView.used.frame)
  local rows = ns.UI.Menu.popup(1).list.items
  eq(rows[2].text, "/wave (3)")
  eq(rows[3].text, "Toast (2)")
  local pagesBefore = #ns.Store.voice().wheel.pages
  chooseInMenu(ns, ns.L.ACTIVITY_USED_FILL)
  local pages = ns.Store.voice().wheel.pages
  eq(#pages, pagesBefore + 1)
  eq(pages[#pages][1].token, "WAVE")
  eq(pages[#pages][2].id, toast.id)
  eq(pages[#pages][4], false)
end)

----------------------------------------------------------------------------------------------------
-- First-run setup
----------------------------------------------------------------------------------------------------

test("first-run setup: opens with the window on a new account, Done saves the choices, then it stays away", function()
  local ns = loaded()
  eq(ns.Store.settings().setupDone, false)
  ns.Window.open()
  truthy(ns.Setup.isOpen())
  local parts = ns.Setup.parts()
  local key = ns.Personality.list()[1]
  parts.personality:set(key)
  parts.dialect:set("pirate")
  click(parts.done.frame)
  eq(ns.Setup.isOpen(), false)
  eq(ns.Store.settings().setupDone, true)
  eq(ns.Store.voice().dialect, "pirate")
  eq(ns.Store.voice().personality, key)
  ns.Window.close()
  ns.Window.open()
  eq(ns.Setup.isOpen(), false, "it does not come back by itself")
  SlashCmdList.MUMMER("setup")
  truthy(ns.Setup.isOpen())
  eq(parts.dialect.value, "pirate")
  click(parts.skip.frame)
  eq(ns.Store.voice().dialect, "pirate")
end)

test("first-run setup: an account from before 2.4.0 is never asked, and Skip changes nothing", function()
  local ns = loaded({ settings = { seenWelcome = true }, voices = {} })
  ns.Window.open()
  eq(ns.Setup.isOpen(), false)
  local fresh2 = loaded()
  fresh2.Window.open()
  truthy(fresh2.Setup.isOpen())
  local parts = fresh2.Setup.parts()
  parts.dialect:set("dwarf")
  key("ESCAPE")
  eq(fresh2.Setup.isOpen(), false)
  eq(fresh2.Store.voice().dialect, "none")
  eq(fresh2.Store.settings().setupDone, true)
end)

test("first-run setup: Choose the wheel key saves the choices and waits for the key in the Wheel view", function()
  local ns = loaded()
  ns.Window.open()
  local parts = ns.Setup.parts()
  parts.dialect:set("orc")
  click(parts.key.frame)
  eq(ns.Store.voice().dialect, "orc")
  eq(ns.Window.current(), "wheel")
  truthy(findText(ns.WheelView.frame, ns.L.WHEELVIEW_CAPTURE))
end)

----------------------------------------------------------------------------------------------------
-- What's new
----------------------------------------------------------------------------------------------------

test("What's new shows once after an update, never to a new account, and again on /mum news", function()
  local ns = loaded({ settings = { seenWelcome = true }, voices = {} })
  ns.Window.open()
  truthy(ns.News.isOpen())
  truthy(findText(ns.News.parts().frame, "What's new in Mummer " .. ns.News.VERSION))
  click(ns.News.parts().done.frame)
  eq(ns.News.isOpen(), false)
  eq(ns.Store.settings().newsSeen, ns.News.VERSION)
  ns.Window.close()
  ns.Window.open()
  eq(ns.News.isOpen(), false)
  SlashCmdList.MUMMER("news")
  truthy(ns.News.isOpen())
  key("ESCAPE")
  eq(ns.News.isOpen(), false)
  -- a new account gets the setup, and finishing it skips the note for this release
  local fresh2 = loaded()
  fresh2.Window.open()
  truthy(fresh2.Setup.isOpen())
  eq(fresh2.News.isOpen(), false)
  click(fresh2.Setup.parts().skip.frame)
  fresh2.Window.close()
  fresh2.Window.open()
  eq(fresh2.News.isOpen(), false)
end)

----------------------------------------------------------------------------------------------------
-- Long scene names, a voice's own dialect, and Paste many
----------------------------------------------------------------------------------------------------

test("two scenes whose names share their first 16 bytes get a button each", function()
  local ns = loaded()
  local game = macroGame()
  _G.MAX_CHARACTER_MACROS = 18
  local first = assert(ns.Store.addScene("Morning greeting"))
  local second = assert(ns.Store.addScene("Morning greeting (copy)"))
  truthy(ns.Macro.pickUp(first.id))
  truthy(ns.Macro.pickUp(second.id))
  eq(#game.macros, 2, "a macro each")
  eq(game.macros[1].body, "/mum Morning greeting", "the first scene's button is left alone")
  eq(game.macros[2].name, "Morning greeti 2"); eq(game.macros[2].body, "/mum Morning greeting (copy)")
  truthy(ns.Macro.pickUp(second.id))
  eq(#game.macros, 2, "picked up again, the numbered one is reused")
  -- A button whose scene is gone (renamed, deleted) is still ours to bring up to date.
  game.macros[1].body = "/mum Morning greeting (old)"
  truthy(ns.Macro.pickUp(first.id))
  eq(#game.macros, 2); eq(game.macros[1].body, "/mum Morning greeting")
end)

test("first-run setup shows a voice's own dialect by its name", function()
  local ns = loaded()
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { dialect = "custom", dialectCustomName = "Bog talk" })
  SlashCmdList.MUMMER("setup")
  local parts = ns.Setup.parts()
  eq(parts.dialect.value, "custom")
  eq(parts.dialect.label:GetText(), "Bog talk", "not an empty box")
end)

test("saving a script with a /e row keeps the box open and says why that row won't play", function()
  local ns = loaded()
  local scene = assert(ns.Store.addScene("Toast"))
  ns.Store.addLine(scene.id, "Cheers")
  ns.Window.open("scene", scene.id)
  local Lines = ns.Lines
  Lines.openScript()
  local box = Lines.scriptBox
  box.area:set("/e raises a glass.\nCheers!")
  click(box.save.frame)
  eq(#ns.Store.scene(scene.id).script, 2, "saved as written")
  truthy(visible(box.frame), "the box stays open")
  truthy(visible(box.note.frame))
  eq(box.note.text, ns.L("SCRIPT_CHAT_ROW", "/e"))
  box.area:set("/cheer\nCheers!")
  click(box.save.frame)
  eq(visible(box.frame), false, "a script that plays closes the box")
  Lines.openScript()
  eq(visible(box.note.frame), false, "the note goes with the row")
end)

test("Paste many and the script box are never open together", function()
  local ns = loaded()
  local scene = assert(ns.Store.addScene("Toast"))
  ns.Store.addLine(scene.id, "Cheers")
  ns.Window.open("scene", scene.id)
  local Lines = ns.Lines
  Lines.openPaste()
  truthy(visible(Lines.paste.frame))
  Lines.openScript()
  truthy(visible(Lines.scriptBox.frame))
  eq(visible(Lines.paste.frame), false, "opening the script box closes Paste many")
  Lines.openPaste()
  eq(visible(Lines.scriptBox.frame), false, "and the other way round")
end)

test("Setup keeps wrapped key labels clear of adjacent rows, IconPicker matches anchor scale, and Macro.pickUp leaves account macros alone", function()
  local ns = loaded()
  WORLD.bindings = { MUMMER_WHEEL = "ALT-SHIFT-CTRL-BUTTON4" }
  ns.Setup.open()
  local parts = ns.Setup.parts()
  eq(overlap(parts.keyNow.frame, parts.dialect.frame), false)
  eq(overlap(parts.keyNow.frame, parts.done.frame), false)

  ns.Window.open()
  ns.Window.setScale(1.25)
  ns.IconPicker.open(ns.Window.frame, nil, function() end)
  eq(ns.IconPicker.popup().frame:GetScale(), 1.25)
  ns.IconPicker.close()

  -- Account-wide macro at index 1 (<= MAX_ACCOUNT_MACROS = 120) must not be overwritten.
  local edited = false
  _G.MAX_ACCOUNT_MACROS, _G.MAX_CHARACTER_MACROS = 120, 18
  _G.GetNumMacros = function() return 1, 0 end
  _G.GetMacroIndexByName = function(name) return name == "Toast" and 1 or 0 end
  _G.GetMacroInfo = function(i) if i == 1 then return "Toast", 1, "/mum OtherCharScene" end end
  _G.CreateMacro = function() return 121 end
  _G.EditMacro = function() edited = true return 1 end
  _G.PickupMacro = function() end
  local scene = assert(ns.Store.addScene("Toast"))
  local ok, err = ns.Macro.pickUp(scene.id)
  eq(ok, nil); truthy(err)
  eq(edited, false, "account-wide macro was not overwritten")
end)
