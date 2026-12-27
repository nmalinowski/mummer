local _, ns = ...

-- The input widgets: Edit (one line), TextArea (several lines, scrolling, with a byte counter) and
-- Slider (a track and thumb made of plain frames). Each constructor returns a table with .frame
-- and its methods, and repaints itself on a theme change. onChange is called for what the player
-- does (typing, an insert, a drag, the wheel), never for a set from code. Every script the game
-- calls is guarded. Plain frames, textures and font strings only.
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local Schema = ns.Schema

local DISABLED_ALPHA = 0.4
local INSET = 5                    -- between a field's edge and its text
local EDIT_WIDTH, AREA_WIDTH, SLIDER_WIDTH = 160, 300, 180
local LINE_GAP = 2                 -- between a text area's lines
local WHEEL_LINES = 2              -- lines a text area scrolls for one turn of the wheel
local ENGAGED_FOR = 2              -- seconds after a press that the wheel still moves a slider
local THUMB_W, THUMB_H, TRACK_H = 16, 16, 6
local DISC = "Interface\\AddOns\\Mummer\\Media\\disc"
local VALUE_W = 44                 -- room for a slider's value
local VALUE_BOX_W = 52             -- room for a slider's editable value box
local SNAP_PRECISION = 1000000     -- a snapped value is rounded to this fraction, so 0.6 + 8 * 0.1 reads 1.4
local WHEEL_STEPS = 20             -- wheel turns across a stepless slider's whole range

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

-- n rounded down when it is a number above zero; nil otherwise.
local function positiveWhole(n)
  return type(n) == "number" and n > 0 and math.floor(n) or nil
end

local function fontSize(object)
  local _, size = object:GetFont()
  return size or 12
end

----------------------------------------------------------------------------------------------------
-- What Edit and TextArea share: the text held to its rules, and telling of a change
----------------------------------------------------------------------------------------------------

-- text as the field allows it: digits only when numeric, and at most maxBytes, cut between
-- characters, never inside one.
local function admit(field, text)
  text = text == nil and "" or tostring(text)
  if field.numeric then text = (text:gsub("%D", "")) end
  if field.maxBytes and #text > field.maxBytes then text = Schema.cut(text, field.maxBytes) end
  return text
end

-- Change the box's text without settle taking it for the player's typing.
local function setBoxTextQuietly(field, text)
  field.settling = true
  field.edit:SetText(text)
  field.settling = nil
end

