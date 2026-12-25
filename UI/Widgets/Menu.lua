local _, ns = ...

-- Menu (one shared popup, with submenus), Dropdown (a button that opens a menu of options) and
-- Confirm (one shared modal question). All three sit at the FULLSCREEN_DIALOG strata under
-- UIParent, are built on first use and used again after, and take the Escape key before the game
-- does. Plain frames, textures and font strings only.
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local STRATA = "FULLSCREEN_DIALOG"
local CATCHER_LEVEL, MENU_LEVEL, CONFIRM_LEVEL = 5, 10, 200
local LEVEL_STEP = 10          -- frame levels between a popup and the one stacked over it
local MAX_ROWS = 16            -- a longer menu scrolls
local PAD = 4                  -- around a menu's rows, and inside a row
local RULE_H = 7               -- a divider's row
local MARK = 8                 -- the check mark's side
local MARK_LEFT = PAD + 2      -- from a row's left edge to its check mark, or to its text with no marks
local SUBMENU_ARROW_ROOM = 8   -- extra width a row with a submenu needs for its arrow
local MIN_W, MAX_W = 120, 320
local BAR_ROOM = 8             -- the list keeps this much on the right for its scrollbar
local DROPDOWN_WIDTH = 160
local CONFIRM_WIDTH = 340
local DISABLED_ALPHA = 0.4
local SHADE_ALPHA = 0.35

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function textWidth(fontString)
  if fontString.GetUnboundedStringWidth then return fontString:GetUnboundedStringWidth() end
  return fontString:GetStringWidth()
end

-- Let go of the keyboard focus an edit box holds, so Escape and the keys reach what opens next.
local function dropFocus()
  local focused = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
  if focused and focused.ClearFocus then focused:ClearFocus() end
end

