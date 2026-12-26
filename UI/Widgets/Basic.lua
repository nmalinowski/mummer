local _, ns = ...

-- The basic widgets: Panel, Label, Button, IconButton, Check, Divider and Tooltip. Each constructor
-- returns a table with .frame and its methods, and repaints itself on a theme change. Every script
-- the game calls is guarded. Plain frames, textures and font strings only.
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard

local DISABLED_ALPHA = 0.4
local HOVER_ALPHA, PRESSED_ALPHA = 0.12, 0.25
local FIT_MAX_WIDTH = 240      -- a button or check fitted to its text stops growing here and truncates
local CHECK_BOX_SIZE = 14
local CHECK_MARK_INSET = 3
local ICON_MARGIN = 3          -- between an icon button's texture and its edge, each side

-- Set a script the game will call, guarded.
local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

-- The width a font string's text wants on one line, whatever its anchors say.
local function textWidth(fontString)
  if fontString.GetUnboundedStringWidth then return fontString:GetUnboundedStringWidth() end
  return fontString:GetStringWidth()
end

-- A text value as a string; nil reads as empty.
local function asText(value)
  return value == nil and "" or tostring(value)
end

-- A texture worth drawing: a non-empty path or a positive file id; anything else is nil.
local function validTexture(texture)
  if (type(texture) == "string" and texture ~= "") or (type(texture) == "number" and texture > 0) then
    return texture
  end
  return nil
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
-- does not take the mouse is made to notice its coming and going only (EnableMouseMotion), so a
-- click still reaches what lies under it; a client without that call gets EnableMouse, clicks and all.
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

-- Forward hover from a child region (such as an EditBox inside a wrapper frame) to its owner's tooltip.
function Tooltip.forward(child, owner)
  child:HookScript("OnEnter", Guard.wrap(function() if tips[owner] ~= nil then Tooltip.show(owner) end end, "Tooltip.show"))
  child:HookScript("OnLeave", Guard.wrap(function() if tips[owner] ~= nil then Tooltip.hide(owner) end end, "Tooltip.hide"))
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
  local look = PANELS[kind]
  local frame = CreateFrame("Frame", opts.name, parent)
  if look.mouse then frame:EnableMouse(true) end   -- a click on it does not fall through to the world
  if look.strata then frame:SetFrameStrata(look.strata) end
  return { frame = frame, kind = kind, border = UI.border(frame, look.edge, look.bg, look.tex, look.thickness) }
end

----------------------------------------------------------------------------------------------------
-- Label
----------------------------------------------------------------------------------------------------

local Label = {}
Label.__index = Label

-- Size the frame to the text: as wide as the text on one line (or the width given), as tall as
-- its lines.
function Label:fit()
  if self.fitting then return end
  self.fitting = true
  local fs, frame = self.fontString, self.frame
  local size = fontSize(fs)
  if self.width then
    fs:SetWidth(self.width)
    frame:SetWidth(self.width)
  elseif not self.wrap then
    local want = math.max(1, textWidth(fs))
    frame:SetWidth(want)
    -- Left to itself the text is not held on the right, so a rounding of the frame's width at a
    -- fractional scale cannot cut its last glyph. Only a frame its caller anchored on both sides
    -- to less room than the text needs holds the text in, and there it truncates.
    local pinned = frame:GetWidth() < want - 0.5
    if pinned ~= self.pinned then
      self.pinned = pinned
      fs:ClearAllPoints()
      fs:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
      if pinned then fs:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0) end
    end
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
  self.text = asText(text)
  self.fontString:SetText(self.text)
  self:fit()
end

-- A color token.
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
  self.pinned = false
  if not width then
    fs:SetWidth(0)
    -- A wrapping label with no width of its own wraps in the width its frame's anchors give.
    if self.wrap then fs:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", 0, 0) end
  end
  self:fit()
end

-- Text. opts: text, font ("body"), color ("ink"), wrap (false), justify ("LEFT"), width (nil).
-- A label given no width is as wide as its text and is never cut: nothing bounds it. Where the
-- text must stay inside a place, the caller passes width, or anchors the label's frame on both
-- sides (left and right): then a one-line label truncates and a wrapping one wraps there.
-- Returns { frame, fontString, setText(s), setColor(colorKey), setWidth(w), fit() }.
function UI.Label(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, Label)
  self.text = asText(opts.text)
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
  script(self.frame, "OnSizeChanged", function() self:fit() end, "Label.fit")
  return self
end

----------------------------------------------------------------------------------------------------
-- What Button, IconButton and Check share: hover, press, click, enabling
----------------------------------------------------------------------------------------------------

-- A widget here paints in two parts. widget:paint() is the layout and the theme: fonts, text,
-- sizes, anchors; it runs on a theme change and when the text changes, and ends in paintState().
-- widget:paintState() is the look of the moment (hovered, pressed, disabled): colors and the
-- overlay only, so moving the mouse over a button lays nothing out again.

