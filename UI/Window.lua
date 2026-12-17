local _, ns = ...

-- The voice book window: one movable, resizable frame with a title bar, the sidebar on the left
-- and the view in front on the right (the scene page, Wheel, Activity or Settings). Built on the
-- first open, never before; opening it needs the saved data. It is an ordinary frame (not secure),
-- so it opens and closes in combat too. Escape closes it through UISpecialFrames once nothing else
-- (a focused edit box, an open menu) has taken the key. Lua 5.1 only.
local Window = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local NAME = "MummerWindow"
local SIDEBAR_W = 190
local MIN_W, MAX_W, MIN_H, MAX_H = 720, 1400, 460, 1000
local MIN_SCALE, MAX_SCALE = 0.6, 1.5
local GRIP = 16
local GRIP_LEVEL = 100          -- above whatever a view builds in the content area
local LOGO = "Interface\\AddOns\\Mummer\\Media\\logo"
-- The logo is a wide picture centred in a square texture: these rows hold it (tools/make_textures.js
-- prints them), so it is drawn at its own shape, not squeezed into a square.
local LOGO_TOP, LOGO_BOTTOM = 0.1368, 0.8624

local views = {}      -- name -> { build, show, refresh, frame }
local current         -- the name of the view in front

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function clamp(v, lo, hi)
  if type(v) ~= "number" or v ~= v then return lo end
  if v < lo then return lo elseif v > hi then return hi end
  return v
end

local function ready() return ns.Store.ready ~= nil and ns.Store.ready() end
local closedForCombat = false   -- closed when combat started, to come back when it ends
local function saved() return ns.Store.settings().window end

-- The screen's size in the window's own units.
local function screenSize(f)
  local ratio = UIParent:GetEffectiveScale() / f:GetEffectiveScale()
  return UIParent:GetWidth() * ratio, UIParent:GetHeight() * ratio
end

-- A top left that keeps the window on the screen; a window larger than the screen keeps its top
-- left corner on it.
local function onScreen(f, x, y)
  local w, h = f:GetWidth(), f:GetHeight()
  local sw, sh = screenSize(f)
  if x + w > sw then x = sw - w end
  if x < 0 then x = 0 end
  if y - h < 0 then y = h end
  if y > sh then y = sh end
  return x, y
end

local function pin(f, x, y)
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
end

-- Size, scale and place from the saved settings, kept on the screen.
local function place()
  local f, win = Window.frame, saved()
  f:SetScale(clamp(win.scale, MIN_SCALE, MAX_SCALE))
  local w, h = clamp(win.w, MIN_W, MAX_W), clamp(win.h, MIN_H, MAX_H)
  f:SetSize(w, h)
  local x, y = win.x, win.y
  if type(x) ~= "number" or type(y) ~= "number" then
    local sw, sh = screenSize(f)
    x, y = (sw - w) / 2, (sh + h) / 2
  end
  pin(f, onScreen(f, x, y))
end

-- After a move or a resize by the player: hold the window by its top left and remember it all.
local function remember()
  local f = Window.frame
  local w, h = clamp(f:GetWidth(), MIN_W, MAX_W), clamp(f:GetHeight(), MIN_H, MAX_H)
  if w ~= f:GetWidth() or h ~= f:GetHeight() then f:SetSize(w, h) end
  local x, y = f:GetLeft(), f:GetTop()
  if not (x and y) then return end
  pin(f, x, y)
  ns.Store.setWindow({ x = x, y = y, w = w, h = h, scale = f:GetScale() })
end

local function updateEmpty()
  if not Window.empty then return end
  Window.empty.frame:SetShown(current == "scene" and ns.Sidebar.selected() == nil)
end

-- Bring a view to the front: built on its first use, shown with arg (and opts).
local function bring(name, arg, opts)
  current = name
  for other, v in pairs(views) do
    if other ~= name and v.frame then v.frame:Hide() end
  end
  local v = views[name]
  if v then
    if not v.frame and v.build then
      v.frame = v.build(Window.content)
      if v.frame and v.frame:GetNumPoints() == 0 then v.frame:SetAllPoints(Window.content) end
    end
    if v.frame then v.frame:Show() end
    if v.show then v.show(arg, opts) end
  end
  ns.Sidebar.setNav(name)
  updateEmpty()
