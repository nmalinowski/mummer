local _, ns = ...

-- The voice book window: one movable, resizable frame with a title bar, the sidebar on the left
-- and the view in front on the right (the scene page, Wheel, Activity or Settings). Built on the
-- first open, never before; opening it needs the saved data. It is an ordinary frame (not secure),
-- so it opens and closes in combat too. Escape closes it through UISpecialFrames once nothing else
-- (a focused edit box, an open menu) has taken the key.
local Window = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local NAME = "MummerWindow"
local SIDEBAR_W = 220
local MIN_W, MAX_W, MIN_H, MAX_H = 720, 1400, 460, 1000
local MIN_SCALE, MAX_SCALE = 0.6, 1.5
local TITLE_H = 48
local LOGO_BADGE = 30
local function versionBadgeText()
  local v = ns.Client and ns.Client.addonVersion and ns.Client.addonVersion()
  if type(v) ~= "string" or v == "" then return "" end
  return v:match("^%d") and ("v" .. v) or v
end
local GRIP = 16
local GRIP_DOT, GRIP_DOT_STEP, GRIP_DOT_INSET = 2, 4, 3   -- the resize grip's dots: size, spacing, corner gap
local GRIP_LEVEL = 100          -- above whatever a view builds in the content area
local LOGO = "Interface\\AddOns\\Mummer\\Media\\logo"
local GLOW = "Interface\\AddOns\\Mummer\\Media\\glow"
-- The logo is a wide picture centered in a square texture: these rows hold it (tools/make_textures.js
-- prints them), so it is drawn at its own shape, not squeezed into a square.
local LOGO_TOP, LOGO_BOTTOM = 0.1368, 0.8624

local views = {}      -- name -> { build, show, refresh, frame }
local current         -- the name of the view in front

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

-- value inside lo..hi; anything not a number (NaN too) reads as lo.
local function clamp(value, lo, hi)
  if type(value) ~= "number" or value ~= value then return lo end
  if value < lo then return lo elseif value > hi then return hi end
  return value
end

local function ready() return ns.Store.ready ~= nil and ns.Store.ready() end
local closedForCombat = false   -- closed when combat started, to come back when it ends
local function saved() return ns.Store.settings().window end

-- The screen's size in the window's own units.
local function screenSize(frame)
  local ratio = UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
  return UIParent:GetWidth() * ratio, UIParent:GetHeight() * ratio
end

-- A top left that keeps the window on the screen; a window larger than the screen keeps its top
-- left corner on it.
local function onScreen(frame, x, y)
  local width, height = frame:GetWidth(), frame:GetHeight()
  local screenW, screenH = screenSize(frame)
  if x + width > screenW then x = screenW - width end
  if x < 0 then x = 0 end
  if y - height < 0 then y = height end
  if y > screenH then y = screenH end
  return x, y
end

local function pin(frame, x, y)
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
end

-- Size, scale and place from the saved settings, kept on the screen.
local function place()
  local frame, win = Window.frame, saved()
  frame:SetScale(clamp(win.scale, MIN_SCALE, MAX_SCALE))
  local width, height = clamp(win.w, MIN_W, MAX_W), clamp(win.h, MIN_H, MAX_H)
  frame:SetSize(width, height)
  local x, y = win.x, win.y
  if type(x) ~= "number" or type(y) ~= "number" then
    local screenW, screenH = screenSize(frame)
    x, y = (screenW - width) / 2, (screenH + height) / 2
  end
  pin(frame, onScreen(frame, x, y))
end

-- After a move or a resize by the player: hold the window by its top left and remember it all.
local function remember()
  local frame = Window.frame
  local width, height = clamp(frame:GetWidth(), MIN_W, MAX_W), clamp(frame:GetHeight(), MIN_H, MAX_H)
  if width ~= frame:GetWidth() or height ~= frame:GetHeight() then frame:SetSize(width, height) end
  local x, y = frame:GetLeft(), frame:GetTop()
  if not (x and y) then return end
  pin(frame, x, y)
  ns.Store.setWindow({ x = x, y = y, w = width, h = height, scale = frame:GetScale() })
