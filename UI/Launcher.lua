local _, ns = ...

-- The way in from outside the window: a button on the minimap's edge (drag it round the edge; its
-- place is saved, and Settings can hide it) and, where the client has the addon compartment, an
-- entry there. Left click opens or closes the window, right click mutes or unmutes. Made when the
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
local DRAG_START = 4        -- the mouse moves this far before a press becomes a drag
local atan2 = math.atan2 or math.atan   -- Lua 5.1 has atan2; later ones take two arguments to atan

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function settings() return ns.Store.settings() end

-- What a click with this mouse button does.
local function act(button)
  if button == "RightButton" then
    ns.Slash.handle("mute")
  else
    ns.Window.toggle()
  end
end

local function tip()
  return L.WINDOW_TITLE .. "\n" .. L.LAUNCHER_LEFT .. "\n" .. (settings().muted and L.LAUNCHER_UNMUTE or L.LAUNCHER_MUTE)
    .. "\n" .. L.LAUNCHER_DRAG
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

  -- A press that moves becomes a drag round the edge; one that does not is a click.
  local press, dragging, dragged
  local function stop()
    b:SetScript("OnUpdate", nil)
    if dragging then
      dragged = true    -- the OnClick that follows the release is not a click
      ns.Store.setMinimap({ angle = settings().minimapAngle })
    end
    press, dragging = nil, false
  end
  local follow = Guard.wrap(function()
    if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then stop() return end
    if not press then return end
    local x, y = cursor()
    if not dragging and math.abs(x - press[1]) + math.abs(y - press[2]) < DRAG_START then return end
    dragging = true
    local mx, my = Minimap:GetCenter()
    if not mx then return end
    ns.Store.setMinimap({ angle = math.deg(atan2(y - my, x - mx)) })
    place()
  end, "Launcher.drag")
  script(b, "OnMouseDown", function(_, button)
    dragged = false
    if button ~= "LeftButton" then return end
    press, dragging = { cursor() }, false
    b:SetScript("OnUpdate", follow)
  end, "Launcher.down")
  script(b, "OnMouseUp", function()
    if press then follow() end
    stop()
  end, "Launcher.up")
  script(b, "OnHide", stop, "Launcher.hide")
  script(b, "OnClick", function(_, button)
    if dragged then dragged = false return end
    act(button)
  end, "Launcher.click")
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

function Launcher.init()
  if Launcher.done then return end
  Launcher.done = true
  if Minimap then makeButton() end
  registerCompartment()
end

ns.Bus.on("addon.loaded", Launcher.init)

ns.Launcher = Launcher