end

-- Draw everything again from the saved data: the sidebar, and the view in front. When the scene
-- shown went away (deleted, another voice), the sidebar has chosen another and the page follows.
local function render()
  if not (Window.frame and Window.frame:IsShown()) then return end
  local changed = ns.Sidebar.refresh()
  local v = views[current]
  if current == "scene" and changed then
    bring("scene", ns.Sidebar.selected())
  elseif v and v.frame and v.refresh then
    v.refresh()
  end
  updateEmpty()
end

local function layout()
  local f = Window.frame
  local e = UI.px(Theme.metric("edge"), f)
  local gap = Theme.metric("gap")
  local bar = Theme.metric("titleBar")
  local title = Window.title
  title:ClearAllPoints()
  title:SetPoint("TOPLEFT", f, "TOPLEFT", e, -e)
  title:SetPoint("TOPRIGHT", f, "TOPRIGHT", -e, -e)
  title:SetHeight(bar)
  Window.logo:SetSize((bar - 6) / (LOGO_BOTTOM - LOGO_TOP), bar - 6)
  Window.logo:ClearAllPoints()
  Window.logo:SetPoint("LEFT", title, "LEFT", gap, 0)
  Window.titleLabel.frame:ClearAllPoints()
  Window.titleLabel.frame:SetPoint("LEFT", Window.logo, "RIGHT", gap, 0)
  Window.closeButton.frame:ClearAllPoints()
  Window.closeButton.frame:SetPoint("RIGHT", title, "RIGHT", -gap / 2, 0)
  local side = Window.sidebar
  side:ClearAllPoints()
  side:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, 0)
  side:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", e, e)
  side:SetWidth(SIDEBAR_W)
  local content = Window.content
  content:ClearAllPoints()
  content:SetPoint("TOPLEFT", side, "TOPRIGHT", 0, 0)
  content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -e, e)
  local grip = Window.grip
  grip:ClearAllPoints()
  grip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -e, e)
  for _, dot in ipairs(Window.gripDots) do UI.fillColor(dot, "muted") end
  local pad = Theme.metric("pad")
  local empty = Window.empty.frame
  empty:ClearAllPoints()
  empty:SetPoint("TOPLEFT", content, "TOPLEFT", pad, -3 * pad)
  empty:SetPoint("TOPRIGHT", content, "TOPRIGHT", -pad, -3 * pad)
end