end

local function updateEmpty()
  if not Window.empty then return end
  Window.empty.frame:SetShown(current == "scene" and ns.Sidebar.selected() == nil)
end

-- Bring a view to the front: built on its first use, shown with arg (and opts).
local function bring(name, arg, opts)
  current = name
  for other, otherView in pairs(views) do
    if other ~= name and otherView.frame then otherView.frame:Hide() end
  end
  local view = views[name]
  if view then
    if not view.frame and view.build then
      view.frame = view.build(Window.content)
      if view.frame and view.frame:GetNumPoints() == 0 then view.frame:SetAllPoints(Window.content) end
    end
    if view.frame then view.frame:Show() end
    if view.show then view.show(arg, opts) end
  end
  ns.Sidebar.setNav(name)
  updateEmpty()
end

local function syncMasterToggle()
  if not Window.masterToggle or not ready() then return end
  Window.masterToggle:set(not ns.Store.settings().muted)
end

-- Draw everything again from the saved data: the sidebar, and the view in front. When the scene
-- shown went away (deleted, another voice), the sidebar has chosen another and the page follows.
local function render()
  if not (Window.frame and Window.frame:IsShown()) then return end
  syncMasterToggle()
  local changed = ns.Sidebar.refresh()
  local view = views[current]
  if current == "scene" and changed then
    bring("scene", ns.Sidebar.selected())
  elseif view and view.frame and view.refresh then
    view.refresh()
  end
  updateEmpty()
end

local function layout()
  local frame = Window.frame
  local edge = UI.px(Theme.metric("edge"), frame)
  local gap = Theme.metric("gap")
  local bar = math.max(Theme.metric("titleBar"), TITLE_H)
  local title = Window.title
  title:ClearAllPoints()
  title:SetPoint("TOPLEFT", frame, "TOPLEFT", edge, -edge)
  title:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -edge, -edge)
  title:SetHeight(bar)

  Window.logoBadge:ClearAllPoints()
  Window.logoBadge:SetPoint("LEFT", title, "LEFT", 14, 0)
  Window.logoBadge:SetSize(LOGO_BADGE, LOGO_BADGE)
  local logoW = LOGO_BADGE - 8
  local logoH = logoW * (LOGO_BOTTOM - LOGO_TOP)
  Window.logo:SetSize(logoW, logoH)
  Window.logo:ClearAllPoints()
  Window.logo:SetPoint("CENTER", Window.logoBadge, "CENTER", 0, 0)

  if Window.logoAura then
    local ar, ag, ab = Theme.color("accent")
    Window.logoAura:SetVertexColor(ar, ag, ab, 0.22)
    Window.logoAura:ClearAllPoints()
    Window.logoAura:SetPoint("CENTER", Window.logoBadge, "CENTER", 0, 0)
    local auraSize = math.min(bar - 2, LOGO_BADGE + 14)
    Window.logoAura:SetSize(auraSize, auraSize)
  end

  local titleH = Window.titleLabel.frame:GetHeight() or 16
  local subH = Window.subtitleLabel.frame:GetHeight() or 10
  local stackTop = math.floor((bar - (titleH + subH + 2)) / 2)
  Window.titleLabel.frame:ClearAllPoints()
  Window.titleLabel.frame:SetPoint("TOPLEFT", Window.logoBadge, "TOPRIGHT", 10, -(stackTop - (bar - LOGO_BADGE) / 2))
  Window.subtitleLabel.frame:ClearAllPoints()
  Window.subtitleLabel.frame:SetPoint("TOPLEFT", Window.titleLabel.frame, "BOTTOMLEFT", 0, -2)

  Window.closeButton.frame:ClearAllPoints()
  Window.closeButton.frame:SetPoint("RIGHT", title, "RIGHT", -12, 0)
  Window.masterToggle.frame:ClearAllPoints()
  Window.masterToggle.frame:SetPoint("RIGHT", Window.closeButton.frame, "LEFT", -12, 0)
  Window.versionBadge.frame:ClearAllPoints()
  Window.versionBadge.frame:SetPoint("RIGHT", Window.masterToggle.frame, "LEFT", -14, 0)

  UI.fillColor(Window.titleRule, "line")
  Window.titleRule:SetHeight(UI.px(1, frame))
  local side = Window.sidebar
  side:ClearAllPoints()
  side:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, 0)
  side:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", edge, edge)
  side:SetWidth(SIDEBAR_W)
  local content = Window.content
  content:ClearAllPoints()
  content:SetPoint("TOPLEFT", side, "TOPRIGHT", 0, 0)
  content:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -edge, edge)
  local grip = Window.grip
  grip:ClearAllPoints()
  grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -edge, edge)
  for _, dot in ipairs(Window.gripDots) do UI.fillColor(dot, "muted") end
  local pad = Theme.metric("pad")
  local empty = Window.empty.frame
  empty:ClearAllPoints()
  empty:SetPoint("TOPLEFT", content, "TOPLEFT", pad, -3 * pad)
  empty:SetPoint("TOPRIGHT", content, "TOPRIGHT", -pad, -3 * pad)
