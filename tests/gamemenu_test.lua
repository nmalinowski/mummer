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
  menu.Layout()
  local point, relativeTo = button:GetPoint()
  eq(relativeTo, eui, "anchored below EllesmereUI's button")
  eq(button:IsShown(), true)
end)

test("in combat the Escape-menu button stays hidden", function()
  local ns, menu, button = setup()
  WORLD.combat = true
  menu.Layout()
  eq(button:IsShown(), false)
end)