local function build()
  local f = CreateFrame("Frame", NAME, UIParent)
  Window.frame = f
  f:Hide()
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:EnableMouse(true)          -- a click on it does not fall through to the world
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:SetResizable(true)
  if f.SetResizeBounds then
    f:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
  elseif f.SetMinResize then
    f:SetMinResize(MIN_W, MIN_H)
    if f.SetMaxResize then f:SetMaxResize(MAX_W, MAX_H) end
  end
  Window.border = UI.border(f, "line", "bg", "bg")
  if type(UISpecialFrames) == "table" and not UI.popupOpen() then table.insert(UISpecialFrames, NAME) end

  -- The title bar: drag it to move the window.
  local title = CreateFrame("Frame", nil, f)
  Window.title = title
  Window.titleBorder = UI.border(title, nil, "title", "title")
  title:EnableMouse(true)
  script(title, "OnMouseDown", function(_, button)
    if button == "LeftButton" then f:StartMoving() end
  end, "Window.move")
  script(title, "OnMouseUp", function()
    f:StopMovingOrSizing()
    remember()
  end, "Window.moved")
  Window.logo = title:CreateTexture(nil, "ARTWORK")
  Window.logo:SetTexture(LOGO)
  Window.logo:SetTexCoord(0, 1, LOGO_TOP, LOGO_BOTTOM)
  Window.titleLabel = UI.Label(title, { text = L.WINDOW_TITLE, font = "head", color = "titleInk" })
  Window.closeButton = UI.IconButton(title, { glyph = L.GLYPH_CLOSE, color = "titleInk", tooltip = L.CLOSE,
                                              onClick = function() Window.close() end })

  Window.sidebar = ns.Sidebar.build(f)
  local content = CreateFrame("Frame", nil, f)
  Window.content = content
  Window.contentBorder = UI.border(content, nil, "page", "page")
  Window.empty = UI.Label(content, { text = L.NO_SCENES, color = "muted", wrap = true, justify = "CENTER" })
  Window.empty.frame:Hide()

  -- The grip in the bottom right corner: drag it to resize.
  local grip = CreateFrame("Frame", nil, f)
  Window.grip = grip
  grip:SetSize(GRIP, GRIP)
  grip:SetFrameLevel(f:GetFrameLevel() + GRIP_LEVEL)
  grip:EnableMouse(true)
  Window.gripDots = {}
  for i = 1, 3 do   -- three dots on the diagonal
    for j = 1, i do
      local dot = grip:CreateTexture(nil, "OVERLAY")
      dot:SetSize(2, 2)
      dot:SetPoint("BOTTOMRIGHT", grip, "BOTTOMRIGHT", -3 - (i - j) * 4, 3 + (j - 1) * 4)
      Window.gripDots[#Window.gripDots + 1] = dot
    end
  end
  UI.Tooltip.attach(grip, L.RESIZE_TIP)
  script(grip, "OnMouseDown", function(_, button)
    if button == "LeftButton" then f:StartSizing("BOTTOMRIGHT") end
  end, "Window.size")
  script(grip, "OnMouseUp", function()
    f:StopMovingOrSizing()
    remember()
  end, "Window.sized")

  -- A move or a resize cut short by the window closing still ends.
  -- A menu or question left up when the window closes goes with it, unanswered.
  script(f, "OnHide", function()
    f:StopMovingOrSizing()
    UI.Menu.close()
    UI.closeConfirm()
  end, "Window.hide")
  UI.restyle(layout)
  place()
end

----------------------------------------------------------------------------------------------------
-- Public
----------------------------------------------------------------------------------------------------

-- Register a view: def = { build = fn(parent) -> frame, show = fn(arg, opts), refresh = fn() }.
-- build runs on the view's first use, with the content area as parent (a frame it returns with no
-- anchors fills the area); show each time the view is brought to the front; refresh when the saved
-- data, the in-character state or the theme changes while it is in front.
function Window.view(name, def)
  if type(name) ~= "string" or type(def) ~= "table" then return end
  local function wrap(fn, what)
    if type(fn) ~= "function" then return nil end
    return Guard.wrap(fn, "Window." .. name .. "." .. what)
  end
  local old = views[name]
  views[name] = { build = wrap(def.build, "build"), show = wrap(def.show, "show"), refresh = wrap(def.refresh, "refresh"),
                  frame = old and old.frame }
end

-- Window.welcome: true while the first-run welcome is up on the scene page (each open until
-- settings.seenWelcome is saved); ScenePage.dismissWelcome() puts it away.
Window.welcome = false

function Window.isOpen()
  return Window.frame ~= nil and Window.frame:IsShown() and true or false
end

-- The name of the view in front ("scene" until another is opened).
function Window.current() return current end

-- Open the window with a view in front: view (nil: the one in front before, at first "scene"),
-- arg for its show (for "scene", the scene id; nil: the one selected), opts passed on to show.
-- Prints NOT_READY and does nothing before the saved data has loaded.
function Window.open(view, arg, opts)
  closedForCombat = false
  if not ready() then
    print(L.NOT_READY)
    return false
  end
  if not Window.frame then build() end
  -- Until the player has dismissed the welcome (or made or changed something with the window
  -- open), the scene page shows it each time the window opens.
  Window.welcome = not ns.Store.settings().seenWelcome
  Window.frame:Show()
  Window.frame:Raise()
  ns.Sidebar.refresh()
  view = view or current or "scene"
  if view == "scene" then
    if arg ~= nil then ns.Sidebar.select(arg) end
    arg = ns.Sidebar.selected()
  end
  bring(view, arg, opts)
  if ns.Setup then ns.Setup.maybeOpen() end   -- the first-run setup, once per account
  if ns.News then ns.News.maybeOpen() end     -- What's new, once per release
  return true