end

local function setResizeBounds(frame)
  if frame.SetResizeBounds then
    frame:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
  elseif frame.SetMinResize then
    frame:SetMinResize(MIN_W, MIN_H)
    if frame.SetMaxResize then frame:SetMaxResize(MAX_W, MAX_H) end
  end
end

-- The title bar: drag it to move the window.
local function buildTitleBar(frame)
  local title = CreateFrame("Frame", nil, frame)
  Window.title = title
  Window.titleBorder = UI.border(title, nil, "title", "title")
  title:EnableMouse(true)
  script(title, "OnMouseDown", function(_, button)
    if button == "LeftButton" then frame:StartMoving() end
  end, "Window.move")
  script(title, "OnMouseUp", function()
    frame:StopMovingOrSizing()
    remember()
  end, "Window.moved")

  Window.logoAura = title:CreateTexture(nil, "BORDER")
  Window.logoAura:SetTexture(GLOW)

  local logoBadge = CreateFrame("Frame", nil, title)
  Window.logoBadge = logoBadge
  Window.logoBadgeBg = UI.rounded(logoBadge, { radius = 8, fill = "btn", edge = "accent" })
  Window.logo = logoBadge:CreateTexture(nil, "OVERLAY")
  Window.logo:SetTexture(LOGO)
  Window.logo:SetTexCoord(0, 1, LOGO_TOP, LOGO_BOTTOM)

  Window.titleLabel = UI.Label(title, { text = L.WINDOW_TITLE, font = "head", color = "titleInk" })
  Window.subtitleLabel = UI.Label(title, { text = L.WINDOW_SUBTITLE, font = "small", color = "titleInk" })
  Window.subtitleLabel.frame:SetAlpha(0.78)
  Window.versionBadge = UI.Badge(title, { text = versionBadgeText(), tone = "muted", height = 22 })
  Window.masterToggle = UI.Toggle(title, {
    label = L.WINDOW_MASTER_TOGGLE,
    labelColor = "titleInk",
    value = true,
    tooltip = L.WINDOW_MASTER_TIP,
    onChange = function(on) ns.Store.setMuted(not on) end,
  })
  Window.closeButton = UI.IconButton(title, { glyph = L.GLYPH_CLOSE, color = "titleInk", tooltip = L.CLOSE,
                                              onClick = function() Window.close() end })
  Window.titleRule = title:CreateTexture(nil, "OVERLAY")
  Window.titleRule:SetPoint("BOTTOMLEFT", title, "BOTTOMLEFT", 0, 0)
  Window.titleRule:SetPoint("BOTTOMRIGHT", title, "BOTTOMRIGHT", 0, 0)
