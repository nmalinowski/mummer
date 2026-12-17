local _, ns = ...

-- The way in from outside the window: a button on the minimap's edge (drag it round the edge; its
-- place is saved, and Settings can hide it) and, where the client has the addon compartment, an
-- entry there, and a launcher for data bar addons (Titan Panel, ChocolateBar, Bazooka and the like)
-- wherever another addon has loaded LibDataBroker. Left click opens or closes the window, right
-- click mutes or unmutes; the tooltip
-- also names the key held for the wheel. Made when the
-- saved data has loaded. Lua 5.1 only.
local Launcher = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local ICON = "Interface\\AddOns\\Mummer\\Media\\icon"
local RING = "Interface\\AddOns\\Mummer\\Media\\ring"
local SIZE = 31
local OUTSIDE = 10          -- how far past the minimap's edge the button's middle sits
local atan2 = math.atan2 or math.atan   -- Lua 5.1 has atan2; later ones take two arguments to atan

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function settings() return ns.Store.settings() end

-- The two lines of the tooltip that change: what a right click does, and the wheel's key.
local function tipLines()
  local key = ns.Client.bindingText("MUMMER_WHEEL")
  return settings().muted and L.LAUNCHER_UNMUTE or L.LAUNCHER_MUTE,
    key and L("LAUNCHER_WHEEL", key) or L.LAUNCHER_NO_WHEEL
end

local function tip() return L("LAUNCHER_TOOLTIP", tipLines()) end

-- What a click with this mouse button does. A right click mutes or unmutes quietly: the new state
-- shows in the tooltip (redrawn if it is up) and in the window's sidebar, not in chat.
local function act(button, owner)
  if button == "RightButton" then
    ns.Store.setMuted(not settings().muted)
    if owner and GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(owner) then UI.Tooltip.show(owner, tip()) end
  else
    ns.Window.toggle()
  end
end

-- Put the button on the minimap's edge at the saved angle.
local function place()
  local b = Launcher.button
  local angle = math.rad(settings().minimapAngle or 225)
  local r = Minimap:GetWidth() / 2 + OUTSIDE
  b:ClearAllPoints()
  b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

-- The mouse in the minimap's units.
local function cursor()
  local x, y = GetCursorPosition()
  local scale = Minimap:GetEffectiveScale()
  if not scale or scale <= 0 then scale = 1 end
  return x / scale, y / scale
end

local function paint()
  local b = Launcher.button
  local r, g, bl = Theme.color("accent")
  b.ring:SetVertexColor(r, g, bl, 1)
end

local function makeButton()
  local b = CreateFrame("Button", "MummerMinimapButton", Minimap)
  Launcher.button = b
  b:SetSize(SIZE, SIZE)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(Minimap:GetFrameLevel() + 8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetTexture(ICON)
  b.icon:SetSize(SIZE - 10, SIZE - 10)
  b.icon:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.ring = b:CreateTexture(nil, "OVERLAY")
  b.ring:SetTexture(RING)
  b.ring:SetAllPoints(b)
  UI.Tooltip.attach(b, tip)
  UI.restyle(paint)

  -- A left-button drag (the game tells a drag from a click) moves it round the edge, following the
  -- mouse each frame only while the drag lasts; a drag is never a click.
  b:RegisterForDrag("LeftButton")
  local function follow()
    local mx, my = Minimap:GetCenter()
    if not mx then return end
    local x, y = cursor()
    ns.Store.setMinimap({ angle = math.deg(atan2(y - my, x - mx)) })
    place()
  end
  local following = Guard.wrap(follow, "Launcher.drag")
  local function stop()
    if not b:GetScript("OnUpdate") then return end
    b:SetScript("OnUpdate", nil)
    follow()
  end
  script(b, "OnDragStart", function()
    UI.Tooltip.hide(b)
    b:SetScript("OnUpdate", following)
  end, "Launcher.dragStart")
  script(b, "OnDragStop", stop, "Launcher.dragStop")
  script(b, "OnHide", function() b:SetScript("OnUpdate", nil) end, "Launcher.hide")
  script(b, "OnClick", function(self, button) act(button, self) end, "Launcher.click")
  place()
  b:SetShown(not settings().minimapHidden)
end

-- The addon compartment hands its function either (button, { buttonName = ... }, menu) or, in
-- the older form, (addonName, buttonName).
local function compartmentButton(a, b)
  if type(b) == "table" and type(b.buttonName) == "string" then return b.buttonName end
  if type(a) == "table" and type(a.buttonName) == "string" then return a.buttonName end
  if type(b) == "string" then return b end
  return "LeftButton"
end

local function registerCompartment()
  local compartment = AddonCompartmentFrame
  if type(compartment) ~= "table" or type(compartment.RegisterAddon) ~= "function" then return end
  compartment:RegisterAddon({
    text = L.WINDOW_TITLE,
    icon = ICON,
    notCheckable = true,
    registerForAnyClick = true,
    func = Guard.wrap(function(a, b) act(compartmentButton(a, b)) end, "Launcher.compartment"),
    funcOnEnter = Guard.wrap(function(button)
      if type(button) == "table" and button.GetObjectType then UI.Tooltip.show(button, tip()) end
    end, "Launcher.compartment"),
    funcOnLeave = Guard.wrap(function(button)
      if type(button) == "table" and button.GetObjectType then UI.Tooltip.hide(button) end
    end, "Launcher.compartment"),
  })
end

-- Show or hide the minimap button (saved).
function Launcher.setHidden(hidden)
  hidden = hidden and true or false
  ns.Store.setMinimap({ hidden = hidden })
  if Launcher.button then
    if not hidden then place() end
    Launcher.button:SetShown(not hidden)
  end
end

-- LibDataBroker, if another addon has loaded it: Mummer ships no libraries of its own.
local function broker()
  if type(LibStub) ~= "table" and type(LibStub) ~= "function" then return nil end
  local ok, ldb = pcall(LibStub, "LibDataBroker-1.1", true)
  if ok and type(ldb) == "table" and type(ldb.NewDataObject) == "function" then return ldb end
end

-- The data bar launcher: made once, when LibDataBroker is there (at load, or once every addon has
-- loaded, for one that loads after Mummer). Returns whether it exists.
function Launcher.registerBroker()
  if Launcher.brokerObject then return true end
  local ldb = broker()
  if not ldb then return false end
  local ok, object = pcall(ldb.NewDataObject, ldb, "Mummer", {
    type = "launcher",
    label = L.WINDOW_TITLE,
    icon = ICON,
    OnClick = Guard.wrap(function(frame, button) act(button) end, "Launcher.broker"),
    OnTooltipShow = Guard.wrap(function(tooltip)
      if type(tooltip) ~= "table" or type(tooltip.AddLine) ~= "function" then return end
      for text in L("LAUNCHER_BROKER_TOOLTIP", tipLines()):gmatch("[^\n]+") do tooltip:AddLine(text) end
    end, "Launcher.brokerTip"),
  })
  if ok and object then Launcher.brokerObject = object end
  return Launcher.brokerObject ~= nil
end

function Launcher.init()
  if Launcher.done then return end
  Launcher.done = true
  if Minimap then makeButton() end
  registerCompartment()
  Launcher.registerBroker()
end

ns.Bus.on("addon.loaded", Launcher.init)
ns.Client.listen("PLAYER_LOGIN", function() if Launcher.done then Launcher.registerBroker() end end)

ns.Launcher = Launcher