-- Wire a Button frame to widget: widget.hover and widget.down follow the mouse, widget:paintState()
-- is called when they change, and a click on an enabled widget calls widget:clicked(mouseButton).
local function pressable(widget, opts, label)
  local frame = widget.frame
  widget.enabled, widget.hover, widget.down = true, false, false
  -- A disabled button still hears the mouse come and go, so its hover state stays true to it.
  if frame.SetMotionScriptsWhileDisabled then frame:SetMotionScriptsWhileDisabled(true) end
  script(frame, "OnEnter", function() widget.hover = true; widget:paintState() end, label)
  script(frame, "OnLeave", function() widget.hover, widget.down = false, false; widget:paintState() end, label)
  script(frame, "OnMouseDown", function(_, button)
    if button == "LeftButton" and widget.enabled then widget.down = true; widget:paintState() end
  end, label)
  script(frame, "OnMouseUp", function() widget.down = false; widget:paintState() end, label)
  script(frame, "OnHide", function() widget.hover, widget.down = false, false; widget:paintState() end, label)
  script(frame, "OnClick", function(_, button)
    if widget.enabled then widget:clicked(button) end
  end, label)
  if opts.tooltip ~= nil then Tooltip.attach(frame, opts.tooltip) end
end

-- Disabling drops the hover and the press with it: the game sends no OnLeave to tell of it, and
-- a button enabled again must not come back looking hovered.
local function setEnabled(widget, on)
  on = on and true or false
  widget.enabled = on
  if on then widget.frame:Enable() else widget.frame:Disable() end
  if not on then widget.hover, widget.down = false, false end
  widget.frame:SetAlpha(on and 1 or DISABLED_ALPHA)
  widget:paintState()
end

-- The wash over a hovered or pressed widget: the ink color faintly, or the shadow when pressed.
local function paintOverlay(widget, inkKey)
  local overlay = widget.overlay
  if not widget.enabled or not (widget.hover or widget.down) then
    overlay:Hide()
    return
  end
  local r, g, b, alpha
  if widget.down then
    r, g, b = Theme.color("shadow")
    alpha = PRESSED_ALPHA
  else
    r, g, b = Theme.color(inkKey)
    alpha = HOVER_ALPHA
  end
  overlay:SetVertexColor(r, g, b, alpha)
  overlay:Show()
end

local function newOverlay(frame)
  return UI.roundOverlay(frame)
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

function Button:paintState()
  local frame, label = self.frame, self.label
  self.border:tint(self.enabled and self.hover and "accent" or "line")
  paintOverlay(self, BUTTONS[self.kind].ink)
  local nudge = self.down and self.enabled and -1 or 0
  if nudge ~= self.nudge then
    self.nudge = nudge
    local inset = Theme.metric("gap")
    label:SetPoint("LEFT", frame, "LEFT", inset, nudge)
    label:SetPoint("RIGHT", frame, "RIGHT", -inset, nudge)
  end
end

function Button:paint()
  local frame, label, look = self.frame, self.label, BUTTONS[self.kind]
  local row = Theme.metric("row")
  self.border:setColors(nil, look.bg)
  UI.font(label, "body")
  label:SetTextColor(Theme.color(look.ink))
  label:SetText(self.text)
  self.nudge = nil   -- the inset may have changed with the theme: anchor the text again
  self:paintState()
  local width = self.width
  if not width then
    width = textWidth(label) + 2 * Theme.metric("pad")
    if width < 2 * row then width = 2 * row end
    if width > FIT_MAX_WIDTH then width = FIT_MAX_WIDTH end
  end
  frame:SetSize(width, row)
end

function Button:clicked(mouseButton)
  if self.onClick then self.onClick(self, mouseButton) end
end

function Button:setText(text)
  self.text = asText(text)
  self:paint()
end

function Button:setEnabled(on) setEnabled(self, on) end

-- A text button one row high. opts: text, kind ("primary", "plain", "danger"), onClick(widget,
-- mouseButton), tooltip (text or function), width (nil: fitted to the text, up to FIT_MAX_WIDTH).
-- Returns { frame, label, border, overlay, setText(s), setEnabled(b) }.
function UI.Button(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, Button)
  self.kind = BUTTONS[opts.kind] and opts.kind or "primary"
  self.text = asText(opts.text)
  self.onClick, self.width = opts.onClick, opts.width
  local frame = CreateFrame("Button", nil, parent)
  self.frame = frame
  self.border = UI.rounded(frame, { radius = 7, pill = true, fill = BUTTONS[self.kind].bg, edge = "line", restyle = false })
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

function IconButton:paintState()
  paintOverlay(self, self.color)
end

function IconButton:paint()
  local frame, label, icon = self.frame, self.label, self.icon
  local row = Theme.metric("row")
  frame:SetSize(row, row)
  UI.font(label, "body")
  label:SetTextColor(Theme.color(self.color))
  if self.texture then
    label:SetText("")
    icon:SetTexture(self.texture)
    icon:SetSize(row - 2 * ICON_MARGIN, row - 2 * ICON_MARGIN)
    if self.tint then icon:SetVertexColor(Theme.color(self.tint)) else icon:SetVertexColor(1, 1, 1, 1) end
    icon:Show()
  else
    icon:Hide()
    label:SetText(self.glyph)
  end
  self:paintState()
