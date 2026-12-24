-- The Escape-menu button, against a stand-in for the game's GameMenuFrame.
local function setup()
  MOCK.allowTemplates = true
  _G.GAMEMENU_OPTIONS = "Options"
  local ns = fresh()
  -- The frame model is installed by fresh(); build the menu after it.
  local menu = CreateFrame("Frame", "GameMenuFrame")
  -- The game's Layout places every pooled button again; a test that needs that sets menu.relayout.
  menu.Layout = function() if menu.relayout then menu.relayout() end end
  menu.Hide = function() menu.hidden = true end
  local anchor = CreateFrame("Button", "GameMenuOptionsButton", menu)
  anchor.text = GAMEMENU_OPTIONS or "Options"
  anchor.width, anchor.height = 200, 35
  function anchor:GetText() return self.text end
  function anchor:GetWidth() return self.width end
  function anchor:GetHeight() return self.height end
  menu.buttonPool = { EnumerateActive = function()
    local i = 0
    return function()
      i = i + 1
      if i == 1 then return anchor end
    end
  end }
  _G.HideUIPanel = function(f) f.hidden = true end
  ns.Store.load({}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  return ns, menu, _G.MummerGameMenuButton
end

test("the Escape menu gains a Mummer button below the game's own buttons", function()
  local ns, menu, button = setup()
  truthy(button, "the button was created")
  eq(button:GetText(), ns.L.GAMEMENU_MUMMER)
  menu.Layout()
  eq(button:IsShown(), true)
  eq(button:GetWidth(), 200)
  eq(button:GetHeight(), 35)
end)

test("clicking the Escape-menu button closes the menu and opens Settings", function()
  local ns, menu, button = setup()
  local opened
  ns.Window.open = function(view) opened = view end
  click(button)
  eq(menu.hidden, true, "the game menu closed")
  tick(0)
  eq(opened, "settings", "the settings page opened")
end)

test("with EllesmereUI's menu button showing, Mummer chains below it instead of overlapping", function()
  local ns, menu, button = setup()
  local eui = CreateFrame("Button", "EllesmereUI_GameMenuButton", menu)
  eui:SetSize(200, 35)
  menu.Layout()
  local point, relativeTo = button:GetPoint()
  eq(relativeTo, eui, "anchored below EllesmereUI's button")
  eq(button:IsShown(), true)
  eq(menu:GetHeight(), 47, "the frame grows by our button so it is not clipped away")
  menu.Layout()
  eq(menu:GetHeight(), 47, "a second Layout (before the other hooks reset it) does not grow it twice")
end)

test("the height is re-applied after a later Layout hook resets it", function()
  local ns, menu, button = setup()
  menu.Layout()
  -- Stand in for another addon whose Layout hook runs after Mummer's and restores its own height.
  hooksecurefunc(menu, "Layout", function() menu:SetHeight(0) end)
  menu.Layout()
  eq(menu:GetHeight(), 0, "the later hook reset the height")
  tick(0)
  eq(menu:GetHeight(), 47, "the deferred pass restores the grown height")
  eq(button:IsShown(), true)
end)

test("a later hook that needs more room is added to, not shrunk back", function()
  local ns, menu, button = setup()
  -- Three menu buttons' worth of extra height, more than Mummer's own 47.
  hooksecurefunc(menu, "Layout", function() menu:SetHeight(120) end)
  menu.Layout()
  eq(menu:GetHeight(), 120)
  tick(0)
  eq(menu:GetHeight(), 167, "Mummer adds its button's height to the taller menu")
  eq(button:IsShown(), true)
end)

test("the menu's own buttons below ours move down, so ours never hides under one", function()
  local ns, menu, button = setup()
  local options = CreateFrame("Button", "GM_Options", menu)
  options:SetSize(200, 35)
  options.layoutIndex = 1
  options:SetPoint("TOP", menu, "TOP", 0, -100)
  function options:GetText() return GAMEMENU_OPTIONS end
  local addons = CreateFrame("Button", "GM_AddOns", menu)
  addons:SetSize(200, 35)
  addons.layoutIndex = 2
  addons:SetPoint("TOP", options, "BOTTOM", 0, -12)
  function addons:GetText() return "AddOns" end
  menu.buttonPool = { EnumerateActive = function()
    local list, i = { options, addons }, 0
    return function() i = i + 1 return list[i] end
  end }
  menu.Layout()
  local point, _, _, _, y = addons:GetPoint(1)
  eq(point, "TOP")
  eq(y, -12 - 47, "shifted down by our button's height plus the gap")
  eq(button:GetPoint(1), "TOP")
end)

test("in combat the Escape-menu button stays hidden", function()
  local ns, menu, button = setup()
  WORLD.combat = true
  menu.Layout()
  eq(button:IsShown(), false)
end)

-- The game's own Layout puts every pooled button back where it belongs; ours must then move them
-- down by exactly one button's room however many times it runs (Layout hook, OnShow, next frame).
test("running the layout again and again leaves the menu's buttons where one pass put them", function()
  local ns, menu, button = setup()
  local options = CreateFrame("Button", "GM_Options2", menu)
  options:SetSize(200, 35)
  options.layoutIndex = 1
  function options:GetText() return GAMEMENU_OPTIONS end
  local addons = CreateFrame("Button", "GM_AddOns2", menu)
  addons:SetSize(200, 35)
  addons.layoutIndex = 2
  function addons:GetText() return "AddOns" end
  -- Stand in for the game's vertical layout: each button at a fixed spot from the menu's top.
  local blizzardLayout = function()
    options:ClearAllPoints(); options:SetPoint("TOP", menu, "TOP", 0, -100)
    addons:ClearAllPoints(); addons:SetPoint("TOP", menu, "TOP", 0, -147)
  end
  blizzardLayout()
  menu.buttonPool = { EnumerateActive = function()
    local list, i = { options, addons }, 0
    return function() i = i + 1 return list[i] end
  end }
  -- The game's Layout puts the buttons back and sets the menu's height from them.
  menu.relayout = function() blizzardLayout(); menu:SetHeight(0) end
  for _ = 1, 3 do
    menu.Layout()
    menu:GetScript("OnShow")(menu)
    tick(0)
  end
  local _, _, _, _, y = addons:GetPoint(1)
  eq(y, -147 - 47, "moved down once, not once per pass")
  local _, _, _, _, optionsY = options:GetPoint(1)
  eq(optionsY, -100, "the anchor itself never moves")
  eq(menu:GetHeight(), 47, "the menu grew once")
  -- The game lays the menu out afresh (as on every opening): the base is read again.
  blizzardLayout()
  menu.Layout()
  menu:GetScript("OnShow")(menu)
  tick(0)
  _, _, _, _, y = addons:GetPoint(1)
  eq(y, -147 - 47, "after the game's own layout, still one button's room lower")
end)

test("a later Layout hook's reset is re-grown once, not again on the next pass", function()
  local ns, menu, button = setup()
  hooksecurefunc(menu, "Layout", function() menu:SetHeight(120) end)
  menu.Layout()
  tick(0)
  eq(menu:GetHeight(), 167)
  menu:GetScript("OnShow")(menu)
  tick(0)
  eq(menu:GetHeight(), 167, "a pass with nothing reset leaves the height alone")
end)

-- The older menu (before the Classic clients moved to the pooled one): no button pool, no Layout;
-- named buttons chained one below the other, placed (and the frame's height set) by
-- GameMenuFrame_UpdateVisibleButtons on every opening.
local function classicSetup(inCombat)
  MOCK.allowTemplates = true
  _G.GAMEMENU_OPTIONS = "Options"
  local ns = fresh()
  WORLD.combat = inCombat
  local menu = CreateFrame("Frame", "GameMenuFrame")
  menu.Hide = function() menu.hidden = true end
  local names = { "GameMenuButtonHelp", "GameMenuButtonOptions", "GameMenuButtonUIOptions", "GameMenuButtonLogout" }
  local made = {}
  for i, name in ipairs(names) do
    local b = CreateFrame("Button", name, menu)
    b:SetSize(144, 21)
    made[i] = b
  end
  _G.GameMenuFrame_UpdateVisibleButtons = function()
    made[1]:ClearAllPoints(); made[1]:SetPoint("TOP", menu, "TOP", 0, -30)
    made[2]:ClearAllPoints(); made[2]:SetPoint("TOP", made[1], "BOTTOM", 0, -1)
    made[4]:ClearAllPoints(); made[4]:SetPoint("TOP", made[3], "BOTTOM", 0, -16)
    menu:SetHeight(200)
  end
  made[3]:SetPoint("TOP", made[2], "BOTTOM", 0, -1)
  _G.GameMenuFrame_UpdateVisibleButtons()
  menu:SetScript("OnShow", function() GameMenuFrame_UpdateVisibleButtons() end)
  _G.HideUIPanel = function(f) f.hidden = true end
  ns.Store.load({}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  return ns, menu, _G.MummerGameMenuButton, made
end

test("on the older menu without a pool the button goes below Options, from the named buttons", function()
  local ns, menu, button, made = classicSetup()
  truthy(button, "the button was created")
  local open = function() menu:GetScript("OnShow")(menu); tick(0) end
  open()
  eq(button:IsShown(), true)
  local _, relativeTo, _, _, y = button:GetPoint(1)
  eq(relativeTo, made[2], "chained below the Options button")
  eq(y, -1, "with the same gap as the game's own buttons")
  eq(button:GetWidth(), 144)
  eq(button:GetHeight(), 21)
  local _, rel3, _, _, y3 = made[3]:GetPoint(1)
  eq(rel3, made[2])
  eq(y3, -1 - 22, "the next button moved down by ours")
  eq(menu:GetHeight(), 222, "the frame grew by our button")
  open(); open()
  _, _, _, _, y3 = made[3]:GetPoint(1)
  eq(y3, -1 - 22, "opening the menu again moves nothing further")
  eq(menu:GetHeight(), 222, "nor grows it again")
  local _, rel4, _, _, y4 = made[4]:GetPoint(1)
  eq(rel4, made[3]); eq(y4, -16, "buttons further down follow their chain untouched")
end)

test("on the older menu in combat the menu is left alone", function()
  local ns, menu, button, made = classicSetup(true)
  menu:GetScript("OnShow")(menu); tick(0)
  eq(button:IsShown(), false)
  local _, _, _, _, y3 = made[3]:GetPoint(1)
  eq(y3, -1, "no game button was moved")
  eq(menu:GetHeight(), 200, "nor the frame grown")
end)

-- The game's button pool hands its buttons out again on every opening, in no fixed order: the
-- button that was Shop last time can be Log Out this time. The anchor is found by label each time.
test("a pooled button reused for another label is not kept as the anchor", function()
  local ns, menu, button = setup()
  _G.BLIZZARD_STORE = "Shop"
  local pooled = {}
  for i = 1, 3 do
    local b = CreateFrame("Button", "GM_Pooled" .. i, menu)
    b:SetSize(200, 36)
    function b:GetText() return self.label end
    pooled[i] = b
  end
  local function deal(labels)
    for i, b in ipairs(pooled) do
      b.label, b.layoutIndex = labels[i][1], labels[i][2]
      b:ClearAllPoints(); b:SetPoint("TOP", menu, "TOP", 0, -48 - 36 * (b.layoutIndex - 1))
    end
  end
  menu.buttonPool = { EnumerateActive = function()
    local i = 0
    return function() i = i + 1 return pooled[i] end
  end }
  deal({ { "Options", 1 }, { "Shop", 2 }, { "Log Out", 3 } })
  menu.Layout()
  local _, relativeTo = button:GetPoint(1)
  eq(relativeTo, pooled[2], "below Shop")
  -- The menu opens again and the pool deals its buttons out in another order.
  deal({ { "Log Out", 3 }, { "Options", 1 }, { "Shop", 2 } })
  menu.Layout()
  _, relativeTo = button:GetPoint(1)
  eq(relativeTo, pooled[3], "below the button that is Shop now, not the one that was")
  local _, _, _, _, y = pooled[1]:GetPoint(1)
  eq(y, -48 - 72 - 48, "Log Out moved down to make room")
end)

-- The menu as every current client builds it (Retail, the Classic clients, Forever): pooled
-- buttons that the game's Layout stacks from the frame's top (48 down, no spacing, 20 more before a
-- new section, 34 below the last), setting the frame's height from them; Layout runs from OnShow.
-- opts.offBy: the frame reads its height back this far off what was set, as a game frame's size can
-- be rounded. opts.whatsNew: a What's New button shows on the first opening only.
local function pooledMenu(withEllesmere, ellesmereFirst, buttonHeight, opts)
  opts = opts or {}
  local h = buttonHeight or 36
  MOCK.allowTemplates = true
  _G.GAMEMENU_OPTIONS = "Options"
  _G.BLIZZARD_STORE = "Shop"
  local ns = fresh()
  local menu = CreateFrame("Frame", "GameMenuFrame")
  menu:SetPoint("TOP", nil, "TOP", 0, -100)
  menu:SetWidth(260)
  menu.bottomPadding = 34
  if opts.offBy then
    local setHeight = menu.SetHeight
    menu.SetHeight = function(self, height) setHeight(self, height + opts.offBy) end
  end
  menu:Hide()
  local pooled = {}
  local function add(label, section)
    local b = CreateFrame("Button", "GM_" .. label:gsub(" ", ""), menu)
    b:SetSize(h == 36 and 200 or 144, h)
    b.label, b.layoutIndex, b.topPadding = label, #pooled + 1, section and 20 or nil
    function b:GetText() return self.label end
    pooled[#pooled + 1] = b
    return b
  end
  add("Options"); add("Shop"); add("AddOns", true)
  local whatsNew = opts.whatsNew and add("What's New")
  add("Edit Mode"); add("Macros"); add("Log Out", true)
  menu.buttonPool = { EnumerateActive = function()
    local i = 0
    return function() i = i + 1 return pooled[i] end
  end }
  menu.Layout = function(self)
    local top = 48
    for _, b in ipairs(pooled) do
      top = top + (b.topPadding or 0)
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", 28, -top)
      top = top + h
    end
    self:SetHeight(top + 34)
  end
  menu:SetScript("OnShow", function(self) self:Layout() end)
  -- A stand-in for EllesmereUI's own button: 12 under Shop, the game's buttons after Shop moved
  -- down 40 for it, and the frame set to the height EllesmereUI saw on its first Layout plus 40.
  local eui
  local function hookEllesmere()
    eui = CreateFrame("Button", "EllesmereUI_GameMenuButton", menu)
    eui:SetSize(200, 35)
    local base
    hooksecurefunc(menu, "Layout", function()
      local shop = pooled[2]
      eui:SetSize(shop:GetWidth(), shop:GetHeight())
      eui:ClearAllPoints(); eui:SetPoint("TOP", shop, "BOTTOM", 0, -12)
      for _, b in ipairs(pooled) do
        if b.layoutIndex > shop.layoutIndex then
          local p, rel, rp, x, y = b:GetPoint(1)
          b:ClearAllPoints(); b:SetPoint(p, rel, rp, x, y - 40)
        end
      end
      base = base or menu:GetHeight()
      menu:SetHeight(base + 40)
    end)
  end
  if withEllesmere and ellesmereFirst then hookEllesmere() end
  _G.HideUIPanel = function(f) f:Hide() end
  ns.Store.load({}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  -- EllesmereUI makes its buttons at login, after Mummer has hooked the menu as it loaded.
  if withEllesmere and not ellesmereFirst then hookEllesmere() end
  local function open()
    menu:Hide(); menu:Show(); tick(0)
    -- What's New is dealt out on the first opening only.
    if whatsNew and whatsNew:IsShown() then
      whatsNew:Hide()
      for i, b in ipairs(pooled) do if b == whatsNew then table.remove(pooled, i) break end end
    end
  end
  return ns, menu, _G.MummerGameMenuButton, pooled, eui, open
end

-- Whether two buttons share any height on screen.
local function overlaps(a, b)
  return a:GetBottom() < b:GetTop() and b:GetBottom() < a:GetTop()
end

local function checkClear(button, pooled, eui, label)
  for _, b in ipairs(pooled) do
    eq(overlaps(button, b), false, label .. ": Mummer's button is clear of " .. b.label)
    if eui then eq(overlaps(eui, b), false, label .. ": EllesmereUI's button is clear of " .. b.label) end
  end
  if eui then eq(overlaps(button, eui), false, label .. ": clear of EllesmereUI's button") end
end

for _, case in ipairs({ { "after Mummer's", false }, { "before Mummer's", true } }) do
  test("under EllesmereUI's button (its Layout hook " .. case[1] .. ") the AddOns button moves down to make room", function()
    local ns, menu, button, pooled, eui, open = pooledMenu(true, case[2])
    local addons, logout = pooled[3], pooled[6]
    for pass = 1, 3 do
      open()
      local label = "opening " .. pass
      eq(button:IsShown(), true, label)
      eq(select(2, button:GetPoint(1)), eui, label .. ": chained under EllesmereUI's button")
      checkClear(button, pooled, eui, label)
      eq(button:GetTop(), eui:GetBottom() - 12, label .. ": 12 under EllesmereUI's button")
      eq(button:GetBottom() - addons:GetTop(), 12, label .. ": AddOns 12 below ours, as below EllesmereUI's")
      eq(logout:GetBottom() - menu:GetBottom(), 34, label .. ": the last button keeps the menu's own margin")
    end
  end)
end

for _, size in ipairs({ { "Retail's", 36 }, { "the Classic clients'", 21 } }) do
test("without another addon's buttons (" .. size[1] .. " button size), ours goes under Shop and every button after it moves down", function()
  local ns, menu, button, pooled, _, open = pooledMenu(false, false, size[2])
  local shop, addons, logout = pooled[2], pooled[3], pooled[6]
  for pass = 1, 3 do
    open()
    local label = "opening " .. pass
    eq(button:GetHeight(), size[2], label .. ": as tall as the game's buttons")
    eq(select(2, button:GetPoint(1)), shop, label .. ": chained under Shop")
    checkClear(button, pooled, nil, label)
    eq(button:GetBottom() - addons:GetTop(), 20, label .. ": AddOns keeps its section gap below ours")
    eq(logout:GetBottom() - menu:GetBottom(), 34, label .. ": the last button keeps the menu's own margin")
  end
end)
end

test("if another addon replaces Layout and our hook is lost, opening the menu still makes room", function()
  local ns, menu, button, pooled, _, open = pooledMenu(false)
  open()
  -- Another addon puts a plain Layout back, dropping every hook on it.
  menu.Layout = function(self)
    local top = 48
    for _, b in ipairs(pooled) do
      top = top + (b.topPadding or 0)
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", 28, -top)
      top = top + 36
    end
    self:SetHeight(top + 34)
  end
  for pass = 1, 2 do
    open()
    checkClear(button, pooled, nil, "opening " .. pass)
    eq(pooled[6]:GetBottom() - menu:GetBottom(), 34, "opening " .. pass .. ": the menu grew by our button")
  end
end)

test("a relayout while the menu is open (a store or trial event) makes room once and grows the frame next frame", function()
  local ns, menu, button, pooled, eui, open = pooledMenu(true)
  open()
  menu:Layout()
  tick(0)
  checkClear(button, pooled, eui, "after the relayout")
  eq(button:GetBottom() - pooled[3]:GetTop(), 12)
  eq(pooled[6]:GetBottom() - menu:GetBottom(), 34)
end)

-- Whether two heights are the same to within the game's rounding.
local function near(a, b) return math.abs(a - b) < 0.05 end

test("the menu fits its buttons even when its height reads back a hair off what was set", function()
  for _, first in ipairs({ false, true }) do
    local ns, menu, button, pooled, eui, open = pooledMenu(true, first, 36, { offBy = 0.001 })
    for pass = 1, 3 do
      open()
      tick(0); tick(0)
      local label = "opening " .. pass .. (first and ", EllesmereUI hooked first" or "")
      checkClear(button, pooled, eui, label)
      local margin = pooled[#pooled]:GetBottom() - menu:GetBottom()
      eq(near(margin, 34), true, label .. ": no empty strip below Log Out (margin " .. margin .. ")")
    end
  end
end)

test("the menu fits its buttons when EllesmereUI kept the height of a busier first opening", function()
  local ns, menu, button, pooled, eui, open = pooledMenu(true, false, 36, { whatsNew = true })
  for pass = 1, 3 do
    open()
    local label = "opening " .. pass
    checkClear(button, pooled, eui, label)
    local margin = pooled[#pooled]:GetBottom() - menu:GetBottom()
    eq(near(margin, 34), true, label .. ": no empty strip below Log Out (margin " .. margin .. ")")
  end
end)

test("copyArt applies atlases via Set*Atlas instead of Set*Texture", function()
  local ns, menu, button, pooled, _, open = pooledMenu(false)
  local atlasCalls, texCalls = {}, {}
  button.SetNormalAtlas = function(_, a) atlasCalls.normal = a end
  button.SetPushedAtlas = function(_, a) atlasCalls.pushed = a end
  button.SetNormalTexture = function(_, t) if t ~= nil then texCalls.normal = t end end
  pooled[2].GetNormalTexture = function() return { GetAtlas = function() return "128-RedButton" end, GetTexture = function() return 999 end } end
  pooled[2].GetPushedTexture = function() return { GetAtlas = function() return "128-RedButton-Pressed" end } end
  open()
  eq(atlasCalls.normal, "128-RedButton")
  eq(atlasCalls.pushed, "128-RedButton-Pressed")
  eq(texCalls.normal, nil, "atlas name was not passed to SetNormalTexture")
end)
