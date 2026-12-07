local _, ns = ...

-- The basic widgets: Panel, Label, Button, IconButton, Check, Divider and Tooltip. Each constructor
-- returns a table with .frame and its methods, and repaints itself on a theme change. Every script
-- the game calls is guarded. Plain frames, textures and font strings only. Lua 5.1 only.
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard

local DISABLED_ALPHA = 0.4
local HOVER_ALPHA, PRESSED_ALPHA = 0.12, 0.25
local BUTTON_MAX_WIDTH = 240   -- a button fitted to its text stops growing here and truncates
local BOX = 14                 -- a check's box

-- Set a script the game will call, guarded.
local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

-- The width a font string's text wants on one line, whatever its anchors say.
local function textWidth(fontString)
  if fontString.GetUnboundedStringWidth then return fontString:GetUnboundedStringWidth() end
  return fontString:GetStringWidth()
end

local function fontSize(fontString)
  local _, size = fontString:GetFont()
  return size or 12
end

----------------------------------------------------------------------------------------------------
-- Tooltip
----------------------------------------------------------------------------------------------------

local Tooltip = {}
local tips = setmetatable({}, { __mode = "k" })     -- frame -> text or function
local hooked = setmetatable({}, { __mode = "k" })   -- frames whose scripts are already hooked

-- Show the game's tooltip to the right of frame. text: a string, or a function (given the frame)
-- called now for one; nil means what was attached to the frame. Nothing to say shows nothing.
function Tooltip.show(frame, text)
  if not GameTooltip then return end
  if text == nil then text = tips[frame] end
  if type(text) == "function" then text = text(frame) end
  if type(text) ~= "string" or text == "" then
    Tooltip.hide(frame)
    return
  end
  GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
  GameTooltip:AddLine(text, 1, 1, 1, true)
  GameTooltip:Show()
end

-- Hide the tooltip if it is this frame's; another frame's is left alone.
function Tooltip.hide(frame)
  if GameTooltip and GameTooltip:IsOwned(frame) then GameTooltip:Hide() end
end

-- Give frame a tooltip: shown on OnEnter, hidden on OnLeave and when the frame hides. Scripts the
-- frame already has are kept. Attaching again replaces the text; nil removes it. A frame that
-- does not take the mouse is made to notice it.
function Tooltip.attach(frame, textOrFn)
  tips[frame] = textOrFn
  if hooked[frame] or textOrFn == nil then return end
  hooked[frame] = true
  if frame.IsMouseMotionEnabled and frame.EnableMouseMotion then
    if not frame:IsMouseMotionEnabled() then frame:EnableMouseMotion(true) end
  elseif frame.EnableMouse and not (frame.IsMouseEnabled and frame:IsMouseEnabled()) then
    frame:EnableMouse(true)
  end
  if frame.SetMotionScriptsWhileDisabled then frame:SetMotionScriptsWhileDisabled(true) end
  frame:HookScript("OnEnter", Guard.wrap(function(self) if tips[self] ~= nil then Tooltip.show(self) end end, "Tooltip.show"))
  frame:HookScript("OnLeave", Guard.wrap(function(self) Tooltip.hide(self) end, "Tooltip.hide"))
  frame:HookScript("OnHide", Guard.wrap(function(self) Tooltip.hide(self) end, "Tooltip.hide"))
end

UI.Tooltip = Tooltip

----------------------------------------------------------------------------------------------------
-- Panel
----------------------------------------------------------------------------------------------------

local PANELS = {
  window = { edge = "line", bg = "bg", tex = "bg", mouse = true },
  page = { bg = "page", tex = "page" },
  side = { bg = "side", tex = "side" },
  inset = { edge = "line", bg = "stripe", thickness = 1 },
  popup = { edge = "line", bg = "bg", tex = "bg", mouse = true, strata = "DIALOG" },
}

-- A painted area. kind: "window" (the theme's frame edge and background), "page" and "side" (a
-- background, no edges), "inset" (a hairline box, the default), "popup" (a window above the rest).
-- Returns { frame, kind, border }.
function UI.Panel(parent, opts)
  opts = opts or {}
  local kind = PANELS[opts.kind] and opts.kind or "inset"
  local def = PANELS[kind]
  local frame = CreateFrame("Frame", nil, parent)
  if def.mouse then frame:EnableMouse(true) end   -- a click on it does not fall through to the world
  if def.strata then frame:SetFrameStrata(def.strata) end
  return { frame = frame, kind = kind, border = UI.border(frame, def.edge, def.bg, def.tex, def.thickness) }