end

-- Open the scene page for a scene of the active voice and select it in the list. opts.rename asks
-- the page to start renaming it.
function Window.showScene(sceneId, opts)
  return Window.open("scene", sceneId, opts)
end

function Window.close()
  if Window.frame then Window.frame:Hide() end
end

function Window.toggle()
  if Window.isOpen() then Window.close() else Window.open() end
end

-- With the setting on, the window closes when combat starts and comes back when it ends, if it was
-- open then and nobody opened it meanwhile (a window opened and closed again in combat stays shut).
ns.Client.listen("PLAYER_REGEN_DISABLED", function()
  closedForCombat = false
  if not ready() or not ns.Store.settings().hideInCombat or not Window.isOpen() then return end
  Window.close()
  closedForCombat = true
end)
ns.Client.listen("PLAYER_REGEN_ENABLED", function()
  local again = closedForCombat
  closedForCombat = false
  if again and ready() and not Window.isOpen() then Window.open() end
end)


-- The window's own scale (0.6 to 1.5), saved. The top left corner stays where it is on the
-- screen (its offsets are converted to the new scale), the window kept on the screen.
function Window.setScale(scale)
  scale = clamp(scale, MIN_SCALE, MAX_SCALE)
  ns.Store.setWindow({ scale = scale })
  local f = Window.frame
  if not f then return end
  local before = f:GetEffectiveScale()
  local x, y = f:GetLeft(), f:GetTop()
  f:SetScale(scale)
  if x and y then
    local ratio = before / f:GetEffectiveScale()
    x, y = onScreen(f, x * ratio, y * ratio)
    pin(f, x, y)
    ns.Store.setWindow({ x = x, y = y })
  end
  UI.repaint()   -- edges are snapped to pixels for the scale
end

-- Everything that changes what the sidebar or the view in front shows: the saved data, the
-- in-character state, the theme, settings, the pacing preset (a moment's timing and tag), a
-- profile pausing moments, and the log being cleared (the "just now" strip).
for _, topic in ipairs({ "store.changed", "persona.changed", "theme.changed", "settings.changed", "pacing.changed",
                         "persona.unlinked", "log.cleared" }) do
  ns.Bus.on(topic, render)
end
ns.Bus.on("ui.toggle", Window.toggle)

-- Making or changing something with the window open means the player has found their way: the
-- welcome is saved as seen (it stays up until the window next opens, so nothing jumps mid-edit).
-- Choosing another voice is not a change.
ns.Bus.on("store.changed", function(what)
  if what == "active" or not Window.isOpen() then return end
  if not ns.Store.settings().seenWelcome then ns.Store.setSeenWelcome(true) end
end)

-- While a menu, picker or question is open the window is not in UISpecialFrames: in combat the
-- popup cannot keep the Escape from the game, and that Escape must close the popup, not the window.
-- It goes back a frame later, never while the game is going through the list.
local function listed()
  for i, name in ipairs(UISpecialFrames) do if name == NAME then return i end end
  return nil
end
local function restore()
  if not Window.frame or UI.popupOpen() or type(UISpecialFrames) ~= "table" then return end
  if not listed() then table.insert(UISpecialFrames, NAME) end
end
ns.Bus.on("ui.popup", function(open)
  if not Window.frame or type(UISpecialFrames) ~= "table" then return end
  if open then
    local i = listed()
    if i then table.remove(UISpecialFrames, i) end
  else
    ns.Client.after(0, restore)
  end
end)

-- The key binding (Bindings.xml).
Mummer_Toggle = Guard.wrap(function() Window.toggle() end, "Mummer_Toggle")

ns.Window = Window
