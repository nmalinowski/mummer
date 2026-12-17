-- Task 4: chips, the emote list, the pickers, the EllesmereUI skin, the gallery and /mum theme.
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

local function hex(r, g, b)
  local function c(v) return string.format("%02x", math.floor(v * 255 + 0.5)) end
  return c(r) .. c(g) .. c(b)
end

-- The escape sequences the client would act on in s: every "|" that is not one half of "||".
local function escapes(s)
  local out, i = {}, 1
  while i <= #s do
    if s:sub(i, i) == "|" then
      if s:sub(i + 1, i + 1) == "|" then i = i + 2
      else
        local code = s:match("^|c%x%x%x%x%x%x%x%x", i) or s:sub(i, i + 1)
        out[#out + 1] = code
        i = i + #code
      end
    else
      i = i + 1
    end
  end
  return out
end

-- The rows of a list a player can see, top to bottom.
local function shownRows(list)
  local out = {}
  for _, row in ipairs(list.rows) do if visible(row) then out[#out + 1] = row end end
  table.sort(out, function(a, b) return a.index < b.index end)
  return out
end

local function rowWithText(list, text)
  for i, item in ipairs(list.items) do
    if item.text == text or item.label == text then list:scrollTo(i) break end   -- as the wheel would
  end
  for _, row in ipairs(shownRows(list)) do
    if row.item and (row.item.text == text or row.item.label == text) then return row end
  end
  return nil
end

----------------------------------------------------------------------------------------------------
-- Chips
----------------------------------------------------------------------------------------------------

test("a known variable shows as its label in the chip colour, an unknown one in the danger colour", function()
  local ns, _, Theme = loaded()
  local out = ns.Chips.display("Hi {target.name}, {nope} a|b")
  local chip = "|cff" .. hex(Theme.color("chipInk")) .. "[" .. ns.L["VAR_target.name"] .. "]|r"
  local bad = "|cff" .. hex(Theme.color("danger")) .. "{nope}|r"
  eq(out, "Hi " .. chip .. ", " .. bad .. " a||b")
  truthy(not out:find("{target.name}", 1, true), "the braces are gone")
  local found = escapes(out)
  eq(#found, 4, "two colours and two resets, nothing else")
end)

test("nothing the player typed can become an escape sequence", function()
  local ns = loaded()
  local typed = "|cffff0000red|r |Hitem:1|h[x]|h |Tpath:0|t | end|"
  local out = ns.Chips.display(typed)
  eq(#escapes(out), 0)
  eq(ns.Chips.display(""), "")
  eq(ns.Chips.display(nil), "")
  -- A label of the player's language is escaped as well.
  ns.L["VAR_zone"] = "Z|one"
  local zone = ns.Chips.display("{zone}")
  eq(#escapes(zone), 2)
  truthy(zone:find("Z||one", 1, true))
end)

test("the chip colour follows the theme", function()
  local ns, _, Theme = loaded()
  Theme.use("storybook")
  local a = ns.Chips.display("{time}")
  Theme.use("modern")
  local b = ns.Chips.display("{time}")
  truthy(a ~= b)
  truthy(b:find("|cff" .. hex(Theme.color("chipInk")), 1, true))
end)

test("the variable menu groups the variables and calls back with the token", function()
  local ns, UI = loaded()
  local parent = host()
  local anchor = UI.Button(parent, { text = "Insert" })
  anchor.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, -10)
  local picked = {}
  ns.Chips.menu(anchor.frame, function(token) picked[#picked + 1] = token end)
  truthy(UI.Menu.isOpen())
  local list = UI.Menu.popup(1).list
  local headers = 0
  for _, item in ipairs(list.items) do if item.header then headers = headers + 1 end end
  eq(headers, 4)
  eq(list.items[1].header, true); eq(list.items[1].text, ns.L.VARGROUP_PLAYER)
  local row = rowWithText(list, ns.L["VAR_target.name"])
  truthy(row, "target.name is in view")
  click(row)
  eq(#picked, 1); eq(picked[1], "{target.name}")
  eq(UI.Menu.isOpen(), false)
  local count = 0
  for _, item in ipairs(list.items) do if not item.header then count = count + 1 end end
  eq(count, #ns.Variables.list())
end)

----------------------------------------------------------------------------------------------------
-- Emotes
----------------------------------------------------------------------------------------------------

local EMOTES = {
  EMOTE1_TOKEN = "WAVE", EMOTE1_CMD1 = "/wave",
  EMOTE2_TOKEN = "AGREE", EMOTE2_CMD1 = "/agree",
  EMOTE3_TOKEN = "BOW", EMOTE3_CMD1 = "/bow",
  EMOTE5_TOKEN = "CHEER", EMOTE5_CMD1 = "/cheer",
  EMOTE6_TOKEN = "CHICKEN",
}

test("the emote list is built from the client's globals, sorted by label, once", function()
  MOCK.globals = EMOTES
  local ns = loaded()
  local list = ns.Data.emotes()
  local labels = {}
  for i, e in ipairs(list) do labels[i] = e.label .. "=" .. e.token end
  eq(table.concat(labels, ","), "agree=AGREE,bow=BOW,cheer=CHEER,chicken=CHICKEN,wave=WAVE")
  _G.EMOTE7_TOKEN = "LATE"
  eq(ns.Data.emotes(), list, "cached")
  _G.EMOTE7_TOKEN = nil
end)

test("the emote list survives a client with no emote globals", function()
  local ns = loaded()
  local list = ns.Data.emotes()
  eq(type(list), "table"); eq(#list, 0)
  eq(#printed(), 0)
end)

----------------------------------------------------------------------------------------------------
-- Pickers
----------------------------------------------------------------------------------------------------

test("the emote picker lists None and the emotes, filters as you type and picks", function()
  MOCK.globals = EMOTES
  local ns, UI = loaded()
  local parent = host()
  local anchor = UI.Button(parent, { text = "Emote" })
  anchor.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, -10)
  local picked = {}
  ns.Pickers.emote(anchor.frame, "BOW", function(token) picked[#picked + 1] = token end)
  local p = ns.Pickers.popup()
  truthy(visible(p.frame))
  truthy(within(p.frame, UIParent))
  eq(#shownRows(p.list), 6)
  eq(shownRows(p.list)[1].item.label, ns.L.EMOTE_NONE)
  truthy(rowWithText(p.list, "bow").item.current, "the current emote is marked")
  typeInto(p.filter.edit, "CH")
  local rows = shownRows(p.list)
  eq(#rows, 3)
  eq(rows[1].item.label, ns.L.EMOTE_NONE); eq(rows[2].item.label, "cheer"); eq(rows[3].item.label, "chicken")
  typeInto(p.filter.edit, "zzz")
  eq(#shownRows(p.list), 1)
  typeInto(p.filter.edit, "chee")
  click(rowWithText(p.list, "cheer"))
  eq(#picked, 1); eq(picked[1], "CHEER")
  eq(visible(p.frame), false)

  ns.Pickers.emote(anchor.frame, "CHEER", function(token) picked[#picked + 1] = token end)
  eq(p.filter:get(), "", "the filter starts empty again")
  -- None, then the emote just picked under Recently used, then every emote under All emotes.
  local labels = {}
  for i, row in ipairs(shownRows(p.list)) do labels[i] = row.item.label end
  eq(table.concat(labels, ","), table.concat({ ns.L.EMOTE_NONE, ns.L.EMOTE_RECENT, "cheer", ns.L.EMOTE_ALL,
    "agree", "bow", "cheer", "chicken", "wave" }, ","))
  click(shownRows(p.list)[1])
  eq(#picked, 2); eq(picked[2], false, "None picks false")
end)

test("the emote picker closes on Escape and on a click outside without picking, and Enter picks the first match", function()
  MOCK.globals = EMOTES
  local ns, UI = loaded()
  local parent = host()
  local anchor = UI.Button(parent, { text = "Emote" })
  anchor.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, -10)
  local picked = {}
  local function onPick(t) picked[#picked + 1] = t end
  ns.Pickers.emote(anchor.frame, nil, onPick)
  local p = ns.Pickers.popup()
  eq(focused(), p.filter.edit, "the filter has the keyboard")
  press("ESCAPE")
  eq(visible(p.frame), false); eq(focused(), nil)
  ns.Pickers.emote(anchor.frame, nil, onPick)
  click(p.catcher)
  eq(visible(p.frame), false)
  ns.Pickers.emote(anchor.frame, nil, onPick)
  typeInto(p.filter.edit, "wa")
  press("ENTER")
  eq(visible(p.frame), false)
  eq(#picked, 1); eq(picked[1], "WAVE")
  local before = UI.restyleCount()
  for _ = 1, 3 do ns.Pickers.emote(anchor.frame, nil, onPick); ns.Pickers.close() end
  eq(UI.restyleCount(), before, "the picker is built once")
end)

test("the emote picker shows moods, filters by a mood's name and keeps favourites from a right click", function()
  MOCK.globals = EMOTES
  local ns, UI = loaded()
  local parent = host()
  local anchor = UI.Button(parent, { text = "Emote" })
  anchor.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, -10)
  local picked = {}
  ns.Pickers.emote(anchor.frame, nil, function(t) picked[#picked + 1] = t end)
  local p = ns.Pickers.popup()
  truthy(findText(p.frame, ns.L.EMOTE_HINT))
  eq(rowWithText(p.list, "wave").item.mood, ns.L.EMOTE_MOOD_friendly)
  typeInto(p.filter.edit, "happy")
  local rows = shownRows(p.list)
  eq(#rows, 2); eq(rows[2].item.label, "cheer")
  typeInto(p.filter.edit, "")
  click(rowWithText(p.list, "bow"), "RightButton")
  truthy(visible(p.frame), "a right click keeps the picker open")
  eq(#picked, 0)
  eq(ns.EmoteBook.isFavourite("BOW"), true)
  rows = shownRows(p.list)
  eq(rows[2].item.label, ns.L.EMOTE_FAVOURITES); eq(rows[3].item.label, "bow"); truthy(rows[3].item.favourite)
  click(rows[2])
  truthy(visible(p.frame), "a heading picks nothing"); eq(#picked, 0)
  click(rows[3], "RightButton")
  eq(ns.EmoteBook.isFavourite("BOW"), false)
  eq(shownRows(p.list)[2].item.label, "agree")
end)

test("a right click outside the emote picker closes it too", function()
  MOCK.globals = EMOTES
  local ns, UI = loaded()
  local parent = host()
  local anchor = UI.Button(parent, { text = "Emote" })
  anchor.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, -10)
  local picked = {}
  ns.Pickers.emote(anchor.frame, nil, function(t) picked[#picked + 1] = t end)
  local p = ns.Pickers.popup()
  click(p.catcher, "RightButton")
  eq(visible(p.frame), false); eq(#picked, 0)
end)

test("the scene picker offers the active voice's scenes", function()
  local ns, UI = loaded()
  local a = ns.Store.addScene("Greeting")
  local b = ns.Store.addScene("Farewell")
  local parent = host()
  local anchor = UI.Button(parent, { text = "Scene" })
  anchor.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, -10)
  local picked = {}
  ns.Pickers.scene(anchor.frame, function(id) picked[#picked + 1] = id end)
  local list = UI.Menu.popup(1).list
  eq(#list.items, 2)
  click(rowWithText(list, "Farewell"))
  eq(picked[1], b.id)
  truthy(a.id ~= b.id)
  ns.Store.useVoice(ns.Store.newVoice("Other").key)
  ns.Pickers.scene(anchor.frame, function(id) picked[#picked + 1] = id end)
  eq(#list.items, 1); eq(list.items[1].disabled, true); eq(list.items[1].text, ns.L.SCENE_PICKER_EMPTY)
end)

----------------------------------------------------------------------------------------------------
-- EllesmereUI
----------------------------------------------------------------------------------------------------

local function ellesmere(over)
  local cfg = { accent = { 0.9, 0.2, 0.1 }, panel = { 0.05, 0.06, 0.07, 0.95 }, font = { "Fonts\\FRIZQT__.TTF", "OUTLINE" }, enabled = true }
  for k, v in pairs(over or {}) do cfg[k] = v end
  MOCK.ellesmere = cfg
  return cfg
end

local function listed(Theme, name)
  for _, t in ipairs(Theme.list()) do if t.name == name then return t end end
  return nil
end

test("with EllesmereUI's skin API present auto resolves to ellesmere at login", function()
  ellesmere()
  local ns, _, Theme = loaded()
  eq(Theme.current(), "storybook", "nothing until the skin callback runs at login")
  local changed = 0
  ns.Bus.on("theme.changed", function() changed = changed + 1 end)
  fire("PLAYER_LOGIN")
  eq(Theme.current(), "ellesmere")
  truthy(changed >= 1, "the window repaints in the new theme")
  local entry = listed(Theme, "ellesmere")
  truthy(entry); eq(entry.label, "EllesmereUI")
  eq(Theme.use("ellesmere"), true)
  eq(MOCK.ellesmereRegistered[1], "Mummer")
end)

test("the ellesmere theme takes the skin's accent, panel colour and font, and follows a looks change", function()
  local cfg = ellesmere()
  local ns, _, Theme = loaded()
  fire("PLAYER_LOGIN")
  local r, g, b, a = Theme.color("accent")
  eq(string.format("%g,%g,%g,%g", r, g, b, a), "0.9,0.2,0.1,1")
  eq(hex(Theme.color("btn")), hex(0.9, 0.2, 0.1))
  eq(hex(Theme.color("bg")), hex(0.05, 0.06, 0.07))
  local file, size, flags = Theme.font("body")
  eq(file, "Fonts\\FRIZQT__.TTF"); eq(size, Theme.get("modern").fonts.body[2], "the size stays Modern's"); eq(flags, "OUTLINE")
  local changed = {}
  ns.Bus.on("theme.changed", function(name) changed[#changed + 1] = name end)
  cfg.accent = { 0.2, 0.4, 0.9 }
  MOCK.ellesmereLooksChanged()
  eq(#changed, 1); eq(changed[1], "ellesmere")
  eq(hex(Theme.color("accent")), hex(0.2, 0.4, 0.9))
  -- Modern itself is untouched.
  Theme.use("modern")
  eq(hex(Theme.color("accent")), hex(unpack(Theme.get("modern").colors.accent)))
end)

test("a skin that gives odd values keeps Modern's", function()
  ellesmere({ accent = { 2, "x", nil }, panel = false, font = false })
  local _, _, Theme = loaded()
  fire("PLAYER_LOGIN")
  eq(Theme.current(), "ellesmere")
  eq(hex(Theme.color("accent")), hex(unpack(Theme.get("modern").colors.accent)))
  eq(Theme.font("body"), Theme.get("modern").fonts.body[1])
  eq(#printed(), 0)
end)

test("with EllesmereUI absent the ellesmere theme is not listed and cannot be chosen", function()
  local _, _, Theme = loaded()
  fire("PLAYER_LOGIN")
  eq(listed(Theme, "ellesmere"), nil)
  eq(Theme.use("ellesmere"), false)
  eq(Theme.current(), "storybook")
  eq(#printed(), 0)
end)

test("with our skin turned off in EllesmereUI auto is storybook and ellesmere is not offered", function()
  ellesmere({ enabled = false })
  local _, _, Theme = loaded()
  fire("PLAYER_LOGIN")
  eq(Theme.current(), "storybook"); eq(listed(Theme, "ellesmere"), nil); eq(Theme.use("ellesmere"), false)
end)

test("our skin turned off during the session sends auto back to storybook", function()
  local cfg = ellesmere()
  local _, _, Theme = loaded()
  fire("PLAYER_LOGIN")
  eq(Theme.current(), "ellesmere")
  cfg.enabled = false
  eq(Theme.current(), "storybook"); eq(listed(Theme, "ellesmere"), nil); eq(Theme.use("ellesmere"), false)
end)

test("our skin turned off or on again during play repaints everything at once", function()
  local cfg = ellesmere()
  local ns, _, Theme = loaded()
  fire("PLAYER_LOGIN")
  local changed = {}
  ns.Bus.on("theme.changed", function(name) changed[#changed + 1] = name end)
  local function accent() return hex(Theme.color("accent")) end
  eq(accent(), hex(0.9, 0.2, 0.1))
  cfg.enabled = false
  MOCK.ellesmereLooksChanged()
  eq(#changed, 1); eq(changed[1], "storybook")
  eq(accent(), hex(unpack(Theme.get("storybook").colors.accent)), "the tokens are the fallback's")
  cfg.enabled = true
  fire("PLAYER_REGEN_ENABLED")
  eq(#changed, 2); eq(changed[2], "ellesmere"); eq(accent(), hex(0.9, 0.2, 0.1))
  cfg.enabled = false
  fire("ADDON_LOADED", "SomeOtherAddon")
  eq(#changed, 3); eq(changed[3], "storybook")
  fire("PLAYER_REGEN_ENABLED"); fire("ADDON_LOADED", "YetAnother")
  eq(#changed, 3, "nothing flipped: no repaint")
  eq(#printed(), 0)
end)

test("the ellesmere text colours follow the panel's lightness", function()
  local function lum(r, g, b) return 0.299 * r + 0.587 * g + 0.114 * b end
  for _, case in ipairs({ { panel = { 0.92, 0.9, 0.85, 1 }, light = true }, { panel = { 0.05, 0.06, 0.07, 1 }, light = false } }) do
    ellesmere({ panel = case.panel })
    local _, _, Theme = loaded()
    fire("PLAYER_LOGIN")
    eq(Theme.current(), "ellesmere")
    for _, key in ipairs({ "ink", "titleInk", "muted", "btnPlainInk", "selInk", "chipInk" }) do
      local l = lum(Theme.color(key))
      if case.light then truthy(l < 0.45, key .. " is dark on a light panel: " .. l)
      else truthy(l > 0.55, key .. " is light on a dark panel: " .. l) end
    end
    truthy(math.abs(lum(Theme.color("btnPlainInk")) - lum(Theme.color("btnPlain"))) > 0.4, "a plain button's label reads")
    local bgL = lum(Theme.color("page"))
    truthy(math.abs(lum(Theme.color("ink")) - bgL) > 0.5, "the ink stands out from the page")
  end
end)

test("token lookups do not ask EllesmereUI each time", function()
  local cfg = ellesmere()
  cfg.enabled = nil
  local asked = 0
  setmetatable(cfg, { __index = function(_, k) if k == "enabled" then asked = asked + 1; return true end end })
  local _, _, Theme = loaded()
  fire("PLAYER_LOGIN")
  eq(Theme.current(), "ellesmere")
  asked = 0
  for _ = 1, 50 do Theme.color("ink"); Theme.font("body"); Theme.metric("pad"); Theme.tex("bg") end
  eq(asked, 0)
end)

test("an EllesmereUI without the skin API is left alone", function()
  MOCK.globals = { EllesmereUI = {} }
  local ns = loaded()
  fire("PLAYER_LOGIN")
  eq(ns.Theme.current(), "storybook")
  eq(#printed(), 0)
end)

----------------------------------------------------------------------------------------------------
-- Gallery
----------------------------------------------------------------------------------------------------

local function slash(text) SlashCmdList.MUMMER(text) end

-- Every visible frame, texture and font string under the gallery lies inside it, and within each
-- row no two visible parts overlap.
local function checkLayout(g, themeName)
  truthy(visible(g.frame), themeName)
  truthy(within(g.frame, UIParent), themeName .. ": the gallery is on the screen")
  for _, node in ipairs(descendants(g.frame, function(o) return visible(o) end)) do
    if rect(node) then truthy(within(node, g.frame), themeName .. ": something sticks out of the gallery") end
  end
  truthy(#g.rows >= 6, "rows")
  for r, row in ipairs(g.rows) do
    local kids = descendants(row, function(o) return o.parent == row and visible(o) end)
    truthy(#kids >= 1, "row " .. r .. " is empty")
    for i = 1, #kids do
      truthy(within(kids[i], row), themeName .. ": row " .. r .. " part " .. i .. " sticks out of its row")
      for j = i + 1, #kids do
        eq(overlap(kids[i], kids[j]), false, themeName .. ": row " .. r .. " parts " .. i .. " and " .. j .. " overlap")
      end
    end
    for k = r + 1, #g.rows do
      eq(overlap(row, g.rows[k]), false, themeName .. ": rows " .. r .. " and " .. k .. " overlap")
    end
  end
end

test("/mum gallery opens every widget in each theme with nothing overlapping in a row and all inside", function()
  MOCK.globals = EMOTES
  ellesmere()
  local ns, UI, Theme = loaded()
  fire("PLAYER_LOGIN")
  slash("gallery")
  local g = ns.Gallery
  truthy(g.frame, "built")
  for _, name in ipairs({ "storybook", "modern", "blizzard", "ellesmere" }) do
    eq(Theme.use(name), true, name)
    checkLayout(g, name)
  end
  eq(#g.list.items, 200)
  truthy(findText(g.frame, ns.L.GALLERY_PRIMARY)); truthy(findText(g.frame, ns.L.GALLERY_PLAIN))
  truthy(findText(g.frame, ns.L.GALLERY_DANGER))
  local before = UI.restyleCount()
  slash("gallery"); eq(visible(g.frame), false, "toggles closed")
  slash("gallery"); eq(visible(g.frame), true)
  eq(UI.restyleCount(), before, "built once")
end)

test("the gallery's theme dropdown switches the theme live", function()
  local ns, UI, Theme = loaded()
  ns.Gallery.open()
  local g = ns.Gallery
  eq(g.theme:get(), "auto")
  click(g.theme.frame)
  local list = UI.Menu.popup(1).list
  click(rowWithText(list, ns.L.THEME_MODERN))
  eq(Theme.current(), "modern"); eq(ns.Store.settings().theme, "modern")
  eq(g.theme:get(), "modern")
  checkLayout(g, "modern")
  Theme.use("blizzard")
  eq(g.theme:get(), "blizzard", "the dropdown follows a change made elsewhere")
end)

test("the gallery's menu, emote picker and pickers open from its buttons", function()
  MOCK.globals = EMOTES
  local ns, UI = loaded()
  ns.Store.addScene("Greeting")
  ns.Gallery.open()
  local g = ns.Gallery
  click(g.menuButton.frame)
  truthy(UI.Menu.isOpen())
  UI.Menu.close()
  click(g.emoteButton.frame)
  local p = ns.Pickers.popup()
  truthy(visible(p.frame))
  click(rowWithText(p.list, "bow"))
  truthy(findText(g.frame, ns.L("GALLERY_EMOTE", "bow")), "the button shows the pick")
  click(g.sceneButton.frame)
  click(rowWithText(UI.Menu.popup(1).list, "Greeting"))
  truthy(findText(g.frame, ns.L("GALLERY_PICKED", "Greeting")))
  click(g.insertButton.frame)
  click(rowWithText(UI.Menu.popup(1).list, ns.L["VAR_time"]))
  eq(g.textArea:get(), "{time}")
  truthy(findText(g.frame, "[" .. ns.L["VAR_time"] .. "]"), "the chip preview follows the text")
  press("ESCAPE", g.frame)
  eq(visible(g.frame), false, "Escape closes the gallery")
end)

----------------------------------------------------------------------------------------------------
-- /mum theme
----------------------------------------------------------------------------------------------------

test("/mum theme modern switches the theme and says so", function()
  local ns, _, Theme = loaded()
  slash("theme modern")
  eq(Theme.current(), "modern"); eq(ns.Store.settings().theme, "modern")
  eq(printed()[1], ns.L("SLASH_THEME_NOW", ns.L.THEME_MODERN))
  slash("theme BLIZZARD")
  eq(Theme.current(), "blizzard")
  printed()
  slash("theme nope")
  eq(Theme.current(), "blizzard")
  truthy(printed()[1]:find("nope", 1, true))
  slash("theme")
  local usage = printed()[1]
  truthy(usage:find("storybook", 1, true), "usage lists the themes")
  truthy(usage:find(ns.L.THEME_BLIZZARD, 1, true), "the theme chosen is named by its label")
  slash("theme auto"); printed()
  slash("theme")
  truthy(printed()[1]:find(ns.L.THEME_AUTO, 1, true), "auto is named as Automatic")
  slash("theme auto")
  eq(ns.Store.settings().theme, "auto"); eq(Theme.current(), "storybook")
end)

test("gallery and theme are reserved scene names", function()
  local ns = loaded()
  for _, name in ipairs({ "gallery", "Theme", "Theme park" }) do
    local scene, err = ns.Store.addScene(name)
    eq(scene, nil, name); eq(err, ns.L("SCENE_NAME_RESERVED"), name)
  end
end)

test("a scene picked in the gallery is named inert: a | in its name starts no escape", function()
  local ns, UI = loaded()
  ns.Store.addScene("Red|cffff0000Hot")
  ns.Gallery.open()
  local g = ns.Gallery
  click(g.sceneButton.frame)
  click(rowWithText(UI.Menu.popup(1).list, "Red||cffff0000Hot"))
  truthy(findText(g.frame, ns.L("GALLERY_PICKED", "Red|cffff0000Hot")), "shown as typed, no colour started")
  ns.Gallery.close()
end)