-- The box's text may have changed: put it right if it breaks the rules, show what depends on it,
-- and tell onChange when the player did it (user) and the text is not the one last known.
local function settle(field, user)
  if field.settling then return end
  local edit = field.edit
  local text = edit:GetText() or ""
  local fixed = admit(field, text)
  if fixed ~= text then
    local cursor = edit:GetCursorPosition()
    setBoxTextQuietly(field, fixed)
    edit:SetCursorPosition(math.min(cursor, #fixed))
    text = fixed
  end
  field:textShown(text)
  if text ~= field.value then
    field.value = text
    if user and field.onChange then field.onChange(text, field) end
  end
end

-- Put text in the box from code: no onChange.
local function setText(field, text)
  text = admit(field, text)
  field.value = text
  setBoxTextQuietly(field, text)
  field:textShown(text)
end

-- The box itself refuses what would not fit: the game lets one byte fewer in than SetMaxBytes says.
local function limitBox(field)
  if field.maxBytes then field.edit:SetMaxBytes(field.maxBytes + 1) end
end

local function setFieldEnabled(field, on)
  on = on and true or false
  field.enabled = on
  local edit = field.edit
  if not on then edit:ClearFocus() end
  if edit.SetEnabled then edit:SetEnabled(on) elseif on and edit.Enable then edit:Enable() elseif edit.Disable then edit:Disable() end
  field.frame:SetAlpha(on and 1 or DISABLED_ALPHA)
end

----------------------------------------------------------------------------------------------------
-- Edit
----------------------------------------------------------------------------------------------------

local Edit = {}
Edit.__index = Edit

function Edit:textShown(text)
  self.placeholder:SetShown(text == "" and not self.focused and self.hint ~= "")
end

function Edit:paint()
  local edit, placeholder = self.edit, self.placeholder
  self.border:paint()
  self.frame:SetSize(self.width, Theme.metric("row"))
  UI.font(edit, "body")
  edit:SetTextColor(Theme.color("ink"))
  UI.font(placeholder, "body")
  placeholder:SetTextColor(Theme.color("muted"))
  placeholder:SetText(self.hint)
end

function Edit:get() return admit(self, self.edit:GetText()) end

-- Set the text from code; onChange is not called. The text is held to maxBytes and numeric.
function Edit:set(text) setText(self, text) end

function Edit:focus() self.edit:SetFocus() end

function Edit:setPlaceholder(text)
  self.hint = text == nil and "" or tostring(text)
  self.placeholder:SetText(self.hint)
  self:textShown(self.edit:GetText() or "")
end

function Edit:setEnabled(on) setFieldEnabled(self, on) end

-- A one-line text box, one row high. opts: text, placeholder (shown while empty and unfocused),
-- maxBytes (longer text is cut on a character boundary), numeric (digits only), onChange(text,
-- widget) (typing, not set), onEnter(text, widget), onEscape(widget), width (160).
-- Enter lets the focus go and calls onEnter. Escape puts back the text from before the focus,
-- lets the focus go and calls onEscape. While Enter or Escape lets the focus go, leaving is
-- "enter" or "escape", so a focus-lost hook can tell those from a click away. The focus is also
-- let go when the box hides, and the box never takes it by itself.
-- Returns { frame, edit (the EditBox), placeholder, border, leaving, get(), set(s), focus(),
-- setPlaceholder(s), setEnabled(b) }.
function UI.Edit(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, Edit)
  self.maxBytes = positiveWhole(opts.maxBytes)
  self.numeric = opts.numeric and true or false
  self.onChange, self.onEnter, self.onEscape = opts.onChange, opts.onEnter, opts.onEscape
  self.width = opts.width or EDIT_WIDTH
  self.hint = opts.placeholder == nil and "" or tostring(opts.placeholder)
  self.enabled, self.focused = true, false

  local frame = CreateFrame("Frame", nil, parent)
  self.frame = frame
  self.border = UI.rounded(frame, { radius = 6, pill = true, fill = "page", edge = "line", restyle = false })
  local edit = CreateFrame("EditBox", nil, frame)
  self.edit = edit
  edit:SetAutoFocus(false)
  edit:SetMultiLine(false)
  if self.numeric and edit.SetNumeric then edit:SetNumeric(true) end
  limitBox(self)
  edit:SetPoint("TOPLEFT", frame, "TOPLEFT", INSET, 0)
  edit:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -INSET, 0)
  local placeholder = frame:CreateFontString(nil, "OVERLAY")
  self.placeholder = placeholder
  placeholder:SetWordWrap(false)
  placeholder:SetJustifyH("LEFT")
  placeholder:SetJustifyV("MIDDLE")
  placeholder:SetPoint("LEFT", frame, "LEFT", INSET, 0)
  placeholder:SetPoint("RIGHT", frame, "RIGHT", -INSET, 0)
  UI.restyle(function() self:paint() end)
  setText(self, opts.text)

  script(edit, "OnTextChanged", function(_, user) settle(self, user and true or false) end, "Edit.changed")
  script(edit, "OnEditFocusGained", function()
    self.focused, self.before = true, edit:GetText() or ""
    self.border:tint("accent")
    self:textShown(self.before)
  end, "Edit.focus")
  script(edit, "OnEditFocusLost", function()
    self.focused, self.before = false, nil
    self.border:tint("line")
    edit:HighlightText(0, 0)
    self:textShown(edit:GetText() or "")
  end, "Edit.blur")
  script(edit, "OnEnterPressed", function()
    local text = self:get()
    self.leaving = "enter"
    edit:ClearFocus()   -- first, so the focus is let go whatever onEnter does
    self.leaving = nil
    if self.onEnter then self.onEnter(text, self) end
  end, "Edit.enter")
  script(edit, "OnEscapePressed", function()
    local before = self.before
    -- Put the text back before the focus goes, so a focus-lost hook that saves sees the old text.
    if before ~= nil and before ~= (edit:GetText() or "") then
      setBoxTextQuietly(self, before)
      settle(self, true)   -- the caller heard the typing, so it hears the text go back
    end
    self.leaving = "escape"
    edit:ClearFocus()
    self.leaving = nil
    if self.onEscape then self.onEscape(self) end
  end, "Edit.escape")
  script(edit, "OnHide", function() edit:ClearFocus() end, "Edit.hide")
  -- A click on the edge around the text is a click on the text.
  frame:EnableMouse(true)
  script(frame, "OnMouseDown", function() if self.enabled then edit:SetFocus() end end, "Edit.click")
  UI.Tooltip.forward(edit, frame)
  if opts.tooltip ~= nil then UI.Tooltip.attach(frame, opts.tooltip) end
  return self
end

----------------------------------------------------------------------------------------------------
-- TextArea
----------------------------------------------------------------------------------------------------

local TextArea = {}
TextArea.__index = TextArea

-- "123 / 255" with a limit, "123" without.
function TextArea:counter()
  local used = #self:get()
  if self.maxBytes then return ns.L("BYTE_COUNT", used, self.maxBytes) end
  return tostring(used)
end

-- Keep the scroll inside what there is to scroll.
function TextArea:clampScroll()
  local scroll = self.scroll
  local at, range = scroll:GetVerticalScroll(), scroll:GetVerticalScrollRange()
  if at > range then scroll:SetVerticalScroll(range) elseif at < 0 then scroll:SetVerticalScroll(0) end
end

function TextArea:textShown(text)
  if self.maxBytes then
    local used = #text
    self.counterText:SetText(ns.L("BYTE_COUNT", used, self.maxBytes))
    self.counterText:SetTextColor(Theme.color(used >= self.maxBytes and "danger" or "muted"))
  end
  self:clampScroll()
end

function TextArea:lineHeight() return fontSize(self.edit) + LINE_GAP end

function TextArea:paint()
  local edit, counter, scroll, frame = self.edit, self.counterText, self.scroll, self.frame
  self.border:paint()
  UI.font(edit, "body")
  if edit.SetSpacing then edit:SetSpacing(LINE_GAP) end
  edit:SetTextColor(Theme.color("ink"))
  UI.font(counter, "small")
  local foot = self.maxBytes and (fontSize(counter) + INSET) or 0
  scroll:ClearAllPoints()
  scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", INSET, -INSET)
  scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -INSET, INSET + foot)
  frame:SetSize(self.width, self.lines * self:lineHeight() + 2 * INSET + foot)
  self:fitWidth()
  self:textShown(edit:GetText() or "")