-- A frame that takes the mouse wheel and does nothing with it, so what lies behind never scrolls
-- (nor does the game's camera zoom). Shared with the pickers' click catchers.
function UI.swallowWheel(frame)
  frame:EnableMouseWheel(true)
  script(frame, "OnMouseWheel", function() end, "UI.wheel")
end
local swallowWheel = UI.swallowWheel

local function inCombat()
  return InCombatLockdown ~= nil and InCombatLockdown() and true or false
end

----------------------------------------------------------------------------------------------------
-- Escape
----------------------------------------------------------------------------------------------------

local gameCloses = {}   -- the frames given to UI.escapePopup

local function isSpecialFrame(name)
  for _, other in ipairs(UISpecialFrames) do if other == name then return true end end
  return false
end

-- Whether the game's own Escape will hide frame now: given to escapePopup, named, listed, shown.
local function gameWillClose(frame)
  if not gameCloses[frame] or type(UISpecialFrames) ~= "table" or not frame:IsShown() then return false end
  return isSpecialFrame(frame:GetName())
end

-- While frame is shown, the Escape key calls fn and goes no further (the game's own Escape, which
-- would close windows or open the game menu, does not see it); every other key passes through
-- untouched. Whether a key passes is said with SetPropagateKeyboardInput, which the game forbids
-- in combat. So in combat nothing is said: the frame goes on passing keys as it last did, and the
-- Escape reaches the game. Then, when the popup's frame (closedBy, else frame itself) was given
-- to UI.escapePopup and is listed in UISpecialFrames, fn is not called: the game's Escape hides
-- that frame (its OnHide closes the popup). Closing it here as well would leave the game nothing
-- to close, and it would open its menu. Otherwise fn is still called. A frame first shown in
-- combat, or shown in combat straight after it kept an Escape, takes no keys at all until it is
-- next shown out of combat: better no Escape than a player whose keys are eaten in a fight.
-- Returns false on a client whose frames have no keyboard calls (nothing is hooked).
function UI.onEscape(frame, fn, closedBy)
  if not (frame.EnableKeyboard and frame.SetPropagateKeyboardInput) then return false end
  local passing   -- what SetPropagateKeyboardInput was last told; nil: nothing yet
  local function pass(on)
    if passing == on then return true end
    -- Where the game forbade the call on this build, the frame takes no keys, as in combat.
    if inCombat() or ns.Debug.isBlocked("SetPropagateKeyboardInput") then return false end
    local blocks = ns.Debug.blocks()
    ns.Debug.run("SetPropagateKeyboardInput", frame.SetPropagateKeyboardInput, frame, on)
    if ns.Debug.blocks() ~= blocks then return false end
    passing = on
    return true
  end
  script(frame, "OnKeyDown", function(_, key)
    if key == "ESCAPE" then
      if not pass(false) and gameWillClose(closedBy or frame) then return end
      fn()
    else
      pass(true)
    end
  end, "UI.onEscape")
  frame:HookScript("OnShow", Guard.wrap(function() frame:EnableKeyboard(pass(true)) end, "UI.onEscape"))
  frame:HookScript("OnHide", Guard.wrap(function() frame:EnableKeyboard(false) end, "UI.onEscape"))
  frame:EnableKeyboard(false)
  return true
end

-- The popups (menu, emote picker, question) that are open. Each popup's full-screen frame is
-- named and listed in UISpecialFrames, so in combat, when it cannot take the keyboard, the game's
-- own Escape closes it. While one is open, ui.popup (true) is announced, and the window takes
-- itself out of UISpecialFrames so that same Escape does not close it too; ui.popup (false) when
-- the last one closes.
local popupsOpen = {}

function UI.popupOpen() return next(popupsOpen) ~= nil end

-- frame: a named frame shown exactly while its popup is open. close (optional) is called when the
-- frame hides, so a popup hidden by the game's Escape closes properly.
function UI.escapePopup(frame, close)
  gameCloses[frame] = true
  local name = frame:GetName()
  if name and type(UISpecialFrames) == "table" and not isSpecialFrame(name) then
    table.insert(UISpecialFrames, name)
  end
  frame:HookScript("OnShow", Guard.wrap(function()
    popupsOpen[frame] = true
    ns.Bus.emit("ui.popup", true)
  end, "UI.popup"))
  frame:HookScript("OnHide", Guard.wrap(function()
    popupsOpen[frame] = nil
    if close then close() end
    ns.Bus.emit("ui.popup", UI.popupOpen())
  end, "UI.popup"))
end

----------------------------------------------------------------------------------------------------
-- Menu
----------------------------------------------------------------------------------------------------

local Menu = {}
local levels = {}     -- the popups, by depth: 1 is the menu, 2 its submenu, and so on
local catcher         -- the invisible full-screen button under the popups: a click on it closes
local measure         -- a font string to measure item texts with
local anchor          -- the frame the open menu hangs from
local open = false

local function selectable(item)
  return not (item.disabled or item.header or item.divider)
end

local function closeFrom(depth)
  for i = #levels, depth, -1 do
    local level = levels[i]
    level.openIndex, level.hotIndex = nil, nil
    if level.frame:IsShown() then level.frame:Hide() end
  end
end

-- Close the menu and its submenus. Nothing is called.
function Menu.close()
  if not open then return end
  open, anchor = false, nil
  closeFrom(1)
  catcher:Hide()
end

function Menu.isOpen() return open end

-- The popup at depth (1: the menu itself; 2: its submenu), as { frame, panel, list }, or nil
-- before it was ever shown. For tests and for a caller that must know where the menu is.
function Menu.popup(depth)
  return levels[depth or 1]
end

-- The size of the screen in the units of a frame under UIParent with this scale.
local function screenSize(scale)
  return UIParent:GetWidth() / scale, UIParent:GetHeight() / scale
end

-- x, y of a popup's top left kept on the screen.
local function onScreen(x, y, width, height, screenW, screenH)
  if x + width > screenW then x = screenW - width end
  if x < 0 then x = 0 end
  if y > screenH then y = screenH end
  if y - height < 0 then y = height end
  return x, y
end

-- Where a menu of width by height goes for its anchor: under it with left edges in line; above it
-- when there is no room below; right edges in line when it would leave the screen on the right.
local function placeByAnchor(frame, width, height, screenW, screenH)
  local left, bottom, right, top
  if frame then left, bottom, right, top = frame:GetLeft(), frame:GetBottom(), frame:GetRight(), frame:GetTop() end
  if not (left and bottom and right and top) then return (screenW - width) / 2, (screenH + height) / 2 end
  local x, y = left, bottom
  if y - height < 0 and top + height <= screenH then y = top + height end
  if x + width > screenW and right - width >= 0 then x = right - width end
  return onScreen(x, y, width, height, screenW, screenH)
end

-- Where a submenu goes: beside its parent popup, level with the row that opened it; on the
-- left when there is no room on the right.
local function placeBySide(parentFrame, row, width, height, screenW, screenH)
  local left, right, top = parentFrame:GetLeft(), parentFrame:GetRight(), row:GetTop()
  if not (left and right and top) then return (screenW - width) / 2, (screenH + height) / 2 end
  local x, y = right, top + PAD
  if x + width > screenW and left - width >= 0 then x = left - width end
  return onScreen(x, y, width, height, screenW, screenH)
end

local function paintRow(level, row)
  local item = row.item
  if not item or item.divider then row.hl:Hide() return end
  local lit = selectable(item) and (level.hotIndex == row.index or level.openIndex == row.index)
  if lit then
    UI.fillColor(row.hl, "sel")
    row.hl:Show()
  else
    row.hl:Hide()
  end
  local ink = lit and "selInk" or ((item.header or item.disabled) and "muted" or "ink")
  row.text:SetTextColor(Theme.color(ink))
  row.arrow:SetTextColor(Theme.color(lit and "selInk" or "muted"))
end

local function renderRow(level, row, item)
  UI.font(row.text, item.header and "small" or "body")
  UI.font(row.arrow, "body")
  if item.divider then
    row.text:SetText(""); row.arrow:SetText("")
    row.mark:Hide(); row.hl:Hide()
    UI.fillColor(row.rule, "line")
    row.rule:SetHeight(UI.px(1, row))
    row.rule:Show()
    return
  end
  row.rule:Hide()
  local hasSub = type(item.submenu) == "table"
  row.arrow:SetText(hasSub and L.GLYPH_SUBMENU or "")
  row.text:ClearAllPoints()
  row.text:SetPoint("LEFT", row, "LEFT", level.gutter, 0)
  row.text:SetPoint("RIGHT", row, "RIGHT", -(PAD + (hasSub and (textWidth(row.arrow) + PAD) or 0)), 0)
  row.text:SetText(item.text == nil and "" or tostring(item.text))
  if item.checked then
    UI.fillColor(row.mark, "accent")
    row.mark:Show()
  else
    row.mark:Hide()
  end
  paintRow(level, row)
end

local show

local function openSub(level, row)
  local deeper = levels[level.depth + 1]
  if level.openIndex == row.index and deeper and deeper.frame:IsShown() then return end
  closeFrom(level.depth + 1)
  level.openIndex = row.index
  show(level.depth + 1, row.item.submenu, level, row)
  paintRow(level, row)
end

-- The mouse came onto a row: light it; open its submenu, or close another row's.
local function enterRow(level, row)
  local item = row.item
  if not item then return end
  local was = level.openIndex
  if selectable(item) then level.hotIndex = row.index end
  if selectable(item) and type(item.submenu) == "table" then
    openSub(level, row)
  elseif was then
    closeFrom(level.depth + 1)
    level.openIndex = nil
  end
  if was and was ~= level.openIndex then
    for _, other in ipairs(level.list.rows) do
      if other.index == was then paintRow(level, other) end
    end
  end
  paintRow(level, row)
end

local function leaveRow(level, row)
  if level.hotIndex == row.index then level.hotIndex = nil end
  paintRow(level, row)
end

local function clickRow(level, item, _, row)
  if type(item) ~= "table" or not selectable(item) then return end
  if type(item.submenu) == "table" then
    openSub(level, row)
    return
  end
  local fn = item.onClick
  Menu.close()   -- first: the item may open a menu or a question of its own
  if fn then fn(item) end
end

local function createRow(level, row)
  row.hl = row:CreateTexture(nil, "BACKGROUND")
  row.hl:SetAllPoints(row)
  row.hl:Hide()
  row.mark = row:CreateTexture(nil, "ARTWORK")
  row.mark:SetSize(MARK, MARK)
  row.mark:SetPoint("LEFT", row, "LEFT", MARK_LEFT, 0)
  row.mark:Hide()
  row.rule = row:CreateTexture(nil, "ARTWORK")
  row.rule:SetPoint("LEFT", row, "LEFT", PAD, 0)
  row.rule:SetPoint("RIGHT", row, "RIGHT", -PAD, 0)
  row.rule:SetHeight(1)
  row.rule:Hide()
  row.text = row:CreateFontString(nil, "OVERLAY")
  row.text:SetWordWrap(false)
  row.text:SetJustifyH("LEFT")
  row.text:SetJustifyV("MIDDLE")
  row.arrow = row:CreateFontString(nil, "OVERLAY")
  row.arrow:SetPoint("RIGHT", row, "RIGHT", -PAD, 0)
  script(row, "OnEnter", function(entered) enterRow(level, entered) end, "Menu.enter")
  script(row, "OnLeave", function(left) leaveRow(level, left) end, "Menu.leave")
end

local function ensureCatcher()
  if catcher then return end
  catcher = CreateFrame("Button", "MummerMenuCatcher", UIParent)
  catcher:SetAllPoints(UIParent)
  catcher:SetFrameStrata(STRATA)
  catcher:SetFrameLevel(CATCHER_LEVEL)
  catcher:Hide()
  script(catcher, "OnMouseDown", function() Menu.close() end, "Menu.outside")
  swallowWheel(catcher)
  -- The anchor went away (its window closed): so does the menu.
  script(catcher, "OnUpdate", function()
    if open and anchor and not anchor:IsVisible() then Menu.close() end
  end, "Menu.watch")
  script(catcher, "OnHide", function() Menu.close() end, "Menu.hidden")
  UI.onEscape(catcher, function() Menu.close() end)
  UI.escapePopup(catcher)
  measure = catcher:CreateFontString(nil, "ARTWORK")
  measure:SetWordWrap(false)
  measure:Hide()
  Menu.catcher = catcher
end

local function newLevel(depth)
  local level = { depth = depth, gutter = MARK_LEFT }
  local panel = UI.Panel(UIParent, { kind = "popup" })
  local frame = panel.frame
  frame:SetFrameStrata(STRATA)
  frame:SetFrameLevel(MENU_LEVEL + depth * LEVEL_STEP)
  if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
  frame:Hide()
  level.frame, level.panel = frame, panel
  level.list = UI.List(frame, {
    rowHeight = function(item) return item.divider and RULE_H or Theme.metric("row") end,
    create = function(row) createRow(level, row) end,
    render = function(row, item) renderRow(level, row, item) end,
    onClick = function(item, index, row) clickRow(level, item, index, row) end,
  })
  level.list.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -PAD)
  level.list.frame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD, PAD)
  levels[depth] = level
  return level