end

function IconButton:clicked(mouseButton)
  if self.onClick then self.onClick(self, mouseButton) end
end

-- Show a text glyph (and drop the texture, if it had one).
function IconButton:setGlyph(glyph)
  self.glyph = asText(glyph)
  self.texture = nil
  self:paint()
end

-- Show a texture file (a path or a file id) instead of a glyph; nil goes back to the glyph.
function IconButton:setTexture(path)
  self.texture = validTexture(path)
  self:paint()
end

function IconButton:setEnabled(on) setEnabled(self, on) end

-- A square button, one row a side, with no background until hovered. opts: glyph (a short text
-- glyph, always drawn as text), texture (a texture path, drawn instead of the glyph),
-- onClick(widget, mouseButton), tooltip, color (the glyph's color token, "ink"), tint (a color
-- token to tint the texture with; nil draws it in its own colors).
-- Returns { frame, label, icon, overlay, setGlyph(g), setTexture(path), setEnabled(b) }.
function UI.IconButton(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, IconButton)
  self.glyph = asText(opts.glyph)
  self.texture = validTexture(opts.texture)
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

function Check:paintState()
  self.boxBorder:tint(self.enabled and self.hover and "accent" or "line")
end

function Check:paint()
  local frame, label = self.frame, self.label
  local gap = Theme.metric("gap")
  UI.fillColor(self.mark, "accent")
  self.mark:SetShown(self.value)
  UI.font(label, "body")
  label:SetTextColor(Theme.color("ink"))
  label:SetText(self.text)
  label:ClearAllPoints()
  label:SetPoint("LEFT", self.box, "RIGHT", gap, 0)
  label:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
  local width = self.width
  if not width then
    width = CHECK_BOX_SIZE + gap + textWidth(label)
    if width > FIT_MAX_WIDTH then width = FIT_MAX_WIDTH end
  end
  frame:SetSize(width, Theme.metric("row"))
  self:paintState()
end

function Check:clicked()
  self.value = not self.value
  self.mark:SetShown(self.value)
  if self.onChange then self.onChange(self.value, self) end
end

function Check:get() return self.value end

-- Set the value from code; onChange is not called.
function Check:set(value)
  self.value = value and true or false
  self.mark:SetShown(self.value)
end

function Check:setLabel(text)
  self.text = asText(text)
  self:paint()
end

function Check:setEnabled(on) setEnabled(self, on) end

-- A box and a label in one button, so a click on either toggles. opts: label, value (false),
-- onChange(value, widget) (called for a click, not for set), tooltip, width (nil: fitted to the
-- label, up to FIT_MAX_WIDTH, where the label truncates).
-- Returns { frame, box, mark, label, get(), set(b), setLabel(s), setEnabled(b) }.
function UI.Check(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, Check)
  self.text = asText(opts.label)
  self.value = opts.value and true or false
  self.onChange, self.width = opts.onChange, opts.width
  local frame = CreateFrame("Button", nil, parent)
  self.frame = frame
  self.box = CreateFrame("Frame", nil, frame)   -- takes no mouse: the click lands on the button
  self.box:SetSize(CHECK_BOX_SIZE, CHECK_BOX_SIZE)
  self.box:SetPoint("LEFT", frame, "LEFT", 0, 0)
  self.boxBorder = UI.border(self.box, "line", "page", nil, 1)
  self.mark = self.box:CreateTexture(nil, "ARTWORK")
  self.mark:SetPoint("TOPLEFT", self.box, "TOPLEFT", CHECK_MARK_INSET, -CHECK_MARK_INSET)
  self.mark:SetPoint("BOTTOMRIGHT", self.box, "BOTTOMRIGHT", -CHECK_MARK_INSET, CHECK_MARK_INSET)
  self.label = newCaption(frame)
  self.label:SetJustifyH("LEFT")
  pressable(self, opts, "Check")
  UI.restyle(function() self:paint() end)
  return self
end

----------------------------------------------------------------------------------------------------
-- Divider
----------------------------------------------------------------------------------------------------

-- A horizontal rule: a hairline in the line color, or two pixels of the accent when strong.
-- The caller anchors its left and right. Returns { frame, line }.
function UI.Divider(parent, opts)
  opts = opts or {}
  local strong = opts.strong and true or false
  local frame = CreateFrame("Frame", opts.name, parent)
  local line = frame:CreateTexture(nil, "ARTWORK")
  line:SetAllPoints(frame)
  UI.restyle(function()
    frame:SetHeight(UI.px(strong and 2 or 1, frame))
    UI.fillColor(line, strong and "accent" or "line")
  end)
  return { frame = frame, line = line, strong = strong }
end