end

-- The text is as wide as its view; the game makes it as tall as its lines.
function TextArea:fitWidth()
  local width = self.scroll:GetWidth()
  if width and width > 0 then self.edit:SetWidth(width) end
end

function TextArea:get() return admit(self, self.edit:GetText()) end

-- Set the text from code; onChange is not called.
function TextArea:set(text) setText(self, text) end

-- Put text in at the cursor, as the player's own doing: onChange is called. Only as much of text
-- as there is room for goes in (cut between characters); the text already there is kept whole.
function TextArea:insert(text)
  if text == nil then return end
  text = tostring(text)
  if self.maxBytes then text = Schema.cut(text, self.maxBytes - #(self.edit:GetText() or "")) end
  if text == "" then return end
  self.settling = true
  self.edit:Insert(text)
  self.settling = nil
  settle(self, true)
end

function TextArea:focus() self.edit:SetFocus() end

function TextArea:setEnabled(on) setFieldEnabled(self, on) end

-- A text box of several lines that scrolls. opts: text, maxBytes (longer text is cut on a
-- character boundary, and a counter "123 / 255" is shown under the text), onChange(text, widget)
-- (typing and insert, not set), lines (4: how many lines high), width (300; or anchor the frame
-- on both sides).
-- Returns { frame, scroll (the ScrollFrame), edit (the EditBox), counterText, border, get(),
-- set(s), insert(s), focus(), counter(), setEnabled(b) }.
function UI.TextArea(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, TextArea)
  self.maxBytes = positiveWhole(opts.maxBytes)
  self.onChange = opts.onChange
  self.lines = type(opts.lines) == "number" and opts.lines >= 1 and math.floor(opts.lines) or 4
  self.width = opts.width or AREA_WIDTH
  self.enabled, self.value = true, ""

  local frame = CreateFrame("Frame", nil, parent)
  self.frame = frame
  self.border = UI.rounded(frame, { radius = 6, fill = "page", edge = "line", restyle = false })
  local scroll = CreateFrame("ScrollFrame", nil, frame)
  self.scroll = scroll
  local edit = CreateFrame("EditBox", nil, scroll)
  self.edit = edit
  edit:SetAutoFocus(false)
  edit:SetMultiLine(true)
  limitBox(self)
  scroll:SetScrollChild(edit)
  local counter = frame:CreateFontString(nil, "OVERLAY")
  self.counterText = counter
  counter:SetWordWrap(false)
  counter:SetJustifyH("RIGHT")
  counter:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -INSET, INSET - 1)
  counter:SetShown(self.maxBytes ~= nil)
  UI.restyle(function() self:paint() end)
  setText(self, opts.text)

  script(edit, "OnTextChanged", function(_, user) settle(self, user and true or false) end, "TextArea.changed")
  script(edit, "OnEditFocusGained", function() self.border:tint("accent") end, "TextArea.focus")
  script(edit, "OnEditFocusLost", function() self.border:tint("line"); edit:HighlightText(0, 0) end, "TextArea.blur")
  script(edit, "OnEscapePressed", function() edit:ClearFocus() end, "TextArea.escape")
  script(edit, "OnHide", function() edit:ClearFocus() end, "TextArea.hide")
  -- Keep the cursor in view: y is how far its top is below the text's top, as a negative number.
  script(edit, "OnCursorChanged", function(_, _, y, _, height)
    local top = -(y or 0)
    local bottom = top + (height or self:lineHeight())
    local at, view = scroll:GetVerticalScroll(), scroll:GetHeight()
    if top < at then
      scroll:SetVerticalScroll(math.max(0, top))
    elseif bottom > at + view then
      scroll:SetVerticalScroll(math.max(0, bottom - view))
    end
  end, "TextArea.cursor")
  script(scroll, "OnSizeChanged", function() self:fitWidth(); self:clampScroll() end, "TextArea.size")
  script(scroll, "OnScrollRangeChanged", function() self:clampScroll() end, "TextArea.range")
  scroll:EnableMouseWheel(true)
  script(scroll, "OnMouseWheel", function(_, delta)
    local range = scroll:GetVerticalScrollRange()
    local to = scroll:GetVerticalScroll() - delta * WHEEL_LINES * self:lineHeight()
    if to > range then to = range end
    if to < 0 then to = 0 end
    scroll:SetVerticalScroll(to)
  end, "TextArea.wheel")
  -- A click below the last line is a click on the text.
  scroll:EnableMouse(true)
  script(scroll, "OnMouseDown", function() if self.enabled then edit:SetFocus() end end, "TextArea.click")
  UI.Tooltip.forward(scroll, frame)
  UI.Tooltip.forward(edit, frame)
  if opts.tooltip ~= nil then UI.Tooltip.attach(frame, opts.tooltip) end
  return self