end

----------------------------------------------------------------------------------------------------
-- Label
----------------------------------------------------------------------------------------------------

local Label = {}
Label.__index = Label

-- Size the frame to the text: as wide as the text on one line (or the width given), as tall as
-- its lines. A frame the caller anchors on both sides keeps that width and the text truncates.
function Label:fit()
  if self.fitting then return end
  self.fitting = true
  local fs, frame = self.fontString, self.frame
  local size = fontSize(fs)
  if self.width then
    fs:SetWidth(self.width)
    frame:SetWidth(self.width)
  elseif not self.wrap then
    frame:SetWidth(math.max(1, textWidth(fs)))
  end
  local height = size
  if self.wrap then height = math.max(size, fs:GetStringHeight()) end
  frame:SetHeight(height)
  self.fitting = nil
end

function Label:paint()
  local fs = self.fontString
  UI.font(fs, self.font)
  fs:SetTextColor(Theme.color(self.color))
  fs:SetText(self.text)
  self:fit()
end

function Label:setText(text)
  self.text = text == nil and "" or tostring(text)
  self.fontString:SetText(self.text)
  self:fit()
end

-- A colour token.
function Label:setColor(colorKey)
  self.color = colorKey
  self.fontString:SetTextColor(Theme.color(colorKey))
end

-- A fixed width (nil: as wide as the text, or as the frame's anchors make it).
function Label:setWidth(width)
  self.width = width
  local fs = self.fontString
  fs:ClearAllPoints()
  fs:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, 0)
  if not width then
    fs:SetWidth(0)
    fs:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", 0, 0)
  end
  self:fit()
end

-- Text. opts: text, font ("body"), color ("ink"), wrap (false), justify ("LEFT"), width (nil).
-- Returns { frame, fontString, setText(s), setColor(colorKey), setWidth(w), fit() }.
function UI.Label(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, Label)
  self.text = opts.text == nil and "" or tostring(opts.text)
  self.font, self.color = opts.font or "body", opts.color or "ink"
  self.wrap = opts.wrap and true or false
  self.frame = CreateFrame("Frame", nil, parent)
  local fs = self.frame:CreateFontString(nil, "ARTWORK")
  self.fontString = fs
  fs:SetJustifyH(opts.justify or "LEFT")
  fs:SetJustifyV("TOP")
  fs:SetWordWrap(self.wrap)
  UI.restyle(function() self:paint() end)
  self:setWidth(opts.width)
  if self.wrap then
    script(self.frame, "OnSizeChanged", function() self:fit() end, "Label.fit")
  end
  return self
end

----------------------------------------------------------------------------------------------------
-- What Button, IconButton and Check share: hover, press, click, enabling
----------------------------------------------------------------------------------------------------

-- Wire a Button frame to widget: widget.hover and widget.down follow the mouse, widget:paint() is
-- called when they change, and a click on an enabled widget calls widget:clicked(mouseButton).
local function pressable(widget, opts, label)
  local frame = widget.frame
  widget.enabled, widget.hover, widget.down = true, false, false
  script(frame, "OnEnter", function() widget.hover = true; widget:paint() end, label)
  script(frame, "OnLeave", function() widget.hover, widget.down = false, false; widget:paint() end, label)
  script(frame, "OnMouseDown", function(_, button)
    if button == "LeftButton" and widget.enabled then widget.down = true; widget:paint() end
  end, label)
  script(frame, "OnMouseUp", function() widget.down = false; widget:paint() end, label)
  script(frame, "OnHide", function() widget.hover, widget.down = false, false; widget:paint() end, label)
  script(frame, "OnClick", function(_, button)
    if widget.enabled then widget:clicked(button) end
  end, label)
  if opts.tooltip ~= nil then Tooltip.attach(frame, opts.tooltip) end
end

local function setEnabled(widget, on)
  on = on and true or false
  widget.enabled = on
  if on then widget.frame:Enable() else widget.frame:Disable() end
  if not on then widget.down = false end
  widget.frame:SetAlpha(on and 1 or DISABLED_ALPHA)
  widget:paint()
end

