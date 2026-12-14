-- The Escape-menu button, against a stand-in for the game's GameMenuFrame.
local function setup()
  MOCK.allowTemplates = true
  _G.GAMEMENU_OPTIONS = "Options"
  local ns = fresh()
  -- The frame model is installed by fresh(); build the menu after it.
  local menu = CreateFrame("Frame", "GameMenuFrame")
  menu.Layout = function() end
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
  eq(menu:GetHeight(), 0)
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