end

----------------------------------------------------------------------------------------------------
-- Slider
----------------------------------------------------------------------------------------------------

local Slider = {}
Slider.__index = Slider

-- value as the slider allows it: on a step counted from min, inside min and max. NaN reads as min.
local function snap(self, value)
  local lo, hi, step = self.min, self.max, self.step
  if type(value) ~= "number" or value ~= value then value = lo end
  if step > 0 then value = lo + math.floor((value - lo) / step + 0.5) * step end
  -- Only the fraction is rounded: value * SNAP_PRECISION overflows a 32-bit integer in
  -- interpreters with integer numbers (the test suite's) once the value passes about 2147,
  -- and the whole part needs no rounding.
  local whole = math.floor(value)
  value = whole + math.floor((value - whole) * SNAP_PRECISION + 0.5) / SNAP_PRECISION
  if value > hi then value = hi end
  if value < lo then value = lo end
  return value
end

-- Put the thumb where the shown value is and write the value. The shown value is the value
-- itself, except while a set from code is easing the thumb to it (see Slider:set).
function Slider:place()
  local usable = self.track:GetWidth() - THUMB_W
  if usable < 0 then usable = 0 end
  local span = self.max - self.min
  local shown = self.shownValue
  local frac = span > 0 and (shown - self.min) / span or 0
  self.thumb:ClearAllPoints()
  self.thumb:SetPoint("CENTER", self.track, "LEFT", THUMB_W / 2 + frac * usable, 0)
  self.fill:SetPoint("RIGHT", self.thumb, "CENTER", 0, 0)
  local written = string.format(self.format, self.value)
  -- With the value box the box writes the value, and the text beside the track stays empty:
  -- the one writing of it is the box's, so nothing shows it twice.
  self.valueText:SetText(self.valueBox and "" or written)
  if self.valueBox and not self.boxFocused then
    self.boxSettling = true
    self.valueBox:SetText(written)
    self.boxSettling = nil
  end
end

function Slider:paint()
  local frame, track, text = self.frame, self.track, self.valueText
  local gap = Theme.metric("gap")
  local row = Theme.metric("row")
  local extra = (self.minCaption or self.maxCaption) and 14 or 0
  frame:SetSize(self.width, row + extra)
  UI.font(text, "body")
  text:SetTextColor(Theme.color("ink"))
  track:ClearAllPoints()
  track:SetPoint("LEFT", frame, "LEFT", 0, extra / 2)
  track:SetPoint("RIGHT", frame, "RIGHT", -((self.valueBox and VALUE_BOX_W or VALUE_W) + gap), extra / 2)
  self.trackBg:paint()
  local ar, ag, ab, aa = Theme.color("accent")
  self.fillLeft:SetVertexColor(ar, ag, ab, aa)
  self.fill:SetVertexColor(ar, ag, ab, aa)
  self.thumbRing:SetVertexColor(ar, ag, ab, aa)
  self.thumbTexture:SetVertexColor(1, 1, 1, 1)
  if self.valueText then
    self.valueText:ClearAllPoints()
    self.valueText:SetPoint("RIGHT", frame, "RIGHT", 0, extra / 2)
  end
  if self.valueBox then
    local boxFrame, box = self.valueBoxFrame, self.valueBox
    boxFrame:ClearAllPoints()
    boxFrame:SetPoint("RIGHT", frame, "RIGHT", 0, extra / 2)
    boxFrame:SetSize(VALUE_BOX_W, row)
    if self.badge then
      self.valueBoxBorder:setRadius(math.min(10, math.floor(row / 2)))
      self.valueBoxBorder:setColors("accent", "sel")
      UI.font(box, "small")
      box:SetTextColor(Theme.color("selInk"))
      if box.SetJustifyH then box:SetJustifyH("CENTER") end
    else
      self.valueBoxBorder:setColors(self.boxFocused and "accent" or "line", "page")
      UI.font(box, "body")
      box:SetTextColor(Theme.color("ink"))
    end
  end
  if self.minCaption then
    UI.font(self.minCaption, "small")
    self.minCaption:SetTextColor(Theme.color("muted"))
    self.minCaption:ClearAllPoints()
    self.minCaption:SetPoint("TOPLEFT", track, "BOTTOMLEFT", 0, -4)
  end
  if self.maxCaption then
    UI.font(self.maxCaption, "small")
    self.maxCaption:SetTextColor(Theme.color("muted"))
    self.maxCaption:ClearAllPoints()
    self.maxCaption:SetPoint("TOPRIGHT", track, "BOTTOMRIGHT", 0, -4)
  end
  self:place()
end

-- What the value box says, as a number: the first number written in it, or nil when there is
-- none (an empty box, a stray letter, a second point). The format's dressing (a %, a unit) is
-- not part of the number and is skipped over.
local function boxNumber(text)
  if type(text) ~= "string" then return nil end
  local _, finish, written = text:find("^[^%d%.%-]*(-?%d*%.?%d+)")
  if not written or written == "" or written == "-" or written == "." or written == "-." then return nil end
  -- The dressing may follow the number ("90 s", "40%"); a further digit, point or sign after
  -- it means the writing was a second number or a second point, not a number to take a piece of.
  if text:sub(finish + 1):find("[%d%.%-]") then return nil end
  return tonumber(written)
end

-- The player has finished with the value box (Enter, or the focus let go): a number there is
-- taken as the slider's value, through take, so onChange hears of it as of a drag; anything
-- else puts the value's own writing back.
function Slider:commitBox()
  if not self.valueBox then return end
  local value = boxNumber(self.valueBox:GetText())
  self.boxFocused = false
  self.valueBoxBorder:tint(self.badge and "accent" or "line")
  if value then self:take(value) end
  self:place()
end

-- Take a value from the player: snapped, shown, and told to onChange when it is a new one.
-- The player's own hand is never eased: the thumb is where the hand is, at once.
function Slider:take(value)
  value = snap(self, value)
  if self.stopAnim then self.stopAnim(); self.stopAnim = nil end
  self.animTo = nil
  self.shownValue = value
  if value == self.value then self:place() return end
  self.value = value
  self:place()
  if self.onChange then self.onChange(value, self) end
end

-- The value under the mouse.
function Slider:follow()
  local track = self.track
  local left, width = track:GetLeft(), track:GetWidth()
  if not left then return end
  local scale = track:GetEffectiveScale()
  local x = GetCursorPosition()
  x = x / (scale > 0 and scale or 1)
  local usable = width - THUMB_W
  local frac = usable > 0 and (x - left - THUMB_W / 2) / usable or 0
  if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
  if frac == 1 then self:take(self.max) else self:take(self.min + frac * (self.max - self.min)) end
end

function Slider:stopDrag()
  if not self.dragging then return end
  self.dragging = false
  self.touched = GetTime()
  self.frame:SetScript("OnUpdate", nil)
  if self.onDragEnd then self.onDragEnd(self.value, self) end
end

-- In use: held down, or pressed a moment ago. Only then does the wheel over it move it; otherwise
-- the wheel goes on to what it lies in, so a page scrolls past its sliders.
function Slider:engaged()
  if self.dragging then return true end
  return self.touched ~= nil and GetTime() - self.touched < ENGAGED_FOR
end

-- The nearest frame above the slider that takes the mouse wheel, or nil.
local function scroller(frame)
  local ancestor = frame:GetParent()
  while ancestor do
    if ancestor.IsMouseWheelEnabled and ancestor:IsMouseWheelEnabled() and ancestor:GetScript("OnMouseWheel") then
      return ancestor
    end
    ancestor = ancestor:GetParent()
  end
  return nil
end

function Slider:get() return self.value end

-- Set the value from code (snapped and clamped); onChange is not called. The value is the new
-- one at once; only the thumb eases to it (0.2 seconds, and not at all under reduced motion),
-- so a preset driving several sliders moves them together without delaying any of them.
function Slider:set(value)
  local to = snap(self, value)
  if self.stopAnim and self.animTo == to then return end   -- already easing there; let it arrive
  self.value = to
  if self.stopAnim then self.stopAnim(); self.stopAnim = nil end
  self.animTo = nil
  local from = self.shownValue
  if from == to then self:place() return end
  self.animTo = to
  self.stopAnim = UI.animate(self.frame, 0.2, function(eased)
    self.shownValue = from + (to - from) * eased
    self:place()
  end, function() self.shownValue = to; self.animTo = nil; self:place() end)
  self:place()
end

function Slider:setEnabled(on)
  on = on and true or false
  self.enabled = on
  if not on then
    self:stopDrag()
    if self.valueBox then self.valueBox:ClearFocus() end
  end
  if self.valueBox and self.valueBox.SetEnabled then self.valueBox:SetEnabled(on) end
  self.frame:SetAlpha(on and 1 or DISABLED_ALPHA)
end

-- A value on a track, one row high: drag the thumb (or press anywhere on the track) or turn the
-- mouse wheel over it. opts: min (0), max (100), step (1; 0 for any value), value (min),
-- format ("%d": how the value is written), onChange(value, widget) (a drag, the wheel or the
-- value box, not set), width (180, the value included), valueBox (true: the value stands in an
-- editable box beside the track, and typing a number and pressing Enter takes it as a drag
-- does; false keeps the plain text beside the track, as before). The wheel moves it only while
-- it is in use (held, or pressed in the last two seconds) or when nothing above it takes the
-- wheel; otherwise the wheel scrolls the page it lies in. Set .onDragEnd(value, widget) to hear
-- when a drag ends, however it ends (let go, the release found a frame late, hidden, disabled).
-- Returns { frame, track, thumb, valueText, valueBox (the EditBox, or nil), valueBoxFrame,
-- get(), set(v), setEnabled(b) }.
function UI.Slider(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, Slider)
  local lo = type(opts.min) == "number" and opts.min or 0
  local hi = type(opts.max) == "number" and opts.max or 100
  if hi < lo then lo, hi = hi, lo end
  self.min, self.max = lo, hi
  self.step = type(opts.step) == "number" and opts.step >= 0 and opts.step or 1
  self.format = type(opts.format) == "string" and opts.format or "%d"
  self.onChange, self.width = opts.onChange, opts.width or SLIDER_WIDTH
  self.badge = opts.badge and true or false
  self.enabled, self.dragging = true, false
  self.value = snap(self, type(opts.value) == "number" and opts.value or lo)
  self.shownValue = self.value

  local frame = CreateFrame("Frame", nil, parent)
  self.frame = frame
  local track = CreateFrame("Frame", nil, frame)
  self.track = track
  track:SetHeight(TRACK_H)
  local r = TRACK_H / 2
  self.trackBg = UI.rounded(track, { radius = r, pill = true, fill = "toggleOff", layer = "BACKGROUND", restyle = false })
  self.trackTexture = self.trackBg.bg
  local ROUND_FILL = "Interface\\AddOns\\Mummer\\Media\\round"
  local SLICE = 22 / 64
  self.fillLeft = track:CreateTexture(nil, "BORDER")
  self.fillLeft:SetTexture(ROUND_FILL)
  self.fillLeft:SetTexCoord(0, SLICE, 0, 1)
  self.fillLeft:SetPoint("TOPLEFT", track, "TOPLEFT", 0, 0)
  self.fillLeft:SetPoint("BOTTOMLEFT", track, "BOTTOMLEFT", 0, 0)
  self.fillLeft:SetWidth(r)
  self.fill = track:CreateTexture(nil, "BORDER")
  self.fill:SetTexture(ROUND_FILL)
  self.fill:SetTexCoord(SLICE, 1 - SLICE, 0, 1)
  self.fill:SetPoint("TOPLEFT", track, "TOPLEFT", r, 0)
  self.fill:SetPoint("BOTTOMLEFT", track, "BOTTOMLEFT", r, 0)
  local thumb = CreateFrame("Frame", nil, track)   -- takes no mouse: the press lands on the slider
  self.thumb = thumb
  thumb:SetSize(THUMB_W, THUMB_H)
  self.thumbRing = thumb:CreateTexture(nil, "BORDER")
  self.thumbRing:SetTexture(DISC)
  self.thumbRing:SetAllPoints(thumb)
  self.thumbTexture = thumb:CreateTexture(nil, "OVERLAY")
  self.thumbTexture:SetTexture(DISC)
  self.thumbTexture:SetSize(THUMB_W - 4, THUMB_H - 4)
  self.thumbTexture:SetPoint("CENTER", thumb, "CENTER", 0, 0)
  local text = frame:CreateFontString(nil, "OVERLAY")
  self.valueText = text
  text:SetWordWrap(false)
  text:SetJustifyH("RIGHT")
  text:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
  text:SetWidth(VALUE_W)
  if opts.valueBox ~= false then
    local boxFrame = CreateFrame("Frame", nil, frame)
    self.valueBoxFrame = boxFrame
    self.valueBoxBorder = UI.rounded(boxFrame, {
      radius = self.badge and 9 or 6,
      pill = self.badge,
      fill = self.badge and "sel" or "page",
      edge = self.badge and "accent" or "line",
      restyle = false,
    })
    local box = CreateFrame("EditBox", nil, boxFrame)
    self.valueBox = box
    box:SetAutoFocus(false)
    box:SetMultiLine(false)
    box:SetPoint("TOPLEFT", boxFrame, "TOPLEFT", INSET, 0)
    box:SetPoint("BOTTOMRIGHT", boxFrame, "BOTTOMRIGHT", -INSET, 0)
    script(box, "OnEditFocusGained", function()
      self.boxFocused = true
      self.valueBoxBorder:tint("accent")
      box:HighlightText()
    end, "SliderBox.focus")
    script(box, "OnEditFocusLost", function() if self.boxFocused then self:commitBox() end end, "SliderBox.blur")
    script(box, "OnEnterPressed", function() box:ClearFocus() end, "SliderBox.enter")
    script(box, "OnEscapePressed", function()
      self.boxFocused = false
      self.valueBoxBorder:tint(self.badge and "accent" or "line")
      box:ClearFocus()
      self:place()
    end, "SliderBox.escape")
    script(box, "OnHide", function() box:ClearFocus() end, "SliderBox.hide")
    UI.Tooltip.forward(box, frame)
  end
  if opts.minLabel then
    self.minCaption = frame:CreateFontString(nil, "OVERLAY")
    self.minCaption:SetWordWrap(false)
    self.minCaption:SetJustifyH("LEFT")
    UI.font(self.minCaption, "small")
    self.minCaption:SetText(tostring(opts.minLabel))
  end
  if opts.maxLabel then
    self.maxCaption = frame:CreateFontString(nil, "OVERLAY")
    self.maxCaption:SetWordWrap(false)
    self.maxCaption:SetJustifyH("RIGHT")
    UI.font(self.maxCaption, "small")
    self.maxCaption:SetText(tostring(opts.maxLabel))
  end
  UI.restyle(function() self:paint() end)

  -- While the button is held the thumb follows the mouse each frame. Should the release be
  -- missed, the first frame that finds the button up ends it.
  local dragStep = Guard.wrap(function()
    if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then self:stopDrag() return end
    self:follow()
  end, "Slider.drag")
  script(track, "OnSizeChanged", function() self:place() end, "Slider.size")
  frame:EnableMouse(true)
  script(frame, "OnMouseDown", function(_, button)
    if button ~= "LeftButton" or not self.enabled then return end
    self.touched = GetTime()
    self.dragging = true
    frame:SetScript("OnUpdate", dragStep)
    self:follow()
  end, "Slider.down")
  script(frame, "OnMouseUp", function() self:stopDrag() end, "Slider.up")
  script(frame, "OnHide", function() self:stopDrag() end, "Slider.hide")
  frame:EnableMouseWheel(true)
  script(frame, "OnMouseWheel", function(_, delta)
    if not self:engaged() then
      local outer = scroller(frame)
      if outer then return outer:GetScript("OnMouseWheel")(outer, delta) end
    end
    if not self.enabled then return end
    local step = self.step > 0 and self.step or (self.max - self.min) / WHEEL_STEPS
    self:take(self.value + delta * step)
  end, "Slider.wheel")
  if opts.tooltip ~= nil then UI.Tooltip.attach(frame, opts.tooltip) end
  return self
end