-- The wash over a hovered or pressed widget: the ink colour faintly, or the shadow when pressed.
local function paintOverlay(widget, inkKey)
  local overlay = widget.overlay
  if not widget.enabled or not (widget.hover or widget.down) then
    overlay:Hide()
    return
  end
  if widget.down then
    local r, g, b = Theme.color("shadow")
    UI.fill(overlay, r, g, b, PRESSED_ALPHA)
  else
    local r, g, b = Theme.color(inkKey)
    UI.fill(overlay, r, g, b, HOVER_ALPHA)
  end
  overlay:Show()
end

local function newOverlay(frame)
  local overlay = frame:CreateTexture(nil, "ARTWORK")
  overlay:SetAllPoints(frame)
  overlay:Hide()
  return overlay
end

-- A one-line font string kept between the frame's left and right, so its text is cut, never spilt.
local function newCaption(frame)
  local fs = frame:CreateFontString(nil, "OVERLAY")
  fs:SetWordWrap(false)
  fs:SetJustifyH("CENTER")
  fs:SetJustifyV("MIDDLE")
  return fs
end

----------------------------------------------------------------------------------------------------
-- Button
----------------------------------------------------------------------------------------------------

local BUTTONS = {
  primary = { bg = "btn", ink = "btnInk" },
  plain = { bg = "btnPlain", ink = "btnPlainInk" },
  danger = { bg = "danger", ink = "selInk" },
}

local Button = {}
Button.__index = Button

function Button:paint()
  local frame, label, look = self.frame, self.label, BUTTONS[self.kind]
  local row, inset = Theme.metric("row"), Theme.metric("gap")
  self.border:setColors(self.enabled and self.hover and "accent" or "line", look.bg)
  paintOverlay(self, look.ink)
  UI.font(label, "body")
  label:SetTextColor(Theme.color(look.ink))
  label:SetText(self.text)
  local nudge = self.down and self.enabled and -1 or 0
  label:ClearAllPoints()
  label:SetPoint("LEFT", frame, "LEFT", inset, nudge)
  label:SetPoint("RIGHT", frame, "RIGHT", -inset, nudge)
  local width = self.width
  if not width then
    width = textWidth(label) + 2 * Theme.metric("pad")
    if width < 2 * row then width = 2 * row end
    if width > BUTTON_MAX_WIDTH then width = BUTTON_MAX_WIDTH end
  end
  frame:SetSize(width, row)
end

function Button:clicked(mouseButton)
  if self.onClick then self.onClick(self, mouseButton) end
end

function Button:setText(text)
  self.text = text == nil and "" or tostring(text)
  self:paint()
end

function Button:setEnabled(on) setEnabled(self, on) end

-- A text button one row high. opts: text, kind ("primary", "plain", "danger"), onClick(widget,
-- mouseButton), tooltip (text or function), width (nil: fitted to the text, up to 240).
-- Returns { frame, label, border, overlay, setText(s), setEnabled(b) }.
function UI.Button(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, Button)
  self.kind = BUTTONS[opts.kind] and opts.kind or "primary"
  self.text = opts.text == nil and "" or tostring(opts.text)
  self.onClick, self.width = opts.onClick, opts.width
  local frame = CreateFrame("Button", nil, parent)
  self.frame = frame
  self.border = UI.border(frame, "line", BUTTONS[self.kind].bg, "button", 1)
  self.overlay = newOverlay(frame)
  self.label = newCaption(frame)
  pressable(self, opts, "Button")
  UI.restyle(function() self:paint() end)
  return self
end

----------------------------------------------------------------------------------------------------
-- IconButton
----------------------------------------------------------------------------------------------------

local IconButton = {}
IconButton.__index = IconButton

local function isPath(glyph)
  return glyph:find("[\\/]") ~= nil
end

function IconButton:paint()
  local frame, label, icon = self.frame, self.label, self.icon
  local row = Theme.metric("row")
  frame:SetSize(row, row)
  paintOverlay(self, self.color)
  UI.font(label, "body")
  label:SetTextColor(Theme.color(self.color))
  if isPath(self.glyph) then
    label:SetText("")
    icon:SetTexture(self.glyph)
    icon:SetSize(row - 6, row - 6)
    if self.tint then icon:SetVertexColor(Theme.color(self.tint)) else icon:SetVertexColor(1, 1, 1, 1) end
    icon:Show()
  else
    icon:Hide()
    label:SetText(self.glyph)
  end
end

function IconButton:clicked(mouseButton)
  if self.onClick then self.onClick(self, mouseButton) end
end

function IconButton:setGlyph(glyph)
  self.glyph = glyph == nil and "" or tostring(glyph)
  self:paint()
end

function IconButton:setEnabled(on) setEnabled(self, on) end