end

-- Set level's text gutter for items and return the width they want, inside MIN_W..MAX_W and at
-- least minWidth.
local function fitWidth(level, items, minWidth)
  local marks, widest = false, 0
  UI.font(measure, "body")
  for _, item in ipairs(items) do
    if item.checked ~= nil then marks = true end
    if not item.divider then
      measure:SetText(item.text == nil and "" or tostring(item.text))
      local itemWidth = textWidth(measure)
      if type(item.submenu) == "table" then itemWidth = itemWidth + 2 * PAD + SUBMENU_ARROW_ROOM end
      if itemWidth > widest then widest = itemWidth end
    end
  end
  level.gutter = marks and (MARK_LEFT + MARK + PAD) or MARK_LEFT
  local width = 2 * PAD + level.gutter + widest + PAD + BAR_ROOM
  if width > MAX_W then width = MAX_W end
  if width < MIN_W then width = MIN_W end
  if minWidth and width < minWidth then width = minWidth end
  return width
end

-- The height of the first MAX_ROWS items; the rest scroll.
local function fitHeight(items)
  local row, height = Theme.metric("row"), 2 * PAD
  for i = 1, math.min(#items, MAX_ROWS) do height = height + (items[i].divider and RULE_H or row) end
  return height
end

-- The menu is drawn at its anchor's scale, so it matches the window it belongs to. A submenu
-- takes its parent's.
local function popupScale(parentLevel)
  local uiScale = UIParent:GetEffectiveScale()
  if parentLevel then return parentLevel.frame:GetScale() end
  if anchor and uiScale > 0 then
    local anchorScale = anchor:GetEffectiveScale() / uiScale
    if anchorScale > 0 then return anchorScale end
  end
  return 1
end

-- Show items in the popup at depth: sized to them, placed by the anchor (depth 1) or beside the
-- parent level's row.
show = function(depth, items, parentLevel, parentRow, minWidth)
  local level = levels[depth] or newLevel(depth)
  local frame = level.frame
  level.openIndex, level.hotIndex = nil, nil

  local width = fitWidth(level, items, minWidth)
  local height = fitHeight(items)
  local scale = popupScale(parentLevel)
  if frame:GetScale() ~= scale then
    frame:SetScale(scale)
    level.panel.border:paint()   -- its edges are snapped to pixels for the scale
  end
  local screenW, screenH = screenSize(scale)
  if width > screenW then width = screenW end
  if height > screenH then height = screenH end
  frame:SetSize(width, height)
  local x, y
  if parentLevel then
    x, y = placeBySide(parentLevel.frame, parentRow, width, height, screenW, screenH)
  else
    x, y = placeByAnchor(anchor, width, height, screenW, screenH)
  end
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
  frame:Show()
  level.list:setItems(items)
  level.list:scrollTo(1)
end

-- Open a menu at anchorFrame (nil: the middle of the screen). items is an array of
--   { text, onClick = function(item), checked, disabled, header, divider, submenu = items }:
-- a click on an item closes the menu and then calls its onClick; a disabled item, a header and
-- a divider do nothing; checked (true or false) draws a mark or leaves room for one; an item
-- with a submenu opens it to the side on a hover or a click. More than 16 items scroll.
-- opts.width: the least width (a dropdown passes its own).
-- The menu closes on a click anywhere else, on Escape, when its anchor is hidden, and when
-- another menu opens. Returns true when a menu was opened (false: no items).
function Menu.open(anchorFrame, items, opts)
  ensureCatcher()
  dropFocus()
  Menu.close()
  local clean = {}
  if type(items) == "table" then
    for _, item in ipairs(items) do
      if type(item) == "table" then clean[#clean + 1] = item end
    end
  end
  if #clean == 0 then return false end
  open, anchor = true, anchorFrame
  catcher:Show()
  show(1, clean, nil, nil, type(opts) == "table" and opts.width or nil)
  return true
end

UI.Menu = Menu

----------------------------------------------------------------------------------------------------
-- Dropdown
----------------------------------------------------------------------------------------------------

local Dropdown = {}
Dropdown.__index = Dropdown

-- The options as { { value, text }, ... } whatever shape they were given in.
function Dropdown:list()
  local options = self.options
  if type(options) == "function" then options = options(self) end
  local out = {}
  if type(options) ~= "table" then return out end
  for _, option in ipairs(options) do
    if type(option) == "table" then
      local value = option.value
      if value == nil then value = option[1] end
      local text = option.text
      if text == nil then text = option[2] end
      out[#out + 1] = { value = value, text = text == nil and tostring(value) or tostring(text) }
    end
  end
  return out
end

function Dropdown:paintState()
  self.border:tint(self.enabled and self.hover and "accent" or "line")
end

function Dropdown:paint()
  local frame, label, arrow = self.frame, self.label, self.arrow
  local gap = Theme.metric("gap")
  self.border:paint()
  frame:SetSize(self.width, Theme.metric("row"))
  UI.font(label, "body"); UI.font(arrow, "body")
  label:SetTextColor(Theme.color("ink"))
  arrow:SetTextColor(Theme.color("muted"))
  arrow:SetText(L.GLYPH_DROPDOWN)
  arrow:ClearAllPoints()
  arrow:SetPoint("RIGHT", frame, "RIGHT", -gap, 0)
  label:ClearAllPoints()
  label:SetPoint("LEFT", frame, "LEFT", gap, 0)
  label:SetPoint("RIGHT", arrow, "LEFT", -gap, 0)
  local text = ""
  for _, option in ipairs(self:list()) do
    if option.value == self.value then text = option.text break end
  end
  label:SetText(text)
  self:paintState()
end

function Dropdown:get() return self.value end

-- Set the value from code; onChange is not called. A value no option has shows no text.
function Dropdown:set(value)
  self.value = value
  self:paint()
end

-- Replace the options (a table, or a function asked each time).
function Dropdown:setOptions(options)
  self.options = options
  self:paint()
end

function Dropdown:setEnabled(on)
  on = on and true or false
  self.enabled = on
  if on then self.frame:Enable() else self.frame:Disable() end
  if not on then self.hover = false end
  self.frame:SetAlpha(on and 1 or DISABLED_ALPHA)
  self:paintState()
end

function Dropdown:openMenu()
  local items = {}
  for i, option in ipairs(self:list()) do
    items[i] = {
      text = option.text,
      checked = option.value == self.value,
      onClick = function()
        if option.value == self.value then return end
        self.value = option.value
        self:paint()
        if self.onChange then self.onChange(option.value, self) end
      end,
    }
  end
  Menu.open(self.frame, items, { width = self.frame:GetWidth() })
end

-- A button showing the chosen option's text; a click opens a menu of the options, the chosen
-- one marked. opts: value, options ({ { value = v, text = s }, ... }, or { { v, s }, ... }, or a
-- function returning either, asked whenever the dropdown paints or opens), onChange(value,
-- widget) (a choice from the menu that changes the value, not set), width (160).
-- Returns { frame, label, arrow, border, get(), set(v), setOptions(o), setEnabled(b) }.
function UI.Dropdown(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, Dropdown)
  self.value, self.options, self.onChange = opts.value, opts.options, opts.onChange
  self.width = opts.width or DROPDOWN_WIDTH
  self.enabled, self.hover = true, false
  local frame = CreateFrame("Button", nil, parent)
  self.frame = frame
  self.border = UI.rounded(frame, { radius = 6, pill = true, fill = "page", edge = "line", restyle = false })
  self.label = frame:CreateFontString(nil, "OVERLAY")
  self.label:SetWordWrap(false)
  self.label:SetJustifyH("LEFT")
  self.label:SetJustifyV("MIDDLE")
  self.arrow = frame:CreateFontString(nil, "OVERLAY")
  UI.restyle(function() self:paint() end)
  script(frame, "OnEnter", function() self.hover = true; self:paintState() end, "Dropdown")
  script(frame, "OnLeave", function() self.hover = false; self:paintState() end, "Dropdown")
  script(frame, "OnHide", function() self.hover = false; self:paintState() end, "Dropdown")
  script(frame, "OnClick", function() if self.enabled then self:openMenu() end end, "Dropdown.click")
  if opts.tooltip ~= nil then UI.Tooltip.attach(frame, opts.tooltip) end
  return self
end

----------------------------------------------------------------------------------------------------
-- Confirm
----------------------------------------------------------------------------------------------------

local dialog

local function closeDialog()
  dialog.onYes = nil
  dialog.shade:Hide()
end

local function layoutDialog()
  local pad, gap, row = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  local frame = dialog.frame
  dialog.text:setWidth(CONFIRM_WIDTH - 2 * pad)
  dialog.text.frame:ClearAllPoints()
  dialog.text.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", pad, -pad)
  dialog.cancel.frame:ClearAllPoints()
  dialog.cancel.frame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -pad, pad)
  dialog.yes.frame:ClearAllPoints()
  dialog.yes.frame:SetPoint("BOTTOMRIGHT", dialog.cancel.frame, "BOTTOMLEFT", -gap, 0)
  frame:SetSize(CONFIRM_WIDTH, pad + dialog.text.frame:GetHeight() + pad + row + pad)
  local r, g, b = Theme.color("shadow")
  UI.fill(dialog.dim, r, g, b, SHADE_ALPHA)
end

local function buildDialog()
  dialog = {}
  -- The shade covers the screen and takes the mouse, so nothing behind the question can be
  -- clicked while it waits.
  local shade = CreateFrame("Frame", "MummerConfirmShade", UIParent)
  dialog.shade = shade
  shade:SetAllPoints(UIParent)
  shade:SetFrameStrata(STRATA)
  shade:SetFrameLevel(CONFIRM_LEVEL)
  shade:EnableMouse(true)
  script(shade, "OnMouseDown", function() end, "Confirm.shade")
  swallowWheel(shade)
  shade:Hide()
  dialog.dim = shade:CreateTexture(nil, "BACKGROUND")
  dialog.dim:SetAllPoints(shade)
  local panel = UI.Panel(shade, { kind = "popup" })
  dialog.panel, dialog.frame = panel, panel.frame
  panel.frame:SetFrameStrata(STRATA)
  panel.frame:SetFrameLevel(CONFIRM_LEVEL + LEVEL_STEP)
  panel.frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  dialog.text = UI.Label(panel.frame, { wrap = true, width = CONFIRM_WIDTH - 2 * Theme.metric("pad") })
  dialog.yes = UI.Button(panel.frame, { kind = "danger", onClick = function()
    local fn = dialog.onYes
    closeDialog()   -- first: onYes may ask another question
    if fn then fn() end
  end })
  dialog.cancel = UI.Button(panel.frame, { kind = "plain", text = L.CANCEL, onClick = closeDialog })
  UI.onEscape(shade, closeDialog)
  UI.escapePopup(shade, function() dialog.onYes = nil end)
  UI.restyle(layoutDialog)
end

-- Ask a question in a small window over everything else: text, a danger button reading yesText
-- and a Cancel button. onYes is called for the danger button only; Cancel and Escape just close.
-- Nothing behind the question takes a click while it is up. There is one such window: asking
-- again replaces the question that was waiting. An open menu is closed.
-- Returns the shared dialog { frame, shade, text, yes, cancel } (for tests).
function UI.Confirm(text, yesText, onYes)
  if not dialog then buildDialog() end
  Menu.close()
  dropFocus()
  dialog.onYes = onYes
  dialog.text:setText(text)
  dialog.yes:setText(yesText == nil and L.OKAY or yesText)
  layoutDialog()
  dialog.shade:Show()
  return dialog
end

-- Put the question away unanswered (nothing is called). Does nothing when none is up.
function UI.closeConfirm()
  if dialog and dialog.shade:IsShown() then closeDialog() end
end

-- A menu or question asked about one voice means nothing for another: switching voices puts
-- both away unanswered.
ns.Bus.on("store.changed", function(what)
  if what ~= "active" then return end
  Menu.close()
  UI.closeConfirm()
end)