end

-- Three dots on the diagonal of the grip's corner: one in the first row, two in the second, ...
local function addGripDots(grip)
  Window.gripDots = {}
  for diagonal = 1, 3 do
    for step = 1, diagonal do
      local dot = grip:CreateTexture(nil, "OVERLAY")
      dot:SetSize(GRIP_DOT, GRIP_DOT)
      dot:SetPoint("BOTTOMRIGHT", grip, "BOTTOMRIGHT", -GRIP_DOT_INSET - (diagonal - step) * GRIP_DOT_STEP,
                   GRIP_DOT_INSET + (step - 1) * GRIP_DOT_STEP)
      Window.gripDots[#Window.gripDots + 1] = dot
    end
  end
end

-- The grip in the bottom right corner: drag it to resize.
local function buildGrip(frame)
  local grip = CreateFrame("Frame", nil, frame)
  Window.grip = grip
  grip:SetSize(GRIP, GRIP)
  grip:SetFrameLevel(frame:GetFrameLevel() + GRIP_LEVEL)
  grip:EnableMouse(true)
  addGripDots(grip)
  UI.Tooltip.attach(grip, L.RESIZE_TIP)
  script(grip, "OnMouseDown", function(_, button)
    if button == "LeftButton" then frame:StartSizing("BOTTOMRIGHT") end
  end, "Window.size")
  script(grip, "OnMouseUp", function()
    frame:StopMovingOrSizing()
    remember()
  end, "Window.sized")
end

local function build()
  local frame = CreateFrame("Frame", NAME, UIParent)
  Window.frame = frame
  frame:Hide()
  frame:SetFrameStrata("HIGH")
  frame:SetToplevel(true)
  frame:EnableMouse(true)          -- a click on it does not fall through to the world
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:SetResizable(true)
  setResizeBounds(frame)
  Window.border = UI.border(frame, "line", "bg", "bg")
  if type(UISpecialFrames) == "table" and not UI.popupOpen() then table.insert(UISpecialFrames, NAME) end

  buildTitleBar(frame)
  Window.sidebar = ns.Sidebar.build(frame)
  local content = CreateFrame("Frame", nil, frame)
  Window.content = content
  Window.contentBorder = UI.border(content, nil, "page", "page")
  Window.empty = UI.Label(content, { text = L.NO_SCENES, color = "muted", wrap = true, justify = "CENTER" })
  Window.empty.frame:Hide()
  buildGrip(frame)

  -- A move or a resize cut short by the window closing still ends.
  -- A menu or question left up when the window closes goes with it, unanswered.
  script(frame, "OnHide", function()
    frame:StopMovingOrSizing()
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
  syncMasterToggle()
  ns.Sidebar.refresh()
  local fallback = views["overview"] and "overview" or "scene"
  view = view or current or fallback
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
  local frame = Window.frame
  if not frame then return end
  local before = frame:GetEffectiveScale()
  local x, y = frame:GetLeft(), frame:GetTop()
  frame:SetScale(scale)
  if x and y then
    local ratio = before / frame:GetEffectiveScale()
    x, y = onScreen(frame, x * ratio, y * ratio)
    pin(frame, x, y)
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
local function specialFramesIndex()
  for i, name in ipairs(UISpecialFrames) do if name == NAME then return i end end
  return nil
end
local function restore()
  if not Window.frame or UI.popupOpen() or type(UISpecialFrames) ~= "table" then return end
  if not specialFramesIndex() then table.insert(UISpecialFrames, NAME) end
end
ns.Bus.on("ui.popup", function(open)
  if not Window.frame or type(UISpecialFrames) ~= "table" then return end
  if open then
    local index = specialFramesIndex()
    if index then table.remove(UISpecialFrames, index) end
  else
    ns.Client.after(0, restore)
  end
end)

-- The key binding (Bindings.xml).
Mummer_Toggle = Guard.wrap(function() Window.toggle() end, "Mummer_Toggle")

ns.Window = Window