-- A square button, one row a side, with no background until hovered. opts: glyph (a short text
-- glyph, or a texture path, told apart by its slash), onClick(widget, mouseButton), tooltip,
-- color (the glyph's colour token, "ink"), tint (a colour token to tint a texture glyph with;
-- nil draws it in its own colours).
-- Returns { frame, label, icon, overlay, setGlyph(g), setEnabled(b) }.
function UI.IconButton(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, IconButton)
  self.glyph = opts.glyph == nil and "" or tostring(opts.glyph)
  self.onClick, self.color, self.tint = opts.onClick, opts.color or "ink", opts.tint
  local frame = CreateFrame("Button", nil, parent)
  self.frame = frame
  self.overlay = newOverlay(frame)
  self.icon = frame:CreateTexture(nil, "OVERLAY")
  self.icon:SetPoint("CENTER", frame, "CENTER", 0, 0)
  self.icon:Hide()
  self.label = newCaption(frame)
  self.label:SetPoint("LEFT", frame, "LEFT", 0, 0)
  self.label:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
  pressable(self, opts, "IconButton")
  UI.restyle(function() self:paint() end)
  return self
end

----------------------------------------------------------------------------------------------------
-- Check
----------------------------------------------------------------------------------------------------

local Check = {}
Check.__index = Check

function Check:paint()
  local frame, label = self.frame, self.label
  local gap = Theme.metric("gap")
  self.boxBorder:setColors(self.enabled and self.hover and "accent" or "line", "page")
  UI.fillColor(self.mark, "accent")
  self.mark:SetShown(self.value)
  UI.font(label, "body")
  label:SetTextColor(Theme.color("ink"))
  label:SetText(self.text)
  label:ClearAllPoints()
  label:SetPoint("LEFT", self.box, "RIGHT", gap, 0)
  label:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
  frame:SetSize(self.width or (BOX + gap + textWidth(label)), Theme.metric("row"))
end

function Check:clicked()
  self.value = not self.value
  self:paint()
  if self.onChange then self.onChange(self.value, self) end
end

function Check:get() return self.value end

-- Set the value from code; onChange is not called.
function Check:set(value)
  self.value = value and true or false
  self:paint()
end

function Check:setLabel(text)
  self.text = text == nil and "" or tostring(text)
  self:paint()
end

function Check:setEnabled(on) setEnabled(self, on) end

-- A box and a label in one button, so a click on either toggles. opts: label, value (false),
-- onChange(value, widget) (called for a click, not for set), tooltip, width (nil: fitted).
-- Returns { frame, box, mark, label, get(), set(b), setLabel(s), setEnabled(b) }.
function UI.Check(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, Check)
  self.text = opts.label == nil and "" or tostring(opts.label)
  self.value = opts.value and true or false
  self.onChange, self.width = opts.onChange, opts.width
  local frame = CreateFrame("Button", nil, parent)
  self.frame = frame
  self.box = CreateFrame("Frame", nil, frame)   -- takes no mouse: the click lands on the button
  self.box:SetSize(BOX, BOX)
  self.box:SetPoint("LEFT", frame, "LEFT", 0, 0)
  self.boxBorder = UI.border(self.box, "line", "page", nil, 1)
  self.mark = self.box:CreateTexture(nil, "ARTWORK")
  self.mark:SetPoint("TOPLEFT", self.box, "TOPLEFT", 3, -3)
  self.mark:SetPoint("BOTTOMRIGHT", self.box, "BOTTOMRIGHT", -3, 3)
  self.label = newCaption(frame)
  self.label:SetJustifyH("LEFT")
  pressable(self, opts, "Check")
  UI.restyle(function() self:paint() end)
  return self
end

----------------------------------------------------------------------------------------------------
-- Divider
----------------------------------------------------------------------------------------------------

-- A horizontal rule: a hairline in the line colour, or two pixels of the accent when strong.
-- The caller anchors its left and right. Returns { frame, line }.
function UI.Divider(parent, opts)
  opts = opts or {}
  local strong = opts.strong and true or false
  local frame = CreateFrame("Frame", nil, parent)
  local line = frame:CreateTexture(nil, "ARTWORK")
  line:SetAllPoints(frame)
  UI.restyle(function()
    frame:SetHeight(UI.px(strong and 2 or 1, frame))
    UI.fillColor(line, strong and "accent" or "line")
  end)
  return { frame = frame, line = line, strong = strong }
end
